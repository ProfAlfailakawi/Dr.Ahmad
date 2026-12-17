package kw.edu.drahmad.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** A new day: the widgets are drawn again. */
public final class DrWidgetAlarm extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        DrWidgets.redraw(context);
    }
}
