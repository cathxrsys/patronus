#include "emotetext.h"

#include <QAbstractTextDocumentLayout>
#include <QPainter>
#include <QTextBlock>
#include <QTextCursor>

EmoteText::EmoteText(QQuickItem* parent) : QQuickPaintedItem(parent) {
  connect(&frames_, &InlineEmoteFrames::frameChanged, this,
          &QQuickItem::update);
  document_.setDocumentMargin(0);
  document_.setUndoRedoEnabled(false);
  connect(this, &EmoteText::contentChanged, this, &EmoteText::rebuild);
  connect(this, &EmoteText::playingChanged, this, &EmoteText::updatePlayback);
  connect(this, &EmoteText::colorChanged, this, &QQuickItem::update);
  connect(this, &QQuickItem::widthChanged, this, &EmoteText::resizeDocument);
}

void EmoteText::rebuild() {
  QFont font(QStringLiteral("Roboto"));
  font.setPixelSize(pixelSize_);
  document_.setDefaultFont(font);
  frames_.setDocument(&document_);
  elided_ = false;
  document_.setHtml(content_.value("html").toString());
  resizeDocument();
  updatePlayback();
}

void EmoteText::resizeDocument() {
  if (elided_) {
    document_.setHtml(content_.value("html").toString());
    elided_ = false;
  }
  document_.setTextWidth(qMax(1., width()));
  const auto firstBlock = document_.begin();
  const auto wraps = [this, &firstBlock] {
    document_.documentLayout()->blockBoundingRect(firstBlock);
    return firstBlock.layout()->lineCount() > 1 || firstBlock.next().isValid();
  };
  auto images = content_.value("images").toMap();
  if (singleLine_ && width() > 0 && wraps()) {
    const auto line = firstBlock.layout()->lineAt(0);
    QTextCursor cursor(&document_);
    cursor.setPosition(line.textLength());
    cursor.movePosition(QTextCursor::End, QTextCursor::KeepAnchor);
    cursor.insertText(QString(QChar(0x2026)), QTextCharFormat());
    cursor.movePosition(QTextCursor::PreviousCharacter);
    while (cursor.position() && wraps()) cursor.deletePreviousChar();
    elided_ = true;

    // A clipped preview only needs decoders for the images still on screen.
    QVariantMap shown;
    for (auto block = document_.begin(); block.isValid();
         block = block.next()) {
      for (auto it = block.begin(); !it.atEnd(); ++it) {
        const auto format = it.fragment().charFormat();
        if (!format.isImageFormat()) continue;
        const auto source = format.toImageFormat().name();
        shown.insert(source, images.value(source));
      }
    }
    images = shown;
  }
  frames_.setImages(images);
  setImplicitHeight(qCeil(document_.size().height()));
  update();
}

void EmoteText::updatePlayback() { frames_.setPlaying(playing_); }

void EmoteText::paint(QPainter* painter) {
  painter->setRenderHint(QPainter::SmoothPixmapTransform);
  QAbstractTextDocumentLayout::PaintContext context;
  context.palette.setColor(QPalette::Text, color_);
  document_.documentLayout()->draw(painter, context);
}
