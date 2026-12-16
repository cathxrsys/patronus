#include "callvideo.h"

#include <QDataStream>
#include <QGuiApplication>
#include <QIODevice>
#include <QMediaDevices>
#include <QPainter>
#include <QPermissions>

namespace {
constexpr int kPictureHoldMs = 30000;
constexpr int kMaxQueuedFrames = 6;
constexpr int kMaxQueueMs = 180;
constexpr quint8 kSupportsBt709 = 0x10;
// The maximum nonce is reserved by FrameCipher. Control packets use their own
// authenticated counter and key, and never enter the Opus decoder.
const QByteArray controlPrefix(8, char(0xff));
bool testCamera() {
#if defined(QT_DEBUG) && !defined(Q_OS_ANDROID)
  return qEnvironmentVariableIntValue("PATRONUS_TEST_CAMERA") == 1;
#else
  return false;
#endif
}
}  // namespace

// Each worker has at most one outstanding task. The UI thread owns the
// bounded queue of compressed pictures and can discard stale work on reset.
struct CallVideo::Worker {
  struct Context : QObject {
    explicit Context(VideoColor color) : color(color) {}
    const VideoColor color;
    std::unique_ptr<CallCodec> codec;
    CallCodec& instance() {
      if (!codec) codec = std::make_unique<CallCodec>(color);
      return *codec;
    }
  };
  QThread thread;
  Context* context;
  explicit Worker(VideoColor color) : context(new Context(color)) {
    context->moveToThread(&thread);
    QObject::connect(&thread, &QThread::finished, context,
                     &QObject::deleteLater);
    thread.start();
  }
  // Release codec buffers on their own thread before the next generation.
  void reset() {
    QMetaObject::invokeMethod(context, [ctx = context] { ctx->codec.reset(); });
  }
  ~Worker() {
    thread.quit();
    thread.wait();
  }
};

CallVideo::CallVideo(const std::vector<uint8_t>& send,
                     const std::vector<uint8_t>& receive)
    : m_pictures(VideoFrameCipher::Purpose::Pictures, send, receive),
      m_control(VideoFrameCipher::Purpose::Control, send, receive) {
  m_clock.start();
  // Coalesce camera notifications instead of queuing full frames on the UI
  // thread.
  connect(
      &m_input, &QVideoSink::videoFrameChanged, &m_input,
      [this] { m_fresh = true; }, Qt::DirectConnection);
  m_capture.setTimerType(Qt::PreciseTimer);
  connect(&m_capture, &QTimer::timeout, this, &CallVideo::capture);
  m_watchdog.setSingleShot(true);
  connect(&m_watchdog, &QTimer::timeout, this, &CallVideo::cameraFailed);
  connect(&m_timer, &QTimer::timeout, this, &CallVideo::tick);
  connect(
      qApp, &QGuiApplication::applicationStateChanged, this,
      [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationHidden || state == Qt::ApplicationSuspended)
          stopCamera();
      });
}
CallVideo::~CallVideo() {
  if (m_camera) m_camera->stop();
  m_source.setCamera(nullptr);
  m_source.setVideoSink(nullptr);
  m_encoder.reset();
  m_decoder.reset();
  if (m_local) m_local->setVideoFrame({});
  if (m_remote) m_remote->setVideoFrame({});
}

void CallVideo::attach(QVideoSink* local, QVideoSink* remote) {
  m_local = local;
  m_remote = remote;
}

