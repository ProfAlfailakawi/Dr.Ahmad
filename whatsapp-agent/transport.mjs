import { EventEmitter } from 'node:events'
import { redactError } from './config.mjs'

/* مفاتيح الجلسة ثنائية (Buffer/Uint8Array)، و`JSON.stringify` ينادي `toJSON` قبل
   المُبدِّل — فيصل الشكل {type:'Buffer',data} ولا يلتقطه `Buffer.isBuffer` أبداً.
   فكانت المفاتيح تُحفظ وتُقرأ كائناتٍ عادية، فينهار baileys على `routingInfo`
   (byteLength=undefined → NaN) عند أول إقلاع بعد أن يمنحه الخادم التوجيه.
   نلتقط الشكلين هنا، ونُحيي الجلسات القديمة كما هي بلا إعادة اقتران. */
const toBinary = (item) => {
  if (Buffer.isBuffer(item)) return item
  if (item instanceof Uint8Array) return Buffer.from(item)
  if (item && item.type === 'Buffer' && Array.isArray(item.data)) return Buffer.from(item.data)
  return null
}
const encode = (value) => JSON.stringify(value, (_key, item) => {
  const binary = toBinary(item)
  return binary ? { __buffer: binary.toString('base64') } : item
})
const decode = (value) => JSON.parse(value, (_key, item) => {
  if (item && typeof item === 'object' && typeof item.__buffer === 'string') return Buffer.from(item.__buffer, 'base64')
  const legacy = item && typeof item === 'object' && item.type === 'Buffer' && Array.isArray(item.data) ? Buffer.from(item.data) : null
  return legacy || item
})


/**
 * يبدّل Baileys أحياناً بين عنوان الهاتف وعنوان LID للشخص نفسه. لو حُفظت
 * جلسة الإيقاظ على أحدهما ووصلت الرسالة التالية بالآخر ظنّ البوت أنها محادثة
 * جديدة وصمت. نثبّت المحادثة الفردية على رقم الهاتف حين يرسله واتساب في
 * remoteJidAlt، مع إبقاء المجموعات والحالات والقنوات على عنوانها الأصلي.
 */
export function canonicalChatJid(message) {
  const primary = String(message?.key?.remoteJid || '')
  if (!primary.endsWith('@lid')) return primary
  const alternatives = [
    message?.key?.remoteJidAlt,
    message?.key?.senderPn,
    message?.key?.participantAlt,
  ].map((value) => String(value || '')).filter(Boolean)
  return alternatives.find((value) => /@(s\.whatsapp\.net|c\.us)$/i.test(value)) || primary
}

export function hasMediaPayload(message) {
  if (!message) return false
  const msg = message.message || message
  if (typeof msg !== 'object' || msg === null) return false
  const keys = Object.keys(msg).filter((k) => k !== 'messageContextInfo' && k !== 'senderKeyDistributionMessage')
  if (keys.length === 0) return false
  const nonTextKeys = keys.filter((k) => k !== 'conversation' && k !== 'extendedTextMessage')
  return nonTextKeys.length > 0
}


/**
 * عنوان الحساب المرتبط نفسه. «self@s.whatsapp.net» ليس عنوان واتساب حقيقياً؛
 * كان sendMessage يقبله شكلياً ثم لا تصل المعاينة إلى الهاتف. نأخذ PN الحقيقي
 * من بيانات الجلسة، ونطبّعه من لاحقة الجهاز، ثم نستخدم LID فقط كخيار احتياطي.
 */
export function resolveSelfJid({ socketUser = {}, credsMe = {}, normalizeJid } = {}) {
  const fallbackNormalize = (value) => {
    const raw = String(value || '').trim()
    const match = raw.match(/^([^@]+?)@(s\.whatsapp\.net|c\.us|lid)$/i)
    if (!match) return ''
    const local = match[1].replace(/:\d+$/, '')
    const server = match[2].toLowerCase() === 'c.us' ? 's.whatsapp.net' : match[2].toLowerCase()
    return local && local.toLowerCase() !== 'self' && server ? `${local}@${server}` : ''
  }
  const normalize = (value) => {
    try {
      const normalized = typeof normalizeJid === 'function' ? normalizeJid(String(value || '')) : ''
      return fallbackNormalize(normalized || value)
    } catch {
      return fallbackNormalize(value)
    }
  }
  const candidates = [credsMe?.id, socketUser?.id, credsMe?.lid, socketUser?.lid]
    .map(normalize)
    .filter(Boolean)
  return candidates.find((jid) => jid.endsWith('@s.whatsapp.net'))
    || candidates.find((jid) => jid.endsWith('@lid'))
    || ''
}

