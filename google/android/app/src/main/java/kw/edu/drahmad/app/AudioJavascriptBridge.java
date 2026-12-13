package kw.edu.drahmad.app;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import androidx.core.content.ContextCompat;
import org.json.JSONException;
import org.json.JSONObject;
import java.lang.ref.WeakReference;

/** Narrow JS interface; it accepts only state data and fixed media commands. */
public final class AudioJavascriptBridge {
    private static final int REQUEST_NOTIFICATIONS = 6202;
    private final WeakReference<Activity> activity;
    private final WeakReference<WebView> webView;

    AudioJavascriptBridge(Activity activity, WebView webView) {
        this.activity = new WeakReference<>(activity);
        this.webView = new WeakReference<>(webView);
    }

    @JavascriptInterface public void publish(String raw) {
        Activity current = activity.get();
        if (current == null || !trustedOrigin()) return;
        try {
            if (raw == null || raw.length() > 4096) return;
            JSONObject data = new JSONObject(raw);
            if (data.optInt("v", 0) != 1) return;
            AudioMediaService.update(current, data);
        } catch (JSONException | RuntimeException ignored) { }
    }

    @JavascriptInterface public boolean notificationsEnabled() {
        Activity current = activity.get();
        if (current == null || Build.VERSION.SDK_INT < 33) return true;
        return ContextCompat.checkSelfPermission(current, Manifest.permission.POST_NOTIFICATIONS)
                == PackageManager.PERMISSION_GRANTED;
    }

    @JavascriptInterface public boolean shouldAskNotificationPermission() {
        Activity current = activity.get();
        return current != null && Build.VERSION.SDK_INT >= 33
                && !current.getPreferences(Context.MODE_PRIVATE).getBoolean("audio.notificationPermissionAsked", false);
    }

    @JavascriptInterface public void requestNotifications() {
        Activity current = activity.get();
        if (current == null || !trustedOrigin() || Build.VERSION.SDK_INT < 33 || notificationsEnabled()) return;
        boolean asked = current.getPreferences(Context.MODE_PRIVATE).getBoolean("audio.notificationPermissionAsked", false);
        if (asked) return;
        current.getPreferences(Context.MODE_PRIVATE).edit().putBoolean("audio.notificationPermissionAsked", true).apply();
        current.runOnUiThread(() -> current.requestPermissions(
                new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQUEST_NOTIFICATIONS));
    }

    private boolean trustedOrigin() {
        WebView current = webView.get();
        if (current == null) return false;
        String url = current.getUrl();
        Uri uri = url == null ? null : Uri.parse(url);
        if (uri == null || !"https".equalsIgnoreCase(uri.getScheme())) return false;
        String host = uri.getHost() == null ? "" : uri.getHost().toLowerCase();
        return "dr-alfailakawi.com".equals(host) || host.endsWith(".dr-alfailakawi.com");
    }
}