bool CallVideo::canFlip() const {
  return m_enabled && QMediaDevices::videoInputs().size() > 1;
}
void CallVideo::startCamera() {
  if (!m_available || m_enabled || !m_local) return;
  if (!testCamera() && qApp->checkPermission(QCameraPermission{}) !=
                           Qt::PermissionStatus::Granted) {
    emit failed(tr("Allow camera access in system settings"));
    return;
  }
  const auto devices = QMediaDevices::videoInputs();
  if (devices.isEmpty() && !testCamera()) {
    emit failed(tr("Camera unavailable"));
    return;
  }
  m_enabled = true;
  m_rate = {};
  m_failures = 0;
  auto device = QMediaDevices::defaultVideoInput();
  for (const auto& d : devices)
    if (d.position() == QCameraDevice::FrontFace) {
      device = d;
      break;
    }
  selectCamera(device);
}
void CallVideo::selectCamera(const QCameraDevice& device) {
  ++m_generation;
  if (m_encoder) m_encoder->reset();
  m_forceKey = true;
  m_nextEncode = m_clock.elapsed();
  m_localVisible = false;
  if (m_camera) m_camera->stop();
  m_source.setCamera(nullptr);
  m_input.setVideoFrame({});
  if (m_local) m_local->setVideoFrame({});
  if (!testCamera()) {
    m_camera = std::make_unique<QCamera>(device);
    connect(
        m_camera.get(), &QCamera::errorOccurred, this,
        [this, g = m_generation] {
          if (g == m_generation) cameraFailed();
        },
        Qt::QueuedConnection);
    for (const auto& format : device.videoFormats())
      if (format.resolution() == QSize(1280, 720) &&
          format.maxFrameRate() >= 24) {
        m_camera->setCameraFormat(format);
        break;
      }
    m_source.setVideoSink(&m_input);
    m_source.setCamera(m_camera.get());
    m_camera->start();
  }
  m_watchdog.start(6000);
  m_capture.start(33);
  emit changed();
}
void CallVideo::flip() {
  if (!m_camera || !canFlip()) return;
  const auto devices = QMediaDevices::videoInputs();
  if (devices.size() < 2) return;
  const auto current = m_camera->cameraDevice();
  selectCamera(devices[(devices.indexOf(current) + 1) % devices.size()]);
}
void CallVideo::cameraFailed() {
  stopCamera();
  emit failed(tr("Camera unavailable"));
}
void CallVideo::stopCamera() {
  if (!m_enabled) return;
  ++m_generation;
  if (m_encoder) m_encoder->reset();
  m_capture.stop();
  m_watchdog.stop();
  m_enabled = m_localVisible = false;
  if (m_cameraActive) {
    m_cameraActive = false;
    emit cameraActiveChanged(false);
  }
  if (m_camera) m_camera->stop();
  m_source.setCamera(nullptr);
  m_camera.reset();
  m_input.setVideoFrame({});
  if (m_local) m_local->setVideoFrame({});
  if (m_transport) m_transport->discardPending();
  report();
  updateTransport();
  emit changed();
}

void CallVideo::capture() {
  if (!m_enabled) return;
  const auto now = m_clock.elapsed();
  QVideoFrame frame;
  if (testCamera()) {
    QImage img(640, 360, QImage::Format_RGB32);
    img.fill(QColor("#234075"));
    QPainter p(&img);
    p.fillRect(int(now / 4 % 600), 64, 40, 180, Qt::white);
    p.end();
    frame = QVideoFrame(img);
  } else {
    if (!m_fresh.exchange(false)) return;
    frame = m_input.videoFrame();
    if (!frame.isValid()) return;
    frame.setMirrored(m_camera->cameraDevice().position() ==
                      QCameraDevice::FrontFace);
  }
  m_watchdog.start(6000);
  if (m_local) m_local->setVideoFrame(frame);
  if (!m_localVisible) {
    m_localVisible = true;
    if (!m_cameraActive) {
      m_cameraActive = true;
      emit cameraActiveChanged(true);
    }
    report();
    updateTransport();
    emit changed();
  }
  // Both directions use the color matrix negotiated by the first report.
  if (!m_paired || m_lastReport < 0 || m_rate.paused() || m_busy) return;
  const auto q = m_rate.quality();
  if (now + 2 < m_nextEncode) return;
  // Carry fractional frame intervals forward (e.g. 20 fps on a 30 Hz camera).
  m_nextEncode = qMax(m_nextEncode, now - 32) + 1000 / q.fps;
  m_busy = true;
  if (!m_encoder) m_encoder = std::make_unique<Worker>(m_color);
  auto* worker = m_encoder->context;
  const bool key = m_forceKey || now - m_lastKey >= 2000;
  m_forceKey = false;
  QMetaObject::invokeMethod(
      worker, [this, worker, frame, q, key, g = m_generation, now] {
        QSize size;
        const auto data = worker->instance().encode(frame, q, key, size);
        QMetaObject::invokeMethod(this, [this, g, data, size, now, q, key] {
          m_busy = false;
          if (g != m_generation || !m_paired || !m_transport) return;
          if (data.isEmpty()) {
            if (key) m_forceKey = true;
            if (++m_failures >= 30) {
              stopCamera();
              emit failed(tr("Video encoding failed"));
            }
            return;
          }
          m_failures = 0;
          // Capture already skips busy ticks. Reduce resolution only when
          // encoding repeatedly takes more than 1.5 frame intervals.
          if (m_clock.elapsed() - now > 1500 / q.fps) ++m_slow;
          if (data.size() + 40 > MediaTransport::maxVideoBytes ||
              m_clock.elapsed() - now > 250) {
            m_forceKey = m_congested = true;
            return;
          }
          if (CallCodec::isIdr(data)) m_lastKey = now;
          QByteArray packet;
          QDataStream out(&packet, QIODevice::WriteOnly);
          out << g << ++m_sequence << quint32(now) << quint16(size.width())
              << quint16(size.height());
          packet.append(data);
          m_sent += packet.size();
          m_transport->sendFrame(m_pictures.encrypt(packet));
        });
      });
}

