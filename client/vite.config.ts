import { defineConfig } from 'vite'
import { fileURLToPath, URL } from 'node:url'
import preact from '@preact/preset-vite'

export default defineConfig({
  // reactAliasesEnabled is off on purpose: `react` must resolve to our
  // local compat layer (preact/compat + `use`/`useOptimistic` polyfills
  // required by react-router v8), not to bare preact/compat.
  plugins: [preact({ reactAliasesEnabled: false })],
  resolve: {
    // `react` resolves to a local compat layer (preact/compat + React 19
    // `use`/`useOptimistic` polyfills required by react-router v8).
    alias: [
      {
        find: /^react$/,
        replacement: fileURLToPath(new URL('./src/lib/preact-compat.js', import.meta.url)),
      },
      { find: /^react\/jsx-runtime$/, replacement: 'preact/jsx-runtime' },
      { find: /^react-dom$/, replacement: 'preact/compat' },
      { find: /^react-dom\/client$/, replacement: 'preact/compat/client' },
      { find: /^react-dom\/test-utils$/, replacement: 'preact/test-utils' },
    ],
  },
  server: {
    host: '0.0.0.0',
    port: Number(process.env.DEV_PORT) || 5173,
    strictPort: true,
    proxy: {
      '/api': {
        target: `http://127.0.0.1:${Number(process.env.PORT) || 3000}`,
        changeOrigin: true,
        secure: false,
        configure(proxy) {
          const originalEmit = proxy.emit.bind(proxy)
          proxy.emit = ((event: string, ...args: unknown[]) => {
            if (event === 'error') {
              const [err, , res] = args as [NodeJS.ErrnoException, unknown, unknown]
              if (err?.code === 'ECONNREFUSED') {
                const r = res as import('http').ServerResponse | undefined
                if (r && typeof r.writeHead === 'function' && !r.headersSent) {
                  r.writeHead(503, {
                    'Content-Type': 'application/json',
                    'x-dango-not-ready': '1',
                  })
                  r.end(JSON.stringify({ error: 'Backend is starting up' }))
                }
                return false
              }
            }
            return (originalEmit as (...a: unknown[]) => boolean)(event, ...args)
          }) as typeof proxy.emit
        },
      },
    },
  },
  build: {
    chunkSizeWarningLimit: 1000,
    cssMinify: 'esbuild',
    rollupOptions: {
      output: {
        manualChunks(id) {
          if (id.includes('components/common/Icon')) return 'vendor-icons'
          if (!id.includes('node_modules')) return
          if (id.includes('preact') || id.includes('react-router')) return 'vendor-core'
          if (id.includes('@tanstack/react-query')) return 'vendor-query'
          if (id.includes('@floating-ui') || id.includes('embla-carousel')) return 'vendor-ui'
        },
      },
    },
  },
})
