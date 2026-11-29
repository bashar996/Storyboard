// A sync "remote" that is just a folder on disk (devices/ and media/). Used for testing and by
// DOCBOARD_SYNC_FOLDER; it has the same interface as the Google Drive remote.
import { promises as fsp } from 'node:fs'
import { join } from 'node:path'
import { writeAtomic } from '../store'

export function folderRemote(dir) {
  const devices = join(dir, 'devices'), media = join(dir, 'media')
  return {
    kind: 'folder',
    label: dir,
    async open() {
      await fsp.mkdir(devices, { recursive: true })
      await fsp.mkdir(media, { recursive: true })
      return { email: null, name: dir }
    },
    async listDevices() {
      const out = []
      for (const name of await fsp.readdir(devices)) {
        if (!name.endsWith('.json') || name.startsWith('.')) continue
        const st = await fsp.stat(join(devices, name)).catch(() => null)
        if (st) out.push({ name, ref: name, stamp: String(st.mtimeMs) + ':' + st.size })
      }
      return out
    },
    readDevice: ref => fsp.readFile(join(devices, ref), 'utf8'),
    async writeDevice(name, text) { await writeAtomic(join(devices, name), text) },
    async listMedia() {
      const names = await fsp.readdir(media)
      return new Set(names.filter(n => !n.startsWith('.')))
    },
    async uploadMedia(name, bytes) {
      const tmp = join(media, `.${name}.${process.pid}.tmp`)
      await fsp.writeFile(tmp, bytes)
      await fsp.rename(tmp, join(media, name))
    },
    downloadMedia: name => fsp.readFile(join(media, name))
  }
}
