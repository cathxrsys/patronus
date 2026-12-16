// Launched by TestQtAudioTransport against the real Go relay over TLS.
#include <opus/opus.h>
#include <sodium.h>

#include <QCoreApplication>
#include <QDebug>
#include <QElapsedTimer>
#include <QtEndian>
#include <cmath>
#include <memory>

#include "audioframecipher.h"
#include "connectiontransport.h"
#include "mediatransport.h"

class Endpoint : public QObject {
 public:
  Endpoint(const QString& address, char own, char peer) {
    const QString id = QByteArray(32, own).toHex();
    chat.setDeadConnectionTimeout(60000);
    // Fixed test keys with opposite send/receive directions on the peers.
    const std::vector<uint8_t> sendKey(32, own), receiveKey(32, peer);
    int status = 0;
    encoder = opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &status);
    if (!encoder) qFatal("Cannot initialize encoder");
    decoder = opus_decoder_create(48000, 1, &status);
    if (!decoder) qFatal("Cannot initialize decoder");
    opus_encoder_ctl(encoder, OPUS_SET_BITRATE(32000));
    for (int i = 0; i < 960; ++i)
      samples[i] =
          qint16(6000 * std::sin(i * own * 2 * 3.141592653589793 / 96));

    connect(
        &chat, &ConnectionTransport::connectionStatusChanged, this,
        [this](const QString&, int status) {
          if (status == int(ConnectionTransport::ConnectionStatus::Connected))
            media.start();
        });
    connect(&media, &MediaTransport::relayLatencyChanged, this,
            [this](int ms) { latency = ms; });
    connect(&media, &MediaTransport::ticketNeeded, this, [this, id, peer] {
      ++requests;
      QByteArray request = QByteArray::fromHex("0d00000001");
      request += QByteArray(32, peer);
      request += QByteArray::fromHex("0000000000000063");
      chat.sendBinaryMessage(id, request);
    });
    connect(&chat, &ConnectionTransport::binaryMessageReceived, this,
            [this, id](const QString&, const QByteArray& response) {
              if (response.size() != 37 || response[0] != 23)
                qFatal("Unexpected chat payload");
              media.open(QUrl(chat.httpsBaseUrl(id)), response.mid(5),
                         chat.acceptedSslErrors(id));
            });
    connect(
        &media, &MediaTransport::audioFrameReceived, this,
        [this, receiveKey](const QByteArray& frame) {
          auto tampered = frame;
          tampered.back() ^= 1;
          if (!cipher.decrypt(tampered, receiveKey).isEmpty())
            qFatal("Accepted corrupted audio");
          const auto opus = cipher.decrypt(frame, receiveKey);
          if (opus.isEmpty() || !cipher.decrypt(frame, receiveKey).isEmpty())
            qFatal("Authentication or replay check failed");
          qint16 pcm[960];
          if (opus_decode(
                  decoder,
                  reinterpret_cast<const unsigned char*>(opus.constData()),
                  opus.size(), pcm, 960, 0) != 960)
            qFatal("Unexpected decoded audio length");
          last = qFromLittleEndian<quint64>(frame.constData()) + 1;
          ++received;
        });
    connect(&timer, &QTimer::timeout, this, [this, sendKey] {
      unsigned char data[4000];
      int size = opus_encode(encoder, samples, 960, data, sizeof(data));
      if (size <= 0) qFatal("Opus encoding failed");
      const QByteArray opus(reinterpret_cast<const char*>(data), size);
      media.sendAudioFrame(cipher.encrypt(opus, sendKey));
      ++sent;
    });
    if (own == 2) {
      QTimer::singleShot(3500, this, [this, id] { chat.removeServer(id); });
    }
    chat.addServer(id, address + "/test-chat/" + id);
    timer.start(20);
  }

  ~Endpoint() override {
    opus_encoder_destroy(encoder);
    opus_decoder_destroy(decoder);
  }

  AudioFrameCipher cipher;
  OpusEncoder* encoder = nullptr;
  OpusDecoder* decoder = nullptr;
  qint16 samples[960];
  ConnectionTransport chat;
  MediaTransport media;
  QTimer timer;
  int latency = -1;
  int requests = 0, received = 0;
  quint64 sent = 0, last = 0;
};

int main(int argc, char** argv) {
  QCoreApplication app(argc, argv);
  if (argc != 2 || sodium_init() < 0) return 2;
  Endpoint alice(argv[1], 1, 2);
  auto bob = std::make_unique<Endpoint>(argv[1], 2, 1);
  QElapsedTimer unpaired;
  QObject::connect(&alice.media, &MediaTransport::timedOut, &app, [&] {
    if (bob || alice.latency != -1 || unpaired.elapsed() < 12000 || unpaired.elapsed() > 17500)
      qFatal("Unexpected peer timeout");
    qInfo() << "Peer timeout after" << unpaired.elapsed() << "ms";
    app.quit();
  });
  QTimer::singleShot(6500, &app, [&] {
    qInfo() << "Decoded frames" << alice.received << bob->received
            << "ticket requests" << alice.requests << bob->requests;
    const auto healthy = [](const Endpoint& e) {
      return e.latency >= 0 && e.received > 200 && e.last + 10 >= e.sent;
    };
    if (!healthy(alice) || !healthy(*bob) || alice.requests != 2 ||
        bob->requests != 1)
      qFatal("Audio did not recover independently");
    bob.reset();
    unpaired.start();
  });
  QTimer::singleShot(25000, &app, [] { qFatal("Missing peer timeout"); });
  return app.exec();
}
