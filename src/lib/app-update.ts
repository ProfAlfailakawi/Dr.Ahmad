/*
 * التحديث الذاتي الصامت.
 *
 * المستخدم ليس تقنياً، ولا يجوز أن يُطلب منه «hard refresh» ولا «امسح الكاش»: هذه صياغة
 * تطلب من إنسان أن يُصلح البرنامج يدوياً. البرنامج هو الذي يُصلح نفسه، بلا إشعار ولا زر.
 *
 * أربع طبقات:
 *  1) بصمة إصدار: ثابت `__BUILD_ID__` داخل الحزمة مقابل `/build-id.json` من الاستضافة نفسها.
 *     الملف يُكتب في البناء نفسه (scripts/build-stamp.mjs) ويُنشر مع الحزمة في اللحظة ذاتها،
 *     فلا يسبقها ولا يتأخر عنها. (كان المرجع `/api/version`، لكن خادم dr-api يُنشر بلا dist
 *     فيجيب «dev» دائماً.) والإصدار الأقدم من الحزمة لا يُعدّ تحديثاً أبداً: البصمة تبدأ
 *     بطابعٍ زمني، فلا تُرجع نسخةٌ مخزّنة قديمة الزائرَ إلى الوراء.
 *  2) منارة إصدار: نسأل عند pageshow المستأنَف من الـ bfcache (أكثر الحالات نسياناً، إذ يستأنف
 *     كود قديم من الذاكرة بلا شبكة ولا أي حدث)، وعند العودة إلى التبويب، وكل دقيقتين كشبكة
 *     أمان، وبعد الإقلاع بخمس ثوانٍ.
 *  3) الترقية عند التنقّل التالي ثم التصعيد: لا تُعاد صفحةٌ يقرؤها الزائر. الإصدار الجديد
 *     يُحفظ «معلّقاً»، فإذا انتقل الزائر بنفسه إلى صفحةٍ أخرى صار ذلك التنقّل تحميلاً كاملاً
 *     يأتي بالحزمة الجديدة، بلا افتتاحيةٍ مُعادة (boot.js يقرأ QUIET_KEY). فإن وصلت الصفحة
 *     على البصمة القديمة رغم ذلك، فقد جاءت من نسخة مخزّنة قديمة ← ننفّذ الـ hard refresh
 *     نيابةً عن المستخدم: حذف كل الـ caches وإلغاء تسجيل العامل ثم إعادة تحميل — مرة واحدة
 *     فقط، وبعد أن تؤكّد الاستضافة لحظتها أن الإصدار الأحدث موجود (فلا يُمسح شيء والشبكة
 *     مقطوعة). وإن بقيت قديمةً بعده تركنا هذا الإصدار ساعةً كاملة: لا حلقة إعادة تحميل أبداً.
 *  4) لا ترقية فوق عمل جارٍ: كتابة في آخر عشر ثوانٍ أو نافذة حوارية مفتوحة أو سحب/إفلات أو
 *     aria-busy أو صوتٌ بدأ تشغيله (المشغّل الدائم يواصل عبر الصفحات) تُبقي التنقّل عادياً.
 *     التحديث الصحيح هو الذي لا يلاحظه أحد.
 *
 * زواحف البحث والإعلانات (boot.js يضع is-crawler) تأخذ لقطةً للصفحة، فلا منارة لها ولا ترقية.
 *
 * كل مسار تعافٍ محروس بعلامة تُمسح عند النجاح، فلا تنشأ حلقة إعادة تحميل. ولا نلمس بيانات
 * المستخدم المخزّنة (تفضيلاته وجلسته) — نمسح الكاش وعامل الخدمة فقط.
 */

declare const __BUILD_ID__: string;

/** بصمة الحزمة التي يعمل بها هذا التبويب الآن. */
export const BUILD_ID: string = typeof __BUILD_ID__ === 'string' ? __BUILD_ID__ : 'dev';

