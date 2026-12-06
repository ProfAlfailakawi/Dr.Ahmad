import { useEffect, useRef, useState } from 'react'
import { Link, useLocation, useNavigate } from 'react-router'
import { publishNativeNav } from '../native/nativeNav'
import { publishNativeData, notifyNativeData } from '../native/nativeData'
import { useCmsContent } from '../lib/content'
import { isEnglishPath, nativeNavFor } from '../native/navDestinations'
import { THEME_PREF_EVENT, readThemePref, type ThemePref } from '../lib/theme-pref'

/* شريط تبويب سفلي زجاجي على الجوال فقط (يختفي من md فما فوق حيث الترويسة كاملة).
   اختصارات إلى أقسام موجودة أصلاً؛ القائمة الكاملة في الترويسة تبقى كما هي. */
const TABS: { to: string; label: string; match: (p: string) => boolean; d: string }[] = [
  { to: '/', label: 'الرئيسية', match: (p) => p === '/', d: 'M4 10.5 12 4l8 6.5V20a1 1 0 0 1-1 1h-4.5v-6h-5v6H5a1 1 0 0 1-1-1z' },
  { to: '/articles', label: 'المقالات', match: (p) => p.startsWith('/articles'), d: 'M6 3.5h9l3.5 3.5V20a.5.5 0 0 1-.5.5H6a.5.5 0 0 1-.5-.5V4a.5.5 0 0 1 .5-.5zM9 10h7M9 13.5h7M9 17h4.5' },
  { to: '/publications', label: 'الكتب', match: (p) => p.startsWith('/publications') || p.startsWith('/research'), d: 'M4 5.5c2.8-1 5.5-1 8 .8v14c-2.5-1.8-5.2-1.8-8-.8zM20 5.5c-2.8-1-5.5-1-8 .8v14c2.5-1.8 5.2-1.8 8-.8z' },
  { to: '/listen', label: 'استمع', match: (p) => p.startsWith('/listen') || p.startsWith('/radio') || p.startsWith('/media'), d: 'M4.5 14v-1.5a7.5 7.5 0 0 1 15 0V14M4.5 14h2.5v6H5.5a1 1 0 0 1-1-1zM19.5 14H17v6h1.5a1 1 0 0 0 1-1z' },
  { to: '/search', label: 'بحث', match: (p) => p.startsWith('/search') || p.startsWith('/ask'), d: 'M10.5 17.5a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM15.5 15.5 20.5 20.5' },
]

/* يعلن وجهات القشرة الأصلية لكل مسار (حتى الاستقلاليّة والإنجليزية)، لا لمن يعرض الشريط السفلي فقط:
   كل حالة تحصل على القشرة نفسها، والتبويب النشط يتبع المسار. */
export function NativeNavPublisher() {
  const { pathname } = useLocation()
  const navigate = useNavigate()
  const [themePref, setThemePref] = useState<ThemePref>(() => readThemePref())
  useEffect(() => {
    const sync = () => setThemePref(readThemePref())
    window.addEventListener(THEME_PREF_EVENT, sync)
    window.addEventListener('storage', sync)
    return () => { window.removeEventListener(THEME_PREF_EVENT, sync); window.removeEventListener('storage', sync) }
  }, [])
  useEffect(() => {
    publishNativeNav(nativeNavFor(pathname, themePref), {
      open: (id) => navigate(id),
      search: () => navigate('/search'),
    })
  }, [pathname, navigate, themePref])
  return null
}

/* قراءة الشاشات الأصلية (apple/ios/App/App/Screens): المقالات والكتب والأبحاث والحلقات كما تعرضها الصفحة الآن.
   لا يُبنى شيء حتى يطلبه التطبيق؛ الإشعار أدناه يخبر القشرة فقط أن المحتوى تحرّك. في المتصفح وأندرويد لا أثر له. */
export function NativeDataPublisher() {
  const navigate = useNavigate()
  const content = useCmsContent()
  const ref = useRef(content)
  ref.current = content
  useEffect(() => {
    publishNativeData({ content: () => ref.current, navigate: (path) => navigate(path) })
    return () => publishNativeData(null)
  }, [navigate])
  useEffect(() => { notifyNativeData() }, [content.articles.length, content.books.length, content.papers.length])
  return null
}

export default function BottomTabs() {
  const { pathname } = useLocation()
  const hidden = isEnglishPath(pathname)
  useEffect(() => {
    const root = document.documentElement
    root.classList.toggle('has-tabbar', !hidden)
    return () => root.classList.remove('has-tabbar')
  }, [hidden])
  if (hidden) return null
  return (
    <nav aria-label="التبويبات" className="bottom-tabs reader-hide-focus md:hidden">
      {TABS.map((t) => {
        const active = t.match(pathname)
        return (
          <Link key={t.to} to={t.to} aria-current={active ? 'page' : undefined} className={`bottom-tab ${active ? 'is-active' : ''}`}>
            <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth={active ? 1.9 : 1.5} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={t.d} /></svg>
            <span>{t.label}</span>
          </Link>
        )
      })}
    </nav>
  )
}
