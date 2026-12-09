/*
 * تبدّل عامل الخدمة بعد النشر (public/boot.js): كانت كل صفحة مفتوحة تُعاد تلقائياً بعد ثوانٍ من فتحها
 * بعد كل نشر. الآن: التطبيق يعمل (كتب بصمته __APP_BUILD_ID__) ← لا إعادة؛ لم يبدأ ← إعادة واحدة للتعافي،
 * مؤجّلة فوق aria-busy، ومحروسة بختم العشر ثوانٍ.
 */
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'

const source = readFileSync(new URL('../public/boot.js', import.meta.url), 'utf8')

function page({ controller = true, app = '', busy = false, lastReload = 0 } = {}) {
  let now = 100000, reloads = 0
  const tasks = [], winEvents = {}, swEvents = {}, store = { 'sw-controller-reload-at': String(lastReload) }, registered = []
  const storage = { getItem: (k) => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v) }, removeItem: (k) => { delete store[k] } }
  const html = { classList: { add() {}, toggle() {}, remove() {} }, hasAttribute: () => false, setAttribute() {}, getAttribute: (n) => (n === 'aria-busy' && state.busy ? 'true' : null) }
  const state = { busy }
  const location = { hostname: 'dr-alfailakawi.com', protocol: 'https:', pathname: '/', search: '', hash: '', reload: () => { reloads++ }, replace() {} }
  const document = { documentElement: html, querySelector: () => null, getElementById: () => null, addEventListener() {} }
  const window = {
    location, matchMedia: () => ({ matches: false }),
    setTimeout: (fn, ms) => tasks.push({ fn, at: now + ms }),
    addEventListener: (type, fn) => { winEvents[type] = fn },
  }
  if (app) window.__APP_BUILD_ID__ = app
  const serviceWorker = {
    controller: controller ? {} : null,
    addEventListener: (type, fn) => { swEvents[type] = fn },
    register: (url, options) => { registered.push([url, options]); return Promise.resolve({ update: () => { registered.push(['update']); return Promise.resolve() } }) },
  }
  vm.runInNewContext(source, {
    window, document, location, localStorage: storage, sessionStorage: storage,
    navigator: { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1', serviceWorker },
    performance: { getEntriesByType: () => [{ type: 'navigate' }] }, Date: { now: () => now },
    MutationObserver: class { observe() {} disconnect() {} },
  })
  return {
    state, store, registered, swEvents,
    reloads: () => reloads,
    swap: () => swEvents.controllerchange && swEvents.controllerchange(),
    load: async () => { winEvents.load(); await new Promise((r) => setImmediate(r)) },
    advance(ms) { const target = now + ms; for (;;) { tasks.sort((a, b) => a.at - b.at); if (!tasks.length || tasks[0].at > target) break; const t = tasks.shift(); now = t.at; t.fn() } now = target },
  }
}

// التطبيق يعمل (أحدث إصدار أو أقدم): لا إعادة تحميل عند تبدّل العامل.
{
  const p = page({ app: 'mxg6gm6h-312f4658' })
  p.swap(); p.advance(30000)
  assert.equal(p.reloads(), 0)
}
// لم يبدأ التطبيق: إعادة واحدة للتعافي، ومختومة.
{
  const p = page()
  p.swap()
  assert.equal(p.reloads(), 1)
  assert.equal(p.store['sw-controller-reload-at'], '100000')
}
// ختم العشر ثوانٍ (ومنه وصول التحديث الصامت الهادئ): لا إعادة ثانية.
assert.equal((() => { const p = page({ lastReload: 95000 }); p.swap(); return p.reloads() })(), 0)
// عمل جارٍ (aria-busy): تؤجَّل حتى ينتهي.
{
  const p = page({ busy: true })
  p.swap(); p.advance(8000)
  assert.equal(p.reloads(), 0)
  p.state.busy = false; p.advance(4000)
  assert.equal(p.reloads(), 1)
}
// الزيارة الأولى (بلا عامل مسيطر): لا مستمع إعادة إطلاقاً.
assert.equal(page({ controller: false }).swEvents.controllerchange, undefined)
// التسجيل وفحص الإصدار عند كل فتح كما هما.
{
  const p = page({ app: 'x' })
  await p.load()
  assert.equal(JSON.stringify(p.registered), JSON.stringify([['/sw.js', { updateViaCache: 'none' }], ['update']]))
}
console.log('✓ Service-worker swap: no reload while the app runs; one guarded recovery reload when it never started')