const TARGET_KEY = 'app-update:target-build';   // البصمة التي حاولنا الوصول إليها قبل التحميل الكامل
const HARD_KEY = 'app-update:hard-refreshed';   // حارس التصعيد: hard refresh مرة واحدة لا غير
const GAVE_UP_KEY = 'app-update:gave-up';       // «بصمة|وقت»: إصدارٌ تعذّر بلوغه فيُترك ساعة
const QUIET_KEY = 'app-update:quiet';           // sessionStorage: يقرؤه boot.js فلا يعيد الافتتاحية
const CHUNK_KEY = 'app-update:chunk-recovered'; // حارس تعافي الحزم المفقودة (sessionStorage)
const POLL_MS = 120_000;                        // شبكة الأمان البطيئة: كل دقيقتين
const RETRY_AFTER_MS = 60 * 60_000;             // إصدارٌ تعذّر بلوغه: لا محاولة قبل ساعة
const VERSION_URL = '/build-id.json';

/**
 * وضع الإنتاج. يُكتب `import.meta.env.PROD` بهذا الشكل حرفياً: Vite يستبدل الصيغة الحرفية
 * وحدها عند البناء. الصيغة السابقة (`import.meta` عبر نوعٍ محلّي ثم `env?.PROD`) بقيت في الحزمة
 * كما هي، ولا `env` في المتصفح، فكانت ترجع false دائماً وظلّ التحديث كله معطّلاً في الإنتاج.
 * أنواع Vite معرّفة في src/vite-env.d.ts.
 */
function isProduction(): boolean {
  return import.meta.env.PROD === true;
}

let updating = false;
let dragging = 0;
let installed = false;
let lastTypingAt = 0;
let pendingTarget: string | null = null;        // إصدارٌ أحدث يُطبَّق عند التنقّل التالي

/* ------------------------------- تخزين محروس ------------------------------- */
// التخزين قد يكون محجوباً (وضع خاص، سياسة متصفح) — لا يجوز أن يُسقط ذلك التحديث كله.
function readLocal(key: string): string | null {
  try { return window.localStorage.getItem(key); } catch { return null; }
}
function writeLocal(key: string, value: string): void {
  try { window.localStorage.setItem(key, value); } catch { /* تجاهُل */ }
}
function dropLocal(key: string): void {
  try { window.localStorage.removeItem(key); } catch { /* تجاهُل */ }
}

/** التحميل التالي جاء به التحديث: boot.js لا يعيد الافتتاحية. */
function markQuietLoad(): void {
  try { window.sessionStorage.setItem(QUIET_KEY, String(Date.now())); } catch { /* تجاهُل */ }
}

/* ------------------------------- مقارنة البصمات ------------------------------- */
/** وقت البناء من بصمته (`<طابع زمني بالأساس 36>-<هاش>`)، وNaN لما سواها (مثل «dev»). */
function buildTime(id: string): number {
  const stamp = /^([0-9a-z]+)-[0-9a-z]+$/i.exec(id)?.[1];
  return stamp ? parseInt(stamp, 36) : NaN;
}

/** هل `server` إصدارٌ أحدث من `current`؟ الأقدم والمطابق وما لا يُقرأ: لا. */
export function isNewerBuild(server: string, current: string): boolean {
  if (!server || server === current) return false;
  const next = buildTime(server);
  const now = buildTime(current);
  return Number.isFinite(next) && Number.isFinite(now) && next > now;
}

/** إصدارٌ صعّدنا إليه فلم نبلغه: لا نحاوله ثانيةً قبل ساعة. */
function gaveUpRecently(target: string): boolean {
  const [id, at] = (readLocal(GAVE_UP_KEY) || '').split('|');
  return id === target && Date.now() - Number(at) < RETRY_AFTER_MS;
}

function isCrawler(): boolean {
  try { return document.documentElement.classList.contains('is-crawler'); } catch { return false; }
}

/* --------------------------- الطبقة الرابعة: الانشغال --------------------------- */
/**
 * العنصر معروض فعلاً؟ كثير من الواجهات تُبقي حاويات الحوار في الشجرة وهي مخفية، ولو
 * عددناها انشغالاً لتوقّف التحديث إلى الأبد.
 */
function isVisible(element: Element): boolean {
  try {
    const check = (element as unknown as { checkVisibility?: () => boolean }).checkVisibility;
    if (typeof check === 'function') return check.call(element);
    const rect = (element as HTMLElement).getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  } catch { return true; }
}

function hasVisible(selector: string): boolean {
  try {
    for (const element of Array.from(document.querySelectorAll(selector))) {
      if (isVisible(element)) return true;
    }
  } catch { /* تجاهُل */ }
  return false;
}

