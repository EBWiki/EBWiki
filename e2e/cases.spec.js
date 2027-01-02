const { test, expect } = require('./fixtures')
const {
  ADMIN,
  login,
  expectAuthRequired,
  expectNotFound,
  expectFlash,
  disableHtml5,
  fillNewCase
} = require('./helpers')

test.describe('browse cases', () => {
  test('happy path: home page lists tracked cases', async ({ page }) => {
    await page.goto('/')
    await expect(page.getByRole('heading', { name: /cases of people killed by police/i })).toBeVisible()
    await expect(page.getByRole('heading', { name: 'Recently Updated' })).toBeVisible()
    await expect(page.locator('#front-gallery').getByRole('link', { name: /Sven Svensson/ })).toBeVisible()
  })

  test('error: unknown case slug is not found', async ({ page }) => {
    await expectNotFound(page, '/cases/this-case-does-not-exist')
  })

  test('error: empty high pagination page has no cases', async ({ page }) => {
    await page.goto('/?page=999')
    const gallery = page.locator('#front-gallery')
    await expect(gallery).toBeAttached()
    await expect(gallery.getByRole('listitem')).toHaveCount(0)
  })
})

test.describe('view case', () => {
  test('happy path: case show renders', async ({ page }) => {
    await page.goto('/cases/sven-svensson')
    await expect(page).toHaveTitle(/Sven Svensson/)
    await expect(page.getByText(/Cause of death/)).toBeVisible()
    await expect(page.getByRole('button', { name: 'Follow this case' })).toBeVisible()
    await expect(page.getByRole('button', { name: 'History' })).toBeVisible()
  })

  test('error: unknown slug is not found', async ({ page }) => {
    await expectNotFound(page, '/cases/missing-person-case')
  })

  test('error: numeric id that does not exist is not found', async ({ page }) => {
    await expectNotFound(page, '/cases/999999')
  })
})

test.describe('create case', () => {
  test('happy path: signed-in user creates a case', async ({ page }) => {
    await login(page)
    await page.goto('/cases/new')
    const title = await fillNewCase(page)
    await page.getByRole('button', { name: 'Create Case' }).click()
    await expectFlash(page, 'Case was created!')
    await expect(page).toHaveTitle(new RegExp(title))
  })

  test('error: guest is sent to sign in', async ({ page }) => {
    await page.goto('/cases/new')
    await expectAuthRequired(page)
  })

  test('error: future date is rejected', async ({ page }) => {
    await login(page)
    await page.goto('/cases/new')
    await fillNewCase(page, { date: '01/01/2099' })
    await page.getByRole('button', { name: 'Create Case' }).click()
    await expect(page.getByRole('heading', { name: 'New Case' })).toBeVisible()
    await expect(page.locator('#error_explanation')).toContainText(/must be in the past/i)
  })
})

// The typed date, the date picker and the saved case page use the same order.
for (const { locale, typed, written, picked } of [
  { locale: 'en-US', typed: '04/03/1990', written: 'April 3, 1990', picked: '04/05/1990' },
  { locale: 'en-GB', typed: '03/04/1990', written: '3 April 1990', picked: '05/04/1990' }
]) {
  test.describe(`case dates for ${locale}`, () => {
    test.use({ locale })

    test('happy path: April 3 is saved and read back', async ({ page }) => {
      await login(page)
      await page.goto('/cases/new')
      const title = await fillNewCase(page, { title: `E2E Date ${locale} ${Date.now()}`, date: typed })
      await page.getByRole('button', { name: 'Create Case' }).click()
      await expectFlash(page, 'Case was created!')
      await expect(page).toHaveTitle(new RegExp(title))
      await expect(page.getByText(written).first()).toBeVisible()
      await page.getByRole('button', { name: 'Edit', exact: true }).click()
      await expect(page.locator('#case_date')).toHaveValue(typed)

      // A day chosen from the calendar, April 5, is written in the same order.
      await page.getByRole('button', { name: 'Choose a date' }).click()
      await page.locator('.bootstrap-datetimepicker-widget td.day:not(.old):not(.new)')
        .getByText('5', { exact: true }).click()
      await expect(page.locator('#case_date')).toHaveValue(picked)
    })
  })
}

// Types over whatever the date field holds, key by key, then leaves the field.
async function retypeDate(page, text) {
  const field = page.locator('#case_date')
  await field.press('ControlOrMeta+a')
  await field.pressSequentially(text)
  await field.press('Tab')
}

