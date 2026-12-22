// Bloom's taxonomy as six blocks of coloured glass: build them from the lowest level up, and the paper fills with their light.
import { THREE, scene, V, gemBlock, inlay, caustics, sunlight, contact, lay, spring, stag, easeBack, ease, clamp01, smooth, glow, toAr, brass, mesh, TAU } from '../lib/atelier.js?v=47';

export const meta = { free: true, center: [0.5, 0.6], typeLabel: 'ركّب الهرم' };
const BLOOM = [
  { n: 'المعرفة', d: 'تذكّر المعلومات واسترجاعها؛ أدنى المستويات.', c: 0x0f57e0 },
  { n: 'الفهم', d: 'إدراك المعنى والتعبير عنه بأسلوب المتعلّم.', c: 0x08a7b8 },
  { n: 'التطبيق', d: 'استخدام ما تعلّمه في مواقف جديدة.', c: 0x35a614 },
  { n: 'التحليل', d: 'تجزئة المادة إلى عناصرها وإدراك العلاقات بينها.', c: 0x8a2be0 },
  { n: 'التركيب', d: 'عكس التحليل: تجميع الأجزاء لتكوين مادة جديدة.', c: 0xf57c00 },
  { n: 'التقييم', d: 'أعلى المستويات: الحكم على قيمة المادة في ضوء معايير محددة.', c: 0xdb1226 },
];
const H = 0.053, GAP = 0.004, SL = 0.016;