/** هل على الصفحة عمل جارٍ يضيع لو أُعيد تحميلها الآن؟ */
export function pageIsBusy(): boolean {
  if (dragging > 0) return true;
  // كتابة جارية خلال آخر عشر ثوانٍ: لا نقطع على المستخدم إدخاله.
  if (lastTypingAt && Date.now() - lastTypingAt < 10_000) return true;
  try {
    const doc = document;
    if (doc.documentElement.getAttribute('aria-busy') === 'true') return true;
    if (doc.body?.getAttribute('aria-busy') === 'true') return true;
    if (hasVisible('dialog[open]')) return true;
    if (hasVisible('[aria-busy="true"]')) return true;
    if (hasVisible('[aria-modal="true"]')) return true;
    if (hasVisible('[role="dialog"], [role="alertdialog"]')) return true;
    if (hasVisible('[data-dragging="true"], .is-dragging, [aria-grabbed="true"]')) return true;
  } catch { /* في حال غياب DOM نعتبرها غير مشغولة */ }
  return false;
}

/**
 * صوتٌ أو فيديو بدأ تشغيله: المشغّل الدائم (src/lib/persistent-audio.tsx) يواصل عبر صفحات
 * التطبيق، والتحميل الكامل يقطعه ويُغلق شريطه. مشغّلٌ لم يبدأ بعد (في مقالة) لا يمنع.
 */
function mediaInUse(): boolean {
  try {
    for (const media of Array.from(document.querySelectorAll('audio, video')) as HTMLMediaElement[]) {
      if (media.ended) continue;
      if (!media.paused || (media.currentSrc && media.currentTime > 0)) return true;
    }
  } catch { /* تجاهُل */ }
  return false;
}

function watchActivity(): void {
  window.addEventListener('input', () => { lastTypingAt = Date.now(); }, true);
  window.addEventListener('keydown', (event) => {
    const target = event.target as HTMLElement | null;
    if (target && (target.isContentEditable || target.tagName === 'INPUT' || target.tagName === 'TEXTAREA')) {
      lastTypingAt = Date.now();
    }
  }, true);

  const start = () => { dragging += 1; };
  const end = () => { dragging = Math.max(0, dragging - 1); };
  window.addEventListener('dragstart', start, true);
  window.addEventListener('dragend', end, true);
  window.addEventListener('drop', end, true);
  // بعض مكتبات السحب تعمل بمؤشّرات لا بأحداث HTML5؛ نُصفّر عند رفع المؤشّر احتياطاً.
  window.addEventListener('pointercancel', () => { dragging = 0; }, true);
}

/* ------------------------------ تنظيف المخابئ ------------------------------ */
/** الـ hard refresh نفسه، منفَّذاً نيابةً عن المستخدم: كل الـ caches + إلغاء العامل. */
async function purgeShell(): Promise<void> {
  try {
    if ('caches' in window) {
      const names = await caches.keys();
      await Promise.all(names.map((name) => caches.delete(name)));
    }
  } catch { /* أفضل جهد */ }
  try {
    if ('serviceWorker' in navigator) {
      const registrations = await navigator.serviceWorker.getRegistrations();
      await Promise.all(registrations.map((registration) => registration.unregister()));
    }
  } catch { /* أفضل جهد */ }
}

/* ------------------------ الطبقة الأولى: سؤال الاستضافة ------------------------ */
/**
 * @param fresh عنوانٌ فريد لا تحمله أي ذاكرة (لا المتصفح ولا عامل خدمة قديم): لتأكيد التصعيد،
 *              فتعطي الشبكةُ المقطوعة null لا جواباً مخزّناً.
 */
async function fetchServerBuild(fresh = false): Promise<string | null> {
  try {
    const response = await fetch(fresh ? `${VERSION_URL}?t=${Date.now()}` : VERSION_URL, {
      cache: 'no-store',
      credentials: 'same-origin',
      headers: { accept: 'application/json' },
    });
    if (!response.ok) return null;
    const data = (await response.json()) as { build?: unknown };
    return typeof data?.build === 'string' && data.build ? data.build : null;
  } catch {
    return null; // انقطاع الشبكة ليس إصداراً جديداً
  }
}

