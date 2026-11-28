// "Export for Claude Design": a folder that hands a storyboard (or part of it) to a Claude Design
// project. Same package as the iPad app (ipad/Docboard/Sources/DesignExport.swift): README.md (the
// brief), storyboard.json, contact sheet(s), and per shot `Sxx-yy_frame.jpg` (as on the board),
// `Sxx-yy_still.*` (original still) and `Sxx-yy_sketch.png` (drawing only, when drawn over a still).
// Keep the two in step.
import { ASPECTS } from './board'

export const FORMAT = 'docboard.claude-design'

const FRAMING_NAMES = {
  EWS: 'extreme wide shot', WS: 'wide shot', MS: 'medium shot', MCU: 'medium close-up', CU: 'close-up',
  ECU: 'extreme close-up', Aerial: 'aerial', POV: 'point-of-view shot', Insert: 'insert (detail shot)'
}
const FRAMINGS = ['EWS', 'WS', 'MS', 'MCU', 'CU', 'ECU', 'Aerial', 'POV', 'Insert']
const STATUS_LABEL = { Planned: 'Planned', Captured: 'Captured', Clearance: 'Needs clearance' }
const PAPER = '#FBF9F4'

const pad2 = n => String(n).padStart(2, '0')
export function fmt(s) {
  s = Math.max(0, Math.round(s || 0))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = String(s % 60).padStart(2, '0')
  return h ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`
}
const framingName = f => FRAMING_NAMES[f] || f
const statusLabel = s => STATUS_LABEL[s] || s
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`

export function frameSize(aspect) {
  const a = ASPECTS[aspect] || 16 / 9
  return a >= 1 ? { W: 1440, H: Math.round(1440 / a) } : { W: Math.round(1440 * a), H: 1440 }
}

/** Numbers, timecodes and durations for the whole board. */
export function layout(p) {
  let tc = 0
  const seqs = p.sequences.map((sq, si) => {
    let dur = 0
    const shots = p.shots.filter(s => s.seqId === sq.id).map((s, i) => {
      const info = { shot: s, num: `${si + 1}.${i + 1}`, key: `S${pad2(si + 1)}-${pad2(i + 1)}`, tcIn: tc }
      tc += s.dur || 0; dur += s.dur || 0
      return info
    })
    return { seq: sq, num: pad2(si + 1), title: sq.title || 'Untitled', shots, dur }
  })
  return { seqs, total: tc, count: p.shots.length }
}

/** scope: { kind: 'film' } | { kind: 'sequences', ids: [...] } | { kind: 'shot', id } */
export function select(p, scope) {
  const L = layout(p)
  let picked = []
  if (scope.kind === 'film') picked = L.seqs.map(sq => ({ sq, shots: sq.shots }))
  else if (scope.kind === 'sequences') picked = L.seqs.filter(sq => scope.ids.includes(sq.seq.id)).map(sq => ({ sq, shots: sq.shots }))
  else for (const sq of L.seqs) { const s = sq.shots.find(x => x.shot.id === scope.id); if (s) picked = [{ sq, shots: [s] }] }
  const shots = picked.flatMap(x => x.shots)
  return {
    L, picked, shotCount: shots.length,
    runtime: shots.reduce((a, s) => a + (s.shot.dur || 0), 0),
    frames: shots.filter(s => s.shot.img || s.shot.photo || s.shot.ink).length,
    stills: shots.filter(s => s.shot.photo).length
  }
}

export function scopeLabel(p, scope) {
  const L = layout(p)
  if (scope.kind === 'film') return 'the whole film'
  if (scope.kind === 'shot') { for (const sq of L.seqs) for (const s of sq.shots) if (s.shot.id === scope.id) return 'shot ' + s.num; return 'one shot' }
  const picked = L.seqs.filter(sq => scope.ids.includes(sq.seq.id))
  if (picked.length === L.seqs.length) return 'the whole film'
  const names = picked.map(sq => `SEQ ${sq.num} “${sq.title}”`)
  return names.length <= 1 ? names.join('') : names.slice(0, -1).join(', ') + ' and ' + names[names.length - 1]
}

export function folderName(p, scope) {
  const L = layout(p)
  let part = ''
  if (scope.kind === 'sequences') {
    const nums = L.seqs.filter(sq => scope.ids.includes(sq.seq.id)).map(sq => sq.num)
    if (nums.length < L.seqs.length) part = ' - SEQ ' + nums.join('+')
  } else if (scope.kind === 'shot') {
    for (const sq of L.seqs) for (const s of sq.shots) if (s.shot.id === scope.id) part = ' - Shot ' + s.num
  }
  const raw = (p.title || 'Storyboard') + part + ' - Claude Design'
  return raw.replace(/[^\p{L}\p{N} \-_.+]/gu, '').trim() || 'Storyboard - Claude Design'
}

const frameKind = s => (s.ink && s.photo ? 'sketch over still' : s.ink ? 'sketch' : s.photo || s.img ? 'still' : 'none')

// ——— Brief ———

export function readme(p, sel, entries, sheets, scope, direction) {
  const title = p.title || 'Untitled documentary'
  const { W, H } = frameSize(p.aspect)
  const isFilm = sel.shotCount === sel.L.count
  const o = []
  o.push(`# ${title} — storyboard for Claude Design`, '')
  o.push(`This folder is a documentary storyboard exported from Docboard. It covers **${scopeLabel(p, scope)}**: ${plural(sel.shotCount, 'shot')}, ${fmt(sel.runtime)} of screen time${isFilm ? '' : ` (the full film runs ${fmt(sel.L.total)} across ${plural(sel.L.seqs.length, 'sequence')})`}.`)
  o.push('Use it to design the film: the shot order, durations, framing and sketches below are the director’s plan.')
  const dir = (direction || '').trim()
  if (dir) o.push('', '## Direction from the filmmaker', '', dir.split('\n').map(l => '> ' + l).join('\n'))
  o.push('', '## The film', '')
  o.push(`- **Title:** ${title}`)
  o.push(`- **Frame aspect:** ${p.aspect} — every frame image is ${W}×${H} px. Keep this aspect for all picture.`)
  o.push(`- **Runtime of this selection:** ${fmt(sel.runtime)} (${sel.runtime} s)` + (isFilm ? '' : ` · full film ${fmt(sel.L.total)}`))
  o.push('- **Structure:** ' + sel.picked.map(({ sq, shots }) => `SEQ ${sq.num} “${sq.title}” (${plural(shots.length, 'shot')})`).join(' → '))
  o.push(`- **Frames:** ${sel.frames} of ${sel.shotCount} shots have a frame image; ${sel.stills} include an original still.`)
  o.push('', '## How to read the files', '')
  if (sheets.length) o.push(`- \`${sheets.join('`, `')}\` — every shot in film order on one page${sheets.length > 1 ? ' per sheet' : ''}. Start here to see the flow.`)
  o.push(`- \`Sxx-yy_frame.jpg\` — the frame for shot x.y exactly as it looks on the board, cropped to ${p.aspect}. If it contains drawing, that is the director’s hand sketch: treat it as intent for composition, subject placement, eyelines and movement (arrows), not as finished artwork.`)
  o.push('- `Sxx-yy_still.jpg` — the original still, uncropped (only when the shot has one). Depending on the shot it is a location recce photo, a frame from captured footage, or the archival image itself.')
  o.push('- `Sxx-yy_sketch.png` — only the hand-drawn layer on a transparent background, for shots where the director drew over a still (framing marks, arrows, notes).')
  o.push('- `storyboard.json` — the same information, machine-readable.')
  o.push('- Shots marked **no frame yet** have no image: design them from the written description.')
  o.push('', 'File names use `S<sequence>-<shot>`: shot 2.3 is `S02-03`.', '')
  o.push('## Vocabulary', '')
  o.push('- **Footage types:** Interview = sit-down interview · B-roll = supporting footage of places, objects and action · Archival = existing footage or photos from an archive · Vérité = observational, unstaged filming · Re-creation = staged reconstruction of past events · Graphic = motion graphics, maps, titles or animation.')
  o.push('- **Framing:** ' + FRAMINGS.map(f => `${f} = ${FRAMING_NAMES[f]}`).join(' · ') + '.')
  o.push('- **Camera moves:** Static, Pan, Tilt, Dolly, Handheld, Gimbal, Drone, Zoom.')
  o.push('- **Status:** Planned = not filmed yet · Captured = footage exists (a still is likely a real frame) · Needs clearance = archival material whose rights are still pending.')
  o.push('- **Sound** lines use script shorthand: V.O. = voice-over, SFX = sound effects, Sync = on-camera sound, NARRATOR = narration.')
  o.push('', '## Shot list')
  for (const { sq, shots } of sel.picked) {
    const dur = shots.reduce((a, s) => a + (s.shot.dur || 0), 0)
    o.push('', `### SEQ ${sq.num} — ${sq.title}`, '')
    o.push(`${plural(shots.length, 'shot')} · ${fmt(dur)}${shots.length < sq.shots.length ? ` (of ${sq.shots.length} shots, ${fmt(sq.dur)} in this sequence)` : ''}`)
    for (const e of entries.filter(x => x.sq === sq)) {
      const s = e.info.shot, d = s.dur || 0
      o.push('', `#### Shot ${e.info.num} · ${fmt(e.info.tcIn)}–${fmt(e.info.tcIn + d)} · ${d} s`, '')
      o.push(`- **Type:** ${s.type} · **Framing:** ${s.framing} (${framingName(s.framing)}) · **Move:** ${s.move} · **Status:** ${statusLabel(s.status)}`)
      if (s.loc) o.push(`- **Location / source:** ${s.loc}`)
      o.push('- **Picture:** ' + (s.desc || '_(no description)_'))
      if (s.audio) o.push(`- **Sound:** ${s.audio}`)
      const files = []
      if (e.frame) files.push(`\`${e.frame}\` (${e.kind})`)
      if (e.still) files.push(`\`${e.still}\` (original still)`)
      if (e.sketch) files.push(`\`${e.sketch}\` (drawing only)`)
      o.push('- **Frame:** ' + (files.length ? files.join(' · ') : 'no frame yet'))
    }
  }
  o.push('', '## Notes for designing', '')
  o.push('- Shot order and durations are the edit: keep them unless the direction above says otherwise.')
  o.push('- Timecodes are positions in the full film (m:ss), so an excerpt keeps its place in the story.')
  o.push('- Sketches are rough on purpose. Match their composition and intent; take colour, texture and detail from the stills and descriptions.', '')
  return o.join('\n')
}

export function manifest(p, sel, entries, sheets, scope, direction) {
  const { W, H } = frameSize(p.aspect)
  const kind = scope.kind === 'shot' ? 'shot' : sel.shotCount === sel.L.count ? 'film' : 'sequences'
  const dir = (direction || '').trim()
  const sortKeys = v => Array.isArray(v) ? v.map(sortKeys) : v && typeof v === 'object'
    ? Object.keys(v).sort().reduce((o, k) => { if (v[k] !== undefined) o[k] = sortKeys(v[k]); return o }, {}) : v
  return JSON.stringify(sortKeys({
    format: FORMAT, version: 1, exportedAt: new Date().toISOString().replace(/\.\d+Z$/, 'Z'),
    film: { title: p.title, aspect: p.aspect, frameWidth: W, frameHeight: H, runtime: sel.L.total, sequenceCount: sel.L.seqs.length, shotCount: sel.L.count },
    scope: { kind, label: scopeLabel(p, scope), runtime: sel.runtime, shotCount: sel.shotCount },
    direction: dir || undefined,
    contactSheets: sheets,
    sequences: sel.picked.map(({ sq, shots }) => ({
      number: sq.num, title: sq.title, duration: shots.reduce((a, s) => a + (s.shot.dur || 0), 0),
      shots: entries.filter(e => e.sq === sq).map(e => {
        const s = e.info.shot, d = s.dur || 0
        return {
          number: e.info.num, id: s.id, file: e.info.key, tcIn: e.info.tcIn, tcOut: e.info.tcIn + d,
          timecode: `${fmt(e.info.tcIn)}–${fmt(e.info.tcIn + d)}`, duration: d,
          type: s.type, framing: s.framing, framingName: framingName(s.framing), move: s.move, status: statusLabel(s.status),
          location: s.loc || '', picture: s.desc || '', sound: s.audio || '',
          frame: { kind: e.kind, image: e.frame, still: e.still, sketch: e.sketch }
        }
      })
    }))
  }), null, 2)
}

// ——— Images ———

function loadImg(src) { return new Promise((res, rej) => { const im = new Image(); im.onload = () => res(im); im.onerror = rej; im.src = src }) }
function cover(ctx, im, x0, y0, W, H) { const r = Math.max(W / im.width, H / im.height), w = im.width * r, h = im.height * r; ctx.drawImage(im, x0 + (W - w) / 2, y0 + (H - h) / 2, w, h) }
function canvas(W, H) { const c = document.createElement('canvas'); c.width = W; c.height = H; return c }
async function bytesOf(c, type, q) {
  const blob = await new Promise(r => c.toBlob(r, type, q))
  return new Uint8Array(await blob.arrayBuffer())
}
function dataURLBytes(u) {
  const i = u.indexOf(','), meta = u.slice(5, i), body = u.slice(i + 1)
  const bin = meta.endsWith(';base64') ? atob(body) : decodeURIComponent(body)
  const out = new Uint8Array(bin.length); for (let k = 0; k < bin.length; k++) out[k] = bin.charCodeAt(k)
  return { bytes: out, mime: meta.split(';')[0] }
}
const extFor = mime => ({ 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/gif': 'gif' }[mime] || 'jpg')

/** Paper + cover-fit photo + ink at the board's frame size: the frame as seen on the board. */
async function renderFrame(s, W, H) {
  const c = canvas(W, H), x = c.getContext('2d')
  x.fillStyle = PAPER; x.fillRect(0, 0, W, H)
  const base = s.photo || (!s.ink ? s.img : null)
  if (base) cover(x, await loadImg(base), 0, 0, W, H)
  if (s.ink) x.drawImage(await loadImg(s.ink), 0, 0, W, H)
  else if (!base && s.img) cover(x, await loadImg(s.img), 0, 0, W, H)
  return c
}

async function renderInk(s, W, H) {
  const c = canvas(W, H)
  c.getContext('2d').drawImage(await loadImg(s.ink), 0, 0, W, H)
  return c
}

async function contactSheets(p, entries, frames, scope) {
  const ratio = ASPECTS[p.aspect] || 16 / 9
  const cols = ratio < 1 ? 6 : ratio > 2 ? 3 : 4
  const perPage = cols * (ratio < 1 ? 3 : 6)
  const cellW = ratio < 1 ? 300 : ratio > 2 ? 560 : 440
  const imgH = Math.round(cellW / ratio), labelH = 86, gap = 24, margin = 40, headerH = 96
  const ink = '#1C1B19', ink3 = '#736E66', accent = '#CC5429'
  try { await Promise.all(["500 40px 'Newsreader'", "italic 400 40px 'Newsreader'", "500 16px 'JetBrains Mono'", "600 17px 'JetBrains Mono'", "500 16px 'Hanken Grotesk'"].map(f => document.fonts.load(f))) } catch (_) {}
  const pages = []
  for (let i = 0; i < entries.length; i += perPage) pages.push(entries.slice(i, i + perPage))
  const out = []
  for (let pi = 0; pi < pages.length; pi++) {
    const page = pages[pi], rows = Math.ceil(page.length / cols)
    const Wc = margin * 2 + cols * cellW + (cols - 1) * gap
    const Hc = margin * 2 + headerH + rows * (imgH + labelH) + (rows - 1) * gap
    const c = canvas(Wc, Hc), x = c.getContext('2d')
    x.fillStyle = '#F4F1EA'; x.fillRect(0, 0, Wc, Hc)
    x.textBaseline = 'top'
    x.fillStyle = ink; x.font = "500 40px 'Newsreader', serif"; x.fillText(p.title || 'Untitled documentary', margin, margin)
    x.fillStyle = ink3; x.font = "500 16px 'JetBrains Mono', monospace"
    x.letterSpacing = '1.2px'
    x.fillText(`${scopeLabel(p, scope).toUpperCase()} · ${p.aspect}` + (pages.length > 1 ? ` · SHEET ${pi + 1} OF ${pages.length}` : ''), margin, margin + 56)
    x.letterSpacing = '0px'
    for (let i = 0; i < page.length; i++) {
      const e = page[i], s = e.info.shot
      const cx = margin + (i % cols) * (cellW + gap), cy = margin + headerH + Math.floor(i / cols) * (imgH + labelH + gap)
      const fc = frames.get(e)
      if (fc) x.drawImage(fc, cx, cy, cellW, imgH)
      else {
        x.fillStyle = '#E6E1D6'; x.fillRect(cx, cy, cellW, imgH)
        x.textAlign = 'center'; x.fillStyle = ink3
        x.font = "italic 400 40px 'Newsreader', serif"; x.fillText(s.framing, cx + cellW / 2, cy + imgH / 2 - 34)
        x.font = "600 12px 'JetBrains Mono', monospace"; x.letterSpacing = '1.4px'; x.fillText('NO FRAME YET', cx + cellW / 2, cy + imgH / 2 + 14); x.letterSpacing = '0px'
        x.textAlign = 'left'
      }
      x.strokeStyle = 'rgba(28,27,25,.18)'; x.lineWidth = 1; x.strokeRect(cx + 0.5, cy + 0.5, cellW - 1, imgH - 1)
      x.fillStyle = accent; x.font = "600 17px 'JetBrains Mono', monospace"; x.fillText(e.info.num, cx, cy + imgH + 10)
      const nw = x.measureText(e.info.num).width
      x.fillStyle = ink3; x.font = "500 14px 'JetBrains Mono', monospace"
      fitText(x, `   ${fmt(e.info.tcIn)} · ${s.dur || 0}s · ${s.framing} · ${s.move} · ${s.type}`, cx + nw, cy + imgH + 12, cellW - nw)
      x.fillStyle = ink; x.font = "500 16px 'Hanken Grotesk', sans-serif"
      wrapText(x, s.desc || '—', cx, cy + imgH + 36, cellW, 22, 2)
    }
    const name = pages.length === 1 ? 'contact-sheet.jpg' : `contact-sheet-${pi + 1}.jpg`
    out.push({ name, data: await bytesOf(c, 'image/jpeg', 0.86) })
  }
  return out
}

function fitText(x, t, px, py, maxW) {
  if (x.measureText(t).width <= maxW) { x.fillText(t, px, py); return }
  while (t.length > 1 && x.measureText(t + '…').width > maxW) t = t.slice(0, -1)
  x.fillText(t + '…', px, py)
}
function wrapText(x, t, px, py, maxW, lh, maxLines) {
  const words = t.split(/\s+/); let line = '', n = 0
  for (let i = 0; i < words.length; i++) {
    const test = line ? line + ' ' + words[i] : words[i]
    if (x.measureText(test).width > maxW && line) {
      if (n === maxLines - 1) { fitText(x, line + ' ' + words.slice(i).join(' '), px, py + n * lh, maxW); return }
      x.fillText(line, px, py + n * lh); n++; line = words[i]
    } else line = test
  }
  if (line) fitText(x, line, px, py + n * lh, maxW)
}

/** Build every file of the package. Resolves { name, files: [{ name, data }] }. */
export async function buildPackage(p, scope, direction) {
  const sel = select(p, scope)
  if (!sel.shotCount) throw new Error('Nothing to export')
  const { W, H } = frameSize(p.aspect)
  const files = [], frames = new Map(), entries = []
  for (const { sq, shots } of sel.picked) {
    for (const info of shots) {
      const s = info.shot, e = { sq, info, kind: frameKind(s) }
      if (s.img || s.photo || s.ink) {
        try {
          const c = await renderFrame(s, W, H)
          e.frame = info.key + '_frame.jpg'
          files.push({ name: e.frame, data: await bytesOf(c, 'image/jpeg', 0.9) })
          frames.set(e, c)
        } catch (_) { e.kind = 'none' }
      }
      if (s.photo) {
        const { bytes, mime } = dataURLBytes(s.photo)
        e.still = `${info.key}_still.${extFor(mime)}`
        files.push({ name: e.still, data: bytes })
      }
      if (s.ink && s.photo) {
        try {
          e.sketch = info.key + '_sketch.png'
          files.push({ name: e.sketch, data: await bytesOf(await renderInk(s, W, H), 'image/png') })
        } catch (_) { e.sketch = undefined }
      }
      entries.push(e)
    }
  }
  const sheets = entries.length > 1 ? await contactSheets(p, entries, frames, scope) : []
  files.push(...sheets)
  const names = sheets.map(f => f.name)
  files.push({ name: 'README.md', data: readme(p, sel, entries, names, scope, direction) })
  files.push({ name: 'storyboard.json', data: manifest(p, sel, entries, names, scope, direction) })
  return { name: folderName(p, scope), files }
}
