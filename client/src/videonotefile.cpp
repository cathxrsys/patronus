#include "videonotefile.h"

#include <QDir>
#ifdef Q_OS_ANDROID
#include "apppaths.h"
#endif
#include <QtEndian>

namespace {
constexpr qint64 Page = 65536;
constexpr int Nonce = crypto_aead_xchacha20poly1305_ietf_NPUBBYTES;
constexpr int Tag = crypto_aead_xchacha20poly1305_ietf_ABYTES;
constexpr qint64 Record = Nonce + Page + Tag;
}  // namespace

VideoNoteFile::VideoNoteFile()
    : m_file(QDir::temp().filePath("patronus-video-XXXXXX"), this),
      m_page(Page, 0) {
  randombytes_buf(m_key.data(), m_key.size());
}

VideoNoteFile::~VideoNoteFile() {
  sodium_memzero(m_key.data(), m_key.size());
  sodium_memzero(m_page.data(), m_page.size());
}

bool VideoNoteFile::begin() {
#ifdef Q_OS_ANDROID
  const auto dir = apppaths::stagingDirectory();
  if (dir.isEmpty() || !QDir().mkpath(dir)) return false;
  m_file.setFileTemplate(dir + "/video-XXXXXX");
#endif
  return m_file.open() && QIODevice::open(ReadWrite | Unbuffered);
}

bool VideoNoteFile::finalize() {
  if (m_failed || !flushPage() || !m_file.flush()) return false;
  QIODevice::close();
  return QIODevice::open(ReadOnly | Unbuffered);
}

bool VideoNoteFile::seek(qint64 offset) {
  return offset >= 0 && offset <= m_length && QIODevice::seek(offset);
}

bool VideoNoteFile::flushPage() {
  if (!m_dirty) return true;
  std::array<unsigned char, Record> record;
  randombytes_buf(record.data(), Nonce);
  const auto id = qToBigEndian(m_index);
  if (crypto_aead_xchacha20poly1305_ietf_encrypt(
          record.data() + Nonce, nullptr,
          reinterpret_cast<const unsigned char*>(m_page.constData()), Page,
          reinterpret_cast<const unsigned char*>(&id), sizeof(id), nullptr,
          record.data(), m_key.data()) ||
      !m_file.seek(m_index * Record) ||
      m_file.write(reinterpret_cast<const char*>(record.data()), Record) !=
          Record)
    return false;
  m_dirty = false;
  return true;
}

bool VideoNoteFile::load(qint64 index) {
  if (m_failed) return false;
  if (index == m_index) return true;
  if (!flushPage()) return false;
  if (index * Page < m_length) {
    std::array<unsigned char, Record> record;
    const auto id = qToBigEndian(index);
    if (!m_file.seek(index * Record) ||
        m_file.read(reinterpret_cast<char*>(record.data()), Record) != Record ||
        crypto_aead_xchacha20poly1305_ietf_decrypt(
            reinterpret_cast<unsigned char*>(m_page.data()), nullptr, nullptr,
            record.data() + Nonce, Page + Tag,
            reinterpret_cast<const unsigned char*>(&id), sizeof(id),
            record.data(), m_key.data()))
      return false;
  } else {
    m_page.fill(0);
  }
  m_index = index;
  return true;
}

qint64 VideoNoteFile::writeData(const char* data, qint64 count) {
  for (qint64 i = 0; i < count;) {
    const auto offset = pos() + i;
    if (!load(offset / Page)) {
      m_failed = true;
      return -1;
    }
    const auto n = qMin(count - i, Page - offset % Page);
    memcpy(m_page.data() + offset % Page, data + i, n);
    m_dirty = true;
    i += n;
    m_length = qMax(m_length, offset + n);
  }
  return count;
}

qint64 VideoNoteFile::readData(char* data, qint64 count) {
  count = qMin(count, m_length - pos());
  for (qint64 i = 0; i < count;) {
    const auto offset = pos() + i;
    if (!load(offset / Page)) {
      m_failed = true;
      return -1;
    }
    const auto n = qMin(count - i, Page - offset % Page);
    memcpy(data + i, m_page.constData() + offset % Page, n);
    i += n;
  }
  return count;
}
