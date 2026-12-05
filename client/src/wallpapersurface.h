#pragma once

#include <QQuickPaintedItem>
#include <QSvgRenderer>
#include <QVariantList>

#include <memory>
#include <vector>

// Draw the transformed SVG paths directly into the scene graph's device-resolution
// backing store. Qt reuses the result while the messages above it are scrolling.
class WallpaperSurface : public QQuickPaintedItem {
  Q_OBJECT
  Q_PROPERTY(QList<QUrl> sources MEMBER m_sources NOTIFY sourcesChanged)
  Q_PROPERTY(QVariantList points MEMBER m_points NOTIFY appearanceChanged)
  Q_PROPERTY(QList<QColor> colors MEMBER m_colors NOTIFY appearanceChanged)
  Q_PROPERTY(qreal pitch MEMBER m_pitch NOTIFY pitchChanged)
  Q_PROPERTY(qreal baseSize MEMBER m_baseSize NOTIFY appearanceChanged)
  Q_PROPERTY(qreal variation MEMBER m_variation NOTIFY appearanceChanged)
  Q_PROPERTY(qreal tilt MEMBER m_tilt NOTIFY appearanceChanged)

 public:
  explicit WallpaperSurface(QQuickItem* parent = nullptr);
  void paint(QPainter* painter) override;

 signals:
  void sourcesChanged();
  void pitchChanged();
  void appearanceChanged();

 private:
  void loadSources();

  QList<QUrl> m_sources;
  std::vector<std::unique_ptr<QSvgRenderer>> m_motifs;
  QVariantList m_points;
  QList<QColor> m_colors;
  qreal m_pitch = 0;
  qreal m_baseSize = 0;
  qreal m_variation = 0;
  qreal m_tilt = 0;
};
