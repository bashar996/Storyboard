import { app, BrowserWindow, Menu, dialog, ipcMain, nativeTheme, net, protocol, screen, session, shell } from 'electron'
import { join, normalize, sep, extname, basename } from 'node:path'
import { promises as fsp, renameSync, existsSync } from 'node:fs'
import { execFile } from 'node:child_process'
import { tmpdir } from 'node:os'
import { pathToFileURL } from 'node:url'
import { buildMenu, syncMenu } from './menu'
import { createWriter, writeAtomic, writeAtomicSync, readJsonSync } from './store'
import { createSync } from './sync/engine'
import { googleAuth } from './sync/auth'
import { driveRemote } from './sync/remote-drive'
import { folderRemote } from './sync/remote-folder'

// Google OAuth client for Drive sync, baked in at build time from mac/google-oauth.json (see README).
// eslint-disable-next-line no-undef
const GOOGLE = typeof __GOOGLE_OAUTH__ === 'object' && __GOOGLE_OAUTH__ ? __GOOGLE_OAUTH__ : {}

const isDev = !app.isPackaged
const DEV_URL = process.env.ELECTRON_RENDERER_URL
const APP_ORIGIN = 'app://docboard'
const RENDERER_DIR = join(__dirname, '../renderer')
const BG = { light: '#EDE8DE', dark: '#151412' }
const MIN_W = 760
const MIN_H = 560
// Traffic lights sit inside the glass header (header spans y 10–66, centre 38).
const TRAFFIC_LIGHTS = { x: 22, y: 31 }

const CSP = [
  "default-src 'none'",
  "script-src 'self'",
  "style-src 'self'",
  "img-src 'self' data: blob:",
  "font-src 'self'",
  "connect-src 'self'",
  "media-src 'none'",
  "object-src 'none'",
  "frame-src 'none'",
  "worker-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
  "frame-ancestors 'none'"
].join('; ')

app.setName('Docboard')
// Unpackaged runs (npm run dev / preview) keep their data apart from the installed app.
if (process.env.DOCBOARD_USER_DATA) app.setPath('userData', process.env.DOCBOARD_USER_DATA)
else if (isDev) app.setPath('userData', join(app.getPath('appData'), 'Docboard Dev'))

protocol.registerSchemesAsPrivileged([
  { scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true } }
])

const paths = {
  get board() { return join(app.getPath('userData'), 'board.json') },
  get windowState() { return join(app.getPath('userData'), 'window-state.json') }
}

let mainWindow = null
let menu = null
let quitting = false
let boardWriter = null
let winState = null
let sync = null
let auth = null

// ——— Window state (bounds + theme) ———
function loadWindowState() {
  const s = readJsonSync(paths.windowState) || {}
  return { bounds: s.bounds || null, maximized: !!s.maximized, theme: s.theme === 'dark' || s.theme === 'light' ? s.theme : null }
}
function saveWindowState() {
  if (!winState) return
  try { writeAtomicSync(paths.windowState, JSON.stringify(winState)) } catch (_) {}
}
function captureBounds(win) {
  if (!win || win.isDestroyed()) return
  winState.maximized = win.isMaximized()
  if (!win.isMaximized() && !win.isMinimized() && !win.isFullScreen()) winState.bounds = win.getBounds()
}
function initialBounds(saved) {
  const area = screen.getPrimaryDisplay().workArea
  const def = { width: Math.min(1440, area.width - 40), height: Math.min(920, area.height - 40) }
  if (!saved) return def
  const w = Math.max(MIN_W, saved.width | 0), h = Math.max(MIN_H, saved.height | 0)
  const disp = screen.getDisplayMatching({ x: saved.x | 0, y: saved.y | 0, width: w, height: h })
  const wa = disp.workArea
  // Only reuse the position if the title area is still on a connected display.
  const visible = saved.x + 80 < wa.x + wa.width && saved.x + w - 80 > wa.x && saved.y >= wa.y - 10 && saved.y + 40 < wa.y + wa.height
  return visible
    ? { x: saved.x, y: saved.y, width: Math.min(w, wa.width), height: Math.min(h, wa.height) }
    : { width: Math.min(w, area.width), height: Math.min(h, area.height) }
}

