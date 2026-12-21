import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// The API runs on the same origin in production (Nginx). In development,
// Vite proxies the backend paths so session cookies and CSRF work without CORS.
const apiTarget = process.env.VITE_API_PROXY_TARGET ?? 'http://localhost:8000'
const proxied = ['/api', '/admin', '/static', '/healthz', '/readyz']

export default defineConfig({
  plugins: [react()],
  server: {
    host: true,
    port: 5173,
    proxy: Object.fromEntries(proxied.map((path) => [path, { target: apiTarget }])),
  },
})
