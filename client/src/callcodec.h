#pragma once

#include <QVideoFrame>
#include <memory>

enum class VideoColor { BT601, BT709 };

struct VideoQuality {
  int width, height, fps, bitrate;
  QSize size(bool portrait) const {
    return portrait ? QSize(height, width) : QSize(width, height);
  }
};

class VideoRate {
 public:
  // One sample per second. Ignore isolated bursts, but protect voice
  // immediately.
  void sample(bool congested, bool audioStarved);
  bool paused() const { return index < 0; }
  VideoQuality quality() const;

 private:
  int index = 3, stable = 0, congestedSeconds = 0;
};

// Owned by a single worker. Encoded packets are Annex B access units. Every
// IDR includes SPS and PPS, allowing independent joins and resolution changes.
class CallCodec {
 public:
  explicit CallCodec(VideoColor color = VideoColor::BT709);
  ~CallCodec();
  QByteArray encode(const QVideoFrame& source, VideoQuality quality,
                    bool forceIdr, QSize& encodedSize);
  // A pipelined decoder can accept an input before returning its first image.
  QVideoFrame decode(const QByteArray& bytes, QSize size, bool& pending);
  static bool isIdr(const QByteArray& bytes);
  static bool validSize(QSize size);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl;
};
