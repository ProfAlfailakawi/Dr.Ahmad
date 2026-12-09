#!/usr/bin/env node
// Tests for scripts/carry-over-retired-assets.mjs: hostile asset-history.json keys never reach
// the network or the disk, and a hanging site cannot hold the deploy (deadline, exit 0).
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { isSafeAssetName } from './carry-over-retired-assets.mjs'

const SCRIPT = resolve('scripts/carry-over-retired-assets.mjs')

const listen = (handler) => new Promise((done) => {
  const server = createServer(handler)
  server.listen(0, '127.0.0.1', () => done({ server, origin: `http://127.0.0.1:${server.address().port}` }))
})
const run = (origin, dist, env = {}) => new Promise((done) => {
  const started = Date.now()
  const child = spawn(process.execPath, [SCRIPT, dist], { env: { ...process.env, SITE_ORIGIN: origin, ...env }, stdio: 'ignore' })
  child.on('close', (status) => done({ status, ms: Date.now() - started }))
})
const freshDist = () => {
  const dist = mkdtempSync(join(tmpdir(), 'carry-over-'))
  mkdirSync(join(dist, 'assets'))
  writeFileSync(join(dist, 'assets', 'index-NEW12345.js'), 'new')
  return dist
}
const stop = (server, dist) => { server.closeAllConnections(); server.close(); rmSync(dist, { recursive: true, force: true }) }

// 1. Names
for (const ok of ['index-MHPdATBV.js', 'Reader-Yso3_1gl.js', 'font~x.woff2']) assert.equal(isSafeAssetName(ok), true, ok)
for (const bad of ['../server.mjs', '..', 'a/../../b.js', 'sub/x.js', '.env', 'x\\y.js', '', 'a b.js', 42, null]) assert.equal(isSafeAssetName(bad), false, String(bad))

// 2. Hostile history keys
{
  const requested = []
  const now = new Date().toISOString()
  const { server, origin } = await listen((req, res) => {
    requested.push(req.url)
    if (req.url === '/') return res.end('<script src="/assets/index-OLD12345.js"></script>')
    if (req.url === '/asset-history.json') return res.end(JSON.stringify({ '../../escape.js': now, '..%2Fescape.js': now, 'old-KEEP1234.css': now }))
    if (req.url === '/assets/index-OLD12345.js' || req.url === '/assets/old-KEEP1234.css') return res.end('old')
    res.statusCode = 404; res.end()
  })
  const dist = freshDist()
  try {
    const r = await run(origin, dist)
    assert.equal(r.status, 0)
    assert.deepEqual(readdirSync(join(dist, 'assets')).sort(), ['index-NEW12345.js', 'index-OLD12345.js', 'old-KEEP1234.css'])
    assert.equal(existsSync(join(dist, '..', 'escape.js')), false)
    assert.ok(!requested.some((u) => u.includes('escape')), requested.join(', '))
    assert.deepEqual(Object.keys(JSON.parse(readFileSync(join(dist, 'asset-history.json'), 'utf8'))).sort(), ['index-OLD12345.js', 'old-KEEP1234.css'])
  } finally { stop(server, dist) }
}

// 3. Hanging site
{
  const { server, origin } = await listen((req, res) => {
    if (req.url === '/') return res.end('<script src="/assets/a-HANG1234.js"></script>')
    if (req.url === '/asset-history.json') return res.end('{}')
    // never answers an asset request
  })
  const dist = freshDist()
  try {
    const r = await run(origin, dist, { CARRY_OVER_DEADLINE_MS: '1500' })
    assert.equal(r.status, 0)
    assert.ok(r.ms < 8000, `took ${r.ms} ms`)
    assert.deepEqual(readdirSync(join(dist, 'assets')), ['index-NEW12345.js'])
  } finally { stop(server, dist) }
}

console.log('✓ carry-over-retired-assets: names validated, writes stay in dist/assets, run time bounded')
