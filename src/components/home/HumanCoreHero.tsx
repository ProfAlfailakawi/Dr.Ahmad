import { useMemo } from 'react'
import { motion, useReducedMotion, useScroll, useTransform } from 'framer-motion'
import { Link } from 'react-router'
import { EASE, SocialIcon } from '../ui'
import { profile } from '../../data'
import { arabicCountLabel, arabicCountPhrase, BOOK_FORMS, MINUTE_FORMS, PAPER_FORMS, type ArabicCountForms } from '../../lib/arabic-count.ts'

const ARTICLE_PLAIN: ArabicCountForms = { one: 'مقال', two: 'مقالان', few: 'مقالات', many: 'مقالاً' }
import { currentSeason, seasonStrokePath } from '../../lib/seasons'

/* لمسة الموسم: رسمة خطٍّ واحد (هلال، شراع) تحضر بأدب أيام المناسبة وتغيب
   سائر السنة — تشاركها نواة التقويم نفسها مع استوديو التصاميم. */
function SeasonalGrace() {
  const season = useMemo(() => currentSeason(), [])
  if (!season) return null
  const star = season.id === 'eid-fitr' || season.id === 'eid-adha'
    ? <circle cx="78" cy="26" r="4" fill="currentColor" />
    : null
  return (
    <span className="human-core__season" aria-hidden="true" title={season.greeting}>
      <svg viewBox="0 0 100 100" role="presentation">
        <path d={seasonStrokePath(season.id)} fill="none" stroke="currentColor" strokeWidth="4.5" strokeLinecap="round" strokeLinejoin="round" />
        {star}
      </svg>
    </span>
  )
}

type HeroArticle = { slug: string; title: string; date?: string; cat?: string; body?: string; excerpt?: string }
type HeroPaper = { slug?: string; title: string }

export type HumanCoreHeroProps = {
  articleCount: number
  paperCount: number
  bookCount: number
  latest?: HeroArticle
  secondArticle?: HeroArticle
  latestPaper?: HeroPaper
  topics: string[]
}

const readMinutes = (article?: HeroArticle) => {
  /* لا نقدّر زمن القراءة إلا من نصّ المقال الكامل، لا من المقتطف */
  const text = article?.body || ''
  const words = text.split(/\s+/).filter(Boolean).length
  return words ? Math.max(2, Math.round(words / 200)) : 0
}


