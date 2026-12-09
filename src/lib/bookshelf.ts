/* «رفّ القراءة»: the books stand on one shelf as spines. Pure sizing, so the shelf is the same on the
   server render, in the app and in tests. Height follows the page count (taller book, more pages), the
   width follows it too, and the tone is one of the site's own tokens, never a new colour. */

export const SPINE_TONES = ['ink', 'accent-deep', 'accent', 'ember', 'soft'] as const
export type SpineTone = (typeof SPINE_TONES)[number]

export type Spine = { height: number; width: number; tone: SpineTone }

const clamp = (n: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, n))

/** A stable small hash so a book keeps its tone between visits. */
export function slugHash(slug: string): number {
  let h = 0
  for (let i = 0; i < slug.length; i++) h = (h * 31 + slug.charCodeAt(i)) >>> 0
  return h
}

export function spineFor(slug: string, pageCount?: string | number, index = 0): Spine {
  const pages = Number(String(pageCount ?? '').replace(/[^\d]/g, '')) || 0
  const t = pages ? clamp((pages - 80) / 420, 0, 1) : ((slugHash(slug) % 100) / 100) * 0.6 + 0.2
  const height = Math.round(176 + t * 48)
  const width = Math.round(44 + t * 16)
  // Neighbours never share a tone.
  const tone = SPINE_TONES[(slugHash(slug) + index) % SPINE_TONES.length]
  return { height, width, tone }
}

export function shelf(books: ReadonlyArray<{ slug: string; pageCount?: string }>): Spine[] {
  const out: Spine[] = []
  books.forEach((b, i) => {
    let s = spineFor(b.slug, b.pageCount, i)
    if (i > 0 && out[i - 1].tone === s.tone) s = { ...s, tone: SPINE_TONES[(SPINE_TONES.indexOf(s.tone) + 1) % SPINE_TONES.length] }
    out.push(s)
  })
  return out
}

/** The words that fit on a spine: drops a bracketed or trailing clause («(التعلم الرقمي)», «.. »)
    and Latin glosses («Gamification»), so the title reads whole instead of ending in «…». */
export function spineTitle(title: string): string {
  let t = title.replace(/\([^)]*\)/g, ' ')
  t = t.split(/\.{2,}|…|:|：/)[0]
  t = t.replace(/[A-Za-z][A-Za-z\s-]*/g, ' ')
  t = t.replace(/\s+/g, ' ').trim()
  return t || title.trim()
}
