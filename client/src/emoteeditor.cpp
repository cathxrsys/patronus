#include "emoteeditor.h"

#include <QAbstractTextDocumentLayout>
#include <QClipboard>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QKeyEvent>
#include <QRegularExpression>
#include <QScopedValueRollback>
#include <QTextBlock>
#include <QTextBoundaryFinder>
#include <QTimer>

#include "clipboardhelper.h"
#include "emotecatalog.h"
#include "textformat.h"

namespace {
// Qt can pair regional indicators out of phase after another emoji.
// Count from the beginning of the flag run, including adjacent flags.
int flagStart(QStringView text, int pos) {
  const auto indicator = [text](int i) {
    if (i < 0 || i + 1 >= text.size() || !text[i].isHighSurrogate() ||
        !text[i + 1].isLowSurrogate())
      return false;
    const auto cp = QChar::surrogateToUcs4(text[i], text[i + 1]);
    return cp >= 0x1F1E6 && cp <= 0x1F1FF;
  };
  if (!indicator(pos)) return -1;
  int first = pos;
  while (indicator(first - 2)) first -= 2;
  const int start = pos - (pos - first) % 4;
  return indicator(start + 2) ? start : -1;
}

QString shortcode(const QTextCharFormat& format) {
  return format.isImageFormat()
             ? format.stringProperty(QTextFormat::ImageAltText)
             : QString();
}

int styleBits(const QTextCharFormat& format) {
  using namespace textformat;
  if (format.isImageFormat()) return 0;
  int flags = 0;
  if (format.fontWeight() >= QFont::Bold) flags |= Bold;
  if (format.fontItalic()) flags |= Italic;
  if (format.fontUnderline()) flags |= Underline;
  if (format.fontStrikeOut()) flags |= Strike;
  if (format.fontFamilies().toStringList().value(0) == CodeFamily)
    flags |= Mono;
  return flags;
}
}  // namespace

EmoteEditor::EmoteEditor(QObject* parent) : QObject(parent) {
  connect(this, &EmoteEditor::metricsChanged, this,
          &EmoteEditor::scheduleRefresh);
  connect(this, &EmoteEditor::playingChanged, this,
          [this] { frames_.setPlaying(playing_); });
  connect(&frames_, &InlineEmoteFrames::frameChanged, this,
          [this](const QString& source) {
            if (!document_) return;
            // Invalidate only the scene-graph nodes for lines containing this
            // emote. Animation must not trigger text edits, IME resets or undo
            // commands.
            for (const auto& block : blocks_.value(source))
              if (block.isValid())
                emit document_->documentLayout()->updateBlock(block);
          });
}

void EmoteEditor::setEditor(QQuickItem* editor) {
  if (editor_ == editor) return;
  if (editor_) editor_->removeEventFilter(this);
  if (document_) disconnect(document_, nullptr, this, nullptr);
  editor_ = editor;
  auto* quickDoc =
      editor ? editor->property("textDocument").value<QQuickTextDocument*>()
             : nullptr;
  document_ = quickDoc ? quickDoc->textDocument() : nullptr;
  frames_.setDocument(document_);
  if (document_) {
    editor->installEventFilter(this);
    connect(document_, &QTextDocument::contentsChanged, this, [this] {
      if (formatting_) return;
      emit plainTextChanged();
      scheduleRefresh();
    });
    scheduleRefresh();
  }
  emit editorChanged();
}

void EmoteEditor::scheduleRefresh() {
  if (pending_) return;
  pending_ = true;
  QTimer::singleShot(0, this, [this] {
    pending_ = false;
    refresh();
  });
}

QString EmoteEditor::expandedText(int from, int to) const {
  if (!document_) return {};
  const QString raw = document_->toPlainText();
  from = qBound(0, from, int(raw.size()));
  to = qBound(from, to, int(raw.size()));
  QString text;
  int start = from;
  for (int pos = raw.indexOf(QChar::ObjectReplacementCharacter, from);
       pos >= 0 && pos < to;
       pos = raw.indexOf(QChar::ObjectReplacementCharacter, pos + 1)) {
    QTextCursor cursor(document_);
    cursor.setPosition(pos + 1);
    const auto code = shortcode(cursor.charFormat());
    if (code.isEmpty()) continue;
    text += QStringView(raw).mid(start, pos - start);
    text += code;
    start = pos + 1;
  }
  return text + QStringView(raw).mid(start, to - start);
}