export class MockTransport extends EventEmitter {
  constructor() { super(); this.status = 'disconnected'; this.sent = []; this.qr = null; this.selfJid = '96500000000@s.whatsapp.net' }
  async connect() { this.status = 'connected'; this.emit('status', this.status); return { status: this.status } }
  async disconnect() { this.status = 'disconnected'; this.emit('status', this.status) }
  getConnectionStatus() { return this.status }
  async sendText(jid, text) { if (this.status !== 'connected') throw new Error('mock transport is disconnected'); this.sent.push({ jid, text }); return { id: `mock-${this.sent.length}` } }
  async sendMedia(jid, media) { this.sent.push({ jid, media }); return { id: `mock-media-${this.sent.length}` } }
  async sendSelf(text) { return this.sendText(this.selfJid, text) }
  async syncContacts() { return { count: 0 } }
  async discoverGroups() { return [{ jid: '120363000000000000@g.us', name: 'مجموعة اختبار محلية', memberCount: 3, membersReadable: false }] }
  async discoverBroadcastLists() { return { supported: false, reason: 'mock transport' } }
  async getBroadcastRecipients() { return [] }
  markManualTakeover() {}
  pauseChat() {}
  resumeChat() {}
  async logout() { await this.disconnect() }
}

/* رموز إغلاقٍ تعني أن واتساب فكّ ارتباط الجهاز: loggedOut وforbidden وmultideviceMismatch */
const UNLINKED_CODES = new Set([401, 403, 411])
const RESTART_REQUIRED_CODE = 515
const VERSION_TIMEOUT_MS = 8000
const VERSION_RETRY_MS = 30 * 60 * 1000
/* نوافذ رموز الربط قبل السكون: كل نافذة نحو دقيقتين ونصف (رمزٌ لستين ثانية ثم
   رموزٌ لعشرين). بعدها لا نولّد رموزاً لا يراها أحد؛ فتحُ اللوحة يوقظ نافذة جديدة. */
const LINK_WINDOWS = 3

