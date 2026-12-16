#include "framecipher.h"

#include <sodium.h>

#include <QtEndian>
#include <limits>

namespace {
constexpr int kCounterSize = sizeof(quint64);
constexpr int kTagSize = crypto_aead_chacha20poly1305_ietf_ABYTES;
constexpr int kKeySize = crypto_aead_chacha20poly1305_ietf_KEYBYTES;
constexpr auto kExhausted = std::numeric_limits<quint64>::max();
}  // namespace

QByteArray FrameCipher::encrypt(const QByteArray& plaintext,
                                const std::vector<uint8_t>& key) {
  if (key.size() != kKeySize || plaintext.isEmpty() || m_nextSend == kExhausted)
    return {};
  unsigned char nonce[crypto_aead_chacha20poly1305_ietf_NPUBBYTES]{};
  qToLittleEndian(m_nextSend++, nonce);
  QByteArray result(reinterpret_cast<const char*>(nonce), kCounterSize);
  result.resize(kCounterSize + plaintext.size() + kTagSize);
  if (crypto_aead_chacha20poly1305_ietf_encrypt(
          reinterpret_cast<unsigned char*>(result.data()) + kCounterSize,
          nullptr,
          reinterpret_cast<const unsigned char*>(plaintext.constData()),
          plaintext.size(), nullptr, 0, nullptr, nonce, key.data()) != 0)
    return {};
  return result;
}

QByteArray FrameCipher::decrypt(const QByteArray& frame,
                                const std::vector<uint8_t>& key) {
  if (key.size() != kKeySize || frame.size() <= kCounterSize + kTagSize)
    return {};
  // TCP preserves order. Allow gaps after drops, but never play a replay or
  // advance the counter until authentication succeeds.
  const auto counter = qFromLittleEndian<quint64>(frame.constData());
  if (counter < m_nextReceive || counter == kExhausted) return {};
  unsigned char nonce[crypto_aead_chacha20poly1305_ietf_NPUBBYTES]{};
  qToLittleEndian(counter, nonce);
  QByteArray result(frame.size() - kCounterSize - kTagSize, Qt::Uninitialized);
  if (crypto_aead_chacha20poly1305_ietf_decrypt(
          reinterpret_cast<unsigned char*>(result.data()), nullptr, nullptr,
          reinterpret_cast<const unsigned char*>(frame.constData()) +
              kCounterSize,
          frame.size() - kCounterSize, nullptr, 0, nonce, key.data()) != 0)
    return {};
  m_nextReceive = counter + 1;
  return result;
}