export default function HumanCoreHero({ articleCount, paperCount, bookCount, latest, secondArticle, latestPaper, topics }: HumanCoreHeroProps) {
  const reduce = useReducedMotion()
  const { scrollY } = useScroll()
  const portraitY = useTransform(scrollY, [0, 800], [0, 28])
  const latestMinutes = readMinutes(latest)
  const secondMinutes = readMinutes(secondArticle)
  const stats = [
    { n: articleCount, forms: ARTICLE_PLAIN },
    { n: paperCount, forms: PAPER_FORMS },
    { n: bookCount, forms: BOOK_FORMS },
  ].filter((item) => item.n > 0)
  const appear = (delay: number) => (reduce ? {} : { initial: { opacity: 0, y: 14 }, animate: { opacity: 1, y: 0 }, transition: { duration: .6, delay, ease: EASE } })

  return (
    <header className="human-core hc2 relative overflow-hidden px-6 pb-14 pt-24 md:px-11 md:pb-16 md:pt-28">
      <SeasonalGrace />
      <div className="hc2__deco pointer-events-none absolute inset-0 overflow-hidden" aria-hidden="true">
        <div className="hc2__glow" />
        <div className="hc2__rings" />
      </div>

      <div className="hc2__grid relative z-10 mx-auto grid w-full max-w-shell items-center gap-12 md:grid-cols-[1.05fr_.95fr] md:gap-8 lg:gap-10">
        <div className="hc2__copy">
          <motion.p className="hc2__kicker whitespace-nowrap" {...appear(.1)}>أستاذ تكنولوجيا التعليم والذكاء الاصطناعي · باحث · مستشار</motion.p>
          <h1 className="hc2__title font-display text-ink">
            <motion.span className="block" {...appear(.18)}>أُبقي <em>الإنسانَ</em></motion.span>
            <motion.span className="block" {...appear(.28)}>في قلبِ الآلة.</motion.span>
          </h1>
          <motion.div {...appear(.4)}>
            <p className="hc2__name font-display text-ink">{profile.name}</p>
            <p className="hc2__role text-soft">كاتب في التعليم والتقنية</p>
          </motion.div>
          <motion.div className="hc2__cta" {...appear(.5)}>
            <Link to="/articles" className="hc2__btn hc2__btn--primary">اقرأ أحدث الأفكار <span aria-hidden="true">←</span></Link>
            <Link to="/cv" className="hc2__btn hc2__btn--ghost">المسيرة الأكاديمية</Link>
          </motion.div>

          {(secondArticle || latestPaper) && (
            <motion.div className="hc2__arts" {...appear(.6)}>
              {secondArticle && (
                <Link to={`/articles/${secondArticle.slug}`} className="hc2__art">
                  <small>مقال{secondMinutes ? ` · ${arabicCountPhrase(secondMinutes, MINUTE_FORMS)}` : ''}</small>
                  <b>{secondArticle.title}</b>
                </Link>
              )}
              {latestPaper && (
                <Link to={latestPaper.slug ? `/research/${latestPaper.slug}` : '/research'} className="hc2__art">
                  <small>بحث محكّم</small>
                  <b>{latestPaper.title}</b>
                </Link>
              )}
            </motion.div>
          )}

          {topics.length > 0 && (
            <motion.nav className="hc2__topics" aria-label="موضوعات الكتابة" {...appear(.7)}>
              {topics.map((topic, index) => (
                <Link key={topic} to="/articles" className={index === 0 ? 'is-on' : undefined}>{topic}</Link>
              ))}
            </motion.nav>
          )}
        </div>

        <div className="hc2__visual">
          <motion.div className="hc2__stage" style={reduce ? undefined : { y: portraitY }}>
            <motion.div className="hc2__arch" {...(reduce ? {} : { initial: { opacity: 0, scale: 1.03 }, animate: { opacity: 1, scale: 1 }, transition: { duration: .8, delay: .3, ease: EASE } })}>
              <img src="/portrait.webp" alt={`صورة شخصية لـ${profile.fullName}، أستاذ تكنولوجيا التعليم والذكاء الاصطناعي`} width={1345} height={2048} decoding="async" fetchPriority="high" />
            </motion.div>

            {stats.length > 0 && (
              <motion.div className="hc2__glass hc2__stats" {...appear(.7)}>
                {stats.map((item) => (
                  <div key={item.forms.many}><b className="font-display">{item.n}</b>{arabicCountLabel(item.n, item.forms)}</div>
                ))}
              </motion.div>
            )}

            {latest && (
              <motion.div {...appear(.8)} className="hc2__latest-wrap">
                <Link to={`/articles/${latest.slug}`} className="hc2__glass hc2__latest">
                  <small><i aria-hidden="true" />الأحدث · مقال</small>
                  <b>{latest.title}</b>
                  <span className="hc2__meta">
                    {latest.date && <span>{latest.date}</span>}
                    {latest.date && latestMinutes > 0 && <span aria-hidden="true">·</span>}
                    {latestMinutes > 0 && <span>{arabicCountPhrase(latestMinutes, MINUTE_FORMS)} قراءة</span>}
                  </span>
                </Link>
              </motion.div>
            )}

            <motion.div {...appear(.9)} className="hc2__letter-wrap">
              <Link to="/inbox" className="hc2__glass hc2__letter">
                <i aria-hidden="true"><SocialIcon name="Mail" size={17} /></i>
                <span>النشرة<small>فكرةٌ جديدة تصلك إلى بريدك</small></span>
              </Link>
            </motion.div>
          </motion.div>
        </div>
      </div>
    </header>
  )
}
