#pragma once

#include <QColor>
#include <QImage>
#include <QVariantList>

#include <algorithm>
#include <array>
#include <cmath>

namespace avatarpalette {

// Input is the small circular thumbnail, with transparent corners.
inline QVariantList waveColors(const QImage& image) {
  struct Bin {
    int count = 0, red = 0, green = 0, blue = 0;
  };
  std::array<Bin, 512> bins{};
  for (int y = 0; y < image.height(); ++y) {
    for (int x = 0; x < image.width(); ++x) {
      const auto pixel = image.pixelColor(x, y);
      if (pixel.alpha() < 128) continue;
      const int r = pixel.red(), g = pixel.green(), b = pixel.blue();
      auto& bin = bins[((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5)];
      ++bin.count;
      bin.red += r;
      bin.green += g;
      bin.blue += b;
    }
  }

  // Favor substantial patches of color over black backgrounds and isolated
  // highlights. Each new choice must stand apart from the preceding ones.
  QList<QColor> colors;
  while (colors.size() < 3) {
    QColor best;
    double bestScore = 0;
    for (const auto& bin : bins) {
      if (!bin.count) continue;
      const QColor c(bin.red / bin.count, bin.green / bin.count, bin.blue / bin.count);
      double distance = 1;
      for (const auto& prior : colors) {
        const double r = c.redF() - prior.redF();
        const double g = c.greenF() - prior.greenF();
        const double b = c.blueF() - prior.blueF();
        distance = std::min(distance, r * r + g * g + b * b);
      }
      if (distance < 0.035) continue;
      const double chroma = c.valueF() * c.saturationF();
      const double score = std::sqrt(bin.count) * distance *
                           (0.08 + 0.25 * c.valueF() + chroma);
      if (score > bestScore) {
        best = c;
        bestScore = score;
      }
    }
    if (!best.isValid()) break;
    colors.append(best);
  }
  if (colors.isEmpty()) return {};

  // Keep the hue of dark photos visible through translucent waves. A flat
  // avatar gets three tones of its own color, including for grayscale images.
  std::sort(colors.begin(), colors.end(), [](const QColor& a, const QColor& b) {
    return a.lightnessF() < b.lightnessF();
  });
  if (colors.size() == 2) {
    const auto a = colors.first(), b = colors.last();
    colors.insert(1, QColor((a.red() + b.red()) / 2, (a.green() + b.green()) / 2,
                            (a.blue() + b.blue()) / 2));
  }
  QVariantList result;
  for (int i = 0; i < 3; ++i) {
    const auto& c = colors.size() == 1 ? colors.first() : colors[i];
    float light = c.lightnessF();
    if (colors.size() == 1) {
      light = std::clamp(light, 0.46f, 0.80f) + (i - 1) * 0.15f;
    } else {
      light = std::max(light, 0.30f + 0.08f * i);
    }
    result.append(QColor::fromHslF(c.hslHueF(), c.hslSaturationF(), light).toRgb());
  }
  return result;
}

}  // namespace avatarpalette
