/**
 * «كتاب مفتوح» — iPhone Duo مفتوحاً بالعرض: المفصل كعب كتاب. القائمة في الصفحة اليمنى والقراءة في
 * اليسرى بلا انتقال، ولا شيء يعبر المفصل. المكان محفوظ عند الطي والفتح (sessionStorage):
 * المختار والبحث والتصفية وموضع التمرير. مفتاح المختار يقرؤه الغلاف الأصلي أيضاً (DrHost.carryOver).
 */
import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties } from 'react'
import { createPortal } from 'react-dom'
import { Link } from 'react-router'
import type { ArticleRecord } from '../lib/cms'
import { getArticleBody } from '../lib/article-bodies'
import { categoryLabel } from '../lib/content-taxonomy'
import { arabicCountPhrase, ARTICLE_PLAIN_FORMS, MATCHING_RESULT_FORMS } from '../lib/arabic-count.ts'
import { readArticleJourney, SPACE_EVENT } from '../lib/reading-space'
import { Listen } from './extras'
import { SaveForLaterButton } from './MySpace'
import { SocialIcon } from './icons'

export const BOOK_SELECTED_KEY = 'duo-book:selected'
const LIST_SCROLL_KEY = 'duo-book:list-scroll'
const PAGE_SCROLL_KEY = 'duo-book:page-scroll'
const BOOK_QUERY = '(orientation: landscape) and (min-width: 820px) and (max-width: 1000px) and (min-height: 480px) and (max-height: 760px)'

const readKey = (key: string) => { try { return sessionStorage.getItem(key) || '' } catch { return '' } }
const writeKey = (key: string, value: string) => { try { sessionStorage.setItem(key, value) } catch { /* التخزين اختياري */ } }

const isBook = () => typeof window !== 'undefined' && document.documentElement.dataset.device === 'duo' && window.matchMedia(BOOK_QUERY).matches

export function useDuoBook() {
  const [on, setOn] = useState(isBook)
  useEffect(() => {
    const sync = () => setOn(isBook())
    const media = window.matchMedia(BOOK_QUERY)
    media.addEventListener('change', sync)
    window.addEventListener('resize', sync)
    const marks = new MutationObserver(sync)
    marks.observe(document.documentElement, { attributes: true, attributeFilter: ['data-device'] })
    sync()
    return () => { media.removeEventListener('change', sync); window.removeEventListener('resize', sync); marks.disconnect() }
  }, [])
  return on
}

/* موضع المفصل داخل النافذة. داخل التطبيق قد تقف الصفحة قبل عمود الساعة (≈866 من 951)، فلا يكون المفصل في منتصفها. */
function foldStyle(): CSSProperties {
  const width = window.innerWidth
  const long = Math.max(window.screen.width, window.screen.height)
  const html = document.documentElement
  const side = html.dataset.widgetSide
  const missing = long >= width && long - width < 140 ? long - width : 0
  const fold = long >= width && long - width < 140 ? long / 2 - (side === 'left' ? missing : 0) : width / 2
  /* الصفحة بكامل العرض داخل التطبيق = عمود الساعة فوقها: نحجزه. */
  const column = html.dataset.shell === 'app' && missing < 40 ? 84 : 0
  return {
    '--book-fold': `${Math.round(fold)}px`,
    '--book-clock-left': `${side === 'left' ? column : 0}px`,
    '--book-clock-right': `${side === 'right' ? column : 0}px`,
  } as CSSProperties
}

type Props = {
  articles: ArticleRecord[]
  shown: ArticleRecord[]
  categories: string[]
  years: string[]
  q: string
  setQ: (value: string) => void
  cat: string
  setCat: (value: string) => void
  year: string
  setYear: (value: string) => void
}

