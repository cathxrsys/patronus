#pragma once

#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QTextBoundaryFinder>
#include <QVariantList>

namespace textformat {
enum Style {
  Bold = 1,
  Italic = 2,
  Underline = 4,
  Strike = 8,
  Mono = 16,
  Code = 32
};
constexpr int All = Bold | Italic | Underline | Strike | Mono;
inline const QString CodeFamily = QStringLiteral("JetBrains Mono");

// A fence occupies entire lines. Incomplete fences protect the draft from
// shortcuts while typing but are displayed literally in received messages.
struct Fence {
  int start;
  int end;
  int body;
  int bodyEnd;
  QString language;
  bool complete;
};

inline QList<Fence> fences(const QString& text, bool draft = false) {
  QList<Fence> blocks;
  if (!text.contains("```")) return blocks;
  static const QRegularExpression opener(
      QStringLiteral(R"(^[ \t]*(`{3,})[ \t]*([A-Za-z0-9_.+#-]{0,48})[ \t]*$)"));
  QString marker;
  Fence current{};
  for (int pos = 0; pos <= text.size();) {
    int end = text.indexOf('\n', pos);
    if (end < 0) end = text.size();
    const auto line = QStringView(text).mid(pos, end - pos).trimmed();
    if (marker.isEmpty()) {
      const auto match = opener.matchView(line);
      if (match.hasMatch()) {
        marker = match.captured(1);
        current = {pos,
                   int(text.size()),
                   qMin(end + 1, int(text.size())),
                   int(text.size()),
                   match.captured(2),
                   false};
      }
    } else if (line == marker) {
      current.end = end;
      current.bodyEnd = qMax(current.body, pos - 1);
      current.complete = true;
      blocks.append(current);
      marker.clear();
    }
    pos = end + 1;
  }
  if (draft && !marker.isEmpty()) blocks.append(current);
  return blocks;
}

// Ranges are ordered, disjoint [UTF-16 offset, length, style bits] triples.
// Only these flags cross the wire. Never load a peer's HTML or font names.
inline QByteArray encode(const QVariantList& spans) {
  return spans.isEmpty()
             ? QByteArray()
             : QJsonDocument::fromVariant(spans).toJson(QJsonDocument::Compact);
}

inline QVariantList decode(const QString& text, const QByteArray& data) {
  if (data.isEmpty()) return {};
  const auto ranges = QJsonDocument::fromJson(data).array();
  if (ranges.isEmpty() || ranges.size() > text.size()) return {};
  QTextBoundaryFinder boundaries(QTextBoundaryFinder::Grapheme, text);
  QVariantList result;
  int end = 0;
  for (const auto& value : ranges) {
    const auto range = value.toArray();
    if (range.size() != 3) continue;
    const int start = range[0].toInt(-1);
    const int length = range[1].toInt();
    const int flags = range[2].toInt();
    if (start < end || length <= 0 || length > text.size() - start ||
        flags <= 0 || (flags & ~All))
      continue;
    boundaries.setPosition(start);
    if (!boundaries.isAtBoundary()) continue;
    boundaries.setPosition(start + length);
    if (!boundaries.isAtBoundary()) continue;
    result.append(QVariant::fromValue(QVariantList{start, length, flags}));
    end = start + length;
  }
  return result;
}
}  // namespace textformat
