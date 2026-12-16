#pragma once

#include <sodium.h>

#include <QIODevice>
#include <QTemporaryFile>
#include <array>

// FFmpeg updates the MP4 header in place when it closes the muxer. Keep
// only one plaintext page in memory and give every rewrite a fresh nonce.
class VideoNoteFile final : public QIODevice {
 public:
  VideoNoteFile();
  ~VideoNoteFile() override;
  bool begin();
  bool finalize();
  qint64 size() const override { return m_length; }
  bool seek(qint64 offset) override;

 protected:
  qint64 readData(char* data, qint64 count) override;
  qint64 writeData(const char* data, qint64 count) override;

 private:
  bool load(qint64 index);
  bool flushPage();
  QTemporaryFile m_file;
  std::array<unsigned char, crypto_aead_xchacha20poly1305_ietf_KEYBYTES> m_key;
  QByteArray m_page;
  qint64 m_length = 0;
  qint64 m_index = -1;
  bool m_dirty = false;
  bool m_failed = false;
};
