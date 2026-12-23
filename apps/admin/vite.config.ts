import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'
import version from '../../version.json'
import { normalizeApiOrigin } from './src/api_origin'

export default defineConfig(({ mode }) => {
  const apiUrl = normalizeApiOrigin(
    loadEnv(mode, process.cwd(), 'VITE_').VITE_API_URL,
  )
  const deploymentMetadata = JSON.stringify({ ...version, apiUrl })
  return {
    plugins: [
      react(),
      {
        name: 'master-version',
        configureServer(server) {
          server.middlewares.use('/version.json', (_request, response) => {
            response.setHeader('Content-Type', 'application/json')
            response.end(deploymentMetadata)
          })
        },
        generateBundle() {
          this.emitFile({
            type: 'asset',
            fileName: 'version.json',
            source: deploymentMetadata,
          })
        },
      },
    ],
    server: { fs: { allow: ['../..'] } },
  }
})
