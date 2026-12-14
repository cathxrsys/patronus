#pragma once

#include <QHash>
#include <QStringList>

namespace syntax {
enum class Kind {
  Plain,
  Keyword,
  Control,
  Constant,
  Variable,
  TagPunctuation,
  String,
  Number,
  Function,
  Type,
  Comment,
  Operator
};

struct Quote {
  QString open, close;
  bool multiline;
};

struct Language {
  QHash<QString, Kind> words;
  QStringList lineComments;
  QString commentStart, commentEnd;
  QList<Quote> quotes;
  QString wordChars;
  QChar escape = '\\';
  bool insensitive = false;
  bool markup = false;
  bool keys = false;
  bool capitalTypes = false;
  bool variables = false;
  bool directives = false;
};

// Only bundled labels can resolve to a resource. The GUI thread shares rules
// between documents, including fences that use different aliases.
const Language* lookup(const QString& label);
}  // namespace syntax
