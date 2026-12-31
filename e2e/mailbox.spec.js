const { test, expect } = require('./fixtures')
const {
  ADMIN,
  MEMBER,
  login,
  logout,
  expectAuthRequired,
  expectNotFound,
  expectFlash,
  unique
} = require('./helpers')

test.describe('mailbox folders', () => {
  test('happy path: inbox, sent, and trash are reachable', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/mailbox/inbox')
    await expect(page.getByRole('link', { name: 'Inbox' })).toBeVisible()
    await page.getByRole('link', { name: 'Sent' }).click()
    await expect(page).toHaveURL(/\/mailbox\/sent/)
    await page.getByRole('link', { name: 'Trash' }).click()
    await expect(page).toHaveURL(/\/mailbox\/trash/)
    await expect(page.getByRole('link', { name: 'Compose a message' })).toBeVisible()
  })

  test('error: guest cannot open inbox', async ({ page }) => {
    await page.goto('/mailbox/inbox')
    await expectAuthRequired(page)
  })

  test('error: guest cannot open sent mail', async ({ page }) => {
    await page.goto('/mailbox/sent')
    await expectAuthRequired(page)
  })
})

test.describe('compose message', () => {
  test('happy path: send a message to another user', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/conversations/new')
    await page.locator('select[name="conversation[recipients][]"]').selectOption({ label: MEMBER.name })
    const subject = unique('E2E subject')
    await page.getByLabel('Subject').fill(subject)
    await page.getByPlaceholder('Type your message here').fill('Hello from Playwright.')
    await page.getByRole('button', { name: 'Send Message' }).click()
    await expectFlash(page, 'Your message was successfully sent!')
    await expect(page.getByText(subject)).toBeVisible()
    await expect(page.getByText('Hello from Playwright.')).toBeVisible()

    await logout(page, ADMIN)
    await login(page, MEMBER)
    await page.goto('/mailbox/inbox')
    const thread = page.locator('.media-body').filter({ hasText: subject })
    await expect(thread).toBeVisible()
    await thread.getByRole('link', { name: 'View', exact: true }).click()
    await expect(page.getByText('Hello from Playwright.')).toBeVisible()
  })

  test('error: guest is sent to sign in', async ({ page }) => {
    await page.goto('/conversations/new')
    await expectAuthRequired(page)
  })

  test('error: blank subject and body are rejected', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/conversations/new')
    await page.locator('select[name="conversation[recipients][]"]').selectOption({ label: MEMBER.name })
    await page.getByRole('button', { name: 'Send Message' }).click()
    await expect(page.getByText("Subject can't be blank", { exact: false })).toBeVisible()
    await expect(page.getByText("Body can't be blank", { exact: false })).toBeVisible()
  })
})

test.describe('reply and trash', () => {
  test('happy path: reply, trash, and restore a conversation', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/conversations/new')
    await page.locator('select[name="conversation[recipients][]"]').selectOption({ label: MEMBER.name })
    const subject = unique('E2E thread')
    await page.getByLabel('Subject').fill(subject)
    await page.getByPlaceholder('Type your message here').fill('First message')
    await page.getByRole('button', { name: 'Send Message' }).click()
    await page.getByPlaceholder('Reply Message').fill('Thanks for reading.')
    await page.getByRole('button', { name: 'Reply' }).click()
    await expectFlash(page, 'Your reply message was successfully sent!')
    await expect(page.getByText('Thanks for reading.')).toBeVisible()

    page.once('dialog', (dialog) => dialog.accept())
    await page.getByRole('link', { name: 'Move to trash' }).click()
    await expect(page).toHaveURL(/\/mailbox\/inbox/)
    await page.getByRole('link', { name: 'Trash' }).click()
    await page.locator('.media-body').filter({ hasText: subject }).getByRole('link', { name: 'View', exact: true }).click()
    await page.getByRole('link', { name: 'Untrash' }).click()
    await expect(page).toHaveURL(/\/mailbox\/inbox/)

    // The signed-in user started this thread, so it belongs in Sent once restored.
    const thread = page.locator('.media-body').filter({ hasText: subject })
    await page.getByRole('link', { name: 'Trash' }).click()
    await expect(page).toHaveURL(/\/mailbox\/trash/)
    await expect(thread).toHaveCount(0)
    await page.getByRole('link', { name: 'Sent' }).click()
    await expect(page).toHaveURL(/\/mailbox\/sent/)
    await expect(thread).toBeVisible()
  })

  test('error: blank reply adds no message', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/conversations/new')
    await page.locator('select[name="conversation[recipients][]"]').selectOption({ label: MEMBER.name })
    await page.getByLabel('Subject').fill(unique('E2E blank reply'))
    await page.getByPlaceholder('Type your message here').fill('Needs a reply')
    await page.getByRole('button', { name: 'Send Message' }).click()
    const messages = page.locator('.panel-body .media')
    await expect(messages).toHaveCount(1)

    // Check the thread, not the notice: without EBWiki #4724 a blank
    // reply still says it was sent, although nothing is saved.
    await page.waitForLoadState()
    const reloaded = page.waitForEvent('load')
    await page.getByRole('button', { name: 'Reply' }).click()
    await reloaded
    await expect(messages).toHaveCount(1)

    // A real reply does show up, so the count above would catch a saved blank one.
    await page.getByPlaceholder('Reply Message').fill('A real reply')
    await page.getByRole('button', { name: 'Reply' }).click()
    await expect(messages.filter({ hasText: 'A real reply' })).toHaveCount(1)
    await expect(messages).toHaveCount(2)
  })

  test('error: unknown conversation is not found', async ({ page }) => {
    await login(page, ADMIN)
    await expectNotFound(page, '/conversations/999999')
  })
})
