# Android audio notification — Dr. Ahmad

The Android app now starts a `MediaSession` and a `mediaPlayback` foreground service only after the person starts article audio or the radio. The MediaStyle controls route play/pause, ±15 seconds, next article (when present), and the sleep timer back to the current WebView player. The radio follows its scheduled playlist, so it has no skip-next action. Playback itself remains the existing HTML audio element in the WebView; if Android kills the app process, that player cannot continue.

**Lock-screen public version:** “لديك تحديث · تشغيل الصوت” / “You have an update · Audio playback”. Neither article title nor radio title is copied into the notification. The notification channel is low importance, silent and without vibration. On Android 13+, the app asks once, at the first user-started playback, after an in-app explanation. It declares `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`, and `FOREGROUND_SERVICE_MEDIA_PLAYBACK`; the latter is used only while user-started audio is active.

Android platform behavior checked 2026-12-13: [background playback with MediaSessionService](https://developer.android.com/media/media3/session/background-playback) and [foreground service types](https://developer.android.com/develop/background-work/services/fgs/service-types). This app uses the platform `MediaSession` because audio stays in the existing WebView; the service does not fetch or start audio itself.

No FCM delivery is involved. Device rendering, lock screen behavior, notification permission acceptance/denial, background WebView throttling, and real screen-off playback still require device validation. Rolling back this PR restores versionCode 4 and removes the media service and bridge.
