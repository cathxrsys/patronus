#include "videoframecipher.h"

#include <sodium.h>

namespace {
std::vector<uint8_t> derive(const std::vector<uint8_t>& key, quint64 id) {
  static constexpr char context[] = "PTVideo1";
  static_assert(sizeof(context) - 1 == crypto_kdf_CONTEXTBYTES);
  std::vector<uint8_t> subkey(crypto_aead_chacha20poly1305_ietf_KEYBYTES);
  if (key.size() != crypto_kdf_KEYBYTES ||
      crypto_kdf_derive_from_key(subkey.data(), subkey.size(), id, context,
                                 key.data()) != 0)
    return {};
  return subkey;
}
}  // namespace
VideoFrameCipher::VideoFrameCipher(Purpose purpose,
                                   const std::vector<uint8_t>& send,
                                   const std::vector<uint8_t>& receive)
    : m_send(derive(send, quint64(purpose))),
      m_receive(derive(receive, quint64(purpose))) {}

VideoFrameCipher::~VideoFrameCipher() {
  if (!m_send.empty()) sodium_memzero(m_send.data(), m_send.size());
  if (!m_receive.empty()) sodium_memzero(m_receive.data(), m_receive.size());
}
