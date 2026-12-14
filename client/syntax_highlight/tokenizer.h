#pragma once

#include "registry.h"

namespace syntax {
struct Span {
  int start, length;
  Kind kind;
};

struct Line {
  QList<Span> spans;
  int state = 0;
};

Line tokenize(const Language& language, QStringView text, int previousState);
}  // namespace syntax
