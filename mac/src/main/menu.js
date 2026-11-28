import { app, Menu } from 'electron'

/**
 * Native application menu. Items that act on the board send a command string to the
 * renderer over the 'menu' channel; the renderer owns all board logic.
 */
export function buildMenu({ send, isDev, showShortcuts }) {
  const sep = { type: 'separator' }
  const cmd = (id, label, accelerator, extra = {}) => ({
    id, label, accelerator, click: () => send(id), ...extra
  })

  const template = [
    {
      label: app.name,
      submenu: [
        { role: 'about', label: `About ${app.name}` },
        sep,
        { role: 'services' },
        sep,
        { role: 'hide' },
        { role: 'hideOthers' },
        { role: 'unhide' },
        sep,
        { role: 'quit' }
      ]
    },
    {
      label: 'File',
      submenu: [
        cmd('newShot', 'New Shot', 'CmdOrCtrl+N'),
        cmd('newSequence', 'New Sequence', 'Shift+CmdOrCtrl+N'),
        sep,
        cmd('import', 'Import Backup…', 'CmdOrCtrl+O'),
        cmd('export', 'Export Backup…', 'CmdOrCtrl+E'),
        cmd('designExport', 'Export for Claude Design…', 'Shift+CmdOrCtrl+E'),
        sep,
        cmd('blankBoard', 'Start a Blank Board…'),
        cmd('sampleBoard', 'Load Sample Board…'),
        sep,
        { role: 'close' }
      ]
    },
    { role: 'editMenu' },
    {
      label: 'View',
      submenu: [
        cmd('view:board', 'Board', 'CmdOrCtrl+1', { type: 'radio', checked: true }),
        cmd('view:strip', 'Strip', 'CmdOrCtrl+2', { type: 'radio' }),
        cmd('view:script', 'A/V Script', 'CmdOrCtrl+3', { type: 'radio' }),
        sep,
        cmd('toggleSidebar', 'Toggle Sidebar', 'Ctrl+Cmd+S'),
        cmd('toggleTheme', 'Dark Mode', undefined, { type: 'checkbox' }),
        sep,
        { role: 'resetZoom' },
        { role: 'zoomIn' },
        { role: 'zoomOut' },
        sep,
        { role: 'togglefullscreen' },
        ...(isDev ? [sep, { role: 'reload' }, { role: 'forceReload' }, { role: 'toggleDevTools' }] : [])
      ]
    },
    {
      label: 'Shot',
      submenu: [
        cmd('sketch', 'Sketch Frame', 'CmdOrCtrl+D'),
        sep,
        cmd('prevShot', 'Previous Shot', 'CmdOrCtrl+['),
        cmd('nextShot', 'Next Shot', 'CmdOrCtrl+]'),
        sep,
        cmd('duplicate', 'Duplicate Shot'),
        cmd('designExportShot', 'Export Shot for Claude Design…'),
        cmd('delete', 'Delete Shot')
      ]
    },
    { role: 'windowMenu' },
    {
      role: 'help',
      submenu: [{ label: 'Keyboard Shortcuts', click: () => showShortcuts() }]
    }
  ]
  return Menu.buildFromTemplate(template)
}

/** Reflect renderer state (view, theme, selection, sketch pad) in the menu. */
export function syncMenu(menu, s) {
  if (!menu || !s) return
  const get = id => menu.getMenuItemById(id)
  const set = (id, patch) => { const it = get(id); if (it) Object.assign(it, patch) }
  for (const v of ['board', 'strip', 'script']) set('view:' + v, { checked: s.view === v, enabled: !s.sketch })
  set('toggleTheme', { checked: s.theme === 'dark' })
  const board = !s.sketch
  for (const id of ['newShot', 'newSequence', 'import', 'export', 'designExport', 'blankBoard', 'sampleBoard', 'toggleSidebar']) set(id, { enabled: board })
  set('sketch', { enabled: board && s.hasSel })
  set('duplicate', { enabled: board && s.hasSel })
  set('designExportShot', { enabled: board && s.hasSel })
  set('delete', { enabled: board && s.hasSel })
  set('prevShot', { enabled: s.hasShots })
  set('nextShot', { enabled: s.hasShots })
}
