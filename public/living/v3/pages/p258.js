// p258: three years of spending as three stacks of turned discs, true to scale. Touch a stack and the part that was added
// that year lifts off, flies to its tray at the front and leaves its place in glass, so the three rises stand side by side.
import { THREE, scene, V, brass, wood, enamel, glow, easeBack, clamp01, smooth, contact, lay, sunlight, mesh, lathe, box, words, setSpr, many, band, TAU } from '../lib/atelier.js?v=46';
import { props, prop } from '../lib/props.js?v=46';
import { lightTube } from '../../kit.js?v=46';

export const meta = { free: true, center: [0.5, 0.58], typeLabel: 'قراءة الأرقام', title: 'نموّ الإنفاق على التعليم الإلكتروني' };
const YEARS = [
  { y: '2011', v: 35.6, inc: 35.6, c: 0xf5a31a, x: 0.198, label: '2011 · 35.6', pod: '35.6', body: 'قُدِّر الإنفاق العالمي على التعليم الإلكتروني والتعلم الذاتي بنحو 35.6 مليار دولار عام 2011.', title: 'نقطة البداية' },
  { y: '2014', v: 56.2, inc: 20.6, c: 0x8fcb14, x: 0, label: '2014 · 56.2', pod: '+20.6', body: 'ارتفع الإنفاق نحو 20.6 مليار دولار بين 2011 و2014، أي على مدى ثلاث سنوات.', title: 'نموّ ثلاث سنوات' },
  { y: '2015', v: 112.3, inc: 56.1, c: 0x2fb9c4, x: -0.198, label: '2015 · 112.3', pod: '+56.1', body: 'ارتفع نحو 56 مليار دولار في سنة واحدة؛ أي أن الرقم تضاعف تقريباً في عام واحد.', title: 'نموّ سنة واحدة' },
];
const TOP = 0.024, K = 0.0030, DH = 0.0084, R = 0.046, BZ = [-0.070, -0.094, -0.070], FZ = [0.128, 0.142, 0.128], FOOT = 0.026;

