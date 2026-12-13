import { createContext, useContext, useEffect, useMemo, useRef, useState } from 'react'
import {
  articleIdFromPath, articleMessage, closeMessage, endMessage, isArticleTrack, nativeAudioAvailable,
  postNativeAudio, prepareAndroidAudioNotifications, registerNativeAudioCommands,
} from './native-audio-card'
import type { ReactNode } from 'react'
import { useLocation } from 'react-router'
import { trackListen } from './views'
import { storeLastAudio } from './reading-space'
import { SocialIcon } from '../components/icons'
import DuoStandPlayer from '../components/DuoStandPlayer'
import { rtlSeekSeconds } from './audio-seek'

const ar = (n: number) => String(n).replace(/[0-9]/g, (d) => '0123456789'[+d])
const clock = (seconds: number) => {
  if (!Number.isFinite(seconds) || seconds < 0) return '0:00'
  const minutes = Math.floor(seconds / 60)
  const rest = Math.floor(seconds % 60)
  return `${ar(minutes)}:${ar(rest).padStart(2, '0')}`
}

export const AUDIO_SPEEDS = [1, 1.25, 1.5] as const

export type PersistentTrack = {
  id: string
  src: string
  title: string
  label: string
  path: string
  /* الحلقة التالية في المجلس: حين تنتهي هذه تبدأ تلك بلا نقرة — والسلسلة
     محمولةٌ داخل المسار نفسه، فتستمر وإن غادر الزائر الصفحة إلى مقالٍ يقرؤه.
     ما لا يحمل تالياً (قراءة مقال مثلاً) ينتهي كما كان ينتهي. */
  next?: PersistentTrack
  /* بدايةٌ مقصودة بالثانية (الدخول من سؤالٍ بعينه). تغلب الموضعَ المحفوظ
     عمداً: من ضغط سؤالاً يريد سماعه هو، لا العودة إلى حيث توقّف أمس. */
  startAt?: number
  /* فتح مادة جديدة من بطاقة/قائمة يبدأها من أولها عمداً. الاستئناف يبقى
     متاحاً فقط للمسارات التي تطلبه صراحةً (مثل «افتح المجلس»). */
  startFresh?: boolean
}

type Status = 'idle' | 'loading' | 'ready' | 'error'
type AudioState = {
  track: PersistentTrack | null
  playing: boolean
  current: number
  duration: number
  speed: (typeof AUDIO_SPEEDS)[number]
  status: Status
  error: string
}

type AudioApi = AudioState & {
  playTrack: (track: PersistentTrack) => Promise<void>
  toggle: () => Promise<void>
  pause: () => void
  close: () => void
  seekTo: (seconds: number) => void
  jump: (seconds: number) => void
  cycleSpeed: () => void
  isActive: (src?: string) => boolean
}

const AudioContext = createContext<AudioApi | null>(null)

