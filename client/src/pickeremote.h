#pragma once

#include <QImage>
#include <QQuickItem>
#include <QTimer>
#include <memory>

// Only used by the picker. Chat messages keep their original animation timing.
class PickerEmote : public QQuickItem {
  Q_OBJECT
  Q_PROPERTY(QUrl source MEMBER source_ NOTIFY sourceChanged)
  Q_PROPERTY(bool playing MEMBER playing_ NOTIFY playingChanged)

 public:
  explicit PickerEmote(QQuickItem* parent = nullptr);

 signals:
  void sourceChanged();
  void playingChanged();

 protected:
  QSGNode* updatePaintNode(QSGNode*, UpdatePaintNodeData*) override;
  void geometryChange(const QRectF&, const QRectF&) override;

 private:
  struct Decoder;
  void reset();
  void advance();
  void present();

  QUrl source_;
  bool playing_ = false;
  bool pending_ = false;
  bool dirty_ = false;
  QImage image_;
  QImage next_;
  QTimer timer_;
  std::shared_ptr<Decoder> decoder_;
};