export default function DuoArticleBook({ articles, shown, categories, years, q, setQ, cat, setCat, year, setYear }: Props) {
  const [selected, setSelected] = useState(() => readKey(BOOK_SELECTED_KEY))
  const [style, setStyle] = useState<CSSProperties>(foldStyle)
  const [body, setBody] = useState<{ slug: string; text: string } | null>(null)
  const [journey, setJourney] = useState(readArticleJourney)
  const listRef = useRef<HTMLDivElement>(null)
  const pageRef = useRef<HTMLDivElement>(null)
  const article = articles.find((item) => item.slug === selected)
  const text = article ? article.body || (body?.slug === article.slug ? body.text : '') : ''
  const filtering = Boolean(q.trim() || cat !== 'الكل' || year !== 'الكل')

  useEffect(() => {
    const sync = () => window.requestAnimationFrame(() => setStyle(foldStyle()))
    const marks = new MutationObserver(sync)
    marks.observe(document.documentElement, { attributes: true, attributeFilter: ['data-widget-side', 'data-shell'] })
    window.addEventListener('resize', sync)
    return () => { marks.disconnect(); window.removeEventListener('resize', sync) }
  }, [])
  useEffect(() => {
    const sync = () => setJourney(readArticleJourney())
    window.addEventListener(SPACE_EVENT, sync)
    return () => window.removeEventListener(SPACE_EVENT, sync)
  }, [])
  useEffect(() => {
    if (!article || article.body) return
    let active = true
    void getArticleBody(article.slug).then((value) => { if (active) setBody({ slug: article.slug, text: value || '' }) }).catch(() => { if (active) setBody({ slug: article.slug, text: '' }) })
    return () => { active = false }
  }, [article?.slug, article?.body])

  /* الموضع: القائمة تعود حيث تُركت، وصفحة القراءة تعود للمقال نفسه حيث وصل القارئ. */
  const hasList = shown.length > 0
  useLayoutEffect(() => {
    if (hasList && listRef.current) listRef.current.scrollTop = Number(readKey(LIST_SCROLL_KEY)) || 0
  }, [hasList])
  useLayoutEffect(() => {
    const [slug, top] = readKey(PAGE_SCROLL_KEY).split('|')
    if (pageRef.current) pageRef.current.scrollTop = slug === selected ? Number(top) || 0 : 0
  }, [selected, Boolean(text)])

  const pick = (slug: string) => { setSelected(slug); writeKey(BOOK_SELECTED_KEY, slug) }

  const latest = [...articles].sort((left, right) => right.iso.localeCompare(left.iso))[0]
  const last = [...journey].sort((left, right) => right.at - left.at).find((item) => articles.some((a) => a.slug === item.slug))
  const doors = [
    last ? { slug: last.slug, label: 'تابع القراءة', title: last.title } : null,
    latest && latest.slug !== last?.slug ? { slug: latest.slug, label: 'أحدث مقال', title: latest.title } : null,
  ].filter((item): item is { slug: string; label: string; title: string } => Boolean(item))

  /* في body: الصفحة المنتقلة تصنع سياق تكديس فيعلو التذييل على الكتاب. */
  return createPortal(
    <div className="duo-open-book" style={style}>
      <section className="duo-open-book__list" aria-label="قائمة المقالات">
        <div className="duo-open-book__tools">
          <h1 className="font-display">المقالات</h1>
          <div className="duo-open-book__search">
            <input value={q} onChange={(event) => setQ(event.target.value)} placeholder="ابحث في المقالات…" aria-label="بحث" />
            <select value={year} onChange={(event) => setYear(event.target.value)} aria-label="تصفية المقالات حسب السنة">
              <option value="الكل">كل السنوات</option>
              {years.map((item) => <option key={item} value={item}>{item}</option>)}
            </select>
          </div>
          <div className="duo-open-book__cats" role="group" aria-label="تصنيفات المقالات">
            {categories.map((item) => (
              <button key={item} type="button" aria-pressed={cat === item} onClick={() => setCat(item)}>{categoryLabel(item)}</button>
            ))}
          </div>
        </div>
        <div ref={listRef} className="duo-open-book__rows" onScroll={(event) => writeKey(LIST_SCROLL_KEY, String(Math.round(event.currentTarget.scrollTop)))}>
          <p className="duo-open-book__count">{arabicCountPhrase(shown.length, filtering ? MATCHING_RESULT_FORMS : ARTICLE_PLAIN_FORMS)}</p>
          <ul>
            {shown.map((item) => (
              <li key={item.slug}>
                <button type="button" aria-current={item.slug === selected ? 'true' : undefined} aria-controls="duo-open-book-page" onClick={() => pick(item.slug)}>
                  <b className="font-display">{item.title}</b>
                  <small>{categoryLabel(item.cat)} · {item.date}</small>
                </button>
              </li>
            ))}
          </ul>
          {!shown.length && <p className="duo-open-book__none">لا نتائج مطابقة.</p>}
        </div>
      </section>

      <section id="duo-open-book-page" className="duo-open-book__page" aria-label="القراءة">
        {article ? (
          <div key={article.slug} ref={pageRef} className="duo-open-book__scroll duo-open-book__fade" onScroll={(event) => writeKey(PAGE_SCROLL_KEY, `${article.slug}|${Math.round(event.currentTarget.scrollTop)}`)}>
            <p className="duo-open-book__meta"><span>{categoryLabel(article.cat)}</span><time>{article.date}</time></p>
            <h2 className="font-display">{article.title}</h2>
            <i className="duo-open-book__rule" aria-hidden="true" />
            <div className="duo-open-book__actions">
              <Link to={`/articles/${article.slug}`} className="duo-open-book__open">صفحة المقال وأدواتها <span aria-hidden="true">←</span></Link>
              <SaveForLaterButton slug={article.slug} />
            </div>
            {text && <div className="duo-open-book__listen"><Listen compact slug={article.slug} title={article.title} text={text} audio={article.audio} audioControl={article.audioControl} /></div>}
            <div className="duo-open-book__body">
              {text
                ? text.split(/\n\s*\n/).map((paragraph, index) => <p key={index}>{paragraph}</p>)
                : <p>{body?.slug === article.slug ? article.excerpt : 'أفتح نص المقال الكامل…'}</p>}
            </div>
          </div>
        ) : (
          <div className="duo-open-book__scroll duo-open-book__empty">
            <p className="duo-open-book__meta"><span>المقالات الفكرية</span></p>
            <h2 className="font-display">أفكارٌ تلاحق زمنها.</h2>
            <p>اختر مقالاً من الصفحة المقابلة ليُفتح هنا.</p>
            {doors.map((door) => (
              <button key={door.slug} type="button" onClick={() => pick(door.slug)}>
                <small><SocialIcon name="ArrowBack" size={11} /> {door.label}</small>
                <b className="font-display">{door.title}</b>
              </button>
            ))}
          </div>
        )}
      </section>
    </div>,
    document.body,
  )
}
