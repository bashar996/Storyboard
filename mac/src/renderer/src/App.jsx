// Docboard — React port of "Doc Storyboard v2.dc.html" (template + `class Component`).
// The logic is kept as in the prototype; the Mac shell (persistence, dialogs, menu, theme)
// goes through `window.docboard` (see src/preload).
import React from 'react'
import { css } from './css'
import { ASPECTS, uid as mkUid, normalizeBoard, backupName } from './board'
import * as G from './glossary'
import { buildPackage, select as dxSelect, layout as dxLayout } from './designExport'

const api = typeof window !== 'undefined' ? window.docboard : undefined
const isMac = !!api && api.platform === 'darwin'
// Room for the inset traffic lights at the left of the header / sketch bar (CSS px at 100% zoom).
const TL_PAD = 78

async function confirmBox(opts) {
  if (api && api.confirm) { try { return await api.confirm(opts) } catch (_) {} }
  return window.confirm(opts.message + (opts.detail ? '\n\n' + opts.detail : ''))
}

export default class App extends React.Component {
  K = {
    ASPECTS,
    TYPES: [
      { k: 'Interview', c: 'var(--t-int)' }, { k: 'B-roll', c: 'var(--t-broll)' }, { k: 'Archival', c: 'var(--t-arch)' },
      { k: 'Vérité', c: 'var(--t-ver)' }, { k: 'Re-creation', c: 'var(--t-rec)' }, { k: 'Graphic', c: 'var(--t-gfx)' }
    ],
    FRAMINGS: ['EWS', 'WS', 'MS', 'MCU', 'CU', 'ECU', 'Aerial', 'POV', 'Insert'],
    MOVES: ['Static', 'Pan', 'Tilt', 'Dolly', 'Handheld', 'Gimbal', 'Drone', 'Zoom'],
    STATUSES: [
      { k: 'Planned', label: 'Planned', c: 'var(--neutral)' },
      { k: 'Captured', label: 'Captured', c: 'var(--success)' },
      { k: 'Clearance', label: 'Needs clearance', c: 'var(--danger)' }
    ],
    TOOLS: [
      { k: 'pen', title: 'Pen (B)', icon: 'ink_pen', size: 3, alpha: 1 },
      { k: 'pencil', title: 'Pencil — tilt to shade (P)', icon: 'edit', size: 2.4, alpha: 0.62, tilt: true },
      { k: 'marker', title: 'Marker (M)', icon: 'ink_highlighter', size: 20, alpha: 0.22 },
      { k: 'eraser', title: 'Eraser (E)', icon: 'ink_eraser', size: 26, erase: true }
    ],
    SIZES: [{ k: 0.55, d: 5, title: 'Fine' }, { k: 1, d: 9, title: 'Medium' }, { k: 1.9, d: 14, title: 'Bold' }],
    COLORS: [{ hex: '#1F1D1A', title: 'Ink' }, { hex: '#7A746A', title: 'Graphite' }, { hex: '#B23A22', title: 'Red' }, { hex: '#2F4A63', title: 'Blue' }]
  };

  state = {
    project: this.sample(), view: 'board', selId: null,
    w: typeof window !== 'undefined' ? window.innerWidth : 1280,
    h: typeof window !== 'undefined' ? window.innerHeight : 800, activeSeq: null,
    coarse: typeof window !== 'undefined' && window.matchMedia ? window.matchMedia('(pointer: coarse)').matches : false,
    theme: 'light', sbOpen: true, drawer: false, menu: false,
    sketch: false, tool: 'pen', size: 1, color: '#1F1D1A', onion: false, thirds: true, pencilOnly: false,
    dragId: null, overId: null, toast: null,
    fullscreen: false, zoom: 1, loaded: false,
    dx: null, dxDir: '',
    sync: { state: 'off' }, syncOpen: false, glossOpen: false
  };

