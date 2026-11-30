import { useEffect, useRef, useState } from 'react'
import './card-luxe.css'
import { Page, SocialIcon } from '../components/ui'
import { useSeo } from '../components/seo'
import { profile, socials, academicProfiles, site } from '../data'
import { ArrowLeft, Check, Globe, UserPlus, Wallet } from 'lucide-react'

/*
 * البطاقة الرقمية `/card`: صفحةٌ مستقلّةٌ للمؤتمرات واللقاءات — اسمك وصفتك،
 * وزرٌّ واحدٌ يحفظ جهة اتصالك في هاتف من أمامك (ملف vCard قياسي)، ثم روابطك
 * الرسمية بهدوء. لا خدمة خارجية، ولا تلوّث على صفحاتك القائمة.
 */
/* ملف vCard ثابت في public/card.vcf يحمل الصورة والروابط بعناوينها. Safari وApp Clip
   يفتحانه مباشرةً في معاينة «جهة اتصال جديدة»، بلا تنزيل ملف. */
const VCARD_URL = '/card.vcf'

/* سطر الصفة في البطاقة وWallet والـ App Clip. */
const CARD_ROLE = 'أستاذ تكنولوجيا التعليم والذكاء الاصطناعي · باحث · مستشار'

/* لافتة App Clip في Safari: تظهر أعلى الصفحة باسم البطاقة وزر «فتح». */
const APP_CLIP_META = 'app-id=6834582484, app-clip-bundle-id=com.dralfailakawi.library.Clip, app-clip-display=card'

