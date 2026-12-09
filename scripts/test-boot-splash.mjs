import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'

const source = readFileSync(new URL('../public/boot.js', import.meta.url), 'utf8')
const PERSON_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1'
function boot({ type = 'navigate', last = 0, blocked = false, reduced = false, ua = PERSON_UA } = {}) {
  let now = 100000, removed = false, ready = false, observer
  const tasks = [], events = {}, classes = new Set(), splashClasses = new Set()
  const storage = { getItem: key => { if (blocked) throw Error('blocked'); return key === 'boot:splash-at' ? String(last) : null }, setItem: () => { if (blocked) throw Error('blocked') } }
  const splash = { classList: { add: value => splashClasses.add(value) }, remove: () => { removed = true } }
  const html = { classList: { add: value => classes.add(value), toggle() {}, remove: value => classes.delete(value) }, hasAttribute: () => ready, setAttribute() {} }
  const document = { documentElement: html, querySelector: () => null, getElementById: id => id === 'boot-splash' && !removed ? splash : null, addEventListener: (event, callback) => { events[event] = callback } }
  const window = { location: { hostname: 'example.com' }, matchMedia: () => ({ matches: reduced }), setTimeout: (callback, delay) => tasks.push({ callback, at: now + delay }) }
  vm.runInNewContext(source, { window, document, navigator: { userAgent: ua }, localStorage: storage, sessionStorage: storage, performance: { getEntriesByType: () => [{ type }] }, Date: { now: () => now }, MutationObserver: class { constructor(cb) { observer = cb } observe() {} disconnect() {} } })
  return { classes, splashClasses, removed: () => removed, ready: () => { ready = true; observer() }, parsed: () => events.DOMContentLoaded(), advance(ms) { const target = now + ms; while (true) { tasks.sort((a, b) => a.at - b.at); if (!tasks.length || tasks[0].at > target) break; const task = tasks.shift(); now = task.at; task.callback() } now = target } }
}
for (const reduced of [false, true]) {
  const page = boot({ reduced })
  page.advance(2000) // head assets must not consume the visible hold
  page.ready()
  page.parsed()
  page.advance((reduced ? 1000 : 1800) - 1)
  assert.equal(page.splashClasses.has('is-leaving'), false)
  page.advance(1)
  assert.equal(page.splashClasses.has('is-leaving'), true)
  page.ready() // duplicate ready notifications must be harmless
  page.advance(360)
  assert.equal(page.removed(), true)
}
const reload = boot({ type: 'reload', last: 99000 })
assert.equal(reload.classes.has('skip-boot-splash'), true)
reload.parsed()
assert.equal(reload.removed(), true)
assert.equal(boot({ type: 'navigate', last: 99000 }).classes.has('skip-boot-splash'), false)
assert.equal(boot({ type: 'reload', last: 80000 }).classes.has('skip-boot-splash'), false)
const privatePage = boot({ blocked: true })
privatePage.parsed(); privatePage.ready(); privatePage.advance(2160)
assert.equal(privatePage.removed(), true)
const failed = boot()
failed.parsed(); failed.advance(12000)
assert.equal(failed.removed(), true)
// Boot timeout: the splash leaves and the static page appears at the same moment — no blank gap.
const stalled = boot()
stalled.parsed(); stalled.advance(12000 - 1)
assert.equal(stalled.classes.has('js'), true)
assert.equal(stalled.removed(), false)
stalled.advance(1)
assert.equal(stalled.classes.has('js'), false)
assert.equal(stalled.removed(), true)

// Search and ads crawlers (AdSense review included) get the static text from the first paint, no splash.
for (const ua of [
  'Mediapartners-Google',
  'Mozilla/5.0 (compatible; Mediapartners-Google/2.1; +http://www.google.com/bot.html)',
  'Mozilla/5.0 (Linux; Android 6.0.1; Nexus 5X Build/MMB29P) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Mobile Safari/537.36 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)',
  'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Mobile Safari/537.36 (compatible; AdsBot-Google-Mobile; +http://www.google.com/mobile/adsbot.html)',
  'Mozilla/5.0 (compatible; Google-InspectionTool/1.0;)',
  'Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)',
]) {
  const bot = boot({ ua })
  assert.equal(bot.classes.has('is-crawler'), true, ua)
  assert.equal(bot.classes.has('skip-boot-splash'), true, ua)
  bot.parsed()
  assert.equal(bot.removed(), true, ua)
}
// People — Safari, Chrome, the iOS/Android app shells — keep the opening exactly as before.
for (const ua of [
  PERSON_UA,
  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148',
  'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/141.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
  '',
]) {
  const person = boot({ ua })
  assert.equal(person.classes.has('is-crawler'), false, ua)
  assert.equal(person.classes.has('skip-boot-splash'), false, ua)
  person.parsed()
  assert.equal(person.removed(), false, ua)
}
const css = readFileSync(new URL('../public/boot.css', import.meta.url), 'utf8')
assert.match(css, /html\.js\.is-crawler:not\(\[data-app-ready\]\) #seo-fallback \{ display: block !important; \}/)
assert.match(css, /html\[data-app-ready\] #seo-fallback \{ display: none !important; \}/)
console.log('✓ Single boot splash: visible hold, reduced motion, reload, blocked storage, timeout without a blank gap, and crawlers see the text')