// What is typed is what is saved. The calendar keeps its own date while the field is not in
// its padded format, such as 4/5/1990, so that date must never replace the typed text.
for (const { locale, first, corrected, overCalendar, storedCorrected, storedOverCalendar, storedEdited } of [
  {
    locale: 'en-US',
    first: '03/04/1990',
    corrected: '4/5/1990',
    storedCorrected: '1990-04-05',
    overCalendar: '3/4/1990',
    storedOverCalendar: '1990-03-04',
    storedEdited: '1990-06-07'
  },
  {
    locale: 'en-GB',
    first: '04/03/1990',
    corrected: '5/3/1990',
    storedCorrected: '1990-03-05',
    overCalendar: '4/3/1990',
    storedOverCalendar: '1990-03-04',
    storedEdited: '1990-07-06'
  }
]) {
  test.describe(`typed case dates for ${locale}`, () => {
    test.use({ locale })

    async function startNewCase(page, date) {
      await login(page)
      await page.goto('/cases/new')
      await fillNewCase(page, { title: `E2E Typed Date ${locale} ${Date.now()}`, date })
    }

    async function startEdit(page) {
      await startNewCase(page, first)
      await page.getByRole('button', { name: 'Create Case' }).click()
      await expectFlash(page, 'Case was created!')
      await page.getByRole('button', { name: 'Edit', exact: true }).click()
      await expect(page.locator('#case_date')).toHaveValue(first)
      await page.getByLabel('Summary').fill('Fixed the date.')
    }

    // Saves the form, reloads the saved case and checks the date stored for it (YYYY-MM-DD).
    async function expectStored(page, button, flash, date) {
      await page.getByRole('button', { name: button }).click()
      await expectFlash(page, flash)
      await page.reload()
      await expect(page.locator('.ebwiki-case__facts dd time')).toHaveAttribute('datetime', date)
    }

    test('new case: a corrected date is saved', async ({ page }) => {
      await startNewCase(page, first)
      await retypeDate(page, corrected)
      await expectStored(page, 'Create Case', 'Case was created!', storedCorrected)
    })

    test('new case: a date typed after opening the calendar is saved', async ({ page }) => {
      await startNewCase(page)
      const field = page.locator('#case_date')
      await field.fill('')
      await field.press('Tab')
      // Opening the calendar on an empty field fills in today.
      await page.getByRole('button', { name: 'Choose a date' }).click()
      await expect(field).not.toHaveValue('')
      await retypeDate(page, overCalendar)
      await expectStored(page, 'Create Case', 'Case was created!', storedOverCalendar)
    })

    test('edit form: a corrected date is saved', async ({ page }) => {
      await startEdit(page)
      await retypeDate(page, '06/07/1990')
      await retypeDate(page, corrected)
      await expectStored(page, 'Update Case', 'Case was updated!', storedCorrected)
    })

    test('edit form: a date typed after opening the calendar is saved', async ({ page }) => {
      await startEdit(page)
      await page.getByRole('button', { name: 'Choose a date' }).click()
      await expect(page.locator('.bootstrap-datetimepicker-widget')).toBeVisible()
      await retypeDate(page, '6/7/1990')
      await expectStored(page, 'Update Case', 'Case was updated!', storedEdited)
    })
  })
}

test.describe('case dates for a year-first visitor', () => {
  test.use({ locale: 'en-CA' })

  test('error: a year-last date stays as typed and is refused', async ({ page }) => {
    await login(page)
    await page.goto('/cases/new')
    await fillNewCase(page, { title: `E2E Year Last ${Date.now()}`, date: '04/03/1990' })
    await expect(page.locator('#case_date')).toHaveValue('04/03/1990')
    await page.getByRole('button', { name: 'Create Case' }).click()
    await expect(page.getByText('Please enter a real date as YYYY-MM-DD.').first()).toBeVisible()
    await expect(page.locator('#case_date')).toHaveValue('04/03/1990')
  })
})

test.describe('edit case', () => {
  test('happy path: signed-in user updates a case', async ({ page }) => {
    await login(page)
    await page.goto('/cases/sven-svensson/edit')
    await expect(page.getByRole('heading', { name: /Editing Case Sven Svensson/ })).toBeVisible()
    // Summary is cleared on every edit, so the saved value is checked on Blurb.
    const blurb = `E2E blurb ${Date.now()}`
    await page.locator('#case_blurb').fill(blurb)
    await page.getByLabel('Summary').fill(`E2E edit ${Date.now()}`)
    await page.getByRole('button', { name: 'Update Case' }).click()
    await expectFlash(page, 'Case was updated!')
    await expect(page).toHaveTitle(/Sven Svensson/)
    await page.goto('/cases/sven-svensson/edit')
    await expect(page.locator('#case_blurb')).toHaveValue(blurb)
  })

  test('error: guest is sent to sign in', async ({ page }) => {
    await page.goto('/cases/sven-svensson/edit')
    await expectAuthRequired(page)
  })

  test('error: blank title is rejected', async ({ page }) => {
    await login(page)
    await page.goto('/cases/sven-svensson/edit')
    const form = page.locator('form').filter({ has: page.getByRole('button', { name: 'Update Case' }) })
    await disableHtml5(form)
    await page.locator('#case_title').fill('')
    await page.getByLabel('Summary').fill('Tried to clear the title')
    await page.getByRole('button', { name: 'Update Case' }).click()
    await expect(page.locator('#error_explanation')).toContainText('Please specify a title')
  })
})