// ——— IPC guards ———
function trustedSender(e) {
  const url = (e.senderFrame && e.senderFrame.url) || ''
  if (url.startsWith(APP_ORIGIN + '/')) return true
  if (DEV_URL && url.startsWith(DEV_URL)) return true
  return false
}
function handle(channel, fn) {
  ipcMain.handle(channel, (e, ...args) => {
    if (!trustedSender(e)) throw new Error('Untrusted sender')
    return fn(e, ...args)
  })
}
function on(channel, fn) {
  ipcMain.on(channel, (e, ...args) => { if (trustedSender(e)) fn(e, ...args) })
}
const winOf = e => BrowserWindow.fromWebContents(e.sender)

function sendMenu(command) {
  const win = mainWindow
  if (!win || win.isDestroyed()) { if (command) createWindow(); return }
  win.webContents.send('menu', command)
}

function registerIpc() {
  handle('board:load', async () => {
    const file = paths.board
    let text
    try { text = await fsp.readFile(file, 'utf8') } catch (_) { return null }
    try { JSON.parse(text); return text } catch (_) {
      // Keep a corrupt file aside instead of overwriting it later.
      try { renameSync(file, file.replace(/\.json$/, `.corrupt-${Date.now()}.json`)) } catch (__) {}
      return null
    }
  })

  handle('board:save', async (_e, json, seq) => {
    if (typeof json !== 'string' || json.length > 1024 * 1024 * 1024) throw new Error('Bad board payload')
    await boardWriter.write(json)
    if (sync) sync.onLocalSave(json, Number(seq) || 0)
    return true
  })

  // ——— Google Drive sync ———
  handle('sync:status', () => ({ ...(sync ? sync.status : { state: 'off' }), configured: syncConfigured() }))
  handle('sync:signIn', async () => {
    if (!sync) return { ok: false }
    if (auth) {
      sendSyncStatus({ ...sync.status, state: 'signingIn', error: null })
      try { await auth.signIn() } catch (err) {
        const cancelled = /cancelled/.test(String(err && err.message))
        sendSyncStatus({ ...sync.status, state: 'off', error: cancelled ? null : 'Couldn’t sign in to Google. ' + String(err && err.message || '') })
        return { ok: false }
      }
    }
    await sync.enable()
    return { ok: true }
  })
  handle('sync:cancelSignIn', () => { if (auth) auth.cancelSignIn(); return true })
  handle('sync:now', () => { if (sync) sync.syncNow(); return true })
  handle('sync:choose', (_e, which) => { if (sync && (which === 'remote' || which === 'local')) return sync.choose(which); return null })
  handle('sync:disconnect', async () => {
    if (!sync) return true
    await sync.disable()
    if (auth) await auth.signOut()
    return true
  })
  on('sync:applied', (_e, r) => {
    const w = r && applyWaiters.get(r.id)
    if (w) { applyWaiters.delete(r.id); w(typeof r.seq === 'number' ? r.seq : null) }
  })
  on('sync:poke', () => { if (sync) sync.poke() })

  handle('board:export', async (e, { json, name } = {}) => {
    if (typeof json !== 'string') throw new Error('Bad board payload')
    const safe = String(name || 'storyboard.storyboard.json').replace(/[/\\:]/g, '-')
    const res = await dialog.showSaveDialog(winOf(e), {
      title: 'Export Backup',
      buttonLabel: 'Export',
      defaultPath: join(app.getPath('documents'), safe),
      filters: [{ name: 'Docboard backup', extensions: ['json'] }],
      properties: ['createDirectory', 'showOverwriteConfirmation']
    })
    if (res.canceled || !res.filePath) return { ok: false, canceled: true }
    await writeAtomic(res.filePath, json)
    return { ok: true, path: res.filePath }
  })

  handle('board:import', async e => {
    const res = await dialog.showOpenDialog(winOf(e), {
      title: 'Import Backup',
      buttonLabel: 'Import',
      properties: ['openFile'],
      filters: [{ name: 'Docboard backup', extensions: ['json'] }]
    })
    if (res.canceled || !res.filePaths[0]) return { ok: false, canceled: true }
    const text = await fsp.readFile(res.filePaths[0], 'utf8')
    return { ok: true, text, path: res.filePaths[0] }
  })

  // "Export for Claude Design": the renderer builds the files, we write them as a folder or a .zip.
  handle('design:save', async (e, { name, files, zip } = {}) => {
    const folder = String(name || 'Claude Design').replace(/[/\\:]/g, '-').replace(/^\.+/, '').slice(0, 120) || 'Claude Design'
    if (!Array.isArray(files) || !files.length || files.length > 2000) throw new Error('Bad export payload')
    let total = 0
    const clean = files.map(f => {
      const fname = basename(String(f && f.name || ''))
      if (!fname || fname.startsWith('.') || fname !== String(f.name)) throw new Error('Bad file name')
      const data = typeof f.data === 'string' ? f.data : f.data instanceof Uint8Array ? Buffer.from(f.data) : null
      if (data == null) throw new Error('Bad file data')
      total += data.length
      return { fname, data }
    })
    if (total > 2 * 1024 * 1024 * 1024) throw new Error('Export too large')
    const writeAll = async dir => {
      await fsp.mkdir(dir, { recursive: true })
      for (const f of clean) await fsp.writeFile(join(dir, f.fname), f.data)
    }
    const win = winOf(e)
    if (zip) {
      const res = await dialog.showSaveDialog(win, {
        title: 'Export for Claude Design',
        buttonLabel: 'Export',
        defaultPath: join(app.getPath('documents'), folder + '.zip'),
        filters: [{ name: 'Zip archive', extensions: ['zip'] }],
        properties: ['createDirectory', 'showOverwriteConfirmation']
      })
      if (res.canceled || !res.filePath) return { ok: false, canceled: true }
      const work = await fsp.mkdtemp(join(tmpdir(), 'docboard-export-'))
      try {
        const dir = join(work, folder)
        await writeAll(dir)
        const tmpZip = join(work, 'out.zip')
        await new Promise((res2, rej) => execFile('/usr/bin/ditto', ['-c', '-k', '--norsrc', '--noextattr', '--noqtn', '--noacl', '--keepParent', dir, tmpZip], err => err ? rej(err) : res2()))
        await fsp.rm(res.filePath, { force: true })
        await fsp.copyFile(tmpZip, res.filePath)
      } finally { await fsp.rm(work, { recursive: true, force: true }).catch(() => {}) }
      shell.showItemInFolder(res.filePath)
      return { ok: true, path: res.filePath }
    }
    const res = await dialog.showOpenDialog(win, {
      title: 'Export for Claude Design',
      message: `Choose where to save the “${folder}” folder.`,
      buttonLabel: 'Save Here',
      defaultPath: app.getPath('documents'),
      properties: ['openDirectory', 'createDirectory']
    })
    if (res.canceled || !res.filePaths[0]) return { ok: false, canceled: true }
    let dest = join(res.filePaths[0], folder)
    for (let i = 2; existsSync(dest); i++) dest = join(res.filePaths[0], `${folder} ${i}`)
    await writeAll(dest)
    shell.showItemInFolder(dest)
    return { ok: true, path: dest }
  })

  handle('dialog:confirm', async (e, o = {}) => {
    const res = await dialog.showMessageBox(winOf(e), {
      type: o.type || 'warning',
      message: String(o.message || 'Are you sure?'),
      detail: o.detail ? String(o.detail) : undefined,
      buttons: [String(o.confirm || 'OK'), String(o.cancel || 'Cancel')],
      defaultId: 0,
      cancelId: 1,
      noLink: true
    })
    return res.response === 0
  })

  handle('win:isFullScreen', e => { const w = winOf(e); return !!(w && w.isFullScreen()) })

  on('theme:set', (e, theme) => {
    if (theme !== 'dark' && theme !== 'light') return
    nativeTheme.themeSource = theme
    winState.theme = theme
    const w = winOf(e); if (w) w.setBackgroundColor(BG[theme])
    saveWindowState()
  })

  on('ui:state', (_e, s) => { if (s && typeof s === 'object') syncMenu(menu, s) })

  on('app:flushed', e => {
    const w = winOf(e); if (w && w.__flushDone) w.__flushDone()
  })
}

