import assert from 'node:assert/strict'
import { buildWidgetFeed } from './lib/widget-feed.mjs'

const feed = buildWidgetFeed({
  articles: [
    { slug: 'old', title: 'قديم', iso: '2025-01-01', cat: 'التعليم', date: '1 يناير 2025', body: 'نص لا يخرج', excerpt: 'x' },
    { slug: 'new', title: 'جديد', iso: '2026-01-01' },
    { slug: 'untitled' },
  ],
  episodes: [{ slug: 'new', title: 'جديد', iso: '2026-01-01', durationSec: 204.4, question: 'هل؟' }],
})
assert.deepEqual(feed.articles.map((a) => a.s), ['new', 'old'], 'الأحدث أولاً وما لا عنوان له لا يدخل')
assert.deepEqual(Object.keys(feed.articles[1]), ['s', 't', 'c', 'dt'], 'عناوين فقط: لا متن ولا مقتطف')
assert.deepEqual(feed.episodes, [{ s: 'new', t: 'جديد', c: '', dur: 204 }])
console.log('✓ widget feed')
