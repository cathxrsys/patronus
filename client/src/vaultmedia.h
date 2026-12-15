#pragma once
#include <QMediaPlayer>
#include <QQuickImageProvider>

class VaultMedia : public QQuickImageProvider {
 public:
  VaultMedia() : QQuickImageProvider(Image) {}
  QImage requestImage(const QString& id, QSize* size,
                      const QSize& requested) override;
  static QUrl url(const QString& path);
  static void load(QObject* player, const QUrl& url);
};