QString EmoteEditor::plainText() const {
  return document_ ? expandedText(0, document_->characterCount() - 1)
                   : QString();
}

void EmoteEditor::refresh() {
  if (!document_ || formatting_ ||
      editor_->property("inputMethodComposing").toBool())
    return;
  QScopedValueRollback guard(formatting_, true);
  const auto raw = document_->toPlainText();
  const auto& catalog = EmoteCatalog::instance();
  const auto readOnly = editor_->property("readOnly").toBool();
  const auto fences =
      readOnly ? QList<textformat::Fence>() : textformat::fences(raw, true);
  auto refs = readOnly ? QVariantList() : catalog.references(raw);
  if (!fences.isEmpty()) {
    // Shortcodes and formatting pasted into a code block stay literal.
    int index = 0;
    refs.removeIf([&](const QVariant& ref) {
      const int pos = ref.toMap().value("offset").toInt();
      while (index < fences.size() && fences[index].end <= pos) ++index;
      return index < fences.size() && pos >= fences[index].start;
    });
    QList<QPair<int, int>> styled;
    for (const auto& fence : fences) {
      for (auto block = document_->findBlock(fence.start);
           block.isValid() && block.position() < fence.end;
           block = block.next()) {
        for (auto it = block.begin(); !it.atEnd(); ++it) {
          const auto f = it.fragment();
          if (styleBits(f.charFormat()) || f.charFormat().isImageFormat())
            styled.append({f.position(), f.position() + f.length()});
        }
      }
    }
    if (!styled.isEmpty()) {
      QTextCursor cursor(document_);
      cursor.joinPreviousEditBlock();
      for (auto it = styled.crbegin(); it != styled.crend(); ++it) {
        cursor.setPosition(it->first);
        cursor.setPosition(it->second, QTextCursor::KeepAnchor);
        const auto code = shortcode(cursor.charFormat());
        if (!code.isEmpty())
          cursor.insertText(code, QTextCharFormat());
        else
          cursor.setCharFormat(QTextCharFormat());
      }
      cursor.endEditBlock();
      emit plainTextChanged();
      scheduleRefresh();
      return;
    }
  }
  QTextCursor edit(document_);
  if (!refs.isEmpty()) {
    // Undo of a typed closing colon or a paste also undoes its presentation.
    edit.joinPreviousEditBlock();
    for (auto it = refs.crbegin(); it != refs.crend(); ++it) {
      const auto ref = it->toMap();
      const int pos = ref.value("offset").toInt();
      const int length = ref.value("length").toInt();
      const auto code = raw.mid(pos, length);
      const auto item = catalog.lookup(code);
      const auto image = catalog.inlineImage(item, pixels_);
      QTextImageFormat format;
      // Qt Quick draws one inline object per text fragment. Keep adjacent
      // identical pictures in distinct fragments while sharing their decoder.
      format.setProperty(QTextFormat::UserProperty, ++nextOccurrence_);
      format.setName(item.value("source").toString());
      format.setProperty(QTextFormat::ImageAltText, code);
      // The emoji font already sets the ascent of a mixed line. Qt Quick's middle
      // alignment includes the descent and places WebP artwork below it.
      format.setFont(editor_->property("font").value<QFont>());
      format.setVerticalAlignment(QTextCharFormat::AlignTop);
      format.setWidth(image.value("width").toInt() + 2);
      format.setHeight(image.value("height").toInt());
      edit.setPosition(pos);
      edit.setPosition(pos + length, QTextCursor::KeepAnchor);
      edit.insertImage(format);
    }
    edit.endEditBlock();
  }

  QVariantMap images;
  blocks_.clear();
  for (auto block = document_->begin(); block.isValid(); block = block.next()) {
    for (auto it = block.begin(); !it.atEnd(); ++it) {
      const auto format = it.fragment().charFormat();
      const auto code = shortcode(format);
      if (code.isEmpty()) continue;
      const auto item = catalog.lookup(code);
      const auto source = format.toImageFormat().name();
      images.insert(source, catalog.inlineImage(item, pixels_));
      auto& blocks = blocks_[source];
      if (blocks.isEmpty() || blocks.last() != block) blocks.append(block);
    }
  }
  frames_.setPlaying(playing_);
  frames_.setImages(images);
  if (!refs.isEmpty()) emit plainTextChanged();
}

