#include "videonotecapture.h"

#include <QCoreApplication>
#include <QMediaDevices>
#include <QMediaFormat>
#include <QPainter>
#include <QPainterPath>

#include "videonotefile.h"

namespace {
constexpr int side = 480;
QVideoFrameFormat videoFormat() {
  QVideoFrameFormat format({side, side}, QVideoFrameFormat::Format_NV12);
  format.setStreamFrameRate(30);
  format.setColorSpace(QVideoFrameFormat::ColorSpace_BT601);
  format.setColorRange(QVideoFrameFormat::ColorRange_Video);
  return format;
}

// Use 8-bit 4:2:0 explicitly. RGB input can make FFmpeg select a 10-bit
// profile that many hardware H.264 encoders cannot accept.
QVideoFrame encodeInput(const QImage& image) {
  QVideoFrame result(videoFormat());
  if (!result.map(QVideoFrame::WriteOnly)) return {};
  for (int y = 0; y < side; y += 2) {
    auto* uv = result.bits(1) + y / 2 * result.bytesPerLine(1);
    for (int x = 0; x < side; x += 2) {
      int r = 0, g = 0, b = 0;
      for (int row = y; row < y + 2; ++row) {
        const auto* src =
            reinterpret_cast<const QRgb*>(image.constScanLine(row));
        auto* luma = result.bits(0) + row * result.bytesPerLine(0);
        for (int col = x; col < x + 2; ++col) {
          const QRgb pixel = src[col];
          r += qRed(pixel);
          g += qGreen(pixel);
          b += qBlue(pixel);
          luma[col] = 16 + ((66 * qRed(pixel) + 129 * qGreen(pixel) +
                             25 * qBlue(pixel) + 128) >>
                            8);
        }
      }
      uv[x] = 128 + ((-38 * r - 74 * g + 112 * b + 512) >> 10);
      uv[x + 1] = 128 + ((112 * r - 94 * g - 18 * b + 512) >> 10);
    }
  }
  result.unmap();
  return result;
}

QImage roundFrame(const QVideoFrame& frame, qint64 timeMs) {
  QImage image(side, side, QImage::Format_ARGB32);
  image.fill(Qt::black);
  QPainter painter(&image);
  painter.setRenderHints(QPainter::Antialiasing |
                         QPainter::SmoothPixmapTransform);
  QPainterPath circle;
  circle.addEllipse(image.rect());
  painter.setClipPath(circle);
  painter.translate(side / 2, side / 2);
#if defined(QT_DEBUG) && !defined(Q_OS_ANDROID)
  if (VideoNoteCapture::virtualCamera()) {
    QLinearGradient gradient(-240, -240, 240, 240);
    gradient.setColorAt(0, QColor("#172042"));
    gradient.setColorAt(1, QColor("#567cfa"));
    painter.fillRect(-240, -240, 480, 480, gradient);
    painter.setPen(Qt::white);
    painter.setFont(QFont("Sans", 22));
    painter.drawText(QRect(-220, -60, 440, 120), Qt::AlignCenter,
                     QString("Patronus\n%1 s").arg(timeMs / 1000., 0, 'f', 1));
    painter.rotate(timeMs * .12);
    painter.setBrush(Qt::white);
    painter.drawEllipse(QPoint(0, -180), 18, 18);
    return image;
  }
#else
  Q_UNUSED(timeMs);
#endif
  const auto source = frame.toImage();
  if (source.isNull()) return {};
  const int size = std::min(source.width(), source.height());
  if (frame.mirrored()) painter.scale(-1, 1);
  painter.rotate(static_cast<int>(frame.rotation()));
  painter.drawImage(QRect(-side / 2, -side / 2, side, side), source,
                    QRect((source.width() - size) / 2,
                          (source.height() - size) / 2, size, size));
  return image;
}
}  // namespace

bool VideoNoteCapture::virtualCamera() {
#if defined(QT_DEBUG) && !defined(Q_OS_ANDROID)
  return qEnvironmentVariableIntValue("PATRONUS_TEST_CAMERA") == 1;
#else
  return false;
#endif
}

VideoNoteCapture::VideoNoteCapture(QObject* parent) : QObject(parent) {}

VideoNoteCapture::~VideoNoteCapture() {
  if (m_thread) m_thread->quit();
}

