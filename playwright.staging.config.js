const { defineConfig, devices } = require('@playwright/test')

const origin = 'https://staging.ebwiki.org'
const required = ['STAGING_USERNAME', 'STAGING_PASSWORD', 'E2E_STAGING_ADMIN_EMAIL', 'E2E_STAGING_ADMIN_PASSWORD']
const missing = required.filter((name) => !process.env[name]?.trim())
if (missing.length) throw new Error(`Missing staging test variables: ${missing.join(', ')}`)

module.exports = defineConfig({
  testDir: './e2e-staging',
  retries: 0,
  reporter: 'list',
  use: {
    ...devices['Desktop Chrome'],
    baseURL: origin,
    httpCredentials: {
      origin,
      username: process.env.STAGING_USERNAME,
      password: process.env.STAGING_PASSWORD
    },
    trace: 'off',
    screenshot: 'off',
    video: 'off'
  }
})
