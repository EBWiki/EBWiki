const { test, expect } = require('./fixtures')

test.describe('Atlas navigation', () => {
  test('narrow view: open the menu, use the links, then close it', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto('/')

    const header = page.locator('#ebwiki-site-header')
    const menuButton = header.getByRole('button', { name: 'Menu' })
    const primaryNav = header.getByRole('navigation', { name: 'Primary' })

    await expect(menuButton).toHaveAttribute('aria-expanded', 'false')
    await expect(primaryNav.getByRole('link', { name: 'About' })).toBeHidden()
    await expect(primaryNav.getByRole('link', { name: 'Login' })).toBeHidden()

    await menuButton.click()
    await expect(menuButton).toHaveAttribute('aria-expanded', 'true')
    const about = primaryNav.getByRole('link', { name: 'About' })
    const login = primaryNav.getByRole('link', { name: 'Login' })
    await expect(about).toBeVisible()
    await expect(login).toBeVisible()
    await expect(about).toHaveAttribute('href', /\/about/)
    await login.click()
    await expect(page).toHaveURL(/\/users\/sign_in/)

    await page.goto('/')
    await menuButton.click()
    await expect(menuButton).toHaveAttribute('aria-expanded', 'true')
    await menuButton.click()
    await expect(menuButton).toHaveAttribute('aria-expanded', 'false')
    await expect(primaryNav.getByRole('link', { name: 'About' })).toBeHidden()
  })

  test('desktop view: primary links stay visible without a menu button', async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 })
    await page.goto('/')

    const header = page.locator('#ebwiki-site-header')
    await expect(header.getByRole('button', { name: 'Menu' })).toBeHidden()
    await expect(header.getByRole('link', { name: 'About' })).toBeVisible()
    await expect(header.getByRole('link', { name: 'Login' })).toBeVisible()
  })
})