#include "emotecatalog.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>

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

QVariantMap EmoteCatalog::layout(const QString& text, int pixels,
                                 FontHelper* fonts) const {
  const auto refs = references(text);
  if (!fonts || refs.isEmpty()) return {};
  QString html;
  QVariantMap images;
  qreal lineWidth = 0, widest = 0;
  auto appendText = [&](const QString& part) {
    html += fonts->richText(part, pixels);
    const auto lines = part.split('\n');
    for (qsizetype i = 0; i < lines.size(); ++i) {
      if (i) lineWidth = 0;
      lineWidth += fonts->richTextWidth(lines[i], pixels);
      widest = qMax(widest, lineWidth);
    }
  };
  qsizetype end = 0;
  for (const auto& value : refs) {
    const auto ref = value.toMap();
    const auto pos = ref.value("offset").toLongLong();
    const auto len = ref.value("length").toLongLong();
    appendText(text.mid(end, pos - end));
    const auto item = lookup(text.mid(pos, len));
    const auto url = item.value("source").toString();
    const auto image = inlineImage(item, pixels);
    images.insert(url, image);
    const int width = image.value("width").toInt() + 2;
    const int height = image.value("height").toInt();
    html += QStringLiteral(
                "<img src=\"%1\" width=\"%2\" height=\"%3\" "
                "style=\"vertical-align:middle\"/>")
                .arg(url)
                .arg(width)
                .arg(height);
    lineWidth += width;
    widest = qMax(widest, lineWidth);
    end = pos + len;
  }
  appendText(text.mid(end));
  return {{"html", html},
          {"images", images},
          {"width", widest},
          {"single", lookup(text.trimmed())}};
}
