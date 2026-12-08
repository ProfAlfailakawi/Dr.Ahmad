# د. أحمد الفيلكاوي على macOS

تطبيق macOS مستقل بواجهة SwiftUI للمقالات والكتب والأبحاث والبحث، مع WebKit للتفاصيل والموقع. تقرأ الواجهة البيانات المنشورة من الموقع عبر `window.__nativeData.snapshot()` الموجود سلفاً في تطبيق iOS؛ لا تنشئ مصدر محتوى ثانياً. تستخدم أيقونة iOS نفسها بعد تحويلها إلى صيغة Mac من دون تغيير الرسم.

للبناء: `xcodebuild -project apple/macos/DrMac.xcodeproj -scheme DrMac -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build`.
