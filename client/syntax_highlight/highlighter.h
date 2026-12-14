#pragma once

#include <QPointer>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>

#include "registry.h"

class SyntaxHighlighter : public QSyntaxHighlighter {
  Q_OBJECT
  Q_PROPERTY(
      QQuickTextDocument* textDocument MEMBER source_ NOTIFY sourceChanged)
  Q_PROPERTY(QString language MEMBER language_ NOTIFY languageChanged)
  Q_PROPERTY(bool supported READ supported NOTIFY supportedChanged)
  Q_PROPERTY(bool highContrast MEMBER contrast_ NOTIFY contrastChanged)

 public:
  explicit SyntaxHighlighter(QObject* parent = nullptr);

  bool supported() const { return rules_ != nullptr; }

 signals:
  void supportedChanged();
  void sourceChanged();
  void languageChanged();
  void contrastChanged();

 protected:
  void highlightBlock(const QString& text) override;

 private:
  void updateDocument();
  QPointer<QQuickTextDocument> source_;
  QString language_;
  bool contrast_ = false;
  const syntax::Language* rules_ = nullptr;
};
