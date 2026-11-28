import { resolve } from 'node:path'
import { defineConfig } from 'electron-vite'
import react from '@vitejs/plugin-react'

// Production CSP (also sent as a header by the app:// protocol handler in the main process).
const CSP_PROD = [
  "default-src 'none'", "script-src 'self'", "style-src 'self'", "img-src 'self' data: blob:",
  "font-src 'self'", "connect-src 'self'", "media-src 'none'", "object-src 'none'", "frame-src 'none'",
  "worker-src 'none'", "base-uri 'none'", "form-action 'none'"
].join('; ')
// Dev only: Vite's HMR client and React Refresh need inline scripts/styles and a websocket.
const CSP_DEV = [
  "default-src 'self'", "script-src 'self' 'unsafe-inline'", "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:", "font-src 'self'", "connect-src 'self' ws://localhost:* ws://127.0.0.1:*",
  "object-src 'none'", "base-uri 'none'", "form-action 'none'"
].join('; ')

function csp() {
  let dev = false
  return {
    name: 'docboard-csp',
    configResolved(c) { dev = c.command === 'serve' },
    transformIndexHtml(html) { return html.replace('%DOCBOARD_CSP%', dev ? CSP_DEV : CSP_PROD) }
  }
}

export default defineConfig({
  main: {
    build: { outDir: 'out/main' }
  },
  preload: {
    build: { outDir: 'out/preload' }
  },
  renderer: {
    root: resolve(__dirname, 'src/renderer'),
    base: './',
    resolve: {
      alias: { '@nm': resolve(__dirname, 'node_modules') }
    },
    build: {
      outDir: resolve(__dirname, 'out/renderer'),
      assetsInlineLimit: 0,
      minify: true
    },
    plugins: [react(), csp()]
  }
})
