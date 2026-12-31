// Tests must not depend on outside servers. Every page loads a text editor from
// cdn.ckeditor.com and a Google tag, and profile pictures come from gravatar.com,
// so answer all three locally. The editor comes from the copy npm installs, pinned
// to the version the app asks for.
const fs = require('node:fs')
const path = require('node:path')
const base = require('@playwright/test')

const EDITOR_DIR = path.dirname(require.resolve('ckeditor/package.json'))
const EDITOR_URL = /^https?:\/\/cdn\.ckeditor\.com\/4\.6\.1\/standard\/([^?#]+)/
const ANALYTICS_URL = /^https:\/\/www\.googletagmanager\.com\//
const AVATAR_URL = /^https?:\/\/(?:[\w-]+\.)*gravatar\.com\//
function isOpenStreetMapHost(url) {
  try {
    const { hostname } = new URL(url)
    return hostname === 'openstreetmap.org' || hostname.endsWith('.openstreetmap.org')
  } catch {
    return false
  }
}
// A transparent 1x1 PNG that stands in for every profile picture.
const AVATAR_PLACEHOLDER = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  'base64'
)

const test = base.test.extend({
  context: async ({ context }, use) => {
    await context.route(EDITOR_URL, (route) => {
      const file = path.join(EDITOR_DIR, route.request().url().match(EDITOR_URL)[1])
      if (!file.startsWith(EDITOR_DIR + path.sep) || !fs.existsSync(file)) {
        return route.fulfill({ status: 404 })
      }
      return route.fulfill({ path: file })
    })
    await context.route(ANALYTICS_URL, (route) => route.fulfill({ body: '' }))
    await context.route(AVATAR_URL, (route) =>
      route.fulfill({ contentType: 'image/png', body: AVATAR_PLACEHOLDER })
    )
    await context.route(isOpenStreetMapHost, (route) => route.abort())
    await use(context)
  }
})

module.exports = { test, expect: base.expect }
