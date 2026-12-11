/**
 * «وضع الوقفة» للمشغّل: iPhone Duo نصف مفتوح على الطاولة. طبقةٌ فوق الصفحة لا تنقل ولا تغيّر شيئاً فيها،
 * والصوت هو المشغّل الدائم نفسه. الغلاف الأصلي يعلن الوضعية (DuoStand.swift).
 */
import { useEffect, useState } from 'react'
import { createPortal } from 'react-dom'
import { SocialIcon } from './icons'

function useDuoStand() {
  const read = () => typeof document !== 'undefined' && document.documentElement.hasAttribute('data-duo-stand')
  const [on, setOn] = useState(read)
  useEffect(() => {
    const sync = () => setOn(read())
    window.addEventListener('duo-stand', sync)
    sync()
    return () => window.removeEventListener('duo-stand', sync)
  }, [])
  return on
}

type Props = {
  title: string
  label: string
  playing: boolean
  time: string
  percent: number
  speed: string
  error: string
  toggle: () => void
  jump: (seconds: number) => void
  cycleSpeed: () => void
}

export default function DuoStandPlayer({ title, label, playing, time, percent, speed, error, toggle, jump, cycleSpeed }: Props) {
  const standing = useDuoStand()
  const [hidden, setHidden] = useState(false)
  useEffect(() => { if (!standing) setHidden(false) }, [standing])
  if (!standing || hidden) return null
  return createPortal(
    <div className="duo-stand-player" role="region" aria-label="المشغّل في وضع الوقفة">
      <div className="duo-stand-player__show">
        <small>{label}</small>
        <b className="font-display">{title}</b>
        <time>{time}</time>
        <div className="duo-stand-player__bar" aria-hidden="true"><i style={{ width: `${percent}%` }} /></div>
        {error && <small role="alert">{error}</small>}
      </div>
      <div className="duo-stand-player__keys">
        <div className="duo-stand-player__row">
          <button type="button" onClick={() => jump(-15)} aria-label="رجوع ١٥ ثانية">١٥-</button>
          <button type="button" className="is-play" onClick={toggle} aria-label={playing ? 'إيقاف مؤقت' : 'تشغيل'}>
            {playing
              ? <svg aria-hidden width="40" height="40" viewBox="0 0 16 16" fill="currentColor"><rect x="3" y="2.5" width="3.2" height="11" rx="1" /><rect x="9.8" y="2.5" width="3.2" height="11" rx="1" /></svg>
              : <SocialIcon name="Play" size={40} />}
          </button>
          <button type="button" onClick={() => jump(15)} aria-label="تقديم ١٥ ثانية">١٥+</button>
        </div>
        <div className="duo-stand-player__row is-small">
          <button type="button" onClick={cycleSpeed} aria-label="سرعة التشغيل">{speed}</button>
          <button type="button" onClick={() => setHidden(true)}>إظهار الصفحة</button>
        </div>
      </div>
    </div>,
    document.body,
  )
}
