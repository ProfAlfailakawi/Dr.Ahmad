package kw.edu.drahmad.app;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;
import android.view.View;
import android.widget.RemoteViews;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;

/**
 * The three widgets: today's article, the newest episode and the day's category. They read one public file, kept in the
 * app's own storage; nothing about the person is sent, and a tap only opens the app. A failed request keeps the last copy.
 */
public class DrWidgets extends AppWidgetProvider {
    static final String FEED = "https://dr-alfailakawi.com/widget/feed.json";
    private static final int JOB_NOW = 0x647201, JOB_PERIODIC = 0x647202;
    private static final long SIX_HOURS = 6L * 60 * 60 * 1000;
    private static final Class<?>[] PROVIDERS = {DrTodayWidget.class, DrEpisodeWidget.class, DrCategoryWidget.class};
    private static final int[][] SIDE = {{R.id.dw_side0, R.id.dw_side_text0}, {R.id.dw_side1, R.id.dw_side_text1}};
    private static final int[][] BELOW = {{R.id.dw_below0, R.id.dw_below_text0}, {R.id.dw_below1, R.id.dw_below_text1}, {R.id.dw_below2, R.id.dw_below_text2}};

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        redraw(context);
        opened(context);
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        redraw(context);
    }

    @Override
    public void onDisabled(Context context) {
        if (placed(context)) return;
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs != null) {
            jobs.cancel(JOB_NOW);
            jobs.cancel(JOB_PERIODIC);
        }
    }

    private static int[] ids(Context context, Class<?> provider) {
        return AppWidgetManager.getInstance(context).getAppWidgetIds(new ComponentName(context, provider));
    }

    private static boolean placed(Context context) {
        for (Class<?> provider : PROVIDERS) if (ids(context, provider).length > 0) return true;
        return false;
    }

    private static File file(Context context) {
        return new File(context.getFilesDir(), "widget-feed.json");
    }

    private static DrFeed saved(Context context) {
        try {
            return DrFeed.parse(new String(read(file(context)), StandardCharsets.UTF_8));
        } catch (Exception none) {
            return null;
        }
    }

    private static byte[] read(File file) throws Exception {
        try (java.io.InputStream in = new java.io.FileInputStream(file)) {
            java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
            return bytes.toByteArray();
        }
    }

    static synchronized void save(Context context, byte[] feed) throws Exception {
        File next = new File(context.getFilesDir(), "widget-feed.next");
        try (FileOutputStream out = new FileOutputStream(next)) {
            out.write(feed);
        }
        if (!next.renameTo(file(context))) throw new java.io.IOException("feed not saved");
    }

    /** On the way into the app and when a widget is placed: a copy older than six hours is fetched again. */
    static void opened(Context context) {
        try {
            if (!placed(context)) return;
            redraw(context);
            JobScheduler jobs = context.getSystemService(JobScheduler.class);
            if (jobs == null) return;
            ComponentName service = new ComponentName(context, DrWidgetJob.class);
            if (jobs.getPendingJob(JOB_PERIODIC) == null) {
                jobs.schedule(new JobInfo.Builder(JOB_PERIODIC, service).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(SIX_HOURS).setPersisted(true).build());
            }
            if (saved(context) == null || System.currentTimeMillis() - file(context).lastModified() > SIX_HOURS) {
                jobs.schedule(new JobInfo.Builder(JOB_NOW, service).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).build());
            }
        } catch (Exception error) {
            Log.w("DrWidgets", "not booked: " + error);
        }
    }

    static synchronized void redraw(Context context) {
        try {
            Context app = context.getApplicationContext();
            DrFeed feed = saved(app);
            AppWidgetManager manager = AppWidgetManager.getInstance(app);
            long now = System.currentTimeMillis();
            for (Class<?> provider : PROVIDERS) {
                for (int id : ids(app, provider)) {
                    Bundle options = manager.getAppWidgetOptions(id);
                    manager.updateAppWidget(id, render(app, provider, feed,
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH),
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT), now));
                }
            }
            // The day's piece moves on at Kuwait midnight by itself: an inexact, non-waking alarm, no permission needed.
            AlarmManager alarms = app.getSystemService(AlarmManager.class);
            if (alarms != null && placed(app)) {
                alarms.set(AlarmManager.RTC, DrFeed.nextMidnight(now) + 1000, PendingIntent.getBroadcast(app, 0,
                    new Intent(app, DrWidgetAlarm.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            }
        } catch (Exception error) {
            Log.w("DrWidgets", "redraw failed: " + error);
        }
    }

    private static RemoteViews render(Context context, Class<?> provider, DrFeed feed, int widthDp, int heightDp, long now) {
        boolean episode = provider == DrEpisodeWidget.class;
        boolean wide = widthDp >= 220, tall = heightDp >= 180;
        RemoteViews views = new RemoteViews(context.getPackageName(), episode ? R.layout.widget_dr_episode : R.layout.widget_dr_page);
        views.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context, 40,
            new Intent(context, MainActivity.class).setAction(Intent.ACTION_MAIN), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        String head = context.getString(episode ? R.string.dw_episode_name
            : provider == DrTodayWidget.class ? R.string.dw_today_name : R.string.dw_category_name);
        List<DrFeed.Item> items = feed == null ? null : episode ? feed.episodes
            : provider == DrTodayWidget.class ? feed.today(now) : feed.category(now);
        if (items == null || items.isEmpty()) {
            views.setTextViewText(R.id.dw_head, head);
            views.setTextViewText(R.id.dw_title, context.getString(R.string.dw_blank));
            return views;
        }
        DrFeed.Item first = items.get(0);
        if (provider == DrCategoryWidget.class) head = "من " + first.category;
        views.setTextViewText(R.id.dw_head, head);
        views.setTextViewText(R.id.dw_title, first.title);
        views.setInt(R.id.dw_title, "setMaxLines", wide && !tall ? 3 : 4);
        String foot = episode ? (first.seconds > 0 ? DrFeed.clock(first.seconds) : first.category)
            : tall && !first.date.isEmpty() ? first.category + " · " + first.date : first.category;
        views.setTextViewText(R.id.dw_foot, foot);
        views.setContentDescription(android.R.id.background, head + ": " + first.title);
        int used = 1;
        if (wide && !tall && items.size() > 1) {
            views.setViewVisibility(R.id.dw_side, View.VISIBLE);
            used = list(views, SIDE, items, used);
        }
        if (tall && items.size() > used) {
            views.setViewVisibility(R.id.dw_below, View.VISIBLE);
            list(views, BELOW, items, used);
        }
        return views;
    }

    private static int list(RemoteViews views, int[][] rows, List<DrFeed.Item> items, int from) {
        for (int[] row : rows) {
            if (from >= items.size()) break;
            views.setViewVisibility(row[0], View.VISIBLE);
            views.setTextViewText(row[1], items.get(from++).title);
        }
        return from;
    }
}
