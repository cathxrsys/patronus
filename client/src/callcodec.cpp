#include "callcodec.h"

#include <QImage>
#include <QTransform>
#include <cstring>
#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#else
#include <wels/codec_api.h>

#include "callhardware.h"
#endif

namespace {
constexpr VideoQuality levels[] = {
    {256, 144, 5, 64000},   {320, 180, 10, 130000},  {426, 240, 15, 300000},
    {640, 360, 20, 720000}, {960, 540, 25, 1500000}, {1280, 720, 30, 2800000}};

// Limited-range RGB-to-Y'CbCr coefficients scaled by 2^16. Chroma is
// averaged over a 2x2 block before rounding, so it uses two extra bits.
struct Matrix {
  int yr, yg, yb, ur, ug, ub, vr, vg, vb;
};
constexpr Matrix bt709{11966, 40254, 4064,   -6596, -22188,
                       28784, 28784, -26145, -2639};
constexpr Matrix bt601{16829, 33039, 6416,   -9714, -19070,
                       28784, 28784, -24103, -4681};

// Convert to tightly packed I420 once, on the encoder worker. Qt handles
// device-specific surface transforms in toImage(), but not presentation
// rotation.
QByteArray i420(const QVideoFrame& frame, VideoQuality quality, QSize& size,
                VideoColor color) {
  const auto& m = color == VideoColor::BT709 ? bt709 : bt601;
  auto image = frame.toImage();
  if (image.isNull()) return {};
  if (frame.rotation() != QtVideo::Rotation::None)
    image = image.transformed(QTransform().rotate(int(frame.rotation())));
  size = quality.size(image.height() > image.width());
  const int w = size.width(), h = size.height();
  image = image.scaled(size, Qt::KeepAspectRatioByExpanding)
              .convertToFormat(QImage::Format_RGB32);
  const int dx = (image.width() - w) / 2, dy = (image.height() - h) / 2;
  QByteArray out(w * h * 3 / 2, Qt::Uninitialized);
  auto* y = reinterpret_cast<uchar*>(out.data());
  auto* u = y + w * h;
  auto* v = u + w * h / 4;
  for (int row = 0; row < h; row += 2) {
    const auto* top =
        reinterpret_cast<const QRgb*>(image.constScanLine(row + dy)) + dx;
    const auto* bottom =
        reinterpret_cast<const QRgb*>(image.constScanLine(row + dy + 1)) + dx;
    for (int x = 0; x < w; x += 2) {
      int r = 0, g = 0, b = 0;
      for (int i = 0; i < 4; ++i) {
        QRgb p = (i < 2 ? top : bottom)[x + (i & 1)];
        int red = qRed(p), green = qGreen(p), blue = qBlue(p);
        r += red;
        g += green;
        b += blue;
        y[(row + i / 2) * w + x + (i & 1)] =
            16 + ((m.yr * red + m.yg * green + m.yb * blue + 32768) >> 16);
      }
      *u++ = 128 + ((m.ur * r + m.ug * g + m.ub * b + 131072) >> 18);
      *v++ = 128 + ((m.vr * r + m.vg * g + m.vb * b + 131072) >> 18);
    }
  }
  return out;
}

QVideoFrame picture(QSize size, const uchar* const planes[], const int stride[],
                    VideoColor color) {
  QVideoFrameFormat format(size, QVideoFrameFormat::Format_YUV420P);
  const bool useBt709 = color == VideoColor::BT709;
  format.setColorSpace(useBt709 ? QVideoFrameFormat::ColorSpace_BT709
                                : QVideoFrameFormat::ColorSpace_BT601);
  format.setColorTransfer(useBt709 ? QVideoFrameFormat::ColorTransfer_BT709
                                   : QVideoFrameFormat::ColorTransfer_BT601);
  format.setColorRange(QVideoFrameFormat::ColorRange_Video);
  QVideoFrame frame(format);
  if (!frame.map(QVideoFrame::WriteOnly)) return {};
  for (int p = 0; p < 3; ++p) {
    int w = size.width() >> (p != 0), h = size.height() >> (p != 0);
    for (int y = 0; y < h; ++y)
      memcpy(frame.bits(p) + y * frame.bytesPerLine(p),
             planes[p] + y * stride[p != 0], w);
  }
  frame.unmap();
  return frame;
}
}  // namespace

