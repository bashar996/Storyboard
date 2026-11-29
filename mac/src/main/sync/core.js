// Docboard sync format, shared with the iPad app (ipad/Docboard/Sources/SyncCore.swift — keep the two in step).
//
// Every device writes only its own file, devices/<deviceId>.json, so two devices can never overwrite
// each other. Each value is a register { v, t } (t = ms since 1970 when it last changed on any device).
// Merging all device files keeps the newest register per field, so edits to different fields of the
// same shot both survive; the same field edited on two devices keeps the newer edit.
// Deleted shots and sequences leave a tombstone in `deleted` ({ id: t }); an entity is alive while one
// of its fields is newer than its tombstone. Images and drawings live in media/<sha256>.<ext>, never
// change, and are referenced by name.
//
// A "plain" board is the app-neutral shape both apps convert to and from:
//   { title, aspect, sequences:[{id,title}], shots:[{id, seqId, type, framing, move, dur, desc, audio, loc, status,
//     frame:{ photo?, ink?, img?, drawing?, inkSig? }}] }
// frame.drawing is an iPad PencilKit drawing; it is only valid while frame.inkSig === frame.ink (the Mac
// edits ink as a PNG and drops the drawing).

export const FORMAT = 'docboard.sync'
export const VERSION = 1
export const SHOT_FIELDS = ['seqId', 'type', 'framing', 'move', 'dur', 'desc', 'audio', 'loc', 'status', 'frame']
export const FRAME_KEYS = ['photo', 'ink', 'img', 'drawing', 'inkSig']
const BOARD_KEYS = ['title', 'aspect', 'seqOrder', 'shotOrder']
const SHOT_DEFAULTS = { seqId: '', type: 'B-roll', framing: 'WS', move: 'Static', dur: 5, desc: '', audio: '', loc: '', status: 'Planned', frame: {} }

export function emptyDoc() {
  return { format: FORMAT, version: VERSION, board: {}, sequences: {}, shots: {}, deleted: {} }
}

/** Frame with only the keys that are set, in a fixed order. */
export function cleanFrame(f) {
  const out = {}
  for (const k of FRAME_KEYS) if (f && typeof f[k] === 'string' && f[k]) out[k] = f[k]
  return out
}

/** Canonical text of a value; equality and tie-breaks use it (SyncCore.swift computes the same). */
export function key(v) {
  if (Array.isArray(v)) return v.join('\u0001')
  if (v && typeof v === 'object') return FRAME_KEYS.map(k => v[k] || '').join('\u0001')
  if (typeof v === 'number') return String(v)
  return v == null ? '' : String(v)
}
const same = (a, b) => key(a) === key(b)

/** The newer of two registers (ties go to the larger canonical value, so every device picks the same one). */
function pick(a, b) {
  if (!a) return b
  if (!b) return a
  if (a.t !== b.t) return a.t > b.t ? a : b
  return key(a.v) >= key(b.v) ? a : b
}

function maxT(entity) {
  let m = -Infinity
  for (const r of Object.values(entity || {})) if (r && r.t > m) m = r.t
  return m
}

/**
 * This device's document: the local board, with each register keeping its time from `prev` (the last
 * document this device published) when its value hasn't changed, and getting `now` when it has.
 * Entities that were in `prev` but are gone locally get a tombstone.
 */
export function snapshot(plain, prev, now) {
  prev = prev || emptyDoc()
  const pb = prev.board || {}, ps = prev.sequences || {}, pt = prev.shots || {}
  const reg = (old, v) => (old && same(old.v, v) ? old : { v, t: now })
  const doc = emptyDoc()
  doc.deleted = { ...(prev.deleted || {}) }
  doc.board.title = reg(pb.title, String(plain.title || ''))
  doc.board.aspect = reg(pb.aspect, String(plain.aspect || '16:9'))
  doc.board.seqOrder = reg(pb.seqOrder, plain.sequences.map(s => s.id))
  doc.board.shotOrder = reg(pb.shotOrder, plain.shots.map(s => s.id))
  for (const s of plain.sequences) {
    doc.sequences[s.id] = { title: reg(ps[s.id] && ps[s.id].title, String(s.title || '')) }
  }
  for (const s of plain.shots) {
    const old = pt[s.id] || {}
    const e = {}
    for (const f of SHOT_FIELDS) {
      const v = f === 'frame' ? cleanFrame(s.frame) : f === 'dur' ? Number(s.dur) || 0 : String(s[f] == null ? '' : s[f])
      e[f] = reg(old[f], v)
    }
    doc.shots[s.id] = e
  }
  for (const id of Object.keys(ps)) if (!doc.sequences[id]) doc.deleted[id] = now
  for (const id of Object.keys(pt)) if (!doc.shots[id]) doc.deleted[id] = now
  return doc
}

/**
 * Snapshot for "replace Drive with this device's board": every value is new, and everything else on
 * Drive is deleted.
 */
