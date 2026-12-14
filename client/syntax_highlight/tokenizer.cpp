#include "tokenizer.h"

#include <algorithm>

namespace syntax {
namespace {
// Positive states live on QTextBlock. The index of a multiline delimiter
// distinguishes e.g. Python's two different triple-quoted strings.
enum State {
  Normal,
  Comment,
  Tag,
  AttributeSingle,
  AttributeDouble,
  Multiline
};

int skipSpace(QStringView text, int pos) {
  while (pos < text.size() && text[pos].isSpace()) ++pos;
  return pos;
}

int numberEnd(QStringView text, int pos) {
  const int end = text.size();
  const bool hex = text.mid(pos, 2).compare(u"0x", Qt::CaseInsensitive) == 0;
  if (hex || text.mid(pos, 2).compare(u"0b", Qt::CaseInsensitive) == 0 ||
      text.mid(pos, 2).compare(u"0o", Qt::CaseInsensitive) == 0)
    pos += 2;
  while (pos < end) {
    const auto c = text[pos];
    if (c.isDigit() || c == '_' ||
        (hex && c.toLower() >= 'a' && c.toLower() <= 'f'))
      ++pos;
    else if (c == '.' && pos + 1 < end && text[pos + 1].isDigit())
      ++pos;
    else
      break;
  }
  if (pos < end && text[pos].toLower() == (hex ? 'p' : 'e')) {
    int exponent = pos + 1;
    if (exponent < end && (text[exponent] == '+' || text[exponent] == '-'))
      ++exponent;
    if (exponent < end && text[exponent].isDigit()) {
      pos = exponent;
      while (pos < end && text[pos].isDigit()) ++pos;
    }
  }
  return pos;
}

class Scanner {
 public:
  Scanner(const Language& language, QStringView text, int state)
      : rules(language), text(text), line{{}, qMax(0, state)} {}

  Line run() {
    if (line.state == Comment)
      comment();
    else if (line.state >= Multiline) {
      const auto index = line.state - Multiline;
      if (index < rules.quotes.size())
        quoted(rules.quotes[index].close, line.state);
      else
        line.state = Normal;
    } else if (line.state == AttributeSingle || line.state == AttributeDouble) {
      quoted(line.state == AttributeSingle ? u"'" : u"\"", line.state);
    }
    while (pos < text.size()) {
      start = pos;
      if (text[pos].isSpace()) {
        ++pos;
      } else if (!rules.commentStart.isEmpty() && matches(rules.commentStart)) {
        pos += rules.commentStart.size();
        comment();
      } else if (rules.markup) {
        markup();
      } else if (std::any_of(rules.lineComments.cbegin(),
                             rules.lineComments.cend(),
                             [this](const QString& s) { return matches(s); })) {
        pos = text.size();
        add(Kind::Comment);
      } else if (auto index = quoteIndex(); index >= 0) {
        const auto& quote = rules.quotes[index];
        pos += quote.open.size();
        quoted(quote.close, quote.multiline ? Multiline + index : Normal);
      } else if (text[pos].isDigit() ||
                 (text[pos] == '.' && pos + 1 < text.size() &&
                  text[pos + 1].isDigit())) {
        pos = numberEnd(text, pos);
        add(Kind::Number);
      } else if (rules.directives && text[pos] == '#') {
        pos = skipSpace(text, pos + 1);
        while (pos < text.size() && text[pos].isLetter()) ++pos;
        add(Kind::Keyword);
      } else if (wordChar(text[pos])) {
        identifier();
      } else {
        const auto c = text[pos++];
        if (QStringView(u"+-*/%=!<>&|^~?:@").contains(c)) add(Kind::Operator);
      }
    }
    return std::move(line);
  }

 private:
  bool matches(QStringView token) const {
    return text.sliced(pos).startsWith(token);
  }
  int quoteIndex() const {
    for (int i = 0; i < rules.quotes.size(); ++i)
      if (matches(rules.quotes[i].open)) return i;
    return -1;
  }
  bool wordChar(QChar c) const {
    return c.isLetterOrNumber() || c == '_' || rules.wordChars.contains(c);
  }

  void add(Kind kind) {
    if (pos == start || kind == Kind::Plain) return;
    if (!line.spans.isEmpty()) {
      auto& last = line.spans.last();
      if (last.kind == kind && last.start + last.length == start) {
        last.length += pos - start;
        return;
      }
    }
    line.spans.append({start, pos - start, kind});
  }

  void comment() {
    const int close = text.indexOf(rules.commentEnd, pos);
    line.state = close < 0 ? Comment : Normal;
    pos = close < 0 ? text.size() : close + rules.commentEnd.size();
    add(Kind::Comment);
  }

  bool key() const {
    if (!rules.keys) return false;
    const int next = skipSpace(text, pos);
    return next < text.size() && text[next] == ':';
  }

  void quoted(QStringView delimiter, int continued) {
    line.state = continued;
    while (pos < text.size()) {
      if (matches(delimiter)) {
        pos += delimiter.size();
        line.state = rules.markup ? Tag : Normal;
        break;
      }
      if (!rules.escape.isNull() && text[pos] == rules.escape &&
          pos + 1 < text.size())
        ++pos;
      ++pos;
    }
    add(key() ? Kind::Variable : Kind::String);
  }

  void identifier() {
    while (pos < text.size() && wordChar(text[pos])) ++pos;
    const auto word = text.sliced(start, pos - start);
    auto kind = rules.words.value(rules.insensitive ? word.toString().toLower()
                                                    : word.toString());
    const int next = skipSpace(text, pos);
    if (key())
      kind = Kind::Variable;
    else if (kind == Kind::Plain && next < text.size() && text[next] == '(')
      kind = Kind::Function;
    else if (kind == Kind::Plain && rules.capitalTypes &&
             word.front().isUpper())
      kind = Kind::Type;
    else if (kind == Kind::Plain && rules.variables)
      kind = Kind::Variable;
    add(kind);
  }

  // Text between tags is literal. Preserve the tag state across wrapped
  // attribute lists, even if a quoted value contains '>'.
  void markup() {
    const auto c = text[pos++];
    if (c == '<') {
      line.state = Tag;
      if (pos < text.size() && QStringView(u"/!?").contains(text[pos])) ++pos;
      add(Kind::TagPunctuation);
      start = pos;
      while (pos < text.size() && wordChar(text[pos])) ++pos;
      add(Kind::Keyword);
    } else if (line.state == Tag) {
      if (c == '>' || c == '/') {
        if (c == '>') line.state = Normal;
        add(Kind::TagPunctuation);
      } else if (c == '\'' || c == '"') {
        quoted(text.sliced(start, 1),
               c == '\'' ? AttributeSingle : AttributeDouble);
      } else if (wordChar(c)) {
        while (pos < text.size() && wordChar(text[pos])) ++pos;
        add(Kind::Variable);
      } else if (c == '=')
        add(Kind::Operator);
    }
  }

  const Language& rules;
  QStringView text;
  Line line;
  int start = 0;
  int pos = 0;
};
}  // namespace

Line tokenize(const Language& language, QStringView text, int previousState) {
  return Scanner(language, text, previousState).run();
}
}  // namespace syntax