void VideoRate::sample(bool congested, bool audioStarved) {
  if (audioStarved) {
    index = qMax(-1, index - 2);
    stable = congestedSeconds = 0;
    return;
  }
  if (congested && !paused()) {
    stable = 0;
    if (++congestedSeconds >= 2) {
      --index;
      congestedSeconds = 0;
    }
    return;
  }
  congestedSeconds = 0;
  if (++stable >= 3) {
    index = qMin(index + 1, int(std::size(levels)) - 1);
    stable = 0;
  }
}
VideoQuality VideoRate::quality() const { return levels[qMax(0, index)]; }

bool CallCodec::validSize(QSize size) {
  for (auto level : levels)
    if (size == level.size(false) || size == level.size(true)) return true;
  return false;
}

bool CallCodec::isIdr(const QByteArray& bytes) {
  for (qsizetype i = 2; i + 1 < bytes.size(); ++i)
    if (bytes[i] == 1 && !bytes[i - 1] && !bytes[i - 2] &&
        (bytes[i + 1] & 31) == 5)
      return true;
  return false;
}

#ifdef Q_OS_ANDROID
struct CallCodec::Impl {
  explicit Impl(VideoColor color)
      : color(color),
        codec("org/patronus/client/CallVideoCodec", "(Z)V",
              jboolean(color == VideoColor::BT709)) {}
  const VideoColor color;
  QJniObject codec;
  ~Impl() {
    if (codec.isValid()) codec.callMethod<void>("release", "()V");
  }
  QByteArray process(const QByteArray& data, QSize size, int fps, int bitrate,
                     bool key) {
    if (!codec.isValid()) return {};
    QJniEnvironment env;
    jbyteArray input = env->NewByteArray(data.size());
    if (!input) {
      env.checkAndClearExceptions();
      return {};
    }
    env->SetByteArrayRegion(input, 0, data.size(),
                            reinterpret_cast<const jbyte*>(data.constData()));
    auto result = codec.callObjectMethod(
        "process", "([BIIIIZ)[B", input, jint(size.width()),
        jint(size.height()), jint(fps), jint(bitrate), jboolean(key));
    env->DeleteLocalRef(input);
    if (!result.isValid()) return {};
    auto output = result.object<jbyteArray>();
    const auto length = env->GetArrayLength(output);
    if (!length)
      return QByteArray("");  // queued, distinct from Java null (error)
    QByteArray bytes(length, Qt::Uninitialized);
    env->GetByteArrayRegion(output, 0, bytes.size(),
                            reinterpret_cast<jbyte*>(bytes.data()));
    return bytes;
  }
};
QByteArray CallCodec::encode(const QVideoFrame& frame, VideoQuality q, bool key,
                             QSize& size) {
  auto raw = i420(frame, q, size, impl->color);
  return raw.isEmpty() ? QByteArray()
                       : impl->process(raw, size, q.fps, q.bitrate, key);
}
QVideoFrame CallCodec::decode(const QByteArray& data, QSize size,
                              bool& pending) {
  pending = false;
  if (!validSize(size)) return {};
  auto raw = impl->process(data, size, 0, 0, false);
  pending = raw.isEmpty() && !raw.isNull();
  const int n = size.width() * size.height();
  if (raw.size() != n * 3 / 2) return {};
  const auto* y = reinterpret_cast<const uchar*>(raw.constData());
  const uchar* planes[] = {y, y + n, y + n + n / 4};
  const int stride[] = {size.width(), size.width() / 2};
  return picture(size, planes, stride, impl->color);
}
#else
struct CallCodec::Impl {
  explicit Impl(VideoColor color) : color(color) {}
  const VideoColor color;
  CallHardware hardware;
  ISVCEncoder* encoder = nullptr;
  ISVCDecoder* decoder = nullptr;
  QSize dimensions;
  int64_t time = 0;
  ~Impl() {
    stopEncoder();
    if (decoder) {
      decoder->Uninitialize();
      WelsDestroyDecoder(decoder);
    }
  }
  void stopEncoder() {
    if (encoder) {
      encoder->Uninitialize();
      WelsDestroySVCEncoder(encoder);
      encoder = nullptr;
    }
  }
  bool configure(QSize size, VideoQuality q) {
    if (encoder && dimensions == size) return true;
    stopEncoder();
    if (WelsCreateSVCEncoder(&encoder) != 0) return false;
    SEncParamExt p{};
    encoder->GetDefaultParams(&p);
    p.iUsageType = CAMERA_VIDEO_REAL_TIME;
    p.iPicWidth = size.width();
    p.iPicHeight = size.height();
    p.fMaxFrameRate = q.fps;
    p.iTargetBitrate = q.bitrate;
    p.iRCMode = RC_BITRATE_MODE;
    p.iTemporalLayerNum = 1;
    p.iSpatialLayerNum = 1;
    p.uiIntraPeriod = q.fps * 2;
    p.bEnableFrameSkip = true;
    p.iMultipleThreadIdc = 2;
    auto& layer = p.sSpatialLayers[0];
    layer.iVideoWidth = p.iPicWidth;
    layer.iVideoHeight = p.iPicHeight;
    layer.fFrameRate = p.fMaxFrameRate;
    layer.iSpatialBitrate = p.iTargetBitrate;
    layer.uiProfileIdc = PRO_BASELINE;
    const bool useBt709 = color == VideoColor::BT709;
    layer.bVideoSignalTypePresent = true;
    layer.uiVideoFormat = VF_UNDEF;
    layer.bFullRange = false;
    layer.bColorDescriptionPresent = true;
    layer.uiColorPrimaries = useBt709 ? CP_BT709 : CP_SMPTE170M;
    layer.uiTransferCharacteristics = useBt709 ? TRC_BT709 : TRC_SMPTE170M;
    layer.uiColorMatrix = useBt709 ? CM_BT709 : CM_SMPTE170M;
    if (encoder->InitializeExt(&p) != 0) {
      stopEncoder();
      return false;
    }
    dimensions = size;
    return true;
  }
};
QByteArray CallCodec::encode(const QVideoFrame& frame, VideoQuality q, bool key,
                             QSize& size) {
  auto raw = i420(frame, q, size, impl->color);
  if (raw.isEmpty()) return {};
  auto accelerated = impl->hardware.encode(raw, size, q, key, impl->color);
  if (!accelerated.isEmpty()) return accelerated;
  if (!impl->configure(size, q)) return {};
  SSourcePicture src{};
  src.iColorFormat = videoFormatI420;
  src.iPicWidth = size.width();
  src.iPicHeight = size.height();
  src.iStride[0] = size.width();
  src.iStride[1] = src.iStride[2] = size.width() / 2;
  src.pData[0] = reinterpret_cast<uchar*>(raw.data());
  src.pData[1] = src.pData[0] + size.width() * size.height();
  src.pData[2] = src.pData[1] + size.width() * size.height() / 4;
  src.uiTimeStamp = impl->time += 1000 / q.fps;
  SFrameBSInfo info{};
  if (key) impl->encoder->ForceIntraFrame(true);
  if (impl->encoder->EncodeFrame(&src, &info) != cmResultSuccess) return {};
  QByteArray bytes;
  for (int i = 0; i < info.iLayerNum; ++i) {
    const auto& layer = info.sLayerInfo[i];
    int count = 0;
    for (int n = 0; n < layer.iNalCount; ++n)
      count += layer.pNalLengthInByte[n];
    bytes.append(reinterpret_cast<const char*>(layer.pBsBuf), count);
  }
  return bytes;
}
QVideoFrame CallCodec::decode(const QByteArray& data, QSize size,
                              bool& pending) {
  pending = false;
  if (!validSize(size) || data.isEmpty()) return {};
  if (!impl->decoder) {
    if (WelsCreateDecoder(&impl->decoder) != 0) return {};
    SDecodingParam p{};
    p.sVideoProperty.eVideoBsType = VIDEO_BITSTREAM_AVC;
    if (impl->decoder->Initialize(&p) != 0) {
      WelsDestroyDecoder(impl->decoder);
      impl->decoder = nullptr;
      return {};
    }
  }
  SBufferInfo info{};
  uchar* planes[3]{};
  if (impl->decoder->DecodeFrameNoDelay(
          reinterpret_cast<const uchar*>(data.constData()), data.size(), planes,
          &info) != dsErrorFree ||
      !info.iBufferStatus)
    return {};
  const auto& sys = info.UsrData.sSystemBuffer;
  if (sys.iWidth != size.width() || sys.iHeight != size.height()) return {};
  return picture(size, planes, sys.iStride, impl->color);
}
#endif
CallCodec::CallCodec(VideoColor color) : impl(std::make_unique<Impl>(color)) {}
CallCodec::~CallCodec() = default;
