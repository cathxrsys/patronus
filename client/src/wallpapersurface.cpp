#include "wallpapersurface.h"

#include <QPainter>

WallpaperSurface::WallpaperSurface(QQuickItem* parent) : QQuickPaintedItem(parent) {
  setAntialiasing(true);
  connect(this, &WallpaperSurface::sourcesChanged, this, &WallpaperSurface::loadSources);
  connect(this, &WallpaperSurface::pitchChanged, this, [this] { update(); });
  connect(this, &WallpaperSurface::appearanceChanged, this, [this] { update(); });
}

void WallpaperSurface::loadSources() {
  m_motifs.clear();
  for (const auto& url : m_sources) {
    const QString file = url.scheme() == QStringLiteral("qrc")
                             ? QStringLiteral(":") + url.path()
                             : url.toLocalFile();
    m_motifs.push_back(std::make_unique<QSvgRenderer>(file));
  }
  update();
}

void WallpaperSurface::paint(QPainter* painter) {
  if (m_motifs.empty() || m_colors.isEmpty())
    return;

  const QRectF viewport = boundingRect();
  painter->setRenderHint(QPainter::Antialiasing);
  for (const QVariant& value : m_points) {
    const QVariantMap point = value.toMap();
    const QPointF center(point.value("x").toReal() * m_pitch, point.value("y").toReal() * m_pitch);
    const qreal size = m_baseSize * (1 + point.value("size").toReal() * m_variation);
    const qreal radius = size * 0.71;
    if (!viewport.adjusted(-radius, -radius, radius, radius).contains(center))
      continue;

    const size_t index = static_cast<size_t>(point.value("motif").toReal() * m_motifs.size());
    if (index >= m_motifs.size())
      continue;
    painter->save();
    painter->translate(center);
    painter->rotate(point.value("angle").toReal() * m_tilt);
    m_motifs[index]->render(painter, QRectF(-size / 2, -size / 2, size, size));
    painter->restore();
  }

  painter->setCompositionMode(QPainter::CompositionMode_SourceIn);
  if (m_colors.size() == 1) {
    painter->fillRect(viewport, m_colors.first());
  } else {
    QLinearGradient gradient(viewport.topLeft(), viewport.bottomRight());
    for (qsizetype i = 0; i < m_colors.size(); ++i)
      gradient.setColorAt(qreal(i) / (m_colors.size() - 1), m_colors.at(i));
    painter->fillRect(viewport, gradient);
  }
  painter->setCompositionMode(QPainter::CompositionMode_SourceOver);
}