void VideoNoteCapture::start(QVideoSink* preview, const QAudioDevice& device,
                             const QString& cameraId) {
  if (m_worker || m_cancelled) return;
  if (!preview) return emit failed(tr("Camera unavailable"));
  m_preview = preview;
  m_thread = new QThread();
  m_thread->setObjectName("VideoNoteCapture");
  m_worker = new VideoNoteWorker();
  m_worker->moveToThread(m_thread);
  connect(m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
  connect(m_thread, &QThread::finished, m_thread, &QObject::deleteLater);
  connect(qApp, &QCoreApplication::aboutToQuit, m_thread,
          [thread = m_thread.data()] {
            thread->quit();
            thread->wait();
          });
  connect(m_worker, &VideoNoteWorker::cameraState, this,
          [this](bool flip, bool light, bool on) {
            m_canFlip = flip;
            m_hasTorch = light;
            m_torch = on;
            emit cameraChanged();
          });
  connect(m_worker, &VideoNoteWorker::frameReady, this,
          [this](const QVideoFrame& video) {
            if (!m_cancelled && m_preview) m_preview->setVideoFrame(video);
            QMetaObject::invokeMethod(m_worker,
                                      &VideoNoteWorker::frameDelivered,
                                      Qt::QueuedConnection);
          });
  connect(m_worker, &VideoNoteWorker::cameraReady, this,
          &VideoNoteCapture::cameraReady);
  connect(m_worker, &VideoNoteWorker::durationChanged, this, [this](int ms) {
    m_duration = ms;
    emit durationChanged();
  });
  connect(m_worker, &VideoNoteWorker::pauseChanged, this, [this](bool paused) {
    m_paused = paused;
    emit stateChanged();
  });
  connect(m_worker, &VideoNoteWorker::failed, this, &VideoNoteCapture::failed);
  connect(m_worker, &VideoNoteWorker::finished, this,
          [this](std::shared_ptr<QIODevice> recording) {
            if (!m_cancelled) m_recording = std::move(recording);
            emit finished();
          });
  m_thread->start();
  QMetaObject::invokeMethod(
      m_worker,
      [worker = m_worker, device, cameraId] {
        worker->start(device, cameraId);
      },
      Qt::QueuedConnection);
}

void VideoNoteCapture::flip() {
  if (m_worker)
    QMetaObject::invokeMethod(m_worker, &VideoNoteWorker::flip,
                              Qt::QueuedConnection);
}

void VideoNoteCapture::toggleTorch() {
  if (m_worker)
    QMetaObject::invokeMethod(m_worker, &VideoNoteWorker::toggleTorch,
                              Qt::QueuedConnection);
}

void VideoNoteCapture::togglePause() {
  if (m_worker)
    QMetaObject::invokeMethod(m_worker, &VideoNoteWorker::togglePause,
                              Qt::QueuedConnection);
}

void VideoNoteCapture::finish(bool send) {
  if (!send) m_cancelled = true;
  if (!m_worker) return emit finished();
  QMetaObject::invokeMethod(
      m_worker, [worker = m_worker, send] { worker->finish(send); },
      Qt::QueuedConnection);
}

std::shared_ptr<QIODevice> VideoNoteCapture::takeRecording() {
  return std::move(m_recording);
}

struct VideoNoteWorker::Media {
  std::unique_ptr<QMediaPlayer> probe;
  QMediaCaptureSession source, output;
  QVideoSink sink;
  std::unique_ptr<QCamera> camera;
  QAudioInput audio;
  QVideoFrameInput input;
  QMediaRecorder recorder;
};

VideoNoteWorker::VideoNoteWorker() : m_timer(this), m_timeout(this) {
  m_timeout.setSingleShot(true);
  connect(&m_timeout, &QTimer::timeout, this,
          [this] { fail(VideoNoteCapture::tr("Camera unavailable")); });
  m_timer.setTimerType(Qt::PreciseTimer);
  connect(&m_timer, &QTimer::timeout, this, &VideoNoteWorker::tick);
}

VideoNoteWorker::~VideoNoteWorker() {
  if (!m_media) return;
  disconnect(&m_media->recorder, nullptr, this, nullptr);
  if (m_media->camera) m_media->camera->stop();
  m_media->recorder.stop();
}

bool VideoNoteWorker::paused() const {
  return m_media->recorder.recorderState() == QMediaRecorder::PausedState;
}
void VideoNoteWorker::updateCameraState() {
  emit cameraState(m_media->camera && QMediaDevices::videoInputs().size() > 1,
                   hasTorch(), torch());
}
bool VideoNoteWorker::hasTorch() const {
  return m_media->camera &&
         m_media->camera->isTorchModeSupported(QCamera::TorchOn);
}
bool VideoNoteWorker::torch() const {
  return m_media->camera && m_media->camera->torchMode() == QCamera::TorchOn;
}
void VideoNoteWorker::toggleTorch() {
  if (m_media && !m_finishing && hasTorch())
    m_media->camera->setTorchMode(torch() ? QCamera::TorchOff
                                          : QCamera::TorchOn);
}
void VideoNoteWorker::togglePause() {
  if (!m_started || m_finishing) return;
  if (paused()) {
    // The recorder removes pauses from audio. Frame input has its own clock.
    m_pausedUs += m_clock.nsecsElapsed() / 1000 - m_pausedAt;
    m_media->recorder.record();
  } else {
    m_pausedAt = m_clock.nsecsElapsed() / 1000;
    m_media->recorder.pause();
  }
}

void VideoNoteWorker::selectCamera(const QCameraDevice& device) {
  if (m_media->camera) {
    m_media->camera->setTorchMode(QCamera::TorchOff);
    m_media->camera->stop();
    m_media->source.setCamera(nullptr);
  }
  m_waitingForCamera = true;
  m_media->sink.setVideoFrame({});
  m_media->camera = std::make_unique<QCamera>(device);
  connect(m_media->camera.get(), &QCamera::errorOccurred, this,
          [this](auto, const QString& reason) { fail(reason); });
  connect(m_media->camera.get(), &QCamera::torchModeChanged, this,
          &VideoNoteWorker::updateCameraState);
  connect(m_media->camera.get(), &QCamera::activeChanged, this,
          &VideoNoteWorker::updateCameraState);
  for (const auto& format : device.videoFormats()) {
    if (format.resolution() == QSize(1280, 720) &&
        format.maxFrameRate() >= 24) {
      m_media->camera->setCameraFormat(format);
      break;
    }
  }
  m_media->source.setCamera(m_media->camera.get());
  m_timeout.start(8000);
  m_media->camera->start();
  updateCameraState();
}

void VideoNoteWorker::flip() {
  if (!m_media || !m_media->camera || m_finishing) return;
  const auto cameras = QMediaDevices::videoInputs();
  if (cameras.size() < 2) return;
  const auto current = m_media->camera->cameraDevice();
  for (const auto& device : cameras) {
    if (device.position() != current.position()) return selectCamera(device);
  }
  selectCamera(cameras.at((cameras.indexOf(current) + 1) % cameras.size()));
}

void VideoNoteWorker::start(const QAudioDevice& device,
                            const QString& cameraId) {
  if (m_finishing || m_media) return;
  m_media = std::make_unique<Media>();
  connect(&m_media->sink, &QVideoSink::videoFrameChanged, this,
          [this](const QVideoFrame& frame) {
            if (frame.isValid() && !m_finishing) m_timeout.start(5000);
          });
  connect(&m_media->recorder, &QMediaRecorder::errorOccurred, this,
          [this](auto, const QString& reason) { fail(reason); });
  connect(&m_media->recorder, &QMediaRecorder::recorderStateChanged, this,
          [this](auto state) {
            emit pauseChanged(paused());
            if (state == QMediaRecorder::StoppedState)
              QTimer::singleShot(0, this, &VideoNoteWorker::stopped);
          });
  connect(&m_media->recorder, &QMediaRecorder::durationChanged, this,
          [this](qint64 ms) {
            if (!m_finishing && ms > m_duration) {
              m_duration = ms;
              emit durationChanged(m_duration);
            }
          });

  if (device.isNull())
    return fail(VideoNoteCapture::tr("Microphone unavailable"));
  m_media->audio.setDevice(device);
  m_media->output.setAudioInput(&m_media->audio);
  m_media->output.setVideoFrameInput(&m_media->input);
  m_media->output.setRecorder(&m_media->recorder);
  if (!m_media->recorder.isAvailable())
    return fail(VideoNoteCapture::tr("Could not record video with sound"));
  QMediaFormat format(QMediaFormat::MPEG4);
  format.setVideoCodec(QMediaFormat::VideoCodec::H264);
  format.setAudioCodec(QMediaFormat::AudioCodec::AAC);
  m_media->recorder.setMediaFormat(format);
  m_media->recorder.setVideoResolution(side, side);
  m_media->recorder.setVideoFrameRate(30);
  m_media->recorder.setEncodingMode(QMediaRecorder::AverageBitRateEncoding);
  m_media->recorder.setVideoBitRate(1000000);
  m_media->recorder.setAudioBitRate(64000);
  m_media->recorder.setAudioChannelCount(1);
  m_mp4 = std::make_shared<VideoNoteFile>();
  if (!m_mp4->begin())
    return fail(VideoNoteCapture::tr("Could not save video"));
  m_media->recorder.setOutputDevice(m_mp4.get());
  m_media->source.setVideoSink(&m_media->sink);
  m_timer.start(33);
  if (VideoNoteCapture::virtualCamera()) return;
  const auto cameras = QMediaDevices::videoInputs();
  if (cameras.isEmpty())
    return fail(VideoNoteCapture::tr("Camera unavailable"));
  if (!cameraId.isEmpty()) {
    for (const auto& device : cameras)
      if (device.id().toBase64() == cameraId.toLatin1())
        return selectCamera(device);
  }
  for (const auto& device : cameras) {
    if (device.position() == QCameraDevice::FrontFace)
      return selectCamera(device);
  }
  selectCamera(cameras.first());
}

void VideoNoteWorker::tick() {
  const auto frame = m_media->sink.videoFrame();
  if (!VideoNoteCapture::virtualCamera() && !frame.isValid()) return;
  const auto image = roundFrame(frame, m_started ? m_clock.elapsed() : 0);
  if (image.isNull()) return fail(VideoNoteCapture::tr("Camera unavailable"));
  if (!m_started) {
    m_clock.start();
    m_started = true;
    m_media->recorder.record();
  }
  if (m_finishing) return;
  auto video = encodeInput(image);
  if (!video.isValid())
    return fail(VideoNoteCapture::tr("Could not save video"));
  video.setStartTime(m_clock.nsecsElapsed() / 1000 - m_pausedUs);
  video.setEndTime(video.startTime() + 33333);
  if (!m_framePending) {
    m_framePending = true;
    emit frameReady(video);
    if (m_waitingForCamera) {
      m_waitingForCamera = false;
      emit cameraReady(
          m_media->camera ? QString::fromLatin1(
                                m_media->camera->cameraDevice().id().toBase64())
                          : QString());
    }
  }
  // A busy encoder may reject a frame. Keep the live preview responsive
  // and use the next timestamp instead of queueing stale camera images.
  if (!paused()) m_media->input.sendVideoFrame(video);
}

void VideoNoteWorker::fail(const QString& error) {
  m_error =
      error.isEmpty() ? VideoNoteCapture::tr("Could not save video") : error;
  finish(false);
}

void VideoNoteWorker::finish(bool send) {
  if (m_finishing) {
    if (!send) m_send = false;
    return;
  }
  m_finishing = true;
  if (!m_media) return emit finished({});
  m_send = send;
  m_timer.stop();
  m_timeout.stop();
  if (m_media->camera) m_media->camera->stop();
  if (m_media->recorder.recorderState() == QMediaRecorder::StoppedState)
    QTimer::singleShot(0, this, &VideoNoteWorker::stopped);
  else
    m_media->recorder.stop();
}

void VideoNoteWorker::stopped() {
  if (std::exchange(m_stopped, true)) return;
  m_timer.stop();
  m_timeout.stop();
  if (m_media->camera) m_media->camera->stop();
  m_media->recorder.setOutputDevice(nullptr);
  if (!m_error.isEmpty()) return emit failed(m_error);
  if (!m_finishing || m_media->recorder.error() != QMediaRecorder::NoError)
    return emit failed(VideoNoteCapture::tr("Could not save video"));
  if (!m_send) return emit finished({});
  if (!m_mp4 || !m_mp4->size())
    return emit failed(VideoNoteCapture::tr("Could not save video"));

  // Some devices silently produce an audio-only or video-only file if a
  // source fails. Check the finalized container before handing it to ARC.
  if (!m_mp4->finalize())
    return emit failed(VideoNoteCapture::tr("Could not save video"));
  m_media->probe = std::make_unique<QMediaPlayer>();
  connect(
      m_media->probe.get(), &QMediaPlayer::mediaStatusChanged, this,
      [this](QMediaPlayer::MediaStatus status) {
        if (!m_media->probe) return;
        if (status != QMediaPlayer::LoadedMedia &&
            status != QMediaPlayer::InvalidMedia)
          return;
        if (!m_send) return emit finished({});
        if (status == QMediaPlayer::InvalidMedia ||
            m_media->probe->audioTracks().isEmpty() ||
            m_media->probe->videoTracks().isEmpty())
          return emit failed(
              VideoNoteCapture::tr("Could not record video with sound"));
        // The last durationChanged signal can precede the encoder flush.
        // Use the finalized media for both the minimum and the sent duration.
        const auto duration = m_media->probe->duration();
        if (duration > 0 && duration != m_duration) {
          m_duration = duration;
          emit durationChanged(m_duration);
        }
        if (m_duration < 400)
          return emit failed(VideoNoteCapture::tr("Video message is too short"));
        m_media->probe.reset();
        if (!m_mp4->seek(0))
          return emit failed(VideoNoteCapture::tr("Could not save video"));
        m_mp4->moveToThread(nullptr);
        emit finished(std::move(m_mp4));
      },
      Qt::QueuedConnection);
  m_media->probe->setSourceDevice(m_mp4.get());
}
