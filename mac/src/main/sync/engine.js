// Board sync for the Mac app (runs in the main process). The renderer keeps the board; every save
// reaches us through board:save, and merged changes from other devices go back through `apply`.
import { promises as fsp } from 'node:fs'
import { join } from 'node:path'
import { createHash, randomUUID } from 'node:crypto'
import { hostname } from 'node:os'
import { writeAtomic } from '../store'
import { snapshot, takeover, merge, toPlain, plainKey, mediaOf, cleanFrame, isEmptyDoc, MEDIA_NAME, MIME, FORMAT } from './core'
import { AuthError } from './remote-drive'

const POLL_MS = 20000
const AFTER_SAVE_MS = 2500

const sha = buf => createHash('sha256').update(buf).digest('hex')

function parseDataURL(s) {
  const m = /^data:([^;,]*)(;base64)?,/.exec(s)
  if (!m) return null
  const body = s.slice(m[0].length)
  return { mime: m[1] || 'application/octet-stream', bytes: m[2] ? Buffer.from(body, 'base64') : Buffer.from(decodeURIComponent(body)) }
}

/**
 * @param {object} o
 * @param {string} o.dir           folder for sync state (userData/sync)
 * @param {() => object} o.makeRemote   returns a remote (Drive or folder)
 * @param {object|null} o.auth     Google auth (null in folder mode)
 * @param {(json:string, seq:number) => Promise<number|null>} o.apply   hand a merged board to the renderer; resolves
 *        its new edit number, or null when it had newer edits of its own
 * @param {(status:object) => void} o.onStatus
 * @param {(name:string, json:string) => Promise<void>} o.backup   keep a local copy before replacing the board
 */
