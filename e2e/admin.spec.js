const { test, expect } = require('./fixtures')
const { ADMIN, MEMBER, login, expectFlash, unique } = require('./helpers')

test.describe('admin dashboard', () => {
  test('happy path: admin can open the agencies dashboard', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/admin')
    const dashboard = page.locator('.main-content')
    await expect(dashboard.getByRole('heading', { name: 'Agencies' })).toBeVisible()
    await expect(dashboard.getByRole('link', { name: /New agency/i })).toBeVisible()
  })

  test('error: guest is not an admin', async ({ page }) => {
    await page.goto('/admin')
    await expect(page.getByText('You are not an admin')).toBeVisible()
    await expect(page).toHaveURL(/\/$|\/\?/)
  })

  test('error: signed-in non-admin is blocked', async ({ page }) => {
    await login(page, MEMBER)
    await page.goto('/admin')
    await expect(page.getByText('You are not an admin')).toBeVisible()
  })
})

async function selectAgencyState(page) {
  const state = page.getByRole('textbox', { name: 'State', exact: true })
  await state.click()
  await state.press('ArrowDown')
  await state.press('Enter')
  await expect(page.locator('#agency_state_id')).not.toHaveValue('')
}

test.describe('admin agency create', () => {
  test('happy path: admin creates an agency', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/admin/agencies/new')
    const name = unique('Admin Agency')
    await page.getByLabel('Name').fill(name)
    await selectAgencyState(page)
    await page.getByRole('button', { name: /Create Agency/i }).click()
    await expect(page.getByText(/Agency was successfully created|successfully created/i)).toBeVisible()
    await expect(page.getByText(name)).toBeVisible()
  })

  test('error: non-admin cannot open the form', async ({ page }) => {
    await login(page, MEMBER)
    await page.goto('/admin/agencies/new')
    await expect(page.getByText('You are not an admin')).toBeVisible()
  })

  test('error: blank name is rejected', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/admin/agencies/new')
    await selectAgencyState(page)
    const form = page.locator('form').filter({ has: page.getByRole('button', { name: /Create Agency/i }) })
    await form.evaluate((el) => {
      el.noValidate = true
    })
    await page.getByRole('button', { name: /Create Agency/i }).click()
    await expect(page.getByRole('listitem').filter({ hasText: 'Please enter a name.' })).toBeVisible()
  })
})
