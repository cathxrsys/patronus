#include "arcfile.h"

#include <sodium.h>

#include <QDir>
#include <QCryptographicHash>
#include <QFile>
#include <QHash>
#include <QMutex>
#include <QSaveFile>
#include <QUuid>
#include <QtEndian>

#include "apppaths.h"

namespace arc {
namespace {
static_assert(Key == crypto_aead_chacha20poly1305_ietf_KEYBYTES);
static_assert(Tag == crypto_aead_chacha20poly1305_ietf_ABYTES);
struct Entry {
  QByteArray key;
  qint64 size;
  QString name;
};
QMutex mutex;
QHash<QString, Entry> entries;
quint64 generation = 0;

QByteArray makeHeader(quint64 size) {
  QByteArray h(Header, Qt::Uninitialized);
  memcpy(h.data(), "ARCFILE1", 8);
  h[8] = 1;
  qToBigEndian<quint32>(Block, h.data() + 9);
  qToBigEndian(size, h.data() + 13);
  randombytes_buf(h.data() + 21, 4);
  return h;
}

// No key or plaintext cache in the decoder. Revoking the index disables even
// a still-live FFmpeg reader. One key per immutable blob, as on the wire.
class Reader final : public QIODevice {
 public:
  explicit Reader(const QString& path) : file(path) {}
  bool init() {
    if (!file.open(ReadOnly)) return false;
    QMutexLocker lock(&mutex);
    const auto it = entries.constFind(file.fileName());
    if (it == entries.cend()) return false;
    lease = generation;
    length = it->size;
    const auto h = file.read(Header);
    if (!validateHeader(h, length)) return false;
    prefix = h.right(4);
    if (file.size() != Header + length + Tag * ((length + Block - 1) / Block))
      return false;
    return QIODevice::open(ReadOnly | Unbuffered);
  }
  qint64 size() const override { return length; }
  bool seek(qint64 offset) override {
    return offset >= 0 && offset <= length && QIODevice::seek(offset);
  }

 protected:
  qint64 writeData(const char*, qint64) override { return -1; }
  qint64 readData(char* dest, qint64 count) override {
    qint64 copied = 0;
    while (copied < count && pos() + copied < length) {
      const auto offset = pos() + copied;
      const auto index = offset / Block;
      const auto within = offset % Block;
      const auto bytes = qMin<qint64>(Block, length - index * Block);
      if (!file.seek(Header + index * (Block + Tag))) return -1;
      const auto ciphertext = file.read(bytes + Tag);
      if (ciphertext.size() != bytes + Tag) return -1;
      const auto iv = nonce(prefix, index);
      QByteArray plain(bytes, Qt::Uninitialized);
      QMutexLocker lock(&mutex);
      const auto it = entries.constFind(file.fileName());
      if (lease != generation || it == entries.cend() ||
          crypto_aead_chacha20poly1305_ietf_decrypt(
              reinterpret_cast<unsigned char*>(plain.data()), nullptr, nullptr,
              reinterpret_cast<const unsigned char*>(ciphertext.constData()),
              ciphertext.size(), nullptr, 0,
              reinterpret_cast<const unsigned char*>(iv.constData()),
              reinterpret_cast<const unsigned char*>(it->key.constData())) != 0)
        return -1;
      const qint64 n = qMin(count - copied, bytes - within);
      memcpy(dest + copied, plain.constData() + within, n);
      sodium_memzero(plain.data(), plain.size());
      copied += n;
    }
    return copied;
  }

