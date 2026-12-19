package app.studyking.projection;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Intent;
import android.os.Build;
import android.os.IBinder;
import android.os.ResultReceiver;

public final class ProjectionService extends Service {
    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        ResultReceiver ready = intent.getParcelableExtra("ready");
        try {
            String title = getString(R.string.studyking_sharing);
            Notification.Builder builder;
            if (Build.VERSION.SDK_INT >= 26) {
                String channel = "studyking_live_screen";
                getSystemService(NotificationManager.class).createNotificationChannel(
                    new NotificationChannel(channel, title, NotificationManager.IMPORTANCE_LOW));
                builder = new Notification.Builder(this, channel);
            } else {
                builder = new Notification.Builder(this);
            }
            startForeground(8741, builder.setContentTitle(title)
                .setSmallIcon(android.R.drawable.ic_menu_view).setOngoing(true).build());
            ready.send(0, null);
        } catch (RuntimeException error) {
            stopSelf(startId);
            ready.send(1, null);
        }
        return START_NOT_STICKY;
    }
}
