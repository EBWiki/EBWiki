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

  test('desktop view: header search controls share height and vertical alignment', async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 })
    await page.goto('/')

    const header = page.locator('#ebwiki-site-header')
    const state = page.locator('.ebwiki-search-form__state')
    const query = page.locator('.ebwiki-search-form__query')
    const searchButton = page.locator('.ebwiki-header-search .btn-search')

    await expect(state).toBeVisible()
    await expect(query).toBeVisible()
    await expect(searchButton).toBeVisible()

    const stateBox = await state.boundingBox()
    const queryBox = await query.boundingBox()
    const buttonBox = await searchButton.boundingBox()

    expect(stateBox).not.toBeNull()
    expect(queryBox).not.toBeNull()
    expect(buttonBox).not.toBeNull()

    const heights = [stateBox.height, queryBox.height, buttonBox.height]
    const tops = [stateBox.y, queryBox.y, buttonBox.y]

    for (let i = 1; i < heights.length; i += 1) {
      expect(Math.abs(heights[i] - heights[0])).toBeLessThan(1)
      expect(Math.abs(tops[i] - tops[0])).toBeLessThan(1)
    }

    for (const height of heights) {
      expect(height).toBeGreaterThanOrEqual(44)
    }

    const aboutBox = await header.getByRole('link', { name: 'About' }).boundingBox()
    expect(aboutBox).not.toBeNull()
    expect(aboutBox.x - (buttonBox.x + buttonBox.width)).toBeGreaterThanOrEqual(16)
    expect(Math.abs((queryBox.x - (stateBox.x + stateBox.width)) + 1)).toBeLessThan(1)

    const placeholderFits = await query.evaluate((input) => {
      const style = getComputedStyle(input)
      const context = document.createElement('canvas').getContext('2d')
      context.font = getComputedStyle(input, '::placeholder').fontWeight + ' ' + style.fontSize + ' ' + style.fontFamily
      const available = input.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight)
      return context.measureText(input.placeholder).width <= available
    })
    expect(placeholderFits).toBe(true)
  })
})