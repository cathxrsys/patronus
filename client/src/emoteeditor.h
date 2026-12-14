#pragma once

#include <QPointer>
#include <QQuickItem>
#include <QQuickTextDocument>
#include <QTextBlock>
#include <QTextCursor>

#include "inlineemoteframes.h"

class EmoteEditor : public QObject {
  Q_OBJECT
  Q_PROPERTY(
      QQuickItem* editor READ editor WRITE setEditor NOTIFY editorChanged)
  Q_PROPERTY(int pixelSize MEMBER pixels_ NOTIFY metricsChanged)
  Q_PROPERTY(bool playing MEMBER playing_ NOTIFY playingChanged)
  Q_PROPERTY(QString plainText READ plainText NOTIFY plainTextChanged)
 public:
  explicit EmoteEditor(QObject* parent = nullptr);
  QQuickItem* editor() const { return editor_; }
  void setEditor(QQuickItem* editor);
  QString plainText() const;
  Q_INVOKABLE QString expandedText(int from, int to) const;
  Q_INVOKABLE QVariantList emojiRangeAt(qreal x, qreal y) const;
  Q_INVOKABLE bool monoAt(qreal x, qreal y) const;
  Q_INVOKABLE QVariantList copyMonoAt(qreal x, qreal y) const;
  Q_INVOKABLE bool inCode(int position) const;
  Q_INVOKABLE bool toggleFormat(int style);
  Q_INVOKABLE QVariantList formats(int leading, int length) const;
  Q_INVOKABLE bool copySelection(bool cut);
  Q_INVOKABLE void pickerBackspace();
  Q_INVOKABLE void refresh();

 signals:
  void editorChanged();
  void metricsChanged();
  void playingChanged();
  void plainTextChanged();

 protected:
  bool eventFilter(QObject* object, QEvent* event) override;

 private:
  void scheduleRefresh();
  bool unfoldPrevious();
  QPointer<QQuickItem> editor_;
  QPointer<QTextDocument> document_;
  QHash<QString, QList<QTextBlock>> blocks_;
  InlineEmoteFrames frames_{this};
  quint64 nextOccurrence_ = 0;
  int pixels_ = 14;
  bool pending_ = false;
  bool formatting_ = false;
  bool playing_ = true;
};
