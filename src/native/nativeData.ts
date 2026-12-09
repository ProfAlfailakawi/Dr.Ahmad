/**
 * قراءة للشاشات الأصلية في تطبيق Apple (apple/ios/App/App/Screens).
 *
 * الشاشات الأصلية لا تحمل المحتوى ولا تتصل بـ Firebase: المحتوى مضمَّن في حزمة الصفحة ومدموج
 * مع Firestore عبر CmsProvider، فتسأل الصفحة نفسها عمّا تعرضه الآن (المقالات والكتب والأبحاث
 * وحلقات «مجلس الفكرة») فلا يوجد دمج ثانٍ في Swift ولا نسخة بيانات في التطبيق. قراءة فقط،
 * عدا إرسال نموذج التواصل فهو يستدعي المسار نفسه الذي يستدعيه النموذج في الموقع.
 * في المتصفح وأندرويد لا يقرؤه أحد، فلا أثر له.
 */
import type { CmsSnapshot } from '../lib/cms'
import { progressFor, removeSavedArticle, saveArticleForLater, savedArticles } from '../lib/reading-space'

export type NativeSnapshot = {
  v: 1
  at: number
  articles: { s: string; t: string; d: string; dt: string; c: string; e: string }[]
  books: { s: string; t: string; y: string; co: string; pub: string; ed: string; pg: string; desc: string; cover: string; pdf: string; isbn: string }[]
  papers: { s: string; t: string; ar: string; y: string; meta: string; j: string; abs: string; co: string; pdf: string; url: string; st: string }[]
  listen: { s: string; t: string; c: string; iso: string; dt: string; q: string; sp: string; dur: number; src: string; kw: string }[]
  /** The doctorate the research page closes with. */
  doc?: { t: string; u: string; n: string }
  /** The academic profiles the card shows (already filtered by presence). */
  ac?: { label: string; url: string }[]
}

/** What the research page and the card add on top of the content (all optional: the native screens read older pages too). */
export type NativeExtras = {
  studyType?: (paper: CmsSnapshot['papers'][number]) => string
  doctorate?: { title: string; university: string; note: string }
  academic?: { label: string; url: string }[]
}

const arabicOnly = (value = '') => (/[\u0600-\u06ff]/.test(value) ? value.trim() : '')

const str = (v: unknown): string => (v === undefined || v === null ? '' : String(v))

/** The year the page itself shows for a paper: its year, else its date, else the one written in the journal line. */
const paperYear = (p: { iso?: string; journal?: string; meta?: string; year?: string }): string => {
  const own = str(p.year).match(/(19|20)\d\d/)?.[0] || str(p.iso).slice(0, 4).match(/^(19|20)\d\d$/)?.[0]
  return own || str(p.journal).match(/(19|20)\d\d/)?.[0] || str(p.meta).match(/(19|20)\d\d/)?.[0] || ''
}