/* baileysModule وrelinkDelayMs للاختبار وحده: مكتبةٌ وهمية ومهلةٌ قصيرة */
export async function createWhatsAppTransport({ db, onMessage, onContacts, onQr, onPairingCode, maxReconnects = 4, baileysModule = null, relinkDelayMs = 2000 } = {}) {
  let baileys = baileysModule
  if (!baileys) try { baileys = await import('@whiskeysockets/baileys') } catch (initialError) {
    /* شفاء ذاتي: استبدال مجلد المشروع بنسخة جديدة يمحو node_modules فيدخل
       البوت حلقة انهيار صامتة (هذا ما أوقفه فعلاً في ٢٠٢٦-٠٧-٢٢). نحاول
       تثبيت الاعتماديات مرة واحدة من قفل الحزم نفسه ثم نعيد الاستيراد. */
    try {
      const { execFileSync } = await import('node:child_process')
      const { fileURLToPath } = await import('node:url')
      const path = await import('node:path')
      const agentDir = path.dirname(fileURLToPath(import.meta.url))
      console.error('Baileys مفقود — أحاول إعادة تثبيت الاعتماديات ذاتياً (npm ci)…')
      execFileSync('npm', ['ci', '--no-audit', '--no-fund'], { cwd: agentDir, stdio: 'ignore', timeout: 240000 })
      baileys = await import('@whiskeysockets/baileys')
      console.error('نجح الشفاء الذاتي: الاعتماديات عادت والبوت يكمل إقلاعه.')
    } catch {
      throw new Error(`Baileys غير مثبت. نفّذ npm install داخل whatsapp-agent. (${redactError(initialError)})`)
    }
  }
  const makeWASocket = baileys.default || baileys.makeWASocket
  if (typeof makeWASocket !== 'function') throw new Error('إصدار Baileys لا يصدّر makeWASocket المتوقع.')
  const events = new EventEmitter()

  /* بصماتُ ما أرسله البوت للتوّ — تُغلق سباقاً بين حدث الوصول وكتابة السجل.
     خمسُ ثوانٍ تكفي: صدى الرسالة يعود في أقلّ من ثانيةٍ عادةً، وما جاوزها فهو
     كلامُ الدكتور فعلاً. والخريطة تُنظَّف بنفسها فلا تتضخّم. */
  const recentlySent = new Map()
  const ECHO_WINDOW_MS = 5000
  const justSentByBot = (text) => {
    const key = String(text || '').trim().slice(0, 120)
    if (!key) return false
    const at = recentlySent.get(key)
    const now = Date.now()
    for (const [k, t] of recentlySent) if (now - t > ECHO_WINDOW_MS) recentlySent.delete(k)
    return Boolean(at && now - at <= ECHO_WINDOW_MS)
  }
  let socket = null
  let status = 'disconnected'
  let reconnects = 0
  let stopping = false
  let qrcodeTerminal = null
  try { qrcodeTerminal = (await import('qrcode-terminal')).default || (await import('qrcode-terminal')) } catch { /* optional terminal renderer */ }

  /* حقبة الجلسة: بعد فكّ الارتباط يُهمَل ما يكتبه المقبس القديم متأخراً،
     كي لا تعود مفاتيح جلسةٍ ميتة إلى الجدول بعد مسحه. */
  let authEpoch = 0
  const makeKeys = (epoch) => ({
    get: async (type, ids) => {
      const result = {}
      for (const id of ids) {
        const value = db.loadAuth(`keys:${type}`, id)
        result[id] = value ? decode(value) : undefined
      }
      return result
    },
    set: async (data) => {
      if (epoch !== authEpoch) return
      for (const [type, values] of Object.entries(data)) for (const [id, value] of Object.entries(values)) {
        if (value == null) db.run('DELETE FROM whatsapp_auth WHERE kind=? AND name=?', `keys:${type}`, id)
        else db.saveAuth(`keys:${type}`, id, encode(value))
      }
    },
  })
  const authState = {
    creds: db.loadAuth('creds', 'main') ? decode(db.loadAuth('creds', 'main')) : baileys.initAuthCreds(),
    keys: makeKeys(authEpoch),
  }
  let restartRequiredAt = 0
  let linkWindowsLeft = LINK_WINDOWS
  let linkIdle = false

  /* رقم إصدار واتساب ويب: المضمَّن في المكتبة يشيخ فيرفضه الخادم. نجلب الأحدث
     مرة للعملية، ونعود بصمت إلى المضمَّن إن تعذّر الجلب. */
  let latestVersion = null
  let versionFailedAt = 0
  const resolveVersion = async () => {
    if (latestVersion) return latestVersion
    if (typeof baileys.fetchLatestBaileysVersion !== 'function' || Date.now() - versionFailedAt < VERSION_RETRY_MS) return null
    let timer
    try {
      const result = await Promise.race([
        baileys.fetchLatestBaileysVersion(),
        new Promise((resolve) => { timer = setTimeout(() => resolve(null), VERSION_TIMEOUT_MS) }),
      ])
      const version = result?.isLatest && !result.error ? result.version : null
      if (Array.isArray(version) && version.length === 3 && version.every(Number.isInteger)) return (latestVersion = version)
    } catch { /* نكمل بالإصدار المضمَّن */ } finally { clearTimeout(timer) }
    versionFailedAt = Date.now()
    return null
  }

  const setStatus = (next, extra = {}) => { status = next; db.setState({ status: next, ...extra }); events.emit('status', { status: next, ...extra }) }

  /* واتساب فكّ ارتباط الجهاز: كانت الجلسة الميتة تبقى فيُطرد بها كل إقلاعٍ
     بلا QR إلى الأبد. نمحوها ونبدأ اقتراناً جديداً بلا socket.logout(). */
  const relinkAfterLogout = (code, phoneNumber) => {
    authEpoch += 1
    db.deleteAuth()
    authState.creds = baileys.initAuthCreds()
    authState.keys = makeKeys(authEpoch)
    reconnects = 0
    linkWindowsLeft = LINK_WINDOWS
    linkIdle = false
    db.addAudit('whatsapp-logged-out', '', `code=${code}`)
    setStatus('pairing', { qr: null, pairing_code: null, last_error: 'واتساب فصل جهاز الوكيل، فمُسحت جلسته القديمة. امسح رمز QR الجديد لإعادة الربط.' })
    events.emit('logged-out', { code })
    setTimeout(() => { if (!stopping) void connect({ phoneNumber }) }, relinkDelayMs)
  }

  const connect = async ({ phoneNumber } = {}) => {
    stopping = false
    /* لا نمسح qr هنا: باييليز يُطلق connection.update مرّاتٍ متتابعة أثناء
       الاقتران، فكان كل تحديثٍ يمحو الرمز الذي حفظه سابقه — فيبقى الحقل فارغاً
       دائماً ولا تعرضه اللوحة أبداً. الرمز يُمحى عند الاتصال الناجح وحده. */
    setStatus(reconnects ? 'reconnecting' : 'pairing', { pairing_code: null })
    const version = await resolveVersion()
    if (stopping) return socket
    const epoch = authEpoch
    socket = makeWASocket({
      ...(version ? { version } : {}),
      /* كائن مستقل لكل مقبس، فلا يرى المقبس القديم مفاتيح الجلسة الجديدة */
      auth: { creds: authState.creds, keys: authState.keys },
      printQRInTerminal: false,
      browser: ['Dr Ahmad WhatsApp Agent', 'Chrome', '1.0.0'],
      syncFullHistory: false,
      markOnlineOnConnect: false,
      generateHighQualityLinkPreview: false,
    })
    socket.ev.on('creds.update', () => { if (epoch === authEpoch) db.saveAuth('creds', 'main', encode(authState.creds)) })
    /* دفتر الأسماء: واتساب لا يسلّم قوائم البث لجهازٍ مرتبط، لكنه يزامن
       جهات الاتصال بأسمائها — ومنها يبني الدكتور قوائمه في اللوحة. */
    const harvest = (contacts, origin) => {
      if (!Array.isArray(contacts) || !contacts.length) return
      try { onContacts?.(contacts, origin) } catch (error) { console.error('تعذّر استيعاب جهات الاتصال:', error?.message || error) }
    }
    socket.ev.on('contacts.upsert', (contacts) => harvest(contacts, 'upsert'))
    socket.ev.on('contacts.update', (contacts) => harvest(contacts, 'update'))
    socket.ev.on('messaging-history.set', ({ contacts }) => harvest(contacts, 'history'))
    socket.ev.on('messages.upsert', ({ messages }) => {
      for (const message of messages || []) {
        const jid = canonicalChatJid(message)
        const messageId = message?.key?.id
        const fromMe = Boolean(message?.key?.fromMe)
        const text = message?.message?.conversation || message?.message?.extendedTextMessage?.text || message?.message?.imageMessage?.caption || ''
        const hasMedia = Boolean(message?.message?.imageMessage || message?.message?.audioMessage || message?.message?.videoMessage || message?.message?.documentMessage || message?.message?.stickerMessage)
        if (!jid || !messageId) continue
        if (fromMe) {
          /* لا يُسكت البوتَ إلا نصٌّ حقيقيّ كتبه الدكتور بيده. كان كلُّ حدثٍ
             fromMe يُسكته — بما فيه إيصالاتُ القراءة وتحديثاتُ الحالة ورسائلُ
             البوت التي تأخّر تسجيلُ معرّفها. فكان يُسكت نفسه بنفسه بعد كل ردّ
             (تدخّلان متتاليان بفارق ثوانٍ في السجل)، ويظنّ الدكتور أنه معطوب.
             والقاعدة المقصودة: من ردّ بيده يصمت البوت — لا من فتح المحادثة. */
          const isBotEcho = db.get('SELECT message_id FROM outbox_messages WHERE message_id=?', messageId)
          const realReply = Boolean(String(text || '').trim()) || hasMedia
          if (!isBotEcho && realReply && !justSentByBot(text)) events.emit('manual-takeover', jid)
          continue
        }
        if (db.get('SELECT message_id FROM processed_messages WHERE message_id=?', messageId)) continue
        db.run('INSERT OR IGNORE INTO processed_messages(message_id,jid,created_at) VALUES(?,?,?)', messageId, db.jidKey(jid), new Date().toISOString())
        if (jid && (text || hasMedia) && onMessage) onMessage({ jid, text: text || '[وسائط]', message, media: hasMedia })
        events.emit('message', { jid, text, message })
      }
    })
    socket.ev.on('connection.update', async (update) => {
      if (update.qr) {
        /* كان يُكتب qr: null هنا فيُمحى الرمز قبل أن يُحفظ — يُطبع في سجلّ
           الطرفية وحده، ولا تراه اللوحة أبداً. فيضطر الدكتور إلى فتح السجل
           أو الرجوع إليّ لكل ربط. نحفظه الآن فتعرضه اللوحة، وهو يتجدّد كل
           عشرين ثانية فيُستبدل بأحدثه تلقائياً. */
        db.setState({ status: 'pairing', qr: update.qr, pairing_code: null })
        if (qrcodeTerminal?.generate) qrcodeTerminal.generate(update.qr, { small: true })
        else console.log('ظهر QR للاقتران. استخدم --phone=965XXXXXXXX للحصول على رمز اقتران بدلاً من QR.')
        onQr?.(update.qr); events.emit('qr', update.qr)
      }
      if (update.connection === 'open') {
        reconnects = 0
        linkWindowsLeft = LINK_WINDOWS
        linkIdle = false
        /* يُمحى آخر خطأ عند الاتصال: كانت اللوحة تعرض «لم يُمسح رمز الربط» والبوت متصل */
        setStatus('connected', { qr: null, pairing_code: null, last_error: null, device_name: 'WhatsApp Agent – MacBook M2' })
        /* أُزيل استدعاء resyncAppState(['critical_unblock_low'], true).
           أضفتُه لسحب دفتر الجهات، والقيمة true تعني «أجبر المزامنة من الصفر»
           فكانت تُعيد بناء حالة التطبيق كاملةً عند كل إقلاع. وواتساب يردّ
           بلقطةٍ لا تفكّها المكتبة (invalid wire type 6)، فتتوالى عشرات أخطاء
           «size out of range: NaN» ويعلق الاتصال عن الإرسال ساعاتٍ بعدها.

           والدفتر لا يحتاجه أصلاً: مستمعا contacts.upsert وmessaging-history.set
           يملآنه من التدفق الطبيعي، وقد امتلأ بألفين وخمسمئة جهةٍ بالفعل.
           فكان هذا السطر كلفةً بلا عائد — بل بضررٍ صرف. */
        return
      }
      if (update.connection === 'close') {
        const code = update.lastDisconnect?.error?.output?.statusCode
        if (stopping) { setStatus('disconnected'); return }
        /* لا يُعدّ فكّاً للارتباط إلا إن كانت ثمة جلسة؛ وإلا لدارت حلقةٌ سريعة */
        if (UNLINKED_CODES.has(code) && authState.creds?.me?.id) { relinkAfterLogout(code, phoneNumber); return }
        /* 515 يصل بعد مسح QR: نعيد الاتصال فوراً بلا عدّه إخفاقاً، وإلا بقي الرمز
           المستعمَل على اللوحة دقيقتين. وتكراره خلال دقيقة يُعامَل كأي انقطاع. */
        if (code === RESTART_REQUIRED_CODE && Date.now() - restartRequiredAt > 60_000) {
          restartRequiredAt = Date.now()
          setTimeout(() => { if (!stopping) void connect({ phoneNumber }) }, 1000)
          return
        }
        /* لم يُربط بعد: انتهت نافذة الرمز (408) أو تعذّر الاتصال أثناءها. كان
           الرمز المنتهي يبقى على اللوحة دقيقتين فيُمسح رمزٌ ميت؛ يُمحى الآن فوراً.
           وبعد ثلاث نوافذ بلا مسح نسكت (needs-link) حتى تُفتح اللوحة فتوقظنا. */
        if (!authState.creds?.me?.id) {
          linkWindowsLeft -= 1
          if (linkWindowsLeft > 0) {
            db.setState({ status: 'pairing', qr: null })
            setTimeout(() => { if (!stopping && !linkIdle) void connect({ phoneNumber }) }, relinkDelayMs)
            return
          }
          linkIdle = true
          setStatus('needs-link', { qr: null, pairing_code: null, last_error: 'لم يُمسح رمز الربط. افتح لوحة الوكيل ليظهر رمز جديد.' })
          return
        }
        reconnects += 1
        /* أربع محاولاتٍ ثم استسلامٌ نهائي: أيُّ انقطاعٍ عابر في الإنترنت — أو
           نومُ الشبكة دقيقةً — كان يُسكت البوت حتى يُعيد الدكتور تشغيله بيده،
           فيمرّ يومٌ وهو يظنّه يعمل. الانقطاع العابر ليس تسجيل خروج: نُبطئ
           بعد المحاولات الأولى إلى دقيقتين ونظلّ نحاول ما دام واتساب لم
           يطردنا (وفكُّ الارتباط يُعالَج أعلاه بمسح الجلسة وطلب QR جديد). */
        const patient = reconnects > maxReconnects
        if (patient && reconnects === maxReconnects + 1) {
          console.log('⚠ تعذّر الاتصال بعد محاولاتٍ سريعة — نتمهّل ونواصل المحاولة بلا استسلام.')
        }
        setStatus(patient ? 'reconnecting' : 'reconnecting', {
          last_error: patient
            ? 'الاتصال متعذّر مؤقتاً؛ نواصل المحاولة كل دقيقتين.'
            : redactError(update.lastDisconnect?.error),
        })
        const delay = patient ? 120_000 : Math.min(30000, 1200 * 2 ** reconnects)
        setTimeout(() => { if (!stopping) void connect({ phoneNumber }) }, delay)
      }
    })
    if (phoneNumber && typeof socket.requestPairingCode === 'function' && !authState.creds.registered) {
      try { const code = await socket.requestPairingCode(String(phoneNumber).replace(/\D/g, '')); db.setState({ status: 'pairing', qr: null, pairing_code: null }); console.log(`رمز اقتران واتساب: ${code}`); onPairingCode?.(code); events.emit('pairing-code', code) } catch (error) { setStatus('error', { last_error: redactError(error) }) }
    }
    return socket
  }
  const transport = {
    events,
    connect,
    /* اللوحة مفتوحة والوكيل ساكنٌ بلا ربط: نافذة رموزٍ جديدة */
    wake() {
      if (!linkIdle || stopping) return false
      linkIdle = false
      linkWindowsLeft = LINK_WINDOWS
      void connect({})
      return true
    },
    async disconnect() { stopping = true; if (socket) socket.end?.(new Error('manual disconnect')); setStatus('disconnected') },
    getConnectionStatus: () => status,
    async sendText(jid, text) {
      if (!socket || status !== 'connected') throw new Error('واتساب غير متصل')
      /* نُعلن نصّ الرسالة قبل إرسالها: حدث messages.upsert قد يصل قبل أن يعود
         sendMessage، فلا يجد معرّفها في outbox بعدُ فيحسبها رداً من الدكتور
         ويُسكت البوت — أي أن البوت كان يُسكت نفسه بردّه. */
      const fingerprint = String(text || '').trim().slice(0, 120)
      if (fingerprint) recentlySent.set(fingerprint, Date.now())
      const result = await socket.sendMessage(jid, { text })
      const messageId = result?.key?.id || result?.id
      if (messageId) db.run('INSERT OR IGNORE INTO outbox_messages(message_id,jid,source,created_at) VALUES(?,?,?,?)', messageId, db.jidKey(jid), 'bot', new Date().toISOString())
      return result
    },
    async sendSelf(text) {
      const jid = resolveSelfJid({ socketUser: socket?.user, credsMe: authState.creds?.me, normalizeJid: baileys.jidNormalizedUser })
      if (!jid) throw new Error('تعذّر تحديد رقم الحساب المرتبط. أعد ربط واتساب ثم جرّب المعاينة.')
      return transport.sendText(jid, text)
    },
    async sendMedia(jid, media) { if (!socket || status !== 'connected') throw new Error('واتساب غير متصل'); return socket.sendMessage(jid, media) },
    async syncContacts() { return { count: 0, supported: false, reason: 'لا تُحفظ جهات الاتصال إلا عند طلب المزامنة.' } },
    async discoverGroups() {
      if (!socket || status !== 'connected') throw new Error('واتساب غير متصل')
      if (typeof socket.groupFetchAllParticipating !== 'function') return []
      const groups = await socket.groupFetchAllParticipating()
      return Object.entries(groups || {}).map(([jid, info]) => ({
        jid,
        name: String(info?.subject || 'مجموعة واتساب').trim(),
        memberCount: Array.isArray(info?.participants) ? info.participants.length : Number(info?.size || 0),
        membersReadable: false,
      })).filter((group) => group.jid.endsWith('@g.us'))
    },
    async discoverBroadcastLists() { return { supported: false, reason: 'لا يقدّم Baileys واجهة مستقرة لقراءة أعضاء Broadcast دون History Sync؛ لم يتم تعديل أي قائمة.' } },
    async getBroadcastRecipients() { return [] },
    markManualTakeover(jid) { events.emit('manual-takeover', jid) },
    pauseChat(jid) { events.emit('pause-chat', jid) },
    resumeChat(jid) { events.emit('resume-chat', jid) },
    async logout() { stopping = true; await socket?.logout?.(); db.deleteAuth(); setStatus('disconnected') },
  }
  return transport
}