export default function Card() {
  useSeo({ title: 'البطاقة الرقمية', path: '/card', description: 'البطاقة الرقمية للدكتور أحمد حسين الفيلكاوي — احفظ جهة الاتصال والروابط الرسمية بلمسة.' })
  const [saved, setSaved] = useState(false)

  useEffect(() => {
    // index.html يحمل وسم apple-itunes-app للتطبيق؛ في /card نضيف إليه الـ App Clip ثم نعيده.
    let meta = document.querySelector<HTMLMetaElement>('meta[name="apple-itunes-app"]')
    const created = !meta
    if (!meta) {
      meta = document.createElement('meta')
      meta.name = 'apple-itunes-app'
      document.head.appendChild(meta)
    }
    const previous = meta.content
    meta.content = APP_CLIP_META
    return () => {
      if (created) meta?.remove()
      else if (meta) meta.content = previous
    }
  }, [])

  // .pkpass يفتح في Wallet على أجهزة Apple فقط؛ أندرويد لا يفهمه فلا نعرض الزر له.
  const [isApple, setIsApple] = useState(false)
  useEffect(() => {
    const ua = navigator.userAgent
    setIsApple(/iPhone|iPad|iPod|Macintosh/.test(ua) && !/Android/.test(ua))
  }, [])

  const saveContact = () => {
    setSaved(true)
    setTimeout(() => setSaved(false), 2600)
  }

  const globe = (
    <Globe aria-hidden size={16} strokeWidth={1.6} />
  )
  const profileLinks = [
    { label: 'الموقع الرسمي', url: site.url, icon: null as string | null },
    ...socials.map((item) => ({ label: item.label, url: item.url, icon: item.label as string | null })),
  ]

  /* ميلان ثلاثي الأبعاد خفيف مع المؤشر (لا يعمل على اللمس ولا مع تقليل الحركة). */
  const cardRef = useRef<HTMLDivElement>(null)
  const onMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const el = cardRef.current
    if (!el || e.pointerType !== 'mouse' || matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const r = el.getBoundingClientRect()
    const x = (e.clientX - r.left) / r.width - 0.5
    const y = (e.clientY - r.top) / r.height - 0.5
    el.style.transform = `perspective(1100px) rotateY(${x * 6}deg) rotateX(${-y * 6}deg)`
  }
  const onLeave = () => { if (cardRef.current) cardRef.current.style.transform = '' }

  return (
    <Page className="duo-book">
      <section className="flex min-h-[88svh] items-center justify-center px-4 pb-14 pt-24 sm:px-6 sm:pb-20 sm:pt-28">
        <div ref={cardRef} onPointerMove={onMove} onPointerLeave={onLeave} className="card-spread luxe mx-auto w-full max-w-md text-center">
          <span className="luxe-glow" aria-hidden />
          <svg className="luxe-rings" viewBox="0 0 400 400" fill="none" strokeLinecap="round" aria-hidden>
            <g strokeWidth="3">
              <circle cx="200" cy="200" r="190" strokeDasharray="60 14 18 14 110 14" />
              <circle className="r2" cx="200" cy="200" r="162" strokeDasharray="22 12 70 12 36 12" />
              <circle cx="200" cy="200" r="134" strokeDasharray="90 14 20 14" />
            </g>
          </svg>

          <div className="luxe-photo in pop" style={{ ['--i' as string]: 0 }}>
            <img decoding="async" src="/portrait.webp" alt="" width={1345} height={2048} />
          </div>
          <h1 className="luxe-name in" style={{ ['--i' as string]: 1 }}>{profile.fullName}</h1>
          <div className="luxe-rule in" style={{ ['--i' as string]: 2 }} aria-hidden />
          <p className="luxe-role in" style={{ ['--i' as string]: 2 }}>{CARD_ROLE}</p>

          <div className="in" style={{ ['--i' as string]: 3 }}>
            <a href={VCARD_URL} onClick={saveContact} className="luxe-save">
              {saved ? (
                <><Check aria-hidden size={17} strokeWidth={2} /> حُفظت جهة الاتصال</>
              ) : (
                <><UserPlus aria-hidden size={17} strokeWidth={2} /> احفظ جهة الاتصال</>
              )}
            </a>
            <p className="luxe-hint">تُضاف إلى جهات اتصال هاتفك مباشرةً مع الصورة والروابط.</p>
            {isApple && (
              <a href="/card.pkpass?v=9" className="luxe-wallet">
                <Wallet aria-hidden size={17} strokeWidth={1.6} />
                أضف إلى Apple Wallet
              </a>
            )}
          </div>

          <div className="in mt-9 flex items-center justify-center gap-2.5" style={{ ['--i' as string]: 4 }} aria-label="الملفات الأكاديمية">
            {academicProfiles.map((item) => (
              <a key={item.url} href={item.url} target="_blank" rel="noreferrer" aria-label={item.label} title={item.label} className="luxe-chip">
                <SocialIcon name={item.label} size={18} />
              </a>
            ))}
          </div>

          <div className="mt-5 grid gap-2.5">
            {profileLinks.map((item, i) => (
              <a
                key={item.url}
                href={item.url}
                target={item.url.startsWith('http') ? '_blank' : undefined}
                rel="noreferrer"
                className="luxe-row in"
                style={{ ['--i' as string]: 5 + i }}
              >
                <span className="flex items-center gap-3">
                  <span className="ic">{item.icon ? <SocialIcon name={item.icon} size={16} /> : globe}</span>
                  <span className="lb">{item.label}</span>
                </span>
                <ArrowLeft className="ar" aria-hidden size={16} strokeWidth={1.6} />
              </a>
            ))}
          </div>

          <div className="in mt-8 flex flex-wrap justify-center gap-3" style={{ ['--i' as string]: 6 + profileLinks.length }}>
            <a href="/contact#booking-form" className="luxe-pill gold">احجز لقاءً</a>
            <a href="/cv" className="luxe-pill ghost">السيرة الذاتية</a>
          </div>
          <p className="luxe-sign in" style={{ ['--i' as string]: 7 + profileLinks.length }}>DR-ALFAILAKAWI.COM</p>
        </div>
      </section>
    </Page>
  )
}
