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

#include "emotecatalog.h"

namespace {
QString shortcode(const QTextCharFormat& format) {
  return format.isImageFormat()
             ? format.stringProperty(QTextFormat::ImageAltText)
             : QString();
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
  const auto refs = catalog.references(raw);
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
      // Twemoji already sets the ascent of a mixed line. Qt Quick's middle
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

bool EmoteEditor::copySelection(bool cut) {
  if (!document_ || !editor_) return false;
  const int from = editor_->property("selectionStart").toInt();
  const int to = editor_->property("selectionEnd").toInt();
  if (from >= to) return false;
  auto text = expandedText(from, to);
  text.remove(QChar(0x200B));  // QML's local caret-height anchor.
  QGuiApplication::clipboard()->setText(text);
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
