#include "pickeremote.h"

#include <QCache>
#include <QFutureWatcher>
#include <QImageReader>
#include <QQuickWindow>
#include <QSGImageNode>
#include <QThreadPool>
#include <QtConcurrentRun>

namespace {
constexpr int frameMs = 50;  // 20 fps
struct Preview {
  QImage image;
  bool animated;
};

// Accessed only on the GUI thread. Never cache entire animations.
QCache<QUrl, Preview> previews(8 * 1024 * 1024);

class PickerPool : public QThreadPool {
 public:
  PickerPool() { setMaxThreadCount(2); }
};
}  // namespace

// At most one job per cell. Jobs own their decoder even if the delegate
// disappears while a frame is being read.
struct PickerEmote::Decoder {
  explicit Decoder(const QUrl& url) : path(":" + url.path()) {}
  QString path;
  std::unique_ptr<QImageReader> reader;
  int remainingMs = 0;
  bool animated = true;

  QImage read(bool preview) {
    // Advance on the source timeline, skipping intermediate frame uploads.
    // WebP delta frames still need to be decoded in order.
    int elapsed = preview ? 0 : frameMs;
    QImage frame;
    do {
      if (!reader || !reader->canRead()) {
        reader = std::make_unique<QImageReader>(path, "webp");
        animated = reader->imageCount() > 1;
      }
      frame = reader->read();
      if (frame.isNull() || !animated) break;
      remainingMs += qMax(10, reader->nextImageDelay());
    } while (remainingMs <= elapsed);
    remainingMs -= elapsed;
    return frame.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
  }
};

PickerEmote::PickerEmote(QQuickItem* parent) : QQuickItem(parent) {
  setFlag(ItemHasContents);
  timer_.setSingleShot(true);
  timer_.setTimerType(Qt::PreciseTimer);
  connect(&timer_, &QTimer::timeout, this, &PickerEmote::advance);
  connect(this, &PickerEmote::sourceChanged, this, &PickerEmote::reset);
  connect(this, &PickerEmote::playingChanged, this, [this] {
    if (!playing_)
      timer_.stop();
    else if (!next_.isNull())
      present();
    else if (decoder_ && !pending_)
      timer_.start(frameMs);
  });
}

void PickerEmote::reset() {
  timer_.stop();
  decoder_.reset();
  pending_ = false;
  image_ = next_ = {};
  dirty_ = true;
  update();
  if (source_.scheme() != "qrc" ||
      !source_.path().startsWith("/resources/emotes/"))
    return;
  decoder_ = std::make_shared<Decoder>(source_);
  if (auto* cached = previews.object(source_)) {
    image_ = cached->image;
    if (!cached->animated)
      decoder_.reset();
    else if (playing_)
      timer_.start(frameMs);
  } else {
    advance();
  }
}

void PickerEmote::advance() {
  if (!decoder_ || pending_) return;
  if (decoder_->remainingMs > frameMs) {
    decoder_->remainingMs -= frameMs;
    timer_.start(frameMs);
    return;
  }
  pending_ = true;
  const bool preview = image_.isNull();
  auto* watcher = new QFutureWatcher<QImage>(this);
  connect(watcher, &QFutureWatcher<QImage>::finished, this,
          [this, watcher, weak = std::weak_ptr(decoder_), preview] {
            watcher->deleteLater();
            auto decoder = weak.lock();
            if (!decoder || decoder != decoder_) return;
            pending_ = false;
            next_ = watcher->result();
            if (next_.isNull()) {
              decoder_.reset();
              return;
            }
            if (preview) {
              previews.insert(source_, new Preview{next_, decoder->animated},
                              next_.sizeInBytes());
              if (!decoder->animated) decoder_.reset();
            }
            // A scroll may have started while decoding. Hold the frame until
            // resume.
            if (preview || playing_) present();
          });
  static PickerPool pool;
  watcher->setFuture(
      QtConcurrent::run(static_cast<QThreadPool*>(&pool),
                        [weak = std::weak_ptr(decoder_), preview] {
                          // Drop queued work for cells destroyed by a fast
                          // flick.
                          if (auto decoder = weak.lock())
                            return decoder->read(preview);
                          return QImage{};
                        }));
}

void PickerEmote::present() {
  image_ = std::move(next_);
  dirty_ = true;
  update();
  if (playing_ && decoder_) timer_.start(frameMs);
}

void PickerEmote::geometryChange(const QRectF& rect, const QRectF& old) {
  QQuickItem::geometryChange(rect, old);
  if (rect.size() != old.size()) update();
}

QSGNode* PickerEmote::updatePaintNode(QSGNode* old, UpdatePaintNodeData*) {
  auto* node = static_cast<QSGImageNode*>(old);
  if (image_.isNull()) {
    delete node;
    return nullptr;
  }
  if (!node) {
    node = window()->createImageNode();
    node->setOwnsTexture(true);
    node->setFiltering(QSGTexture::Linear);
    dirty_ = true;
  }
  if (dirty_) {
    node->setTexture(window()->createTextureFromImage(image_));
    dirty_ = false;
  }
  QRectF target({}, QSizeF(image_.size()).scaled(size(), Qt::KeepAspectRatio));
  target.moveCenter(boundingRect().center());
  node->setRect(target);
  return node;
}
