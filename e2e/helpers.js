const { test: base, expect } = require('@playwright/test')

// Every spec uses this `test`. When a test fails it prints the page the
// browser ended on (URL, HTTP status of the last page load, heading and the
// start of the visible text), so a CI log shows what the app rendered
// instead of only which locator timed out.
const test = base.extend({
  failureContext: [
    async ({ page }, use, testInfo) => {
      let lastStatus = null
      page.on('response', (response) => {
        if (response.request().isNavigationRequest() && response.frame() === page.mainFrame()) {
          lastStatus = response.status()
        }
      })
      await use()
      if (testInfo.status === testInfo.expectedStatus) return
      const text = await page
        .locator('main')
        .innerText({ timeout: 1000 })
        .catch(() => '(no body)')
      const heading = await page
        .locator('h1')
        .first()
        .innerText({ timeout: 1000 })
        .catch(() => '(no h1)')
      console.log(
        `[e2e failure context] ${testInfo.title}\n` +
          `  url: ${page.url()}\n  last page status: ${lastStatus}\n  h1: ${heading}\n` +
          `  text: ${text.replace(/\s+/g, ' ').slice(0, 300)}`
      )
    },
    { auto: true }
  ]
})

const ADMIN = {
  email: process.env.E2E_EMAIL || 'jdoe@example.com',
  password: process.env.E2E_PASSWORD || 'password',
  name: 'John Doe'
}
const MEMBER = {
  email: process.env.E2E_MEMBER_EMAIL || 'jsmith@example.com',
  password: process.env.E2E_MEMBER_PASSWORD || 'password',
  name: 'Jane Smith'
}

const SIGN_IN_NOTICE = 'You need to sign in or sign up before continuing.'

async function login(page, user = ADMIN, expectedOrigin) {
  await page.goto('/users/sign_in')
  if (expectedOrigin) {
    await expect(page).toHaveURL(new URL('/users/sign_in', expectedOrigin).href)
    const form = page.locator('form').filter({ has: page.getByRole('button', { name: 'Log in' }) })
    const action = await form.getAttribute('action')
    expect(new URL(action || page.url(), page.url()).href).toBe(new URL('/users/sign_in', expectedOrigin).href)
    expect((await form.getAttribute('method'))?.toLowerCase()).toBe('post')
  }
  await page.getByLabel('Email').fill(user.email)
  await page.getByLabel('Password').fill(user.password)
  await page.getByRole('button', { name: 'Log in' }).click()
  await page.waitForURL((url) => !url.pathname.includes('/users/sign_in'))
}

async function logout(page, user = ADMIN) {
  await page.locator('a.dropdown-toggle', { hasText: user.email }).click()
  await page.getByRole('link', { name: 'Log Out' }).click()
  await expectSignedOut(page)
}

async function expectSignedOut(page) {
  await expectFlash(page, 'Signed out successfully.')
  await expect(page.getByRole('link', { name: 'Login' }).first()).toBeVisible()
}

async function expectAuthRequired(page) {
  await expect(page).toHaveURL(/\/users\/sign_in/)
  await expect(page.getByText(SIGN_IN_NOTICE)).toBeVisible()
}

// Pass the response from page.goto. Checks the status code rather than the
// error page's wording, which differs between development and production.
async function expectNotFound(response) {
  expect(response.status()).toBe(404)
}

async function searchFor(page, query) {
  const search = page.locator('#ebwiki-site-header')
  await search.getByRole('textbox', { name: 'Search' }).fill(query)
  await search.getByRole('button', { name: 'Search' }).click()
}

async function expectFlash(page, text) {
  await expect(page.getByText(text)).toBeVisible()
}

async function disableHtml5(form) {
  await form.evaluate((el) => {
    el.noValidate = true
  })
}

// The case form's rich text fields are CKEditor 4 instances (loaded from
// its CDN). Set the text through CKEditor so it is what the form submits.
// The instance exists before it is ready, and setData finishes
// asynchronously, so wait for both.
async function fillRichText(page, textareaId, text) {
  await page.waitForFunction(
    (id) => window.CKEDITOR && window.CKEDITOR.instances[id] && window.CKEDITOR.instances[id].status === 'ready',
    textareaId
  )
  await page.evaluate(
    ({ id, value }) =>
      new Promise((resolve) => {
        window.CKEDITOR.instances[id].setData(value, { callback: resolve })
      }),
    { id: textareaId, value: text }
  )
}

async function fillNewCase(page, overrides = {}) {
  const title = overrides.title || `E2E Case ${Date.now()}`
  await page.locator('#case_title').fill(title)
  // The date picker uses DD/MM/YYYY (DatePickerInput#picker_pattern) and
  // clears a value it can't parse, so pass ISO dates and type them its way.
  const [year, month, day] = (overrides.date || '2018-06-15').split('-')
  await page.locator('#case_date').fill(`${day}/${month}/${year}`)
  await page.locator('#case_cause_of_death').selectOption(overrides.cause || 'shooting')
  await page.getByRole('link', { name: 'Add a Subject' }).click()
  await page.locator('.nested-fields input[name*="[name]"]').first().fill(overrides.subject || 'E2E Victim')
  await page.getByLabel('City').fill(overrides.city || 'Houston')
  await page.locator('#case_state_id').selectOption({ label: overrides.state || 'Texas' })
  await fillRichText(page, 'case_overview', overrides.overview || 'Overview of the incident for e2e.')
  await page.getByLabel('Blurb').fill(overrides.blurb || 'A short blurb about the case.')
  await page.getByLabel('Summary').fill(overrides.summary || 'Created via Playwright e2e.')
  return title
}

function unique(prefix) {
  return `${prefix} ${Date.now()}`
}

module.exports = {
  test,
  expect,
  ADMIN,
  MEMBER,
  SIGN_IN_NOTICE,
  login,
  logout,
  expectAuthRequired,
  expectNotFound,
  expectFlash,
  expectSignedOut,
  disableHtml5,
  fillRichText,
  fillNewCase,
  searchFor,
  unique
}
