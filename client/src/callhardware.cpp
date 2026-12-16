#include "callhardware.h"

#ifdef PATRONUS_CALL_FFMPEG
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/opt.h>
}
#include <cstring>

struct CallHardware::Impl {
  AVCodecContext* ctx = nullptr;
  AVFrame* input = nullptr;
  AVPacket* packet = nullptr;
  int64_t next = 0;
  ~Impl() {
    av_packet_free(&packet);
    av_frame_free(&input);
    avcodec_free_context(&ctx);
  }
  bool open(QSize size, VideoQuality q, VideoColor color) {
    for (const char* name :
         {"h264_videotoolbox", "h264_nvenc", "h264_qsv", "h264_mf"}) {
      const auto* codec = avcodec_find_encoder_by_name(name);
      if (!codec) continue;
      ctx = avcodec_alloc_context3(codec);
      if (!ctx) return false;
      ctx->pix_fmt = AV_PIX_FMT_NV12;
      const bool useBt709 = color == VideoColor::BT709;
      ctx->colorspace = useBt709 ? AVCOL_SPC_BT709 : AVCOL_SPC_SMPTE170M;
      ctx->color_primaries = useBt709 ? AVCOL_PRI_BT709 : AVCOL_PRI_SMPTE170M;
      ctx->color_trc = useBt709 ? AVCOL_TRC_BT709 : AVCOL_TRC_SMPTE170M;
      ctx->color_range = AVCOL_RANGE_MPEG;
      ctx->width = size.width();
      ctx->height = size.height();
      ctx->time_base = {1, q.fps};
      ctx->framerate = {q.fps, 1};
      ctx->bit_rate = q.bitrate;
      ctx->gop_size = q.fps * 2;
      ctx->max_b_frames = 0;
      ctx->flags |= AV_CODEC_FLAG_LOW_DELAY;
      AVDictionary* opts = nullptr;
      av_dict_set(&opts, "profile", "baseline", 0);
      av_dict_set(&opts, "forced-idr", "1", 0);
      av_dict_set(&opts, "async_depth", "1", 0);
      av_dict_set(&opts, "realtime", "1", 0);
      av_dict_set(&opts, "zerolatency", "1", 0);
      av_dict_set(&opts, "look_ahead", "0", 0);
      av_dict_set(&opts, "hw_encoding", "1", 0);
      if (!strcmp(name, "h264_nvenc")) av_dict_set(&opts, "tune", "ull", 0);
      int result = avcodec_open2(ctx, codec, &opts);
      av_dict_free(&opts);
      if (result < 0) {
        avcodec_free_context(&ctx);
        continue;
      }
      input = av_frame_alloc();
      packet = av_packet_alloc();
      if (!input || !packet) return false;
      input->format = ctx->pix_fmt;
      input->colorspace = ctx->colorspace;
      input->color_primaries = ctx->color_primaries;
      input->color_trc = ctx->color_trc;
      input->color_range = ctx->color_range;
      input->width = ctx->width;
      input->height = ctx->height;
      return av_frame_get_buffer(input, 32) >= 0;
    }
    return false;
  }
  QByteArray compress(const QByteArray& bytes, bool key) {
    if (av_frame_make_writable(input) < 0) return {};
    int w = ctx->width, h = ctx->height;
    auto* y = bytes.constData();
    auto* u = y + w * h;
    auto* v = u + w * h / 4;
    for (int row = 0; row < h; ++row)
      memcpy(input->data[0] + row * input->linesize[0], y + row * w, w);
    for (int row = 0; row < h / 2; ++row) {
      auto* uv = input->data[1] + row * input->linesize[1];
      for (int x = 0; x < w; x += 2) {
        uv[x] = *u++;
        uv[x + 1] = *v++;
      }
    }
    input->pts = next++;
    input->pict_type = key ? AV_PICTURE_TYPE_I : AV_PICTURE_TYPE_NONE;
    if (avcodec_send_frame(ctx, input) < 0 ||
        avcodec_receive_packet(ctx, packet) < 0)
      return {};
    QByteArray data(reinterpret_cast<const char*>(packet->data), packet->size);
    av_packet_unref(packet);
    if (key || next == 1) {
      bool sps = false, pps = false;
      for (qsizetype i = 2; i + 1 < data.size(); ++i) {
        if (data[i] == 1 && !data[i - 1] && !data[i - 2]) {
          sps |= (data[i + 1] & 31) == 7;
          pps |= (data[i + 1] & 31) == 8;
        }
      }
      if (!sps || !pps || !CallCodec::isIdr(data)) return {};
    }
    return data;
  }
};
CallHardware::CallHardware() : impl(std::make_unique<Impl>()) {}
QByteArray CallHardware::encode(const QByteArray& bytes, QSize size,
                                VideoQuality q, bool key, VideoColor color) {
  if (!impl) return {};
  if (impl->ctx &&
      (impl->ctx->width != size.width() || impl->ctx->height != size.height()))
    impl = std::make_unique<Impl>();
  if (!impl->ctx && !impl->open(size, q, color)) {
    impl.reset();
    return {};
  }
  auto result = impl->compress(bytes, key);
  if (result.isEmpty()) impl.reset();
  return result;
}
#else
struct CallHardware::Impl {};
CallHardware::CallHardware() = default;
QByteArray CallHardware::encode(const QByteArray&, QSize, VideoQuality, bool,
                                VideoColor) {
  return {};
}
#endif
CallHardware::~CallHardware() = default;
