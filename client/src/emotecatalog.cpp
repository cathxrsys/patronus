#include "emotecatalog.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QTextDocument>
#include <QUrl>

#include "textformat.h"

namespace {
const QRegularExpression codePattern(QStringLiteral(":[A-Za-z0-9_]{1,64}:"));
}

EmoteCatalog& EmoteCatalog::instance() {
  static EmoteCatalog catalog;
  return catalog;
}

EmoteCatalog::EmoteCatalog() {
  QFile file(QStringLiteral(":/resources/emotes/catalog.json"));
  if (!file.open(QIODevice::ReadOnly)) {
    qWarning("Bundled emote catalog is missing");
    return;
  }
  const auto catalog = QJsonDocument::fromJson(file.readAll()).object();
  for (const auto& value : catalog.value("items").toArray()) {
    auto item = value.toObject().toVariantMap();
    const auto id = item.value("id").toString();
    const auto code = item.value("code").toString();
    item.insert("source",
                QStringLiteral("qrc:/resources/emotes/%1.webp").arg(id));
    byCode_.insert(code, item);
    codeById_.insert(id, code);
    items_.append(item);
  }
  tabIcon_ = lookup(codeById_.value(catalog.value("tabIcon").toString()))
                 .value("source")
                 .toString();
}

QVariantMap EmoteCatalog::lookup(const QString& code) const {
  return byCode_.value(code.toLower());
}

// Offsets use UTF-16 code units, as in QString and the QML editor.
QVariantList EmoteCatalog::references(const QString& text) const {
  QVariantList refs;
  qsizetype start = 0;
  while ((start = text.indexOf(':', start)) >= 0) {
    const auto match =
        codePattern.match(text, start, QRegularExpression::NormalMatch,
                          QRegularExpression::AnchorAtOffsetMatchOption);
    const auto item =
        match.hasMatch() ? lookup(match.captured()) : QVariantMap();
    if (item.isEmpty()) {
      ++start;
      continue;
    }
    refs.append(QVariantMap{{"offset", start},
                            {"length", match.capturedLength()},
                            {"id", item.value("id")}});
    start = match.capturedEnd();
  }
  return refs;
}

// Resolve a sender's alias to this snapshot's immutable shortcode. Older
// clients can read the original text without understanding these annotations.
QString EmoteCatalog::resolveReferences(const QString& text,
                                        const nlohmann::json& refs) const {
  if (!refs.is_array()) return text;
  QString result;
  qsizetype end = 0;
  for (const auto& ref : refs) {
    if (!ref.is_object() || !ref.contains("offset") ||
        !ref["offset"].is_number_unsigned() || !ref.contains("length") ||
        !ref["length"].is_number_unsigned() || !ref.contains("id") ||
        !ref["id"].is_string())
      continue;
    const auto pos = ref["offset"].get<quint64>();
    const auto len = ref["length"].get<quint64>();
    if (pos < quint64(end) || pos > quint64(text.size()) ||
        len > quint64(text.size()) - pos || len < 3 || len > 66)
      continue;
    const auto code =
        codeById_.value(QString::fromStdString(ref["id"].get<std::string>()));
    const auto original = text.mid(pos, len);
    if (code.isEmpty() ||
        codePattern.match(original).capturedLength() != qsizetype(len))
      continue;
    result += QStringView(text).mid(end, pos - end);
    result +=
        (original.compare(code, Qt::CaseInsensitive) == 0 ? original : code);
    end = pos + len;
  }
  return result + QStringView(text).mid(end);
}

QVariantMap EmoteCatalog::inlineImage(const QVariantMap& item, int pixels) {
  const int height = qRound(pixels * 1.28);
  const int width = qMax(1, qRound(height * item.value("width").toDouble() /
                                   item.value("height").toDouble()));
  return {{"width", width}, {"height", height}, {"animated", item.value("frames").toInt() > 1}};
}

