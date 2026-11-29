// Google sign-in for the Mac app: OAuth 2.0 for desktop apps (system browser + loopback redirect + PKCE).
// The refresh token is kept encrypted with Electron's safeStorage (macOS Keychain).
import { createServer } from 'node:http'
import { createHash, randomBytes } from 'node:crypto'
import { promises as fsp } from 'node:fs'
import { shell, safeStorage } from 'electron'
import { AuthError } from './remote-drive'

const AUTH_URL = 'https://accounts.google.com/o/oauth2/v2/auth'
const TOKEN_URL = 'https://oauth2.googleapis.com/token'
export const SCOPE = 'https://www.googleapis.com/auth/drive.file'

const b64url = buf => buf.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')

const PAGE = msg => `<!doctype html><meta charset="utf-8"><title>Docboard</title>
<body style="font:16px -apple-system,system-ui;background:#EDE8DE;color:#2a2622;display:grid;place-items:center;height:90vh;margin:0">
<div style="text-align:center"><h2 style="font-weight:600;margin:0 0 8px">${msg}</h2><p style="color:#6b645b;margin:0">You can close this tab and go back to Docboard.</p></div>`

export function googleAuth({ clientId, clientSecret, tokenFile }) {
  let refresh = null
  let access = null // { token, exp }
  let pending = null // in-flight sign-in

  async function saveRefresh(tok) {
    refresh = tok
    if (!tok) { await fsp.rm(tokenFile, { force: true }); return }
    const data = safeStorage.isEncryptionAvailable() ? safeStorage.encryptString(tok) : Buffer.from('plain:' + tok)
    await fsp.writeFile(tokenFile, data, { mode: 0o600 })
  }

  async function loadRefresh() {
    if (refresh) return refresh
    let data
    try { data = await fsp.readFile(tokenFile) } catch (_) { return null }
    try {
      refresh = data.subarray(0, 6).toString() === 'plain:' ? data.subarray(6).toString() : safeStorage.decryptString(data)
    } catch (_) { refresh = null }
    return refresh
  }

  async function tokenRequest(params) {
    const body = new URLSearchParams({ client_id: clientId, ...(clientSecret ? { client_secret: clientSecret } : {}), ...params })
    const res = await fetch(TOKEN_URL, { method: 'POST', body, headers: { 'Content-Type': 'application/x-www-form-urlencoded' } })
    const json = await res.json().catch(() => ({}))
    if (!res.ok) {
      const err = json.error || `HTTP ${res.status}`
      if (err === 'invalid_grant' || err === 'unauthorized_client' || err === 'invalid_client') throw new AuthError(json.error_description || err)
      throw new Error('Google sign-in failed: ' + err)
    }
    return json
  }

  return {
    configured: !!clientId,
    async signedIn() { return !!(await loadRefresh()) },

    /** Opens the browser and resolves once Google sends the user back. */
    signIn() {
      if (pending) return pending.promise
      const verifier = b64url(randomBytes(48))
      const challenge = b64url(createHash('sha256').update(verifier).digest())
      const state = b64url(randomBytes(16))
      let server, timer, cancel
      const promise = new Promise((resolve, reject) => {
        const finish = (err, val) => {
          clearTimeout(timer)
          try { server.close() } catch (_) {}
          pending = null
          err ? reject(err) : resolve(val)
        }
        cancel = () => finish(new Error('cancelled'))
        server = createServer(async (req, res) => {
          const u = new URL(req.url, 'http://127.0.0.1')
          if (u.pathname !== '/') { res.writeHead(404); res.end(); return }
          const code = u.searchParams.get('code')
          if (u.searchParams.get('state') !== state || (!code && !u.searchParams.get('error'))) { res.writeHead(400); res.end('Bad request'); return }
          if (!code) {
            res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(PAGE('Sign-in was cancelled'))
            finish(new Error('cancelled'))
            return
          }
          try {
            const tok = await tokenRequest({ code, code_verifier: verifier, grant_type: 'authorization_code', redirect_uri: `http://127.0.0.1:${server.address().port}` })
            if (!tok.refresh_token) throw new Error('Google did not return a refresh token')
            await saveRefresh(tok.refresh_token)
            access = { token: tok.access_token, exp: Date.now() + (tok.expires_in || 3600) * 1000 }
            res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(PAGE('Docboard is connected to Google Drive'))
            finish(null, true)
          } catch (err) {
            res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(PAGE('Sign-in didn’t work'))
            finish(err)
          }
        })
        server.on('error', err => finish(err))
        server.listen(0, '127.0.0.1', () => {
          const u = new URL(AUTH_URL)
          u.search = new URLSearchParams({
            client_id: clientId, redirect_uri: `http://127.0.0.1:${server.address().port}`, response_type: 'code', scope: SCOPE,
            code_challenge: challenge, code_challenge_method: 'S256', state, access_type: 'offline', prompt: 'consent'
          }).toString()
          shell.openExternal(u.toString())
        })
        timer = setTimeout(() => finish(new Error('timeout')), 10 * 60 * 1000)
      })
      pending = { promise, cancel }
      return promise
    },
    cancelSignIn() { if (pending) pending.cancel() },

    async token() {
      if (access && access.exp - 60000 > Date.now()) return access.token
      const r = await loadRefresh()
      if (!r) throw new AuthError('Not signed in')
      const tok = await tokenRequest({ refresh_token: r, grant_type: 'refresh_token' })
      access = { token: tok.access_token, exp: Date.now() + (tok.expires_in || 3600) * 1000 }
      return access.token
    },
    expire() { access = null },

    async signOut() {
      const r = await loadRefresh()
      access = null
      await saveRefresh(null)
      if (r) fetch('https://oauth2.googleapis.com/revoke', { method: 'POST', body: new URLSearchParams({ token: r }) }).catch(() => {})
    }
  }
}
