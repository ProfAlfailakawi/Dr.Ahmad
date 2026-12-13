/*
 * بطاقة الاستماع على شاشة القفل (تطبيقا آبل فقط): المقال المسموع والإذاعة يُشغَّلان في الصفحة نفسها،
 * فيرسل المشغّل إلى التطبيق رسالةً صغيرة عند كل تغيير يهمّ (بدء، إيقاف، قفزة، مادة جديدة، نهاية)،
 * وتعود أزرار البطاقة إلى الصفحة كأوامر ثابتة (تبديل، إيقاف مؤقت، رجوع، تقدّم) تنفّذها على مشغّلها.
 * لا يخرج من الصفحة اسمٌ ولا حسابٌ ولا نصٌّ من المقال: عنوانٌ عام ورقمان وبضع علامات.
 * في المتصفح العادي لا يوجد المعالج، فالوحدة خاملة تماماً.
 */

export type NativeAudioSource = 'article' | 'radio'
export type NativeAudioCommand = 'toggle' | 'pause' | 'back' | 'forward' | 'next'

export type NativeAudioMessage = {
  v: 1
  source: NativeAudioSource
  op: 'state' | 'end' | 'close'
  id: string
  title?: string
  duration?: number
  position?: number
  playing?: boolean
  loading?: boolean
  kuwaiti?: boolean
  rate?: number
  nextTitle?: string
  nextInSeconds?: number
  supportsNext?: boolean
}

export const ARTICLE_READING_LABEL = 'قراءة المقال'
const MAX_ID = 160
const MAX_TITLE = 160
const MAX_ITEM_SECONDS = 6 * 3600

type NativeWindow = {
  webkit?: { messageHandlers?: { nativeAudio?: { postMessage: (message: unknown) => void } } }
  NativeAudioAndroid?: {
    publish: (message: string) => void
    notificationsEnabled: () => boolean
    shouldAskNotificationPermission: () => boolean
    requestNotifications: () => void
  }
  __nativeAudio?: { command: (name: string, source?: string) => void }
}

const host = (): NativeWindow | null => (typeof window === 'undefined' ? null : (window as unknown as NativeWindow))

export function nativeAudioAvailable(): boolean {
  return Boolean(host()?.webkit?.messageHandlers?.nativeAudio || host()?.NativeAudioAndroid)
}

/* Android asks only when a person starts audio, never on application launch. */
export function prepareAndroidAudioNotifications(): void {
  const bridge = host()?.NativeAudioAndroid
  if (!bridge || bridge.notificationsEnabled() || !bridge.shouldAskNotificationPermission()) return
  const english = document.documentElement.lang.toLowerCase().startsWith('en')
  const question = english
    ? 'Allow notifications so audio controls stay available when you leave the app?'
    : 'تسمح بالإشعارات حتى تبقى أزرار الصوت متاحة عند مغادرة التطبيق؟'
  if (window.confirm(question)) bridge.requestNotifications()
}

