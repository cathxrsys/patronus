#include "androidattachments.h"

#include <QtCore/qcoreapplication_platform.h>

#include <QDateTime>
#include <QDir>
#include <QFutureWatcher>
#include <QJniEnvironment>
#include <QJniObject>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMediaFormat>
#include <QMimeDatabase>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QUuid>
#include <QtConcurrentRun>

#include "apppaths.h"
#include "filepicker.h"

namespace {
using QNativeInterface::QAndroidApplication;

class Thumbnails final : public QQuickImageProvider {
 public:
  Thumbnails() : QQuickImageProvider(Image, ForceAsynchronousImageLoading) {}

  QImage requestImage(const QString& id, QSize* size, const QSize&) override {
    const auto uri = QUrl::fromPercentEncoding(id.toUtf8());
    if (!uri.startsWith("content://media/") && !uri.startsWith("file:///"))
      return {};
    const auto bytes =
        QJniObject(QAndroidApplication::context())
            .callObjectMethod("attachmentThumbnail", "(Ljava/lang/String;)[B",
                              QJniObject::fromString(uri).object<jstring>());
    if (!bytes.isValid()) return {};
    QJniEnvironment env;
    auto array = bytes.object<jbyteArray>();
    QByteArray data(env->GetArrayLength(array), Qt::Uninitialized);
    env->GetByteArrayRegion(array, 0, data.size(),
                            reinterpret_cast<jbyte*>(data.data()));
    const auto image = QImage::fromData(data);
    if (size) *size = image.size();
    return image;
  }
};
}  // namespace

AndroidAttachments::AndroidAttachments(QQmlApplicationEngine& engine)
    : QObject(&engine) {
  engine.addImageProvider("attachment", new Thumbnails);
  engine.rootContext()->setContextProperty("androidAttachments", this);
}

int AndroidAttachments::access(bool imagesOnly) const {
  return QJniObject(QAndroidApplication::context())
      .callMethod<jint>("attachmentAccess", "(Z)I", jboolean(imagesOnly));
}

void AndroidAttachments::requestAccess(bool imagesOnly) {
  QJniObject(QAndroidApplication::context())
      .callMethod<void>("requestAttachmentAccess", "(Z)V", jboolean(imagesOnly));
}

void AndroidAttachments::folders(int generation, bool imagesOnly) {
  auto* watcher = new QFutureWatcher<QJsonDocument>(this);
  connect(watcher, &QFutureWatcherBase::finished, this,
          [this, watcher, generation] {
            const auto doc = watcher->result();
            watcher->deleteLater();
            emit foldersLoaded(generation, doc.array().toVariantList(),
                               !doc.isArray());
          });
  watcher->setFuture(QtConcurrent::run([imagesOnly] {
    const auto json =
        QJniObject(QAndroidApplication::context())
            .callObjectMethod("attachmentFolders", "(Z)Ljava/lang/String;",
                              jboolean(imagesOnly));
    return QJsonDocument::fromJson(json.toString().toUtf8());
  }));
}

void AndroidAttachments::load(bool files, int offset, int generation,
                              const QString& folder, bool imagesOnly) {
  const int limit = pageSize();
  auto* watcher = new QFutureWatcher<QJsonDocument>(this);
  connect(watcher, &QFutureWatcherBase::finished, this,
          [this, watcher, generation, files, offset] {
            const auto page = watcher->result().object();
            watcher->deleteLater();
            auto items = page.value("items").toArray().toVariantList();
            const bool more = items.size() > pageSize();
            if (more) items.removeLast();
            if (files && offset == 0) {
              for (auto it = recentDocuments.crbegin();
                   it != recentDocuments.crend(); ++it) {
                const QFileInfo info(*it);
                if (!info.isFile()) continue;
                const auto mime =
                    QMimeDatabase()
                        .mimeTypeForFile(info, QMimeDatabase::MatchExtension)
                        .name();
                items.prepend(QVariantMap{
                    {"name", info.fileName()},
                    {"uri", QUrl::fromLocalFile(*it).toString()},
                    {"bytes", info.size()},
                    {"modified", info.lastModified().toSecsSinceEpoch()},
                    {"video", mime.startsWith("video/")},
                    {"image", mime.startsWith("image/")}});
              }
            }
            emit loaded(generation, offset, items, page.value("total").toInt(-1),
                        more, page.isEmpty());
          });
  watcher->setFuture(QtConcurrent::run([files, offset, folder, limit, imagesOnly] {
    auto json =
        QJniObject(QAndroidApplication::context())
            .callObjectMethod("attachmentPage",
                              "(ZIILjava/lang/String;Z)Ljava/lang/String;",
                              jboolean(files), jint(offset), jint(limit + 1),
                              QJniObject::fromString(folder).object<jstring>(),
                              jboolean(imagesOnly));
    return QJsonDocument::fromJson(json.toString().toUtf8());
  }));
}