// ——— Sync plumbing ———
const applyWaiters = new Map()
let applySerial = 0
function syncConfigured() { return !!process.env.DOCBOARD_SYNC_FOLDER || !!GOOGLE.clientId }
function sendSyncStatus(status) {
  const win = mainWindow
  if (win && !win.isDestroyed()) win.webContents.send('sync:status', { ...status, configured: syncConfigured() })
}
/** Hand a merged board to the renderer. Resolves its new edit number, or null if it had newer edits. */
function applyToRenderer(json, seq) {
  const win = mainWindow
  if (!win || win.isDestroyed()) return Promise.resolve(null)
  const id = ++applySerial
  return new Promise(resolve => {
    applyWaiters.set(id, resolve)
    win.webContents.send('sync:apply', { id, json, seq })
    setTimeout(() => { if (applyWaiters.delete(id)) resolve(null) }, 20000)
  })
}
function initSync() {
  const dir = join(app.getPath('userData'), 'sync')
  const folder = process.env.DOCBOARD_SYNC_FOLDER
  if (!folder && GOOGLE.clientId) auth = googleAuth({ clientId: GOOGLE.clientId, clientSecret: GOOGLE.clientSecret, tokenFile: join(dir, 'google-token.bin') })
  sync = createSync({
    dir,
    mode: folder ? 'folder' : 'drive',
    forceEnabled: !!folder,
    deviceName: process.env.DOCBOARD_DEVICE_NAME,
    makeRemote: () => folder ? folderRemote(folder) : driveRemote(auth),
    auth,
    apply: applyToRenderer,
    onStatus: sendSyncStatus,
    backup: async text => {
      const bdir = join(app.getPath('userData'), 'Backups')
      await fsp.mkdir(bdir, { recursive: true })
      const stamp = new Date().toISOString().replace(/[:T]/g, '-').slice(0, 19)
      await writeAtomic(join(bdir, `Before sync ${stamp}.storyboard.json`), text)
    }
  })
  sync.init().catch(() => {})
}