export function PersistentAudioProvider({ children }: { children: ReactNode }) {
  const audioRef = useRef<HTMLAudioElement>(null)
  /* المسار الحالي يُحدَّث قبل تبديل src؛ يمنع metadata للمصدر الجديد من
     قراءة موضع المصدر السابق في الفاصل القصير قبل دورة React التالية. */
  const trackRef = useRef<PersistentTrack | null>(null)
  const milestones = useRef<Set<number>>(new Set())
  const [state, setState] = useState<AudioState>({
    track: null,
    playing: false,
    current: 0,
    duration: 0,
    speed: 1,
    status: 'idle',
    error: '',
  })

  useEffect(() => {
    const el = audioRef.current
    if (!el) return

    const savePosition = () => {
      const track = trackRef.current
      if (!track || !Number.isFinite(el.currentTime)) return
      try { localStorage.setItem(`audio:pos:${track.id}`, String(el.currentTime)) } catch { /* noop */ }
      storeLastAudio(track, el.currentTime, Number.isFinite(el.duration) ? el.duration : state.duration)
    }
    /* timeupdate في Safari قد يصل متباعداً بما يكفي لأن يسبق الصوتُ تظليلَ
       الجملة بصرياً. أثناء التشغيل فقط نقرأ currentTime من عنصر الصوت نفسه
       عبر ساعة الرسم؛ لا offset ولا تخمين زمني، والنص يستقبل الزمن الحقيقي. */
    let clockFrame = 0
    let lastClockTime = -1
    const stopClock = () => {
      if (clockFrame) window.cancelAnimationFrame(clockFrame)
      clockFrame = 0
    }
    const tickClock = () => {
      if (el.paused || el.ended) { stopClock(); return }
      const current = Number.isFinite(el.currentTime) ? el.currentTime : 0
      if (Math.abs(current - lastClockTime) >= .025) {
        lastClockTime = current
        setState((prev) => Math.abs(prev.current - current) < .012 ? prev : { ...prev, current })
      }
      clockFrame = window.requestAnimationFrame(tickClock)
    }
    const startClock = () => {
      stopClock()
      lastClockTime = -1
      clockFrame = window.requestAnimationFrame(tickClock)
    }
    const onTime = () => {
      const current = el.currentTime || 0
      setState((prev) => Math.abs(prev.current - current) < .012 ? prev : ({ ...prev, current }))
      const track = trackRef.current
      if (track && el.duration && Number.isFinite(el.duration)) {
        const ratio = el.currentTime / el.duration
        for (const m of [25, 50, 75]) {
          if (ratio >= m / 100 && !milestones.current.has(m)) {
            milestones.current.add(m)
            trackListen(track.path, track.title, m, track.label)
          }
        }
      }
    }
    const onMeta = () => {
      setState((prev) => ({ ...prev, duration: Number.isFinite(el.duration) ? el.duration : 0, status: 'ready', error: '' }))
      const track = trackRef.current
      if (track) {
        /* البداية المقصودة تغلب الموضع المحفوظ: من دخل من سؤالٍ بعينه يريد
           سماعه، لا العودة إلى حيث توقّف أمس. وكان الاستئناف يسبق القفز
           فيبتلعه — فيبدأ الصوت في غير موضع السؤال. */
        const intended = Number(track.startAt)
        if (Number.isFinite(intended) && intended > 1 && intended < (el.duration || 0) - 2) {
          el.currentTime = intended
        } else if (track.startFresh) {
          /* لا يرث الحوار الجديد موضع الحوار السابق ولا موضعاً قديماً محفوظاً. */
          el.currentTime = 0
        } else {
          try {
            const saved = Number(localStorage.getItem(`audio:pos:${track.id}`) || 0)
            if (saved > 5 && saved < (el.duration || 0) - 5) el.currentTime = saved
          } catch { /* noop */ }
        }
      }
    }
    const onCanPlay = () => setState((prev) => ({ ...prev, status: 'ready', error: '' }))
    const onLoad = () => setState((prev) => ({ ...prev, status: 'loading', error: '' }))
    const onWaiting = () => { if (!el.paused) setState((prev) => ({ ...prev, status: 'loading' })) }
    const onPlaying = () => {
      const track = trackRef.current
      if (track) storeLastAudio(track, el.currentTime || 0, Number.isFinite(el.duration) ? el.duration : 0)
      startClock()
      setState((prev) => ({ ...prev, playing: true, status: 'ready', error: '' }))
    }
    const onPause = () => { stopClock(); savePosition(); setState((prev) => ({ ...prev, playing: false })) }
    const onEnd = () => {
      stopClock()
      savePosition()
      const next = trackRef.current?.next
      if (next) {
        /* المجلس يمشي: لا نعيد بناء المشغّل ولا ننقل الزائر، نبدّل المصدر
           ونواصل. وإن منع المتصفّح التشغيل التلقائي توقّفنا بهدوء بلا خطأ
           أحمر — فالمنع قرارُ متصفّحٍ لا عطبٌ في الموقع. */
        milestones.current = new Set()
        trackRef.current = next
        setState((prev) => ({ ...prev, track: next, current: 0, duration: 0, playing: false, status: 'loading', error: '' }))
        el.src = next.src
        el.playbackRate = state.speed
        el.load()
        void el.play().catch(() => setState((prev) => ({ ...prev, playing: false, status: 'ready' })))
        return
      }
      setState((prev) => ({ ...prev, playing: false, current: el.duration || prev.current }))
    }
    const onError = () => {
      stopClock()
      setState((prev) => ({
        ...prev,
        playing: false,
        status: 'error',
        error: el.error?.code === 3 ? 'ملف الصوت تالف أو غير مدعوم.' : 'تعذّر تحميل الصوت. تحقق من الاتصال ثم أعد المحاولة.',
      }))
    }

    el.addEventListener('timeupdate', onTime)
    el.addEventListener('loadedmetadata', onMeta)
    el.addEventListener('canplay', onCanPlay)
    el.addEventListener('loadstart', onLoad)
    el.addEventListener('waiting', onWaiting)
    el.addEventListener('playing', onPlaying)
    el.addEventListener('pause', onPause)
    el.addEventListener('ended', onEnd)
    el.addEventListener('error', onError)
    window.addEventListener('beforeunload', savePosition)
    return () => {
      stopClock()
      el.removeEventListener('timeupdate', onTime)
      el.removeEventListener('loadedmetadata', onMeta)
      el.removeEventListener('canplay', onCanPlay)
      el.removeEventListener('loadstart', onLoad)
      el.removeEventListener('waiting', onWaiting)
      el.removeEventListener('playing', onPlaying)
      el.removeEventListener('pause', onPause)
      el.removeEventListener('ended', onEnd)
      el.removeEventListener('error', onError)
      window.removeEventListener('beforeunload', savePosition)
    }
  }, [state.track])

  /* بطاقة الاستماع في تطبيقي آبل: المقال المسموع فقط (حلقات المجلس يشغّلها التطبيق نفسه). خاملٌ في المتصفح العادي. */
  const reportedArticle = useRef('')
  const stateRef = useRef(state)
  stateRef.current = state
  useEffect(() => {
    if (!nativeAudioAvailable()) return
    const track = state.track
    if (!isArticleTrack(track)) {
      if (reportedArticle.current) { postNativeAudio(closeMessage('article', reportedArticle.current)); reportedArticle.current = '' }
      return
    }
    const el = audioRef.current
    const id = articleIdFromPath(track!.path)
    reportedArticle.current = id
    postNativeAudio(articleMessage(track!, {
      current: el && Number.isFinite(el.currentTime) ? el.currentTime : state.current,
      duration: state.duration, playing: state.playing, loading: state.playing && state.status === 'loading',
      rate: el ? el.playbackRate : 1,
    }))
  }, [state.track?.src, state.playing, state.duration, state.status, state.speed])

  useEffect(() => {
    if (!nativeAudioAvailable()) return
    const el = audioRef.current
    if (!el) return
    const report = () => {
      const { track, duration, playing, status } = stateRef.current
      if (!isArticleTrack(track)) return
      postNativeAudio(articleMessage({ ...track!, nextTitle: track!.next?.title }, { current: el.currentTime, duration, playing, loading: playing && status === 'loading', rate: el.playbackRate }))
    }
    const onEnded = () => {
      const { track } = stateRef.current
      if (isArticleTrack(track)) postNativeAudio(endMessage('article', articleIdFromPath(track!.path)))
    }
    el.addEventListener('seeked', report)
    el.addEventListener('ratechange', report)
    el.addEventListener('ended', onEnded)
    const off = registerNativeAudioCommands('article', {
      toggle: () => { void apiRef.current?.toggle() },
      pause: () => { audioRef.current?.pause() },
      back: () => apiRef.current?.jump(-15),
      forward: () => apiRef.current?.jump(15),
      next: () => { const next = stateRef.current.track?.next; if (next) void apiRef.current?.playTrack(next) },
    })
    return () => { el.removeEventListener('seeked', report); el.removeEventListener('ratechange', report); el.removeEventListener('ended', onEnded); off() }
  }, [])

  const apiRef = useRef<AudioApi | null>(null)
  const api = useMemo<AudioApi>(() => {
    const playTrack = async (track: PersistentTrack) => {
      const el = audioRef.current
      if (!el) return
      prepareAndroidAudioNotifications()
      const same = state.track?.src === track.src
      milestones.current = same ? milestones.current : new Set()
      trackRef.current = track
      if (!same) {
        setState((prev) => ({ ...prev, track, current: 0, duration: 0, status: 'loading', error: '' }))
        /* إعادة الضبط هنا أيضاً تغلق نافذةً صغيرةً بين تبديل src ووصول metadata
           كانت بعض المتصفحات تعرض خلالها زمن الملف السابق على الملف الجديد. */
        try { el.currentTime = 0 } catch { /* metadata لم تصل بعد */ }
        el.src = track.src
        el.playbackRate = state.speed
        el.load()
      } else {
        setState((prev) => ({ ...prev, track }))
      }
      try {
        await el.play()
      } catch {
        setState((prev) => ({ ...prev, playing: false, status: 'error', error: 'منع المتصفح التشغيل. حاول مرة أخرى.' }))
      }
    }
    const toggle = async () => {
      const el = audioRef.current
      if (!el || !state.track) return
      if (!el.paused) { el.pause(); return }
      prepareAndroidAudioNotifications()
      try { await el.play() } catch {
        setState((prev) => ({ ...prev, playing: false, status: 'error', error: 'منع المتصفح التشغيل. حاول مرة أخرى.' }))
      }
    }
    const pause = () => audioRef.current?.pause()
    const close = () => {
      const el = audioRef.current
      trackRef.current = null
      if (el) {
        el.pause()
        el.removeAttribute('src')
        el.load()
      }
      setState((prev) => ({ ...prev, track: null, playing: false, current: 0, duration: 0, status: 'idle', error: '' }))
    }
    const seekTo = (seconds: number) => {
      const el = audioRef.current
      if (!el || !state.duration) return
      el.currentTime = Math.min(Math.max(seconds, 0), state.duration)
      setState((prev) => ({ ...prev, current: el.currentTime }))
    }
    const jump = (seconds: number) => seekTo(state.current + seconds)
    const cycleSpeed = () => {
      const next = AUDIO_SPEEDS[(AUDIO_SPEEDS.indexOf(state.speed) + 1) % AUDIO_SPEEDS.length]
      if (audioRef.current) audioRef.current.playbackRate = next
      setState((prev) => ({ ...prev, speed: next }))
    }
    return { ...state, playTrack, toggle, pause, close, seekTo, jump, cycleSpeed, isActive: (src?: string) => Boolean(src && state.track?.src === src) }
  }, [state])
  apiRef.current = api

  return (
    <AudioContext.Provider value={api}>
      {children}
      <audio ref={audioRef} preload="metadata" />
    </AudioContext.Provider>
  )
}

