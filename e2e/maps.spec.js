const { test, expect } = require('./fixtures')
const { login } = require('./helpers')

test.describe('maps', () => {
  test('happy path: map index explains the pins', async ({ page }) => {
    const osmTileRequests = []
    page.on('request', (request) => {
      if (/openstreetmap\.org/i.test(request.url())) {
        osmTileRequests.push(request.url())
      }
    })
    await page.goto('/maps')
    await expect(page.getByRole('heading', { name: /Click on the map pins below to learn more/ })).toBeVisible()
    await expect(page.locator('#map-container')).toBeVisible()
    await expect(page.getByRole('link', { name: 'Back to the Main Page' })).toBeVisible()
    await expect
      .poll(() => page.locator('img.leaflet-tile-loaded[src^="/tiles/"]').count(), { timeout: 15_000 })
      .toBeGreaterThan(0)
    expect(osmTileRequests).toEqual([])
  })

  test('error: guest is prompted to log in instead of seeing follow instructions', async ({ page }) => {
    await page.goto('/maps')
    // Look inside the map introduction: the page header has its own Login link.
    // This one reads "Login" and opens the sign-up page.
    const intro = page.locator('.ebwiki-map-intro')
    await expect(intro).toContainText(/follow specific cases/i)
    await intro.getByRole('link', { name: 'Login' }).click()
    await expect(page).toHaveURL(/\/users\/sign_up$/)
  })

  test('error: signed-in user no longer sees the guest login prompt on the map', async ({ page }) => {
    await login(page)
    await page.goto('/maps')
    await expect(page.locator('.ebwiki-map-intro')).toContainText(/follow button/i)
    await expect(page.getByText(/follow specific cases and we will update you/)).toHaveCount(0)
  })
})
