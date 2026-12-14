#pragma once

#include <QColor>

#include "registry.h"

namespace syntax {
// All themes use the Dark+ Pure Black (OLED) 1.0.1 syntax colors.
inline QColor color(Kind kind) {
  switch (kind) {
    case Kind::Control:
      return QColor::fromRgb(0xc586c0);
    case Kind::Keyword:
    case Kind::Constant:
      return QColor::fromRgb(0x569cd6);
    case Kind::String:
      return QColor::fromRgb(0xce9178);
    case Kind::Number:
      return QColor::fromRgb(0xb5cea8);
    case Kind::Function:
      return QColor::fromRgb(0xdcdcaa);
    case Kind::Type:
      return QColor::fromRgb(0x4ec9b0);
    case Kind::Variable:
      return QColor::fromRgb(0x9cdcfe);
    case Kind::Comment:
      return QColor::fromRgb(0x6a9955);
    case Kind::TagPunctuation:
      return QColor::fromRgb(0x808080);
    case Kind::Operator:
    case Kind::Plain:
      return QColor::fromRgb(0xd4d4d4);
  }
  return {};
}
}  // namespace syntax
