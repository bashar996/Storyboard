import { contextBridge, ipcRenderer, webFrame } from 'electron'

function subscribe(channel, cb) {
  const h = (_e, ...args) => cb(...args)
  ipcRenderer.on(channel, h)
  return () => ipcRenderer.removeListener(channel, h)
}

contextBridge.exposeInMainWorld('docboard', {
  platform: process.platform,
  /** Board JSON text from userData/board.json, or null. */
  loadBoard: () => ipcRenderer.invoke('board:load'),
  /** Atomically write the board JSON text. */
  saveBoard: (json, seq) => ipcRenderer.invoke('board:save', String(json), Number(seq) || 0),
  /** Native save dialog → `<title>.storyboard.json`. Resolves { ok, path } or { ok:false, canceled }. */
  exportBoard: (json, name) => ipcRenderer.invoke('board:export', { json: String(json), name: String(name) }),
  /** Native open dialog. Resolves { ok, text } or { ok:false, canceled }. */
  importBoard: () => ipcRenderer.invoke('board:import'),
  /** Export for Claude Design: write { name, files:[{name,data}] } as a folder, or a .zip when zip is true. */
  saveDesignExport: (name, files, zip) => ipcRenderer.invoke('design:save', { name: String(name), files, zip: !!zip }),
  /** Native message box. Resolves true when the first (confirm) button is chosen. */
  /** Google Drive sync. */
  sync: {
    status: () => ipcRenderer.invoke('sync:status'),
    signIn: () => ipcRenderer.invoke('sync:signIn'),
    cancelSignIn: () => ipcRenderer.invoke('sync:cancelSignIn'),
    now: () => ipcRenderer.invoke('sync:now'),
    choose: which => ipcRenderer.invoke('sync:choose', String(which)),
    disconnect: () => ipcRenderer.invoke('sync:disconnect'),
    applied: (id, seq) => ipcRenderer.send('sync:applied', { id, seq }),
    poke: () => ipcRenderer.send('sync:poke'),
    onStatus: cb => subscribe('sync:status', cb),
    onApply: cb => subscribe('sync:apply', cb)
  },
  confirm: opts => ipcRenderer.invoke('dialog:confirm', opts),
  setTheme: theme => ipcRenderer.send('theme:set', theme),
  setUiState: state => ipcRenderer.send('ui:state', state),
  isFullScreen: () => ipcRenderer.invoke('win:isFullScreen'),
  zoomFactor: () => webFrame.getZoomFactor(),
  flushed: () => ipcRenderer.send('app:flushed'),
  onMenu: cb => subscribe('menu', cb),
  onFlush: cb => subscribe('app:flush', cb),
  onFullScreen: cb => subscribe('win:fullscreen', cb)
})
