#include "vaultmedia.h"

#include <QImageReader>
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
  player->setSourceDevice(input.release());
}