export default function build(ctx) {
  const S = scene(ctx, meta), g = S.g, hoop = (...q) => { const b = band(...q); b.rotation.x = Math.PI / 2; return b; }, gold = brass(), walnut = wood(0x6b3f24, { scale: 2.2 }), oak = wood(0x9a6136, { scale: 2.6 }), ivory = enamel(0xf6ecd6, { roughness: 0.42 });
  lay(S, sunlight(1.05, 0.95, { turn: 0.4, tile: 0.9, k: 0.8 }), { delay: 0.2 }); lay(S, contact(0.84, 0.66, 0.62), { delay: 0.1 });
  const on = (o) => { o.traverse((m) => { if (m.isMesh && !m.material.transparent) m.castShadow = m.receiveShadow = true; }); return o; }, zone = (w, h, d, p) => { const m = mesh(new THREE.BoxGeometry(w, h, d), new THREE.MeshBasicMaterial({ visible: false }), p.x, p.y, p.z); g.add(m); return m; };
  const base = new THREE.Group(), slab = lathe([[0, 0], [0.295, 0], [0.307, 0.004], [0.311, 0.011], [0.307, 0.018], [0.299, 0.022], [0, 0.022]], walnut, 96), felt = lathe([[0, 0.022], [0.281, 0.022], [0.281, 0.0234], [0, 0.0234]], enamel(0x22364f, { roughness: 0.8, clearcoat: 0 }), 96), rg = hoop(0.285, 0.005, 0.004, gold); rg.position.y = 0.0236; base.add(slab, felt, rg); base.scale.z = 0.76; base.position.z = 0.016; S.part(on(base), 0, { dur: 0.8, rise: 0.04 });

  // one turned disc, stacked as often as the money asks
  const disc = new THREE.LatheGeometry([[0, 0], [R - 0.0016, 0], [R, 0.0014], [R, DH - 0.0022], [R - 0.0014, DH - 0.0008], [R - 0.006, DH - 0.0008], [R - 0.0075, DH - 0.0018], [0, DH - 0.0018]].map(([x, y]) => new THREE.Vector2(x, y)), 60), rimG = new THREE.LatheGeometry([[R - 0.0004, 0.0024], [R + 0.0011, 0.0029], [R + 0.0011, DH - 0.0038], [R - 0.0004, DH - 0.0032]].map(([x, y]) => new THREE.Vector2(x, y)), 60);
  const pile = (h, color, pale) => { const n = Math.max(1, Math.round(h / DH)), s = h / (n * DH), o = new THREE.Group(), deep = new THREE.Color(color).offsetHSL(0, 0.08, -0.10), skin = enamel(deep.getHex(), { roughness: 0.24 }), a = many(disc, skin, n), b = many(disc, pale ? enamel(new THREE.Color(color).lerp(new THREE.Color(0xfff6e0), 0.62).getHex(), { roughness: 0.4 }) : skin, n), rim = many(rimG, gold, n); [a, b, rim].forEach((m) => { m.castShadow = m.receiveShadow = true; }); b.visible = pale; a.visible = !pale; o.add(a, b, rim); o.userData = { n, skin, put(grow, swing) { for (let i = 0; i < n; i++) { const f = clamp01(grow * (n + 6) - i) , k = easeBack(clamp01(f / 3)), y = i * DH * s + (1 - smooth(clamp01(f / 3))) * 0.10, z = Math.max(0.0001, clamp01(f)), w = Math.sin(i * 1.7) * 0.0009 + Math.sin(i * 0.5 + 1) * swing; [pale ? b : a, rim].forEach((m) => m.userData.put(i, w, y, Math.cos(i * 2.3) * 0.0009, 0, i * 0.4, 0, z * Math.min(1.04, k + 0.0001), s, z * Math.min(1.04, k + 0.0001))); } [pale ? b : a, rim].forEach((m) => { m.instanceMatrix.needsUpdate = true; }); } }; return o; };

  const cols = YEARS.map((yr, i) => {
    const o = new THREE.Group(); o.position.set(yr.x, TOP, BZ[i]); const foot = lathe([[0, 0], [0.061, 0], [0.064, 0.003], [0.064, 0.008], [0.057, 0.012], [0.051, 0.017], [0.054, 0.022], [0.054, 0.0255], [0, 0.0255]], oak, 64), br = hoop(0.0535, 0.003, 0.003, gold), halo = glow(yr.c, 0.26, 0); br.position.y = 0.0250; o.add(on(foot), br, halo); halo.renderOrder = 1; const hB = (yr.v - yr.inc) * K, hI = yr.inc * K, H = yr.v * K, low = hB > 0 ? pile(hB, yr.c, true) : null, add = pile(hI, yr.c, false); halo.position.set(0, FOOT + H * 0.5, -0.03); if (low) { low.position.y = FOOT; o.add(low); } const home = V(yr.x, TOP + FOOT + hB, BZ[i]); g.add(add); add.position.copy(home);
    const shell = new THREE.Mesh(new THREE.CylinderGeometry(R, R, hI, 60, 1, true).translate(0, hI / 2, 0), new THREE.MeshPhysicalMaterial({ color: yr.c, transparent: true, opacity: 0, roughness: 0.04, clearcoat: 1, envMapIntensity: 1.5, side: THREE.DoubleSide, depthWrite: false })), r1 = hoop(R, 0.0022, 0.0022, gold), r2 = hoop(R, 0.0022, 0.0022, gold); shell.position.y = FOOT + hB; shell.renderOrder = 4; r1.position.y = FOOT + hB + 0.001; r2.position.y = FOOT + H; r1.visible = r2.visible = false; o.add(shell, r1, r2);
    S.part(o, 0.3 + (2 - i) * 0.12, { rise: 0.04 }); const tag = words(yr.label, 0.158, { border: yr.c, size: 84 }); g.add(tag);
    // the tray that waits for this year's rise
    const tray = new THREE.Group(); tray.position.set(yr.x, TOP, FZ[i]); const tb = lathe([[0, 0], [0.056, 0], [0.060, 0.003], [0.060, 0.007], [0.056, 0.009], [0.052, 0.0075], [0, 0.0075]], gold, 64), tp = lathe([[0, 0.0075], [0.051, 0.0075], [0.051, 0.0085], [0, 0.0085]], ivory, 60); tray.add(on(tb), on(tp)); S.part(tray, 0.8 + i * 0.1, { rise: 0.03 }); const pod = words(yr.pod, 0.112, { border: yr.c, size: 96 }); pod.visible = false; g.add(pod); const c = { yr, i, o, low, add, shell, r1, r2, halo, home, H, hI, tag, pod, tk: 0, f: 0, state: 'home', hop: 0, to: V(yr.x, TOP + 0.0088, FZ[i]) }; ctx.tap(zone(0.13, H + 0.05, 0.12, V(yr.x, TOP + (H + 0.05) / 2, BZ[i])), () => lift(c)); ctx.tap(zone(0.13, 0.06, 0.10, V(yr.x, TOP + 0.03, FZ[i] + 0.012)), () => lift(c)); return c;
  });
  // a line of light over the three tops, and the first year's whole height drawn across the three rises
  const crest = (c) => V(c.yr.x, TOP + FOOT + c.H + 0.010, BZ[c.i]), climb = lightTube(new THREE.CatmullRomCurve3([crest(cols[0]), crest(cols[1]).add(V(0.02, 0.004, 0)), crest(cols[2])]), { radius: 0.0028, color: 0xffd27a, speed: 0.5 }); g.add(climb); const LY = TOP + 0.0088 + YEARS[0].inc * K, cut = box(0.53, 0.0026, 0.0026, 0.001, new THREE.MeshBasicMaterial({ color: 0xff5a3c, toneMapped: false, transparent: true, opacity: 0 })); cut.position.set(0, LY, FZ[0] + R + 0.004); cut.renderOrder = 6; g.add(cut);
  props('a').then((M) => { const st = new THREE.Group(); st.position.set(0.098, TOP, -0.148); const q = prop(M, 'globe', {}, { k: 0.95 }); st.add(q); S.part(st, 0.1, { rise: 0.04 }); S.loop((t) => { q.rotation.y = t * 0.35; }); });

  let finished = false; const got = new Set(), later = [], at = (d, f) => later.push([S.now + d, f]);
  function lift(c) {
    if (S.now < 2.4) return; const yr = c.yr; ctx.sfx.pop?.(); c.hop = 1; if (!got.has(c.i)) { got.add(c.i); c.state = 'fly'; c.f = 0; ctx.ui.hud(`على المنصة: ${['', 'زيادة واحدة', 'زيادتان', 'ثلاث زيادات'][got.size]}`); at(1.12, () => { ctx.sfx.click?.(); S.burst(c.to.clone().add(V(0, 0.02, 0.03)), yr.c, 18, 0.3, 0.024); }); } ctx.ui.card({ tag: `${yr.y} · ${yr.v} مليار دولار`, title: yr.title, body: yr.body, color: yr.c });
    if (got.size === 3 && !finished) { finished = true; at(2.4, () => { ctx.sfx.good?.(); S.burst(cols[2].to.clone().add(V(0, 0.19, 0)), 0xffd27a, 40, 0.5, 0.032); ctx.ui.card({ tag: 'تسارع النمو', title: 'سنة واحدة تفوق ما قبلها', body: 'زيادة 2015 وحدها (56.1) أكبر من إنفاق 2011 كله (35.6) ومن زيادة السنوات الثلاث السابقة (20.6).', color: 0xd4ad55 }); ctx.ui.hud('النمو متسارع لا ثابت'); ctx.ui.done(); }); }
  }
  ctx.ui.hud('المس برجاً لترفع زيادته إلى المنصة'); let line = 0;

  S.loop((t, dt, e) => {
    for (let i = later.length - 1; i >= 0; i--) if (t >= later[i][0]) { const f = later[i][1]; later.splice(i, 1); f(); }
    climb.userData.update(dt); climb.userData.fill(smooth((t - 2.0) / 1.2) * e); climb.visible = t > 2.0 && e > 0.3;
    cols.forEach((c, i) => {
      const nL = c.low ? c.low.userData.n : 0, nA = c.add.userData.n, t0 = 0.55 + i * 0.12, all = clamp01((t - t0) / 1.5), sp = nL / (nL + nA); if (t < 4.5 || c.state === 'fly') { if (c.low) c.low.userData.put(clamp01(all / Math.max(0.01, sp)) * Math.min(1, e * 1.2), 0); c.add.userData.put(clamp01((all - sp) / (1 - sp)) * Math.min(1, e * 1.2), c.state === 'fly' ? Math.sin(c.f * Math.PI) * 0.006 : 0); } c.add.visible = all > sp * 0.98 && e > 0.05; if (c.low) c.low.visible = e > 0.05;
      c.hop = Math.max(0, c.hop - dt * 1.4); if (c.state === 'fly') { c.f = Math.min(1, c.f + dt / 1.12); const f = smooth(c.f); c.add.position.lerpVectors(c.home, c.to, f); c.add.position.y += Math.sin(Math.PI * Math.min(1, f * 1.02)) * (0.05 + 0.05 * (1 - f)); c.add.rotation.y = f * TAU; c.add.rotation.x = Math.sin(Math.PI * f) * 0.10; if (c.f >= 1) { c.state = 'set'; c.add.userData.put(1, 0); } } else if (c.state === 'home') c.add.position.set(c.home.x, c.home.y + Math.max(0, Math.sin(t * 1.6 - i * 0.9)) * 0.0035 * clamp01((t - 3) * 2), c.home.z);
      const gone = c.state === 'home' ? 0 : smooth(c.f * 1.6); c.shell.material.opacity = 0.26 * gone * e; c.r1.visible = c.r2.visible = gone > 0.3; c.halo.material.opacity = (0.10 + 0.05 * Math.sin(t * 2 + i) + 0.3 * c.hop) * e; c.add.userData.skin.emissive.setHex(c.yr.c); c.add.userData.skin.emissiveIntensity = (c.state === 'home' ? 0.10 + 0.08 * Math.sin(t * 2.4 - i) : 0.12) + 0.4 * c.hop;
      const k = easeBack(clamp01((t - 1.9 - i * 0.12) * 1.8)) * e; c.tag.visible = k > 0.02; setSpr(c.tag, 0.158, k); c.tag.position.set(c.yr.x, TOP + FOOT + c.H + 0.078 + Math.sin(t * 1.5 + i) * 0.002, BZ[i]); c.tk = THREE.MathUtils.damp(c.tk, c.state === 'set' ? 1 : 0, 8, dt); c.pod.visible = c.tk > 0.02; setSpr(c.pod, 0.112, c.tk * e); c.pod.position.set(c.yr.x, TOP + 0.002, FZ[i] + 0.066);
    });
    line = THREE.MathUtils.damp(line, finished && cols.every((c) => c.state === 'set') ? 1 : 0, 3, dt); cut.scale.x = Math.max(0.001, line); cut.material.opacity = line * 0.95 * e; cut.visible = line > 0.01;
  });
  return { update: S.update };
}
