package kw.edu.drahmad.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.webkit.WebView;
import java.lang.ref.WeakReference;
import androidx.core.app.NotificationManagerCompat;
import org.json.JSONObject;

/** Keeps the page's user-started audio alive and exposes system MediaSession controls. */
public final class AudioMediaService extends Service {
    private static final String CHANNEL = "native_audio_playback";
    private static final int NOTIFICATION_ID = 6201;
    private static final String UPDATE = "kw.edu.drahmad.audio.UPDATE";
    private static final String STOP = "kw.edu.drahmad.audio.STOP";
    private static final String COMMAND = "kw.edu.drahmad.audio.COMMAND";
    private static volatile WeakReference<WebView> webView = new WeakReference<>(null);
    private static volatile boolean active;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private MediaSession session;
    private String source = "article";
    private boolean playing;
    private boolean hasNext;
    private boolean english;
    private long durationMs;
    private long positionMs;
    private long positionAtElapsed;
    private long lastNotificationAt;
    private String itemKey = "";
    private int sleepStep;
    private Runnable sleepStop;
    private Runnable pauseStop;

    public static void attachWebView(WebView view) { webView = new WeakReference<>(view); }
    public static boolean isActive() { return active; }

    public static void update(Context context, JSONObject data) {
        String op = data.optString("op", "");
        Intent intent = new Intent(context, AudioMediaService.class);
        if ("close".equals(op) || "end".equals(op)) {
            intent.setAction(STOP);
            if (active) context.startService(intent);
            return;
        }
        if (!"state".equals(op)) return;
        boolean wantsPlayback = data.optBoolean("playing", false);
        if (!active && !wantsPlayback) return;
        intent.setAction(UPDATE);
        intent.putExtra("source", data.optString("source", "article"));
        intent.putExtra("duration", data.optDouble("duration", 0));
        intent.putExtra("position", data.optDouble("position", 0));
        intent.putExtra("playing", wantsPlayback);
        intent.putExtra("next", data.optBoolean("supportsNext", false));
        intent.putExtra("english", data.optBoolean("english", false));
        intent.putExtra("itemKey", data.optString("id", "").substring(0, Math.min(160, data.optString("id", "").length())));
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent);
        else context.startService(intent);
    }

    public static void command(Context context, String command, String commandSource) {
        if (!("toggle".equals(command) || "pause".equals(command) || "back".equals(command)
                || "forward".equals(command) || "next".equals(command) || "sleep".equals(command))) return;
        Intent intent = new Intent(context, AudioMediaService.class).setAction(COMMAND)
                .putExtra("command", command).putExtra("source", commandSource);
        if (active) context.startService(intent);
    }

    @Override public void onCreate() {
        super.onCreate();
        ensureChannel();
        session = new MediaSession(this, "DrAhmadAudio");
        session.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS | MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS);
        session.setCallback(new MediaSession.Callback() {
            @Override public void onPlay() { dispatch("toggle", source); }
            @Override public void onPause() { dispatch("pause", source); }
            @Override public void onStop() { dispatch("pause", source); }
            @Override public void onRewind() { dispatch("back", source); }
            @Override public void onFastForward() { dispatch("forward", source); }
            @Override public void onSkipToNext() { if (hasNext) dispatch("next", source); }
        }, handler);
        session.setActive(true);
        active = true;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) { stopPlaybackCard(); return START_NOT_STICKY; }
        if (COMMAND.equals(intent.getAction())) {
            String command = intent.getStringExtra("command");
            String commandSource = intent.getStringExtra("source");
            if ("sleep".equals(command)) cycleSleepTimer();
            else dispatch(command, commandSource);
            return START_NOT_STICKY;
        }
        if (!UPDATE.equals(intent.getAction())) return START_NOT_STICKY;
        String previousSource = source;
        String previousItemKey = itemKey;
        boolean previouslyPlaying = playing;
        source = safeSource(intent.getStringExtra("source"));
        itemKey = safeItemKey(intent.getStringExtra("itemKey"));
        durationMs = secondsToMillis(intent.getDoubleExtra("duration", 0));
        positionMs = Math.min(durationMs, secondsToMillis(intent.getDoubleExtra("position", 0)));
        positionAtElapsed = SystemClock.elapsedRealtime();
        playing = intent.getBooleanExtra("playing", false);
        hasNext = intent.getBooleanExtra("next", false);
        english = intent.getBooleanExtra("english", false);
        if (pauseStop != null) handler.removeCallbacks(pauseStop);
        if (!playing) {
            pauseStop = this::stopPlaybackCard;
            handler.postDelayed(pauseStop, 15 * 60_000L);
        }
        if (sleepStep == 4 && (!itemKey.equals(previousItemKey) || !source.equals(previousSource))) {
            if (sleepStop != null) handler.removeCallbacks(sleepStop);
            sleepStop = () -> dispatch("pause", source);
            handler.postDelayed(sleepStop, Math.max(1_000L, durationMs - currentPosition()));
        }
        session.setMetadata(new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, "تشغيل الصوت")
                .putString(MediaMetadata.METADATA_KEY_ARTIST, "موقع الدكتور أحمد")
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .build());
        long actions = PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_PLAY_PAUSE
                | PlaybackState.ACTION_REWIND | PlaybackState.ACTION_FAST_FORWARD;
        if (hasNext) actions |= PlaybackState.ACTION_SKIP_TO_NEXT;
        session.setPlaybackState(new PlaybackState.Builder().setActions(actions)
                .setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED,
                        positionMs, playing ? 1f : 0f, SystemClock.elapsedRealtime()).build());
        long elapsed = SystemClock.elapsedRealtime();
        boolean stateChanged = previouslyPlaying != playing || !itemKey.equals(previousItemKey)
                || !source.equals(previousSource);
        if (!stateChanged && elapsed - lastNotificationAt < 5_000L) return START_NOT_STICKY;
        Notification notification = buildNotification();
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        } else {
            startForeground(NOTIFICATION_ID, notification);
        }
        lastNotificationAt = elapsed;
        return START_NOT_STICKY;
    }

    private Notification buildNotification() {
        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(this, CHANNEL) : new Notification.Builder(this);
        Notification.Builder publicVersion = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(this, CHANNEL) : new Notification.Builder(this);
        builder
                .setSmallIcon(R.drawable.ic_stat_audio)
                .setContentTitle(english ? "Audio playback" : "تشغيل الصوت")
                .setContentText(sleepLabel())
                .setCategory(Notification.CATEGORY_TRANSPORT)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setOngoing(playing)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setPublicVersion(publicVersion
                        .setSmallIcon(R.drawable.ic_stat_audio)
                        .setContentTitle(english ? "You have an update" : "لديك تحديث")
                        .setContentText(english ? "Audio playback" : "تشغيل الصوت")
                        .setVisibility(Notification.VISIBILITY_PUBLIC).build());
        builder.addAction(action("back", english ? "Back 15 seconds" : "رجوع 15 ثانية", android.R.drawable.ic_media_rew));
        builder.addAction(action(playing ? "pause" : "toggle", playing ? (english ? "Pause" : "إيقاف مؤقت") : (english ? "Play" : "تشغيل"),
                playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play));
        builder.addAction(action("forward", english ? "Forward 15 seconds" : "تقديم 15 ثانية", android.R.drawable.ic_media_ff));
        if (hasNext) builder.addAction(action("next", english ? "Next" : "التالي", android.R.drawable.ic_media_next));
        builder.addAction(action("sleep", english ? "Sleep timer" : "مؤقت النوم", android.R.drawable.ic_lock_idle_alarm));
        builder.setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken())
                .setShowActionsInCompactView(0, 1, 2));
        if (playing && positionMs < durationMs) {
            builder.setWhen(System.currentTimeMillis() - positionMs).setUsesChronometer(true);
        }
        return builder.build();
    }

    private Notification.Action action(String command, String label, int icon) {
        Intent intent = new Intent(this, AudioCommandReceiver.class).setAction("kw.edu.drahmad.audio." + command)
                .putExtra("command", command).putExtra("source", source);
        PendingIntent pending = PendingIntent.getBroadcast(this, command.hashCode(), intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Action.Builder(icon, label, pending).build();
    }

    private void cycleSleepTimer() {
        sleepStep = (sleepStep + 1) % 5;
        if (sleepStop != null) handler.removeCallbacks(sleepStop);
        if (sleepStep > 0) {
            long delay = sleepStep == 1 ? 15 * 60_000L
                    : sleepStep == 2 ? 30 * 60_000L
                    : sleepStep == 3 ? 60 * 60_000L
                    : Math.max(1_000L, durationMs - currentPosition());
            sleepStop = () -> dispatch("pause", source);
            handler.postDelayed(sleepStop, delay);
        }
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)
                == android.content.pm.PackageManager.PERMISSION_GRANTED) {
            NotificationManagerCompat.from(this).notify(NOTIFICATION_ID, buildNotification());
        }
    }

    private String sleepLabel() {
        if (sleepStep == 0) return english ? "Audio is playing" : "الاستماع مستمر";
        if (sleepStep == 4) return english ? "Stops at end of this item" : "يتوقف عند نهاية المقطع";
        int minutes = sleepStep == 1 ? 15 : sleepStep == 2 ? 30 : 60;
        return english ? "Sleep timer: " + minutes + " min" : "مؤقت النوم: " + minutes + " دقيقة";
    }

    private long currentPosition() {
        return playing ? Math.min(durationMs, positionMs + SystemClock.elapsedRealtime() - positionAtElapsed) : positionMs;
    }

    private void dispatch(String command, String commandSource) {
        WebView current = webView.get();
        String safeCommand = command == null ? "" : command;
        String safeSource = safeSource(commandSource);
        if (!("toggle".equals(safeCommand) || "pause".equals(safeCommand) || "back".equals(safeCommand)
                || "forward".equals(safeCommand) || "next".equals(safeCommand))) return;
        if (current != null) current.post(() -> current.evaluateJavascript(
                "window.__nativeAudio&&window.__nativeAudio.command('" + safeCommand + "','" + safeSource + "')", null));
    }

    private void stopPlaybackCard() {
        if (sleepStop != null) handler.removeCallbacks(sleepStop);
        if (pauseStop != null) handler.removeCallbacks(pauseStop);
        if (session != null) { session.setActive(false); session.release(); session = null; }
        active = false;
        stopForeground(true);
        stopSelf();
    }

    private void ensureChannel() {
        NotificationManager manager = getSystemService(NotificationManager.class);
        if (manager == null || Build.VERSION.SDK_INT < 26) return;
        NotificationChannel channel = new NotificationChannel(CHANNEL, "Audio playback · تشغيل الصوت", NotificationManager.IMPORTANCE_LOW);
        channel.setSound(null, null);
        channel.enableVibration(false);
        manager.createNotificationChannel(channel);
    }

    private static long secondsToMillis(double value) {
        return Double.isFinite(value) && value >= 0 && value <= 21600 ? Math.round(value * 1000) : 0;
    }

    private static String safeItemKey(String value) {
        if (value == null || value.length() > 160 || !value.matches("[\\p{L}\\p{N}._%~-]*")) return "";
        return value;
    }

    private static String safeSource(String value) { return "radio".equals(value) ? "radio" : "article"; }
    @Override public void onDestroy() { active = false; if (session != null) { session.release(); session = null; } super.onDestroy(); }
    @Override public IBinder onBind(Intent intent) { return null; }
}
