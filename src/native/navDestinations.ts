import type { NativeNavState } from './nativeNav'
import type { ThemePref } from '../lib/theme-pref'

/**
 * وجهات القشرة الأصلية (تبويبات iPhone / شريط iPad والماك / قائمة الماك) لكل حالة في الموقع.
 * مصدر واحد: الصفحة تعلن، والغلاف يعرض ويضغط الوجهة نفسها. لا صلاحيات هنا ولا منطق أعمال.
 * يُستدعى من NativeNavPublisher لكل مسار (الاستقلاليّة كلوحة التحكم وشاشة الإطلاق ومحور والإنجليزية
 * تحصل على القشرة نفسها) ومن main.tsx قبل أول رسم كي لا تظهر الصفحة «عارية» أثناء التحميل.
 */
type Dest = { id: string; label: string; symbol: string; tab: boolean; group?: string; match: (p: string) => boolean }

const AR: Dest[] = [
  { id: '/', label: 'الرئيسية', symbol: 'house', tab: true, match: (p) => p === '/' },
  { id: '/articles', label: 'المقالات', symbol: 'doc.text', tab: true, match: (p) => p.startsWith('/articles') },
  { id: '/publications', label: 'الكتب', symbol: 'books.vertical', tab: true, match: (p) => p.startsWith('/publications') || p.startsWith('/research') },
  { id: '/listen', label: 'استمع', symbol: 'headphones', tab: true, match: (p) => p.startsWith('/listen') || p.startsWith('/radio') || p.startsWith('/media') },
  { id: '/search', label: 'بحث', symbol: 'magnifyingglass', tab: false, group: 'الموقع', match: (p) => p.startsWith('/search') || p.startsWith('/ask') },
  { id: '/contact', label: 'تواصل', symbol: 'envelope', tab: false, group: 'الموقع', match: (p) => p.startsWith('/contact') },
  { id: '/card', label: 'البطاقة', symbol: 'person.crop.rectangle', tab: false, group: 'الموقع', match: (p) => p === '/card' },
]

const EN: Dest[] = [
  { id: '/en', label: 'Home', symbol: 'house', tab: true, match: (p) => p === '/en' || p === '/en/' },
  { id: '/en/cv', label: 'CV', symbol: 'person.text.rectangle', tab: true, match: (p) => p.startsWith('/en/cv') },
  { id: '/en/research', label: 'Research', symbol: 'books.vertical', tab: true, match: (p) => p.startsWith('/en/research') },
  { id: '/en/contact', label: 'Contact', symbol: 'envelope', tab: true, match: (p) => p.startsWith('/en/contact') },
  { id: '/', label: 'العربية', symbol: 'globe', tab: false, group: 'Site', match: () => false },
]

export const isEnglishPath = (pathname: string) => pathname === '/en' || pathname.startsWith('/en/')

export function nativeNavFor(pathname: string, themePref: ThemePref | null): NativeNavState {
  const en = isEnglishPath(pathname)
  const list = en ? EN : AR
  return {
    items: list.map(({ id, label, symbol, tab, group }) => ({ id, label, symbol, tab, group })),
    active: list.find((d) => d.match(pathname))?.id ?? null,
    themePref,
    search: !en,
  }
}
