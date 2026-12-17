package kw.edu.drahmad.app;

import android.app.job.JobParameters;
import android.app.job.JobService;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/** A plain GET of the public file: no cookie, no account, no parameter. It never opens the WebView. */
public final class DrWidgetJob extends JobService {
    private static final int LIMIT = 2_000_000;

    @Override
    public boolean onStartJob(JobParameters params) {
        new Thread(() -> {
            try {
                fetch();
            } catch (Exception error) {
                Log.w("DrWidgets", "feed not fetched: " + error);
            }
            DrWidgets.redraw(this);
            jobFinished(params, false);
        }).start();
        return true;
    }

    private void fetch() throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(DrWidgets.FEED).openConnection();
        try {
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(12000);
            connection.setReadTimeout(12000);
            if (connection.getResponseCode() != 200) return;
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] buffer = new byte[8192];
                for (int n; (n = in.read(buffer)) > 0; ) {
                    bytes.write(buffer, 0, n);
                    if (bytes.size() > LIMIT) return;
                }
            }
            // Only a file the widgets can read replaces the last one.
            if (DrFeed.parse(bytes.toString("UTF-8")) != null) DrWidgets.save(this, bytes.toByteArray());
        } finally {
            connection.disconnect();
        }
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }
}
