// The test run must not reach outside services. One check for each way it once did.
const { execFileSync } = require('node:child_process')
const path = require('node:path')
const { test, expect } = require('./fixtures')
const { ADMIN, login } = require('./helpers')

// Boots the app through e2e/rails.rb the way the test server does, but stops
// before serving and prints how email would be delivered. Nothing is sent.
const MAIL_PROBE = `
  def self.load(*)
    require File.expand_path('config/environment')
    print 'delivery_method=', ActionMailer::Base.delivery_method, ',', Devise.mailer.delivery_method
  end
  ARGV.replace(['server'])
  require File.expand_path('e2e/rails.rb')
`

test('profile pictures are answered locally', async ({ page }) => {
  await login(page, ADMIN)
  await page.goto('/users/john-doe')
  const avatar = page.locator('img[src*="gravatar.com/avatar/"]')
  // The placeholder is one pixel wide. A real picture is as wide as the size asked for.
  await expect(avatar).toHaveJSProperty('complete', true)
  await expect(avatar).toHaveJSProperty('naturalWidth', 1)
})

test('map pages do not request OpenStreetMap tiles', async ({ page }) => {
  const osmTileRequests = []
  page.on('request', (request) => {
    if (/tile\.openstreetmap\.org/i.test(request.url())) {
      osmTileRequests.push(request.url())
    }
  })
  await page.goto('/maps')
  await expect(page.locator('#map-container')).toBeVisible()
  await expect
    .poll(() => page.locator('img.leaflet-tile-loaded[src^="/tiles/"]').count(), { timeout: 15_000 })
    .toBeGreaterThan(0)
  expect(osmTileRequests).toEqual([])
})

function bundleMailProbeOutput() {
  const root = path.resolve(__dirname, '..')
  const attempts = [
    ['mise', ['exec', 'ruby@3.4.13', '--', 'bundle', 'exec', 'ruby', '-e', MAIL_PROBE]],
    ['bundle', ['exec', 'ruby', '-e', MAIL_PROBE]]
  ]
  let lastError
  for (const [command, args] of attempts) {
    try {
      return execFileSync(command, args, { cwd: root, encoding: 'utf8' })
    } catch (error) {
      lastError = error
    }
  }
  throw lastError
}

test('the test server cannot send real email', () => {
  const output = bundleMailProbeOutput()
  expect(output).toContain('delivery_method=test,test')
})