// ——— Renderer protocol (app://docboard/…) with a strict CSP ———
function registerProtocol() {
  const root = normalize(RENDERER_DIR + sep)
  protocol.handle('app', async req => {
    const url = new URL(req.url)
    if (url.host !== 'docboard') return new Response('Not found', { status: 404 })
    let p = decodeURIComponent(url.pathname)
    if (p === '/' || p === '') p = '/index.html'
    const file = normalize(join(root, p))
    if (!file.startsWith(root)) return new Response('Forbidden', { status: 403 })
    const res = await net.fetch(pathToFileURL(file).toString())
    if (!res.ok) return res
    const headers = new Headers(res.headers)
    if (extname(file) === '.html') headers.set('Content-Security-Policy', CSP)
    headers.set('X-Content-Type-Options', 'nosniff')
    return new Response(res.body, { status: res.status, headers })
  })
}

function hardenSession() {
  const ses = session.defaultSession
  ses.setPermissionRequestHandler((_wc, _perm, cb) => cb(false))
  ses.setPermissionCheckHandler(() => false)
  // Never fetch anything remote.
  ses.webRequest.onBeforeRequest((details, cb) => {
    const u = details.url
    const ok = u.startsWith('app:') || u.startsWith('data:') || u.startsWith('blob:') || u.startsWith('devtools:') ||
      u.startsWith('file:') || u.startsWith('chrome-extension:') || (DEV_URL && (u.startsWith(DEV_URL) || /^wss?:\/\/(localhost|127\.0\.0\.1)/.test(u)))
    cb({ cancel: !ok })
  })
}

