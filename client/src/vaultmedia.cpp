#include "vaultmedia.h"

#include <array>
#include <cmath>

#include <QImageReader>
#include <QPointer>
#include <QVector3D>

#include "arcfile.h"
#include "filemessageutils.h"

namespace {
constexpr int gridSize = 8;

// Integrate a Gaussian over each cell, extending the edge colours to infinity.
// The same sigma on both axes keeps the blur round on a landscape preview.
template <int extent>
auto blurWeights() {
  constexpr float sigma = 11.0f;
  std::array<std::array<float, gridSize>, extent> weights;
  for (int p = 0; p < extent; ++p) {
    float previous = 0.0f;
    for (int i = 1; i < gridSize; ++i) {
      const float edge = float(i * extent) / gridSize;
      const float cumulative =
          0.5f * std::erfc((p + 0.5f - edge) / (sigma * std::sqrt(2.0f)));
      weights[p][i - 1] = cumulative - previous;
      previous = cumulative;
    }
    weights[p].back() = 1.0f - previous;
  }
  return weights;
}

// Reconstruct the background once per load. Only the specks change each frame.
QImage blurredMosaic(const QByteArray& rgb) {
  constexpr int width = 96, height = 60;
  static const auto horizontal = blurWeights<width>();
  static const auto vertical = blurWeights<height>();
  QVector3D rows[gridSize][width];
  const auto* pixel = reinterpret_cast<const uchar*>(rgb.constData());
  for (auto& row : rows) {
    for (int i = 0; i < gridSize; ++i, pixel += 3) {
      const QVector3D color(pixel[0], pixel[1], pixel[2]);
      for (int x = 0; x < width; ++x)
        row[x] += color * horizontal[x][i];
    }
  }

  QImage image(width, height, QImage::Format_RGB32);
  if (image.isNull()) return {};
  for (int y = 0; y < height; ++y) {
    auto* line = reinterpret_cast<QRgb*>(image.scanLine(y));
    for (int x = 0; x < width; ++x) {
      QVector3D color;
      for (int i = 0; i < gridSize; ++i)
        color += rows[i][x] * vertical[y][i];
      line[x] = qRgb(qRound(color.x()), qRound(color.y()), qRound(color.z()));
    }
  }
  return image;
}

QString localPath(const QString& id) {
  const auto path = QString::fromUtf8(
      QByteArray::fromBase64(id.toLatin1(), QByteArray::Base64UrlEncoding));
  return arc::managed(path) ? path : QString();
}
}  // namespace

QImage VaultMedia::requestImage(const QString& id, QSize* size,
                                const QSize& requested) {
  if (id.startsWith("mosaic/")) {
    const auto rgb = QByteArray::fromBase64(id.mid(7).toLatin1(), QByteArray::Base64UrlEncoding);
    if (rgb.size() != gridSize * gridSize * 3) return {};
    const auto image = blurredMosaic(rgb);
    if (size) *size = image.size();
    return image;
  }
  const auto path = localPath(id);
  if (path.isEmpty()) return {};
  auto input = arc::reader(path);
  if (!input) return {};
  QImageReader reader(input.get());
  reader.setAutoTransform(true);
  if (requested.isValid())
    reader.setScaledSize(reader.size().scaled(requested, Qt::KeepAspectRatio));
  auto image = reader.read();
  if (size) *size = image.size();
  return image;
}

QUrl VaultMedia::url(const QString& path) {
  return QUrl("image://vault/" + QString::fromLatin1(path.toUtf8().toBase64(
                                     QByteArray::Base64UrlEncoding |
                                     QByteArray::OmitTrailingEquals)));
}

void VaultMedia::load(QObject* object, const QUrl& url) {
  auto* player = qobject_cast<QMediaPlayer*>(object);
  if (!player) return;
  auto* old =
      player->findChild<QIODevice*>("vaultInput", Qt::FindDirectChildrenOnly);
  if (old) {
    player->setSourceDevice(nullptr);
    old->deleteLater();
    old->setObjectName({});
  }
  if (url.scheme() != "image" || url.host() != "vault") {
    player->setSource(url);
    return;
  }
  const auto path = localPath(url.path().mid(1));
  if (path.isEmpty()) return;
  auto input = arc::reader(path);
  if (!input) return;
  input->setParent(player);
  input->setObjectName("vaultInput");
#ifdef Q_OS_MACOS
  // Qt's AVFoundation backend infers the device stream type from the URL suffix.
  // Provide only an extension, never a path to a plaintext file.
  auto suffix = QFileInfo(arc::displayName(path)).suffix().toLower();
  if (!filemessage::suffixIsVideo(suffix)) suffix = "mp4";
  player->setSourceDevice(input.release(), QUrl("vault-media." + suffix));
#else
  player->setSourceDevice(input.release());
#endif
}
