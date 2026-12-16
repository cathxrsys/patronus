// Launched by TestQtCallVideo against the Go TLS relay.
#include <sodium.h>

#include <QDataStream>
#include <QDebug>
#include <QEventLoop>
#include <QGuiApplication>
#include <QIODevice>
#include <QImage>
#include <QPainter>

#include "callvideo.h"
#include "connectiontransport.h"

namespace {
void verifyColors(VideoColor color) {
  const bool useBt709 = color == VideoColor::BT709;
  const VideoQuality q{1280, 720, 30, 2800000};
  QImage image(q.size(false), QImage::Format_RGB32);
  const Qt::GlobalColor bars[] = {Qt::black, Qt::white, Qt::red, Qt::green,
                                  Qt::blue};
  QPainter painter(&image);
  for (int i = 0; i < 5; ++i) painter.fillRect(i * 256, 0, 256, 720, bars[i]);
  painter.end();
  CallCodec encoder(color), decoder(color);
  QSize size;
  const auto bytes = encoder.encode(QVideoFrame(image), q, true, size);
  bool pending = false;
  auto frame = decoder.decode(bytes, size, pending);
  const auto format = frame.surfaceFormat();
  using Format = QVideoFrameFormat;
  if (!frame.isValid() || format.colorRange() != Format::ColorRange_Video ||
      format.colorSpace() !=
          (useBt709 ? Format::ColorSpace_BT709 : Format::ColorSpace_BT601) ||
      format.colorTransfer() != (useBt709 ? Format::ColorTransfer_BT709
                                          : Format::ColorTransfer_BT601) ||
      !frame.map(QVideoFrame::ReadOnly))
    qFatal("Incorrect color metadata");

  // Check the actual samples, since matching encoder/decoder mistakes can
  // cancel out when checking just the rendered RGB image.
  constexpr int hd[][3] = {{16, 128, 128},
                           {235, 128, 128},
                           {63, 102, 240},
                           {173, 42, 26},
                           {32, 240, 118}};
  constexpr int legacy[][3] = {{16, 128, 128},
                               {235, 128, 128},
                               {81, 90, 240},
                               {145, 54, 34},
                               {41, 240, 110}};
  for (int i = 0; i < 5; ++i) {
    for (int p = 0; p < 3; ++p) {
      const int scale = p == 0 ? 1 : 2;
      const int at =
          (360 / scale) * frame.bytesPerLine(p) + (256 * i + 128) / scale;
      const int expected = useBt709 ? hd[i][p] : legacy[i][p];
      if (qAbs(frame.bits(p)[at] - expected) > 3)
        qFatal("Unexpected bar %d plane %d: got %d expected %d", i, p,
               frame.bits(p)[at], expected);
    }
  }
  frame.unmap();
}

void verifyMedia() {
  verifyColors(VideoColor::BT709);
  verifyColors(VideoColor::BT601);
  using Purpose = VideoFrameCipher::Purpose;
  std::vector<uint8_t> a(32, 1), b(32, 2);
  VideoFrameCipher alice(Purpose::Pictures, a, b), bob(Purpose::Pictures, b, a),
      control(Purpose::Control, b, a);
  FrameCipher audio;
  auto packet = alice.encrypt("frame");
  auto damaged = packet;
  damaged.back() ^= 1;
  if (!audio.decrypt(packet, a).isEmpty() ||
      !control.decrypt(packet).isEmpty() || !bob.decrypt(damaged).isEmpty() ||
      bob.decrypt(packet) != "frame" || !bob.decrypt(packet).isEmpty())
    qFatal("Video keys or counters not isolated");

  CallCodec encoder, decoder;
  VideoRate rate;
  const auto initial = rate.quality().width;
  rate.sample(true, false);
  if (rate.quality().width != initial) qFatal("Overreacted to a single burst");
  rate.sample(false, false);
  for (int i = 0; i < 8; ++i) rate.sample(true, false);
  if (!rate.paused()) qFatal("Did not protect voice");
  for (int i = 0; i < 3; ++i) rate.sample(false, false);
  if (rate.paused() || rate.quality().fps != 5) qFatal("Did not recover");
  for (int level = 0; level < 6; ++level) {
    const auto q = rate.quality();
    for (bool portrait : {false, true}) {
      QImage image(q.size(portrait), QImage::Format_RGB32);
      image.fill(Qt::red);
      QSize size;
      auto data = encoder.encode(QVideoFrame(image), q, true, size);
      bool pending = false;
      auto frame = decoder.decode(data, size, pending);
      if (!CallCodec::isIdr(data) || !frame.isValid() ||
          frame.size() != image.size() ||
          qRed(frame.toImage().pixel(10, 10)) < 180)
        qFatal("Bad H.264 round trip at %dx%d", size.width(), size.height());
    }
    for (int i = 0; i < 3; ++i) rate.sample(false, false);
  }
  if (rate.quality().fps != 30) qFatal("Quality did not recover");
  rate.sample(false, true);
  if (rate.quality().width != initial) qFatal("Did not prioritize audio");
}

void verifyBurst(bool waitForExpiry) {
  using Purpose = VideoFrameCipher::Purpose;
  std::vector<uint8_t> a(32, 1), b(32, 2);
  VideoFrameCipher control(Purpose::Control, a, b),
      frames(Purpose::Pictures, a, b);
  QVideoSink sink;
  CallVideo video(b, a);
  video.attach(nullptr, &sink);
  QPointer<MediaTransport> stream;
  QObject::connect(&video, &CallVideo::transportCreated,
                   [&](MediaTransport* socket) { stream = socket; });
  video.peerStatus(true, true);
  auto report = [&](bool active, quint32 generation) {
    QByteArray bytes;
    QDataStream out(&bytes, QIODevice::WriteOnly);
    out << quint8(active) << generation << quint32(1000) << quint32(0)
        << quint32(0);
    video.receiveControl(QByteArray(8, char(0xff)) + control.encrypt(bytes));
  };
  report(true, 1);
  if (!stream) qFatal("No receiver");
  stream->peerStatus(true, false);
  int decoded = 0;
  QObject::connect(&sink, &QVideoSink::videoFrameChanged,
                   [&](const QVideoFrame& frame) {
                     if (frame.isValid()) ++decoded;
                   });
  CallCodec encoder(
      VideoColor::BT601);  // simulate a client without the capability bit
  const auto q = VideoRate().quality();
  QImage image(q.size(false), QImage::Format_RGB32);
  for (int i = 0; i < 5; ++i) {
    image.fill(QColor(50 + 20 * i, 30, 20));
    QSize size;
    const auto data = encoder.encode(QVideoFrame(image), q, i == 0, size);
    if (data.isEmpty()) qFatal("Could not create test frame");
    QByteArray packet;
    QDataStream out(&packet, QIODevice::WriteOnly);
    out << quint32(1) << quint32(i + 1) << quint32(1000 + 40 * i)
        << quint16(size.width()) << quint16(size.height());
    stream->frameReceived(frames.encrypt(packet + data));
  }
  auto wait = [](int ms) {
    QEventLoop loop;
    QTimer::singleShot(ms, Qt::PreciseTimer, &loop, &QEventLoop::quit);
    loop.exec();
  };
  wait(550);
  if (decoded != 5 || !video.remoteVisible())
    qFatal("Lost frames during TCP burst: %d", decoded);
  if (sink.videoFrame().surfaceFormat().colorSpace() !=
      QVideoFrameFormat::ColorSpace_BT601)
    qFatal("Legacy sender must use BT.601");
  stream->peerStatus(false, false);
  report(true, 2);
  wait(waitForExpiry ? 28200 : 1800);
  if (!video.remoteVisible() || !sink.videoFrame().isValid())
    qFatal("Flicker on reconnect or camera switch");
  if (waitForExpiry) {
    wait(2600);
    if (video.remoteVisible() || sink.videoFrame().isValid())
      qFatal("Stale frame");
  } else {
    report(false, 3);
    if (video.remoteVisible() || sink.videoFrame().isValid())
      qFatal("Delayed camera off");
  }
}

struct Endpoint : QObject {
  ConnectionTransport chat;
  MediaTransport audio;
  QPointer<MediaTransport> stream;
  QVideoSink local, remote;
  CallVideo video;
  int decoded = 0, tickets = 0, cameraTransitions = 0;
  Endpoint(QString address, char own, char peer)
      : video(std::vector<uint8_t>(32, own), std::vector<uint8_t>(32, peer)) {
    QString id = QByteArray(32, own).toHex();
    video.attach(&local, &remote);
    connect(&video, &CallVideo::cameraActiveChanged, this, [this](bool active) {
      ++cameraTransitions;
      if (active != bool(cameraTransitions % 2) ||
          active != video.cameraActive() ||
          (active && !local.videoFrame().isValid()))
        qFatal("Invalid local camera transition");
    });
    connect(&remote, &QVideoSink::videoFrameChanged, this,
            [this](const QVideoFrame& frame) {
              if (!frame.isValid()) return;
              if (frame.surfaceFormat().colorSpace() !=
                  QVideoFrameFormat::ColorSpace_BT709)
                qFatal("Two updated clients must use BT.709");
              ++decoded;
            });
    connect(
        &chat, &ConnectionTransport::connectionStatusChanged, this,
        [this](const QString&, int state) {
          if (state == int(ConnectionTransport::ConnectionStatus::Connected))
            audio.start();
        });
    connect(&audio, &MediaTransport::peerStatus, &video,
            &CallVideo::peerStatus);
    connect(&audio, &MediaTransport::frameReceived, &video,
            &CallVideo::receiveControl);
    connect(&video, &CallVideo::control, &audio, &MediaTransport::sendFrame);
    connect(&video, &CallVideo::failed, this,
            [](const QString& reason) { qFatal("%s", qPrintable(reason)); });
    auto request = [this, id, peer](bool picture) {
      if (picture) ++tickets;
      auto req = QByteArray::fromHex(picture ? "0e00000002" : "0d00000001");
      chat.sendBinaryMessage(id, req + QByteArray(32, peer) +
                                     QByteArray::fromHex("0000000000000063"));
    };
    connect(&audio, &MediaTransport::ticketNeeded, this,
            [request] { request(false); });
    connect(&video, &CallVideo::transportCreated, this,
            [this, request](MediaTransport* socket) {
              stream = socket;
              connect(socket, &MediaTransport::ticketNeeded, this,
                      [request] { request(true); });
            });
    connect(&chat, &ConnectionTransport::binaryMessageReceived, this,
            [this, id](const QString&, const QByteArray& response) {
              if (response.size() != 37) qFatal("Bad ticket");
              auto* socket = response[0] == 23 ? &audio : stream.data();
              if (socket)
                socket->open(QUrl(chat.httpsBaseUrl(id)), response.mid(5),
                             chat.acceptedSslErrors(id));
            });
    chat.addServer(id, address + "/test-chat/" + id);
  }
};
}  // namespace

