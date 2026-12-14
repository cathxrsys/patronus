package org.patronus.client;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;

import java.util.concurrent.atomic.AtomicInteger;

/** Keep the native microphone session eligible while the activity is stopped. */
public final class VoiceRecordingService extends Service {
    static final int NOTIFICATION_ID = 86043;
    private static final String CHANNEL = "voice_recording";
    private PowerManager.WakeLock wakeLock;
    // A previous service can receive onDestroy after a new recording starts.
    private static final AtomicInteger nextId = new AtomicInteger();
    private static final AtomicInteger currentId = new AtomicInteger();
    private int session;

    public static boolean start(Context context, String title) {
        try {
            int id = nextId.incrementAndGet();
            currentId.set(id);
            context.startForegroundService(new Intent(context, VoiceRecordingService.class)
                    .putExtra("session", id).putExtra("title", title));
            return true;
        } catch (RuntimeException error) {
            currentId.set(0);
            Log.e("VoiceRecording", "Cannot start microphone service", error);
            return false;
        }
    }

    public static boolean active() {
        return currentId.get() != 0;
    }

    public static void stop(Context context) {
        currentId.set(0);
        context.stopService(new Intent(context, VoiceRecordingService.class));
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        session = intent.getIntExtra("session", 0);
        String title = intent.getStringExtra("title");
        NotificationChannel channel = new NotificationChannel(CHANNEL, title,
                NotificationManager.IMPORTANCE_LOW);
        channel.setSound(null, null);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);
        PendingIntent open = PendingIntent.getActivity(this, NOTIFICATION_ID,
                new Intent(this, PatronusActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder notification = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentTitle(title).setContentIntent(open)
                .setOngoing(true).setUsesChronometer(true);
        if (Build.VERSION.SDK_INT >= 31) {
            notification.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        }
        try {
            startForeground(NOTIFICATION_ID, notification.build());
            if (wakeLock == null) {
                wakeLock = getSystemService(PowerManager.class).newWakeLock(
                        PowerManager.PARTIAL_WAKE_LOCK, "Patronus:VoiceRecording");
                wakeLock.acquire();
            }
        } catch (RuntimeException error) {
            currentId.compareAndSet(session, 0);
            Log.e("VoiceRecording", "Microphone service unavailable", error);
        }
        if (currentId.get() != session) stopSelf(startId);
        return START_NOT_STICKY;
    }

    @Override public void onDestroy() {
        currentId.compareAndSet(session, 0);
        if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