void CallVideo::peerStatus(bool paired, bool capable) {
  if (!paired) return;  // brief audio reconnect must not tear down video
  if (m_available == capable) return;
  m_available = capable;
  if (capable) {
    m_timer.start(500);
    report();
  } else {
    m_timer.stop();
    m_peerEnabled = false;
    stopCamera();
    updateTransport();
    clearRemote();
  }
  emit changed();
}

void CallVideo::updateTransport() {
  if (!m_peerEnabled && !m_localVisible) {
    m_paired = false;
    m_transport.reset();
    return;
  }
  if (m_transport) return;
  m_transport = std::make_unique<MediaTransport>(MediaTransport::Kind::Video);
  auto* transport = m_transport.get();
  connect(transport, &MediaTransport::peerStatus, this,
          [this](bool paired, bool) {
            if (paired != m_paired) {
              m_paired = paired;
              m_forceKey = true;
              if (!paired) resetDecoder();
            }
          });
  connect(transport, &MediaTransport::congested, this,
          [this] { m_congested = m_forceKey = true; });
  connect(transport, &MediaTransport::frameReceived, this, &CallVideo::receive);
  connect(
      transport, &MediaTransport::timedOut, this,
      [this, guard = QPointer(transport)] {
        if (!guard) return;
        m_transport.reset();
        m_paired = false;
        resetDecoder();
        updateTransport();
      },
      Qt::QueuedConnection);
  emit transportCreated(transport);
  transport->start();
}

void CallVideo::audioState(int latency, int buffered, bool underrun) {
  m_latency = latency;
  m_buffered = buffered;
  m_starved |= underrun;
}

// 500 ms encrypted reports travel on the independent voice path, including
// during microphone mute. Repeated state heals dropped start/stop messages.
void CallVideo::report() {
  if (!m_available) return;
  QByteArray packet;
  QDataStream out(&packet, QIODevice::WriteOnly);
  const auto now = m_clock.elapsed();
  // A camera switch temporarily clears the local sink, not the user's intent.
  const bool stalled = m_remoteVisible && now - m_lastPicture > 1500;
  quint8 flags = kSupportsBt709 | (m_enabled ? 1 : 0) |
                 (m_peerEnabled && (m_needKey || stalled) ? 2 : 0) |
                 (m_drops > 1 ? 4 : 0);
  if (m_starved) flags |= 8;
  quint32 echo =
      m_lastReport < 0 ? 0 : m_peerTime + quint32(now - m_lastReport);
  out << flags << m_generation << quint32(now) << quint32(m_bytes) << echo;
  m_bytes = m_drops = 0;
  auto encrypted = m_control.encrypt(packet);
  if (!encrypted.isEmpty()) emit control(controlPrefix + encrypted);
}

bool CallVideo::receiveControl(const QByteArray& data) {
  if (!data.startsWith(controlPrefix)) return false;
  const auto bytes = m_control.decrypt(data.mid(controlPrefix.size()));
  if (bytes.size() != 17 || !m_available) return true;
  QDataStream in(bytes);
  quint8 flags;
  quint32 generation, received, echo;
  in >> flags >> generation >> m_peerTime >> received >> echo;
  // Older clients ignore this bit and always encode and display BT.601.
  if (m_lastReport < 0 && (flags & kSupportsBt709)) m_color = VideoColor::BT709;
  m_lastReport = m_clock.elapsed();
  if (echo)
    m_roundTrip = int(qMin(quint32(m_lastReport) - echo, quint32(5000)));
  m_peerStarved |= (flags & 8) != 0;
  m_peerReceived += int(qMin(received, quint32(1000000)));
  if (flags & 2) m_forceKey = true;
  if (flags & 4) m_congested = true;
  bool active = flags & 1;
  if (m_peerGeneration != generation || active != m_peerEnabled) {
    m_peerGeneration = generation;
    m_peerEnabled = active;
    if (active)
      resetDecoder();
    else
      clearRemote();
    updateTransport();
  }
  return true;
}
void CallVideo::tick() {
  auto now = m_clock.elapsed();
  // Explicit camera-off is handled in receiveControl. A socket interruption
  // or a video pause for audio congestion should leave the layout intact.
  if (m_peerEnabled &&
      now - qMax(m_lastReport, m_lastPicture) >= kPictureHoldMs) {
    m_peerEnabled = false;
    clearRemote();
    updateTransport();
  } else if (m_remoteVisible && now - m_lastPicture >= kPictureHoldMs) {
    clearRemote();
  }
  report();
  if (++m_ticks % 2 == 0) {
    if (m_paired && m_enabled) {
      bool before = paused();
      // Allow a reporting window of skew and keyframe bursts.
      bool behind = m_sent > 16000 && m_peerReceived < m_sent / 3;
      m_rate.sample(m_congested || behind || m_slow > 2 || m_latency > 350 ||
                        m_roundTrip > 600 || now - m_lastReport > 2000,
                    m_starved || m_peerStarved || m_latency > 650);
      if (before != paused()) {
        m_forceKey = true;
        emit changed();
      }
    }
    m_starved = m_peerStarved = m_congested = false;
    m_slow = m_sent = m_peerReceived = 0;
  }
}