export function usePersistentAudio() {
  const value = useContext(AudioContext)
  if (!value) throw new Error('usePersistentAudio must be used inside PersistentAudioProvider')
  return value
}

export function PersistentAudioDock() {
  const audio = usePersistentAudio()
  const location = useLocation()
  const isAdmin = location.pathname.startsWith('/admin')

  useEffect(() => {
    document.body.classList.toggle('audio-dock-open', Boolean(audio.track))
    document.body.classList.toggle('audio-dock-admin', Boolean(audio.track && isAdmin))
    return () => {
      document.body.classList.remove('audio-dock-open')
      document.body.classList.remove('audio-dock-admin')
    }
  }, [audio.track, isAdmin])

  if (!audio.track) return null
  const percent = audio.duration ? Math.min((audio.current / audio.duration) * 100, 100) : 0
  const canJumpArticleSentence = audio.track.path.startsWith('/articles/') && audio.track.label === 'قراءة المقال'
  const jumpArticleSentence = (direction: 'next' | 'prev') => {
    if (typeof window === 'undefined') return
    window.dispatchEvent(new CustomEvent('article-audio-jump-sentence', { detail: { direction } }))
  }

  if (isAdmin) {
    return (
      <div className="persistent-audio-dock fixed inset-x-3 bottom-[calc(5.7rem+env(safe-area-inset-bottom))] z-[275] mx-auto max-w-[520px] rounded-2xl border border-hair bg-canvas/[.97] p-2.5 shadow-[0_22px_65px_-34px_rgba(21,22,26,.6)] backdrop-blur md:bottom-5 md:left-5 md:right-auto md:mx-0 md:w-[min(420px,calc(100vw-2.5rem))]">
        <div className="flex items-center gap-2.5">
          <button onClick={() => void audio.toggle()} className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-accent text-canvas" aria-label={audio.playing ? 'إيقاف مؤقت' : 'تشغيل'}>
            {audio.playing ? <svg aria-hidden width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><rect x="3" y="2.5" width="3.2" height="11" rx="1"/><rect x="9.8" y="2.5" width="3.2" height="11" rx="1"/></svg> : <SocialIcon name="Play" size={14} />}
          </button>
          <div className="min-w-0 flex-1">
            <div className="flex items-center justify-between gap-2">
              <p className="truncate text-[.78rem] font-semibold text-ink">{audio.track.title}</p>
              <span className="shrink-0 text-[.68rem] text-soft">{clock(audio.current)} / {clock(audio.duration)}</span>
            </div>
            <button
              type="button"
              onClick={(event) => {
                audio.seekTo(rtlSeekSeconds(event.currentTarget, event.clientX, audio.duration))
              }}
              className={`audio-wave-progress mt-1.5 block h-4 w-full overflow-hidden rounded-md${audio.playing ? ' is-playing' : ''}`}
              aria-label="شريط تقدم الصوت"
            >
              <span className="audio-wave-fill block h-full" style={{ width: `${percent}%` }} />
            </button>
          </div>
          <button onClick={audio.cycleSpeed} className="hidden rounded-full border border-hair px-2 py-1 text-[.68rem] text-soft sm:inline-flex">{audio.speed}x</button>
          <button onClick={audio.close} className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full border border-hair text-soft" aria-label="إغلاق المشغل"><SocialIcon name="Close" size={12} /></button>
        </div>
      </div>
    )
  }

  return (
    <>
    <DuoStandPlayer title={audio.track.title} label={audio.track.label} playing={audio.playing} time={`${clock(audio.current)} / ${clock(audio.duration)}`} percent={percent} speed={`${ar(audio.speed)}x`} error={audio.error} toggle={() => void audio.toggle()} jump={audio.jump} cycleSpeed={audio.cycleSpeed} />
    <div className="audio-dock-bar reader-hide-focus fixed inset-x-3 bottom-[calc(.75rem+env(safe-area-inset-bottom))] z-[230] mx-auto max-w-3xl rounded-2xl border border-hair bg-canvas/95 p-3 shadow-[0_24px_70px_-34px_rgba(21,22,26,.55)] backdrop-blur md:bottom-5">
      <div className="flex items-center gap-3">
        <button onClick={() => void audio.toggle()} className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-accent text-canvas" aria-label={audio.playing ? 'إيقاف مؤقت' : 'تشغيل'}>
          {audio.playing ? <svg aria-hidden width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><rect x="3" y="2.5" width="3.2" height="11" rx="1"/><rect x="9.8" y="2.5" width="3.2" height="11" rx="1"/></svg> : <SocialIcon name="Play" size={14} />}
        </button>
        <div className="min-w-0 flex-1">
          <div className="flex items-center justify-between gap-3">
            <p className="truncate text-[.82rem] font-semibold text-ink">{audio.track.title}</p>
            <span className="min-w-0 max-w-[36%] shrink-0 truncate text-[.72rem] text-soft">{audio.track.label}</span>
          </div>
          <button
            type="button"
            onClick={(event) => {
              audio.seekTo(rtlSeekSeconds(event.currentTarget, event.clientX, audio.duration))
            }}
            className={`audio-wave-progress mt-2 block h-5 w-full overflow-hidden rounded-md${audio.playing ? ' is-playing' : ''}`}
            aria-label="شريط تقدم الصوت"
          >
            <span className="audio-wave-fill block h-full" style={{ width: `${percent}%` }} />
          </button>
          {audio.error ? <p className="mt-1 text-[.72rem] text-soft">{audio.error}</p> : (
            <p className="mt-1 text-[.72rem] text-soft">{clock(audio.current)} / {clock(audio.duration)}</p>
          )}
        </div>
        <button onClick={() => audio.jump(-15)} className="hidden rounded-full border border-hair px-2.5 py-1 text-[.75rem] text-soft sm:inline-flex">١٥-</button>
        <button onClick={() => audio.jump(15)} className="hidden rounded-full border border-hair px-2.5 py-1 text-[.75rem] text-soft sm:inline-flex">١٥+</button>
        {canJumpArticleSentence && (
          <span className="flex shrink-0 items-center gap-1.5" aria-label="التنقل بين الجمل">
            <button type="button" onClick={() => jumpArticleSentence('prev')} className="flex h-8 w-8 items-center justify-center rounded-full border border-hair text-soft transition-colors hover:border-accent hover:text-accent" aria-label="السابق" title="السابق"><SocialIcon name="ArrowBack" size={12} /></button>
            <button type="button" onClick={() => jumpArticleSentence('next')} className="flex h-8 w-8 items-center justify-center rounded-full border border-hair text-soft transition-colors hover:border-accent hover:text-accent" aria-label="التالي" title="التالي"><span className="rotate-180"><SocialIcon name="ArrowBack" size={12} /></span></button>
          </span>
        )}
        <button onClick={audio.cycleSpeed} className="rounded-full border border-hair px-2.5 py-1 text-[.75rem] text-soft">{ar(audio.speed)}x</button>
        <button onClick={audio.close} className="flex h-8 w-8 items-center justify-center rounded-full border border-hair text-soft" aria-label="إغلاق المشغل"><SocialIcon name="Close" size={12} /></button>
      </div>
    </div>
    </>
  )
}