namespace {
struct Link {
  qsizetype start;
  qsizetype end;
  QString url;
};

QList<Link> webLinks(const QString& text) {
  // Only HTTP(S) targets. Exclude email addresses and the host part of
  // unsupported schemes. The same canonical URL is shown and opened.
  static const QRegularExpression pattern(
      QStringLiteral(
          R"link((?<![\p{L}\p{N}_@./:-])(?:https?://[^\s<>"`]+|(?:[\p{L}\p{N}][\p{L}\p{N}-]{0,62}\.)+[\p{L}]{2,63}(?::\d+)?(?:[/?#][^\s<>"`]*)?(?![\p{L}\p{N}_@-])))link"),
      QRegularExpression::CaseInsensitiveOption);
  QList<Link> links;
  auto it = pattern.globalMatch(text);
  while (it.hasNext()) {
    const auto match = it.next();
    auto label = match.captured();
    int extraParens = label.count(')') - label.count('(');
    int extraBrackets = label.count(']') - label.count('[');
    while (!label.isEmpty()) {
      const auto last = label.back();
      if (last == ')' && extraParens > 0)
        --extraParens;
      else if (last == ']' && extraBrackets > 0)
        --extraBrackets;
      else if (!QStringLiteral(".,!?;:'»”}…").contains(last))
        break;
      label.chop(1);
    }
    const QUrl url(label.contains("://") ? label : "https://" + label);
    if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty() ||
        (url.scheme() != "http" && url.scheme() != "https"))
      continue;
    links.append({match.capturedStart(), match.capturedStart() + label.size(),
                  url.toString(QUrl::FullyEncoded)});
  }
  return links;
}
}  // namespace

QVariantMap EmoteCatalog::previewLayout(const QString& text, int pixels,
                                        FontHelper* fonts, const QVariantList& formats) const {
  if (!fonts || (formats.isEmpty() && !text.contains(':') && !text.contains("```")))
    return {};
  // Render the first visible line without the contact row's padding newline.
  // When code leads the message show the language and a literal first line.
  const auto blocks = textformat::fences(text);
  if (!blocks.isEmpty() && blocks.first().start == 0) {
    const auto& block = blocks.first();
    const auto body = QStringView(text).mid(block.body, block.bodyEnd - block.body).trimmed();
    const auto line = body.toString().section('\n', 0, 0);
    QString html = "<span style=\"font-family:'" + textformat::CodeFamily + "'\">";
    if (!block.language.isEmpty()) html += "<b>" + block.language.toHtmlEscaped() + "</b> · ";
    html += fonts->richText(line, pixels) + "</span>";
    return {{"html", html}};
  }
  return layout(text.section('\n', 0, 0), pixels, fonts, formats);
}

QVariantMap EmoteCatalog::messageLayout(const QString& text, int pixels,
                                        FontHelper* fonts,
                                        const QVariantList& formats,
                                        const QColor& linkColor,
                                        int codePixels) const {
  if (!fonts || text.isEmpty()) return {};
  QVariantList parts;
  qreal width = 0;
  qsizetype range = 0;
  auto prose = [&](int start, int end) {
    if (end <= start) return;
    QVariantList local;
    while (range < formats.size()) {
      const auto span = formats[range].toList();
      const int from = span.value(0).toInt();
      const int to = from + span.value(1).toInt();
      if (from >= end) break;
      if (to > start) {
        const int a = qMax(start, from);
        local.append(QVariant::fromValue(
            QVariantList{a - start, qMin(end, to) - a, span.value(2)}));
      }
      if (to > end) break;
      ++range;
    }
    const auto part =
        layout(text.mid(start, end - start), pixels, fonts, local, linkColor);
    width = qMax(width, part.value("width").toReal());
    parts.append(part);
  };
  int pos = 0;
  for (const auto& fence : textformat::fences(text)) {
    prose(pos, fence.start - 1);
    const auto code = text.mid(fence.body, fence.bodyEnd - fence.body);
    parts.append(QVariantMap{{"code", code}, {"language", fence.language}});
    QFont font(textformat::CodeFamily);
    font.setPixelSize(codePixels);
    const QFontMetricsF metrics(font);
    const auto lines = QStringView(code).split('\n');
    const int digits = qMax(2, int(QString::number(lines.size()).size()));
    // Match CodeBlock's line numbers, keeping the existing horizontal padding.
    const auto gutter = 17 + qCeil(digits * metrics.horizontalAdvance('0'));
    width = qMax(width, 230.);
    for (const auto& line : lines) {
      const auto lineWidth = metrics.horizontalAdvance(line.toString());
      width = qMax(width, gutter + 30 + lineWidth);
    }
    pos = fence.end + 1;
  }
  prose(pos, text.size());
  return {
      {"parts", parts}, {"width", width}, {"single", lookup(text.trimmed())}};
}

