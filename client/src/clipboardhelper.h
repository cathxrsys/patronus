#pragma once

#include <QClipboard>
#include <QGuiApplication>
#include <QImage>
#include <QObject>
#include <QtQml>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/qcoreapplication_platform.h>
#endif

class ClipboardHelper : public QObject {
  Q_OBJECT
 public:
  explicit ClipboardHelper(QObject* parent = nullptr) : QObject(parent) {}

  Q_INVOKABLE void setText(const QString& text) { copyText(text); }

  static void copyText(const QString& text) {
#ifdef Q_OS_ANDROID
    // Android's clipboard service may block on the first write. Do not call
    // QClipboard from a worker thread: the platform implementation owns it.
    const QJniObject activity = QNativeInterface::QAndroidApplication::context();
    if (activity.isValid() && activity.callMethod<jboolean>(
            "copyTextAsync", "(Ljava/lang/String;)Z",
            QJniObject::fromString(text).object<jstring>()))
      return;
#endif
    QGuiApplication::clipboard()->setText(text, QClipboard::Clipboard);
  }

  Q_INVOKABLE QString getText() const {
    return QGuiApplication::clipboard()->text(QClipboard::Clipboard);
  }

  // Loads an image file and puts it on the clipboard. Used as the desktop
  // fallback for "Share QR" where there is no system share sheet.
  Q_INVOKABLE bool setImageFromFile(const QString& path) {
    QImage image(path);
    if (image.isNull()) {
      return false;
    }
    QGuiApplication::clipboard()->setImage(image, QClipboard::Clipboard);
    return true;
  }
};