void CallVideo::resetDecoder() {
  ++m_displayGeneration;
  m_pending.clear();
  m_lastArrival = -1;
  m_jitterMs = 0;
  if (m_decoder) m_decoder->reset();
  m_needKey = true;
  m_received = 0;
}

void CallVideo::clearRemote() {
  resetDecoder();
  m_lastPicture = -1;
  m_lastDisplayed = 0;
  if (m_remote) m_remote->setVideoFrame({});
  if (m_remoteVisible) {
    m_remoteVisible = false;
    emit changed();
  }
}
void CallVideo::receive(const QByteArray& encrypted) {
  if (!m_peerEnabled) return;
  const auto packet = m_pictures.decrypt(encrypted);
  if (packet.size() <= 16) return;
  QDataStream in(packet);
  quint32 generation, sequence, stamp;
  quint16 w, h;
  in >> generation >> sequence >> stamp >> w >> h;
  if (generation != m_peerGeneration || !CallCodec::validSize({w, h})) return;
  m_bytes += packet.size();
  if (m_received && sequence != m_received + 1) {
    m_needKey = true;
    ++m_drops;
  }
  m_received = sequence;
  // Measure variations in transit time independently of the sender's FPS.
  const auto now = m_clock.elapsed();
  if (m_lastArrival >= 0) {
    const auto delta = (now - m_lastArrival) - qint32(stamp - m_lastStamp);
    m_jitterMs += (qMin<qint64>(qAbs(delta), 200) - m_jitterMs) / 8;
  }
  m_lastArrival = now;
  m_lastStamp = stamp;

  // TCP can deliver a complete burst while MediaCodec is busy. Keep the
  // P-frames in order; after an overflow only a new IDR is safe to decode.
  if (m_pending.size() >= kMaxQueuedFrames ||
      (!m_pending.isEmpty() &&
       qint32(stamp - m_pending.head().stamp) > kMaxQueueMs)) {
    m_drops += m_pending.size();
    m_pending.clear();
    m_needKey = true;
  }
  const auto bytes = packet.mid(16);
  if (m_needKey && !CallCodec::isIdr(bytes)) return;
  m_needKey = false;
  m_pending.enqueue({bytes, QSize(w, h), stamp});
  decodeNext();
}

void CallVideo::decodeNext() {
  if (m_decoding || m_pending.isEmpty()) return;
  m_decoding = true;
  if (!m_decoder) m_decoder = std::make_unique<Worker>(m_color);
  auto* worker = m_decoder->context;
  QMetaObject::invokeMethod(
      worker,
      [this, worker, picture = m_pending.dequeue(), g = m_displayGeneration] {
        bool pending = false;
        auto frame =
            worker->instance().decode(picture.bytes, picture.size, pending);
        QMetaObject::invokeMethod(
            this, [this, frame, pending, stamp = picture.stamp, g] {
              m_decoding = false;
              if (g == m_displayGeneration) {
                if (frame.isValid()) {
                  display(frame, stamp, g);
                } else if (!pending) {
                  ++m_drops;
                  while (!m_pending.isEmpty() &&
                         !CallCodec::isIdr(m_pending.head().bytes))
                    m_pending.dequeue();
                  if (m_pending.isEmpty()) m_needKey = true;
                }
              }
              decodeNext();
            });
      });
}
void CallVideo::display(const QVideoFrame& frame, quint32 stamp,
                        quint32 generation) {
  // Estimate the peer's playout clock from its encrypted audio-path timestamp
  // and our live jitter buffer. Never hold up the voice stream for video.
  const qint64 age =
      qint32(m_peerTime - stamp) + m_clock.elapsed() - m_lastReport;
  const int jitterTarget = qBound(50, 50 + qRound(3 * m_jitterMs), 160);
  const int target = qMax(m_buffered, jitterTarget);
  if (age > target + 350) {
    ++m_drops;
    return;
  }
  const auto delay = qBound<qint64>(0LL, target - age, 200LL);
  QTimer::singleShot(int(delay), this, [this, frame, generation, stamp] {
    if (generation != m_displayGeneration || !m_remote) return;
    if (m_remoteVisible && qint32(stamp - m_lastDisplayed) <= 0) return;
    m_lastDisplayed = stamp;
    m_lastPicture = m_clock.elapsed();
    m_remote->setVideoFrame(frame);
    if (!m_remoteVisible) {
      m_remoteVisible = true;
      emit changed();
    }
  });
}