QVariantMap EmoteCatalog::layout(const QString& text, int pixels,
                                 FontHelper* fonts, const QVariantList& formats,
                                 const QColor& linkColor) const {
  auto refs = references(text);
  const bool message = linkColor.isValid();
  if (!fonts || (!message && refs.isEmpty() && formats.isEmpty())) return {};
  const auto links = message ? webLinks(text) : QList<Link>();
  if (!links.isEmpty()) {
    // A shortcode embedded in a URL belongs to the URL.
    int i = 0;
    refs.removeIf([&](const QVariant& ref) {
      const auto start = ref.toMap().value("offset").toInt();
      while (i < links.size() && links[i].end <= start) ++i;
      return i < links.size() &&
             links[i].start < start + ref.toMap().value("length").toInt();
    });
  }
  QString html;
  QVariantMap images;
  qreal lineWidth = 0, widest = 0;
  qsizetype rangeIndex = 0;
  auto appendStyled = [&](qsizetype start, qsizetype limit) {
    if (!formats.isEmpty()) {
      while (start < limit && rangeIndex < formats.size()) {
        const auto range = formats[rangeIndex].toList();
        const int from = range.value(0).toInt();
        const int to = from + range.value(1).toInt();
        const int flags = range.value(2).toInt();
        if (to <= start) {
          ++rangeIndex;
          continue;
        }
        if (from >= limit) break;
        if (start < from) {
          html += fonts->richText(text.mid(start, from - start), pixels);
          start = from;
        }
        const auto end = qMin<qsizetype>(to, limit);
        auto run = fonts->richText(text.mid(start, end - start), pixels);
        if (flags & textformat::Bold) run = "<b>" + run + "</b>";
        if (flags & textformat::Italic) run = "<i>" + run + "</i>";
        if (flags & textformat::Underline) run = "<u>" + run + "</u>";
        if (flags & textformat::Strike) run = "<s>" + run + "</s>";
        if (flags & textformat::Mono)
          run = "<span style=\"font-family:'" + textformat::CodeFamily +
                "'\">" + run + "</span>";
        html += run;
        start = end;
      }
      html += fonts->richText(text.mid(start, limit - start), pixels);
      return;
    }
    const auto part = text.mid(start, limit - start);
    html += fonts->richText(part, pixels);
    const auto lines = part.split('\n');
    for (qsizetype i = 0; i < lines.size(); ++i) {
      if (i) lineWidth = 0;
      lineWidth += fonts->richTextWidth(lines[i], pixels);
      widest = qMax(widest, lineWidth);
    }
  };
  int link = 0;
  auto appendText = [&](qsizetype start, qsizetype limit) {
    while (link < links.size() && links[link].end <= limit) {
      const auto& item = links[link++];
      appendStyled(start, item.start);
      html += "<a href=\"" + item.url.toHtmlEscaped() +
              "\" style=\"color:" + linkColor.name() +
              ";text-decoration:underline\">";
      appendStyled(item.start, item.end);
      html += "</a>";
      start = item.end;
    }
    appendStyled(start, limit);
  };
  qsizetype end = 0;
  for (const auto& value : refs) {
    const auto ref = value.toMap();
    const auto pos = ref.value("offset").toLongLong();
    const auto len = ref.value("length").toLongLong();
    appendText(end, pos);
    const auto item = lookup(text.mid(pos, len));
    const auto url = item.value("source").toString();
    const auto image = inlineImage(item, pixels);
    images.insert(url, image);
    const int width = image.value("width").toInt() + 2;
    const int height = image.value("height").toInt();
    html += QStringLiteral(
                "<img src=\"%1\" width=\"%2\" height=\"%3\" "
                "alt=\"%4\" style=\"vertical-align:middle\"/>")
                .arg(url)
                .arg(width)
                .arg(height)
                .arg(text.mid(pos, len).toHtmlEscaped());
    lineWidth += width;
    widest = qMax(widest, lineWidth);
    end = pos + len;
  }
  appendText(end, text.size());
  if (message || !formats.isEmpty())
    html = "<span style=\"white-space:pre-wrap\">" + html + "</span>";
  if (!formats.isEmpty()) {
    // Preserve indentation and measure the actual mixed fonts used by
    // EmoteText.
    QTextDocument document;
    document.setDocumentMargin(0);
    QFont font(QStringLiteral("Roboto"));
    font.setPixelSize(pixels);
    document.setDefaultFont(font);
    document.setHtml(html);
    widest = document.idealWidth();
  }
  return {{"html", html},
          {"images", images},
          {"width", widest},
          {"single", lookup(text.trimmed())}};
}
