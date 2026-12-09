#!/usr/bin/env node
/** حارس «رفّ القراءة»: المقاسات ثابتة ومحدودة، والكتابان المتجاوران لا يتشاركان لوناً. */
import assert from 'node:assert/strict'
import { shelf, spineFor, spineTitle, SPINE_TONES } from '../src/lib/bookshelf.ts'

const a = spineFor('encyclopedia', '600')
assert.equal(a.height, 224); assert.equal(a.width, 60)
const b = spineFor('short', '80')
assert.equal(b.height, 176); assert.equal(b.width, 44)
assert.deepEqual(spineFor('x', undefined), spineFor('x', undefined), 'stable without a page count')
const s = shelf(Array.from({ length: 30 }, (_, i) => ({ slug: `book-${i % 3}`, pageCount: String(100 + i * 10) })))
for (let i = 1; i < s.length; i++) assert.notEqual(s[i].tone, s[i - 1].tone, `spines ${i - 1} and ${i} share a tone`)
for (const sp of s) { assert.ok(SPINE_TONES.includes(sp.tone)); assert.ok(sp.height >= 176 && sp.height <= 224) }
assert.equal(spineTitle('مناهج وطرق التدريس (تكنولوجيا التعليم)'), 'مناهج وطرق التدريس')
assert.equal(spineTitle('التلعيب Gamification وعالم الألعاب'), 'التلعيب وعالم الألعاب')
assert.equal(spineTitle('التعليم ومتطلبات العصر.. (التعلم الرقمي)'), 'التعليم ومتطلبات العصر')
assert.equal(spineTitle('المدارس الذكية'), 'المدارس الذكية')
assert.equal(spineTitle('Gamification'), 'Gamification', 'never empty')
console.log('bookshelf: ok')
