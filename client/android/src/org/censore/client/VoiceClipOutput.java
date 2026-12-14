package org.patronus.client;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.media.PlaybackParams;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;

import java.nio.ByteBuffer;

/** A single run from the selected sample to the end of a decoded voice clip. */
public final class VoiceClipOutput {
    private static final String TAG = "VoiceClipOutput";
    private static final int RATE = 48000;
    private static final int BYTES_PER_MS = RATE * 2 / 1000;
    private AudioTrack track;
    private Thread writer;
    private volatile boolean closing;
    private volatile boolean failed;
    private int lastHead;
    private long lastAdvance;

    public boolean start(ByteBuffer pcm, float speed) {
        try {
            int min = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT);
            if (min <= 0) return false;
            track = new AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    .setAudioFormat(new AudioFormat.Builder()
                            .setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                    .setBufferSizeInBytes(Math.max(2 * min, 240 * BYTES_PER_MS))
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build();
            // Prime before play(), including for clips shorter than the start
            // threshold. The padding also flushes the time stretcher at EOF.
            ByteBuffer tail = ByteBuffer.allocateDirect(track.getBufferSizeInFrames() * 2);
            if (write(pcm) <= 0) return false;
            if (!pcm.hasRemaining() && write(tail) < 0) return false;
            if (speed != 1f && !setSpeed(speed)) return false;
            track.play();
            lastAdvance = SystemClock.elapsedRealtime();
            writer = new Thread(() -> {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO);
                try {
                    while (!closing && tail.hasRemaining()) {
                        int n = write(pcm.hasRemaining() ? pcm : tail);
                        if (n < 0) {
                            failed = true;
                            break;
                        }
                        if (n == 0) Thread.sleep(12);
                    }
                } catch (InterruptedException stopped) {
                    // release() wakes a sleeping writer before dropping the PCM.
                } catch (RuntimeException error) {
                    Log.e(TAG, "Audio write failed", error);
                    failed = true;
                }
            }, "VoiceClipWriter");
            writer.start();
            return true;
        } catch (RuntimeException error) {
            Log.e(TAG, "Audio startup failed", error);
            return false;
        }
    }

    private int write(ByteBuffer data) {
        return track.write(data, data.remaining(), AudioTrack.WRITE_NON_BLOCKING);
    }

    public boolean setSpeed(float speed) {
        try {
            track.setPlaybackParams(new PlaybackParams().setPitch(1f).setSpeed(speed)
                    .setAudioFallbackMode(PlaybackParams.AUDIO_FALLBACK_MODE_FAIL));
            return true;
        } catch (RuntimeException error) {
            Log.e(TAG, "Unsupported playback speed", error);
            return false;
        }
    }

    // Count media frames that reached the output, independent of write-ahead or speed.
    public int positionMs() {
        int head = track.getPlaybackHeadPosition();
        long now = SystemClock.elapsedRealtime();
        if (head != lastHead) {
            lastHead = head;
            lastAdvance = now;
        }
        if (failed || now - lastAdvance > 2500) return -1;
        return head / (RATE / 1000);
    }

    public void release() {
        closing = true;
        if (writer != null) {
            writer.interrupt();
            // The direct buffer borrows C++ storage. Never return while in write().
            boolean interrupted = false;
            while (writer.isAlive()) {
                try { writer.join(); }
                catch (InterruptedException e) { interrupted = true; }
            }
            if (interrupted) Thread.currentThread().interrupt();
        }
        if (track != null) {
            if (track.getPlayState() == AudioTrack.PLAYSTATE_PLAYING) track.pause();
            track.flush();
            track.release();
        }
    }
}
