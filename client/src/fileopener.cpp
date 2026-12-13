#include "fileopener.h"

#include <QDesktopServices>
#include <QFileInfo>
#include <QUrl>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/qcoreapplication_platform.h>
#endif

namespace fileopener {

bool openLocalFile(const QString& localPath) {
  if (localPath.isEmpty()) {
    return false;
  }

  const QFileInfo info(localPath);
  if (!info.isFile()) {
    return false;
  }

#ifdef Q_OS_ANDROID
  const QJniObject activity = QNativeInterface::QAndroidApplication::context();
  const auto path = QJniObject::fromString(info.absoluteFilePath());
  return activity.isValid() && activity.callMethod<jboolean>(
      "openDocument", "(Ljava/lang/String;)Z", path.object<jstring>());
#else
  return QDesktopServices::openUrl(
      QUrl::fromLocalFile(info.absoluteFilePath()));
#endif
}

bool openContainingFolder(const QString& localPath) {
  if (localPath.isEmpty()) {
    return false;
  }

  const QFileInfo info(localPath);
  if (!info.exists()) {
    return false;
  }

#ifdef Q_OS_ANDROID
  Q_UNUSED(localPath);
  return false;
#else
  return QDesktopServices::openUrl(QUrl::fromLocalFile(info.absolutePath()));
#endif
}

}  // namespace fileopener