// The picker removes one visible unit. Hardware/IME Backspace still goes
// through unfoldPrevious() so a shortcode can be edited letter by letter.
void EmoteEditor::pickerBackspace() {
  if (!editor_ || !document_ || editor_->property("readOnly").toBool())
    return;
  int from = editor_->property("selectionStart").toInt();
  const int to = editor_->property("selectionEnd").toInt();
  if (to <= 0) return;
  if (from == to) {
    const auto text = document_->toPlainText();
    // Inline emotes occupy a single object character. A newly inserted
    // shortcode may still be plain text until the pending refresh runs.
    if (text.at(to - 1) == QLatin1Char(':')) {
      static const QRegularExpression code(QStringLiteral(":[A-Za-z0-9_]{1,64}:\\z"));
      const auto match = code.matchView(QStringView(text).left(to), qMax(0, to - 66));
      if (match.hasMatch()) from = match.capturedStart();
    }
    const int flag = flagStart(text, to - 2);
    if (flag >= 0 && flag + 4 == to) from = flag;
    if (from == to) {
      QTextBoundaryFinder graphemes(QTextBoundaryFinder::Grapheme, text);
      graphemes.setPosition(to);
      from = graphemes.toPreviousBoundary();
      if (from < 0) return;
    }
    // The chat composer inserts a zero-width metrics anchor before an
    // initial emoji. Do not leave an invisible character in an empty field.
    if (from == 1 && text.front() == QChar(0x200B)) from = 0;
  }
  QTextCursor cursor(document_);
  cursor.setPosition(from);
  cursor.setPosition(to, QTextCursor::KeepAnchor);
  cursor.removeSelectedText();
  editor_->setProperty("cursorPosition", from);
}

bool EmoteEditor::unfoldPrevious() {
  if (!editor_ || !document_ ||
      editor_->property("inputMethodComposing").toBool() ||
      editor_->property("readOnly").toBool() ||
      editor_->property("selectionStart") != editor_->property("selectionEnd"))
    return false;
  const int pos = editor_->property("cursorPosition").toInt();
  if (pos <= 0 ||
      document_->characterAt(pos - 1) != QChar::ObjectReplacementCharacter)
    return false;
  QTextCursor cursor(document_);
  cursor.setPosition(pos);
  const auto code = shortcode(cursor.charFormat());
  if (code.isEmpty()) return false;
  cursor.setPosition(pos - 1, QTextCursor::KeepAnchor);
  cursor.insertText(code.chopped(1), QTextCharFormat());
  editor_->setProperty("cursorPosition", pos - 1 + code.size() - 1);
  return true;
}

namespace {
// Coordinates are relative to the document, excluding the editor's padding.
// Hit the actual glyph, even when the nearest caret is to its right.
int characterPosition(QTextDocument* document, const QPointF& point) {
  if (!document) return -1;
  const int hit = document->documentLayout()->hitTest(point, Qt::ExactHit);
  if (hit < 0) return -1;
  const auto block = document->findBlock(hit);
  if (!block.isValid()) return -1;
  const auto layout = block.layout();
  const auto local = point - layout->position();
  const auto line = layout->lineForTextPosition(hit - block.position());
  if (!line.isValid() || !line.naturalTextRect().contains(local)) return -1;
  const int pos = block.position() +
                  line.xToCursor(local.x(), QTextLine::CursorOnCharacter);
  return pos < block.position() + block.length() - 1 ? pos : -1;
}

int monoPosition(QTextDocument* document, const QPointF& point) {
  const int pos = characterPosition(document, point);
  if (pos < 0) return -1;
  QTextCursor cursor(document);
  cursor.setPosition(pos + 1);
  const auto format = cursor.charFormat();
  if (format.isAnchor() || !(styleBits(format) & textformat::Mono)) return -1;
  return pos;
}
}  // namespace

QVariantList EmoteEditor::emojiRangeAt(qreal x, qreal y) const {
  const int pos = characterPosition(document_, {x, y});
  if (pos < 0) return {};
  if (document_->characterAt(pos) == QChar::ObjectReplacementCharacter)
    return {pos, pos + 1};

  // Word selection can swallow adjacent emoji. Keep a flag, skin tone or
  // joined family together while selecting just the touched grapheme.
  const auto block = document_->findBlock(pos);
  const auto text = block.text();
  const int flag = flagStart(text, pos - block.position());
  if (flag >= 0)
    return {block.position() + flag, block.position() + flag + 4};
  QTextBoundaryFinder finder(QTextBoundaryFinder::Grapheme, text);
  finder.setPosition(pos - block.position());
  const int start =
      finder.isAtBoundary() ? finder.position() : finder.toPreviousBoundary();
  const int end = finder.toNextBoundary();
  if (start < 0 || end <= start ||
      !FontHelper::clusterIsEmoji(text.mid(start, end - start)))
    return {};
  return {block.position() + start, block.position() + end};
}

