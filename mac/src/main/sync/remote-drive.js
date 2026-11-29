// The Google Drive sync remote (Drive REST v3, scope drive.file: Docboard only sees the files it made).
//   My Drive/Docboard/            folder, appProperties.docboard = "root"
//     devices/<deviceId>.json    one per Mac or iPad
//     media/<sha256>.<ext>       stills, ink and drawings (never change once uploaded)
import { randomBytes } from 'node:crypto'

const API = 'https://www.googleapis.com/drive/v3'
const UPLOAD = 'https://www.googleapis.com/upload/drive/v3'
const FOLDER = 'application/vnd.google-apps.folder'

export class AuthError extends Error {}

const q = s => s.replace(/\\/g, '\\\\').replace(/'/g, "\\'")
const sleep = ms => new Promise(r => setTimeout(r, ms))

export function driveRemote(auth) {
  let ids = null // { root, devices, media }
  const deviceIds = new Map() // name -> file id
  const mediaIds = new Map() // name -> file id

  async function req(method, url, { body, headers = {}, expect = 'json' } = {}) {
    for (let attempt = 0; ; attempt++) {
      const token = await auth.token()
      let res
      try {
        res = await fetch(url, { method, body, headers: { Authorization: `Bearer ${token}`, ...headers } })
      } catch (err) {
        if (attempt < 3) { await sleep(500 * 2 ** attempt); continue }
        throw err
      }
      if (res.status === 401 && attempt === 0) { auth.expire(); continue }
      if (res.status === 401) throw new AuthError('Google sign-in expired')
      if ((res.status === 429 || res.status >= 500 || res.status === 403) && attempt < 4) {
        const text = res.status === 403 ? await res.text() : ''
        if (res.status !== 403 || /rateLimit|userRateLimit/i.test(text)) { await sleep(800 * 2 ** attempt + Math.random() * 400); continue }
        throw new Error(`Drive ${res.status}: ${text.slice(0, 300)}`)
      }
      if (!res.ok) throw new Error(`Drive ${res.status}: ${(await res.text()).slice(0, 300)}`)
      if (expect === 'json') return res.json()
      if (expect === 'bytes') return Buffer.from(await res.arrayBuffer())
      if (expect === 'text') return res.text()
      return res
    }
  }

  async function list(query, fields = 'id,name,modifiedTime,version,createdTime') {
    const out = []
    let page = ''
    do {
      const u = new URL(API + '/files')
      u.searchParams.set('q', query)
      u.searchParams.set('fields', `nextPageToken,files(${fields})`)
      u.searchParams.set('pageSize', '1000')
      u.searchParams.set('spaces', 'drive')
      if (page) u.searchParams.set('pageToken', page)
      const r = await req('GET', u.toString())
      out.push(...(r.files || []))
      page = r.nextPageToken || ''
    } while (page)
    return out
  }

  const oldest = files => files.slice().sort((a, b) => String(a.createdTime).localeCompare(String(b.createdTime)))[0]

  async function folder(name, parent, role) {
    const query = parent
      ? `'${q(parent)}' in parents and mimeType='${FOLDER}' and name='${q(name)}' and trashed=false`
      : `mimeType='${FOLDER}' and appProperties has { key='docboard' and value='${role}' } and trashed=false`
    const found = await list(query)
    if (found.length) return oldest(found).id
    const meta = { name, mimeType: FOLDER, appProperties: { docboard: role } }
    if (parent) meta.parents = [parent]
    const r = await req('POST', API + '/files?fields=id', { body: JSON.stringify(meta), headers: { 'Content-Type': 'application/json; charset=UTF-8' } })
    return r.id
  }

  async function create(name, parent, bytes, mime) {
    const meta = JSON.stringify({ name, parents: [parent] })
    if (bytes.length > 4 * 1024 * 1024) {
      const start = await req('POST', UPLOAD + '/files?uploadType=resumable&fields=id', {
        body: meta, expect: 'raw',
        headers: { 'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': mime, 'X-Upload-Content-Length': String(bytes.length) }
      })
      const loc = start.headers.get('location')
      if (!loc) throw new Error('Drive upload did not start')
      return req('PUT', loc, { body: bytes, headers: { 'Content-Type': mime } })
    }
    const boundary = 'docboard' + randomBytes(12).toString('hex')
    const body = Buffer.concat([
      Buffer.from(`--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${meta}\r\n--${boundary}\r\nContent-Type: ${mime}\r\n\r\n`),
      Buffer.from(bytes),
      Buffer.from(`\r\n--${boundary}--`)
    ])
    return req('POST', UPLOAD + '/files?uploadType=multipart&fields=id', { body, headers: { 'Content-Type': `multipart/related; boundary=${boundary}` } })
  }

  return {
    kind: 'drive',
    async open() {
      const root = await folder('Docboard', null, 'root')
      const [devices, media] = await Promise.all([folder('devices', root, 'devices'), folder('media', root, 'media')])
      ids = { root, devices, media }
      const about = await req('GET', API + '/about?fields=user(displayName,emailAddress)')
      return { email: about.user && about.user.emailAddress, name: about.user && about.user.displayName }
    },
    async listDevices() {
      const files = await list(`'${q(ids.devices)}' in parents and trashed=false`)
      files.sort((a, b) => String(a.createdTime).localeCompare(String(b.createdTime)))
      const out = []
      const seen = new Set()
      for (const f of files) {
        // Two files with one name (both created at once): the older one is the real one.
        if (!f.name.endsWith('.json') || seen.has(f.name)) continue
        seen.add(f.name)
        deviceIds.set(f.name, f.id)
        out.push({ name: f.name, ref: f.id, stamp: `${f.modifiedTime}:${f.version}` })
      }
      return out
    },
    readDevice: ref => req('GET', `${API}/files/${encodeURIComponent(ref)}?alt=media`, { expect: 'text' }),
    async writeDevice(name, text) {
      let id = deviceIds.get(name)
      if (!id) {
        const found = await list(`'${q(ids.devices)}' in parents and name='${q(name)}' and trashed=false`)
        if (found.length) id = oldest(found).id
      }
      const bytes = Buffer.from(text, 'utf8')
      if (id) {
        await req('PATCH', `${UPLOAD}/files/${encodeURIComponent(id)}?uploadType=media&fields=id`, { body: bytes, headers: { 'Content-Type': 'application/json' } })
      } else {
        const r = await create(name, ids.devices, bytes, 'application/json')
        id = r.id
      }
      deviceIds.set(name, id)
    },
    async listMedia() {
      const files = await list(`'${q(ids.media)}' in parents and trashed=false`, 'id,name')
      for (const f of files) if (!mediaIds.has(f.name)) mediaIds.set(f.name, f.id)
      return new Set(mediaIds.keys())
    },
    async uploadMedia(name, bytes, mime) {
      if (mediaIds.has(name)) return
      const found = await list(`'${q(ids.media)}' in parents and name='${q(name)}' and trashed=false`, 'id,name')
      if (found.length) { mediaIds.set(name, found[0].id); return }
      const r = await create(name, ids.media, bytes, mime)
      mediaIds.set(name, r.id)
    },
    async downloadMedia(name) {
      let id = mediaIds.get(name)
      if (!id) {
        const found = await list(`'${q(ids.media)}' in parents and name='${q(name)}' and trashed=false`, 'id,name')
        if (!found.length) throw new Error('Missing media ' + name)
        id = found[0].id
        mediaIds.set(name, id)
      }
      return req('GET', `${API}/files/${encodeURIComponent(id)}?alt=media`, { expect: 'bytes' })
    }
  }
}
