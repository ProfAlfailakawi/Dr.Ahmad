// p401: three ways to teach thinking. A mind alone under glass; a lamp whose light goes through every school subject; and
// between them two halves that lock together. Each situation flies to the trend it belongs to.
import { THREE, scene, V, brass, enamel, glow, easeBack, clamp01, smooth, contact, lay, sunlight, mesh, lathe, words, setSpr, TAU } from '../lib/atelier.js?v=49';
import { props, prop } from '../lib/props.js?v=49';
import { shuffle } from '../lib/b7-kit.js?v=49';
import { round, plinth, lane, zones, timers, on, hoop, TOP } from '../lib/table.js?v=49';

export const meta = { free: true, center: [0.5, 0.65], typeLabel: 'أسئلة تطبيقية' };
const ST = [
  { n: 'الاستقلال', c: 0x3b8fe0, why: 'أصحاب توجّه الاستقلال ينادون بتنمية المهارات العليا من خلال دروس وبرامج خاصة ومحددة.' },
  { n: 'التضمين', c: 0xf29a2e, why: 'التضمين يطوّر مهارات التفكير من خلال حصص المواد الدراسية المختلفة بخبرات تضع المتعلم في مواقف تستدعيها.' },
  { n: 'الدمج', c: 0x7ab648, why: 'الدمج موقف وسط: برامج مستقلة للمبادئ العامة، مع مناهج توفر الجوانب التطبيقية والعملية.' },
];
const Q = [
  { t: 'مساق مستقل لمهارات التفكير العليا', a: 0 },
  { t: 'معلّم علوم يبني أنشطته على مواقف تفكير', a: 1 },
  { t: 'برامج مستقلة مع مناهج تطبّق عملياً', a: 2 },
];
const two = (s) => { const a = s.split(' '); let b = 1, d = 1e9; for (let i = 1; i < a.length; i++) { const q = Math.abs(a.slice(0, i).join(' ').length - a.slice(i).join(' ').length); if (q < d) { d = q; b = i; } } return a.slice(0, b).join(' ') + '\n' + a.slice(b).join(' '); };
const AT = [[0.186, -0.052], [-0.186, -0.052], [0, 0.086]], QP = V(0, TOP + 0.262, -0.150), QW = 0.440;

