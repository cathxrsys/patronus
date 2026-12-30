#include "apppaths.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStandardPaths>

namespace apppaths {

namespace {

QString ensureDirectory(const QString& path) {
  if (path.isEmpty()) {
    return {};
  }

  QDir directory(path);
  if (!directory.exists() && !directory.mkpath(QStringLiteral("."))) {
    return {};
  }

  return directory.absolutePath();
}

QString childDirectory(const QString& parent, const QString& name) {
  if (parent.isEmpty()) {
    return {};
  }

  return ensureDirectory(QDir(parent).filePath(name));
}

QString portableBaseDirectory() {
  const QString appImagePath = qEnvironmentVariable("APPIMAGE");
  if (!appImagePath.isEmpty()) {
    return QFileInfo(appImagePath).absolutePath();
  }

  return QCoreApplication::applicationDirPath();
}

}  // namespace

QString appDataDirectory() {
#ifdef PATRONUS_MACOS_PKG
  // Installer replaces the signed bundle. Keep each user's profile outside it.
  const QString path = childDirectory(
      QStandardPaths::writableLocation(QStandardPaths::AppDataLocation),
      QStringLiteral("PatronusData"));
#elif defined(Q_OS_ANDROID)
  QString path =
      QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  if (path.isEmpty()) {
    path =
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
  }

  if (path.isEmpty()) {
    path = QCoreApplication::applicationDirPath();
  }
#else
  const QString path =
      childDirectory(portableBaseDirectory(), QStringLiteral("PatronusData"));
#endif

  return ensureDirectory(path);
}

QString filesDirectory() {
  return childDirectory(appDataDirectory(), QStringLiteral("files"));
}

QString tempDirectory() {
  return childDirectory(appDataDirectory(), QStringLiteral("tmp"));
}

QString externalDirectory() {
  const auto temp = tempDirectory();
  if (temp.isEmpty() || QFileInfo(temp).isSymLink()) return {};
  const auto root = temp + "/external";
  return QFileInfo(root).isSymLink() ? QString() : root;
}

void clearExternalCopies() {
  const auto root = externalDirectory();
  if (!root.isEmpty() && QFileInfo::exists(root))
    QDir(root).removeRecursively();
}

// This directory contains only disposable files produced by the picker and
// camera. Never sweep tmp itself: older profiles can refer to files there.
QString stagingDirectory() {
  const auto temp = tempDirectory();
  if (temp.isEmpty() || QFileInfo(temp).isSymLink()) return {};
  const auto root = temp + "/staging";
  return QFileInfo(root).isSymLink() ? QString() : root;
}

void clearStaging() {
#ifdef Q_OS_ANDROID
  const auto root = stagingDirectory();
  if (!root.isEmpty() && QFileInfo::exists(root))
    QDir(root).removeRecursively();
#endif
}

void removeStagedFile(const QString& path) {
#ifdef Q_OS_ANDROID
  const QString root = stagingDirectory();
  if (root.isEmpty() || !path.startsWith(root + '/') ||
      QFileInfo(path).isSymLink())
    return;
  static const QRegularExpression staged(
      "^(?:[a-f0-9]{32}/[^/]+|IMG_[a-f0-9]{32}[.]jpg|VID_[a-f0-9]{32}[.]mp4)$");
  const auto relative = path.mid(root.size() + 1);
  if (!staged.match(relative).hasMatch()) return;
  const auto canonical = QFileInfo(root).canonicalFilePath();
  if (canonical.isEmpty() ||
      QFileInfo(path).canonicalFilePath() != canonical + '/' + relative)
    return;
  if (QFile::remove(path) && relative.contains('/'))
    QDir().rmdir(QFileInfo(path).absolutePath());
#else
  Q_UNUSED(path);
#endif
}

QString databasePath() {
  const QString baseDirectory = appDataDirectory();
  if (baseDirectory.isEmpty()) {
    return QStringLiteral("main.db");
  }

  return QDir(baseDirectory).filePath(QStringLiteral("main.db"));
}

QString settingsFilePath() {
  const QString baseDirectory = appDataDirectory();
  if (baseDirectory.isEmpty()) {
    return QStringLiteral("settings.ini");
  }

  return QDir(baseDirectory).filePath(QStringLiteral("settings.ini"));
}

}  // namespace apppaths
