package kw.edu.drahmad.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Notification actions are an allowlisted bridge to the active media session. */
public final class AudioCommandReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String command = intent.getStringExtra("command");
        String source = intent.getStringExtra("source");
        AudioMediaService.command(context, command, source);
    }
}
