#pragma once

#include <QFile>
#include <QMediaRecorder>
#include <QObject>
#include <QSharedPointer>
#include <QUrl>
#include <QVariantList>

class QQmlApplicationEngine;

class AndroidAttachments final : public QObject {
  Q_OBJECT
  Q_PROPERTY(int pageSize READ pageSize CONSTANT)

 public:
  explicit AndroidAttachments(QQmlApplicationEngine& engine);
  void lockSession();
  int pageSize() const { return 90; }
  Q_INVOKABLE int access(bool imagesOnly) const;
  Q_INVOKABLE void requestAccess(bool imagesOnly);
  Q_INVOKABLE void load(bool files, int offset, int generation,
                        const QString& folder, bool imagesOnly);
  Q_INVOKABLE void folders(int generation, bool imagesOnly);
  Q_INVOKABLE void prepare(const QVariantList& items, int generation);
  Q_INVOKABLE void browse(bool media, int generation);
  Q_INVOKABLE void preview(const QString& uri);
  Q_INVOKABLE QString cameraPath() const;
  Q_INVOKABLE bool recordVideo(QMediaRecorder* recorder) const;
  Q_INVOKABLE QString recordedPath(const QUrl& location) const;

 signals:
  void foldersLoaded(int generation, QVariantList groups, bool error);
  void loaded(int generation, int offset, QVariantList items, int total,
              bool more, bool error);
  void prepared(int generation, QStringList paths);
  void previewReady(QUrl url, QString path);

 private:
  quint64 session = 0;
  int previewId = 0;
  QSharedPointer<QFile> previewFile;
  QStringList recentDocuments;
};
