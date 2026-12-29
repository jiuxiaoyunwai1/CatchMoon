import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './tests',
  use: { baseURL: 'http://127.0.0.1:4190', channel: 'chrome', locale: 'zh-CN', viewport: { width: 1440, height: 960 }, actionTimeout: 5000 },
  webServer: {
    command: 'python3 serve.py --port 4190',
    url: 'http://127.0.0.1:4190',
    stderr: 'ignore',
  },
  reporter: 'list',
  workers: 3,
  fullyParallel: true,
  timeout: 25000,
  expect: { timeout: 4000 },
})
