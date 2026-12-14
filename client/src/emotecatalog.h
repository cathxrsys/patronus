#pragma once

#include <QColor>
#include <QHash>
#include <QObject>
#include <QVariantList>
#include <nlohmann/json.hpp>

#include "fonthelper.h"

class EmoteCatalog : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantList items READ items CONSTANT)
  Q_PROPERTY(QString tabIcon READ tabIcon CONSTANT)
 public:
  static EmoteCatalog& instance();
  QVariantList items() const { return items_; }
  QString tabIcon() const { return tabIcon_; }
  Q_INVOKABLE QVariantMap lookup(const QString& code) const;
  static QVariantMap inlineImage(const QVariantMap& item, int pixels);
  Q_INVOKABLE QVariantMap layout(const QString& text, int pixels,
                                 FontHelper* fonts,
                                 const QVariantList& formats = {},
                                 const QColor& linkColor = {}) const;
  Q_INVOKABLE QVariantMap previewLayout(const QString& text, int pixels,
                                        FontHelper* fonts, const QVariantList& formats) const;
  Q_INVOKABLE QVariantMap messageLayout(const QString& text, int pixels,
                                        FontHelper* fonts,
                                        const QVariantList& formats,
                                        const QColor& linkColor,
                                        int codePixels) const;
  Q_INVOKABLE QVariantList references(const QString& text) const;
  QString resolveReferences(const QString& text,
                            const nlohmann::json& refs) const;

 private:
  EmoteCatalog();
  QVariantList items_;
  QHash<QString, QVariantMap> byCode_;
  QHash<QString, QString> codeById_;
  QString tabIcon_;
};
