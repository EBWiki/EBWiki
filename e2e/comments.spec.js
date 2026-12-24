const { test, expect } = require('@playwright/test')
const { login, expectAuthRequired, disableHtml5, expectFlash } = require('./helpers')

test.describe('comment on a case', () => {
  test('happy path: signed-in user posts a comment', async ({ page }) => {
    await login(page)
    await page.goto('/cases/sven-svensson')
    const content = `E2E comment ${Date.now()}`
    await page.getByLabel('Comment on this case').fill(content)
    await page.getByRole('button', { name: 'Add comment' }).click()
    await expectFlash(page, 'Comment added.')
    await expect(page.locator('.commentList').getByText(content, { exact: true })).toBeVisible()
  })

  test('error: guest submit is sent to sign in', async ({ page }) => {
    await page.goto('/cases/sven-svensson')
    await page.getByLabel('Comment on this case').fill('Guest should not post this')
    await page.getByRole('button', { name: 'Add comment' }).click()
    await expectAuthRequired(page)
  })

  test('error: blank comment is blocked', async ({ page }) => {
    await login(page)
    await page.goto('/cases/sven-svensson')
    const form = page.locator('form').filter({
      has: page.getByLabel('Comment on this case')
    })
    await disableHtml5(form)
    await page.getByRole('button', { name: 'Add comment' }).click()
    await expect(page).toHaveURL(/\/cases\/sven-svensson/)
    await expectFlash(page, 'Comment could not be added. Write the comment before submitting.')
  })
})
