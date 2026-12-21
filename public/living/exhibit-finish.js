import * as THREE from 'three';
const profiles = {
  35: [0.38, 0.06, 0.35], 56: [0.28, 0.25, 0.65],
  133: [0.24, 0.12, 0.75], 166: [0.4, 0.04, 0.3],
  293: [0.25, 0.14, 0.7], 411: [0.12, 0.1, 1],
  425: [0.23, 0.55, 0.8], 437: [0.4, 0.07, 0.35]
};
export function finishExhibit(root, page) {
  const profile = profiles[page];
  if (!profile) return;
  root.traverse(obj => {
    if (!obj.isMesh || obj.userData.exhibitFinished) return;
    const original = obj.material;
    if (!original || Array.isArray(original) || !original.isMeshToonMaterial) return;
    const [roughness, metalness, clearcoat] = profile;
    const polished = new THREE.MeshPhysicalMaterial({
      color: original.color.clone(), roughness, metalness, clearcoat,
      clearcoatRoughness: Math.max(0.12, roughness * 0.65),
      side: original.side, transparent: true, polygonOffset: original.polygonOffset,
      polygonOffsetFactor: original.polygonOffsetFactor, polygonOffsetUnits: original.polygonOffsetUnits
    });
    obj.material = polished;
    obj.userData.exhibitFinished = true;
    const prior = obj.onBeforeRender;
    obj.onBeforeRender = function(...args) {
      prior.call(this, ...args);
      polished.opacity = original.opacity;
      polished.transparent = original.transparent;
      polished.depthWrite = original.depthWrite;
      polished.color.copy(original.color);
    };
  });
}