function createWindow() {
  const theme = winState.theme || (nativeTheme.shouldUseDarkColors ? 'dark' : 'light')
  const win = new BrowserWindow({
    ...initialBounds(winState.bounds),
    minWidth: MIN_W,
    minHeight: MIN_H,
    show: false,
    title: 'Docboard',
    titleBarStyle: 'hiddenInset',
    trafficLightPosition: TRAFFIC_LIGHTS,
    backgroundColor: BG[theme],
    webPreferences: {
      preload: join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      webSecurity: true,
      allowRunningInsecureContent: false,
      navigateOnDragDrop: false,
      spellcheck: true,
      devTools: isDev
    }
  })
  mainWindow = win
  if (winState.maximized) win.maximize()

  win.once('ready-to-show', () => win.show())

  // No popups, no navigation away from the app.
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  win.webContents.on('will-navigate', (e, url) => {
    const ok = url.startsWith(APP_ORIGIN + '/') || (DEV_URL && url.startsWith(DEV_URL))
    if (!ok) e.preventDefault()
  })
  win.webContents.on('will-attach-webview', e => e.preventDefault())

  const sendFs = v => { if (!win.isDestroyed()) win.webContents.send('win:fullscreen', v) }
  win.on('focus', () => { if (sync) sync.poke() })
  win.on('enter-full-screen', () => sendFs(true))
  win.on('leave-full-screen', () => sendFs(false))

  let boundsTimer = null
  const remember = () => { clearTimeout(boundsTimer); boundsTimer = setTimeout(() => { captureBounds(win); saveWindowState() }, 400) }
  win.on('resize', remember)
  win.on('move', remember)

  // Ask the renderer to flush its debounced save before the window goes away.
  win.on('close', e => {
    clearTimeout(boundsTimer)
    captureBounds(win)
    saveWindowState()
    if (win.__flushed || win.webContents.isDestroyed() || win.webContents.isCrashed()) return
    e.preventDefault()
    if (win.__flushing) return
    win.__flushing = true
    const done = () => {
      if (win.__flushed) return
      win.__flushed = true
      clearTimeout(timer)
      boardWriter.idle().finally(() => { if (!win.isDestroyed()) win.close() })
    }
    const timer = setTimeout(done, 4000)
    win.__flushDone = done
    win.webContents.send('app:flush')
  })
  win.on('closed', () => {
    if (mainWindow === win) mainWindow = null
    if (quitting) app.quit()
  })

  if (DEV_URL) win.loadURL(DEV_URL)
  else win.loadURL(APP_ORIGIN + '/index.html')
  return win
}

function showShortcuts() {
  const win = mainWindow
  const detail = [
    'Board',
    '  N  new shot        ←/→  previous / next shot',
    '  D  sketch the selected shot      Esc  close',
    '  ⌘1 / ⌘2 / ⌘3  Board · Strip · A/V script',
    '  ⌃⌘S  toggle sidebar',
    '',
    'Sketch pad',
    '  B / P / M / E  pen · pencil · marker · eraser',
    '  [ and ]  brush size     ⌘Z / ⇧⌘Z  undo / redo',
    '  Esc  done (saves)'
  ].join('\n')
  const opts = { type: 'info', message: 'Keyboard shortcuts', detail, buttons: ['OK'] }
  if (win && !win.isDestroyed()) dialog.showMessageBox(win, opts)
  else dialog.showMessageBox(opts)
}

app.on('before-quit', () => { quitting = true })

app.on('will-quit', e => {
  if (boardWriter && boardWriter.busy) {
    e.preventDefault()
    boardWriter.idle().finally(() => app.quit())
  }
})

app.on('window-all-closed', () => {
  if (quitting || process.platform !== 'darwin') app.quit()
})

app.on('activate', () => {
  if (!mainWindow && app.isReady()) createWindow()
})

app.on('web-contents-created', (_e, wc) => {
  wc.setWindowOpenHandler(() => ({ action: 'deny' }))
})

app.whenReady().then(() => {
  winState = loadWindowState()
  if (winState.theme) nativeTheme.themeSource = winState.theme
  boardWriter = createWriter(paths.board)
  app.setAboutPanelOptions({
    applicationName: 'Docboard',
    applicationVersion: app.getVersion(),
    credits: 'A storyboard tool for documentary films.'
  })
  registerProtocol()
  hardenSession()
  registerIpc()
  initSync()
  menu = buildMenu({ send: sendMenu, isDev, showShortcuts })
  Menu.setApplicationMenu(menu)
  createWindow()
})

