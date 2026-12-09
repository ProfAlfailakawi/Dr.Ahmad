(function () {
  'use strict';

  var canonicalHost = 'dr-alfailakawi.com';
  var legacyHosts = {
    'www.dr-alfailakawi.com': true,
    'dr-alfailakawi.web.app': true,
    'dr-alfailakawi.firebaseapp.com': true,
  };
  var host = window.location.hostname.toLowerCase();
  if (legacyHosts[host] || (host === canonicalHost && window.location.protocol !== 'https:')) {
    window.location.replace('https://' + canonicalHost + window.location.pathname + window.location.search + window.location.hash);
    return;
  }

  /* ---------- السمة: «تلقائي» هو الأصل ----------
     بلا اختيار صريح يتبع الموقع مظهر الجهاز (prefers-color-scheme) ويتغيّر معه حيّا؛ وللزائر أن
     يختار من «المظهر»: تلقائي أو نهاري أو ليلي. هنا وحده يُقرأ مظهر الجهاز.
     هذا الملف يُحمَّل في <head> بلا defer/async، فيُنفَّذ قبل أوّل رسمٍ للصفحة: الصنف `dark`
     يوضع على <html> قبل ظهور أيّ بكسل فلا يومض الوضع الخاطئ.
     (سياسة CSP تمنع السكربتات المضمّنة، فهذا الملف الخارجي بديلها المكافئ.)

     المفتاح `theme-choice` (light أو dark) هو الاختيار الصريح الوحيد. والمفتاح القديم `theme`:
     ترحيلٌ لمرّة واحدة يحترم من سبق أن اختار الليل بالزر (القيمة 'dark' آنذاك)، ثم لا يُقرأ بعد
     ذلك أبداً؛ فقيمٌ كُتبت فيه آليّاً من نسخةٍ سابقة (تتبّع الجهاز) لا تُعدّ اختياراً. */
  var THEME_CHOICE_KEY = 'theme-choice';
  var THEME_LEGACY_KEY = 'theme';
  var THEME_MIGRATED_KEY = 'theme-choice-migrated';

  try {
    if (!localStorage.getItem(THEME_CHOICE_KEY) && !localStorage.getItem(THEME_MIGRATED_KEY)) {
      if (localStorage.getItem(THEME_LEGACY_KEY) === 'dark') localStorage.setItem(THEME_CHOICE_KEY, 'dark');
      localStorage.setItem(THEME_MIGRATED_KEY, '1');
    }
  } catch (error) { /* التخزين المحلي اختياري */ }

  function readThemeChoice() {
    try {
      var choice = localStorage.getItem(THEME_CHOICE_KEY);
      if (choice === 'dark' || choice === 'light') return choice;
    } catch (error) { /* التخزين المحلي اختياري */ }
    return null;
  }

  function applyTheme(dark) {
    document.documentElement.classList.toggle('dark', dark);
    /* شريط المتصفح على الجوّال يتبع السمة نفسها فلا يبقى فاتحاً فوق صفحةٍ ليلية. */
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', dark ? '#111215' : '#FCFCFA');
  }

  /* بلا اختيارٍ صريح يتبع الموقع مظهر الجهاز (فاتح/داكن) ويتغيّر معه حيّاً؛
     الاختيار الصريح بالزر يبقى غالباً ومحفوظاً. */
  var deviceDark = null;
  try { deviceDark = window.matchMedia('(prefers-color-scheme: dark)'); } catch (error) { /* قديم */ }
  function resolveDark() {
    var choice = readThemeChoice();
    if (choice) return choice === 'dark';
    return !!(deviceDark && deviceDark.matches);
  }
  applyTheme(resolveDark());
  /* الواجهة (src/lib/theme-pref.ts) تسأل عن مظهر الجهاز من هنا حين يختار الزائر «تلقائي». */
  window.__deviceDark = function () { return !!(deviceDark && deviceDark.matches); };
  if (deviceDark) {
    var onDeviceChange = function () {
      if (readThemeChoice()) return;
      if (document.documentElement.classList.contains('reader-paper')) return;
      var dark = resolveDark();
      applyTheme(dark);
      try { window.dispatchEvent(new CustomEvent('reader:theme-changed', { detail: { dark: dark } })); } catch (error) { /* noop */ }
    };
    if (deviceDark.addEventListener) deviceDark.addEventListener('change', onDeviceChange);
    else if (deviceDark.addListener) deviceDark.addListener(onDeviceChange);
  }

  var html = document.documentElement;
  html.classList.add('js');

  /* زواحف البحث والإعلانات (Googlebot، وMediapartners-Google الذي يراجع AdSense، وغيرهما) تأخذ
     لقطتها في الثواني الأولى، فكانت تلقى العلامة وحدها على صفحةٍ خالية فتحكم بأن الموقع معطّل.
     لها من أوّل رسمةٍ النصُّ الثابت نفسه الذي يراه الزائر، بلا افتتاحية، حتى يُركَّب React فيحلّ
     محلّه (boot.css). المحتوى واحدٌ للزائر والزاحف؛ لا يفترقان إلا في حركة الافتتاحية. */
  var crawler = false;
  try {
    crawler = /Googlebot|Mediapartners-Google|AdsBot-Google|Google-InspectionTool|GoogleOther|Storebot-Google|APIs-Google|FeedFetcher-Google|bingbot|BingPreview|DuckDuckBot|YandexBot|Baiduspider|Applebot|PetalBot|facebookexternalhit|Twitterbot|LinkedInBot|Slackbot|Discordbot|TelegramBot/i
      .test(String(navigator.userAgent || ''));
  } catch (error) { /* بلا navigator: زائرٌ عادي */ }
  if (crawler) html.classList.add('is-crawler');
  /* شريط التبويب الزجاجي (glisse): الانكسار أثقل ما يكون على Chrome أندرويد، فيُطفأ هناك ويبقى الزجاج. */
  if (/Android/i.test(navigator.userAgent)) html.setAttribute('data-glisse-refraction', 'off');

  // A service-worker/build update can reload during startup. Keep that reload
  // from replaying the opening, while ordinary visits still get one opening.
  var skipSplash = false;
  try {
    var navigation = performance.getEntriesByType('navigation')[0];
    var lastSplashAt = Number(sessionStorage.getItem('boot:splash-at') || 0);
    skipSplash = !!navigation && navigation.type === 'reload' &&
      lastSplashAt > 0 && Date.now() - lastSplashAt < 15000;
    /* التحديث الصامت (src/lib/app-update.ts) نقل الزائر إلى الإصدار الجديد عند تنقّله: لا تُعاد
       الافتتاحية، وتُحسب كأنها عُرضت الآن فلا تعيدها إعادةُ تحميل عامل الخدمة التي قد تليها. */
    var quietAt = Number(sessionStorage.getItem('app-update:quiet') || 0);
    if (quietAt) {
      sessionStorage.removeItem('app-update:quiet');
      if (Date.now() - quietAt < 15000) {
        skipSplash = true;
        sessionStorage.setItem('boot:splash-at', String(Date.now()));
        /* الصفحة جاءت بالحزمة الجديدة من الشبكة، فلا حاجة لإعادة تحميلٍ ثانية حين يتبدّل
           عامل الخدمة بعدها بلحظات (reloadWhenIdle أدناه يحترم هذه العلامة عشر ثوانٍ). */
        sessionStorage.setItem('sw-controller-reload-at', String(Date.now()));
      }
    }
    if (!skipSplash) sessionStorage.setItem('boot:splash-at', String(Date.now()));
  } catch (error) { /* Storage is optional; the normal opening still works. */ }
  if (crawler) skipSplash = true;
  if (skipSplash) html.classList.add('skip-boot-splash');

  /* ---------- تسليم الافتتاحية إلى React ----------
     العلامة الكوفية مرسومةٌ في index.html نفسه فتظهر مع أوّل بكسل. حين
     يُركّب React يضع `data-app-ready` على <html>، فنُلاشيها 300ms ثم نزيلها:
     تسليمٌ بلا قفزةٍ ولا وميض. (main.tsx ينقلها خارج #root قبل التركيب كي
     لا يمسحها React فجأةً بلا تلاشٍ.)

     ولا تحبس الواجهة أبداً: إن تأخّر التركيب أُزيلت بعد 12s، وفي اللحظة
     نفسها تكشف مهلةُ الإقلاع الصفحةَ الثابتة (بنزع الصنف `js`). كانت المهلة
     20s فتبقى الشاشة خاليةً ثماني ثوانٍ بين الشبكتين، وهذا ما تراه الزواحف
     معطّلاً؛ فصارتا معاً، والصفحة الثابتة تغيب متى رُكِّب React ولو متأخراً. */
  var splashRemoved = false;
  // The head script runs before the splash is parsed. Start its visible hold
  // once the document is ready, so slow assets cannot consume the whole hold.
  var splashShownAt = null;
  document.addEventListener('DOMContentLoaded', function () {
    splashShownAt = Date.now();
    if (skipSplash) dismissBootSplash(true);
    else if (html.hasAttribute('data-app-ready')) dismissBootSplash(false);
  }, { once: true });
  /* حدٌّ أدنى للبقاء على الشاشة. الكشف خليةً خليةً ينتهي عند ‎880ms تقريباً،
     وكان التسليم يجري لحظة ظهور `data-app-ready` بلا انتظار: على كاشٍ دافئ
     يُركَّب React خلال ‎300ms فتُنتزع العلامة وهي ثلثُ مرسومة — فلا يرى
     الزائر علامةً بل شكلاً عابراً، وهو أسوأ من غياب الافتتاحية أصلاً.
     ‎1800ms تُكمل الرسم وتترك مهلةً حقيقيةً لقراءته قبل التلاشي. */
  var SPLASH_MIN_MS = 1800;
  var SPLASH_MIN_REDUCED_MS = 1000;
  function splashHoldRemaining() {
    var reduced = false;
    try {
      reduced = typeof window.matchMedia === 'function' &&
        window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    } catch (error) { /* بلا matchMedia: يُؤخَذ الحدّ الكامل */ }
    var floor = reduced ? SPLASH_MIN_REDUCED_MS : SPLASH_MIN_MS;
    return Math.max(0, floor - (Date.now() - (splashShownAt || Date.now())));
  }
  function removeBootSplash(immediate) {
    var splash = document.getElementById('boot-splash');
    if (!splash) return;
    if (immediate) { splash.remove(); return; }
    splash.classList.add('is-leaving');
    window.setTimeout(function () { splash.remove(); }, 360);
  }
  function dismissBootSplash(immediate) {
    if (splashRemoved) return;
    if (!immediate && splashShownAt === null) return;
    if (!document.getElementById('boot-splash')) return;
    splashRemoved = true;
    /* `immediate` هو شبكة الأمان (12s أو تطبيقٌ جاهزٌ سلفاً): تُنفَّذ بلا مهلة. */
    if (immediate) { removeBootSplash(true); return; }
    var wait = splashHoldRemaining();
    if (wait === 0) { removeBootSplash(false); return; }
    window.setTimeout(function () { removeBootSplash(false); }, wait);
  }
  if (html.hasAttribute('data-app-ready')) dismissBootSplash(false);
  else {
    try {
      var appReadyObserver = new MutationObserver(function () {
        if (!html.hasAttribute('data-app-ready')) return;
        appReadyObserver.disconnect();
        dismissBootSplash(false);
      });
      appReadyObserver.observe(html, { attributes: true, attributeFilter: ['data-app-ready'] });
    } catch (error) { /* بلا مراقب: مهلة الأمان أدناه تكفي */ }
  }
  window.setTimeout(function () { dismissBootSplash(true); }, 12000);

  window.__appBootFallbackTimer = window.setTimeout(function () {
    var root = document.getElementById('root');
    var appRendered = html.hasAttribute('data-app-ready') || (root && root.childElementCount > 0);
    if (!appRendered) html.classList.remove('js');
  }, 12000);

  if (!('serviceWorker' in navigator)) return;
  if (location.hostname.includes('ais-dev-') || location.hostname.includes('localhost') || location.hostname.includes('127.0.0.1')) {
    navigator.serviceWorker.getRegistrations().then(function (registrations) {
      registrations.forEach(function (registration) { registration.unregister(); });
    });
    if ('caches' in window) caches.keys().then(function (keys) { keys.forEach(function (key) { caches.delete(key); }); });
    return;
  }
  if (location.protocol !== 'https:') return;

  var hadServiceWorkerController = !!navigator.serviceWorker.controller;
  if (hadServiceWorkerController) {
    // لا إعادة تحميل فوق عملٍ جارٍ: التوليد في الاستوديو يعلّم الجذر aria-busy،
    // فيُؤجَّل التبديل إلى الإصدار الجديد حتى تنتهي العملية (كانت الصفحة تُعاد
    // بعد ٢٠–٣٠ ثانية من «ولّد من الصفر» فيضيع التقدم كله).
    var pageBusy = function () {
      try { return html.getAttribute('aria-busy') === 'true'; } catch (error) { return false; }
    };
    var reloadWhenIdle = function () {
      if (pageBusy()) { window.setTimeout(reloadWhenIdle, 4000); return; }
      var now = Date.now();
      var lastReload = 0;
      try { lastReload = Number(sessionStorage.getItem('sw-controller-reload-at') || 0); } catch (error) {}
      if (now - lastReload < 10000) return;
      try { sessionStorage.setItem('sw-controller-reload-at', String(now)); } catch (error) {}
      location.reload();
    };
    /* يتبدّل عامل الخدمة بعد كل نشر (نحو عشر مرات يومياً)، وكانت كل صفحة مفتوحة تُعاد عندها
       تلقائياً بعد ثوانٍ من فتحها. والتطبيق إن كان يعمل فلا حاجة لذلك: الصفحة تُجلب من الشبكة
       أولاً فهي على أحدث إصدار غالباً، وإن كانت أقدم فالتحديث الصامت (src/lib/app-update.ts)
       يأتي بالجديد مع نقرة الزائر التالية — لا تُعاد صفحةٌ يقرؤها أحد. تبقى إعادة التحميل
       للتعافي فقط: حين لم تبدأ حزمة التطبيق أصلاً (لم تكتب بصمتها __APP_BUILD_ID__). */
    var onControllerChange = function () {
      var appRunning = false;
      try { appRunning = typeof window.__APP_BUILD_ID__ === 'string' && window.__APP_BUILD_ID__ !== ''; } catch (error) {}
      if (!appRunning) reloadWhenIdle();
    };
    navigator.serviceWorker.addEventListener('controllerchange', onControllerChange);
  }
  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { updateViaCache: 'none' }).then(function (registration) {
      // لا نعتمد على دورة التحقق الدورية للمتصفح: افحص إصدار الخدمة عند كل فتح.
      // إذا وُجد إصدار جديد فـ skipWaiting + clients.claim في sw.js يستبدلانه فوراً،
      // وcontrollerchange أعلاه لا يعيد الصفحة إلا إن لم يبدأ التطبيق (تعافٍ).
      registration.update().catch(function () {});
    }).catch(function () {});
  });
})();