void AndroidAttachments::lockSession() {
  ++session;
  ++previewId;
  previewFile.clear();
  recentDocuments.clear();
}

void AndroidAttachments::prepare(const QVariantList& items, int generation) {
  auto* watcher = new QFutureWatcher<QStringList>(this);
  connect(watcher, &QFutureWatcherBase::finished, this,
          [this, watcher, generation, current = session] {
            if (session == current) emit prepared(generation, watcher->result());
            else for (const auto& path : watcher->result()) apppaths::removeStagedFile(path);
            watcher->deleteLater();
          });
  watcher->setFuture(QtConcurrent::run([items, recent = recentDocuments] {
    QStringList paths;
    for (const auto& value : items) {
      const auto item = value.toMap();
      const auto uri = item.value("uri").toString();
      if (uri.startsWith("file:")) {
        const auto path = QUrl(uri).toLocalFile();
        if (recent.contains(path) && QFileInfo(path).isFile())
          paths.append(path);
        continue;
      }
      if (!uri.startsWith("content://media/")) continue;
      auto path =
          filepicker::importAttachment(uri, item.value("name").toString());
      if (!path.isEmpty()) paths.append(path);
    }
    return paths;
  }));
}

void AndroidAttachments::browse(bool media, int generation) {
  filepicker::pickOpenFiles(
      this, {}, {},
      media ? QStringLiteral("Media (*.jpg *.png *.mp4)")
            : QStringLiteral("All files (*)"),
      [this, generation, media, current = session](const QStringList& paths) {
        if (session != current) {
          for (const auto& path : paths) apppaths::removeStagedFile(path);
          return;
        }
        if (!media) {
          for (const auto& path : paths) recentDocuments.prepend(path);
          recentDocuments = recentDocuments.mid(0, 30);
        }
        emit prepared(generation, paths);
      });
}

QString AndroidAttachments::cameraPath() const {
  const auto root = apppaths::stagingDirectory();
  QDir dir(root);
  if (root.isEmpty() || !dir.mkpath(".")) return {};
  return dir.filePath("IMG_" + QUuid::createUuid().toString(QUuid::Id128) +
                      ".jpg");
}

// Qt Quick Image and the FFmpeg backend cannot reliably read content:// URLs.
// Keep a private, short-lived copy only while this preview is visible.
void AndroidAttachments::preview(const QString& uri) {
  const int id = ++previewId;
  previewFile.clear();
  if (!uri.startsWith("content://media/")) return;
  using TempFile = QSharedPointer<QFile>;
  auto* watcher = new QFutureWatcher<TempFile>(this);
  connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, id] {
    watcher->deleteLater();
    if (previewId != id) return;
    previewFile = watcher->result();
    const auto path = previewFile ? previewFile->fileName() : QString();
    emit previewReady(QUrl::fromLocalFile(path), path);
  });
  watcher->setFuture(QtConcurrent::run([uri] {
    const QJniObject activity = QAndroidApplication::context();
    const auto path = activity.callObjectMethod(
        "copyAttachment", "(Ljava/lang/String;)Ljava/lang/String;",
        QJniObject::fromString(uri).object<jstring>());
    if (!path.isValid()) return TempFile{};
    return TempFile(new QFile(path.toString()), [](QFile* file) {
      file->remove();
      delete file;
    });
  }));
}

bool AndroidAttachments::recordVideo(QMediaRecorder* recorder) const {
  if (!recorder) return false;
  const auto root = apppaths::stagingDirectory();
  QDir dir(root);
  if (root.isEmpty() || !dir.mkpath(".")) return false;
  const auto name =
      "VID_" + QUuid::createUuid().toString(QUuid::Id128) + ".mp4";
  QMediaFormat format(QMediaFormat::MPEG4);
  format.setVideoCodec(QMediaFormat::VideoCodec::H264);
  format.setAudioCodec(QMediaFormat::AudioCodec::AAC);
  recorder->setMediaFormat(format);
  recorder->setOutputLocation(QUrl::fromLocalFile(dir.filePath(name)));
  recorder->record();
  return true;
}

QString AndroidAttachments::recordedPath(const QUrl& location) const {
  const auto path = location.toLocalFile();
  return QFileInfo(path).size() > 0 ? path : QString();
}
