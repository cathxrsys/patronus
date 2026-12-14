#include "registry.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <algorithm>
#include <map>
#include <optional>

namespace syntax {
namespace {
QStringList list(const QJsonValue& value) {
  QStringList result;
  for (const auto& entry : value.toArray()) {
    if (!entry.toString().isEmpty()) result.append(entry.toString());
  }
  return result;
}

void apply(Language& rules, const QJsonObject& data) {
  if (data.contains("lineComments"))
    rules.lineComments = list(data["lineComments"]);
  if (data.contains("blockComment")) {
    const auto pair = list(data["blockComment"]);
    rules.commentStart = pair.value(0);
    rules.commentEnd = pair.value(1);
  }
  // Match triple quotes before ordinary quotes. A child grammar can
  // replace either group without losing the other one.
  auto quotes = [&](const char* field, bool multiline) {
    if (!data.contains(field)) return;
    rules.quotes.removeIf(
        [=](const Quote& q) { return q.multiline == multiline; });
    for (const auto& entry : data[field].toArray()) {
      auto open = entry.toString();
      auto close = open;
      if (entry.isArray()) {
        const auto pair = list(entry);
        open = pair.value(0);
        close = pair.value(1);
      }
      if (!open.isEmpty() && !close.isEmpty())
        rules.quotes.append({open, close, multiline});
    }
  };
  quotes("multilineStrings", true);
  quotes("strings", false);
  std::stable_sort(rules.quotes.begin(), rules.quotes.end(),
                   [](const Quote& a, const Quote& b) {
                     return a.open.size() > b.open.size();
                   });
  if (data.contains("escape")) {
    const auto escape = data["escape"].toString();
    rules.escape = escape.isEmpty() ? QChar() : escape.front();
  }
  rules.wordChars = data["wordChars"].toString(rules.wordChars);
  rules.insensitive = data["insensitive"].toBool(rules.insensitive);
  rules.markup = data["markup"].toBool(rules.markup);
  rules.keys = data["keys"].toBool(rules.keys);
  rules.capitalTypes = data["capitalTypes"].toBool(rules.capitalTypes);
  rules.variables = data["variables"].toBool(rules.variables);
  rules.directives = data["directives"].toBool(rules.directives);
  auto add = [&](const char* field, Kind kind) {
    for (const auto& word : list(data[field]))
      rules.words.insert(rules.insensitive ? word.toLower() : word, kind);
  };
  add("keywords", Kind::Keyword);
  add("control", Kind::Control);
  add("types", Kind::Type);
  add("builtins", Kind::Function);
  add("constants", Kind::Constant);
}
}  // namespace

const Language* lookup(const QString& label) {
  if (label.isEmpty()) return nullptr;
  static const QHash<QString, QString> names{
#include "languages.inc"
  };
  const auto name = names.value(label.trimmed().toLower());
  if (name.isEmpty()) return nullptr;
  // Stable addresses even when another lookup inserts a new grammar. A pending
  // (empty) entry also stops cycles in "extends".
  static std::map<QString, std::optional<Language>> cache;
  auto [it, inserted] = cache.try_emplace(name);
  auto& result = it->second;
  if (inserted) {
    QFile file(":/syntax/" + name + ".json");
    if (!file.open(QIODevice::ReadOnly)) return nullptr;
    const auto data = QJsonDocument::fromJson(file.readAll()).object();
    if (data.isEmpty()) return nullptr;
    Language rules;
    if (data.contains("extends")) {
      const auto* base = lookup(data["extends"].toString());
      if (!base) return nullptr;
      rules = *base;
    }
    apply(rules, data);
    result = std::move(rules);
  }
  return result ? &*result : nullptr;
}
}  // namespace syntax