export default function build(ctx) {
  const S = scene(ctx, meta), g = S.g, T = timers(S), zone = zones(g), gold = brass();
  lay(S, sunlight(1.05, 0.95, { turn: 0.4, tile: 0.9, k: 0.8 }), { delay: 0.2 }); lay(S, contact(0.86, 0.70, 0.62), { delay: 0.1 }); S.part(round(0.310, 0x2b4a86, { sz: 0.84, z: 0.020 }), 0, { dur: 0.8, rise: 0.04 });
  const deco = [0.232, 0.224].map((r) => { const q = hoop(r, 0.0016, 0.0014, gold); q.scale.z = 0.84; q.position.set(0, TOP + 0.0002, 0.020); return q; }); deco.forEach((q) => S.part(q, 0.3, { rise: 0 })); const lanes = [0, 1].map((i) => { const s = i ? -1 : 1, l = lane(new THREE.CatmullRomCurve3([V(s * 0.176, TOP + 0.001, 0.016), V(s * 0.166, TOP + 0.001, 0.068), V(s * 0.120, TOP + 0.001, 0.094), V(s * 0.064, TOP + 0.001, 0.092)]), ST[i].c, { speed: 0.9 }); S.part(l, 0.5, { rise: 0 }); return l; });

  // ---------------- three stations
  const stn = ST.map((d, i) => { const o = plinth(d.c, 0.070, 0.036, { glowSize: 0.34 }), [x, z] = AT[i]; o.position.set(x, TOP, z); S.part(o, 0.4 + i * 0.16, { rise: 0.07 }); const h = new THREE.Group(); h.position.y = o.userData.top; o.add(h); const w = 0.158, tag = words(d.n, w, { border: d.c, size: 92, px: 560 }); tag.position.set(x, TOP + 0.006, z + 0.092); g.add(tag); const s = { i, d, o, h, x, z, tag, w, lit: false, k: 0, bad: 0, hop: 0 }; ctx.tap(zone(0.156, 0.17, 0.13, V(x, TOP + 0.075, z + 0.02)), () => pick(s)); return s; });
  // a mind on its own, under a glass bell
  const gm = (o) => new THREE.MeshPhysicalMaterial({ color: 0xf0fbff, transparent: true, roughness: 0.03, clearcoat: 1, envMapIntensity: 1.7, depthWrite: false, ...o }), bell = new THREE.LatheGeometry(new THREE.SplineCurve([[0.0560, 0], [0.0565, 0.045], [0.0530, 0.082], [0.0400, 0.106], [0.0200, 0.117], [0.0001, 0.119]].map(([a, b]) => new THREE.Vector2(a, b))).getPoints(40), 64), g1 = new THREE.Mesh(bell, gm({ opacity: 0.24, side: THREE.BackSide })), g2 = new THREE.Mesh(bell, gm({ opacity: 0.13 })), knob = lathe([[0, 0.118], [0.006, 0.119], [0.0045, 0.122], [0.0075, 0.128], [0.0050, 0.133], [0, 0.135]], gold, 26), rim = hoop(0.0570, 0.003, 0.004, gold); g1.renderOrder = 2; g2.renderOrder = 6; rim.position.y = 0.002; const mind = new THREE.Group(); mind.position.y = 0.006; stn[0].h.add(mind, g1, g2, knob, rim);
  // a lamp in the middle of the school subjects
  const post = lathe([[0, 0], [0.018, 0], [0.019, 0.003], [0.007, 0.008], [0.006, 0.024], [0.014, 0.029], [0.015, 0.033], [0, 0.033]], gold, 36), lamp = new THREE.Group(), orb = new THREE.Group(), lg = glow(0xffd27a, 0.15, 0); lamp.position.y = 0.032; lg.position.y = 0.078; lg.renderOrder = 5; stn[1].h.add(on(post), lamp, orb, lg); const ray = [0, 1, 2, 3].map((i) => { const a = i / 4 * TAU, m = lane(new THREE.QuadraticBezierCurve3(V(0, 0.062, 0), V(Math.cos(a) * 0.040, 0.066, Math.sin(a) * 0.040), V(Math.cos(a) * 0.050, 0.030, Math.sin(a) * 0.050)), 0xffc861, { groove: false, r: 0.0013, speed: 1.4, seg: 24 }); orb.add(m); return m; });
  // two halves that lock
  const pa = new THREE.Group(), pb = new THREE.Group(), pg = glow(0xc9ff9a, 0.20, 0); pg.position.y = 0.050; pg.renderOrder = 5; stn[2].h.add(pa, pb, pg);
  props('abc').then((M) => { mind.add(prop(M, 'brain', {}, { k: 0.98 })); lamp.add(prop(M, 'bulb', { 1: 0xffe7a6 }, { k: 0.74, roughness: 0.12 })); ['globe', 'scope', 'book', 'blocks'].forEach((n, i) => { const p = prop(M, n, {}, { k: 0.50 }), a = i / 4 * TAU; p.position.set(Math.cos(a) * 0.050, 0, Math.sin(a) * 0.050); p.userData.a = a; orb.add(p); orb.userData.L = [...(orb.userData.L || []), p]; }); pa.add(prop(M, 'jiga', { 0: ST[0].c }, { k: 0.58 })); pb.add(prop(M, 'jigb', { 0: ST[1].c }, { k: 0.58 })); });

  const cards = Q.map((q) => { const s = words(two(q.t), QW, { border: 0xd4ad55, size: 88, px: 1000 }); s.visible = false; g.add(s); return s; }), order = shuffle([0, 1, 2], 5); let round_ = -1, fly = null, wig = 0, t0c = 0, solved = 0, fin = false;
  function next() { round_++; if (round_ >= 3) { T.at(0.5, () => { fin = true; stn.forEach((s) => { s.hop = 1; }); S.burst(V(0, TOP + 0.14, 0.086), 0xffd27a, 56, 0.55, 0.036); ctx.sfx.good?.(); ctx.ui.card({ tag: 'ثلاثة توجّهات', title: 'كيف نعلّم التفكير؟', body: 'استقلال ببرامج خاصة، أو تضمين في المواد الدراسية، أو دمج يجمع بينهما بمناهج تطبيقية.', color: 0xd4ad55 }); ctx.ui.done(); }); return; } t0c = S.now; const c = cards[order[round_]]; c.position.copy(QP); c.visible = true; ctx.ui.hud('أي توجّه يمثّله الموقف؟'); }
  function pick(s) { if (round_ < 0) return; const info = () => ctx.ui.card({ tag: 'توجّه', title: s.d.n, body: s.d.why, color: s.d.c }); if (round_ >= 3 || fly || S.now - t0c < 0.3) { if (s.lit) { s.hop = 1; info(); } return; } const q = Q[order[round_]]; if (s.i === q.a) { s.lit = true; s.hop = 1; solved++; ctx.sfx.good?.(); S.burst(V(s.x, TOP + 0.12, s.z), s.d.c, 32, 0.45, 0.028); fly = { t0: S.now, c: cards[order[round_]], s }; info(); } else { ctx.sfx.bad?.(); wig = 1; s.bad = 1; ctx.ui.toast('ليس هذا التوجّه، فكّر مرة أخرى'); } }
  T.at(2.9, next); ctx.ui.hud('كيف نعلّم التفكير؟'); const to = V();

  S.loop((t, dt, e) => {
    T.run(t); wig = Math.max(0, wig - dt * 1.8); if (round_ >= 0 && round_ < 3 && !fly) { const c = cards[order[round_]], k = easeBack(clamp01((t - t0c) / 0.5)) * e; if (c.visible) { setSpr(c, QW, Math.max(0.001, k)); c.position.set(QP.x + Math.sin(wig * 32) * 0.014 * wig, QP.y + Math.sin(t * 1.5) * 0.004, QP.z); } }
    if (fly) { const u = (t - fly.t0) / 0.9, k = smooth(u); to.set(fly.s.x, TOP + 0.10, fly.s.z); fly.c.position.lerpVectors(QP, to, k); fly.c.position.y += Math.sin(Math.PI * k) * 0.05; setSpr(fly.c, QW, Math.max(0.001, (1 - 0.92 * k) * e)); if (u >= 1) { fly.c.visible = false; S.burst(to, 0xffe3a0, 16, 0.3, 0.022); fly = null; T.at(0.7, next); } }
    stn.forEach((s, i) => { s.k = THREE.MathUtils.damp(s.k, s.lit ? 1 : 0, 3, dt); s.bad = Math.max(0, s.bad - dt * 1.8); s.hop = Math.max(0, s.hop - dt * 1.1); const h = Math.sin(s.hop * Math.PI); s.h.position.y = s.o.userData.top + 0.014 * h; s.h.rotation.z = Math.sin(s.bad * 30) * 0.07 * s.bad; s.o.userData.glow.material.opacity = (0.08 + 0.05 * Math.sin(t * 2.2 + i * 2) + 0.24 * s.k + 0.3 * h) * e; s.o.userData.pad.material.emissiveIntensity = 0.08 + 0.45 * s.k; const q = easeBack(clamp01((t - 1.3 - i * 0.12) / 0.5)) * e; s.tag.visible = q > 0.02; setSpr(s.tag, s.w, Math.max(0.001, q)); });
    mind.rotation.y = Math.sin(t * 0.6) * 0.5; mind.position.y = 0.010 + 0.004 * Math.sin(t * 1.6); mind.scale.setScalar(1 + 0.03 * Math.sin(t * 3.2) * (0.4 + stn[0].k)); orb.rotation.y = t * (0.22 + 0.4 * stn[1].k); (orb.userData.L || []).forEach((p, i) => { p.rotation.y = -orb.rotation.y + Math.sin(t + i) * 0.25; p.position.y = 0.003 * Math.max(0, Math.sin(t * 2.2 + i * 1.6)); }); ray.forEach((r) => r.userData.set(stn[1].k * e, t)); lg.material.opacity = (0.16 + 0.05 * Math.sin(t * 3) + 0.32 * stn[1].k) * e;
    const j = smooth(clamp01(stn[2].k * 1.1)), gap = 0.013 * (1 - j) * (1 + 0.35 * Math.sin(t * 1.7)); pa.position.x = 0.0253 + gap; pb.position.x = -0.0253 - gap; pa.rotation.z = -0.06 * (1 - j); pb.rotation.z = 0.06 * (1 - j); pg.material.opacity = (0.05 + 0.20 * j) * e; lanes.forEach((l, i) => l.userData.set((fin ? 1 : stn[i].k * (0.45 + 0.55 * stn[2].k)) * e, t));
  });
  return { update: S.update };
}
