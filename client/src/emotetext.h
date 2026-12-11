#pragma once

#include <QQuickPaintedItem>
#include <QTextDocument>
#include <QVariantMap>

#include "inlineemoteframes.h"

// Inline WebPs participate in Qt's bidi and word-wrap layout. Only their
// image resource changes on a new frame, so the surrounding text stays put.
class EmoteText : public QQuickPaintedItem {
  Q_OBJECT
  Q_PROPERTY(QVariantMap content MEMBER content_ NOTIFY contentChanged)
  Q_PROPERTY(bool singleLine MEMBER singleLine_ NOTIFY contentChanged)
  Q_PROPERTY(int pixelSize MEMBER pixelSize_ NOTIFY contentChanged)
  Q_PROPERTY(QColor color MEMBER color_ NOTIFY colorChanged)
  Q_PROPERTY(bool playing MEMBER playing_ NOTIFY playingChanged)
 public:
  explicit EmoteText(QQuickItem* parent = nullptr);
  void paint(QPainter* painter) override;

 signals:
  void contentChanged();
  void colorChanged();
  void playingChanged();

 private:
  void rebuild();
  void resizeDocument();
  void updatePlayback();

  QTextDocument document_;
  QVariantMap content_;
  InlineEmoteFrames frames_{this};
  bool singleLine_ = false;
  bool elided_ = false;
  int pixelSize_ = 14;
  QColor color_ = Qt::black;
  bool playing_ = false;
};
