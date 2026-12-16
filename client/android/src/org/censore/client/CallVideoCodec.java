package org.patronus.client;

import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.os.Bundle;

import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;

// One object per codec worker. Flexible YUV lets the device choose planar
// or interleaved buffers without assuming a vendor-specific stride.
public final class CallVideoCodec {
    private static final String AVC = "video/avc";
    private final int colorStandard;
    private MediaCodec codec;
    private int width, height, bitrate;
    private byte[] headers;
    private long pts;

    public CallVideoCodec(boolean bt709) {
        colorStandard = bt709 ? MediaFormat.COLOR_STANDARD_BT709 : MediaFormat.COLOR_STANDARD_BT601_NTSC;
    }

    public void release() {
        if (codec != null) {
            try { codec.release(); } catch (RuntimeException ignored) {}
            codec = null;
        }
        headers = null;
    }

    private void configure(int w, int h, int fps, int rate) throws Exception {
        release();
        boolean encode = fps != 0;
        codec = encode ? MediaCodec.createEncoderByType(AVC) : MediaCodec.createDecoderByType(AVC);
        MediaFormat format = MediaFormat.createVideoFormat(AVC, w, h);
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
        format.setInteger(MediaFormat.KEY_COLOR_STANDARD, colorStandard);
        format.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED);
        format.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO);
        if (encode) {
            format.setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline);
            format.setInteger(MediaFormat.KEY_FRAME_RATE, fps);
            format.setInteger(MediaFormat.KEY_BIT_RATE, rate);
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2);
            format.setInteger(MediaFormat.KEY_PRIORITY, 0);
        } else {
            format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 256 * 1024);
        }
        codec.configure(format, null, null, encode ? MediaCodec.CONFIGURE_FLAG_ENCODE : 0);
        codec.start();
        width = w;
        height = h;
        bitrate = rate;
    }

    private void transfer(Image image, byte[] raw, boolean input) {
        if (image == null || image.getCropRect().width() < width || image.getCropRect().height() < height)
            throw new IllegalStateException("Unexpected YUV image");
        int at = 0;
        Image.Plane[] planes = image.getPlanes();
        for (int p = 0; p < 3; ++p) {
            int shift = p == 0 ? 0 : 1;
            ByteBuffer buffer = planes[p].getBuffer();
            int stride = planes[p].getRowStride();
            int step = planes[p].getPixelStride();
            int origin = buffer.position() + (image.getCropRect().top >> shift) * stride
                    + (image.getCropRect().left >> shift) * step;
            int columns = width >> shift;
            for (int row = 0; row < (height >> shift); ++row) {
                int start = origin + row * stride;
                if (step == 1) {
                    buffer.position(start);
                    if (input) buffer.put(raw, at, columns);
                    else buffer.get(raw, at, columns);
                    at += columns;
                } else {
                    for (int x = 0; x < columns; ++x) {
                        if (input) buffer.put(start + x * step, raw[at++]);
                        else raw[at++] = buffer.get(start + x * step);
                    }
                }
            }
        }
    }

    public byte[] process(byte[] source, int w, int h, int fps, int rate, boolean key) {
        try {
            boolean encode = fps > 0;
            if (codec == null || width != w || height != h) configure(w, h, fps, rate);
            else if (encode && (key || bitrate != rate)) {
                Bundle parameters = new Bundle();
                if (key) parameters.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0);
                if (rate != bitrate) parameters.putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, rate);
                codec.setParameters(parameters);
                bitrate = rate;
            }
            int slot = codec.dequeueInputBuffer(5000);
            if (slot >= 0) {
                if (encode) {
                    try (Image image = codec.getInputImage(slot)) { transfer(image, source, true); }
                } else {
                    codec.getInputBuffer(slot).put(source);
                }
                pts += 1000000L / (encode ? fps : 30);
                codec.queueInputBuffer(slot, 0, source.length, pts, 0);
            }
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            for (int attempts = 0; attempts < 5; ++attempts) {
                int index = codec.dequeueOutputBuffer(info, 24000);
                if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    // A queued decoder input is still useful. Some devices need
                    // subsequent P-frames before they can output the first IDR.
                    return !encode && slot >= 0 ? new byte[0] : null;
                }
                if (index < 0) continue;
                try {
                    if (!encode) {
                        byte[] raw = new byte[w*h*3/2];
                        try (Image image = codec.getOutputImage(index)) { transfer(image, raw, false); }
                        return raw;
                    }
                    ByteBuffer output = codec.getOutputBuffer(index);
                    byte[] bytes = new byte[info.size];
                    output.get(bytes);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                        headers = bytes;
                        continue;
                    }
                    if ((info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0 && headers != null) {
                        ByteArrayOutputStream combined = new ByteArrayOutputStream();
                        combined.write(headers);
                        combined.write(bytes);
                        return combined.toByteArray();
                    }
                    return bytes;
                } finally {
                    codec.releaseOutputBuffer(index, false);
                }
            }
        } catch (Exception failure) {
            release();
        }
        return null;
    }
}
