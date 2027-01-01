// Tests must not depend on outside servers. Every page loads a Google tag, profile
// pictures come from gravatar.com and maps ask OpenStreetMap, so answer the first
// two locally and block the third.
const base = require('@playwright/test')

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
    await context.route(ANALYTICS_URL, (route) => route.fulfill({ body: '' }))
    await context.route(AVATAR_URL, (route) =>
      route.fulfill({ contentType: 'image/png', body: AVATAR_PLACEHOLDER })
    )
    await context.route(isOpenStreetMapHost, (route) => route.abort())
    await use(context)
  }
})

module.exports = { test, expect: base.expect }
