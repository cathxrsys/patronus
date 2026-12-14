#include "highlighter.h"

#include "palette.h"
#include "tokenizer.h"

SyntaxHighlighter::SyntaxHighlighter(QObject* parent)
    : QSyntaxHighlighter(parent) {
  connect(this, &SyntaxHighlighter::sourceChanged, this,
          &SyntaxHighlighter::updateDocument);
  connect(this, &SyntaxHighlighter::languageChanged, this,
          &SyntaxHighlighter::updateDocument);
  connect(this, &SyntaxHighlighter::contrastChanged, this, [this] {
    if (document()) rehighlight();
  });
}

void SyntaxHighlighter::updateDocument() {
  const auto* previous = rules_;
  rules_ = syntax::lookup(language_);
  if (bool(previous) != supported()) emit supportedChanged();
  auto* target = source_ && rules_ ? source_->textDocument() : nullptr;
  if (target != document())
    setDocument(target);
  else if (target && previous != rules_)
    rehighlight();
}

void SyntaxHighlighter::highlightBlock(const QString& text) {
  // CodeBlock replaces the document text when folding. Only the displayed
  // portion counts towards the work limit.
  constexpr int maxCodeSize = 64 * 1024;
  constexpr int maxLineSize = 4096;
  // QTextDocument counts its final paragraph separator.
  if (!rules_ || document()->characterCount() - 1 > maxCodeSize ||
      text.size() > maxLineSize) {
    setCurrentBlockState(0);
    return;
  }
  const auto line = syntax::tokenize(*rules_, text, previousBlockState());
  for (const auto& span : line.spans)
    setFormat(span.start, span.length, syntax::color(span.kind, contrast_));
  setCurrentBlockState(line.state);
}
