#pragma once

#include "framecipher.h"

// One instance per call and purpose, kept across camera toggles and socket
// replacements. Sender TX and peer RX start from the same directional key.
class VideoFrameCipher {
 public:
  enum class Purpose : quint64 { Pictures = 1, Control = 2 };
  VideoFrameCipher(Purpose purpose, const std::vector<uint8_t>& send,
                   const std::vector<uint8_t>& receive);
  ~VideoFrameCipher();
  VideoFrameCipher(const VideoFrameCipher&) = delete;
  VideoFrameCipher& operator=(const VideoFrameCipher&) = delete;
  QByteArray encrypt(const QByteArray& bytes) {
    return m_cipher.encrypt(bytes, m_send);
  }
  QByteArray decrypt(const QByteArray& bytes) {
    return m_cipher.decrypt(bytes, m_receive);
  }

 private:
  FrameCipher m_cipher;
  std::vector<uint8_t> m_send, m_receive;
};