/* معرّف المقال من مساره: حروف وأرقام و - _ . % فقط، ولا يتجاوز الحدّ. */
export function articleIdFromPath(path: string): string {
  const match = /^\/articles\/([^/?#]+)/.exec(path || '')
  if (!match) return ''
  const id = match[1]
  return id.length <= MAX_ID && /^[\p{L}\p{N}\-_.%]+$/u.test(id) ? id : ''
}

export function isArticleTrack(track: { path?: string; label?: string } | null | undefined): boolean {
  return Boolean(track && track.label === ARTICLE_READING_LABEL && articleIdFromPath(track.path || ''))
}

/* سرعة التشغيل بين 0.5 و3؛ ما سواها يُعدّ 1 */
const playbackRate = (value?: number) => (typeof value === 'number' && Number.isFinite(value) && value >= 0.5 && value <= 3 ? Math.round(value * 100) / 100 : 1)
const cleanTitle = (value: string) => value.replace(/\s+/g, ' ').trim().slice(0, MAX_TITLE)
const seconds = (value: number) => (Number.isFinite(value) && value >= 0 ? Math.round(value * 10) / 10 : 0)

export function articleMessage(
  track: { path: string; title: string; nextTitle?: string },
  clock: { current: number; duration: number; playing: boolean; loading: boolean; rate?: number },
): NativeAudioMessage | null {
  const id = articleIdFromPath(track.path)
  const title = cleanTitle(track.title || '')
  if (!id || !title) return null
  if (!(clock.duration >= 1) || clock.duration > MAX_ITEM_SECONDS) return null
  return {
    v: 1, source: 'article', op: 'state', id, title,
    duration: seconds(clock.duration), position: Math.min(seconds(clock.current), seconds(clock.duration)),
    playing: clock.playing, loading: clock.loading, rate: playbackRate(clock.rate),
    ...(track.nextTitle ? { nextTitle: cleanTitle(track.nextTitle), supportsNext: true } : {}),
  }
}

export function radioMessage(
  now: { title: string; duration: number; into: number; playing: boolean; kuwaiti: boolean },
  next?: { title: string; inSeconds: number },
): NativeAudioMessage | null {
  const title = cleanTitle(now.title || '')
  if (!title || !(now.duration >= 1) || now.duration > MAX_ITEM_SECONDS) return null
  const message: NativeAudioMessage = {
    v: 1, source: 'radio', op: 'state', id: 'radio', title,
    duration: seconds(now.duration), position: Math.min(seconds(now.into), seconds(now.duration)),
    playing: now.playing, loading: false, kuwaiti: now.kuwaiti,
  }
  const nextTitle = next ? cleanTitle(next.title || '') : ''
  if (next && nextTitle && Number.isFinite(next.inSeconds) && next.inSeconds >= 0 && next.inSeconds <= 86400) {
    message.nextTitle = nextTitle
    message.nextInSeconds = Math.round(next.inSeconds)
  }
  return message
}

export const endMessage = (source: NativeAudioSource, id: string): NativeAudioMessage => ({ v: 1, source, op: 'end', id })
export const closeMessage = (source: NativeAudioSource, id: string): NativeAudioMessage => ({ v: 1, source, op: 'close', id })

export function postNativeAudio(message: NativeAudioMessage | null): void {
  if (!message) return
  try {
    const w = host()
    if (w?.webkit?.messageHandlers?.nativeAudio) w.webkit.messageHandlers.nativeAudio.postMessage(message)
    else if (w?.NativeAudioAndroid) {
      /* Android receives only controls and timing; no item title, id or next-item text. */
      w.NativeAudioAndroid.publish(JSON.stringify({
        v: message.v, source: message.source, op: message.op, id: message.id, duration: message.duration,
        position: message.position, playing: message.playing, supportsNext: message.supportsNext,
        english: document.documentElement.lang.toLowerCase().startsWith('en'),
      }))
    }
  } catch { /* لا يعطّل الصفحة شيءٌ هنا */ }
}

type Handlers = Partial<Record<NativeAudioCommand, () => void>>
const registry: Partial<Record<NativeAudioSource, Handlers>> = {}
const COMMANDS: NativeAudioCommand[] = ['toggle', 'pause', 'back', 'forward', 'next']

/* يُرجع دالة إلغاء. الأمر يصل بكلمةٍ ثابتة من التطبيق ولا يحمل بياناتٍ. */
export function registerNativeAudioCommands(source: NativeAudioSource, handlers: Handlers): () => void {
  const w = host()
  registry[source] = handlers
  if (w && !w.__nativeAudio) {
    w.__nativeAudio = { command: (name, from) => runNativeAudioCommand(name, from) }
  }
  return () => { if (registry[source] === handlers) delete registry[source] }
}

export function runNativeAudioCommand(name: string, source?: string): boolean {
  if (!COMMANDS.includes(name as NativeAudioCommand)) return false
  const order: NativeAudioSource[] = source === 'article' || source === 'radio' ? [source] : ['radio', 'article']
  for (const key of order) {
    const run = registry[key]?.[name as NativeAudioCommand]
    if (run) { try { run() } catch { /* الأمر لا يكسر الصفحة */ } return true }
  }
  return false
}
