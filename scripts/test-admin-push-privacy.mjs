/*
 * خصوصية إشعارات المالك: الدفع (APNs/FCM/Web) كلمات فقط. تُغذّى رسالة وبريد بقيم حسّاسة
 * وتُلتقط حمولة APNs الفعلية عبر http2 مزيَّف، ويُتحقق أن لا أثر لها وأن tag/url/thread-id كما هي.
 */
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { generateKeyPairSync } from 'node:crypto'
import { EventEmitter } from 'node:events'
import { Readable } from 'node:stream'
import nodeHttp2 from 'node:http2'

const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' })
process.env.APNS_KEY_P8 = privateKey.export({ type: 'pkcs8', format: 'pem' })
process.env.APNS_KEY_ID = 'KEYID12345'
process.env.APNS_TEAM_ID = 'TEAMID1234'

const sent = []
nodeHttp2.connect = () => {
  const client = new EventEmitter(); client.close = () => {}
  client.request = () => {
    const req = new EventEmitter(); req.setEncoding = () => {}
    req.end = (payload) => { sent.push(JSON.parse(payload)); setImmediate(() => { req.emit('response', { ':status': 200 }); req.emit('end') }) }
    return req
  }
  return client
}

const { createAdminCommunications, SITE_MESSAGE_PUSH, NEW_SUBSCRIBER_PUSH } = await import('../src/server/admin-communications.mjs')
const docs = [{ id: 't1', data: () => ({ token: 'a'.repeat(64), platform: 'ios-native' }) }]
const store = { messages: [], subscribers: [] }
const getFirestore = async () => ({
  FieldValue: { serverTimestamp: () => 'ts' },
  db: { collection: (name) => ({
    limit: () => ({ get: async () => ({ docs }) }),
    doc: (id) => ({ id: id || 'msg-opaque-1', set: async (v) => { (store[name] ||= []).push(v) }, get: async () => ({ exists: false }), delete: async () => {} }),
  }) },
})
const handler = createAdminCommunications({ getFirestore, verifyAdminRequest: async () => ({}) })
const call = async (path, body) => {
  const req = Readable.from([Buffer.from(JSON.stringify(body))]); req.headers = {}; req.socket = { remoteAddress: '203.0.113.9' }
  const res = { writeHead() {}, end() {}, setHeader() {} }
  await handler(req, res, new URL(`https://x.test${path}`), 'POST')
  await new Promise((r) => setTimeout(r, 50))
}

const SECRET = { name: 'Mariam Al-Sensitive', topic: 'استشارة-سرية-٧٧', email: 'secret.person@example.org', message: 'نص الرسالة الخاص جداً جداً' }
await call('/api/contact', SECRET)
await call('/api/newsletter/subscribe', { email: SECRET.email })

assert.equal(sent.length, 2, 'two pushes expected')
const [msgPush, subPush] = sent
assert.equal(msgPush.aps.alert.title, 'رسالة جديدة في الموقع')
assert.equal(msgPush.aps.alert.body, 'افتح لوحة التحكم')
assert.equal(subPush.aps.alert.title, 'مشترك جديد في النشرة')
assert.equal(subPush.aps.alert.body, 'افتح لوحة التحكم')
for (const push of sent) {
  const raw = JSON.stringify(push)
  for (const needle of [SECRET.name, 'Sensitive', SECRET.topic, SECRET.email, 'secret.person', 'example.org', SECRET.message]) assert.ok(!raw.includes(needle), `leak: ${needle}`)
  assert.equal(push.aps['thread-id'], 'admin')
  assert.equal(push.aps.category, 'DRAHMAD_ALERT')
  assert.equal(push.url, '/admin?tab=inbox')
}
assert.match(msgPush.tag, /^site-message-.+/)
assert.match(subPush.tag, /^newsletter-subscriber-[0-9a-f]{32}$/)
// صندوق الإدارة يحتفظ بالتفاصيل الكاملة
assert.equal(store.messages[0].name, SECRET.name); assert.equal(store.messages[0].email, SECRET.email); assert.equal(store.messages[0].message, SECRET.message)
assert.deepEqual(SITE_MESSAGE_PUSH, { title: 'رسالة جديدة في الموقع', body: 'افتح لوحة التحكم' })
assert.deepEqual(NEW_SUBSCRIBER_PUSH, { title: 'مشترك جديد في النشرة', body: 'افتح لوحة التحكم' })

// الإشعار المحلي في اللوحة (Admin.tsx): بلا اسم/بريد، والـ service worker يعرض data.title/body كما وصلا.
const admin = readFileSync(new URL('../src/pages/Admin.tsx', import.meta.url), 'utf8')
const fn = (n) => admin.slice(admin.indexOf(`async function ${n}`), admin.indexOf('\n}\n', admin.indexOf(`async function ${n}`)))
for (const n of ['showIncomingMessageNotification', 'showNewSubscriberNotification']) {
  assert.doesNotMatch(fn(n), /message\.(name|topic|message|email)|subscriber\.email|\$\{.*email/, `${n} leaks`)
}
console.log('admin push privacy: ok')