bool EmoteEditor::monoAt(qreal x, qreal y) const {
  return monoPosition(document_, {x, y}) >= 0;
}

QVariantList EmoteEditor::copyMonoAt(qreal x, qreal y) const {
  const int pos = monoPosition(document_, {x, y});
  if (pos < 0) return {};
  const auto block = document_->findBlock(pos);
  int start = block.position(), end = start;
  // Bold/italic changes may split one monospace run into several fragments.
  for (auto it = block.begin(); !it.atEnd(); ++it) {
    const auto fragment = it.fragment();
    const auto format = fragment.charFormat();
    if (format.isAnchor() || !(styleBits(format) & textformat::Mono)) {
      if (end > pos) break;
      start = fragment.position() + fragment.length();
    }
    end = fragment.position() + fragment.length();
  }
  if (start > pos || end <= pos) return {};
  ClipboardHelper::copyText(expandedText(start, end));

  // Return one highlight per visual line, without disturbing text selection.
  QVariantList rects;
  const auto layout = block.layout();
  start -= block.position();
  end -= block.position();
  for (int i = layout->lineForTextPosition(start).lineNumber();
       i >= 0 && i < layout->lineCount(); ++i) {
    const auto line = layout->lineAt(i);
    if (line.textStart() >= end) break;
    const auto left = line.cursorToX(qMax(start, line.textStart()));
    const auto right = line.cursorToX(qMin(end, line.textStart() + line.textLength()));
    rects.append(QRectF(layout->position() + QPointF(qMin(left, right), line.y()),
                        QSizeF(qAbs(right - left), line.height())));
  }
  return rects;
}

bool EmoteEditor::inCode(int position) const {
  if (!document_) return false;
  for (const auto& fence : textformat::fences(document_->toPlainText(), true))
    if (position >= fence.start && position <= fence.end) return true;
  return false;
}

bool EmoteEditor::toggleFormat(int style) {
  using namespace textformat;
  if (!editor_ || !document_ || editor_->property("readOnly").toBool())
    return false;
  const int from = editor_->property("selectionStart").toInt();
  const int to = editor_->property("selectionEnd").toInt();
  if (from >= to) return false;

  const auto raw = document_->toPlainText();
  for (const auto& fence : fences(raw, true)) {
    if (from >= fence.end || to <= fence.start) continue;
    // Code and Clear Formatting both unwrap an existing block.
    if (!fence.complete || from < fence.start || to > fence.end ||
        (style != Code && style != 0))
      return false;
    QTextCursor cursor(document_);
    cursor.setPosition(fence.start);
    cursor.setPosition(fence.end, QTextCursor::KeepAnchor);
    cursor.insertText(raw.mid(fence.body, fence.bodyEnd - fence.body),
                      QTextCharFormat());
    return true;
  }
  if (style == Code) {
    const auto body = expandedText(from, to).remove(QChar(0x200B));
    int longest = 2, run = 0;
    for (const auto ch : body) {
      run = ch == '`' ? run + 1 : 0;
      longest = qMax(longest, run);
    }
    const QString marker(longest + 1, '`');
    const QString prefix = (from && raw[from - 1] != '\n' ? "\n" : "") + marker;
    const QString suffix = (to < raw.size() && raw[to] != '\n') ? "\n" : "";
    QTextCursor cursor(document_);
    cursor.setPosition(from);
    cursor.setPosition(to, QTextCursor::KeepAnchor);
    cursor.insertText(prefix + '\n' + body + '\n' + marker + suffix,
                      QTextCharFormat());
    editor_->setProperty("cursorPosition", from + prefix.size());
    return true;
  }

  // Toggle off only if the entire selection already has this style.
  bool remove = true;
  for (auto block = document_->findBlock(from);
       block.isValid() && block.position() < to; block = block.next()) {
    for (auto it = block.begin(); !it.atEnd(); ++it) {
      const auto fragment = it.fragment();
      if (fragment.position() >= to) break;
      if (fragment.position() + fragment.length() <= from) continue;
      const auto format = fragment.charFormat();
      if (!format.isImageFormat() && !(styleBits(format) & style))
        remove = false;
    }
  }

  QTextCharFormat delta;
  switch (style) {
    case Bold:
      delta.setFontWeight(remove ? QFont::Normal : QFont::Bold);
      break;
    case Italic:
      delta.setFontItalic(!remove);
      break;
    case Underline:
      delta.setFontUnderline(!remove);
      break;
    case Strike:
      delta.setFontStrikeOut(!remove);
      break;
    case Mono:
    case 0: {
      auto families = editor_->property("font").value<QFont>().families();
      if (style == Mono && !remove) families.prepend(CodeFamily);
      delta.setFontFamilies(families);
      if (!style) {
        delta.setFontWeight(QFont::Normal);
        delta.setFontItalic(false);
        delta.setFontUnderline(false);
        delta.setFontStrikeOut(false);
      }
      break;
    }
    default:
      return false;
  }
  QTextCursor cursor(document_);
  cursor.setPosition(from);
  cursor.setPosition(to, QTextCursor::KeepAnchor);
  cursor.mergeCharFormat(delta);
  return true;
}

