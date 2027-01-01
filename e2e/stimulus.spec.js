const { test, expect } = require('./fixtures')
const { MEMBER, login } = require('./helpers')

// The five behaviours that run as Stimulus controllers. Each test also fails on
// a script error, so a controller that throws is noticed.

const PHOTO = {
  name: 'made-up-photo.png',
  mimeType: 'image/png',
  buffer: Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    'base64'
  )
}

let scriptErrors

// Controllers load after the page does, so wait for one before using its element.
async function connected(page, selector, identifier) {
  await page.waitForFunction(
    ([css, name]) => {
      const element = document.querySelector(css)
      return Boolean(element && window.Stimulus?.getControllerForElementAndIdentifier(element, name))
    },
    [selector, identifier]
  )
}

test.beforeEach(async ({ page }) => {
  scriptErrors = []
  page.on('pageerror', (error) => scriptErrors.push(error.message))
  page.on('console', (message) => {
    // Blocked outside requests are logged as failed resources; they are not script errors.
    if (message.type() === 'error' && !message.text().startsWith('Failed to load resource')) {
      scriptErrors.push(message.text())
    }
  })
})

test.afterEach(() => {
  expect(scriptErrors).toEqual([])
})

test('photo: Browse opens the file picker and the file name follows the choice', async ({ page }) => {
  await login(page)
  await page.goto('/cases/new')
  await connected(page, '[data-controller="file-name"]', 'file-name')

  const chooser = page.waitForEvent('filechooser')
  await page.getByRole('button', { name: 'Browse' }).click()
  await (await chooser).setFiles(PHOTO)
  await expect(page.locator('#photoCover_article')).toHaveValue(PHOTO.name)

  await page.locator('#lefile_article').setInputFiles([])
  await expect(page.locator('#photoCover_article')).toHaveValue('')
})

test('blurb: the counter follows the text and warns near the limit', async ({ page }) => {
  await login(page)
  // An existing case starts with the count for the text it already has.
  await page.goto('/cases/sven-svensson/edit')
  const saved = await page.locator('#case_blurb').inputValue()
  expect(saved.length).toBeGreaterThan(0)
  const limit = Number(await page.locator('#counter').getAttribute('data-maximum-length'))
  await expect(page.locator('#counter')).toHaveText(String(limit - saved.length))

  await page.goto('/cases/new')
  await connected(page, '[data-controller="blurb-counter"]', 'blurb-counter')
  const counter = page.locator('#counter')
  const container = page.locator('#characters-count')
  const maximum = Number(await counter.getAttribute('data-maximum-length'))

  await page.locator('#case_blurb').fill('a'.repeat(10))
  await expect(counter).toHaveText(String(maximum - 10))
  await expect(container).not.toHaveClass(/danger/)

  await page.locator('#case_blurb').fill('a'.repeat(maximum - 49))
  await expect(counter).toHaveText('49')
  await expect(container).toHaveClass(/danger/)

  await page.locator('#case_blurb').fill('a'.repeat(maximum - 50))
  await expect(counter).toHaveText('50')
  await expect(container).not.toHaveClass(/danger/)
})

// The case form does not save new links yet (saving drops them), so the list
// from the case page is built in the page and Stimulus connects it there.
test('links: a long list shows ten, then all, then ten again', async ({ page }) => {
  await page.goto('/cases/sven-svensson')
  await page.waitForFunction(() => Boolean(window.Stimulus))
  await page.locator('h4.article_subheader').first().evaluate((heading) => {
    const list = document.createElement('ul')
    list.id = 'link-list'
    list.dataset.controller = 'show-more'
    list.dataset.showMoreThresholdValue = '10'
    list.dataset.action = 'click->show-more#handleToggle'
    for (let i = 1; i <= 12; i += 1) {
      const item = document.createElement('li')
      item.dataset.showMoreTarget = 'item'
      item.textContent = `Made-up story ${i}`
      list.appendChild(item)
    }
    heading.before(list)
  })

  const items = page.locator('#link-list [data-show-more-target="item"]')
  await expect(items).toHaveCount(12)
  await expect(items.filter({ visible: true })).toHaveCount(10)

  await page.getByRole('button', { name: 'Show more' }).click()
  await expect(items.filter({ visible: true })).toHaveCount(12)

  await page.getByRole('button', { name: 'Show less' }).click()
  await expect(items.filter({ visible: true })).toHaveCount(10)
})

test('popovers: hovering a help icon or case button shows its explanation', async ({ page }) => {
  await page.goto('/cases/sven-svensson')
  await connected(page, 'button[data-title][data-controller="popover"]', 'popover')
  await page.getByRole('button', { name: 'History' }).hover()
  await expect(page.locator('.popover')).toBeVisible()

  await login(page)
  await page.goto('/cases/new')
  await connected(page, 'img[data-title="Blurb"]', 'popover')
  await page.locator('img[data-title="Blurb"]').hover()
  await expect(page.locator('.popover .popover-title')).toHaveText('Blurb')
})

test('pickers: agencies and message recipients can be searched and chosen', async ({ page }) => {
  await login(page)
  await page.goto('/cases/new')
  const agency = 'City of Houston Police Department'
  await page.locator('#links .select2-search__field').fill('Houston')
  await page.locator('.select2-results__option', { hasText: agency }).click()
  await expect(page.locator('.select2-selection__choice', { hasText: agency })).toBeVisible()

  await page.goto('/conversations/new')
  await page.locator('.select2-search__field').fill(MEMBER.name.split(' ')[0])
  await page.locator('.select2-results__option', { hasText: MEMBER.name }).click()
  await expect(page.locator('.select2-selection__choice', { hasText: MEMBER.name })).toBeVisible()
  await expect(page.locator('select[name="conversation[recipients][]"] option:checked')).toHaveText(MEMBER.name)
})
