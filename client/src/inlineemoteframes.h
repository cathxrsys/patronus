#pragma once

#include <QHash>
#include <QMovie>
#include <QPointer>
#include <QTextDocument>

// The document reserves one logical pixel on either side of the artwork.
// Share a decoder between repeated occurrences within the same document.
class InlineEmoteFrames : public QObject {
  Q_OBJECT
 public:
  explicit InlineEmoteFrames(QObject* parent);
  void setDocument(QTextDocument* document);
  void setImages(const QVariantMap& images);
  void setPlaying(bool playing);

 signals:
  void frameChanged(const QString& source);

 private:
  void publish(const QString& source, const QImage& image);
  QPointer<QTextDocument> document_;
  QVariantMap images_;
  QHash<QString, QMovie*> movies_;
  bool playing_ = false;
};