int main(int argc, char** argv) {
  QGuiApplication app(argc, argv);
  if (sodium_init() < 0) return 1;
  verifyMedia();
  const bool expiry = argc > 1 && QByteArray(argv[1]) == "--expiry";
  verifyBurst(expiry);
  if (argc == 1 || expiry) return 0;
  Endpoint a(argv[1], 1, 2), b(argv[1], 2, 1);
  QTimer poll;
  int step = 0, before = 0;
  QObject::connect(&poll, &QTimer::timeout, &app, [&] {
    switch (step) {
      case 0:
        if (!a.video.available() || !b.video.available()) return;
        if (a.stream || b.stream) qFatal("Idle video socket");
        a.video.startCamera();
        a.video.stopCamera();
        if (a.cameraTransitions) qFatal("Camera canceled before first frame");
        a.video.startCamera();
        break;
      case 1:
        if (b.decoded < 4) return;
        if (b.video.enabled() || !a.video.localVisible() ||
            b.cameraTransitions || a.cameraTransitions != 1)
          qFatal("Unexpected camera state");
        b.video.startCamera();
        break;
      case 2:
        if (a.decoded < 4 || a.tickets < 2) return;
        before = b.decoded;
        b.video.stopCamera();
        if (b.cameraTransitions != 2 || a.cameraTransitions != 1)
          qFatal("Camera state changed during reconnect or remote stop");
        break;
      case 3:
        if (a.video.remoteVisible() || b.decoded < before + 5) return;
        if (!a.video.localVisible()) qFatal("Local video disappeared");
        a.video.stopCamera();
        break;
      case 4:
        if (a.stream || b.stream || b.video.remoteVisible()) return;
        before = b.decoded;
        a.video.startCamera();
        break;
      case 5:
        if (b.decoded < before + 3) return;
        if (a.cameraTransitions != 3 || b.cameraTransitions != 2)
          qFatal("Incorrect camera state after restart");
        app.quit();
        break;
    }
    qInfo() << "Video step" << step << "decoded" << a.decoded << b.decoded;
    ++step;
  });
  poll.start(100);
  QTimer::singleShot(23000, &app,
                     [&] { qFatal("Timeout in video step %d", step); });
  return app.exec();
}
