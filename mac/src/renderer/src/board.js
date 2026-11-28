// Board data helpers shared by load, import and export. The on-disk / backup format is the
// web prototype's: { title, aspect, sequences:[{id,title}], shots:[{id, seqId, type, framing,
// move, dur, desc, audio, loc, status, photo, ink, img}] } with images as data URLs.

export const ASPECTS = { '16:9': 16 / 9, '1.85:1': 1.85, '2.39:1': 2.39, '4:3': 4 / 3, '9:16': 9 / 16 }

export function uid() { return 'x' + Math.random().toString(36).slice(2, 10) }

const str = v => (typeof v === 'string' ? v : v == null ? '' : String(v))
const img = v => (typeof v === 'string' && v ? v : null)

/** Validate and fill in a board read from disk or a backup. Throws if it isn't a board. */
export function normalizeBoard(p) {
  if (!p || typeof p !== 'object' || !Array.isArray(p.sequences) || !Array.isArray(p.shots)) throw new Error('Not a storyboard')
  const sequences = p.sequences.filter(s => s && typeof s === 'object').map(s => ({ ...s, id: s.id ? String(s.id) : uid(), title: str(s.title) }))
  if (!sequences.length) sequences.push({ id: uid(), title: 'Sequence 1' })
  const shots = p.shots.filter(s => s && typeof s === 'object').map(s => {
    const ink = img(s.ink), im = img(s.img)
    let photo = img(s.photo)
    // Old boards: an img without ink is the photo.
    if (!photo && im && !ink) photo = im
    const dur = Math.max(0, Math.min(36000, Math.round(Number(s.dur) || 0)))
    return {
      ...s,
      id: s.id ? String(s.id) : uid(),
      seqId: s.seqId ? String(s.seqId) : sequences[0].id,
      type: str(s.type) || 'B-roll',
      framing: str(s.framing) || 'WS',
      move: str(s.move) || 'Static',
      dur,
      desc: str(s.desc),
      audio: str(s.audio),
      loc: str(s.loc),
      status: str(s.status) || 'Planned',
      photo,
      ink,
      img: im
    }
  })
  return {
    ...p,
    title: str(p.title),
    aspect: ASPECTS[p.aspect] ? p.aspect : '16:9',
    sequences,
    shots
  }
}

export function backupName(p) {
  return ((p.title || 'storyboard').replace(/[^\w\- ]+/g, '').trim() || 'storyboard') + '.storyboard.json'
}