/** Pure: what the native screens read (no bodies, no hidden or unpublished records: the page already filtered them). */
export function buildNativeSnapshot(
  content: Pick<CmsSnapshot, 'articles' | 'books' | 'papers'>,
  episodes: { slug: string; title: string; cat: string; iso: string; date: string; question: string; speaker: string; durationSec: number }[],
  kuwaitiSlugs: Set<string>,
  audioUrl: (slug: string, kuwaiti: boolean) => string,
  now = Date.now(),
  extras: NativeExtras = {},
): NativeSnapshot {
  const studyType = (p: CmsSnapshot['papers'][number]) => {
    try { return arabicOnly(str(extras.studyType?.(p))) } catch { return '' }
  }
  return {
    v: 1,
    at: now,
    articles: content.articles
      .filter((a) => a && a.slug && a.title)
      .map((a) => ({ s: a.slug, t: a.title, d: str(a.iso), dt: str(a.date), c: str(a.cat), e: str(a.excerpt) })),
    books: content.books
      .filter((b) => b && b.slug && b.title)
      .map((b) => ({
        s: b.slug, t: b.title, y: str(b.year), co: str(b.coAuthors), pub: str(b.publisher), ed: str(b.edition),
        pg: str(b.pageCount), desc: str(b.longDescription || b.desc), cover: str(b.cover), pdf: str(b.pdf), isbn: str(b.isbn),
      })),
    papers: content.papers
      .filter((p) => p && p.slug && p.title)
      .map((p) => ({
        s: p.slug, t: p.title, ar: str(p.titleAr), y: paperYear(p),
        meta: str(p.meta), j: str(p.journal), abs: str(p.abstractAr), co: str(p.coAuthors), pdf: str(p.pdf), url: str(p.url),
        st: studyType(p),
      })),
    listen: episodes.map((e) => ({
      s: e.slug, t: e.title, c: e.cat, iso: e.iso, dt: e.date, q: e.question, sp: e.speaker, dur: Math.round(e.durationSec || 0),
      src: audioUrl(e.slug, false), kw: kuwaitiSlugs.has(e.slug) ? audioUrl(e.slug, true) : '',
    })),
    ...(extras.doctorate ? { doc: { t: str(extras.doctorate.title), u: str(extras.doctorate.university), n: str(extras.doctorate.note) } } : {}),
    ...(extras.academic ? { ac: extras.academic.filter((a) => /^https:\/\//.test(str(a.url))).map((a) => ({ label: str(a.label), url: str(a.url) })) } : {}),
  }
}

type Source = {
  content: () => Pick<CmsSnapshot, 'articles' | 'books' | 'papers'>
  navigate: (path: string) => void
}

const ALLOWED_PATH = /^\/(articles|publications|research|listen|contact|card|search|atlas|media|radio|questions|radar|upcoming|curated|paths|cv)(\/[^\s?#]*)?(\?[^\s#]*)?$/

/** Called by the page with getters for the latest state; nothing is built until the app asks. */
export function publishNativeData(source: Source | null) {
  if (typeof window === 'undefined') return
  const w = window as any
  if (!source) { delete w.__nativeData; return }
  w.__nativeData = {
    version: 1,
    snapshot: async (): Promise<NativeSnapshot> => {
      const [{ listenEpisodes }, extras, kw, research, data] = await Promise.all([
        import('../lib/listen-episodes'),
        import('../components/extras'),
        import('../data/radio-schedule-kw.json'),
        import('../lib/research-intelligence'),
        import('../data'),
      ])
      const kuwaiti = new Set<string>(((kw as any).default?.items || (kw as any).items || []).map((i: { slug: string }) => i.slug))
      return buildNativeSnapshot(
        source.content(),
        listenEpisodes,
        kuwaiti,
        (slug, k) => extras.versionedAudioUrl(`/audio/${slug}${k ? '.dialogue-kw' : '.dialogue'}.mp3`),
        Date.now(),
        {
          // The same type the research page shows on each row.
          studyType: (p) => (p as { studyType?: string }).studyType || research.researchArchiveProjection(p).studyType || research.analyzeResearch(p).studyType || '',
          doctorate: data.doctorate,
          academic: data.academicProfiles.map((a) => ({ label: a.label, url: a.url })),
        },
      )
    },
    /** Open one of the site's own pages in the web view (the shell then shows the web layer). Only known sections. */
    navigate: (path: string): boolean => {
      if (typeof path !== 'string' || !ALLOWED_PATH.test(path)) return false
      source.navigate(path)
      return true
    },
    /** The same submission the web contact form makes: /api/contact, then the direct write as the fallback. */
    sendContact: async (input: { name: string; email: string; topic: string; message: string; reference: string }) => {
      const { contactInsight } = await import('../components/ContactForm')
      const topic = input.topic || 'أخرى'
      const insight = contactInsight(topic, input.message)
      const payload = { name: input.name.trim(), email: input.email.trim(), topic, message: input.message.trim(), intent: insight.intent, quality: insight.quality, reference: input.reference }
      const res = await fetch('/api/contact', {
        method: 'POST',
        headers: { 'content-type': 'application/json', accept: 'application/json' },
        body: JSON.stringify(payload),
      }).catch(() => null)
      if (!res?.ok) {
        // Offline: a queued direct write would be delivered later, after the person was told it failed and tried again (a duplicate).
        if (typeof navigator !== 'undefined' && navigator.onLine === false) return false
        const { getDb } = await import('../lib/firebase')
        const db = await getDb()
        if (!db) return false
        const { collection, addDoc, serverTimestamp } = await import('firebase/firestore')
        const written = await Promise.race([
          addDoc(collection(db, 'messages'), { ...payload, createdAt: serverTimestamp() }).then(() => true),
          new Promise<boolean>((resolve) => setTimeout(() => resolve(false), 20000)),
        ])
        if (!written) return false
      }
      try { localStorage.setItem('contact:last-submit', String(Date.now())) } catch { /* private mode */ }
      return true
    },
    /** «للقراءة لاحقاً» في التطبيق: قائمة «المحفوظ للعودة» نفسها في «مساحتي»، مع موضع القراءة (0…1) لكل مقال. */
    readLater: (): { s: string; t: string; p: number; at: number }[] => {
      const live = new Map(source.content().articles.map((a) => [a.slug, a]))
      return savedArticles()
        .filter((item) => live.has(item.slug))
        .map((item) => ({ s: item.slug, t: live.get(item.slug)?.title || item.title, p: progressFor(item.slug), at: Number(item.at || 0) }))
    },
    /** مقال حُفظ من ورقة المشاركة في التطبيق: يدخل القائمة نفسها. false إن لم يكن المقال منشوراً (يبقى عند التطبيق). */
    saveForLater: (slug: string): boolean => {
      const article = typeof slug === 'string' ? source.content().articles.find((a) => a.slug === slug) : undefined
      return article ? saveArticleForLater(article) : false
    },
    removeSaved: (slug: string): boolean => (typeof slug === 'string' ? removeSavedArticle(slug) : false),
    /** The reader's own keys, so the native screens and «مساحتي» stay one world (audio position only). */
    audioPosition: (src: string): number => {
      try { return Number(localStorage.getItem(`audio:pos:${src}`) || 0) || 0 } catch { return 0 }
    },
    saveAudioPosition: (src: string, seconds: number) => {
      try { localStorage.setItem(`audio:pos:${src}`, String(Math.max(0, Math.floor(seconds)))) } catch { /* private mode */ }
    },
  }
}

/** Tell the shell the page's data moved (it re-reads, throttled). */
export function notifyNativeData() {
  try { window.dispatchEvent(new Event('native-data')) } catch { /* optional */ }
}
