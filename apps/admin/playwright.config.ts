import { defineConfig } from '@playwright/test'
import { fileURLToPath } from 'node:url'
import {
  API_ORIGIN,
  ADMIN_ORIGIN,
  ADMIN_TOKEN,
} from './tests/integration/fixture'

const python = process.env.VIBROGRAPH_TEST_PYTHON || 'python'

export default defineConfig({
  testDir: './tests/integration',
  testMatch: '**/*.e2e.ts',
  workers: 1,
  retries: 0,
  timeout: 60_000,
  expect: { timeout: 10_000 },
  forbidOnly: Boolean(process.env.CI),
  reporter: 'list',
  use: {
    baseURL: ADMIN_ORIGIN,
    browserName: 'chromium',
    channel: process.env.PLAYWRIGHT_CHROMIUM_CHANNEL || undefined,
    viewport: { width: 1440, height: 1050 },
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  webServer: [
    {
      name: 'API integration server',
      command: `"${python}" tests/integration_server.py`,
      cwd: fileURLToPath(new URL('../../services/api', import.meta.url)),
      env: { ADMIN_TOKEN, ADMIN_ORIGINS: ADMIN_ORIGIN },
      url: API_ORIGIN + '/health',
      reuseExistingServer: false,
      timeout: 60_000,
    },
    {
      name: 'Admin production preview',
      command:
        'npm run build && npm run preview -- --host 127.0.0.1 --port 14173 --strictPort',
      env: { VITE_API_URL: API_ORIGIN },
      url: ADMIN_ORIGIN,
      reuseExistingServer: false,
      timeout: 120_000,
    },
  ],
})
