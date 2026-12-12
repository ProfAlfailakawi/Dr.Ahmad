#!/usr/bin/env node
/**
 * رسائل بطاقة الاستماع (المقال المسموع والإذاعة) من الصفحة إلى تطبيقي آبل: منطقٌ خالص.
 * ما يصل إلى التطبيق عنوانٌ عام ورقمان وعلاماتٌ قليلة، والأوامر الراجعة كلماتٌ ثابتة.
 */
import assert from 'node:assert/strict'
import {
  articleIdFromPath, isArticleTrack, articleMessage, radioMessage, endMessage, closeMessage,
  registerNativeAudioCommands, runNativeAudioCommand, nativeAudioAvailable, postNativeAudio,
} from '../src/lib/native-audio-card.ts'

let checks = 0
const eq = (a, b, m) => { assert.deepEqual(a, b, m); checks += 1 }

eq(articleIdFromPath('/articles/my-slug'), 'my-slug')
eq(articleIdFromPath('/articles/%D9%85%D9%82%D8%A7%D9%84'), '%D9%85%D9%82%D8%A7%D9%84')
eq(articleIdFromPath('/listen'), '', 'ليس مقالاً')
eq(articleIdFromPath('/articles/a b'), '', 'مسافة في المعرّف مرفوضة')
eq(articleIdFromPath('/articles/' + 'x'.repeat(161)), '', 'معرّفٌ أطول من الحدّ')
eq(isArticleTrack({ path: '/articles/a', label: 'قراءة المقال' }), true)
eq(isArticleTrack({ path: '/articles/a', label: 'حلقة' }), false, 'مسارٌ من المجلس')
eq(isArticleTrack(null), false)

const track = { path: '/articles/a', title: '  عنوان   المقال ' }
eq(articleMessage(track, { current: 12.34, duration: 600, playing: true, loading: false }),
  { v: 1, source: 'article', op: 'state', id: 'a', title: 'عنوان المقال', duration: 600, position: 12.3, playing: true, loading: false, rate: 1 })
eq(articleMessage(track, { current: 0, duration: 0, playing: true, loading: true }), null, 'لا مدّة بعد: لا بطاقة')
eq(articleMessage(track, { current: 0, duration: 7 * 3600, playing: true, loading: false }), null, 'أطول من ست ساعات')
eq(articleMessage({ path: '/x', title: 't' }, { current: 0, duration: 60, playing: true, loading: false }), null)
eq(articleMessage(track, { current: 900, duration: 600, playing: false, loading: false }).position, 600, 'الموضع لا يتجاوز المدّة')

const r = radioMessage({ title: 'حلقة', duration: 900, into: 100, playing: true, kuwaiti: true }, { title: 'التالية', inSeconds: 800 })
eq(r.id, 'radio'); eq(r.nextTitle, 'التالية'); eq(r.nextInSeconds, 800); eq(r.kuwaiti, true)
eq(radioMessage({ title: 'حلقة', duration: 900, into: 100, playing: true, kuwaiti: false }, { title: 'التالية', inSeconds: -1 }).nextTitle, undefined, 'وقتٌ سالب يُسقط التالية')
eq(radioMessage({ title: '', duration: 900, into: 0, playing: true, kuwaiti: false }), null)
eq(endMessage('radio', 'radio'), { v: 1, source: 'radio', op: 'end', id: 'radio' })
eq(closeMessage('article', 'a').op, 'close')

// لا شيء في الرسالة غير المفاتيح المسموحة
const allowed = new Set(['v', 'source', 'op', 'id', 'title', 'duration', 'position', 'playing', 'loading', 'kuwaiti', 'rate', 'nextTitle', 'nextInSeconds'])
for (const m of [articleMessage(track, { current: 1, duration: 60, playing: true, loading: false }), r]) {
  for (const k of Object.keys(m)) assert.ok(allowed.has(k), `مفتاحٌ غير مسموح: ${k}`)
  checks += 1
}

// الأوامر
globalThis.window = {}
const calls = []
const off = registerNativeAudioCommands('article', { toggle: () => calls.push('a-toggle'), back: () => calls.push('a-back') })
const offRadio = registerNativeAudioCommands('radio', { toggle: () => calls.push('r-toggle') })
eq(typeof window.__nativeAudio.command, 'function')
window.__nativeAudio.command('toggle', 'article'); window.__nativeAudio.command('toggle', 'radio'); window.__nativeAudio.command('back', 'article')
eq(calls, ['a-toggle', 'r-toggle', 'a-back'], 'كل أمرٍ إلى مصدره')
eq(runNativeAudioCommand('forward', 'radio'), false, 'إذاعةٌ بلا تقدّم')
eq(runNativeAudioCommand('eval(1)', 'article'), false, 'كلمةٌ غير معروفة تُرفض')
off(); offRadio()
eq(runNativeAudioCommand('toggle', 'article'), false, 'بعد الإلغاء لا شيء')

// في المتصفح العادي: لا معالج ولا خطأ
eq(nativeAudioAvailable(), false)
postNativeAudio(articleMessage(track, { current: 1, duration: 60, playing: true, loading: false }))
let posted = null
globalThis.window = { webkit: { messageHandlers: { nativeAudio: { postMessage: (m) => { posted = m } } } } }
eq(nativeAudioAvailable(), true)
postNativeAudio(endMessage('article', 'a'))
eq(posted.op, 'end')

// سرعة التشغيل
eq(articleMessage(track, { current: 1, duration: 60, playing: true, loading: false, rate: 1.5 }).rate, 1.5, 'السرعة تُرسل')
eq(articleMessage(track, { current: 1, duration: 60, playing: true, loading: false }).rate, 1, 'الافتراضي 1')
eq(articleMessage(track, { current: 1, duration: 60, playing: true, loading: false, rate: 9 }).rate, 1, 'سرعة خارج 0.5–3 تُعدّ 1')
eq(articleMessage(track, { current: 1, duration: 60, playing: true, loading: false, rate: NaN }).rate, 1)

console.log(`native audio card: ${checks} checks passed`)
