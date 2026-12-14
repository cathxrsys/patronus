#pragma once

#include <QColor>

#include "registry.h"

namespace syntax {
// Dark+ Pure Black (OLED) 1.0.1, with a separate Patronus high-contrast
// palette.
inline QColor color(Kind kind, bool highContrast) {
  const auto pick = [highContrast](QRgb oled, QRgb contrast) {
    return QColor::fromRgb(highContrast ? contrast : oled);
  };
  switch (kind) {
    case Kind::Keyword:
      return pick(0x569cd6, 0xffaaff);
    case Kind::Control:
      return pick(0xc586c0, 0xffaaff);
    case Kind::Constant:
      return pick(0x569cd6, 0xffb891);
    case Kind::String:
      return pick(0xce9178, 0xbaff99);
    case Kind::Number:
      return pick(0xb5cea8, 0xffb891);
    case Kind::Function:
      return pick(0xdcdcaa, 0x98cdff);
    case Kind::Type:
      return pick(0x4ec9b0, 0xffff66);
    case Kind::Variable:
      return pick(0x9cdcfe, 0xf7f7f7);
    case Kind::Comment:
      return pick(0x6a9955, 0xbac6d5);
    case Kind::Operator:
      return pick(0xd4d4d4, 0x00ffff);
    case Kind::TagPunctuation:
      return pick(0x808080, 0xffaaff);
    case Kind::Plain:
      return pick(0xd4d4d4, 0xf7f7f7);
  }
  return {};
}
}  // namespace syntax
