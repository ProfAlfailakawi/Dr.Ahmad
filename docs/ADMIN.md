# لوحة الإدارة

يستخدمها **شخصٌ واحد**: مالك الموقع. لا فِرق، ولا حسابات مستخدمين، ولا مقارنة
بين أشخاص. كل قرارٍ في تصميمها ينبع من هذا.

## الدخول والحدود

- المسار `/admin` بمصادقة Firebase وادّعاء مخصّص `admin: true`.
- الصفحة `noindex, nofollow`.
- كل نداءٍ إداريّ إلى `server.mjs` يتحقّق من الرمز ومن الادّعاء قبل أي عمل.

## مصدر التبويبات

`src/components/admin/admin-navigation.ts` هو **السجل الوحيد** للمجالات والشاشات
والروابط العميقة. لا تُعرَّف قائمة تبويبات في مكانٍ آخر حتى لا تتباعد القائمة عن
الـURL أو عن ما يُرسَم فعلاً.

## المجالات

| المجال | الشاشات |
| --- | --- |
| النظام | غرفة القيادة · مراقب الإنتاج · صحة المحتوى · المختبر |
| الإنتاج والنشر | استوديو النشر · التصاميم · التغريدات · الصور · الإطلاق |
| الصوت | قافلة الصوت · إنتاج البودكاست · الحوار اليدوي · مكتبة الصوت · النطق |
| المكتبة | المقالات · الكتب · الأبحاث · الإعلام · اللقاءات · السيرة |
| الجمهور | الرسائل · مساعد واتساب · رسائل البوت · التحليلات |

## قياس الاستخدام

انظر [ANALYTICS.md](ANALYTICS.md). باختصار: أحداثٌ **دلالية** لا نقرات، ومعرّفات
عناصر لا نصوص، وتعطيلٌ بزرّ واحد، ومدّة احتفاظٍ محدودة، وتصنيفٌ يقترح ولا يقرّر:
لا تُحذف أداةٌ ولا تُخفى ولا تُدمج تلقائياً.

## قواعد عدم الكسر

- لا تُحذف ميزةٌ لتقليل الزحام؛ تُنقل تحت بابٍ أو مرحلةٍ أو كشفٍ تدريجي.
- أي شاشةٍ جديدة تُسجَّل مرةً واحدة في `admin-navigation.ts` ثم تُضاف إلى خريطة
  العرض في `Admin.tsx`.
- القياس لا يعطّل العمل أبداً: فشل التسجيل يُبتلع صامتاً.

## Notification privacy

Pushes to the owner's phone and browser (APNs, FCM data messages shown by `public/sw.js`, and the in-panel local notification in `src/pages/Admin.tsx`) carry words only. No sender name, topic, message text or email appears in any push; the full detail stays in the admin inbox behind login. Sources: `src/server/admin-communications.mjs` (`SITE_MESSAGE_PUSH`, `NEW_SUBSCRIBER_PUSH`). Test: `npm run test:admin-push-privacy`.

| Event | Title | Body | Route / tag (unchanged) |
|---|---|---|---|
| New site message | رسالة جديدة في الموقع | افتح لوحة التحكم | `/admin?tab=inbox`, `site-message-<id>` |
| New newsletter subscriber | مشترك جديد في النشرة | افتح لوحة التحكم | `/admin?tab=inbox`, `newsletter-subscriber-<hash>` |
| Test push (PUT /api/admin/push) | اختبار الإشعارات ✓ | fixed text, no data | `admin-push-test` |

Owner emails (Resend) are not push and were not changed.