/* ---------------- الطبقة الثالثة: الترقية عند التنقّل التالي ثم التصعيد ---------------- */
/**
 * تنقّلٌ داخل التطبيق والإصدار الأحدث معلّق: نجعله تحميلاً كاملاً للعنوان نفسه فتأتي الحزمة
 * الجديدة. @returns true إذا بدأ التحميل الكامل (فلا يُكمل التنقّل الداخلي).
 */
function upgradeOnNavigation(url: string | URL | null | undefined): boolean {
  const target = pendingTarget;
  if (!target || updating || url == null) return false;
  if (navigator.onLine === false || gaveUpRecently(target) || pageIsBusy() || mediaInUse()) return false;
  let next: URL;
  try { next = new URL(String(url), window.location.href); } catch { return false; }
  if (next.origin !== window.location.origin) return false;
  // قفزةٌ داخل الصفحة نفسها (#قسم) ليست تنقّلاً يستحق تحميلاً كاملاً.
  if (next.pathname === window.location.pathname && next.search === window.location.search) return false;

  // لا نقفل `updating` هنا: إن أُلغي الانتقال (نافذة «مغادرة الصفحة؟») أو نقر الزائر رابطاً آخر
  // قبل اكتماله، فالتنقّل التالي محاولةٌ جديدة، والأخير يفوز كما في أي موقع عادي.
  writeLocal(TARGET_KEY, target);
  markQuietLoad();
  window.location.assign(next.href);
  return true;
}

function installNavigationUpgrade(): void {
  const history = window.history;
  const original = history.pushState;
  history.pushState = function pushState(this: History, data: unknown, unused: string, url?: string | URL | null) {
    if (upgradeOnNavigation(url)) return;
    return original.call(this, data, unused, url);
  };
}

/**
 * عند الإقلاع: إن كان المخزّن يقول إننا انتقلنا إلى بصمة بعينها ولا نزال على أقدم منها، فالتحميل
 * جاء من نسخة مخزّنة قديمة.
 * @returns true إن لزم التصعيد (المسح الكامل مرة واحدة، بعد التأكيد).
 */
function reconcileAfterReload(): boolean {
  const target = readLocal(TARGET_KEY);
  if (!target) return false;

  if (!isNewerBuild(target, BUILD_ID)) {
    // وصلنا (أو تجاوزناه إلى أحدث): تُمسح العلامتان حتى يبقى المسار متاحاً للإصدار القادم.
    dropLocal(TARGET_KEY);
    dropLocal(HARD_KEY);
    return false;
  }

  if (readLocal(HARD_KEY)) {
    // صعّدنا مرة ولم ننجح: نمسح العلامات ونترك هذا الإصدار ساعة — لا حلقة إعادة تحميل.
    dropLocal(TARGET_KEY);
    dropLocal(HARD_KEY);
    writeLocal(GAVE_UP_KEY, `${target}|${Date.now()}`);
    return false;
  }
  return true;
}

/**
 * الـ hard refresh نيابةً عن المستخدم، مرة واحدة. هو يحذف كل الكاش ويلغي عامل الخدمة، فلا يجوز
 * إلا إذا أكّدت الاستضافة الآن أن لديها إصداراً أحدث: والشبكة مقطوعة كان سيترك التطبيق بلا نسخته
 * المحفوظة، والإصدار المسحوب (تراجعٌ في النشر) لا يستحق شيئاً.
 */
async function escalate(): Promise<void> {
  updating = true; // لا منارة ولا ترقية أثناء التأكيد
  const serverBuild = await fetchServerBuild(true);
  if (!serverBuild || !isNewerBuild(serverBuild, BUILD_ID)) {
    dropLocal(TARGET_KEY);
    dropLocal(HARD_KEY);
    updating = false;
    return;
  }
  writeLocal(HARD_KEY, '1');
  await purgeShell();
  markQuietLoad();
  window.location.reload();
}

/* --------------------------- الطبقة الثانية: المنارة --------------------------- */
async function checkForUpdate(): Promise<void> {
  if (updating || document.hidden || navigator.onLine === false) return;
  const serverBuild = await fetchServerBuild();
  if (!serverBuild || !isNewerBuild(serverBuild, BUILD_ID) || gaveUpRecently(serverBuild)) return;
  pendingTarget = serverBuild; // يُطبَّق عند التنقّل التالي، لا فوق ما يقرؤه الزائر الآن
}

