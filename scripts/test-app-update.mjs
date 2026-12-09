/*
 * التحديث الذاتي الصامت (src/lib/app-update.ts): يعمل في الإنتاج، ولا يعيد تحميل صفحةٍ يقرؤها
 * الزائر، ويطبّق الإصدار الأحدث عند التنقّل التالي، ولا يرجع إلى إصدارٍ أقدم، ولا يدور في حلقة.
 *
 * الملف يُشغَّل كما هو بعد نزع الأنواع (node:module stripTypeScriptTypes) داخل vm بمتصفّحٍ مُحاكى.
 */
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import vm from 'node:vm'

const tsSource = readFileSync(new URL('../src/lib/app-update.ts', import.meta.url), 'utf8')

// Vite يستبدل الصيغة الحرفية وحدها؛ الصيغة القديمة (env?.PROD عبر نوعٍ محلّي) بقيت في الحزمة فعطّلت كل شيء.
assert.match(tsSource, /return import\.meta\.env\.PROD === true;/)
const codeOnly = tsSource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/.*$/gm, '$1')
assert.doesNotMatch(codeOnly, /env\?\.PROD/)
// المرجع ملف الاستضافة الذي يكتبه البناء نفسه، لا /api/version (خادمٌ يُنشر بلا dist فيجيب «dev»).
assert.match(tsSource, /const VERSION_URL = '\/build-id\.json';/)
assert.match(readFileSync(new URL('./build-stamp.mjs', import.meta.url), 'utf8'), /join\(dist, 'build-id\.json'\)/)

const runnable = stripTypeScriptTypes(tsSource, { mode: 'strip' })
  .replace(/import\.meta\.env\.PROD/g, '__PROD__')
  .replace(/^export default installAppUpdate;\s*$/m, '')
  .replace(/^export (?=(?:const|function|async function) )/gm, '')
  + '\nglobalThis.__api = { installAppUpdate, isNewerBuild, BUILD_ID };\n'

const ORIGIN = 'https://dr-alfailakawi.com'
const T0 = 1796800000000
const id = (ms, sha) => `${ms.toString(36)}-${sha}`
const CURRENT = id(T0, 'a09e7afa')
const NEWER = id(T0 + 3_600_000, 'b1234567')
const OLDER = id(T0 - 3_600_000, 'c7654321')

function page({ prod = true, crawler = false, server = CURRENT, local = {}, online = true, path = '/articles/x', media = [] } = {}) {
  const clock = { now: T0 + 86_400_000 }
  const localStore = { ...local }
  const sessionStore = {}
  const timeouts = [], intervals = [], listeners = {}, docListeners = {}
  const assigned = [], pushed = [], fetched = []
  let reloads = 0
  const storage = (store) => ({
    getItem: (key) => (key in store ? store[key] : null),
    setItem: (key, value) => { store[key] = String(value) },
    removeItem: (key) => { delete store[key] },
  })
  const nativePush = function (data, unused, url) { pushed.push(String(url)) }
  const history = { pushState: nativePush }
  const location = {
    href: ORIGIN + path, origin: ORIGIN, pathname: path, search: '',
    assign: (url) => { assigned.push(url) },
    reload: () => { reloads++ },
  }
  const window = {
    localStorage: storage(localStore),
    sessionStorage: storage(sessionStore),
    location, history,
    addEventListener: (type, fn) => { (listeners[type] ||= []).push(fn) },
    setTimeout: (fn, ms) => { timeouts.push({ fn, ms }); return timeouts.length },
    setInterval: (fn, ms) => { intervals.push({ fn, ms }); return intervals.length },
  }
  const document = {
    hidden: false,
    documentElement: { classList: { contains: (name) => crawler && name === 'is-crawler' }, getAttribute: () => null },
    body: { getAttribute: () => null },
    querySelectorAll: (selector) => (/audio|video/.test(selector) ? media : []),
    addEventListener: (type, fn) => { (docListeners[type] ||= []).push(fn) },
  }
  const state = { server }
  const fetch = async (url, init) => {
    fetched.push({ url, cache: init && init.cache })
    if (state.server == null) throw new TypeError('Failed to fetch') // الشبكة مقطوعة
    return { ok: true, json: async () => ({ build: state.server }) }
  }
  const context = {
    window, document, navigator: { onLine: online }, fetch, URL, console,
    Date: { now: () => clock.now }, __PROD__: prod, __BUILD_ID__: CURRENT,
  }
  vm.runInNewContext(runnable, context)
  const api = context.__api
  const flush = async () => { for (let i = 0; i < 6; i++) await new Promise((resolve) => setImmediate(resolve)) }
  return {
    api, window, clock, state, localStore, sessionStore, assigned, pushed, fetched, timeouts, intervals, listeners,
    nativePush,
    reloads: () => reloads,
    install: () => api.installAppUpdate({ chunkRecovery: false }),
    /** الفحص الأول بعد الإقلاع بخمس ثوانٍ (والدوري كل دقيقتين يسلك المسار نفسه). */
    async check() {
      const first = timeouts.find((t) => t.ms === 5000)
      assert.ok(first, 'the 5 s check is scheduled')
      first.fn()
      await flush()
    },
    navigate: (url) => window.history.pushState(null, '', url),
    type: () => (listeners.input || []).forEach((fn) => fn({})),
    flush,
  }
}

