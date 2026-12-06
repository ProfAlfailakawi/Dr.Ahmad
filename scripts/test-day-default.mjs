#!/usr/bin/env node
/**
 * قاعدة السمة (تحديث 2026-12-05 بطلب المالك): بلا اختيار صريح يتبع الموقع مظهر الجهاز،
 * والاختيار الصريح بالزر يغلبه. boot.js وحده يقرأ مظهر الجهاز؛ لا media بتفضيل الألوان في CSS.
 * (السلوك الحيّ يُفحص في المتصفح: scripts/test-day-default-browser.mjs، اختياري.)
 */
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const read = (file) => readFileSync(resolve(ROOT, file), 'utf8')
let checks = 0
const ok = (cond, msg) => { assert.ok(cond, msg); checks += 1 }
const code = (text) => text.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '')

const boot = read('public/boot.js')
const html = read('index.html')
const extras = read('src/components/extras.tsx')
const reader = read('src/components/ArticleReader.tsx')
const pref = read('src/lib/theme-pref.ts')
const tabs = read('src/components/BottomTabs.tsx')
const toggle = extras.slice(extras.indexOf('export function ThemeToggle'), extras.indexOf('export function ThemeToggle') + 5200)

/* boot.js: مظهر الجهاز ما لم يوجد اختيار صريح */
ok(/if \(choice\) return choice === 'dark'/.test(boot), 'boot.js: الاختيار الصريح يغلب مظهر الجهاز')
ok(/readThemeChoice\(\)/.test(code(boot)) && /prefers-color-scheme: dark/.test(code(boot)), 'boot.js وحده يتبع مظهر الجهاز، والاختيار الصريح يغلبه')
ok(!/localStorage\.setItem\(THEME_LEGACY_KEY, dark/.test(boot), 'boot.js لا يكتب سمة الجهاز في المفتاح القديم')
ok(!/system-changed/.test(boot), 'لا متابعة حيّة لتغيّر الجهاز')

/* index.html: بلا صور إقلاع «داكنة» تُختار بتفضيل الجهاز، ولا meta لونٍ داكن */
ok(!/prefers-color-scheme/.test(html), 'index.html بلا media بتفضيل الألوان (صور إقلاع iOS نهارية فقط)')
ok(/<meta name="theme-color" content="#FCFCFA"/.test(html), 'theme-color الأصل نهاريّ')

/* المبدّل والقارئ */
ok(toggle.includes("document.documentElement.classList.contains('dark')") && !toggle.includes("localStorage.getItem('theme-choice')"), 'المبدّل يقرأ السمة الفعلية من <html> (boot.js طبّق الاختيار قبل الرسم)')
ok(!/useEffect\(\(\) => \{[\s\S]{0,900}?classList\.toggle\('dark'/.test(toggle.slice(0, toggle.indexOf('const toggle'))), 'التركيب لا يكتب صنف dark على <html> (فلا يهزم الورقي)؛ النقر فقط')
ok(!toggle.includes("localStorage.getItem('theme')"), 'المبدّل لا يقرأ المفتاح القديم')
ok(toggle.includes('storeThemePref(next)') && /removeItem\('theme-choice'\)/.test(pref) && /setItem\('theme-choice', pref\)/.test(pref), 'الاختيار يُحفظ: نهاري أو ليلي صريح، و«تلقائي» يمحو المفتاح فيعود الموقع لمظهر الجهاز')
ok(["'auto'", "'light'", "'dark'", "'تلقائي'", "'نهاري'", "'ليلي'", "'المظهر'"].every((t) => extras.includes(t)) && toggle.includes('role="radiogroup"') && toggle.includes('aria-checked={active}'), '«المظهر» ثلاثة خيارات: تلقائي ونهاري وليلي، والمختار معلَن لقارئ الشاشة')
ok(/return 'auto'/.test(pref), 'الأصل «تلقائي» حين لا اختيار محفوظ')
ok(/themePref,\s*\n\s*search: !en/.test(read('src/native/navDestinations.ts')) && /nativeNavFor\(pathname, themePref\)/.test(tabs) && /THEME_PREF_EVENT/.test(tabs), 'التفضيل يُعلن للغلاف الأصلي themePref (auto|light|dark)')
ok(!reader.includes("localStorage.getItem('theme')") && !reader.includes("localStorage.setItem('theme'"), 'القارئ لا يقرأ ولا يكتب مفتاح السمة')
ok(!/classList\.toggle\('dark'/.test(code(reader)), 'القارئ لا يبدّل dark')
ok(reader.includes("theme: stored.theme === 'paper' ? 'paper' : siteTheme"), 'تفضيل القارئ المحفوظ (dark/light) لا يفرض ليلاً؛ الورقي وحده')

/* لا مصدر آخر للّيل بتفضيل الجهاز في المصدر كله */
const walk = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((e) => e.isDirectory() ? walk(join(dir, e.name)) : /\.(css|ts|tsx|js|mjs|html)$/.test(e.name) ? [join(dir, e.name)] : [])
const offenders = [...walk(resolve(ROOT, 'src')), resolve(ROOT, 'public/boot.css')].filter((f) => /prefers-color-scheme\s*:\s*dark|matchMedia\(['"`]\(prefers-color-scheme/.test(readFileSync(f, 'utf8')))
ok(offenders.length === 0, `لا media بتفضيل الألوان في CSS/الشيفرة: ${offenders.join(', ')}`)

console.log(`✓ السمة تتبع الجهاز والاختيار الصريح يغلب: ${checks} فحصاً`)