export function takeover(plain, remote, now) {
  const doc = snapshot(plain, null, now)
  for (const id of Object.keys(remote.sequences || {})) if (!doc.sequences[id]) doc.deleted[id] = now
  for (const id of Object.keys(remote.shots || {})) if (!doc.shots[id]) doc.deleted[id] = now
  for (const [id, t] of Object.entries(remote.deleted || {})) if (!(id in doc.deleted) && !doc.shots[id] && !doc.sequences[id]) doc.deleted[id] = t
  return doc
}

/**
 * Merged order: the newest order register, then ids only other devices know about, each placed after
 * the nearest id that comes before it in that device's order.
 */
function mergeOrder(regs, alive) {
  let win = null
  for (const r of regs) win = pick(win, r)
  const out = []
  const seen = new Set()
  for (const id of (win ? win.v : [])) if (alive.has(id) && !seen.has(id)) { out.push(id); seen.add(id) }
  const rest = regs.filter(r => r !== win).sort((a, b) => b.t - a.t || (key(b.v) > key(a.v) ? 1 : -1))
  for (const r of rest) {
    const ids = r.v
    ids.forEach((id, i) => {
      if (!alive.has(id) || seen.has(id)) return
      let at = -1
      for (let j = i - 1; j >= 0; j--) { const p = out.indexOf(ids[j]); if (p >= 0) { at = p + 1; break } }
      if (at < 0) {
        for (let j = i + 1; j < ids.length; j++) { const p = out.indexOf(ids[j]); if (p >= 0) { at = p; break } }
      }
      if (at < 0) at = out.length
      out.splice(at, 0, id)
      seen.add(id)
    })
  }
  for (const id of alive) if (!seen.has(id)) { out.push(id); seen.add(id) }
  return { v: out, t: win ? win.t : 0 }
}

/** Merge device documents (any order; the result is the same on every device). */
export function merge(docs) {
  docs = docs.filter(d => d && d.format === FORMAT)
  const out = emptyDoc()
  for (const d of docs) {
    for (const k of BOARD_KEYS) if (k !== 'seqOrder' && k !== 'shotOrder') out.board[k] = pick(out.board[k], d.board && d.board[k])
    for (const [id, t] of Object.entries(d.deleted || {})) if (!(out.deleted[id] >= t)) out.deleted[id] = t
    for (const kind of ['sequences', 'shots']) {
      for (const [id, e] of Object.entries(d[kind] || {})) {
        const cur = out[kind][id] || (out[kind][id] = {})
        for (const [f, r] of Object.entries(e || {})) if (r && typeof r.t === 'number') cur[f] = pick(cur[f], r)
      }
    }
  }
  for (const kind of ['sequences', 'shots']) {
    for (const id of Object.keys(out[kind])) {
      const dead = out.deleted[id]
      if (dead != null && maxT(out[kind][id]) <= dead) delete out[kind][id]
    }
  }
  const orders = k => docs.map(d => d.board && d.board[k]).filter(r => r && Array.isArray(r.v))
  out.board.seqOrder = mergeOrder(orders('seqOrder'), new Set(Object.keys(out.sequences)))
  out.board.shotOrder = mergeOrder(orders('shotOrder'), new Set(Object.keys(out.shots)))
  return out
}

/** Plain board from a (merged) document. */
export function toPlain(doc) {
  const b = doc.board || {}
  const sequences = (b.seqOrder ? b.seqOrder.v : Object.keys(doc.sequences))
    .filter(id => doc.sequences[id])
    .map(id => ({ id, title: doc.sequences[id].title ? doc.sequences[id].title.v : '' }))
  const seqIds = new Set(sequences.map(s => s.id))
  const shots = (b.shotOrder ? b.shotOrder.v : Object.keys(doc.shots)).filter(id => doc.shots[id]).map(id => {
    const e = doc.shots[id]
    const s = { id }
    for (const f of SHOT_FIELDS) s[f] = e[f] ? e[f].v : SHOT_DEFAULTS[f]
    s.frame = cleanFrame(s.frame)
    if (!seqIds.has(s.seqId) && sequences.length) s.seqId = sequences[0].id
    return s
  })
  return { title: b.title ? b.title.v : '', aspect: b.aspect ? b.aspect.v : '16:9', sequences, shots }
}

/** Canonical text of a plain board, for "did anything change?". */
export function plainKey(p) {
  return JSON.stringify([p.title, p.aspect, p.sequences.map(s => [s.id, s.title]),
    p.shots.map(s => [s.id, ...SHOT_FIELDS.map(f => key(f === 'frame' ? cleanFrame(s.frame) : s[f]))])])
}

/** Media names a plain board refers to. */
export function mediaOf(p) {
  const set = new Set()
  for (const s of p.shots) for (const k of ['photo', 'ink', 'img', 'drawing']) if (s.frame && s.frame[k]) set.add(s.frame[k])
  return set
}

/** Whether a document has any board content. */
export function isEmptyDoc(d) {
  return !d || (!Object.keys(d.shots || {}).length && Object.keys(d.sequences || {}).length <= 1 && !(d.board && d.board.title && d.board.title.v))
}

export const MEDIA_NAME = /^[0-9a-f]{64}\.(jpg|png|pkdrawing)$/
export const MIME = { jpg: 'image/jpeg', png: 'image/png', pkdrawing: 'application/octet-stream' }
