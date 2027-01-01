import chromium from '@sparticuz/chromium';
import { chromium as pw } from 'playwright-core';

const url = 'http://127.0.0.1:9393/cases?x=1';
const browser = await pw.launch({ executablePath: await chromium.executablePath(), args: chromium.args, headless: true });
const note = async (page, res, label) => {
  const status = res.status();
  const auth = res.headers()['www-authenticate'] || '(none)';
  const cc = res.headers()['cache-control'] || '(none)';
  await page.evaluate(([label, status, auth, cc]) => {
    const d = document.createElement('div');
    d.style.cssText = 'position:fixed;bottom:0;left:0;right:0;padding:10px 16px;background:#222;color:#fff;font:13px monospace';
    d.textContent = `${label} | HTTP ${status} | WWW-Authenticate: ${auth} | Cache-Control: ${cc}`;
    document.body.appendChild(d);
  }, [label, status, auth, cc]);
};
// 1. No credentials: the browser gets the Basic challenge (a real browser shows its sign-in dialog here).
let ctx = await browser.newContext({ viewport: { width: 900, height: 420 }, extraHTTPHeaders: { 'X-Forwarded-Proto': 'https' } });
let page = await ctx.newPage();
let res = await page.goto(url);
await note(page, res, 'Annotation: no login sent');
await page.screenshot({ path: '/tmp/vp/shots/1-no-login.png' });
await ctx.close();
// 2. Right credentials.
ctx = await browser.newContext({ viewport: { width: 900, height: 420 }, extraHTTPHeaders: { 'X-Forwarded-Proto': 'https' }, httpCredentials: { username: 'demo', password: 'not-a-real-password' } });
page = await ctx.newPage();
res = await page.goto(url);
await note(page, res, 'Annotation: made-up login sent');
await page.screenshot({ path: '/tmp/vp/shots/2-signed-in.png' });
await browser.close();
console.log('done');