  uid() { return mkUid(); }
  fmt(s) {
    s = Math.max(0, Math.round(s || 0));
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = String(s % 60).padStart(2, '0');
    return h ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`;
  }

  sample() {
    const S = ['Cold open', 'The island', 'Arthur', 'Automation'].map(title => ({ id: this.uid(), title }));
    const sh = (si, type, framing, move, dur, desc, audio, loc, status) => ({ id: this.uid(), seqId: S[si].id, type, framing, move, dur, desc, audio, loc, status, img: null, photo: null, ink: null });
    return {
      title: 'Keepers of the Light', aspect: '16:9', sequences: S,
      shots: [
        sh(0, 'B-roll', 'EWS', 'Drone', 12, 'Pre-dawn. The lighthouse alone on the headland, beam sweeping through fog.', 'SFX: foghorn, wind. No music.', 'Skerry Head', 'Planned'),
        sh(0, 'Archival', 'WS', 'Static', 6, '1962 newsreel: keepers hauling supplies up the cliff steps.', 'Original newsreel narration, ducked under wind.', 'Newsreel archive #4471', 'Clearance'),
        sh(0, 'Interview', 'ECU', 'Static', 9, 'Arthur, eyes only, lit by the kitchen window. He doesn’t speak yet.', 'ARTHUR (V.O.): “You don’t keep a light. It keeps you.”', 'Arthur — kitchen', 'Captured'),
        sh(1, 'B-roll', 'WS', 'Pan', 8, 'Ferry approaching the jetty, gulls crossing foreground.', 'Music in: solo cello motif.', 'Harbour jetty', 'Planned'),
        sh(1, 'B-roll', 'Insert', 'Static', 4, 'Rusted brass plate on the tower door: “1871”.', 'SFX: key turning in an old lock.', 'Tower door', 'Planned'),
        sh(1, 'Vérité', 'MS', 'Handheld', 15, 'Follow Mairi, the ferry skipper, tying off lines and talking.', 'Sync: Mairi on how many people are left on the island.', 'Mairi — ferry', 'Captured'),
        sh(1, 'Graphic', 'WS', 'Zoom', 7, 'Animated chart: island 40 km off the coast, shipping lanes drawn in.', 'NARRATOR: Forty kilometres from the nearest town…', 'Motion graphics', 'Planned'),
        sh(2, 'Interview', 'MCU', 'Static', 30, 'Main interview, two cameras. B-cam in profile against the window.', 'ARTHUR on arriving in 1971, aged nineteen.', 'Arthur — kitchen', 'Captured'),
        sh(2, 'Archival', 'MS', 'Static', 6, 'Family photo: Arthur in uniform, 1972.', 'Room tone continues.', 'Family collection', 'Clearance'),
        sh(2, 'Re-creation', 'CU', 'Dolly', 7, 'Hands winding the clockwork mechanism by oil-lamp light.', 'SFX: ratchet ticks, heightened.', 'Lamp room', 'Planned'),
        sh(2, 'B-roll', 'POV', 'Handheld', 10, 'Climbing the 114 spiral steps, looking up.', 'ARTHUR (V.O.): “Every night, four times a night.”', 'Stairwell', 'Planned'),
        sh(3, 'Archival', 'WS', 'Static', 8, '1998 regional TV news: automation announced.', 'News anchor, original audio.', 'TV archive', 'Clearance'),
        sh(3, 'Vérité', 'MS', 'Gimbal', 20, 'Arthur walks the gallery one last time at dusk.', 'Music swells under wind.', 'Lantern gallery', 'Planned'),
        sh(3, 'B-roll', 'EWS', 'Drone', 14, 'Pull back from the lantern to open sea. Hold on the beam.', 'ARTHUR (V.O.): final line. Fade to black.', 'Skerry Head', 'Planned')
      ]
    };
  }

  componentDidMount() {
    const q = new URLSearchParams(location.search);
    this._q = q;
    let ui = {};
    try { ui = JSON.parse(localStorage.getItem('docboard.ui') || '{}'); } catch (_) {}
    const sysDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    const theme = q.get('theme') || ui.theme || (sysDark ? 'dark' : 'light');
    const patch = { theme, sbOpen: ui.sbOpen ?? true, dxDir: ui.designDirection || '' };
    if (q.get('touch') === '1') patch.coarse = true;
    if (q.get('view')) patch.view = q.get('view');
    if (q.get('sb') === '0') patch.sbOpen = false;
    this.setState(patch);
    this.applyTheme(theme);
    // A saved choice drives the native title bar too; otherwise we follow the system.
    if (api && ui.theme && !q.get('theme')) api.setTheme(ui.theme);
    this._resize = () => this.setState({ w: window.innerWidth, h: window.innerHeight, zoom: this.zoom() });
    this._key = e => this.onKey(e);
    window.addEventListener('resize', this._resize);
    window.addEventListener('keydown', this._key);
    this._unsub = [];
    if (api) {
      this._unsub.push(api.onMenu(cmd => this.onMenu(cmd)));
      this._unsub.push(api.onFlush(() => this.onFlush()));
      this._unsub.push(api.onFullScreen(v => this.setState({ fullscreen: !!v })));
      if (api.sync) {
        this._unsub.push(api.sync.onStatus(s => this.onSyncStatus(s)));
        this._unsub.push(api.sync.onApply(m => this.onSyncApply(m)));
        api.sync.status().then(s => this.onSyncStatus(s)).catch(() => {});
      }
      api.isFullScreen().then(v => this.setState({ fullscreen: !!v })).catch(() => {});
      this.setState({ zoom: this.zoom() });
    }
    this.load().then(p => {
      if (p && p.sequences && p.shots) this.setState({ project: p });
      this._ready = true;
      this._seq = 0;
      // Hand the board to the main process once, so sync has it before the first edit.
      this.setState({ loaded: true }, () => this.save(this.state.project));
      const si = q.get('sel');
      if (si != null) {
        const ids = this.orderedIds(), id = ids[Math.min(ids.length - 1, +si || 0)];
        this.setState({ selId: id, sketch: q.get('sketch') === '1', tool: q.get('tool') || 'pen', onion: q.get('onion') === '1' });
      }
    });
  }
  componentWillUnmount() {
    window.removeEventListener('resize', this._resize);
    window.removeEventListener('keydown', this._key);
    (this._unsub || []).forEach(f => f && f());
  }
  componentDidUpdate() {
    if (this._appliedTheme !== this.state.theme) this.applyTheme(this.state.theme);
    if (this.state.sketch && this._cvLive && this._skShotId !== this.state.selId) this.initSketch();
    if (!this.state.sketch && this._skShotId) this._skShotId = null;
    this.syncMenu();
  }
  zoom() { try { return (api && api.zoomFactor && api.zoomFactor()) || 1; } catch (_) { return 1; } }
  syncMenu() {
    if (!api) return;
    const st = this.state, hasSel = !!this.selShot();
    const ui = { view: st.view, theme: st.theme, hasSel, sketch: st.sketch && hasSel, hasShots: st.project.shots.length > 0 };
    const sig = JSON.stringify(ui);
    if (sig !== this._menuSig) { this._menuSig = sig; api.setUiState(ui); }
  }
  applyTheme(t) { this._appliedTheme = t; document.documentElement.dataset.theme = t; }
  saveUi(patch) {
    if (this._q && this._q.get('theme')) return;
    try { const ui = JSON.parse(localStorage.getItem('docboard.ui') || '{}'); localStorage.setItem('docboard.ui', JSON.stringify({ ...ui, ...patch })); } catch (_) {}
  }

  // ——— Persistence: userData/board.json via the main process ———
  async load() {
    try {
      if (!api) return null;
      const text = await api.loadBoard();
      if (!text) return null;
      return normalizeBoard(JSON.parse(text));
    } catch (e) { return null; }
  }
  async save(p) {
    try { if (api) await api.saveBoard(JSON.stringify(p), this._seq || 0); }
    catch (e) { this.toast('Couldn’t save. Export a backup.'); }
  }
  persist() {
    if (!this._ready) return;
    clearTimeout(this._t);
    this._pending = true;
    this._t = setTimeout(() => this.flushSave(), 350);
  }
  flushSave() {
    clearTimeout(this._t);
    if (!this._pending) return Promise.resolve();
    this._pending = false;
    return this.save(this.state.project);
  }
  async onFlush() {
    try {
      // Keep strokes from an open sketch pad when the window closes.
      if (this.state.sketch && this._dirty) { this.skCommit(); await new Promise(r => this.setState({}, r)); }
      await this.flushSave();
    } finally { if (api) api.flushed(); }
  }

  onMenu(cmd) {
    const st = this.state;
    if (cmd === 'toggleTheme') return this.toggleTheme();
    if (st.sketch && this.selShot()) {
      if (cmd === 'prevShot') this.skGo(-1);
      else if (cmd === 'nextShot') this.skGo(1);
      return;
    }
    switch (cmd) {
      case 'newShot': return this.addShot();
      case 'newSequence': return this.addSeq();
      case 'import': return this.importJson();
      case 'export': return this.exportJson();
      case 'blankBoard': return this.newBoard();
      case 'sampleBoard': return this.loadSample();
      case 'view:board': case 'view:strip': case 'view:script': return this.setState({ view: cmd.slice(5), menu: false });
      case 'toggleSidebar': return this.toggleSidebar();
      case 'sketch': if (st.selId) this.setState({ sketch: true, menu: false }); return;
      case 'prevShot': return this.step(-1);
      case 'nextShot': return this.step(1);
      case 'duplicate': return this.dupShot();
      case 'designExport': return this.openDesignExport({ kind: 'film' });
      case 'designExportShot': if (st.selId) this.openDesignExport({ kind: 'shot', id: st.selId }); return;
      case 'delete': return this.delShot();
      default:
    }
  }
  toggleTheme() { const v = this.state.theme === 'dark' ? 'light' : 'dark'; this.applyTheme(v); this.setState({ theme: v }); this.saveUi({ theme: v }); if (api) api.setTheme(v); }
  toggleSidebar() {
    const st = this.state, w = st.w, sbCapable = w >= 1180, hasSel = !!this.selShot();
    if (sbCapable && (!hasSel || w >= 1366)) { const v = !st.sbOpen; this.setState({ sbOpen: v }); this.saveUi({ sbOpen: v }); }
    else this.setState({ drawer: !st.drawer });
  }

  upd(fn, extra) { this._seq = (this._seq || 0) + 1; this.setState(s => ({ project: fn(s.project), ...(extra || {}) }), () => this.persist()); }

  // ——— Google Drive sync (the work happens in the main process, see src/main/sync) ———
  onSyncStatus(s) {
    if (!s) return;
    this.setState(st => ({ sync: s, syncOpen: st.syncOpen || s.state === 'choose' }));
  }
  /** A merged board from another device. Refused while this window has newer edits; the main process retries. */
  onSyncApply({ id, json, seq }) {
    const busy = seq !== (this._seq || 0) || this._pending || (this.state.sketch && this._dirty);
    let p = null;
    if (!busy) { try { p = normalizeBoard(JSON.parse(json)); } catch (_) { p = null; } }
    if (!p) { api.sync.applied(id, null); return; }
    this._seq = (this._seq || 0) + 1;
    const n = this._seq;
    this.setState(st => {
      const keep = p.shots.some(x => x.id === st.selId);
      return { project: p, selId: keep ? st.selId : null, sketch: keep ? st.sketch : false };
    }, () => { this._pending = true; this.flushSave(); });
    api.sync.applied(id, n);
  }
  syncSignIn = () => { if (api && api.sync) api.sync.signIn(); };
  syncDisconnect = async () => {
    if (!(await confirmBox({ message: 'Stop syncing with Google Drive?', detail: 'The board stays on this Mac and in your Google Drive. You can turn sync back on later.', confirm: 'Stop Syncing' }))) return;
    api.sync.disconnect();
  };
  updShot(id, patch) { this.upd(p => ({ ...p, shots: p.shots.map(s => s.id === id ? { ...s, ...patch } : s) })); }
  updSeq(id, patch) { this.upd(p => ({ ...p, sequences: p.sequences.map(s => s.id === id ? { ...s, ...patch } : s) })); }
  selShot() { return this.state.project.shots.find(s => s.id === this.state.selId); }
  orderedIds() { const p = this.state.project; return p.sequences.flatMap(sq => p.shots.filter(s => s.seqId === sq.id).map(s => s.id)); }
  toast(msg, undo) {
    clearTimeout(this._tt);
    this.setState({ toast: { msg, undo } });
    this._tt = setTimeout(() => this.setState({ toast: null }), undo ? 5000 : 2200);
  }

  onKey(e) {
    if (this.state.glossOpen) { if (e.key === 'Escape') this.setState({ glossOpen: false }); return; }
    if (this.state.syncOpen) { if (e.key === 'Escape' && this.state.sync.state !== 'choose') this.setState({ syncOpen: false }); return; }
    const t = e.target, typing = t && (/INPUT|TEXTAREA|SELECT/.test(t.tagName) || t.isContentEditable);
    if (this.state.sketch) {
      const k = e.key.toLowerCase();
      if ((e.metaKey || e.ctrlKey) && k === 'z') { e.preventDefault(); e.shiftKey ? this.skRedo() : this.skUndo(); return; }
      // Other ⌘ shortcuts belong to the native menu.
      if (typing || e.metaKey || e.ctrlKey || e.altKey) return;
      const map = { b: 'pen', p: 'pencil', m: 'marker', e: 'eraser' };
      if (map[k]) this.setState({ tool: map[k] });
      else if (k === '[' || k === ']') { const i = this.K.SIZES.findIndex(z => z.k === this.state.size); const n = this.K.SIZES[Math.max(0, Math.min(2, i + (k === ']' ? 1 : -1)))]; this.setState({ size: n.k }); }
      else if (e.key === 'Escape') this.saveSketch();
      return;
    }
    if (this.state.dx) { if (e.key === 'Escape' && !this.state.dx.busy) this.setState({ dx: null }); return; }
    if (typing || e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === 'Escape') this.setState({ selId: null, menu: false, drawer: false });
    else if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') { e.preventDefault(); this.step(e.key === 'ArrowRight' ? 1 : -1); }
    else if (e.key === 'n' || e.key === 'N') { e.preventDefault(); this.addShot(); }
    else if ((e.key === 'd' || e.key === 'D') && this.state.selId) { e.preventDefault(); this.setState({ sketch: true }); }
  }
  step(d) {
    const ids = this.orderedIds(); if (!ids.length) return;
    const i = ids.indexOf(this.state.selId);
    this.setState({ selId: ids[i < 0 ? 0 : Math.max(0, Math.min(ids.length - 1, i + d))] });
  }

  addShot(seqId, afterId) {
    const p = this.state.project, cur = this.selShot();
    if (!seqId) { if (cur) { seqId = cur.seqId; afterId = cur.id; } else seqId = p.sequences[p.sequences.length - 1]?.id; }
    if (!seqId) return;
    const ns = { id: this.uid(), seqId, type: 'B-roll', framing: 'WS', move: 'Static', dur: 5, desc: '', audio: '', loc: '', status: 'Planned', img: null, photo: null, ink: null };
    this.upd(p => {
      const shots = [...p.shots]; let idx;
      if (afterId) idx = shots.findIndex(s => s.id === afterId) + 1;
      else { let last = -1; shots.forEach((s, i) => { if (s.seqId === seqId) last = i; }); idx = last >= 0 ? last + 1 : shots.length; }
      shots.splice(idx, 0, ns); return { ...p, shots };
    }, { selId: ns.id, drawer: false });
  }
  dupShot() {
    const s = this.selShot(); if (!s) return;
    const ns = { ...s, id: this.uid() };
    this.upd(p => { const shots = [...p.shots]; shots.splice(shots.findIndex(x => x.id === s.id) + 1, 0, ns); return { ...p, shots }; }, { selId: ns.id });
    this.toast('Shot duplicated');
  }
  delShot() {
    const s = this.selShot(); if (!s) return;
    const idx = this.state.project.shots.findIndex(x => x.id === s.id);
    this.upd(p => ({ ...p, shots: p.shots.filter(x => x.id !== s.id) }), { selId: null });
    this.toast('Shot deleted', () => this.upd(p => { const shots = [...p.shots]; shots.splice(Math.min(idx, shots.length), 0, s); return { ...p, shots }; }, { selId: s.id, toast: null }));
  }
  moveShot(d) {
    const id = this.state.selId; if (!id) return;
    this.upd(p => {
      const shots = [...p.shots], s = shots.find(x => x.id === id);
      const sib = shots.filter(x => x.seqId === s.seqId), j = sib.indexOf(s) + d;
      if (j < 0 || j >= sib.length) return p;
      const a = shots.indexOf(s), b = shots.indexOf(sib[j]);
      [shots[a], shots[b]] = [shots[b], shots[a]];
      return { ...p, shots };
    });
  }
  dropBefore(dragId, targetId, seqId) {
    if (!dragId || dragId === targetId) { this.setState({ dragId: null, overId: null }); return; }
    this.upd(p => {
      const d = { ...p.shots.find(s => s.id === dragId) };
      const shots = p.shots.filter(s => s.id !== dragId);
      if (targetId) { const t = shots.find(s => s.id === targetId); d.seqId = t.seqId; shots.splice(shots.indexOf(t), 0, d); }
      else { d.seqId = seqId; let last = -1; shots.forEach((s, i) => { if (s.seqId === seqId) last = i; }); shots.splice(last >= 0 ? last + 1 : shots.length, 0, d); }
      return { ...p, shots };
    }, { dragId: null, overId: null });
  }
  addSeq() {
    const sq = { id: this.uid(), title: 'Untitled sequence' };
    this.upd(p => ({ ...p, sequences: [...p.sequences, sq] }), { view: this.state.view === 'strip' ? 'board' : this.state.view, drawer: false });
    setTimeout(() => this.jump(sq.id), 80);
  }
  async delSeq(id) {
    const p = this.state.project, n = p.shots.filter(s => s.seqId === id).length;
    if (n && !(await confirmBox({ message: `Delete this sequence and its ${n} shot${n === 1 ? '' : 's'}?`, detail: 'This can’t be undone.', confirm: 'Delete' }))) return;
    const sel = this.selShot();
    this.upd(p => ({ ...p, sequences: p.sequences.filter(s => s.id !== id), shots: p.shots.filter(s => s.seqId !== id) }), sel && sel.seqId === id ? { selId: null } : null);
  }
  jump(id) {
    const go = () => {
      const m = this._main, el = document.getElementById('seq-' + id); if (!m || !el) return;
      m.scrollTo({ top: m.scrollTop + el.getBoundingClientRect().top - m.getBoundingClientRect().top - 12, behavior: 'smooth' });
    };
    this.setState({ drawer: false, activeSeq: id });
    this.revealChip(id);
    if (this.state.view === 'strip') {
      const sc = this._strip, el = document.getElementById('seq-' + id);
      if (sc && el) sc.scrollTo({ left: el.offsetLeft - 4, behavior: 'smooth' });
      return;
    }
    this._lockSpy = Date.now();
    go();
  }
  mainRef = el => { this._main = el; };
  chipRef = el => { this._chips = el; };
  stripRef = el => { this._strip = el; };
  inspRef = el => { this._insp = el; };
  revealChip(id) {
    const bar = this._chips; if (!bar) return;
    const b = bar.querySelector('[data-seq="' + id + '"]');
    if (b) bar.scrollTo({ left: Math.max(0, b.offsetLeft - 24), behavior: 'smooth' });
  }
  onMainScroll = () => {
    if (this._raf || this.state.view === 'strip') return;
    this._raf = requestAnimationFrame(() => {
      this._raf = 0;
      if (this._lockSpy && Date.now() - this._lockSpy < 700) return;
      const m = this._main; if (!m) return;
      const line = m.getBoundingClientRect().top + 110;
      const seqs = this.state.project.sequences;
      let act = seqs[0] && seqs[0].id;
      for (const sq of seqs) { const el = document.getElementById('seq-' + sq.id); if (el && el.getBoundingClientRect().top <= line) act = sq.id; }
      if (m.scrollTop + m.clientHeight >= m.scrollHeight - 4 && seqs.length) act = seqs[seqs.length - 1].id;
      if (act !== this.state.activeSeq) { this.setState({ activeSeq: act }); this.revealChip(act); }
    });
  };
  grabDown = e => {
    const el = this._insp; if (!el) return;
    this._gy = e.clientY; this._gdy = 0; this._gt = Date.now();
    el.style.animation = 'none'; el.style.transition = 'none';
    try { e.currentTarget.setPointerCapture(e.pointerId); } catch (_) {}
  };
  grabMove = e => {
    if (this._gy == null || !this._insp) return;
    this._gdy = Math.max(0, e.clientY - this._gy);
    this._insp.style.transform = `translateY(${this._gdy}px)`;
  };
  grabUp = () => {
    const el = this._insp; if (this._gy == null || !el) return;
    this._gy = null;
    const fast = this._gdy > 40 && Date.now() - this._gt < 220;
    el.style.transition = 'transform .24s cubic-bezier(.2,.8,.2,1)';
    if (this._gdy > 120 || fast) { el.style.transform = 'translateY(105%)'; setTimeout(() => this.setState({ selId: null }), 220); }
    else el.style.transform = '';
  };

  loadImg(src) { return new Promise((res, rej) => { const im = new Image(); im.onload = () => res(im); im.onerror = rej; im.src = src; }); }
  cover(ctx, im, W, H) { const r = Math.max(W / im.width, H / im.height), w = im.width * r, h = im.height * r; ctx.drawImage(im, (W - w) / 2, (H - h) / 2, w, h); }
  fileToData(f, max) {
    return new Promise((res, rej) => {
      const url = URL.createObjectURL(f), im = new Image();
      im.onload = () => {
        const r = Math.min(1, max / Math.max(im.width, im.height)), c = document.createElement('canvas');
        c.width = Math.round(im.width * r); c.height = Math.round(im.height * r);
        c.getContext('2d').drawImage(im, 0, 0, c.width, c.height);
        URL.revokeObjectURL(url); res(c.toDataURL('image/jpeg', 0.86));
      };
      im.onerror = rej; im.src = url;
    });
  }
  async compose(photo, ink) {
    const [a, b] = await Promise.all([photo ? this.loadImg(photo) : null, ink ? this.loadImg(ink) : null]);
    const W = b ? b.width : a.width, H = b ? b.height : a.height;
    const c = document.createElement('canvas'); c.width = W; c.height = H;
    const x = c.getContext('2d'); x.fillStyle = '#FBF9F4'; x.fillRect(0, 0, W, H);
    if (a) this.cover(x, a, W, H);
    if (b) x.drawImage(b, 0, 0, W, H);
    return c.toDataURL('image/jpeg', 0.88);
  }
  uploadTo(id, f) {
    if (!f || !/^image\//.test(f.type)) return;
    this.fileToData(f, 1600).then(async photo => {
      const s = this.state.project.shots.find(x => x.id === id); if (!s) return;
      const img = s.ink ? await this.compose(photo, s.ink) : photo;
      this.updShot(id, { photo, img });
    }).catch(() => this.toast('Couldn’t read that image'));
  }

  // ——— Sketch pad ———
  bgRef = el => { this._cvBg = el; };
  drawRef = el => { this._cvDraw = el; };
  liveRef = el => { this._cvLive = el; if (!el) this._skShotId = null; else if (this.state.sketch && this._skShotId !== this.state.selId) setTimeout(() => this.initSketch(), 0); };
  wrapRef = el => { this._wrap = el; };
  hoverRef = el => { this._hover = el; };

  initSketch() {
    const s = this.selShot(), bg = this._cvBg, d = this._cvDraw, l = this._cvLive;
    if (!s || !bg || !d || !l) return;
    this._skShotId = s.id;
    const a = this.K.ASPECTS[this.state.project.aspect] || 16 / 9;
    const W = a >= 1 ? 1440 : Math.round(1440 * a), H = a >= 1 ? Math.round(1440 / a) : 1440;
    [bg, d, l].forEach(c => { c.width = W; c.height = H; });
    const bx = bg.getContext('2d'); bx.fillStyle = '#FBF9F4'; bx.fillRect(0, 0, W, H);
    const photo = s.photo || (s.img && !s.ink ? s.img : null);
    if (photo) this.loadImg(photo).then(im => { if (this._skShotId === s.id) this.cover(bx, im, W, H); }).catch(() => {});
    if (s.ink) this.loadImg(s.ink).then(im => { if (this._skShotId === s.id) d.getContext('2d').drawImage(im, 0, 0, W, H); }).catch(() => {});
    this._undo = []; this._redo = []; this._dirty = false; this._drawing = null;
    this.forceUpdate();
  }
  tool() { return this.K.TOOLS.find(t => t.k === this.state.tool) || this.K.TOOLS[0]; }
  skPt(e) {
    const c = this._cvLive, r = c.getBoundingClientRect();
    let alt = e.altitudeAngle;
    if (alt == null && (e.tiltX || e.tiltY)) alt = Math.PI / 2 - Math.min(Math.PI / 2, Math.max(Math.abs(e.tiltX || 0), Math.abs(e.tiltY || 0)) * Math.PI / 180);
    return { x: (e.clientX - r.left) * c.width / r.width, y: (e.clientY - r.top) * c.height / r.height, p: e.pointerType === 'pen' ? Math.max(0.05, e.pressure || 0.5) : 0.5, alt: alt == null ? Math.PI / 2 : alt, pen: e.pointerType === 'pen' };
  }
  strokeW(p) {
    const t = this.tool(), c = this._cvLive;
    let f = p.pen ? 0.3 + p.p * 1.4 : 1;
    if (t.tilt && p.pen) f *= 1 + (1 - p.alt / (Math.PI / 2)) * 4;
    return t.size * this.state.size * f * (Math.max(c.width, c.height) / 1440) * 1.6;
  }
  pushUndo() {
    const d = this._cvDraw; if (!d) return;
    this._undo.push(d.getContext('2d').getImageData(0, 0, d.width, d.height));
    if (this._undo.length > 12) this._undo.shift();
    this._redo = [];
  }
  trackTouch(e, phase) {
    const m = this._touches || (this._touches = new Map());
    if (phase === 'down') { m.set(e.pointerId, { x: e.clientX, y: e.clientY }); if (m.size === 2) { this._tapStart = Date.now(); this._tapMoved = false; } }
    else if (phase === 'move') { const s = m.get(e.pointerId); if (s && Math.hypot(e.clientX - s.x, e.clientY - s.y) > 14) this._tapMoved = true; }
    else if (m.has(e.pointerId)) {
      m.delete(e.pointerId);
      if (m.size === 0) { if (this._tapStart && !this._tapMoved && Date.now() - this._tapStart < 350) { this.skUndo(); this.toast('Undo'); } this._tapStart = 0; }
    }
  }
  skDown = e => {
    const ne = e.nativeEvent || e;
    if (e.pointerType === 'pen' && !this._penSeen) { this._penSeen = true; if (!this._pencilTouched) this.setState({ pencilOnly: true }); }
    if (e.pointerType === 'touch' && this.state.pencilOnly) { this.trackTouch(e, 'down'); return; }
    if (this._drawing != null || !this._cvLive) return;
    e.preventDefault();
    try { this._cvLive.setPointerCapture(e.pointerId); } catch (_) {}
    this.pushUndo();
    const t = this.tool();
    this._drawing = e.pointerId;
    this._ctx = (t.erase ? this._cvDraw : this._cvLive).getContext('2d');
    this._ctx.globalCompositeOperation = t.erase ? 'destination-out' : 'source-over';
    const p = this.skPt(ne);
    this._last = p; this._lastMid = p;
    this._ctx.fillStyle = t.erase ? '#000' : this.state.color;
    this._ctx.beginPath(); this._ctx.arc(p.x, p.y, this.strokeW(p) / 2, 0, Math.PI * 2); this._ctx.fill();
    this.hideHover();
  };
  skMove = e => {
    const ne = e.nativeEvent || e;
    if (e.pointerType === 'touch' && this.state.pencilOnly) { this.trackTouch(e, 'move'); return; }
    if (this._drawing == null) { if (e.pointerType === 'pen' || e.pointerType === 'mouse') this.showHover(ne); return; }
    if (this._drawing !== e.pointerId) return;
    const t = this.tool(), ctx = this._ctx;
    ctx.strokeStyle = t.erase ? '#000' : this.state.color; ctx.lineCap = 'round'; ctx.lineJoin = 'round';
    const evs = ne.getCoalescedEvents ? ne.getCoalescedEvents() : [];
    for (const ev of (evs.length ? evs : [ne])) {
      const p = this.skPt(ev), a = this._last;
      const mid = { x: (a.x + p.x) / 2, y: (a.y + p.y) / 2 };
      ctx.lineWidth = this.strokeW({ ...p, p: (a.p + p.p) / 2 });
      ctx.beginPath(); ctx.moveTo(this._lastMid.x, this._lastMid.y); ctx.quadraticCurveTo(a.x, a.y, mid.x, mid.y); ctx.stroke();
      this._last = p; this._lastMid = mid;
    }
  };
  skUp = e => {
    if (e.pointerType === 'touch' && this.state.pencilOnly) { this.trackTouch(e, 'up'); return; }
    if (this._drawing !== e.pointerId) return;
    const t = this.tool(), ctx = this._ctx;
    ctx.beginPath(); ctx.moveTo(this._lastMid.x, this._lastMid.y); ctx.lineTo(this._last.x, this._last.y); ctx.stroke();
    if (t.erase) ctx.globalCompositeOperation = 'source-over';
    else {
      const dx = this._cvDraw.getContext('2d'), l = this._cvLive;
      dx.globalAlpha = t.alpha; dx.drawImage(l, 0, 0); dx.globalAlpha = 1;
      l.getContext('2d').clearRect(0, 0, l.width, l.height);
    }
    this._drawing = null; this._dirty = true;
    this.forceUpdate();
  };
  skLeave = () => this.hideHover();
  showHover(e) {
    const h = this._hover, w = this._wrap, l = this._cvLive; if (!h || !w || !l) return;
    const r = w.getBoundingClientRect();
    const px = this.strokeW({ p: 0.5, alt: Math.PI / 2, pen: false }) * r.width / l.width;
    const d = Math.max(6, px);
    h.style.display = 'block'; h.style.left = (e.clientX - r.left) + 'px'; h.style.top = (e.clientY - r.top) + 'px';
    h.style.width = d + 'px'; h.style.height = d + 'px';
  }
  hideHover() { if (this._hover) this._hover.style.display = 'none'; }
  skUndo = () => {
    const d = this._cvDraw; if (!d || !this._undo || !this._undo.length) return;
    const x = d.getContext('2d');
    this._redo.push(x.getImageData(0, 0, d.width, d.height));
    x.putImageData(this._undo.pop(), 0, 0); this._dirty = true; this.forceUpdate();
  };
  skRedo = () => {
    const d = this._cvDraw; if (!d || !this._redo || !this._redo.length) return;
    const x = d.getContext('2d');
    this._undo.push(x.getImageData(0, 0, d.width, d.height));
    x.putImageData(this._redo.pop(), 0, 0); this._dirty = true; this.forceUpdate();
  };
  skClear = () => {
    const d = this._cvDraw; if (!d) return;
    this.pushUndo(); d.getContext('2d').clearRect(0, 0, d.width, d.height); this._dirty = true; this.forceUpdate();
  };
  inkEmpty(d) {
    const c = document.createElement('canvas'); c.width = 96; c.height = 96;
    const x = c.getContext('2d'); x.drawImage(d, 0, 0, 96, 96);
    const px = x.getImageData(0, 0, 96, 96).data;
    for (let i = 3; i < px.length; i += 4) if (px[i] > 8) return false;
    return true;
  }
  skCommit() {
    if (!this._dirty || !this._skShotId) return;
    const id = this._skShotId, d = this._cvDraw, bg = this._cvBg;
    const s = this.state.project.shots.find(x => x.id === id); if (!s) return;
    const photo = s.photo || (s.img && !s.ink ? s.img : null);
    if (this.inkEmpty(d)) { this.updShot(id, { ink: null, photo, img: photo }); }
    else {
      const ex = document.createElement('canvas'); ex.width = d.width; ex.height = d.height;
      const x = ex.getContext('2d'); x.drawImage(bg, 0, 0); x.drawImage(d, 0, 0);
      this.updShot(id, { ink: d.toDataURL('image/png'), photo, img: ex.toDataURL('image/jpeg', 0.88) });
    }
    this._dirty = false;
  }
  saveSketch = () => { this.skCommit(); this.setState({ sketch: false }); };
  skCancel = async () => {
    if (this._dirty && !(await confirmBox({ message: 'Discard changes to this frame?', confirm: 'Discard', cancel: 'Keep Drawing' }))) return;
    this._dirty = false; this.setState({ sketch: false });
  };
  skGo(d) {
    const ids = this.orderedIds(), i = ids.indexOf(this.state.selId), n = i + d;
    if (n < 0 || n >= ids.length) { this.toast(d > 0 ? 'Last shot' : 'First shot'); return; }
    this.skCommit();
    this.setState({ selId: ids[n] }, () => this.initSketch());
  }

  // ——— Backup (native dialogs) ———
  exportJson = async () => {
    const p = this.state.project;
    this.setState({ menu: false });
    if (!api) return;
    try {
      const r = await api.exportBoard(JSON.stringify(p), backupName(p));
      if (r && r.ok) this.toast('Backup exported');
    } catch (_) { this.toast('Couldn’t export the backup'); }
  };
  importJson = async () => {
    this.setState({ menu: false });
    if (!api) return;
    let r;
    try { r = await api.importBoard(); } catch (_) { this.toast('Couldn’t open that file'); return; }
    if (!r || !r.ok) return;
    try {
      const p = normalizeBoard(JSON.parse(r.text));
      this.upd(() => p, { selId: null, menu: false });
      this.toast('Board imported');
    } catch (_) { this.toast('That file isn’t a storyboard backup'); }
  };
  // ——— Export for Claude Design (see designExport.js) ———
  openDesignExport(scope) {
    const p = this.state.project, sel = this.selShot();
    const seqOf = id => (p.shots.find(s => s.id === id) || {}).seqId;
    const mode = scope.kind;
    const seqIds = scope.kind === 'sequences' ? scope.ids : [scope.kind === 'shot' ? seqOf(scope.id) : (sel ? sel.seqId : p.sequences[0] && p.sequences[0].id)].filter(Boolean);
    const shotId = scope.kind === 'shot' ? scope.id : (sel ? sel.id : this.orderedIds()[0]);
    this.setState({ dx: { mode, seqIds, shotId, busy: false }, menu: false, drawer: false });
  }
  dxScope() {
    const d = this.state.dx; if (!d) return null;
    if (d.mode === 'film') return { kind: 'film' };
    if (d.mode === 'sequences') return d.seqIds.length ? { kind: 'sequences', ids: d.seqIds } : null;
    return d.shotId ? { kind: 'shot', id: d.shotId } : null;
  }
  dxPatch(patch) { this.setState(s => ({ dx: s.dx ? { ...s.dx, ...patch } : s.dx })); }
  dxRun = async zip => {
    const scope = this.dxScope(); if (!scope || !api || this.state.dx.busy) return;
    this.dxPatch({ busy: true });
    try {
      const pkg = await buildPackage(this.state.project, scope, this.state.dxDir);
      const r = await api.saveDesignExport(pkg.name, pkg.files, zip);
      if (r && r.ok) { this.setState({ dx: null }); this.toast(zip ? 'Zip saved for Claude Design' : 'Folder saved for Claude Design'); }
      else this.dxPatch({ busy: false });
    } catch (_) { this.dxPatch({ busy: false }); this.toast('Couldn’t build the export'); }
  };
  newBoard = async () => {
    this.setState({ menu: false });
    if (!(await confirmBox({ message: 'Start a blank board?', detail: 'Export a backup first if you want to keep this one.', confirm: 'Start Blank Board' }))) return;
    this.upd(() => ({ title: 'Untitled documentary', aspect: '16:9', sequences: [{ id: this.uid(), title: 'Sequence 1' }], shots: [] }), { selId: null, menu: false, view: 'board' });
  };
  loadSample = async () => {
    this.setState({ menu: false });
    if (!(await confirmBox({ message: 'Replace this board with the sample?', detail: 'Export a backup first if you want to keep this one.', confirm: 'Load Sample' }))) return;
    this.upd(() => this.sample(), { selId: null, menu: false });
  };

  syncVals() {
    const st = this.state, s = st.sync || { state: 'off' };
    const ago = t => {
      if (!t) return '';
      const m = Math.round((Date.now() - t) / 60000);
      return m < 1 ? 'just now' : m < 60 ? `${m} min ago` : m < 1440 ? `${Math.round(m / 60)} h ago` : new Date(t).toLocaleDateString();
    };
    const on = !!s.enabled && s.state !== 'off';
    const acct = s.account ? (s.account.email || s.account.name || '') : '';
    let line = '', tone = 'var(--ink-3)', icon = 'cloud_done';
    if (s.state === 'syncing') { line = 'Syncing…'; icon = 'cloud_sync'; }
    else if (s.state === 'error') { line = s.error || 'Couldn’t sync'; tone = 'var(--danger)'; icon = 'cloud_off'; }
    else if (s.state === 'signedOut') { line = s.error || 'Signed out of Google'; tone = 'var(--danger)'; icon = 'sync_problem'; }
    else if (s.note) line = s.note;
    else if (s.lastSync) line = `Synced ${ago(s.lastSync)}`;
    else line = 'Waiting to sync…';
    const c = s.choice;
    return {
      open: st.syncOpen,
      configured: s.configured !== false,
      isFolder: s.mode === 'folder',
      off: !on && s.state !== 'signingIn' && s.state !== 'signedOut',
      signingIn: s.state === 'signingIn',
      choose: s.state === 'choose' && !!c,
      on: on && s.state !== 'choose',
      signedOut: s.state === 'signedOut',
      error: s.state === 'off' ? s.error : null,
      acct, line, tone, icon,
      showHeader: (on || s.state === 'signedOut') && s.state !== 'off',
      choiceTitle: c ? (c.title || 'Untitled documentary') : '',
      choiceMeta: c ? `${c.shots} shot${c.shots === 1 ? '' : 's'} in ${c.sequences} sequence${c.sequences === 1 ? '' : 's'}${c.device ? ` · last changed on ${c.device}${c.savedAt ? ', ' + ago(c.savedAt) : ''}` : ''}` : '',
      close: () => this.setState({ syncOpen: false }),
      openDialog: () => this.setState({ syncOpen: true, menu: false, drawer: false }),
      signIn: this.syncSignIn,
      cancelSignIn: () => api && api.sync.cancelSignIn(),
      now: () => api && api.sync.now(),
      disconnect: this.syncDisconnect,
      useRemote: () => api && api.sync.choose('remote'),
      useLocal: async () => {
        if (!(await confirmBox({ message: 'Replace the board in Google Drive?', detail: 'Your iPad will switch to this Mac’s board the next time it syncs.', confirm: 'Replace' }))) return;
        api.sync.choose('local');
      },
      cancelChoice: () => { api && api.sync.disconnect(); this.setState({ syncOpen: false }); }
    };
  }

  renderVals() {
    const st = this.state, p = st.project, K = this.K, w = st.w;
    const h = st.h, rail = h < 540 && w >= 560 && w < 1000;
    const compact = w < 700 && !rail, docked = w >= 880 && h >= 540, coarse = st.coarse;
    const fmt = s => this.fmt(s), pad = n => String(n).padStart(2, '0');
    const aspectNum = K.ASPECTS[p.aspect] || 16 / 9, aspectCss = (p.aspect || '16:9').replace(':', ' / ');
    const sizes = { Small: 180, Medium: 220, Large: 300 };
    const cardMin = compact ? 156 : rail ? 176 : (sizes[this.props.cardSize] || 220);
    const showAudio = (this.props.showAudio ?? true) && !compact;
    const pps = this.props.stripScale ?? 14;
    const tColor = {}, sColor = {}, sLabel = {};
    K.TYPES.forEach(t => tColor[t.k] = t.c); K.STATUSES.forEach(s => { sColor[s.k] = s.c; sLabel[s.k] = s.label; });
    const dragging = !!st.dragId;
    const ring = id => id === st.selId ? '0 0 0 2px var(--accent), var(--shadow)'
      : (dragging && id === st.overId && st.dragId !== id ? '-6px 0 0 -2px var(--accent), var(--shadow)' : 'var(--shadow), 0 0 0 1px rgba(var(--glass),.6)');
    const chip = (active, onClick, label, dot) => ({ label, onClick, dot: dot || 'transparent', bg: active ? 'var(--accent-tint)' : 'var(--surface)', fg: active ? 'var(--accent-ink)' : 'var(--ink-2)', bd: active ? 'var(--accent)' : 'var(--line-2)' });
    const selShot = this.selShot(), hasSel = !!selShot;

    let tc = 0; const typeDur = {}, stCount = {}, nums = {};
    const seqs = p.sequences.map((sq, si) => {
      let sd = 0;
      const shots = p.shots.filter(s => s.seqId === sq.id).map((s, i) => {
        const num = (si + 1) + '.' + (i + 1); nums[s.id] = num;
        const d = s.dur || 0, tcIn = fmt(tc); tc += d; sd += d;
        typeDur[s.type] = (typeDur[s.type] || 0) + d; stCount[s.status] = (stCount[s.status] || 0) + 1;
        return {
          id: s.id, num, tcIn, img: s.img, hasImg: !!s.img, noImg: !s.img, framing: s.framing, move: s.move, type: s.type,
          typeColor: tColor[s.type] || 'var(--neutral)', statusColor: sColor[s.status] || 'var(--neutral)', statusLabel: sLabel[s.status] || s.status,
          durTxt: fmt(d), desc: s.desc || '', audio: s.audio || '', descTxt: s.desc || 'No description yet',
          descColor: s.desc ? 'var(--ink)' : 'var(--ink-3)', audioTxt: s.audio || '—', showAudio: showAudio && !!s.audio,
          ring: ring(s.id), opacity: st.dragId === s.id ? 0.4 : 1,
          stripW: Math.round(Math.min(440, Math.max(compact ? 132 : 150, d * pps))),
          onPtr: e => { this._ptr = e.pointerType; },
          onClick: () => { const pen = this._ptr === 'pen'; this._ptr = null; this.setState({ selId: s.id, menu: false, sketch: pen }); },
          onDragStart: e => { e.dataTransfer.effectAllowed = 'move'; try { e.dataTransfer.setData('text/plain', s.id); } catch (_) {} this.setState({ dragId: s.id }); },
          onDragOver: e => { e.preventDefault(); if (this.state.overId !== s.id) this.setState({ overId: s.id }); },
          onDrop: e => {
            e.preventDefault(); const f = e.dataTransfer.files;
            if (!this.state.dragId && f && f.length) { this.uploadTo(s.id, f[0]); this.setState({ overId: null }); }
            else this.dropBefore(this.state.dragId, s.id);
          },
          onDesc: e => this.updShot(s.id, { desc: e.target.value }),
          onAudio: e => this.updShot(s.id, { audio: e.target.value })
        };
      });
      const overEnd = dragging && st.overId === 'end-' + sq.id;
      return {
        id: sq.id, domId: 'seq-' + sq.id, label: 'SEQ ' + pad(si + 1), num: pad(si + 1), title: sq.title,
        titleDisp: sq.title || 'Untitled', count: shots.length + (shots.length === 1 ? ' shot' : ' shots'), durTxt: fmt(sd), shots,
        canDelete: p.sequences.length > 1, tileBd: overEnd ? 'var(--accent)' : 'var(--line-2)',
        sbBg: selShot && selShot.seqId === sq.id ? 'rgba(var(--ink-rgb),.06)' : 'transparent',
        onTitle: e => this.updSeq(sq.id, { title: e.target.value }),
        onAdd: () => this.addShot(sq.id), onDelete: () => this.delSeq(sq.id), onJump: () => this.jump(sq.id),
        onExport: () => this.openDesignExport({ kind: 'sequences', ids: [sq.id] }),
        onDragOverEnd: e => { if (!this.state.dragId) return; e.preventDefault(); if (this.state.overId !== 'end-' + sq.id) this.setState({ overId: 'end-' + sq.id }); },
        onDropEnd: e => { e.preventDefault(); this.dropBefore(this.state.dragId, null, sq.id); }
      };
    });
    const total = tc;
    const mix = K.TYPES.filter(t => typeDur[t.k]).map(t => ({ label: t.k, color: t.c, durTxt: fmt(typeDur[t.k]), pct: total ? Math.round(typeDur[t.k] / total * 100) + '%' : '0%', pctW: total ? (typeDur[t.k] / total * 100).toFixed(2) + '%' : '0%' }));
    const statusList = K.STATUSES.map(s => ({ label: s.label, color: s.c, count: stCount[s.k] || 0 }));

    let sel = { typeOpts: [], framingOpts: [], moveOpts: [], statusOpts: [], seqOpts: [] };
    if (selShot) {
      const S = selShot, up = patch => () => this.updShot(S.id, patch), seq = p.sequences.find(q => q.id === S.seqId);
      sel = {
        pos: (this.orderedIds().indexOf(S.id) + 1) + ' of ' + p.shots.length,
        num: nums[S.id], seqTitle: (seq && seq.title) || 'Untitled', img: S.img, hasImg: !!S.img, noImg: !S.img, framing: S.framing,
        dur: S.dur, durTxt: fmt(S.dur), desc: S.desc || '', audio: S.audio || '', loc: S.loc || '',
        descShort: S.desc || ((seq && seq.title) || 'Untitled'),
        sketchLabel: S.img ? 'Draw on frame' : 'Sketch frame', uploadLabel: S.photo || (S.img && !S.ink) ? 'Replace still' : 'Add still',
        typeOpts: K.TYPES.map(t => ({ ...chip(t.k === S.type, up({ type: t.k }), t.k, t.c), title: G.FOOTAGE[t.k] })),
        framingOpts: K.FRAMINGS.map(f => ({ ...chip(f === S.framing, up({ framing: f }), f), title: G.FRAMING[f] && `${G.FRAMING[f][0]}: ${G.FRAMING[f][1]}` })),
        moveOpts: K.MOVES.map(m => ({ ...chip(m === S.move, up({ move: m }), m), title: G.MOVES[m] })),
        statusOpts: K.STATUSES.map(s => chip(s.k === S.status, up({ status: s.k }), s.label, s.c)),
        typeNote: [S.type, G.FOOTAGE[S.type]],
        framingNote: G.FRAMING[S.framing] ? [`${S.framing} · ${G.FRAMING[S.framing][0]}`, G.FRAMING[S.framing][1]] : null,
        moveNote: [S.move, G.MOVES[S.move]],
        statusNote: [(K.STATUSES.find(x => x.k === S.status) || {}).label || S.status, G.STATUS[S.status]],
        seqOpts: p.sequences.map((q, i) => ({ ...chip(q.id === S.seqId, () => { if (q.id !== S.seqId) this.dropBefore(S.id, null, q.id); }, pad(i + 1) + ' · ' + (q.title || 'Untitled')), key: q.id }))
      };
    }

    const sbCapable = w >= 1180;
    const sbDocked = sbCapable && st.sbOpen && (!hasSel || w >= 1366);
    const sbShown = sbDocked || st.drawer;
    // macOS: leave room for the inset traffic lights (they disappear in full screen).
    const macInset = isMac && !st.fullscreen;
    const tlPad = Math.ceil(TL_PAD / (st.zoom || 1));
    const sb = sbDocked
      ? { pos: 'relative', top: 'auto', left: 'auto', bottom: 'auto', z: 1, flex: '0 0 264px', anim: 'uxFade .2s ease both', shadow: '0 0 0 transparent', padTop: 16 }
      : { pos: 'fixed', top: 'calc(env(safe-area-inset-top) + 10px)', left: 'calc(env(safe-area-inset-left) + 10px)', bottom: 'calc(env(safe-area-inset-bottom) + 10px)', z: 62, flex: 'none', anim: 'uxDrawer .3s cubic-bezier(.2,.8,.2,1) both', shadow: '0 24px 60px rgba(var(--shadow-rgb),.2)', padTop: macInset ? Math.ceil(52 / (st.zoom || 1)) : 16 };
    const inspW = w >= 1300 ? 400 : 360;
    const insp = compact
      ? { pos: 'fixed', top: 'calc(env(safe-area-inset-top) + 24px)', right: '0', bottom: '0', left: '0', width: 'auto', flex: 'none', z: 64, radius: '22px 22px 0 0', anim: 'uxSheetUp .34s cubic-bezier(.2,.8,.2,1) both', shadow: '0 -12px 40px rgba(var(--shadow-rgb),.2)' }
      : docked
        ? { pos: 'relative', top: 'auto', right: 'auto', bottom: 'auto', left: 'auto', width: inspW + 'px', flex: '0 0 ' + inspW + 'px', z: 2, radius: '18px', anim: 'uxFade .2s ease both', shadow: 'inset 0 1px 0 rgba(var(--glass),.75), 0 12px 32px rgba(var(--shadow-rgb),.07)' }
        : { pos: 'fixed', top: 'calc(env(safe-area-inset-top) + 10px)', right: 'calc(env(safe-area-inset-right) + 10px)', bottom: 'calc(env(safe-area-inset-bottom) + 10px)', left: 'auto', width: 'min(440px, calc(100vw - 20px))', flex: 'none', z: 64, radius: '20px', anim: 'uxSheetIn .32s cubic-bezier(.2,.8,.2,1) both', shadow: '0 24px 60px rgba(var(--shadow-rgb),.22)' };

    const views = [['board', 'Board', 'Board', 'grid_view'], ['strip', 'Strip', 'Strip', 'view_timeline'], ['script', 'A/V script', 'Script', 'article']].map(([k, label, short, icon]) => {
      const on = st.view === k;
      return { k, label, short, icon, onClick: () => this.setState({ view: k }), bg: on ? 'var(--surface)' : 'transparent', fg: on ? 'var(--ink)' : 'var(--ink-3)', sh: on ? '0 1px 2px rgba(var(--shadow-rgb),.12)' : 'none', tabBg: on ? 'var(--accent-tint)' : 'transparent', tabFg: on ? 'var(--accent-ink)' : 'var(--ink-3)' };
    });

    const hb = coarse ? 44 : 38;
    const ids = this.orderedIds(), selIdx = ids.indexOf(st.selId);
    const prevShot = selIdx > 0 ? p.shots.find(s => s.id === ids[selIdx - 1]) : null;
    const t = st.toast, clampDur = v => Math.max(0, Math.min(36000, v));
    const S = selShot;

    let dx = null;
    if (st.dx) {
      const d = st.dx, L = dxLayout(p), scope = this.dxScope(), sum = scope ? dxSelect(p, scope) : null;
      const pick = on => ({ bg: on ? 'var(--accent-tint)' : 'transparent', icon: on ? 'check_circle' : 'radio_button_unchecked', ic: on ? 'var(--accent)' : 'var(--line-2)' });
      dx = {
        busy: d.busy, dir: st.dxDir, isFilm: d.mode === 'film', isSeqs: d.mode === 'sequences', isShot: d.mode === 'shot',
        modes: [['film', 'Whole film'], ['sequences', 'Sequences'], ['shot', 'One shot']].map(([k, label]) => ({ k, label, ...chip(d.mode === k, () => this.dxPatch({ mode: k }), label) })),
        seqs: L.seqs.map(sq => { const on = d.seqIds.includes(sq.seq.id); return { id: sq.seq.id, num: sq.num, title: sq.title, meta: `${sq.shots.length} shot${sq.shots.length === 1 ? '' : 's'} · ${fmt(sq.dur)}`, ...pick(on), onClick: () => this.dxPatch({ seqIds: on ? d.seqIds.filter(x => x !== sq.seq.id) : [...d.seqIds, sq.seq.id] }) }; }),
        seqCount: `${d.seqIds.length} of ${L.seqs.length} selected`, allLabel: d.seqIds.length === L.seqs.length ? 'Clear' : 'Select all',
        toggleAll: () => this.dxPatch({ seqIds: d.seqIds.length === L.seqs.length ? [] : L.seqs.map(sq => sq.seq.id) }),
        shotGroups: L.seqs.map(sq => ({ id: sq.seq.id, label: `SEQ ${sq.num} · ${sq.title}`, shots: sq.shots.map(i => { const on = d.shotId === i.shot.id; return { id: i.shot.id, num: i.num, img: i.shot.img, framing: i.shot.framing, meta: `${i.shot.framing} · ${i.shot.dur || 0}s`, desc: i.shot.desc || 'No description', descFg: i.shot.desc ? 'var(--ink)' : 'var(--ink-3)', ...pick(on), onClick: () => this.dxPatch({ shotId: i.shot.id }) }; }) })),
        summary: sum && sum.shotCount ? `${sum.shotCount} shot${sum.shotCount === 1 ? '' : 's'} · ${fmt(sum.runtime)}` : '',
        summary2: sum && sum.shotCount ? `${sum.frames} frame${sum.frames === 1 ? '' : 's'} · ${sum.stills} still${sum.stills === 1 ? '' : 's'}` : '',
        empty: d.mode === 'sequences' ? 'Pick at least one sequence' : 'Nothing to export yet',
        canRun: !!(sum && sum.shotCount) && !d.busy,
        onDir: e => { this.setState({ dxDir: e.target.value }); this.saveUi({ designDirection: e.target.value }); },
        close: () => { if (!d.busy) this.setState({ dx: null }); },
        saveFolder: () => this.dxRun(false), saveZip: () => this.dxRun(true)
      };
    }

    const activeSeq = st.activeSeq || (p.sequences[0] && p.sequences[0].id);
    const seqChips = seqs.map(sq => {
      const on = sq.id === activeSeq;
      return { id: sq.id, num: sq.num, title: sq.titleDisp, dur: sq.durTxt, onClick: sq.onJump, bg: on ? 'var(--surface)' : 'transparent', fg: on ? 'var(--ink)' : 'var(--ink-2)', sh: on ? '0 1px 2px rgba(var(--shadow-rgb),.14)' : 'none' };
    });
    return {
      rail, notRail: !rail, headerNav: !compact && !rail, headTop: rail ? 6 : 10,
      headPadL: macInset ? tlPad : 10, skBarPadL: macInset && !rail ? tlPad - 3 : 7, skRailPadT: macInset && rail ? Math.ceil(40 / (st.zoom || 1)) : 6,
      showChips: !sbDocked && seqs.length > 1, seqChips, chipRef: this.chipRef, stripRef: this.stripRef, onMainScroll: this.onMainScroll,
      inspRef: this.inspRef, grabDown: this.grabDown, grabMove: this.grabMove, grabUp: this.grabUp,
      skDir: rail ? 'row' : 'column', tglLabel: compact || rail ? 'none' : 'inline',
      compact, notCompact: !compact, hb, hbIn: coarse ? 40 : 34, hbSm: coarse ? 40 : 34, hbChip: coarse ? 42 : 36,
      titleSize: compact ? 20 : 24, seqTitleSize: compact ? 26 : 32, phSize: compact ? 28 : 36,
      mainPad: compact ? '6px 4px' : '8px 10px', gridGap: compact ? 10 : 16, stripH: compact ? 100 : 128,
      scriptPad: compact ? '18px 16px 16px' : '24px 28px 20px', scriptThumb: compact ? 104 : 136,
      bodyPadB: compact ? 'calc(env(safe-area-inset-bottom) + 84px)' : 'calc(env(safe-area-inset-bottom) + 10px)',
      showRT: w >= 1000, canDrag: coarse ? 'false' : 'true',
      cardMin, aspectCss, aspectNum, seqs, mix, statusList, views, sel, hasSel, insp, sb, sbShown,
      drawerScrim: st.drawer && !sbDocked, inspScrim: hasSel && !docked,
      sbBtnIcon: sbCapable ? (sbDocked ? 'left_panel_close' : 'left_panel_open') : 'menu',
      sbBtnTitle: sbCapable ? 'Show or hide sidebar' : 'Sequences and overview',
      onSidebarBtn: () => this.toggleSidebar(),
      closeDrawer: () => this.setState({ drawer: false }),
      title: p.title, runtime: fmt(total), shotCount: p.shots.length + (p.shots.length === 1 ? ' shot' : ' shots'),
      isBoard: st.view === 'board', isStrip: st.view === 'strip', isScript: st.view === 'script',
      themeIcon: st.theme === 'dark' ? 'light_mode' : 'dark_mode',
      onToggleTheme: () => this.toggleTheme(),
      menu: st.menu, sketch: st.sketch && hasSel, dx,
      sx: this.syncVals(),
      glossOpen: st.glossOpen, openGloss: () => this.setState({ glossOpen: true, menu: false, drawer: false }), closeGloss: () => this.setState({ glossOpen: false }),
      aspectNote: [p.aspect, G.ASPECT[p.aspect]],
      exportForDesign: () => this.openDesignExport({ kind: 'film' }), exportShotForDesign: () => S && this.openDesignExport({ kind: 'shot', id: S.id }),
      toastOn: !!t, toastMsg: t ? t.msg : '', toastHasUndo: !!(t && t.undo), toastUndo: t && t.undo ? t.undo : () => {},
      toastBottom: compact && !st.sketch ? 'calc(env(safe-area-inset-bottom) + 90px)' : 'calc(env(safe-area-inset-bottom) + 24px)',
      onTitle: e => this.upd(p => ({ ...p, title: e.target.value })),
      onAddShot: () => this.addShot(), onAddSeq: () => this.addSeq(),
      onDragEnd: () => this.setState({ dragId: null, overId: null }),
      toggleMenu: () => this.setState(s => ({ menu: !s.menu })), closeMenu: () => this.setState({ menu: false }),
      mainRef: this.mainRef,
      closeInsp: () => this.setState({ selId: null }),
      selPrev: () => this.step(-1), selNext: () => this.step(1),
      onUpload: e => { const f = e.target.files && e.target.files[0]; e.target.value = ''; if (S) this.uploadTo(S.id, f); },
      removeImg: () => S && this.updShot(S.id, { img: null, photo: null, ink: null }),
      openSketch: () => this.setState({ sketch: true }),
      durDown: () => S && this.updShot(S.id, { dur: clampDur((S.dur || 0) - 1) }),
      durUp: () => S && this.updShot(S.id, { dur: clampDur((S.dur || 0) + 1) }),
      onDur: e => S && this.updShot(S.id, { dur: clampDur(parseInt(e.target.value, 10) || 0) }),
      onDesc: e => S && this.updShot(S.id, { desc: e.target.value }),
      onAudio: e => S && this.updShot(S.id, { audio: e.target.value }),
      onLoc: e => S && this.updShot(S.id, { loc: e.target.value }),
      moveEarlier: () => this.moveShot(-1), moveLater: () => this.moveShot(1),
      dupShot: () => this.dupShot(), delShot: () => this.delShot(),
      aspectOpts: Object.keys(K.ASPECTS).map(a => chip(a === p.aspect, () => this.upd(p => ({ ...p, aspect: a })), a)),
      exportJson: this.exportJson, importJson: this.importJson,
      newBoard: this.newBoard, loadSample: this.loadSample,

      skReserve: rail ? 24 : compact ? 230 : 170,
      toolOpts: K.TOOLS.map(tl => { const on = st.tool === tl.k; return { k: tl.k, title: tl.title, icon: tl.icon, onClick: () => this.setState({ tool: tl.k }), bg: on ? 'var(--surface)' : 'transparent', fg: on ? 'var(--accent-ink)' : 'var(--ink-3)', sh: on ? '0 1px 2px rgba(var(--shadow-rgb),.14)' : 'none' }; }),
      sizeOpts: K.SIZES.map(z => { const on = st.size === z.k; return { k: z.k, title: z.title, d: z.d, onClick: () => this.setState({ size: z.k }), bg: on ? 'var(--surface)' : 'transparent', sh: on ? '0 1px 2px rgba(var(--shadow-rgb),.14)' : 'none' }; }),
      colorOpts: K.COLORS.map(c => ({ hex: c.hex, title: c.title, onClick: () => this.setState({ color: c.hex, tool: st.tool === 'eraser' ? 'pen' : st.tool }), ring: st.color === c.hex && st.tool !== 'eraser' ? '0 0 0 2px var(--bg), 0 0 0 4px var(--accent)' : 'inset 0 0 0 1px rgba(255,255,255,.25)' })),
      undoOp: this._undo && this._undo.length ? 1 : 0.4, redoOp: this._redo && this._redo.length ? 1 : 0.4,
      liveOpacity: this.tool().alpha || 1,
      thirds: st.thirds, onionOn: st.onion && !!(prevShot && prevShot.img), prevImg: prevShot && prevShot.img ? prevShot.img : '',
      skPos: selIdx >= 0 ? `${selIdx + 1} / ${ids.length}` : '',
      skToggles: [
        { k: 'onion', icon: 'layers', label: 'Previous frame', title: 'Show the previous shot faintly underneath for continuity', on: st.onion, onClick: () => this.setState({ onion: !st.onion }) },
        { k: 'thirds', icon: 'grid_on', label: 'Thirds', title: 'Rule-of-thirds guide', on: st.thirds, onClick: () => this.setState({ thirds: !st.thirds }) },
        { k: 'pencil', icon: 'stylus', label: 'Pencil only', title: 'Only Apple Pencil draws. Fingers are ignored; two-finger tap undoes.', on: st.pencilOnly, onClick: () => { this._pencilTouched = true; this.setState({ pencilOnly: !st.pencilOnly }); } }
      ].map(g => ({ ...g, bg: g.on ? 'var(--accent-tint)' : 'transparent', fg: g.on ? 'var(--accent-ink)' : 'var(--ink-2)', bd: g.on ? 'var(--accent)' : 'var(--line-2)' })),
      showSkHint: w >= 1100,
      skHint: st.pencilOnly ? 'Pressure and tilt shading · two-finger tap to undo' : 'Draw with Pencil, finger or mouse',
      skUndo: this.skUndo, skRedo: this.skRedo, skClear: this.skClear, saveSketch: this.saveSketch, skCancel: this.skCancel,
      skPrevShot: () => this.skGo(-1), skNextShot: () => this.skGo(1),
      wrapRef: this.wrapRef, bgRef: this.bgRef, drawRef: this.drawRef, liveRef: this.liveRef, hoverRef: this.hoverRef,
      skDown: this.skDown, skMove: this.skMove, skUp: this.skUp, skLeave: this.skLeave
    };
  }

  render() {
    const v = this.renderVals();
    return (
      <>
        <Blobs />
        <div style={css('position:relative;z-index:1;height:100dvh;display:flex;flex-direction:column;overflow:hidden')}>
          <Header v={v} />
          <div style={css(`flex:1;min-height:0;display:flex;gap:10px;padding:10px calc(env(safe-area-inset-right) + 10px) ${v.bodyPadB} calc(env(safe-area-inset-left) + 10px)`)}>
            {v.rail && <Rail v={v} />}
            {v.drawerScrim && <div className="no-drag" onClick={v.closeDrawer} style={css('position:fixed;inset:0;background:rgba(10,10,14,.32);z-index:61;animation:uxFade .2s ease both')} />}
            {v.sbShown && <Sidebar v={v} />}
            <main ref={v.mainRef} onScroll={v.onMainScroll} style={css('flex:1;min-width:0;overflow:auto;position:relative;border-radius:14px;-webkit-overflow-scrolling:touch')}>
              {v.showChips && <SeqChips v={v} />}
              {v.isBoard && <BoardView v={v} />}
              {v.isStrip && <StripView v={v} />}
              {v.isScript && <ScriptView v={v} />}
            </main>
            {v.inspScrim && <div className="no-drag" onClick={v.closeInsp} style={css('position:fixed;inset:0;background:rgba(10,10,14,.32);z-index:63;animation:uxFade .2s ease both')} />}
            {v.hasSel && <Inspector v={v} />}
          </div>
          {v.compact && <TabBar v={v} />}
        </div>
        {v.menu && <BoardMenu v={v} />}
        {v.sketch && <SketchPad v={v} />}
        {v.dx && <DesignExportDialog dx={v.dx} aspectCss={v.aspectCss} />}
        {v.sx.open && <SyncDialog sx={v.sx} />}
        {v.glossOpen && <GlossaryDialog close={v.closeGloss} types={this.K.TYPES} />}
        {v.toastOn && (
          <div className="no-drag" style={css(`position:fixed;left:50%;bottom:${v.toastBottom};z-index:95;background:var(--ink);color:var(--bg);padding:10px 10px 10px 18px;border-radius:12px;display:flex;gap:12px;align-items:center;font-size:14.5px;font-weight:600;box-shadow:0 12px 30px rgba(var(--shadow-rgb),.25);white-space:nowrap;animation:uxToast .25s cubic-bezier(.2,.8,.2,1) both`)}>
            {v.toastMsg}
            {v.toastHasUndo && <button onClick={v.toastUndo} style={css('height:32px;padding:0 10px;border:0;border-radius:8px;background:transparent;color:var(--accent-tint);font-weight:800;font-size:14px;cursor:pointer')}>Undo</button>}
          </div>
        )}
      </>
    );
  }
}

// ——— Template pieces ———
const I = ({ s, st = '', children }) => <span style={css(`font:${s}px/1 'Material Symbols Outlined'${st ? ';' + st : ''}`)}>{children}</span>;
const LABEL = 'font-size:11.5px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:var(--ink-3)';
const GLASS = 'border:1px solid rgba(var(--glass),.62);box-shadow:inset 0 1px 0 rgba(var(--glass),.75),0 12px 32px rgba(var(--shadow-rgb),.07)';

function Blobs() {
  return (
    <div style={css('position:fixed;inset:0;z-index:0;pointer-events:none;overflow:hidden;background:var(--bg)')}>
      <div style={css('position:absolute;width:680px;height:680px;left:-180px;top:-220px;border-radius:50%;background:radial-gradient(closest-side,var(--blob-1),transparent)')} />
      <div style={css('position:absolute;width:760px;height:760px;right:-240px;top:16%;border-radius:50%;background:radial-gradient(closest-side,var(--blob-2),transparent)')} />
      <div style={css('position:absolute;width:600px;height:600px;left:36%;bottom:-300px;border-radius:50%;background:radial-gradient(closest-side,var(--blob-3),transparent)')} />
    </div>
  );
}

function Logo() {
  return (
    <div title="Docboard" style={css('width:30px;height:30px;border-radius:8px;background:var(--ink);position:relative;flex:none')}>
      <div style={css('position:absolute;left:7px;top:12px;width:17px;height:11px;border-radius:2.5px;border:2.5px solid var(--bg)')} />
      <div style={css('position:absolute;left:6px;top:6.5px;width:18px;height:4.5px;border-radius:1.5px;background:repeating-linear-gradient(-55deg,var(--accent) 0 3px,var(--ink) 3px 5px);transform:rotate(-13deg);transform-origin:left bottom')} />
    </div>
  );
}

function Header({ v }) {
  return (
    <header className="drag" style={css(`flex:none;margin:calc(env(safe-area-inset-top) + ${v.headTop}px) calc(env(safe-area-inset-right) + 10px) 0 calc(env(safe-area-inset-left) + 10px);border-radius:16px;background:rgba(var(--paper-rgb),.42);backdrop-filter:blur(20px) saturate(150%);-webkit-backdrop-filter:blur(20px) saturate(150%);${GLASS};display:flex;align-items:center;gap:8px;padding:8px 8px 8px ${v.headPadL}px;z-index:30`)}>
      {v.notRail && (
        <button onClick={v.onSidebarBtn} title={v.sbBtnTitle} className="hv-tint ac-95" style={css(`width:${v.hb}px;height:${v.hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;flex:none;transition:background-color .18s,color .18s,transform .18s`)}><I s={22}>{v.sbBtnIcon}</I></button>
      )}
      <Logo />
      <input value={v.title ?? ''} onChange={v.onTitle} aria-label="Film title" placeholder="Untitled documentary" style={css(`flex:1 1 auto;min-width:60px;border:0;background:transparent;font-family:'Newsreader',serif;font-size:${v.titleSize}px;font-weight:500;letter-spacing:-.01em;line-height:1.15;padding:2px 4px;outline:none;text-overflow:ellipsis`)} />
      {v.showRT && (
        <div style={css("display:flex;align-items:center;gap:6px;font:500 12.5px/1 'JetBrains Mono';color:var(--ink-3);white-space:nowrap;flex:none;padding:0 6px")}><I s={16}>timer</I><span style={css('color:var(--ink);font-weight:600')}>{v.runtime}</span>· {v.shotCount}</div>
      )}
      {v.headerNav && (
        <div style={css('display:flex;padding:3px;border-radius:12px;background:rgba(var(--ink-rgb),.06);gap:2px;flex:none')}>
          {v.views.map(x => (
            <button key={x.k} onClick={x.onClick} className="ac-96" style={css(`height:${v.hbIn}px;padding:0 12px;display:inline-flex;align-items:center;gap:6px;border:0;border-radius:9px;background:${x.bg};color:${x.fg};box-shadow:${x.sh};font-weight:700;font-size:13.5px;cursor:pointer;white-space:nowrap;transition:background-color .18s,color .18s,box-shadow .2s,transform .18s`)}><I s={18}>{x.icon}</I>{x.label}</button>
          ))}
        </div>
      )}
      {v.sx.showHeader && (
        <button onClick={v.sx.openDialog} title={`Google Drive sync · ${v.sx.line}`} className="hv-tint ac-95" style={css(`width:${v.hb}px;height:${v.hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:${v.sx.tone === 'var(--danger)' ? 'var(--danger)' : 'var(--ink-2)'};cursor:pointer;flex:none;transition:background-color .18s,color .18s,transform .18s`)}><I s={21}>{v.sx.icon}</I></button>
      )}
      <button onClick={v.onToggleTheme} title="Light or dark" className="hv-tint ac-95" style={css(`width:${v.hb}px;height:${v.hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;flex:none;transition:background-color .18s,color .18s,transform .18s`)}><I s={21}>{v.themeIcon}</I></button>
      {v.headerNav && (
        <button onClick={v.onAddShot} title="New shot (N)" className="hv-bright ac-97" style={css(`height:${v.hb}px;padding:0 14px 0 10px;display:inline-flex;align-items:center;gap:6px;border:0;border-radius:10px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:14.5px;cursor:pointer;flex:none;transition:filter .18s,transform .18s`)}><I s={20}>add</I>Shot</button>
      )}
      <button onClick={v.toggleMenu} title="Board options" className="hv-bdc ac-95" style={css(`width:${v.hb}px;height:${v.hb}px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer;flex:none;transition:border-color .18s,color .18s,transform .18s`)}><I s={20}>more_horiz</I></button>
    </header>
  );
}

function Rail({ v }) {
  return (
    <nav className="no-drag" style={css(`flex:0 0 64px;display:flex;flex-direction:column;align-items:center;gap:4px;padding:6px;border-radius:18px;background:rgba(var(--paper-rgb),.55);backdrop-filter:blur(24px) saturate(150%);-webkit-backdrop-filter:blur(24px) saturate(150%);${GLASS};overflow-y:auto;scrollbar-width:none`)}>
      <button onClick={v.onSidebarBtn} title="Sequences and overview" className="ac-94" style={css('width:52px;height:44px;flex:none;display:grid;place-items:center;border:0;border-radius:12px;background:transparent;color:var(--ink-2);cursor:pointer')}><I s={22}>menu</I></button>
      <div style={css('width:28px;height:1px;flex:none;background:var(--line-2);margin:2px 0')} />
      {v.views.map(x => (
        <button key={x.k} onClick={x.onClick} title={x.label} className="ac-94" style={css(`width:52px;height:52px;flex:none;border:0;border-radius:14px;background:${x.tabBg};color:${x.tabFg};display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;cursor:pointer;transition:background-color .18s,color .18s,transform .18s`)}><I s={22}>{x.icon}</I><span style={css('font-size:10.5px;font-weight:700')}>{x.short}</span></button>
      ))}
      <div style={css('flex:1;min-height:6px')} />
      <button onClick={v.onAddShot} title="New shot" className="ac-94" style={css('width:52px;height:52px;flex:none;border:0;border-radius:16px;background:var(--accent);color:var(--on-accent);display:grid;place-items:center;cursor:pointer;transition:transform .18s')}><I s={26}>add</I></button>
    </nav>
  );
}

function Sidebar({ v }) {
  const sb = v.sb;
  return (
    <aside className="no-drag" style={css(`position:${sb.pos};top:${sb.top};left:${sb.left};bottom:${sb.bottom};z-index:${sb.z};width:264px;flex:${sb.flex};animation:${sb.anim};background:rgba(var(--glass),.55);backdrop-filter:blur(24px) saturate(150%);-webkit-backdrop-filter:blur(24px) saturate(150%);border:1px solid rgba(var(--glass),.62);border-radius:18px;box-shadow:inset 0 1px 0 rgba(var(--glass),.75),0 12px 32px rgba(var(--shadow-rgb),.07),${sb.shadow};overflow:auto;padding:${sb.padTop}px 10px 16px;display:flex;flex-direction:column;gap:24px;-webkit-overflow-scrolling:touch`)}>
      <div style={css('display:flex;flex-direction:column;gap:2px')}>
        <div style={css('display:flex;align-items:center;justify-content:space-between;padding:0 10px 8px')}><span style={css(LABEL)}>Sequences</span><span style={css("font:500 12px/1 'JetBrains Mono';color:var(--ink-3)")}>{v.runtime}</span></div>
        {v.seqs.map(sq => (
          <button key={sq.id} onClick={sq.onJump} onDragOver={sq.onDragOverEnd} onDrop={sq.onDropEnd} className="hv-s2 ac-98" style={css(`display:grid;grid-template-columns:24px minmax(0,1fr) auto;align-items:center;gap:6px;min-height:42px;padding:6px 10px;border:0;border-radius:10px;background:${sq.sbBg};text-align:left;cursor:pointer;transition:background-color .18s,transform .18s`)}>
            <span style={css("font:600 12px/1 'JetBrains Mono';color:var(--accent)")}>{sq.num}</span>
            <span style={css('font-weight:700;font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis')}>{sq.titleDisp}</span>
            <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{sq.durTxt}</span>
          </button>
        ))}
        <button onClick={v.onAddSeq} className="hv-tint" style={css('display:flex;align-items:center;gap:8px;min-height:42px;padding:0 10px;border:0;border-radius:10px;background:transparent;color:var(--ink-3);font-weight:600;font-size:14px;text-align:left;cursor:pointer;transition:background-color .18s,color .18s')}><I s={19}>add</I>Add sequence</button>
      </div>
      <div style={css('display:flex;flex-direction:column;gap:10px;padding:0 10px')}>
        <span style={css(LABEL)}>Footage mix</span>
        <div style={css('display:flex;height:8px;border-radius:4px;overflow:hidden;background:rgba(var(--ink-rgb),.07);gap:2px')}>
          {v.mix.map(m => <div key={m.label} style={css(`width:${m.pctW};background:${m.color}`)} />)}
        </div>
        {v.mix.map(m => (
          <div key={m.label} style={css('display:grid;grid-template-columns:10px minmax(0,1fr) auto 36px;gap:8px;align-items:center;font-size:13.5px')}>
            <span style={css(`width:8px;height:8px;border-radius:50%;background:${m.color}`)} /><span style={css('font-weight:600')}>{m.label}</span>
            <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{m.durTxt}</span><span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3);text-align:right")}>{m.pct}</span>
          </div>
        ))}
      </div>
      <div style={css('display:flex;flex-direction:column;gap:8px;padding:0 10px')}>
        <span style={css(LABEL)}>Shot status</span>
        {v.statusList.map(sl => (
          <div key={sl.label} style={css('display:grid;grid-template-columns:10px minmax(0,1fr) auto;gap:8px;align-items:center;font-size:13.5px')}><span style={css(`width:8px;height:8px;border-radius:50%;background:${sl.color}`)} /><span style={css('font-weight:600')}>{sl.label}</span><span style={css("font:500 12px/1 'JetBrains Mono';color:var(--ink-3)")}>{sl.count}</span></div>
        ))}
      </div>
      <div style={css('margin-top:auto;margin-left:6px;margin-right:6px;padding:12px;border-radius:12px;background:var(--accent-tint);color:var(--accent-ink);display:flex;gap:10px;font-size:13px;line-height:1.45')}><I s={20} st="flex:none">stylus</I><span>Tap any frame with Apple Pencil to start sketching it.</span></div>
    </aside>
  );
}

function SeqChips({ v }) {
  return (
    <div style={css('position:sticky;top:0;left:0;z-index:6;margin-bottom:6px;padding:5px;border-radius:14px;background:rgba(var(--paper-rgb),.6);backdrop-filter:blur(20px) saturate(150%);-webkit-backdrop-filter:blur(20px) saturate(150%);border:1px solid rgba(var(--glass),.62);box-shadow:inset 0 1px 0 rgba(var(--glass),.75),0 8px 24px rgba(var(--shadow-rgb),.06)')}>
      <div ref={v.chipRef} style={css('display:flex;gap:4px;overflow-x:auto;scrollbar-width:none;-webkit-overflow-scrolling:touch;position:relative')}>
        {v.seqChips.map(c => (
          <button key={c.id} data-seq={c.id} onClick={c.onClick} className="ac-96" style={css(`flex:none;height:${v.hbChip}px;padding:0 12px 0 10px;display:inline-flex;align-items:center;gap:7px;border-radius:10px;border:0;background:${c.bg};color:${c.fg};box-shadow:${c.sh};font-size:13.5px;font-weight:700;white-space:nowrap;cursor:pointer;transition:background-color .18s,color .18s,box-shadow .2s,transform .18s`)}><span style={css("font:600 11px/1 'JetBrains Mono';color:var(--accent)")}>{c.num}</span>{c.title}<span style={css("font:500 11px/1 'JetBrains Mono';color:var(--ink-3)")}>{c.dur}</span></button>
        ))}
        <button onClick={v.onAddSeq} title="New sequence" className="hv-c" style={css(`flex:none;width:${v.hbChip}px;height:${v.hbChip}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-3);cursor:pointer`)}><I s={20}>add</I></button>
      </div>
    </div>
  );
}

function Thirds({ a = '.08' }) {
  const c = `rgba(var(--ink-rgb),${a})`;
  return (
    <>
      <div style={css(`position:absolute;left:33.33%;top:0;bottom:0;width:1px;background:${c}`)} /><div style={css(`position:absolute;left:66.66%;top:0;bottom:0;width:1px;background:${c}`)} /><div style={css(`position:absolute;top:33.33%;left:0;right:0;height:1px;background:${c}`)} /><div style={css(`position:absolute;top:66.66%;left:0;right:0;height:1px;background:${c}`)} />
    </>
  );
}

const IMG = 'position:absolute;inset:0;width:100%;height:100%;object-fit:cover;display:block';

function BoardView({ v }) {
  return (
    <div style={css(`padding:${v.mainPad};padding-bottom:120px;display:flex;flex-direction:column;gap:36px;animation:uxRise .3s cubic-bezier(.2,.8,.2,1) both`)}>
      {v.seqs.map(sq => (
        <section key={sq.id} id={sq.domId} style={css('display:flex;flex-direction:column;gap:14px')}>
          <div style={css('display:flex;align-items:flex-end;gap:6px 14px;flex-wrap:wrap;padding-bottom:10px;border-bottom:1px solid var(--line-2)')}>
            <div style={css('display:flex;flex-direction:column;gap:2px;flex:1 1 220px;min-width:0')}>
              <span style={css("font:600 11.5px/1.4 'JetBrains Mono';letter-spacing:.1em;color:var(--accent)")}>{sq.label}</span>
              <input value={sq.title ?? ''} onChange={sq.onTitle} placeholder="Untitled sequence" aria-label="Sequence title" style={css(`border:0;background:transparent;font-family:'Newsreader',serif;font-size:${v.seqTitleSize}px;font-weight:500;letter-spacing:-.01em;line-height:1.1;outline:none;padding:0;width:100%;min-width:0`)} />
            </div>
            <div style={css('display:flex;align-items:center;gap:6px')}>
              <span style={css("font:500 12px/1 'JetBrains Mono';color:var(--ink-3);white-space:nowrap;padding-right:4px")}>{sq.count} · {sq.durTxt}</span>
              <button onClick={sq.onAdd} title="Add a shot to this sequence" className="hv-bdc ac-97" style={css(`height:${v.hbSm}px;padding:0 12px 0 8px;display:inline-flex;align-items:center;gap:4px;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);font-weight:700;font-size:13.5px;cursor:pointer;transition:border-color .18s,color .18s,transform .18s`)}><I s={18}>add</I>Shot</button>
              <button onClick={sq.onExport} title="Export this sequence for Claude Design" className="hv-bdc" style={css(`width:${v.hbSm}px;height:${v.hbSm}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-3);cursor:pointer;transition:background-color .18s,color .18s`)}><I s={19}>auto_awesome</I></button>
              {sq.canDelete && (
                <button onClick={sq.onDelete} title="Delete sequence" className="hv-danger" style={css(`width:${v.hbSm}px;height:${v.hbSm}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-3);cursor:pointer;transition:background-color .18s,color .18s`)}><I s={19}>delete</I></button>
              )}
            </div>
          </div>
          <div style={css(`display:grid;grid-template-columns:repeat(auto-fill,minmax(${v.cardMin}px,1fr));gap:${v.gridGap}px`)}>
            {sq.shots.map(s => (
              <div key={s.id} draggable={v.canDrag} onPointerDown={s.onPtr} onClick={s.onClick} onDragStart={s.onDragStart} onDragOver={s.onDragOver} onDrop={s.onDrop} onDragEnd={v.onDragEnd} className="hv-lift ac-985" style={css(`background:var(--card);border-radius:14px;box-shadow:${s.ring};opacity:${s.opacity};padding:7px;cursor:pointer;display:flex;flex-direction:column;gap:2px;transition:box-shadow .18s,transform .18s cubic-bezier(.2,.8,.2,1)`)}>
                <div style={css(`position:relative;aspect-ratio:${v.aspectCss};background:var(--frame);border-radius:9px;overflow:hidden`)}>
                  {s.hasImg && <img src={s.img} alt="" draggable="false" style={css(IMG)} />}
                  {s.noImg && (
                    <div style={css('position:absolute;inset:0')}>
                      <Thirds />
                      <div style={css('position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px')}>
                        <span style={css(`font-family:'Newsreader',serif;font-style:italic;font-size:${v.phSize}px;line-height:1;color:rgba(var(--ink-rgb),.42)`)}>{s.framing}</span>
                        <span style={css("font:600 10px/1 'JetBrains Mono';letter-spacing:.12em;text-transform:uppercase;color:var(--ink-3)")}>{s.move}</span>
                      </div>
                    </div>
                  )}
                  <span style={css("position:absolute;top:7px;left:7px;background:var(--ink);color:var(--bg);font:600 11px/1 'JetBrains Mono';padding:4px 6px;border-radius:5px")}>{s.num}</span>
                  <span title={s.statusLabel} style={css(`position:absolute;top:9px;right:9px;width:10px;height:10px;border-radius:50%;background:${s.statusColor};box-shadow:0 0 0 2px var(--card)`)} />
                  <span style={css("position:absolute;bottom:7px;right:7px;background:rgba(20,18,16,.78);color:#FBF9F4;font:500 11px/1 'JetBrains Mono';padding:4px 6px;border-radius:5px")}>{s.durTxt}</span>
                </div>
                <div style={css('padding:8px 5px 5px;display:flex;flex-direction:column;gap:5px')}>
                  <div style={css('display:flex;flex-wrap:wrap;align-items:center;gap:3px 6px;font-size:12.5px;color:var(--ink-3)')}>
                    <span style={css(`width:7px;height:7px;border-radius:50%;background:${s.typeColor}`)} /><span style={css('color:var(--ink);font-weight:700')}>{s.type}</span><span style={css('white-space:nowrap')}>· {s.framing} · {s.move}</span>
                  </div>
                  <div style={css(`font-size:14px;line-height:1.4;color:${s.descColor};display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;text-wrap:pretty`)}>{s.descTxt}</div>
                  {s.showAudio && (
                    <div style={css('display:flex;gap:6px;align-items:baseline;font-size:13px;line-height:1.4;color:var(--ink-3)')}><span style={css("font:600 9.5px/1 'JetBrains Mono';letter-spacing:.1em;flex:none")}>AUD</span><span style={css("font-family:'Newsreader',serif;font-style:italic;font-size:14px;display:-webkit-box;-webkit-line-clamp:1;-webkit-box-orient:vertical;overflow:hidden")}>{s.audio}</span></div>
                  )}
                </div>
              </div>
            ))}
            <button onClick={sq.onAdd} onDragOver={sq.onDragOverEnd} onDrop={sq.onDropEnd} className="hv-tile" style={css(`min-height:150px;border:1.5px dashed ${sq.tileBd};border-radius:14px;background:transparent;color:var(--ink-3);font-weight:600;font-size:14px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;cursor:pointer;transition:border-color .18s,color .18s,background-color .18s`)}><I s={28}>add</I>Add shot</button>
          </div>
        </section>
      ))}
      <button onClick={v.onAddSeq} className="hv-bdc ac-97" style={css('align-self:flex-start;height:44px;padding:0 16px 0 12px;display:inline-flex;align-items:center;gap:8px;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);font-weight:700;font-size:14.5px;cursor:pointer;transition:border-color .18s,color .18s,transform .18s')}><I s={20}>variables</I>New sequence</button>
    </div>
  );
}

function StripView({ v }) {
  return (
    <div style={css(`padding:${v.mainPad};padding-bottom:110px;display:flex;flex-direction:column;gap:12px;animation:uxRise .3s cubic-bezier(.2,.8,.2,1) both`)}>
      <div ref={v.stripRef} style={css('overflow-x:auto;padding:4px 2px 18px;-webkit-overflow-scrolling:touch;position:relative')}>
        <div style={css('display:flex;gap:28px;width:max-content;align-items:flex-start')}>
          {v.seqs.map(sq => (
            <div key={sq.id} id={sq.domId} style={css('display:flex;flex-direction:column;gap:12px')}>
              <div style={css('display:flex;align-items:baseline;gap:10px;padding-bottom:8px;border-bottom:1px solid var(--line-2)')}>
                <span style={css("font:600 11.5px/1 'JetBrains Mono';letter-spacing:.1em;color:var(--accent)")}>{sq.label}</span>
                <span style={css("font-family:'Newsreader',serif;font-size:24px;font-weight:500;line-height:1.1;white-space:nowrap")}>{sq.titleDisp}</span>
                <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{sq.durTxt}</span>
              </div>
              <div style={css('display:flex;gap:6px;align-items:flex-start')}>
                {sq.shots.map(s => (
                  <div key={s.id} draggable={v.canDrag} onPointerDown={s.onPtr} onClick={s.onClick} onDragStart={s.onDragStart} onDragOver={s.onDragOver} onDrop={s.onDrop} onDragEnd={v.onDragEnd} style={css(`width:${s.stripW}px;opacity:${s.opacity};flex:none;display:flex;flex-direction:column;gap:7px;cursor:pointer`)}>
                    <div style={css(`height:4px;border-radius:2px;background:${s.typeColor}`)} />
                    <div style={css(`position:relative;height:${v.stripH}px;border-radius:10px;overflow:hidden;background:var(--frame);box-shadow:${s.ring}`)}>
                      {s.hasImg && <img src={s.img} alt="" draggable="false" style={css(IMG)} />}
                      {s.noImg && <div style={css("position:absolute;inset:0;display:flex;align-items:center;justify-content:center;font-family:'Newsreader',serif;font-style:italic;font-size:30px;color:rgba(var(--ink-rgb),.42)")}>{s.framing}</div>}
                      <span style={css("position:absolute;top:7px;left:7px;background:var(--ink);color:var(--bg);font:600 11px/1 'JetBrains Mono';padding:4px 6px;border-radius:5px")}>{s.num}</span>
                      <span style={css(`position:absolute;top:9px;right:9px;width:9px;height:9px;border-radius:50%;background:${s.statusColor};box-shadow:0 0 0 2px var(--card)`)} />
                    </div>
                    <div style={css("display:flex;justify-content:space-between;gap:8px;font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}><span>{s.tcIn}</span><span style={css('color:var(--ink)')}>{s.durTxt}</span></div>
                    <div style={css(`font-size:13.5px;line-height:1.4;color:${s.descColor};display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden`)}>{s.descTxt}</div>
                    <div style={css("font-family:'Newsreader',serif;font-style:italic;font-size:14px;line-height:1.35;color:var(--ink-3);display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden")}>{s.audioTxt}</div>
                  </div>
                ))}
                <button onClick={sq.onAdd} onDragOver={sq.onDragOverEnd} onDrop={sq.onDropEnd} title="Add shot" className="hv-bdc" style={css(`margin-top:11px;width:56px;height:${v.stripH}px;flex:none;border:1.5px dashed ${sq.tileBd};border-radius:10px;background:transparent;color:var(--ink-3);display:grid;place-items:center;cursor:pointer;transition:border-color .18s,color .18s`)}><I s={24}>add</I></button>
              </div>
            </div>
          ))}
        </div>
      </div>
      <div style={css('display:flex;align-items:center;gap:8px;font-size:13px;color:var(--ink-3)')}><I s={17}>swipe</I>Block width follows shot length. Swipe sideways to move through the film.</div>
    </div>
  );
}

function ScriptView({ v }) {
  return (
    <div style={css(`max-width:1100px;margin:0 auto;padding:${v.mainPad};padding-bottom:120px;display:flex;flex-direction:column;gap:22px;animation:uxRise .3s cubic-bezier(.2,.8,.2,1) both`)}>
      {v.seqs.map(sq => (
        <section key={sq.id} id={sq.domId} style={css(`background:var(--card);border:1px solid rgba(var(--glass),.75);border-radius:20px;box-shadow:var(--shadow);padding:${v.scriptPad};display:flex;flex-direction:column`)}>
          <div style={css('display:flex;align-items:baseline;gap:6px 12px;flex-wrap:wrap;padding-bottom:12px;border-bottom:1px solid var(--line)')}>
            <span style={css("font:600 11.5px/1 'JetBrains Mono';letter-spacing:.1em;color:var(--accent)")}>{sq.label}</span>
            <span style={css(`font-family:'Newsreader',serif;font-size:${v.seqTitleSize}px;font-weight:500;letter-spacing:-.01em;line-height:1.1;flex:1 1 auto`)}>{sq.titleDisp}</span>
            <span style={css("font:500 12px/1 'JetBrains Mono';color:var(--ink-3)")}>{sq.count} · {sq.durTxt}</span>
          </div>
          {sq.shots.map(s => (
            <div key={s.id} style={css('display:flex;flex-wrap:wrap;gap:12px 22px;padding:16px 0;border-bottom:1px solid var(--line)')}>
              <div style={css("flex:0 0 56px;display:flex;flex-direction:column;gap:5px;font-family:'JetBrains Mono'")}>
                <span style={css('font-size:14px;font-weight:600')}>{s.num}</span><span style={css('font-size:11.5px;color:var(--ink-3)')}>{s.tcIn}</span><span style={css('font-size:11.5px;color:var(--ink-3)')}>+{s.durTxt}</span>
              </div>
              <div style={css('flex:1 1 300px;min-width:0;display:flex;gap:14px')}>
                <div onPointerDown={s.onPtr} onClick={s.onClick} style={css(`flex:0 0 ${v.scriptThumb}px;align-self:flex-start;position:relative;aspect-ratio:${v.aspectCss};border-radius:8px;overflow:hidden;background:var(--frame);box-shadow:${s.ring};cursor:pointer`)}>
                  {s.hasImg && <img src={s.img} alt="" style={css(IMG)} />}
                  {s.noImg && <div style={css("position:absolute;inset:0;display:flex;align-items:center;justify-content:center;font-family:'Newsreader',serif;font-style:italic;font-size:22px;color:rgba(var(--ink-rgb),.42)")}>{s.framing}</div>}
                </div>
                <div style={css('flex:1;min-width:0;display:flex;flex-direction:column;gap:6px')}>
                  <div style={css('display:flex;flex-wrap:wrap;align-items:center;gap:3px 6px;font-size:12.5px;color:var(--ink-3)')}><span style={css("font:600 10px/1 'JetBrains Mono';letter-spacing:.12em;margin-right:4px")}>VIDEO</span><span style={css(`width:7px;height:7px;border-radius:50%;background:${s.typeColor}`)} /><span style={css('color:var(--ink);font-weight:700')}>{s.type}</span><span style={css('white-space:nowrap')}>· {s.framing} · {s.move}</span></div>
                  <textarea value={s.desc} onChange={s.onDesc} placeholder="What we see…" rows={2} style={css('width:100%;border:0;background:transparent;resize:none;field-sizing:content;min-height:2.9em;font-size:16px;line-height:1.45;padding:0;outline:none')} />
                </div>
              </div>
              <div style={css('flex:1 1 240px;min-width:0;display:flex;flex-direction:column;gap:6px')}>
                <span style={css("font:600 10px/18px 'JetBrains Mono';letter-spacing:.12em;color:var(--ink-3)")}>AUDIO</span>
                <textarea value={s.audio} onChange={s.onAudio} placeholder="VO, interview bite, music, SFX…" rows={2} style={css("width:100%;border:0;background:transparent;resize:none;field-sizing:content;min-height:2.9em;font-family:'Newsreader',serif;font-size:19px;line-height:1.35;padding:0;outline:none")} />
              </div>
            </div>
          ))}
          <button onClick={sq.onAdd} className="hv-bdc" style={css('align-self:flex-start;margin-top:14px;height:40px;padding:0 14px 0 10px;display:inline-flex;align-items:center;gap:6px;border:1px dashed var(--line-2);border-radius:10px;background:transparent;color:var(--ink-3);font-weight:600;font-size:13.5px;cursor:pointer;transition:border-color .18s,color .18s')}><I s={18}>add</I>Add shot</button>
        </section>
      ))}
    </div>
  );
}

function Chips({ list, kind, hbChip }) {
  return list.map(o => {
    const key = o.key || o.label;
    if (kind === 'dot') return <button key={key} onClick={o.onClick} title={o.title} className="ac-96" style={css(`height:${hbChip}px;padding:0 13px 0 11px;display:inline-flex;align-items:center;gap:7px;border-radius:999px;border:1px solid ${o.bd};background:${o.bg};color:${o.fg};font-size:14px;font-weight:600;cursor:pointer;transition:background-color .18s,border-color .18s,color .18s,transform .18s`)}><span style={css(`width:8px;height:8px;border-radius:50%;background:${o.dot}`)} />{o.label}</button>;
    if (kind === 'framing') return <button key={key} onClick={o.onClick} title={o.title} className="ac-96" style={css(`height:${hbChip}px;min-width:48px;padding:0 12px;border-radius:999px;border:1px solid ${o.bd};background:${o.bg};color:${o.fg};font-size:14px;font-weight:600;cursor:pointer;transition:background-color .18s,border-color .18s,color .18s,transform .18s`)}>{o.label}</button>;
    if (kind === 'seq') return <button key={key} onClick={o.onClick} title={o.title} className="ac-96" style={css(`height:${hbChip}px;max-width:100%;padding:0 13px;border-radius:999px;border:1px solid ${o.bd};background:${o.bg};color:${o.fg};font-size:14px;font-weight:600;cursor:pointer;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;transition:background-color .18s,border-color .18s,color .18s,transform .18s`)}>{o.label}</button>;
    return <button key={key} onClick={o.onClick} title={o.title} className="ac-96" style={css(`height:${hbChip}px;padding:0 12px;border-radius:999px;border:1px solid ${o.bd};background:${o.bg};color:${o.fg};font-size:14px;font-weight:600;cursor:pointer;transition:background-color .18s,border-color .18s,color .18s,transform .18s`)}>{o.label}</button>;
  });
}

function Field({ label, children, onHelp }) {
  return (
    <div style={css('display:flex;flex-direction:column;gap:9px')}>
      <div style={css('display:flex;align-items:center;gap:6px')}>
        <span style={css(LABEL + ';flex:1')}>{label}</span>
        {onHelp && <button onClick={onHelp} style={css('display:inline-flex;align-items:center;gap:4px;border:0;background:transparent;color:var(--accent);font-weight:600;font-size:12.5px;cursor:pointer;padding:0')}><I s={16}>help</I>What do these mean?</button>}
      </div>
      {children}
    </div>
  );
}

/** One line under a chip group: what the selected value means. */
function Note({ n }) {
  if (!n || !n[1]) return null;
  return <div style={css('font-size:13px;line-height:1.45;color:var(--ink-3)')}><b style={css('color:var(--ink-2);font-weight:700;margin-right:6px')}>{n[0]}</b>{n[1]}</div>;
}

function Inspector({ v }) {
  const i = v.insp, sel = v.sel, hb = v.hb;
  const WRAP = 'display:flex;flex-wrap:wrap;gap:6px';
  return (
    <aside ref={v.inspRef} className="no-drag" style={css(`position:${i.pos};top:${i.top};right:${i.right};bottom:${i.bottom};left:${i.left};width:${i.width};flex:${i.flex};z-index:${i.z};border-radius:${i.radius};animation:${i.anim};box-shadow:${i.shadow};background:rgba(var(--paper-rgb),.92);backdrop-filter:blur(24px) saturate(150%);-webkit-backdrop-filter:blur(24px) saturate(150%);border:1px solid rgba(var(--glass),.7);display:flex;flex-direction:column;min-height:0;overflow:hidden`)}>
      {v.compact && <div onPointerDown={v.grabDown} onPointerMove={v.grabMove} onPointerUp={v.grabUp} onPointerCancel={v.grabUp} title="Drag down to close" style={css('display:flex;justify-content:center;align-items:center;height:22px;flex:none;touch-action:none;cursor:grab')}><span style={css('width:40px;height:5px;border-radius:3px;background:rgba(var(--ink-rgb),.22)')} /></div>}
      <div style={css('display:flex;align-items:center;gap:4px;padding:10px 10px 10px 18px;border-bottom:1px solid var(--line);flex:none')}>
        <div style={css('display:flex;flex-direction:column;gap:2px;flex:1;min-width:0')}>
          <span style={css("font:600 11.5px/1.3 'JetBrains Mono';letter-spacing:.1em;color:var(--accent)")}>SHOT {sel.num}</span>
          <span style={css("font-family:'Newsreader',serif;font-size:21px;font-weight:500;line-height:1.15;white-space:nowrap;overflow:hidden;text-overflow:ellipsis")}>{sel.seqTitle}</span>
        </div>
        {v.notCompact && (
          <>
            <button onClick={v.selPrev} title="Previous shot (←)" className="hv-s2 ac-94" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;transition:background-color .18s,transform .18s`)}><I s={22}>chevron_left</I></button>
            <button onClick={v.selNext} title="Next shot (→)" className="hv-s2 ac-94" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;transition:background-color .18s,transform .18s`)}><I s={22}>chevron_right</I></button>
          </>
        )}
        <button onClick={v.closeInsp} title="Close (Esc)" className="hv-bd ac-94" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer;transition:border-color .18s,transform .18s`)}><I s={20}>close</I></button>
      </div>

      <div style={css('flex:1;min-height:0;overflow:auto;padding:16px 16px calc(env(safe-area-inset-bottom) + 28px);display:flex;flex-direction:column;gap:22px;-webkit-overflow-scrolling:touch')}>
        <div style={css('display:flex;flex-direction:column;gap:10px')}>
          <div onClick={v.openSketch} title="Sketch this frame" style={css(`position:relative;aspect-ratio:${v.aspectCss};max-height:440px;border-radius:12px;overflow:hidden;background:var(--frame);cursor:pointer;box-shadow:inset 0 0 0 1px rgba(var(--ink-rgb),.06)`)}>
            {sel.hasImg && <img src={sel.img} alt="" style={css(IMG)} />}
            {sel.noImg && (
              <div style={css('position:absolute;inset:0')}>
                <Thirds />
                <div style={css('position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:8px;padding:16px;text-align:center')}>
                  <span style={css("font-family:'Newsreader',serif;font-style:italic;font-size:44px;line-height:1;color:rgba(var(--ink-rgb),.42)")}>{sel.framing}</span>
                  <span style={css('display:inline-flex;align-items:center;gap:6px;font-size:13px;font-weight:600;color:var(--ink-3)')}><I s={17}>stylus</I>Tap to sketch, or upload a still</span>
                </div>
              </div>
            )}
          </div>
          <div style={css('display:flex;flex-wrap:wrap;gap:8px')}>
            <button onClick={v.openSketch} className="hv-bright ac-97" style={css(`height:${hb}px;padding:0 14px 0 11px;display:inline-flex;align-items:center;gap:7px;border:0;border-radius:10px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:14.5px;cursor:pointer;transition:filter .18s,transform .18s`)}><I s={19}>draw</I>{sel.sketchLabel}</button>
            <label className="hv-bdc" style={css(`height:${hb}px;padding:0 14px 0 11px;display:inline-flex;align-items:center;gap:7px;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);font-weight:700;font-size:14.5px;cursor:pointer;transition:border-color .18s,color .18s`)}><I s={19}>add_photo_alternate</I>{sel.uploadLabel}<input type="file" accept="image/*" onChange={v.onUpload} style={css('display:none')} /></label>
            {sel.hasImg && <button onClick={v.removeImg} title="Remove frame" className="hv-danger" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-3);cursor:pointer;transition:background-color .18s,color .18s`)}><I s={19}>hide_image</I></button>}
          </div>
        </div>

        <Field label="Footage" onHelp={v.openGloss}><div style={css(WRAP)}><Chips list={sel.typeOpts} kind="dot" hbChip={v.hbChip} /></div><Note n={sel.typeNote} /></Field>
        <Field label="Framing"><div style={css(WRAP)}><Chips list={sel.framingOpts} kind="framing" hbChip={v.hbChip} /></div><Note n={sel.framingNote} /></Field>
        <Field label="Camera movement"><div style={css(WRAP)}><Chips list={sel.moveOpts} kind="plain" hbChip={v.hbChip} /></div><Note n={sel.moveNote} /></Field>
        <Field label="Duration">
          <div style={css('display:flex;align-items:center;gap:12px')}>
            <div style={css('display:flex;align-items:center;height:46px;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);overflow:hidden')}>
              <button onClick={v.durDown} title="Shorter" className="ac-s2" style={css('width:46px;height:100%;border:0;background:transparent;color:var(--ink-2);display:grid;place-items:center;cursor:pointer')}><I s={20}>remove</I></button>
              <input type="number" inputMode="numeric" min="0" value={sel.dur ?? ''} onChange={v.onDur} aria-label="Duration in seconds" style={css("width:60px;height:100%;text-align:center;border:0;border-left:1px solid var(--line);border-right:1px solid var(--line);background:transparent;font:600 16px/1 'JetBrains Mono';outline:none")} />
              <button onClick={v.durUp} title="Longer" className="ac-s2" style={css('width:46px;height:100%;border:0;background:transparent;color:var(--ink-2);display:grid;place-items:center;cursor:pointer')}><I s={20}>add</I></button>
            </div>
            <span style={css("font:500 12.5px/1 'JetBrains Mono';color:var(--ink-3)")}>sec · {sel.durTxt}</span>
          </div>
        </Field>
        <Field label="Video — what we see">
          <textarea value={sel.desc} onChange={v.onDesc} rows={3} placeholder="The image, the action, the subject…" className="fc-bd" style={css('width:100%;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);padding:11px 13px;font-size:16px;line-height:1.5;outline:none;resize:vertical;field-sizing:content;min-height:84px;transition:border-color .18s')} />
        </Field>
        <Field label="Audio — VO, sync, music, SFX">
          <textarea value={sel.audio} onChange={v.onAudio} rows={3} placeholder="ARTHUR (V.O.): …" className="fc-bd" style={css("width:100%;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);padding:11px 13px;font-family:'Newsreader',serif;font-size:19px;line-height:1.4;outline:none;resize:vertical;field-sizing:content;min-height:84px;transition:border-color .18s")} />
        </Field>
        <Field label="Location · subject · source">
          <input value={sel.loc} onChange={v.onLoc} placeholder="Where, who, or archive reference" className="fc-bd" style={css('width:100%;height:46px;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);padding:0 13px;font-size:16px;outline:none;transition:border-color .18s')} />
        </Field>
        <Field label="Status"><div style={css(WRAP)}><Chips list={sel.statusOpts} kind="dot" hbChip={v.hbChip} /></div><Note n={sel.statusNote} /></Field>
        <Field label="Sequence"><div style={css(WRAP)}><Chips list={sel.seqOpts} kind="seq" hbChip={v.hbChip} /></div></Field>
        <div style={css('display:flex;flex-wrap:wrap;gap:6px;padding-top:16px;border-top:1px solid var(--line)')}>
          <button onClick={v.moveEarlier} title="Move earlier" className="hv-bd" style={css(`height:${hb}px;padding:0 12px 0 9px;display:inline-flex;align-items:center;gap:5px;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);font-weight:600;font-size:14px;cursor:pointer`)}><I s={18}>arrow_back</I>Earlier</button>
          <button onClick={v.moveLater} title="Move later" className="hv-bd" style={css(`height:${hb}px;padding:0 9px 0 12px;display:inline-flex;align-items:center;gap:5px;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);font-weight:600;font-size:14px;cursor:pointer`)}>Later<I s={18}>arrow_forward</I></button>
          <button onClick={v.dupShot} title="Duplicate" className="hv-bd" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer`)}><I s={18}>content_copy</I></button>
          <button onClick={v.exportShotForDesign} title="Export this shot for Claude Design" className="hv-bd" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer`)}><I s={18}>auto_awesome</I></button>
          <button onClick={v.delShot} title="Delete shot" className="hv-dangerbg" style={css(`height:${hb}px;margin-left:auto;padding:0 12px 0 9px;display:inline-flex;align-items:center;gap:5px;border:0;border-radius:10px;background:transparent;color:var(--danger);font-weight:700;font-size:14px;cursor:pointer;transition:background-color .18s`)}><I s={18}>delete</I>Delete</button>
        </div>
      </div>
      {v.compact && (
        <div style={css('flex:none;display:flex;align-items:center;gap:6px;padding:8px 10px calc(env(safe-area-inset-bottom) + 8px);border-top:1px solid var(--line);background:rgba(var(--paper-rgb),.7)')}>
          <button onClick={v.selPrev} title="Previous shot" className="ac-94" style={css('width:48px;height:48px;flex:none;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:14px;background:var(--surface);color:var(--ink-2);cursor:pointer')}><I s={24}>chevron_left</I></button>
          <div style={css('flex:1;min-width:0;display:flex;flex-direction:column;align-items:center;gap:3px')}><span style={css("font:600 13px/1 'JetBrains Mono'")}>{sel.num}</span><span style={css("font:500 11px/1 'JetBrains Mono';color:var(--ink-3)")}>{sel.pos}</span></div>
          <button onClick={v.selNext} title="Next shot" className="ac-94" style={css('width:48px;height:48px;flex:none;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:14px;background:var(--surface);color:var(--ink-2);cursor:pointer')}><I s={24}>chevron_right</I></button>
          <button onClick={v.openSketch} className="ac-97" style={css('height:48px;flex:none;padding:0 16px 0 12px;display:inline-flex;align-items:center;gap:7px;border:0;border-radius:14px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:15px;cursor:pointer')}><I s={20}>draw</I>Sketch</button>
        </div>
      )}
    </aside>
  );
}

function TabBar({ v }) {
  return (
    <nav className="no-drag" style={css('position:fixed;left:calc(env(safe-area-inset-left) + 10px);right:calc(env(safe-area-inset-right) + 10px);bottom:calc(env(safe-area-inset-bottom) + 10px);z-index:40;height:64px;border-radius:20px;background:rgba(var(--paper-rgb),.6);backdrop-filter:blur(24px) saturate(150%);-webkit-backdrop-filter:blur(24px) saturate(150%);border:1px solid rgba(var(--glass),.62);box-shadow:inset 0 1px 0 rgba(var(--glass),.75),0 12px 32px rgba(var(--shadow-rgb),.12);display:flex;align-items:center;gap:4px;padding:6px')}>
      {v.views.map(x => (
        <button key={x.k} onClick={x.onClick} className="ac-95" style={css(`flex:1;height:52px;border:0;border-radius:14px;background:${x.tabBg};color:${x.tabFg};display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;cursor:pointer;transition:background-color .18s,color .18s,transform .18s`)}><I s={22}>{x.icon}</I><span style={css('font-size:11.5px;font-weight:700')}>{x.short}</span></button>
      ))}
      <button onClick={v.onAddShot} title="New shot" className="ac-94" style={css('width:52px;height:52px;flex:none;border:0;border-radius:16px;background:var(--accent);color:var(--on-accent);display:grid;place-items:center;cursor:pointer;transition:transform .18s')}><I s={26}>add</I></button>
    </nav>
  );
}

function BoardMenu({ v }) {
  const ITEM = 'display:flex;gap:10px;align-items:center;width:100%;min-height:44px;padding:0 10px;border:0;border-radius:10px;background:transparent;text-align:left;cursor:pointer;font-weight:600;font-size:14.5px';
  return (
    <>
      <div className="no-drag" onClick={v.closeMenu} style={css('position:fixed;inset:0;z-index:80')} />
      <div className="no-drag" style={css('position:fixed;z-index:81;top:calc(env(safe-area-inset-top) + 70px);right:calc(env(safe-area-inset-right) + 14px);width:min(310px,calc(100vw - 28px));background:rgba(var(--paper-rgb),.92);backdrop-filter:blur(24px) saturate(150%);-webkit-backdrop-filter:blur(24px) saturate(150%);border:1px solid rgba(var(--glass),.8);border-radius:16px;box-shadow:inset 0 1px 0 rgba(var(--glass),.9),0 24px 60px rgba(var(--shadow-rgb),.18);padding:6px;display:flex;flex-direction:column;gap:2px;animation:uxDrop .2s cubic-bezier(.2,.8,.2,1) both')}>
        <span style={css(`padding:8px 10px 4px;${LABEL}`)}>Frame aspect</span>
        <div style={css('display:flex;flex-wrap:wrap;gap:5px;padding:4px 8px 8px')}>
          {v.aspectOpts.map(o => <button key={o.label} onClick={o.onClick} title={G.ASPECT[o.label]} style={css(`height:36px;padding:0 10px;border-radius:999px;border:1px solid ${o.bd};background:${o.bg};color:${o.fg};font:600 12px/1 'JetBrains Mono';cursor:pointer`)}>{o.label}</button>)}
        </div>
        <div style={css('padding:0 10px 8px')}><Note n={v.aspectNote} /></div>
        <div style={css('height:1px;background:var(--line);margin:4px 6px')} />
        <button onClick={v.openGloss} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--ink-2)">menu_book</I>Shot terms explained</button>
        <button onClick={v.sx.openDialog} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--ink-2)">{v.sx.on ? v.sx.icon : 'cloud'}</I><span style={css('flex:1')}>Sync with Google Drive…</span>{v.sx.on && <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>On</span>}</button>
        <button onClick={v.exportForDesign} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--accent)">auto_awesome</I>Export for Claude Design…</button>
        <button onClick={v.exportJson} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--ink-2)">download</I>Export backup</button>
        <button onClick={v.importJson} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--ink-2)">upload</I>Import backup…</button>
        <div style={css('height:1px;background:var(--line);margin:4px 6px')} />
        <button onClick={v.newBoard} className="hv-s2" style={css(ITEM)}><I s={19} st="color:var(--ink-2)">note_add</I>Start a blank board</button>
        <button onClick={v.loadSample} className="hv-s2" style={css(ITEM + ';color:var(--ink-2)')}><I s={19}>auto_stories</I>Load sample board</button>
        <div style={css('margin:6px;padding:10px 12px;border-radius:12px;background:var(--surface-2);font-size:12.5px;line-height:1.5;color:var(--ink-3)')}>{v.sx.on ? `Saved on this Mac and synced with Google Drive${v.sx.acct ? ' (' + v.sx.acct + ')' : ''}.` : 'Saved on this Mac. Turn on Google Drive sync to keep it the same on your iPad.'}</div>
      </div>
    </>
  );
}

function SketchPad({ v }) {
  const sel = v.sel, hb = v.hb;
  const BAR = `flex:none;display:flex;flex-wrap:wrap;align-items:center;gap:8px;border-radius:16px;background:rgba(var(--paper-rgb),.6);backdrop-filter:blur(20px) saturate(150%);-webkit-backdrop-filter:blur(20px) saturate(150%);${GLASS}`;
  const RAILBOX = `flex:none;border-radius:16px;background:rgba(var(--paper-rgb),.6);backdrop-filter:blur(20px) saturate(150%);-webkit-backdrop-filter:blur(20px) saturate(150%);${GLASS};overflow-y:auto;scrollbar-width:none`;
  return (
    <div className="no-drag" style={css(`position:fixed;inset:0;z-index:90;background:var(--bg);display:flex;flex-direction:${v.skDir};gap:10px;padding:calc(env(safe-area-inset-top) + 10px) calc(env(safe-area-inset-right) + 10px) calc(env(safe-area-inset-bottom) + 10px) calc(env(safe-area-inset-left) + 10px);animation:uxFade .2s ease both`)}>
      {v.notRail && (
        <div className="drag" style={css(`${BAR};padding:7px 7px 7px ${v.skBarPadL}px`)}>
          <button onClick={v.skCancel} title="Discard changes" className="hv-s2" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer`)}><I s={21}>close</I></button>
          <div style={css('display:flex;flex-direction:column;gap:1px;min-width:0;flex:1 1 120px;padding-right:6px')}>
            <span style={css("font:600 11.5px/1.3 'JetBrains Mono';letter-spacing:.1em;color:var(--accent)")}>SHOT {sel.num}</span>
            <span style={css("font-family:'Newsreader',serif;font-size:18px;font-weight:500;line-height:1.15;white-space:nowrap;overflow:hidden;text-overflow:ellipsis")}>{sel.descShort}</span>
          </div>
          <div style={css('display:flex;padding:3px;border-radius:12px;background:rgba(var(--ink-rgb),.06);gap:2px')}>
            {v.toolOpts.map(t => <button key={t.k} onClick={t.onClick} title={t.title} className="ac-94" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:9px;background:${t.bg};color:${t.fg};box-shadow:${t.sh};cursor:pointer;transition:background-color .18s,color .18s,transform .18s`)}><I s={22}>{t.icon}</I></button>)}
          </div>
          <div style={css('display:flex;padding:3px;border-radius:12px;background:rgba(var(--ink-rgb),.06);gap:2px')}>
            {v.sizeOpts.map(z => <button key={z.k} onClick={z.onClick} title={z.title} style={css(`width:${v.hbIn}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:9px;background:${z.bg};box-shadow:${z.sh};cursor:pointer`)}><span style={css(`width:${z.d}px;height:${z.d}px;border-radius:50%;background:var(--ink)`)} /></button>)}
          </div>
          <div style={css('display:flex;gap:4px;align-items:center;padding:0 4px')}>
            {v.colorOpts.map(c => <button key={c.hex} onClick={c.onClick} title={c.title} className="ac-92" style={css(`width:${v.hbIn}px;height:${v.hbIn}px;border-radius:50%;border:0;background:${c.hex};box-shadow:${c.ring};cursor:pointer;transition:box-shadow .18s,transform .18s`)} />)}
          </div>
          <div style={css('display:flex;gap:2px')}>
            <button onClick={v.skUndo} title="Undo (⌘Z · two-finger tap)" className="hv-s2" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;opacity:${v.undoOp}`)}><I s={21}>undo</I></button>
            <button onClick={v.skRedo} title="Redo (⇧⌘Z)" className="hv-s2" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;opacity:${v.redoOp}`)}><I s={21}>redo</I></button>
            <button onClick={v.skClear} title="Clear drawing" className="hv-danger" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer`)}><I s={21}>delete_sweep</I></button>
          </div>
        </div>
      )}

      {v.rail && (
        <div style={css(`${RAILBOX};display:flex;flex-direction:column;align-items:center;gap:6px;padding:${v.skRailPadT}px 6px 6px`)}>
          <button onClick={v.skCancel} title="Discard changes" style={css('width:44px;height:40px;flex:none;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer')}><I s={21}>close</I></button>
          <div style={css('display:flex;flex-direction:column;padding:3px;border-radius:12px;background:rgba(var(--ink-rgb),.06);gap:2px;flex:none')}>
            {v.toolOpts.map(t => <button key={t.k} onClick={t.onClick} title={t.title} className="ac-94" style={css(`width:44px;height:44px;display:grid;place-items:center;border:0;border-radius:9px;background:${t.bg};color:${t.fg};box-shadow:${t.sh};cursor:pointer`)}><I s={22}>{t.icon}</I></button>)}
          </div>
          <div style={css('display:flex;flex-direction:column;padding:3px;border-radius:12px;background:rgba(var(--ink-rgb),.06);gap:2px;flex:none')}>
            {v.sizeOpts.map(z => <button key={z.k} onClick={z.onClick} title={z.title} style={css(`width:44px;height:38px;display:grid;place-items:center;border:0;border-radius:9px;background:${z.bg};box-shadow:${z.sh};cursor:pointer`)}><span style={css(`width:${z.d}px;height:${z.d}px;border-radius:50%;background:var(--ink)`)} /></button>)}
          </div>
        </div>
      )}

      <div style={css('flex:1;min-height:0;min-width:0;display:flex;align-items:center;justify-content:center')}>
        <div ref={v.wrapRef} style={css(`position:relative;width:min(100%, calc((100dvh - ${v.skReserve}px) * ${v.aspectNum}));aspect-ratio:${v.aspectCss};background:#FBF9F4;border-radius:10px;overflow:hidden;box-shadow:0 1px 2px rgba(var(--shadow-rgb),.1),0 24px 60px rgba(var(--shadow-rgb),.16)`)}>
          <canvas ref={v.bgRef} style={css('position:absolute;inset:0;width:100%;height:100%;display:block')} />
          {v.onionOn && <img src={v.prevImg} alt="" style={css('position:absolute;inset:0;width:100%;height:100%;object-fit:cover;opacity:.26;pointer-events:none;mix-blend-mode:multiply')} />}
          <canvas ref={v.drawRef} style={css('position:absolute;inset:0;width:100%;height:100%;display:block;pointer-events:none')} />
          <canvas ref={v.liveRef} onPointerDown={v.skDown} onPointerMove={v.skMove} onPointerUp={v.skUp} onPointerCancel={v.skUp} onPointerLeave={v.skLeave} style={css(`position:absolute;inset:0;width:100%;height:100%;display:block;touch-action:none;cursor:crosshair;opacity:${v.liveOpacity};-webkit-user-select:none;user-select:none;-webkit-touch-callout:none`)} />
          {v.thirds && (
            <>
              <div style={css('position:absolute;left:33.33%;top:0;bottom:0;width:1px;background:rgba(31,29,26,.1);pointer-events:none')} /><div style={css('position:absolute;left:66.66%;top:0;bottom:0;width:1px;background:rgba(31,29,26,.1);pointer-events:none')} /><div style={css('position:absolute;top:33.33%;left:0;right:0;height:1px;background:rgba(31,29,26,.1);pointer-events:none')} /><div style={css('position:absolute;top:66.66%;left:0;right:0;height:1px;background:rgba(31,29,26,.1);pointer-events:none')} />
            </>
          )}
          <div ref={v.hoverRef} style={css('position:absolute;left:0;top:0;width:10px;height:10px;border-radius:50%;border:1.5px solid rgba(31,29,26,.55);box-shadow:0 0 0 1px rgba(251,249,244,.7);pointer-events:none;display:none;transform:translate(-50%,-50%)')} />
        </div>
      </div>

      {v.notRail && (
        <div style={css(`${BAR};padding:7px`)}>
          <div style={css('display:flex;align-items:center;gap:2px')}>
            <button onClick={v.skPrevShot} title="Save and go to previous shot" className="hv-s2" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer`)}><I s={22}>chevron_left</I></button>
            <span style={css("font:600 12.5px/1 'JetBrains Mono';color:var(--ink-2);min-width:64px;text-align:center")}>{v.skPos}</span>
            <button onClick={v.skNextShot} title="Save and go to next shot" className="hv-s2" style={css(`width:${hb}px;height:${hb}px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer`)}><I s={22}>chevron_right</I></button>
          </div>
          <div style={css('display:flex;flex-wrap:wrap;gap:6px;flex:1 1 auto')}>
            {v.skToggles.map(g => <button key={g.k} onClick={g.onClick} title={g.title} style={css(`height:${v.hbChip}px;padding:0 12px 0 9px;display:inline-flex;align-items:center;gap:6px;border-radius:999px;border:1px solid ${g.bd};background:${g.bg};color:${g.fg};font-size:13.5px;font-weight:600;cursor:pointer;white-space:nowrap;transition:background-color .18s,border-color .18s,color .18s`)}><I s={18}>{g.icon}</I><span style={css(`display:${v.tglLabel}`)}>{g.label}</span></button>)}
          </div>
          {v.showSkHint && <span style={css('font-size:12.5px;color:var(--ink-3);padding:0 6px')}>{v.skHint}</span>}
          <button onClick={v.saveSketch} className="hv-bright ac-97" style={css(`height:${hb}px;padding:0 18px 0 14px;display:inline-flex;align-items:center;gap:6px;border:0;border-radius:10px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:15px;cursor:pointer;transition:filter .18s,transform .18s`)}><I s={19}>check</I>Done</button>
        </div>
      )}

      {v.rail && (
        <div style={css(`${RAILBOX};display:grid;grid-template-columns:repeat(2,44px);align-content:start;justify-items:center;gap:6px;padding:6px`)}>
          <span style={css("grid-column:1/-1;font:600 11px/1.2 'JetBrains Mono';color:var(--accent);text-align:center;padding:4px 0 2px")}>{sel.num}</span>
          {v.colorOpts.map(c => <button key={c.hex} onClick={c.onClick} title={c.title} style={css(`width:34px;height:34px;margin:3px;border-radius:50%;border:0;background:${c.hex};box-shadow:${c.ring};cursor:pointer`)} />)}
          <button onClick={v.skUndo} title="Undo · two-finger tap" style={css(`width:44px;height:42px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;opacity:${v.undoOp}`)}><I s={21}>undo</I></button>
          <button onClick={v.skRedo} title="Redo" style={css(`width:44px;height:42px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer;opacity:${v.redoOp}`)}><I s={21}>redo</I></button>
          {v.skToggles.map(g => <button key={g.k} onClick={g.onClick} title={g.title} style={css(`width:44px;height:42px;display:grid;place-items:center;border-radius:10px;border:1px solid ${g.bd};background:${g.bg};color:${g.fg};cursor:pointer`)}><I s={20}>{g.icon}</I></button>)}
          <button onClick={v.skClear} title="Clear drawing" style={css('width:44px;height:42px;display:grid;place-items:center;border:0;border-radius:10px;background:transparent;color:var(--ink-2);cursor:pointer')}><I s={21}>delete_sweep</I></button>
          <button onClick={v.skPrevShot} title="Save and go to previous shot" style={css('width:44px;height:42px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer')}><I s={22}>chevron_left</I></button>
          <button onClick={v.skNextShot} title="Save and go to next shot" style={css('width:44px;height:42px;display:grid;place-items:center;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink-2);cursor:pointer')}><I s={22}>chevron_right</I></button>
          <button onClick={v.saveSketch} title="Done" style={css('grid-column:1/-1;width:94px;height:44px;display:inline-flex;align-items:center;justify-content:center;gap:5px;border:0;border-radius:10px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:14.5px;cursor:pointer')}><I s={19}>check</I>Done</button>
        </div>
      )}
    </div>
  );
}

function GlossaryDialog({ close, types }) {
  const dot = Object.fromEntries(types.map(t => [t.k, t.c]));
  const groups = [
    ['Footage: what kind of material', Object.entries(G.FOOTAGE).map(([k, m]) => [k, null, m, dot[k]])],
    ['Framing: how much the frame shows', Object.entries(G.FRAMING).map(([k, [n, m]]) => [k, n, m])],
    ['Camera movement', Object.entries(G.MOVES).map(([k, m]) => [k, null, m])],
    ['Status', Object.entries(G.STATUS).map(([k, m]) => [k === 'Clearance' ? 'Needs clearance' : k, null, m, k === 'Captured' ? 'var(--success)' : k === 'Clearance' ? 'var(--danger)' : 'var(--neutral)'])],
    ['Audio shorthand', G.SOUND.map(([k, m]) => [k, null, m])],
    ['Frame aspect: the shape of the picture', Object.entries(G.ASPECT).map(([k, m]) => [k, null, m])],
    ['Other words', G.OTHER.map(([k, m]) => [k, null, m])]
  ];
  return (
    <>
      <div className="no-drag" onClick={close} style={css('position:fixed;inset:0;z-index:90;background:rgba(10,10,14,.32);animation:uxFade .2s ease both')} />
      <div role="dialog" aria-modal="true" aria-label="Shot terms" className="no-drag" style={css('position:fixed;z-index:91;left:50%;top:50%;transform:translate(-50%,-50%);width:min(620px,calc(100vw - 32px));max-height:calc(100vh - 64px);display:flex;flex-direction:column;background:rgb(var(--paper-rgb));border:1px solid rgba(var(--glass),.8);border-radius:20px;box-shadow:0 30px 80px rgba(var(--shadow-rgb),.28);overflow:hidden;animation:uxFade .2s ease both')}>
        <div style={css('flex:none;display:flex;gap:12px;align-items:flex-start;padding:20px 20px 12px')}>
          <span style={css('flex:none;width:40px;height:40px;border-radius:11px;background:var(--accent-tint);color:var(--accent);display:grid;place-items:center')}><I s={22}>menu_book</I></span>
          <div style={css('flex:1;min-width:0')}>
            <div style={css("font:500 26px/1.15 'Newsreader',serif;color:var(--ink)")}>Shot terms</div>
            <div style={css('margin-top:3px;font-size:13.5px;line-height:1.45;color:var(--ink-3)')}>What each label in Docboard means, in plain words. Hover any chip to see it too.</div>
          </div>
          <button onClick={close} title="Close" style={css('flex:none;width:36px;height:36px;border:0;border-radius:10px;background:transparent;color:var(--ink-2);display:grid;place-items:center;cursor:pointer')}><I s={20}>close</I></button>
        </div>
        <div style={css('flex:1;min-height:0;overflow:auto;padding:0 20px 22px;display:flex;flex-direction:column;gap:20px')}>
          {groups.map(([title, rows]) => (
            <div key={title} style={css('display:flex;flex-direction:column;gap:8px')}>
              <span style={css(LABEL)}>{title}</span>
              <div style={css('border-radius:12px;background:var(--surface-2)')}>
                {rows.map(([k, long, m, c], i) => (
                  <div key={k} style={css(`display:flex;gap:12px;padding:11px 14px;${i ? 'border-top:1px solid var(--line)' : ''}`)}>
                    <span style={css("flex:none;width:130px;display:flex;align-items:baseline;gap:6px;font:600 13px/1.4 'JetBrains Mono';color:var(--ink)")}>{c && <span style={css(`flex:none;width:8px;height:8px;border-radius:50%;background:${c};transform:translateY(-1px)`)} />}{k}</span>
                    <span style={css('flex:1;min-width:0;font-size:14px;line-height:1.45;color:var(--ink-2)')}>{long && <b style={css('display:block;color:var(--ink)')}>{long}</b>}{m}</span>
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>
      </div>
    </>
  );
}

function SyncDialog({ sx }) {
  const BTN = 'height:40px;padding:0 14px;display:inline-flex;align-items:center;gap:7px;border-radius:10px;font-weight:700;font-size:14px;cursor:pointer';
  const PRIMARY = BTN + ';border:0;background:var(--accent);color:var(--on-accent)';
  const PLAIN = BTN + ';border:1px solid var(--line-2);background:var(--surface);color:var(--ink)';
  return (
    <>
      <div className="no-drag" onClick={sx.choose ? undefined : sx.close} style={css('position:fixed;inset:0;z-index:90;background:rgba(10,10,14,.32);animation:uxFade .2s ease both')} />
      <div role="dialog" aria-modal="true" aria-label="Google Drive sync" className="no-drag" style={css('position:fixed;z-index:91;left:50%;top:50%;transform:translate(-50%,-50%);width:min(480px,calc(100vw - 32px));display:flex;flex-direction:column;background:rgb(var(--paper-rgb));border:1px solid rgba(var(--glass),.8);border-radius:20px;box-shadow:0 30px 80px rgba(var(--shadow-rgb),.28);overflow:hidden;animation:uxFade .2s ease both')}>
        <div style={css('display:flex;gap:12px;align-items:flex-start;padding:20px 20px 6px')}>
          <span style={css('flex:none;width:40px;height:40px;border-radius:11px;background:var(--accent-tint);color:var(--accent);display:grid;place-items:center')}><I s={22}>{sx.choose ? 'cloud_sync' : 'cloud'}</I></span>
          <div style={css('flex:1;min-width:0')}>
            <div style={css("font:500 26px/1.15 'Newsreader',serif;color:var(--ink)")}>{sx.choose ? 'Google Drive already has a board' : 'Sync with Google Drive'}</div>
            <div style={css('margin-top:3px;font-size:13.5px;line-height:1.45;color:var(--ink-3)')}>
              {sx.choose ? 'Pick which board to keep. From then on, changes on your Mac and iPad merge automatically.'
                : sx.isFolder ? 'Test mode: syncing through a folder instead of Google Drive.'
                  : 'Keeps this board the same on your Mac and iPad. It’s saved in a “Docboard” folder in your Google Drive, and Docboard only sees the files it creates.'}
            </div>
          </div>
          {!sx.choose && <button onClick={sx.close} title="Close" style={css('flex:none;width:36px;height:36px;border:0;border-radius:10px;background:transparent;color:var(--ink-2);display:grid;place-items:center;cursor:pointer')}><I s={20}>close</I></button>}
        </div>
        <div style={css('padding:14px 20px 20px;display:flex;flex-direction:column;gap:14px')}>
          {!sx.configured && (
            <div style={css('padding:12px 14px;border-radius:12px;background:var(--surface-2);font-size:13.5px;line-height:1.5;color:var(--ink-2)')}>This build has no Google sign-in keys yet. Add <span style={css("font-family:'JetBrains Mono'")}>mac/google-oauth.json</span> and rebuild. The README explains how.</div>
          )}
          {sx.configured && sx.off && (
            <>
              {sx.error && <div style={css('font-size:13.5px;line-height:1.45;color:var(--danger)')}>{sx.error}</div>}
              <div style={css('display:flex;justify-content:flex-end')}><button onClick={sx.signIn} style={css(PRIMARY)}><I s={18}>login</I>Sign in with Google</button></div>
            </>
          )}
          {sx.signingIn && (
            <>
              <div style={css('padding:12px 14px;border-radius:12px;background:var(--surface-2);font-size:14px;line-height:1.5;color:var(--ink-2)')}>Finish signing in in your browser, then come back here.</div>
              <div style={css('display:flex;justify-content:flex-end')}><button onClick={sx.cancelSignIn} style={css(PLAIN)}>Cancel</button></div>
            </>
          )}
          {sx.choose && (
            <>
              <div style={css('padding:12px 14px;border-radius:12px;background:var(--surface-2);display:flex;flex-direction:column;gap:4px')}>
                <span style={css("font:500 19px/1.25 'Newsreader',serif;color:var(--ink)")}>{sx.choiceTitle}</span>
                <span style={css("font:500 12px/1.4 'JetBrains Mono';color:var(--ink-3)")}>{sx.choiceMeta}</span>
              </div>
              <div style={css('font-size:12.5px;line-height:1.45;color:var(--ink-3)')}>If you use Drive’s board, this Mac’s board is first saved to a backup file in Docboard’s Backups folder.</div>
              <div style={css('display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap')}>
                <button onClick={sx.cancelChoice} style={css(BTN + ';border:0;background:transparent;color:var(--ink-2)')}>Cancel</button>
                <button onClick={sx.useLocal} style={css(PLAIN)}>Replace with this Mac’s board</button>
                <button onClick={sx.useRemote} style={css(PRIMARY)}><I s={18}>download</I>Use Drive’s board</button>
              </div>
            </>
          )}
          {(sx.on || sx.signedOut) && (
            <>
              <div style={css('padding:12px 14px;border-radius:12px;background:var(--surface-2);display:flex;align-items:center;gap:10px')}>
                <I s={22} st={`color:${sx.tone === 'var(--danger)' ? 'var(--danger)' : 'var(--success)'}`}>{sx.icon}</I>
                <div style={css('flex:1;min-width:0;display:flex;flex-direction:column;gap:3px')}>
                  <span style={css('font-weight:700;font-size:14.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis')}>{sx.acct || (sx.isFolder ? 'Test folder' : 'Google Drive')}</span>
                  <span style={css(`font-size:13px;line-height:1.4;color:${sx.tone}`)}>{sx.line}</span>
                </div>
              </div>
              <div style={css('display:flex;gap:8px;justify-content:flex-end')}>
                <button onClick={sx.disconnect} style={css(BTN + ';border:0;background:transparent;color:var(--ink-2)')}>Stop syncing</button>
                {sx.signedOut
                  ? <button onClick={sx.signIn} style={css(PRIMARY)}><I s={18}>login</I>Sign in again</button>
                  : <button onClick={sx.now} style={css(PLAIN)}><I s={18}>sync</I>Sync now</button>}
              </div>
            </>
          )}
        </div>
      </div>
    </>
  );
}

function DesignExportDialog({ dx, aspectCss }) {
  const ROW = 'display:flex;align-items:center;gap:10px;width:100%;border:0;border-radius:10px;text-align:left;cursor:pointer;color:var(--ink)';
  return (
    <>
      <div className="no-drag" onClick={dx.close} style={css('position:fixed;inset:0;z-index:90;background:rgba(10,10,14,.32);animation:uxFade .2s ease both')} />
      <div role="dialog" aria-modal="true" aria-label="Export for Claude Design" className="no-drag" style={css('position:fixed;z-index:91;left:50%;top:50%;transform:translate(-50%,-50%);width:min(580px,calc(100vw - 32px));max-height:calc(100vh - 64px);display:flex;flex-direction:column;background:rgb(var(--paper-rgb));border:1px solid rgba(var(--glass),.8);border-radius:20px;box-shadow:0 30px 80px rgba(var(--shadow-rgb),.28);overflow:hidden;animation:uxFade .2s ease both')}>
        <div style={css('flex:none;display:flex;gap:12px;align-items:flex-start;padding:20px 20px 14px')}>
          <span style={css('flex:none;width:40px;height:40px;border-radius:11px;background:var(--accent-tint);color:var(--accent);display:grid;place-items:center')}><I s={22}>auto_awesome</I></span>
          <div style={css('flex:1;min-width:0')}>
            <div style={css("font:500 26px/1.15 'Newsreader',serif;color:var(--ink)")}>Export for Claude Design</div>
            <div style={css('margin-top:3px;font-size:13.5px;line-height:1.45;color:var(--ink-3)')}>A folder with your frames, stills, sketches and a written brief, ready to upload to a Claude Design project.</div>
          </div>
          <button onClick={dx.close} title="Close" style={css('flex:none;width:36px;height:36px;border:0;border-radius:10px;background:transparent;color:var(--ink-2);display:grid;place-items:center;cursor:pointer')}><I s={20}>close</I></button>
        </div>
        <div style={css('flex:1;min-height:0;overflow:auto;padding:0 20px 16px;display:flex;flex-direction:column;gap:18px')}>
          <div style={css('display:flex;flex-direction:column;gap:8px')}>
            <span style={css(LABEL)}>What to send</span>
            <div style={css('display:flex;gap:6px')}>
              {dx.modes.map(m => <button key={m.k} onClick={m.onClick} style={css(`height:38px;padding:0 14px;border-radius:999px;border:1px solid ${m.bd};background:${m.bg};color:${m.fg};font-weight:600;font-size:14px;cursor:pointer`)}>{m.label}</button>)}
            </div>
          </div>
          {dx.isFilm && (
            <div style={css('padding:12px 14px;border-radius:12px;background:var(--surface-2);display:flex;flex-direction:column;gap:6px')}>
              {dx.seqs.map(sq => (
                <div key={sq.id} style={css('display:flex;align-items:center;gap:8px')}>
                  <span style={css("width:24px;font:600 12px/1 'JetBrains Mono';color:var(--accent)")}>{sq.num}</span>
                  <span style={css('flex:1;min-width:0;font-weight:600;font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis')}>{sq.title}</span>
                  <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{sq.meta}</span>
                </div>
              ))}
            </div>
          )}
          {dx.isSeqs && (
            <div style={css('display:flex;flex-direction:column;gap:6px')}>
              <div style={css('display:flex;align-items:center')}>
                <span style={css('flex:1;font-size:12.5px;font-weight:600;color:var(--ink-3)')}>{dx.seqCount}</span>
                <button onClick={dx.toggleAll} style={css('border:0;background:transparent;color:var(--accent);font-weight:700;font-size:13px;cursor:pointer')}>{dx.allLabel}</button>
              </div>
              <div style={css('padding:4px;border-radius:12px;background:var(--surface-2);display:flex;flex-direction:column;gap:2px')}>
                {dx.seqs.map(sq => (
                  <button key={sq.id} onClick={sq.onClick} className="hv-s2" style={css(`${ROW};min-height:46px;padding:0 12px;background:${sq.bg}`)}>
                    <I s={20} st={`color:${sq.ic}`}>{sq.icon}</I>
                    <span style={css("font:600 12px/1 'JetBrains Mono';color:var(--accent)")}>{sq.num}</span>
                    <span style={css('flex:1;min-width:0;font-weight:600;font-size:14.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis')}>{sq.title}</span>
                    <span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{sq.meta}</span>
                  </button>
                ))}
              </div>
            </div>
          )}
          {dx.isShot && (
            <div style={css('max-height:320px;overflow:auto;padding:4px;border-radius:12px;background:var(--surface-2)')}>
              {dx.shotGroups.map(g => (
                <div key={g.id}>
                  <div style={css("padding:10px 10px 4px;font:600 11px/1.2 'JetBrains Mono';letter-spacing:.08em;color:var(--ink-3)")}>{g.label}</div>
                  {g.shots.map(s => (
                    <button key={s.id} onClick={s.onClick} className="hv-s2" style={css(`${ROW};padding:8px;background:${s.bg}`)}>
                      <span style={css(`flex:none;position:relative;width:72px;aspect-ratio:${aspectCss};border-radius:6px;overflow:hidden;background:var(--frame);display:grid;place-items:center`)}>
                        {s.img ? <img src={s.img} alt="" style={css('position:absolute;inset:0;width:100%;height:100%;object-fit:cover')} /> : <span style={css("font:italic 400 14px/1 'Newsreader',serif;color:rgba(var(--ink-rgb),.42)")}>{s.framing}</span>}
                      </span>
                      <span style={css('flex:1;min-width:0;display:flex;flex-direction:column;gap:2px')}>
                        <span style={css("font:600 12px/1.3 'JetBrains Mono';color:var(--accent)")}>{s.num} <span style={css('font-weight:500;color:var(--ink-3)')}>{s.meta}</span></span>
                        <span style={css(`font-size:13.5px;font-weight:500;line-height:1.35;color:${s.descFg};display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden`)}>{s.desc}</span>
                      </span>
                      <I s={20} st={`color:${s.ic}`}>{s.icon}</I>
                    </button>
                  ))}
                </div>
              ))}
            </div>
          )}
          <div style={css('display:flex;flex-direction:column;gap:8px')}>
            <span style={css(LABEL)}>Direction for Claude · optional</span>
            <textarea value={dx.dir} onChange={dx.onDir} rows={3} placeholder="e.g. Build an animatic with temp titles. Cold, foggy palette; let the archival stay black-and-white." className="fc-bd" style={css('width:100%;border:1px solid var(--line-2);border-radius:12px;background:var(--surface);padding:11px 13px;font-size:14.5px;line-height:1.5;outline:none;resize:vertical;min-height:78px;transition:border-color .18s')} />
            <span style={css('font-size:12px;color:var(--ink-3)')}>Added to the top of the brief. It stays here for your next export.</span>
          </div>
        </div>
        <div style={css('flex:none;display:flex;align-items:center;gap:10px;padding:14px 20px 16px;border-top:1px solid var(--line)')}>
          <div style={css('flex:1;min-width:0;display:flex;flex-direction:column;gap:3px')}>
            {dx.summary
              ? <><span style={css("font:600 13px/1 'JetBrains Mono';color:var(--ink)")}>{dx.summary}</span><span style={css("font:500 11.5px/1 'JetBrains Mono';color:var(--ink-3)")}>{dx.summary2}</span></>
              : <span style={css('font-size:13.5px;font-weight:600;color:var(--ink-3)')}>{dx.empty}</span>}
          </div>
          {dx.busy && <span style={css('font-size:13px;color:var(--ink-3)')}>Preparing…</span>}
          <button onClick={dx.saveZip} disabled={!dx.canRun} className="hv-bd" style={css(`height:40px;padding:0 13px;display:inline-flex;align-items:center;gap:6px;border:1px solid var(--line-2);border-radius:10px;background:var(--surface);color:var(--ink);font-weight:700;font-size:14px;cursor:${dx.canRun ? 'pointer' : 'default'};opacity:${dx.canRun ? 1 : 0.5}`)}><I s={18}>folder_zip</I>Save .zip…</button>
          <button onClick={dx.saveFolder} disabled={!dx.canRun} style={css(`height:40px;padding:0 14px 0 11px;display:inline-flex;align-items:center;gap:7px;border:0;border-radius:10px;background:var(--accent);color:var(--on-accent);font-weight:700;font-size:14px;cursor:${dx.canRun ? 'pointer' : 'default'};opacity:${dx.canRun ? 1 : 0.5}`)}><I s={18}>create_new_folder</I>Save folder…</button>
        </div>
      </div>
    </>
  );
}
