const { test, expect } = require('@playwright/test')
const { login } = require('../e2e/helpers')

test('staging admin can sign in and open New Agency', async ({ page, baseURL }) => {
  const admin = {
    email: process.env.E2E_STAGING_ADMIN_EMAIL,
    password: process.env.E2E_STAGING_ADMIN_PASSWORD
  }
  try {
    await login(page, admin, baseURL)
  } catch {
    // Browser action errors can contain input values.
    throw new Error('EBWiki staging admin sign-in did not complete.')
  }

  const formURL = new URL('/admin/agencies/new', baseURL).href
  const response = await page.goto(formURL)
  expect(response?.status()).toBe(200)
  await expect(page).toHaveURL(formURL)
  await expect(page.getByLabel('Name', { exact: true })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Create Agency', exact: true })).toBeVisible()
})
