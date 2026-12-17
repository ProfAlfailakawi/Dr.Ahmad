/* ملف ودجت الآيفون: /widget/feed.json — عناوين منشورة فقط، ملف ثابت واحد للجميع.
   يقرؤه ملحق الودجت (apple/ios/App/Shared/DrWidgetFeed.swift) بلا حساب ولا رمز. */
const newestFirst = (a, b) => String(b.iso || '').localeCompare(String(a.iso || ''))

export function buildWidgetFeed({ articles = [], episodes = [] }) {
  return {
    v: 1,
    articles: articles
      .filter((a) => a?.slug && a?.title)
      .sort(newestFirst)
      .slice(0, 400)
      .map((a) => ({ s: String(a.slug), t: String(a.title), c: String(a.cat || ''), dt: String(a.date || '') })),
    episodes: [...episodes]
      .filter((e) => e?.slug && e?.title)
      .sort(newestFirst)
      .slice(0, 8)
      .map((e) => ({ s: String(e.slug), t: String(e.title), c: String(e.cat || ''), dur: Math.round(Number(e.durationSec) || 0) })),
  }
}
