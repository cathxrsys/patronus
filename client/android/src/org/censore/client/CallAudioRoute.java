package org.patronus.client;

import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;

import java.util.function.Consumer;

/** One route controller per call. AudioManager can block for hundreds of ms. */
final class CallAudioRoute {
    private static final String TAG = "CallAudioRoute";
    private final AudioManager audio;
    private final Consumer<Boolean> onSpeakerChanged;
    private final HandlerThread thread = new HandlerThread(TAG);
    private final Handler handler;
    private final Runnable apply = this::applyRequestedRoute;
    private final Runnable verify = () -> readRoute(true);
    private Runnable unregister;
    private boolean closed;
    private boolean requested;
    private boolean pending;
    private boolean speaker;
    private boolean cameraActive;
    private boolean speakerBeforeCamera;

    CallAudioRoute(AudioManager audio, Consumer<Boolean> onSpeakerChanged) {
        this.audio = audio;
        this.onSpeakerChanged = onSpeakerChanged;
        thread.start();
        handler = new Handler(thread.getLooper());
        handler.post(this::start);
    }

    private synchronized void start() {
        if (closed) return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            AudioManager.OnCommunicationDeviceChangedListener listener = device -> readRoute(false);
            try {
                audio.addOnCommunicationDeviceChangedListener(handler::post, listener);
                unregister = () -> audio.removeOnCommunicationDeviceChangedListener(listener);
            } catch (RuntimeException error) {
                Log.w(TAG, "Cannot watch call route, using readback", error);
            }
        }
        readRoute(false);
    }

    void toggle() {
        handler.post(() -> {
            // Toggle the latest intent, even if Android hasn't acknowledged it yet.
            if (!cameraActive) requestSpeaker(!requested);
        });
    }

    void setCameraActive(boolean active) {
        handler.post(() -> {
            if (cameraActive == active) return;
            if (active) speakerBeforeCamera = requested;
            cameraActive = active;
            requestSpeaker(active || speakerBeforeCamera);
        });
    }

    private void requestSpeaker(boolean enabled) {
        if (requested == enabled) return;
        requested = enabled;
        pending = true;
        handler.removeCallbacks(verify);
        handler.removeCallbacks(apply);
        handler.post(apply);
    }

    private synchronized void applyRequestedRoute() {
        if (closed) return;
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                selectDevice();
            } else {
                audio.setSpeakerphoneOn(requested);
            }
        } catch (RuntimeException error) {
            Log.w(TAG, "Cannot change call audio route", error);
        }
        // An unchanged or rejected route may not generate a callback.
        handler.postDelayed(verify, 1500);
        if (unregister == null) handler.postDelayed(() -> readRoute(false), 150);
        readRoute(false);
    }

    private void selectDevice() {
        AudioDeviceInfo earpiece = null;
        AudioDeviceInfo loudspeaker = null;
        boolean external = false;
        for (AudioDeviceInfo device : audio.getAvailableCommunicationDevices()) {
            switch (device.getType()) {
                case AudioDeviceInfo.TYPE_BUILTIN_EARPIECE:
                    earpiece = device;
                    break;
                case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER:
                    loudspeaker = device;
                    break;
                default:
                    external = true;
            }
        }
        // Restore the system's headset route when available. On a handset
        // explicitly choose the earpiece, as clearing alone can leave speaker on.
        AudioDeviceInfo target = requested ? loudspeaker : (external ? null : earpiece);
        if (target == null || !audio.setCommunicationDevice(target)) {
            audio.clearCommunicationDevice();
        }
    }

    private synchronized void readRoute(boolean finalCheck) {
        if (closed) return;
        boolean actual;
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                AudioDeviceInfo device = audio.getCommunicationDevice();
                if (device == null && !finalCheck) return;
                actual = device != null && device.getType() == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER;
            } else {
                actual = audio.isSpeakerphoneOn();
            }
        } catch (RuntimeException error) {
            Log.w(TAG, "Cannot read call audio route", error);
            if (!finalCheck) return;
            actual = speaker;
        }
        if (!pending || actual == requested || finalCheck) {
            if (pending && requested != actual) Log.w(TAG, "Call route change not confirmed");
            handler.removeCallbacks(verify);
            pending = false;
            requested = actual;
        }
        if (speaker != actual) {
            speaker = actual;
            onSpeakerChanged.accept(actual);
        }
    }

    synchronized void close() {
        if (closed) return;
        closed = true;
        handler.removeCallbacksAndMessages(null);
        thread.quitSafely();
        if (unregister != null) unregister.run();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            audio.clearCommunicationDevice();
        } else {
            audio.setSpeakerphoneOn(false);
        }
    }
}