/* البصمات: الأحدث وحده تحديث. */
{
  const { api } = page()
  assert.equal(api.BUILD_ID, CURRENT)
  assert.equal(api.isNewerBuild(NEWER, CURRENT), true)
  assert.equal(api.isNewerBuild(CURRENT, CURRENT), false)
  assert.equal(api.isNewerBuild(OLDER, CURRENT), false)
  assert.equal(api.isNewerBuild('dev', CURRENT), false)
  assert.equal(api.isNewerBuild(NEWER, 'dev'), false)
  assert.equal(api.isNewerBuild('', CURRENT), false)
}

/* خارج الإنتاج وللزواحف: لا منارة ولا ترقية. */
for (const options of [{ prod: false }, { crawler: true }]) {
  const p = page(options)
  p.install()
  assert.equal(p.timeouts.length + p.intervals.length, 0, JSON.stringify(options))
  assert.equal(p.window.history.pushState, p.nativePush, JSON.stringify(options))
  assert.equal(p.fetched.length, 0)
}

/* الإصدار نفسه: تنقّلٌ عادي داخل التطبيق. */
{
  const p = page()
  p.install()
  assert.deepEqual(p.intervals.map((t) => t.ms), [120000])
  assert.equal(p.window.__APP_BUILD_ID__, CURRENT) // boot.js: التطبيق يعمل، لا إعادة عند تبدّل العامل
  await p.check()
  assert.deepEqual(p.fetched, [{ url: '/build-id.json', cache: 'no-store' }])
  p.navigate('/cv')
  assert.deepEqual(p.pushed, ['/cv'])
  assert.deepEqual(p.assigned, [])
  assert.equal(p.reloads(), 0)
}

/* إصدارٌ أحدث: لا إعادة تحميل فوق القراءة؛ التنقّل التالي تحميلٌ كامل هادئ. */
{
  const p = page({ server: NEWER })
  p.install()
  await p.check()
  assert.equal(p.reloads(), 0)
  assert.deepEqual(p.assigned, [])
  p.navigate('#notes') // قفزة داخل الصفحة نفسها
  assert.deepEqual(p.pushed, ['#notes'])
  assert.deepEqual(p.assigned, [])
  p.navigate('/cv')
  assert.deepEqual(p.assigned, [`${ORIGIN}/cv`])
  assert.deepEqual(p.pushed, ['#notes'])
  assert.equal(p.localStore['app-update:target-build'], NEWER)
  assert.ok(p.sessionStore['app-update:quiet'], 'boot.js skips the opening on this load')
}

/* كتابة جارية: التنقّل يبقى عادياً، فلا يضيع إدخال. */
{
  const p = page({ server: NEWER })
  p.install()
  await p.check()
  p.type()
  p.navigate('/contact')
  assert.deepEqual(p.pushed, ['/contact'])
  assert.deepEqual(p.assigned, [])
}

/* إصدارٌ أقدم (نسخة مخزّنة قديمة) أو غير متصل: لا ترقية. */
for (const options of [{ server: OLDER }, { server: NEWER, online: false }]) {
  const p = page(options)
  p.install()
  await p.check()
  p.navigate('/cv')
  assert.deepEqual(p.pushed, ['/cv'], JSON.stringify(options))
  assert.deepEqual(p.assigned, [])
  assert.equal(p.reloads(), 0)
}

/* بعد الترقية: وصلنا (أو تجاوزنا) ← تُمسح العلامات وتعمل المنارة. */
for (const target of [CURRENT, OLDER]) {
  const p = page({ local: { 'app-update:target-build': target, 'app-update:hard-refreshed': '1' } })
  p.install()
  assert.equal(p.localStore['app-update:target-build'], undefined)
  assert.equal(p.localStore['app-update:hard-refreshed'], undefined)
  assert.equal(p.reloads(), 0)
  assert.equal(p.intervals.length, 1)
}