QVariantList EmoteEditor::formats(int leading, int length) const {
  if (!document_ || !editor_ || length <= 0) return {};
  // Map document positions to the actual outgoing text. Inline images
  // expand to shortcodes, the metrics anchor disappears, and the IME's
  // uncommitted text occupies space at the caret.
  const int caret = editor_->property("cursorPosition").toInt();
  const QString preedit = editor_->property("preeditText").toString();
  int offset = -leading;
  QVariantList result;
  for (auto block = document_->begin(); block.isValid(); block = block.next()) {
    for (auto it = block.begin(); !it.atEnd(); ++it) {
      const auto fragment = it.fragment();
      const auto format = fragment.charFormat();
      const auto code = shortcode(format);
      const auto text = code.isEmpty() ? fragment.text() : code;
      int size = text.size() - text.count(QChar(0x200B));
      if (!preedit.isEmpty()) {
        if (caret == fragment.position())
          offset += preedit.size();
        else if (fragment.position() < caret &&
                 caret < fragment.position() + fragment.length())
          size += preedit.size();
      }
      const int flags = styleBits(format);
      const int start = qMax(0, offset);
      offset += size;
      const int end = qMin(length, offset);
      if (flags && end > start)
        result.append(
            QVariant::fromValue(QVariantList{start, end - start, flags}));
    }
    if (caret == block.position() + block.length() - 1)
      offset += preedit.size();
    ++offset;  // paragraph separator
  }
  return result;
}

bool EmoteEditor::copySelection(bool cut) {
  if (!document_ || !editor_) return false;
  const int from = editor_->property("selectionStart").toInt();
  const int to = editor_->property("selectionEnd").toInt();
  if (from >= to) return false;
  auto text = expandedText(from, to);
  text.remove(QChar(0x200B));  // QML's local caret-height anchor.
  // Keep cut synchronous so text is not removed before the write.
  if (cut)
    QGuiApplication::clipboard()->setText(text);
  else
    ClipboardHelper::copyText(text);
  if (cut && !editor_->property("readOnly").toBool()) {
    QTextCursor cursor(document_);
    cursor.setPosition(from);
    cursor.setPosition(to, QTextCursor::KeepAnchor);
    cursor.removeSelectedText();
  }
  return true;
}

bool EmoteEditor::eventFilter(QObject* object, QEvent* event) {
  if (object != editor_) return false;
  if (event->type() == QEvent::KeyPress) {
    auto* key = static_cast<QKeyEvent*>(event);
    if (key->matches(QKeySequence::Copy)) return copySelection(false);
    if (key->matches(QKeySequence::Cut)) return copySelection(true);
    if (key->key() == Qt::Key_Backspace && key->modifiers() == Qt::NoModifier)
      return unfoldPrevious();
  } else if (event->type() == QEvent::InputMethod) {
    auto* ime = static_cast<QInputMethodEvent*>(event);
    if (ime->commitString().isEmpty() && ime->preeditString().isEmpty() &&
        ime->replacementStart() == -1 && ime->replacementLength() == 1)
      return unfoldPrevious();
  }
  return false;
}