 private:
  QFile file;
  QByteArray prefix;
  qint64 length = 0;
  quint64 lease = 0;
};
}  // namespace

QString target(const QString& directory) {
  const auto base = apppaths::filesDirectory();
  if (base.isEmpty()) return {};
  const auto dir = directory.isEmpty() ? base + "/vault" : directory;
  if (!QDir().mkpath(dir) || QFileInfo(dir).isSymLink()) return {};
  return dir + "/" + QUuid::createUuid().toString(QUuid::Id128);
}

QString secretTarget() {
  const auto base = apppaths::filesDirectory();
  return base.isEmpty() ? QString() : target(base + "/secret");
}

bool isSecret(const QString& path) {
  const auto base = apppaths::filesDirectory();
  return !base.isEmpty() && QDir::cleanPath(path).startsWith(base + "/secret/");
}

bool managed(const QString& path) {
  if (path.isEmpty() || QDir::cleanPath(path) != path) return false;
  const auto leaf = QFileInfo(path).fileName();
  if (leaf.size() != 32 ||
      QByteArray::fromHex(leaf.toLatin1()).toHex() != leaf.toLatin1())
    return false;
  const auto base = apppaths::filesDirectory();
  return !base.isEmpty() && (path.startsWith(base + "/secret/") ||
                             path.startsWith(base + "/vault/") ||
                             path.startsWith(base + "/saved/"));
}

QByteArray nonce(const QByteArray& prefix, quint64 index) {
  QByteArray iv(12, Qt::Uninitialized);
  memcpy(iv.data(), prefix.constData(), 4);
  qToBigEndian(index, iv.data() + 4);
  return iv;
}

bool validateHeader(const QByteArray& h, quint64 expected) {
  return h.size() == Header && h.startsWith("ARCFILE1") && h[8] == 1 &&
         qFromBigEndian<quint32>(h.constData() + 9) == Block &&
         qFromBigEndian<quint64>(h.constData() + 13) == expected &&
         expected < quint64(1) << 62;
}

bool seal(QIODevice& input, const QString& path, QString& encoded,
          const Progress& progress, QByteArray* digest) {
  QCryptographicHash hash(QCryptographicHash::Sha256);
  QSaveFile out(path);
  const auto size = input.size();
  if (!input.isReadable() || size < 0 || path.isEmpty() ||
      !out.open(QIODevice::WriteOnly))
    return false;
  const auto h = makeHeader(size);
  if (out.write(h) != Header) return false;
  struct Secret {
    unsigned char data[Key];
    ~Secret() { sodium_memzero(data, Key); }
  } key;
  randombytes_buf(key.data, Key);
  for (qint64 pos = 0; pos < size; pos += Block) {
    auto plain = input.read(qMin<qint64>(Block, size - pos));
    if (plain.size() != qMin<qint64>(Block, size - pos)) return false;
    if (digest) hash.addData(plain);
    auto iv = nonce(h.right(4), pos / Block);
    QByteArray block(plain.size() + Tag, Qt::Uninitialized);
    const int result = crypto_aead_chacha20poly1305_ietf_encrypt(
        reinterpret_cast<unsigned char*>(block.data()), nullptr,
        reinterpret_cast<const unsigned char*>(plain.constData()), plain.size(),
        nullptr, 0, nullptr,
        reinterpret_cast<const unsigned char*>(iv.constData()), key.data);
    sodium_memzero(plain.data(), plain.size());
    if (result != 0 || out.write(block) != block.size()) return false;
    if (progress) progress(pos + plain.size(), size);
  }
  if (!input.atEnd() || !out.commit()) return false;
  if (digest) *digest = hash.result();
  encoded = QString::fromLatin1(
      QByteArray::fromRawData(reinterpret_cast<char*>(key.data), Key)
          .toBase64(QByteArray::Base64UrlEncoding |
                    QByteArray::OmitTrailingEquals));
  return true;
}

void remember(const QString& path, const QString& encoded, quint64 size,
              const QString& name) {
  if (!managed(path) || size >= (quint64(1) << 62)) return;
  auto key = QByteArray::fromBase64(
      encoded.toLatin1(),
      QByteArray::Base64UrlEncoding | QByteArray::AbortOnBase64DecodingErrors);
  if (key.size() != Key) return;
  QMutexLocker lock(&mutex);
  auto& entry = entries[path];
  sodium_memzero(entry.key.data(), entry.key.size());
  entry = Entry{std::move(key), qint64(size), name};
}

void forget(const QString& path) {
  QMutexLocker lock(&mutex);
  auto it = entries.find(path);
  if (it == entries.end()) return;
  sodium_memzero(it->key.data(), it->key.size());
  entries.erase(it);
}

void revoke() {
  QMutexLocker lock(&mutex);
  ++generation;
  for (auto& entry : entries)
    sodium_memzero(entry.key.data(), entry.key.size());
  entries.clear();
}

QString displayName(const QString& path) {
  QMutexLocker lock(&mutex);
  return entries.value(path).name;
}

std::unique_ptr<QIODevice> reader(const QString& path) {
  if (managed(path)) {
    auto stream = std::make_unique<Reader>(path);
    if (stream->init()) return stream;
  } else {
    auto file = std::make_unique<QFile>(path);
    if (file->open(QIODevice::ReadOnly)) return file;
  }
  return {};
}

bool copyOut(const QString& path, const QString& destination) {
  if (isSecret(path)) return false;
  auto in = reader(path);
  // An explicit export must never overwrite the profile or its vault.
  const auto root = QFileInfo(apppaths::appDataDirectory()).canonicalFilePath();
  const auto parent = QFileInfo(destination).absoluteDir().canonicalPath();
  if (parent.isEmpty() || QFileInfo(destination).isSymLink() ||
      (!root.isEmpty() && (parent == root || parent.startsWith(root + '/')) &&
       !parent.startsWith(root + "/tmp/external/")))
    return false;
  QSaveFile output(destination);
  if (!in || path == destination || !output.open(QIODevice::WriteOnly))
    return false;
  QByteArray buffer(256 * 1024, Qt::Uninitialized);
  qint64 total = 0;
  while (total < in->size()) {
    const auto count = in->read(buffer.data(), buffer.size());
    if (count <= 0 || output.write(buffer.constData(), count) != count)
      return false;
    total += count;
  }
  return output.commit();
}
}  // namespace arc