/* وصلت الصفحة على القديم والاستضافة تؤكّد الأحدث (بعنوانٍ لا تحمله ذاكرة): hard refresh واحد هادئ. */
{
  const p = page({ server: NEWER, local: { 'app-update:target-build': NEWER } })
  p.install()
  p.navigate('/cv') // أثناء التأكيد: تنقّلٌ عادي، لا ترقية فوق التصعيد
  assert.deepEqual(p.assigned, [])
  await p.flush()
  assert.deepEqual(p.fetched.map((f) => f.url), [`/build-id.json?t=${p.clock.now}`])
  assert.equal(p.reloads(), 1)
  assert.equal(p.localStore['app-update:hard-refreshed'], '1')
  assert.ok(p.sessionStore['app-update:quiet'])
}

/* لم تؤكّد الاستضافة إصداراً أحدث (تراجعٌ في النشر، أو الشبكة مقطوعة): لا مسح ولا إعادة تحميل،
   تُمسح العلامات، وتعمل المنارة بعدها كالمعتاد. */
for (const server of [CURRENT, OLDER, null]) {
  const p = page({ server, local: { 'app-update:target-build': NEWER } })
  p.install()
  await p.flush()
  assert.equal(p.reloads(), 0, String(server))
  assert.equal(p.localStore['app-update:target-build'], undefined)
  assert.equal(p.localStore['app-update:hard-refreshed'], undefined)
  p.state.server = NEWER
  await p.check()
  p.navigate('/cv')
  assert.deepEqual(p.assigned, [`${ORIGIN}/cv`])
}

/* وبقيت على القديم بعده: لا حلقة — يُترك هذا الإصدار ساعة ثم يُحاوَل مرة. */
{
  const p = page({ server: NEWER, local: { 'app-update:target-build': NEWER, 'app-update:hard-refreshed': '1' } })
  p.install()
  await p.flush()
  assert.equal(p.reloads(), 0)
  assert.equal(p.localStore['app-update:target-build'], undefined)
  assert.equal(p.localStore['app-update:gave-up'], `${NEWER}|${p.clock.now}`)
  await p.check()
  p.navigate('/cv')
  assert.deepEqual(p.pushed, ['/cv'])
  assert.deepEqual(p.assigned, [])
  p.clock.now += 61 * 60_000
  await p.intervals[0].fn()
  await p.flush()
  p.navigate('/research')
  assert.deepEqual(p.assigned, [`${ORIGIN}/research`])
}

/* صوتٌ يعمل (المشغّل الدائم) أو متوقّفٌ في منتصفه: لا تحميل كامل يقطعه. مشغّلٌ لم يبدأ أو انتهى: لا يمنع. */
for (const [media, upgrades] of [
  [{ paused: false, ended: false, currentSrc: 'https://x/a.mp3', currentTime: 3 }, false],
  [{ paused: true, ended: false, currentSrc: 'https://x/a.mp3', currentTime: 42 }, false],
  [{ paused: true, ended: false, currentSrc: 'https://x/a.mp3', currentTime: 0 }, true],
  [{ paused: true, ended: false, currentSrc: '', currentTime: 0 }, true],
  [{ paused: true, ended: true, currentSrc: 'https://x/a.mp3', currentTime: 90 }, true],
]) {
  const p = page({ server: NEWER, media: [media] })
  p.install()
  await p.check()
  p.navigate('/cv')
  assert.deepEqual(p.assigned, upgrades ? [`${ORIGIN}/cv`] : [], JSON.stringify(media))
  assert.deepEqual(p.pushed, upgrades ? [] : ['/cv'])
}

/* أُلغي الانتقال (نافذة «مغادرة الصفحة؟») أو نُقر رابطٌ آخر قبل اكتماله: التنقّل التالي محاولةٌ جديدة. */
{
  const p = page({ server: NEWER })
  p.install()
  await p.check()
  p.navigate('/cv')
  p.navigate('/research')
  assert.deepEqual(p.assigned, [`${ORIGIN}/cv`, `${ORIGIN}/research`])
  assert.deepEqual(p.pushed, [])
}

console.log('✓ Silent update: live in production, never reloads a page being read, upgrades on the next navigation, spares playing audio, hard refresh only when the host confirms, never downgrades, no reload loop, skips crawlers')
