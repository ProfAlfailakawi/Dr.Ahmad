import { Link } from 'react-router'
import { useMemo, type CSSProperties } from 'react'
import type { BookRecord } from '../lib/cms'
import { shelf, spineTitle } from '../lib/bookshelf'
import './bookshelf.css'

/* «رفّ القراءة» — the reading-room moment of the library: every book stands as a spine on one shelf.
   Hover or focus draws a book half out of the row; a tap opens it. Pure CSS motion, no images,
   nothing moves when the reader asks for less motion. */
export function BookShelf({ books }: { books: BookRecord[] }) {
  const spines = useMemo(() => shelf(books), [books])
  if (books.length < 3) return null
  return (
    <section className="reading-shelf mx-auto w-full max-w-shell" aria-labelledby="reading-shelf-h">
      <div className="reading-shelf__head">
        <h2 id="reading-shelf-h" className="font-display">رفّ القراءة</h2>
        <p>اختر كتاباً من الرف.</p>
      </div>
      <div className="reading-shelf__case">
        <ul className="reading-shelf__row" role="list">
          {books.map((b, i) => {
            const s = spines[i]
            const t = spineTitle(b.title)
            return (
              <li key={b.slug} className="reading-shelf__item" style={{ '--w': `${s.width}px` } as CSSProperties}>
                <Link
                  to={`/publications/${b.slug}`}
                  viewTransition
                  className={`reading-shelf__spine reading-shelf__spine--${s.tone}`}
                  style={{ '--h': `${s.height}px`, '--i': Math.min(i, 14) } as CSSProperties}
                  aria-label={`${b.title}${b.year ? `، ${b.year}` : ''}`}
                >
                  <span className={`reading-shelf__title font-display${t.length > 26 ? ' reading-shelf__title--long' : ''}`}>{t}</span>
                  {b.year && <span className="reading-shelf__year">{b.year}</span>}
                </Link>
              </li>
            )
          })}
        </ul>
        <div className="reading-shelf__ledge" aria-hidden />
      </div>
    </section>
  )
}
