#pragma once

#include <QByteArray>
#include <cstdint>
#include <vector>

// Counter state belongs to the call keys, not to an individual TCP connection.
// Each direction uses its own key. The wire nonce is a little-endian 64-bit
// counter followed by four implicit zero bytes.
class AudioFrameCipher {
 public:
  QByteArray encrypt(const QByteArray& opus, const std::vector<uint8_t>& key);
  QByteArray decrypt(const QByteArray& frame, const std::vector<uint8_t>& key);

 private:
  quint64 m_nextSend = 0;
  quint64 m_nextReceive = 0;
};
