#pragma once

#include "callcodec.h"

// Try a low-delay platform encoder. If the runtime or GPU cannot supply
// synchronous Annex B access units, stay on OpenH264 for this camera session.
class CallHardware {
 public:
  CallHardware();
  ~CallHardware();
  QByteArray encode(const QByteArray& i420, QSize size, VideoQuality quality,
                    bool key, VideoColor color);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl;
};
