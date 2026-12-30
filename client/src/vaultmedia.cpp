#include "vaultmedia.h"

#include <QImageReader>
#include "filemessageutils.h"
#include <QPointer>

#include "arcfile.h"

namespace {
QString localPath(const QString& id) {
  const auto path = QString::fromUtf8(
      QByteArray::fromBase64(id.toLatin1(), QByteArray::Base64UrlEncoding));
  return arc::managed(path) ? path : QString();
}
}  // namespace

QImage VaultMedia::requestImage(const QString& id, QSize* size,
                                const QSize& requested) {
  if (id.startsWith("mosaic/")) {
    const auto rgb = QByteArray::fromBase64(id.mid(7).toLatin1(), QByteArray::Base64UrlEncoding);
    if (rgb.size() != 8 * 8 * 3) return {};
    if (size) *size = QSize(8, 8);
    return QImage(reinterpret_cast<const uchar*>(rgb.constData()), 8, 8,
                  QImage::Format_RGB888).copy();
  }
  const auto path = localPath(id);
  if (path.isEmpty()) return {};
  auto input = arc::reader(path);
  if (!input) return {};
  QImageReader reader(input.get());
  reader.setAutoTransform(true);
  if (requested.isValid())
    reader.setScaledSize(reader.size().scaled(requested, Qt::KeepAspectRatio));
  auto image = reader.read();
  if (size) *size = image.size();
  return image;
}

QUrl VaultMedia::url(const QString& path) {
  return QUrl("image://vault/" + QString::fromLatin1(path.toUtf8().toBase64(
                                     QByteArray::Base64UrlEncoding |
                                     QByteArray::OmitTrailingEquals)));
}

void VaultMedia::load(QObject* object, const QUrl& url) {
  auto* player = qobject_cast<QMediaPlayer*>(object);
  if (!player) return;
  auto* old =
      player->findChild<QIODevice*>("vaultInput", Qt::FindDirectChildrenOnly);
  if (old) {
    player->setSourceDevice(nullptr);
    old->deleteLater();
    old->setObjectName({});
  }
  if (url.scheme() != "image" || url.host() != "vault") {
    player->setSource(url);
    return;
  }
  const auto path = localPath(url.path().mid(1));
  if (path.isEmpty()) return;
  auto input = arc::reader(path);
  if (!input) return;
  input->setParent(player);
  input->setObjectName("vaultInput");
#ifdef Q_OS_MACOS
  // Qt's AVFoundation backend infers the device stream type from the URL suffix.
  // Provide only an extension, never a path to a plaintext file.
  auto suffix = QFileInfo(arc::displayName(path)).suffix().toLower();
  if (!filemessage::suffixIsVideo(suffix)) suffix = "mp4";
  player->setSourceDevice(input.release(), QUrl("vault-media." + suffix));
#else
  player->setSourceDevice(input.release());
#endif
}
