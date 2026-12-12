# Android audio notification — Dr. Ahmad

The Android shell currently has no media notification. `LiveKit` is linked but does not start playback or create a card. The iPhone audio controls require a native Android `MediaSession` and `MediaStyle` notification whose playback and skip actions still work in the background. That integration is pending; there is no claim of working background playback.

No lock-screen audio title is sent by this PR. No Android device or FCM delivery was tested. Rolling back this PR removes the unused shared module.