/* --------------------- إضافة: حزم مفقودة بعد نشر (code-split) --------------------- */
function looksLikeStaleChunk(message: string): boolean {
  return /Failed to fetch dynamically imported module|error loading dynamically imported module|Importing a module script failed|Loading chunk .* failed|Loading CSS chunk|Unexpected token '<'|MIME type/i
    .test(message);
}

async function recoverFromStaleChunk(): Promise<void> {
  try {
    // حارس في sessionStorage: بناءٌ معطوب فعلاً يجب ألّا يتحول إلى حلقة لا تنتهي.
    if (window.sessionStorage.getItem(CHUNK_KEY)) return;
    window.sessionStorage.setItem(CHUNK_KEY, '1');
  } catch { /* التخزين محجوب — نُكمل بحذر */ }
  await purgeShell();
  window.location.reload();
}

/** يُستدعى بعد إقلاع ناجح: يمسح حارس التعافي حتى يبقى متاحاً للنشر القادم. */
export function markShellHealthy(): void {
  try { window.sessionStorage.removeItem(CHUNK_KEY); } catch { /* تجاهُل */ }
}

function installChunkRecovery(): void {
  window.addEventListener('vite:preloadError' as keyof WindowEventMap, ((event: Event) => {
    event.preventDefault();
    void recoverFromStaleChunk();
  }) as EventListener);

  window.addEventListener('error', (event) => {
    const target = event.target as HTMLElement | null;
    if (target && (target.tagName === 'SCRIPT' || target.tagName === 'LINK')) { void recoverFromStaleChunk(); return; }
    if (event.message && looksLikeStaleChunk(event.message)) void recoverFromStaleChunk();
  }, true);

  window.addEventListener('unhandledrejection', (event) => {
    const reason = (event as PromiseRejectionEvent).reason;
    const message = typeof reason === 'string' ? reason : String(reason?.message || '');
    if (looksLikeStaleChunk(message)) void recoverFromStaleChunk();
  });
}

/* ---------------------------------- التركيب ---------------------------------- */
/**
 * يُركَّب مرة واحدة عند الإقلاع. لا يفعل شيئاً خارج الإنتاج ولا خارج المتصفح ولا للزواحف.
 * `chunkRecovery: false` لمن عنده وحدة تعافٍ قائمة من الحزم المفقودة، فلا تُركَّب مرتين.
 */
export function installAppUpdate(options: { chunkRecovery?: boolean } = {}): void {
  if (installed || typeof window === 'undefined') return;
  installed = true;

  // بصمة هذه الحزمة لـ boot.js: التطبيق يعمل، فلا يعيد الصفحة حين يتبدّل عامل الخدمة بعد النشر.
  (window as unknown as { __APP_BUILD_ID__?: string }).__APP_BUILD_ID__ = BUILD_ID;

  if (options.chunkRecovery !== false) {
    installChunkRecovery();
    window.addEventListener('load', () => markShellHealthy());
  }

  if (!isProduction()) return;

  // زاحف بحثٍ أو إعلانات يلتقط الصفحة كما هي: لا منارة ولا تحميل كامل يقطع لقطته.
  if (isCrawler()) return;

  // وصلت الصفحة قديمةً بعد ترقية: تصعيدٌ واحد بعد التأكيد (`updating` يوقف المنارة خلاله).
  if (reconcileAfterReload()) void escalate();

  watchActivity();
  installNavigationUpgrade();

  // تبويب عاد من الـ bfcache: كودٌ قديم يستأنف من الذاكرة بلا شبكة ولا أي حدث آخر.
  window.addEventListener('pageshow', (event) => {
    if ((event as PageTransitionEvent).persisted) void checkForUpdate();
  });

  // العودة إلى التبويب.
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) void checkForUpdate();
  });

  // شبكة أمان بطيئة للتبويب المتروك مفتوحاً أياماً.
  window.setInterval(() => { void checkForUpdate(); }, POLL_MS);

  // فحص أول بعد الإقلاع: التبويب قد يكون فُتح من نسخة مخزّنة.
  window.setTimeout(() => { void checkForUpdate(); }, 5_000);
}

export default installAppUpdate;