export default function build(ctx) {
  const S = scene(ctx, meta), g = S.g;
  lay(S, sunlight(1.3, 1.1, { turn: -0.4, tile: 0.9, k: 0.8 }), { delay: 0.1, z: 0.05 });
  const shade = lay(S, contact(0.58, 0.46, 0.5), { delay: 0.4 }); shade.k = 0;
  const lightsOn = [];
  const tiers = BLOOM.map((b, k) => {
    const w = 0.5 - k * 0.068, d = 0.36 - k * 0.049, hold = new THREE.Group(); g.add(hold);
    const block = gemBlock(w, d, H, b.c, { slope: SL, order: 3 + k * 2, depth: 0.19 - k * 0.014 }); hold.add(block);
    const th = 0.046, tx = inlay(b.n, Math.min(w * 0.8, 0.17), th, { size: 0.68 }); const lean = Math.atan2(SL, H); tx.position.set(0, H / 2, d / 2 - SL / 2 + 0.0012); tx.rotation.x = -lean; tx.renderOrder = 4 + k * 2; hold.add(tx);
    // waiting places: a loose ring in the air around the empty spot
    const home = V(...[[-0.19, 0.07, 0.2], [0.2, 0.1, 0.17], [-0.2, 0.17, -0.03], [0.2, 0.2, -0.06], [-0.13, 0.29, -0.2], [0.15, 0.31, -0.22]][k]), slot = V(0, k * (H + GAP), 0);
    const ca = lay(S, caustics(0.5 - k * 0.03, 0.42 - k * 0.03, b.c, { tile: 1.0, order: 2 }), { x: Math.sin(k * 2.1 + 0.6) * 0.2 + 0.09, z: Math.cos(k * 1.7) * 0.13 + 0.12, delay: 0.5 }); ca.k = 0; lightsOn.push(ca);
    ctx.tap(hold, () => pick(k));
    return { b, k, hold, block, tx, home, slot, at: -1, shake: 0, spin: k * 1.7, land: spring(120, 9), hit: false, s: 0.6 + k * 0.06, glow: 0 };
  });
  const star = glow(0xfff1c8, 0.4, 0); star.material.depthTest = false; star.renderOrder = 30; star.position.y = 6 * (H + GAP) + 0.012; g.add(star);
  let next = 0, now = 0, doneAt = -1;
  function pick(k) {
    const r = tiers[k];
    if (r.at >= 0) { ctx.sfx.pop?.(); r.glow = 1; ctx.ui.card({ tag: `المستوى ${toAr(k + 1)}`, title: r.b.n, body: r.b.d, color: r.b.c }); return; }
    if (k !== next) { r.shake = 1; ctx.sfx.bad?.(); ctx.ui.toast(next === 0 ? 'ابدأ من القاعدة: أدنى مستوى' : `ليس بعد… ما المستوى الذي يلي «${BLOOM[next - 1].n}»؟`); return; }
    r.at = now; next += 1; ctx.sfx.good?.();
    ctx.ui.card({ tag: `المستوى ${toAr(k + 1)} من ٦`, title: r.b.n, body: r.b.d, color: r.b.c });
    ctx.ui.hud(next < 6 ? `بنيت ${toAr(next)} من ٦ — ما التالي؟` : 'اكتمل هرم بلوم!');
    if (next === 6) { doneAt = now + 0.9; setTimeout(() => { S.burst(V(0, 6 * (H + GAP) + 0.03, 0), 0xffe2a0, 60, 0.6, 0.04); ctx.ui.done(); }, 950); }
  }
  ctx.ui.hud('ابنِ هرم بلوم: المس المستويات من الأدنى إلى الأعلى');
  ctx.ui.choices([{ label: 'مراجعة أندرسون ٢٠٠١', onPick: () => ctx.ui.card({ tag: 'تطوير التصنيف', title: 'من الأسماء إلى الأفعال', body: 'عدّلت لورين أندرسون وزملاؤها التصنيف ليلائم طلبة القرن الحادي والعشرين: صارت المستويات أفعالاً، ووُضع الإبداع في القمة.', color: 0xb5202f }) }]);
  const p = V();
  S.loop((t, dt, e) => {
    now = t; let built = 0;
    for (const r of tiers) {
      const born = stag(t, 0.25 + r.k * 0.16, 0.9, easeBack) * e; r.shake = Math.max(0, r.shake - dt * 2.2); r.glow = Math.max(0, r.glow - dt * 0.9);
      const wait = p.copy(r.home); wait.y += Math.sin(t * 1.15 + r.k * 1.3) * 0.012; wait.x += Math.sin(t * 42) * 0.012 * r.shake;
      if (r.at < 0) { r.hold.position.copy(wait); r.hold.rotation.set(Math.sin(t * 0.7 + r.k) * 0.06, Math.sin(t * 0.45 + r.spin) * 0.22, Math.cos(t * 0.6 + r.k) * 0.05); r.hold.scale.setScalar(Math.max(born * r.s, 0.0001)); }
      else {
        const q = clamp01((t - r.at) / 0.75), f = ease(q), up = Math.sin(q * Math.PI) * 0.1;
        r.hold.position.lerpVectors(r.home, r.slot, f); r.hold.position.y += up; r.hold.rotation.y = (1 - f) * (0.3 + TAU * 0.25); r.hold.rotation.x = r.hold.rotation.z = 0;
        if (q >= 1 && !r.hit) { r.hit = true; r.land.v = -1.6; r.glow = 1.1; ctx.sfx.click?.(); S.burst(V(0, r.slot.y + 0.01, 0.12), r.b.c, 20, 0.4, 0.028); for (const o of tiers) if (o.k < r.k && o.hit) o.glow = Math.max(o.glow, 0.45); }
        const sq = r.land.step(dt); r.hold.scale.set((r.s + (1 - r.s) * f) * (1 - sq * 0.35), (r.s + (1 - r.s) * f) * (1 + sq), (r.s + (1 - r.s) * f) * (1 - sq * 0.35)); built += f;
      }
      r.block.userData.glowTo(r.glow * 0.5 + (doneAt >= 0 ? 0.12 * (0.5 + 0.5 * Math.sin(t * 2.2 - r.k * 0.7)) * smooth((t - doneAt) / 1) : 0));
      lightsOn[r.k].k = r.at < 0 ? 0 : smooth((t - r.at - 0.6) / 1.2) * (doneAt >= 0 ? 1 : 0.8);
    }
    shade.k = clamp01(built);
    const w = doneAt < 0 ? 0 : smooth((t - doneAt) / 0.8); star.material.opacity = w * (0.75 + 0.25 * Math.sin(t * 3)) * e; star.scale.setScalar(0.26 + 0.05 * Math.sin(t * 2.1));
  });
  return { update: S.update };
}
