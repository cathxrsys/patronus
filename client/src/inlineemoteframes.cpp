#include "inlineemoteframes.h"

#include <QPainter>
#include <QUrl>

InlineEmoteFrames::InlineEmoteFrames(QObject* parent) : QObject(parent) {}

void InlineEmoteFrames::setDocument(QTextDocument* document) {
  qDeleteAll(movies_);
  movies_.clear();
  images_.clear();
  document_ = document;
}

void InlineEmoteFrames::publish(const QString& source, const QImage& image) {
  if (!document_ || image.isNull()) return;
  const auto item = images_.value(source).toMap();
  const int width = item.value("width").toInt();
  const int height = item.value("height").toInt();
  // Rasterize above logical resolution to keep the image sharp on HiDPI.
  constexpr int scale = 4;
  QImage padded((width + 2) * scale, height * scale,
                QImage::Format_ARGB32_Premultiplied);
  padded.fill(Qt::transparent);
  QPainter painter(&padded);
  painter.setRenderHint(QPainter::SmoothPixmapTransform);
  painter.drawImage(QRect(scale, 0, width * scale, height * scale), image);
  painter.end();
  document_->addResource(QTextDocument::ImageResource, QUrl(source), padded);
  emit frameChanged(source);
}

void InlineEmoteFrames::setImages(const QVariantMap& images) {
  const auto old = images_;
  images_ = images;
  for (const auto& source : old.keys()) {
    if (images.value(source) != old.value(source)) delete movies_.take(source);
  }
  for (auto it = images.cbegin(); it != images.cend(); ++it) {
    if (old.value(it.key()) == it.value()) continue;
    const auto source = it.key();
    const auto path = ":" + QUrl(source).path();
    if (!it.value().toMap().value("animated").toBool()) {
      publish(source, QImage(path));
      continue;
    }
    auto* movie = new QMovie(path, "webp", this);
    movies_.insert(source, movie);
    connect(movie, &QMovie::frameChanged, this,
            [this, source, movie] { publish(source, movie->currentImage()); });
    movie->jumpToFrame(0);
    if (playing_) movie->start();
  }
}

void InlineEmoteFrames::setPlaying(bool playing) {
  playing_ = playing;
  for (auto* movie : movies_) {
    if (playing && movie->state() == QMovie::NotRunning)
      movie->start();
    else
      movie->setPaused(!playing);
  }
}
