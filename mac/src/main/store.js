import { promises as fsp, readFileSync, writeFileSync, renameSync, openSync, fsyncSync, closeSync, unlinkSync } from 'node:fs'
import { dirname, basename, join } from 'node:path'

function tmpName(file) {
  return join(dirname(file), `.${basename(file)}.${process.pid}.${Date.now()}.tmp`)
}

/** Write a file atomically: write a temp file next to it, fsync, then rename over the target. */
export async function writeAtomic(file, data) {
  const tmp = tmpName(file)
  let fh
  try {
    fh = await fsp.open(tmp, 'w')
    await fh.writeFile(data, 'utf8')
    await fh.sync()
    await fh.close()
    fh = null
    await fsp.rename(tmp, file)
  } catch (err) {
    if (fh) await fh.close().catch(() => {})
    await fsp.unlink(tmp).catch(() => {})
    throw err
  }
}

export function writeAtomicSync(file, data) {
  const tmp = tmpName(file)
  try {
    const fd = openSync(tmp, 'w')
    try { writeFileSync(fd, data, 'utf8'); fsyncSync(fd) } finally { closeSync(fd) }
    renameSync(tmp, file)
  } catch (err) {
    try { unlinkSync(tmp) } catch (_) {}
    throw err
  }
}

/**
 * Serialises writes to one file so a slow write can never land after a newer one.
 * Only the latest pending payload is kept while a write is in flight.
 */
export function createWriter(file) {
  let running = null
  let pending = null
  let waiters = []

  async function loop() {
    while (pending != null) {
      const data = pending
      const ws = waiters
      pending = null
      waiters = []
      try {
        await writeAtomic(file, data)
        ws.forEach(w => w.resolve(true))
      } catch (err) {
        ws.forEach(w => w.reject(err))
      }
    }
    running = null
  }

  return {
    write(data) {
      pending = data
      const p = new Promise((resolve, reject) => waiters.push({ resolve, reject }))
      if (!running) running = loop()
      return p
    },
    idle() {
      return running || Promise.resolve()
    },
    get busy() {
      return !!running
    }
  }
}

export function readJsonSync(file) {
  try { return JSON.parse(readFileSync(file, 'utf8')) } catch (_) { return null }
}