export function createSync(o) {
  const statePath = join(o.dir, 'state.json')
  const publishedPath = join(o.dir, 'published.json')
  let st = { deviceId: null, enabled: false, account: null, lastSync: null }
  let published = null // last document this device wrote (or adopted)
  let latest = null // { seq, text, project }
  let remote = null
  let opened = false
  const others = new Map() // ref -> { stamp, doc }
  let remoteMedia = null // Set of names on the remote
  const hashCache = new Map() // data URL -> media name
  const sigCache = new Map() // data URL -> backup ink signature
  const localMedia = new Map() // media name -> () => bytes
  let running = false, again = false, timer = null, pollTimer = null
  let status = { state: 'off' }
  let choice = null // { summary, remoteDoc } while the first-sync question is open
  let lastWritten = ''

  const emit = patch => { status = { ...status, ...patch, enabled: st.enabled, account: st.account, lastSync: st.lastSync, mode: o.mode }; o.onStatus(status) }
  const saveState = () => writeAtomic(statePath, JSON.stringify(st))
  const savePublished = () => published ? writeAtomic(publishedPath, JSON.stringify(published)) : fsp.rm(publishedPath, { force: true })

  // ——— Mac board ⇄ plain board ———
  function mediaName(dataURL) {
    if (!dataURL) return undefined
    let name = hashCache.get(dataURL)
    if (!name) {
      const p = parseDataURL(dataURL)
      if (!p) return undefined
      name = sha(p.bytes) + (p.mime === 'image/png' ? '.png' : '.jpg')
      hashCache.set(dataURL, name)
    }
    if (!localMedia.has(name)) localMedia.set(name, () => parseDataURL(dataURL).bytes)
    return name
  }
  const inkSig = dataURL => {
    let s = sigCache.get(dataURL)
    if (!s) { s = sha(Buffer.from(dataURL, 'utf8')).slice(0, 24); sigCache.set(dataURL, s) }
    return s
  }
  function macFrame(s) {
    const f = { photo: mediaName(s.photo), ink: mediaName(s.ink), img: mediaName(s.img) }
    if (s.ipadDrawing && s.ink && s.ipadInkSig === inkSig(s.ink)) {
      const bytes = Buffer.from(String(s.ipadDrawing), 'base64')
      const name = sha(bytes) + '.pkdrawing'
      if (!localMedia.has(name)) localMedia.set(name, () => bytes)
      f.drawing = name
      f.inkSig = f.ink
    }
    return cleanFrame(f)
  }
  function toPlainMac(project) {
    localMedia.clear()
    return {
      title: project.title || '',
      aspect: project.aspect || '16:9',
      sequences: project.sequences.map(s => ({ id: s.id, title: s.title || '' })),
      shots: project.shots.map(s => ({
        id: s.id, seqId: s.seqId, type: s.type, framing: s.framing, move: s.move, dur: s.dur, desc: s.desc,
        audio: s.audio, loc: s.loc, status: s.status, frame: macFrame(s)
      }))
    }
  }
  async function fromPlainMac(plain, project) {
    const cur = new Map(project.shots.map(s => [s.id, s]))
    const urls = new Map()
    const url = async name => {
      if (!name) return null
      if (!urls.has(name)) {
        const bytes = localMedia.has(name) ? localMedia.get(name)() : await remote.downloadMedia(name)
        const ext = name.split('.').pop()
        urls.set(name, `data:${MIME[ext] || 'application/octet-stream'};base64,${Buffer.from(bytes).toString('base64')}`)
      }
      return urls.get(name)
    }
    const shots = []
    for (const p of plain.shots) {
      const c = cur.get(p.id)
      const frame = cleanFrame(p.frame)
      let images
      if (c && JSON.stringify(macFrame(c)) === JSON.stringify(frame)) {
        images = { photo: c.photo || null, ink: c.ink || null, img: c.img || null }
        if (c.ipadDrawing) { images.ipadDrawing = c.ipadDrawing; images.ipadInkSig = c.ipadInkSig }
      } else {
        images = { photo: await url(frame.photo), ink: await url(frame.ink), img: await url(frame.img) }
        if (frame.drawing && frame.inkSig === frame.ink && images.ink) {
          images.ipadDrawing = Buffer.from(await (async () => {
            const n = frame.drawing
            return localMedia.has(n) ? localMedia.get(n)() : remote.downloadMedia(n)
          })()).toString('base64')
          images.ipadInkSig = inkSig(images.ink)
        }
      }
      const base = { ...(c || {}) }
      delete base.ipadDrawing; delete base.ipadInkSig
      shots.push({ ...base, id: p.id, seqId: p.seqId, type: p.type, framing: p.framing, move: p.move, dur: p.dur,
        desc: p.desc, audio: p.audio, loc: p.loc, status: p.status, ...images })
    }
    const seqs = new Map(project.sequences.map(s => [s.id, s]))
    return {
      ...project,
      title: plain.title,
      aspect: plain.aspect,
      sequences: plain.sequences.map(s => ({ ...(seqs.get(s.id) || {}), id: s.id, title: s.title })),
      shots
    }
  }

  // ——— Remote helpers ———
  async function openRemote() {
    if (!remote) remote = o.makeRemote()
    if (!opened) {
      const acct = await remote.open()
      st.account = acct && (acct.email || acct.name) ? acct : st.account
      opened = true
      remoteMedia = await remote.listMedia()
      await saveState()
    }
  }
  async function readOthers() {
    const list = await remote.listDevices()
    const mine = st.deviceId + '.json'
    const live = new Set()
    for (const f of list) {
      if (f.name === mine) continue
      live.add(f.ref)
      const c = others.get(f.ref)
      if (c && c.stamp === f.stamp) continue
      try {
        const doc = JSON.parse(await remote.readDevice(f.ref))
        if (doc && doc.format === FORMAT) others.set(f.ref, { stamp: f.stamp, doc })
      } catch (_) { /* half-written or foreign file: skip this round */ }
    }
    for (const ref of [...others.keys()]) if (!live.has(ref)) others.delete(ref)
    return [...others.values()].map(x => x.doc)
  }
  async function uploadMissing(names) {
    for (const name of names) {
      if (remoteMedia.has(name) || !MEDIA_NAME.test(name)) continue
      const get = localMedia.get(name)
      if (!get) continue
      await remote.uploadMedia(name, get(), MIME[name.split('.').pop()])
      remoteMedia.add(name)
    }
  }
  async function ensureRemoteMedia(names) {
    // Another device uploads media before it publishes, so anything missing is a listing that is out of date.
    const missing = [...names].filter(n => !remoteMedia.has(n) && !localMedia.has(n))
    if (missing.length) remoteMedia = await remote.listMedia()
    return [...names].every(n => remoteMedia.has(n) || localMedia.has(n))
  }
  async function publish(doc) {
    const text = JSON.stringify({ ...doc, device: st.deviceId, deviceName: o.deviceName || hostname().replace(/\.local$/, ''), app: 'mac', savedAt: Date.now() })
    const sig = JSON.stringify(doc)
    if (sig === lastWritten) return
    await remote.writeDevice(st.deviceId + '.json', text)
    lastWritten = sig
  }

  // ——— One sync pass ———
  async function cycle() {
    if (!st.enabled || !latest) return
    if (running) { again = true; return }
    running = true
    emit({ state: 'syncing', error: null })
    try {
      await openRemote()
      const base = latest
      const plain = toPlainMac(base.project)
      const remoteDocs = await readOthers()

      if (!published) {
        const remoteMerged = merge(remoteDocs)
        if (remoteDocs.length && !isEmptyDoc(remoteMerged)) {
          if (!choice) {
            const rp = toPlain(remoteMerged)
            const newest = remoteDocs.slice().sort((a, b) => (b.savedAt || 0) - (a.savedAt || 0))[0]
            choice = { remoteDoc: remoteMerged, summary: { title: rp.title, shots: rp.shots.length, sequences: rp.sequences.length, device: newest.deviceName || 'another device', savedAt: newest.savedAt || null } }
          }
          emit({ state: 'choose', choice: choice.summary })
          return
        }
        published = null // nothing on Drive yet: this board becomes the first copy
      }

      const mine = snapshot(plain, published, Date.now())
      const merged = merge([mine, ...remoteDocs])
      const mergedPlain = toPlain(merged)
      const need = mediaOf(mergedPlain)
      if (!(await ensureRemoteMedia(need))) { emit({ state: 'ok', note: 'Waiting for images from another device' }); return }
      if (plainKey(mergedPlain) !== plainKey(plain)) {
        const project = await fromPlainMac(mergedPlain, base.project)
        if (latest !== base) { again = true; return }
        const json = JSON.stringify(project)
        const seq = await o.apply(json, base.seq)
        if (seq == null) { again = true; return }
        // The renderer's own save of this board may arrive later; until then this is the local board.
        if (latest === base) latest = { seq, text: json, project }
      }
      await uploadMissing(mediaOf(toPlain(mine)))
      published = merged
      await savePublished()
      await publish(merged)
      st.lastSync = Date.now()
      await saveState()
      emit({ state: 'ok', note: null, choice: null })
    } catch (err) {
      if (err instanceof AuthError) {
        st.enabled = false
        await saveState()
        emit({ state: 'signedOut', error: 'Google sign-in expired. Sign in again to keep syncing.' })
      } else {
        emit({ state: 'error', error: offline(err) ? 'Offline. Changes will sync when you’re back online.' : String(err && err.message || err).slice(0, 200) })
      }
    } finally {
      running = false
      if (again) { again = false; schedule(1000) }
    }
  }
  const offline = err => /fetch failed|ENOTFOUND|ECONNRESET|ETIMEDOUT|EAI_AGAIN|ENETUNREACH|network/i.test(String(err && (err.cause && err.cause.code || err.message)))

  function schedule(ms) {
    clearTimeout(timer)
    timer = setTimeout(() => cycle(), ms)
  }
  function startPolling() {
    clearInterval(pollTimer)
    if (st.enabled) pollTimer = setInterval(() => cycle(), POLL_MS)
  }

  return {
    async init() {
      await fsp.mkdir(o.dir, { recursive: true })
      try { st = { ...st, ...JSON.parse(await fsp.readFile(statePath, 'utf8')) } } catch (_) {}
      try { published = JSON.parse(await fsp.readFile(publishedPath, 'utf8')) } catch (_) { published = null }
      if (!st.deviceId) { st.deviceId = 'mac-' + randomUUID(); await saveState() }
      if (o.forceEnabled) st.enabled = true
      emit({ state: st.enabled ? 'idle' : 'off' })
      startPolling()
    },
    get status() { return status },
    /** Called on every renderer save. */
    onLocalSave(text, seq) {
      try { latest = { seq, text, project: JSON.parse(text) } } catch (_) { return }
      if (st.enabled) schedule(status.state === 'choose' ? 0 : AFTER_SAVE_MS)
    },
    /** Turn sync on (after sign-in) and run the first pass. */
    async enable() {
      st.enabled = true
      opened = false
      await saveState()
      startPolling()
      schedule(0)
    },
    syncNow() { if (st.enabled) schedule(0) },
    /** Answer to "Drive already has a board": 'remote' (use Drive's) or 'local' (replace Drive's). */
    async choose(which) {
      if (!choice || !latest) return
      const c = choice
      choice = null
      if (which === 'remote') {
        await o.backup(latest.text)
        const plain = toPlain(c.remoteDoc)
        await ensureRemoteMedia(mediaOf(plain))
        toPlainMac(latest.project)
        const project = await fromPlainMac(plain, { ...latest.project, shots: [], sequences: [] })
        const json = JSON.stringify(project)
        const seq = await o.apply(json, latest.seq)
        if (seq == null) { choice = c; emit({ state: 'choose', choice: c.summary }); return }
        latest = { seq, text: json, project }
        published = c.remoteDoc
      } else {
        published = takeover(toPlainMac(latest.project), c.remoteDoc, Date.now())
      }
      await savePublished()
      schedule(0)
    },
    async disable() {
      st.enabled = false
      st.account = null
      st.lastSync = null
      published = null
      choice = null
      others.clear()
      remote = null
      opened = false
      lastWritten = ''
      clearInterval(pollTimer)
      await saveState()
      await savePublished()
      emit({ state: 'off', error: null, choice: null, note: null })
    },
    /** Renderer gained focus / woke up. */
    poke() { if (st.enabled && !running) schedule(300) }
  }
}
