// Tests must not depend on outside servers. Every page loads a text editor from
// cdn.ckeditor.com and a Google tag, so answer both locally. The editor comes from
// the copy npm installs, pinned to the version the app asks for.
const fs = require('node:fs')
const path = require('node:path')
const base = require('@playwright/test')

const EDITOR_DIR = path.dirname(require.resolve('ckeditor/package.json'))
const EDITOR_URL = /^https?:\/\/cdn\.ckeditor\.com\/4\.6\.1\/standard\/([^?#]+)/
const ANALYTICS_URL = /^https:\/\/www\.googletagmanager\.com\//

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
    await use(context)
  }
})

module.exports = { test, expect: base.expect }