test.describe('case history', () => {
  test('happy path: history lists versions', async ({ page }) => {
    await page.goto('/cases/sven-svensson/history')
    await expect(page.getByRole('heading', { name: 'History', exact: true })).toBeVisible()
    await expect(page.getByRole('main').getByRole('listitem').filter({ hasText: 'Description of changes:' }).first()).toBeVisible()
  })

  test('error: unknown slug has no history', async ({ page }) => {
    await page.goto('/cases/not-a-real-case/history')
    await expect(page.getByRole('heading', { name: 'There is no history for this case.' })).toBeVisible()
  })

  test('error: legacy article history still resolves or reports missing', async ({ page }) => {
    await page.goto('/articles/not-a-real-case/history')
    await expect(page.getByRole('heading', { name: 'There is no history for this case.', exact: true })).toBeVisible()
  })
})

test.describe('case followers', () => {
  test('happy path: empty followers state', async ({ page }) => {
    await page.goto('/cases/max-mustermann/followers')
    await expect(
      page.getByRole('heading', { name: /no one currently following this case/i })
    ).toBeVisible()
  })

  test('error: unknown slug is not found', async ({ page }) => {
    await expectNotFound(page, '/cases/missing-case/followers')
  })

  test('happy path: follow shows on the followers page after reload', async ({ page }) => {
    await login(page, ADMIN)
    await page.goto('/cases/janez-novak')
    if (await page.getByRole('button', { name: 'Unfollow' }).isVisible()) {
      page.once('dialog', (dialog) => dialog.accept())
      await page.getByRole('button', { name: 'Unfollow' }).click()
    }
    await page.getByRole('button', { name: 'Follow this case' }).click()
    await expect(page.getByRole('button', { name: 'Unfollow' })).toBeVisible()

    await page.goto('/cases/janez-novak/followers')
    await expect(
      page.getByRole('heading', { name: /1 follower.+tracking it on EBWiki/i })
    ).toBeVisible()
    await expect(page.locator('.container a[href="/users/john-doe"] img')).toBeVisible()
    await page.reload()
    await expect(
      page.getByRole('heading', { name: /1 follower.+tracking it on EBWiki/i })
    ).toBeVisible()

    await page.goto('/cases/janez-novak')
    page.once('dialog', (dialog) => dialog.accept())
    await page.getByRole('button', { name: 'Unfollow' }).click()
    await expect(page.getByRole('button', { name: 'Follow this case' })).toBeVisible()
  })

  test('error: unknown case has no followers page', async ({ page }) => {
    await expectNotFound(page, '/cases/999999/followers')
  })
})

test.describe('follow case', () => {
  test('happy path: signed-in user follows and unfollows', async ({ page }) => {
    await login(page)
    await page.goto('/cases/kari-holm')
    if (await page.getByRole('button', { name: 'Unfollow' }).isVisible()) {
      page.once('dialog', (dialog) => dialog.accept())
      await page.getByRole('button', { name: 'Unfollow' }).click()
    }
    await page.getByRole('button', { name: 'Follow this case' }).click()
    await expect(page.getByRole('button', { name: 'Unfollow' })).toBeVisible()
    page.once('dialog', (dialog) => dialog.accept())
    await page.getByRole('button', { name: 'Unfollow' }).click()
    await expect(page.getByRole('button', { name: 'Follow this case' })).toBeVisible()
  })

  test('error: guest follow is sent to sign in', async ({ page }) => {
    await page.goto('/cases/sven-svensson')
    await page.getByRole('button', { name: 'Follow this case' }).click()
    await expect(page).toHaveURL(/\/users\/sign_in/)
  })

  test('error: follow on an unknown case is not found', async ({ page }) => {
    await login(page)
    // The token is absent when the server runs with forgery protection off.
    const token = await page.evaluate(() => document.querySelector('meta[name="csrf-token"]')?.content)
    const response = await page.request.post('/cases/999999/follows', {
      form: { authenticity_token: token || '' },
      maxRedirects: 0
    })
    expect(response.status()).toBe(404)
  })
})
