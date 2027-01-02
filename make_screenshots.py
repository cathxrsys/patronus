#!/usr/bin/env python3
"""Capture Patronus on Linux or macOS into docs/assets/screenshots.

Requires a Debug CMake build, its Qt development kit, a C++ compiler, curl,
ffmpeg and ffprobe. Linux uses client/build-debug, pkg-config, dbus-run-session,
kwin_wayland and espeak-ng. macOS uses client/build, Qt Gui private headers and say.
The Qt testability driver is built in a temporary directory and loaded only
by the screenshot client.
The demo simulates a connected server in the chat UI. Set
CAPTURE_REQUIRE_CONNECTION=1 to wait for a real authenticated session instead.
"""

from contextlib import contextmanager
from dataclasses import dataclass
import argparse
import base64
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import sqlite3
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parent
MACOS = sys.platform == "darwin"
BUILD = ROOT / "client" / ("build" if MACOS else "build-debug")
OUTPUT = ROOT / "docs" / "assets" / "screenshots"
# Message columns: isOwn, isSended, isReceived, isReaded.
INCOMING = (0, 1, 1, 1)
UNREAD = (0, 1, 1, 0)
SENDING = (1, 0, 0, 0)
SENT = (1, 1, 0, 0)
DELIVERED = (1, 1, 1, 0)
READ = (1, 1, 1, 1)

PIN_RANKS = {"stfu": 2, "gaearon": 1}
CALLER = "qwecloud"

# Style bits from client/src/textformat.h.
BOLD = 1
ITALIC = 2
MONO = 16

ZERO_MEMORY_CODE = r"""```C++
void CoreCrypto::secure_memory_zero(std::string& buf) {
  // Zero memory without compiler optimization
  volatile char* p = const_cast<volatile char*>(buf.data());
  for (size_t i = 0; i < buf.size(); ++i) p[i] = '\0';
  buf.clear();
}
```"""


# Qt loads this driver via its -testability command line option. Drive the
# real QML page and grab its rendered window, independent of focus or occlusion.
DRIVER = r"""
#include <cstdlib>
#include <QDateTime>
#include <QEvent>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QQuickItem>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQmlEngine>
#include <QPainter>
#include <QPainterPath>
#include <QTimer>
#ifdef Q_OS_MACOS
#import <AppKit/AppKit.h>
#include <qpa/qwindowsysteminterface.h>
#endif

constexpr int statusBarHeight = 26;
constexpr int gestureBarHeight = 20;

// Keep the window silhouette independent of the README background.
static void roundCorners(QImage &image, qreal radius) {
    if (!image.hasAlphaChannel())
        image = image.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    const QRectF bounds(QPointF(), image.deviceIndependentSize());
    QPainterPath outside;
    outside.addRect(bounds);
    outside.addRoundedRect(bounds, radius, radius);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setCompositionMode(QPainter::CompositionMode_Clear);
    painter.fillPath(outside, Qt::black);
}

#ifdef Q_OS_MACOS
// Keep native Metal rendering and Retina scaling without showing the
// temporary profile, splash or simulated calls over the user's desktop.
class HideCaptureWindows : public QObject {
public:
    using QObject::QObject;
    bool eventFilter(QObject *obj, QEvent *event) override {
        if (event->type() == QEvent::Show) {
            if (auto window = qobject_cast<QWindow *>(obj)) {
                window->setOpacity(0);
                // Simulate the key-window event after show so AppKit paints
                // active controls without taking keyboard focus from the user.
                if (window->flags().testFlag(Qt::ExpandedClientAreaHint)) {
                    QTimer::singleShot(0, window, [window] {
                        NSView *view = reinterpret_cast<NSView *>(window->winId());
                        [view.window becomeKeyWindow];
                    });
                }
            }
        }
        return false;
    }
};

// grabWindow() only sees the Qt scene. AppKit draws the three standard
// buttons above it in a separate view, even with an expanded client area.
static void captureMacFrame(QQuickWindow *window, QImage &image) {
    NSView *view = reinterpret_cast<NSView *>(window->winId());
    NSWindow *native = view.window;
    // Older SDKs don't expose the window's effective corner radius.
    qreal radius = 10;
    if (@available(macOS 26, *)) radius = 16;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27, *)) {
        const auto corners = native.contentView.superview.effectiveCornerRadii;
        if (corners) radius = corners.topLeft;
    }
#endif
    roundCorners(image, radius);
    QPainter painter(&image);
    for (auto type : {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton}) {
        NSButton *button = [native standardWindowButton:type];
        NSRect rect = [button convertRect:button.bounds toView:view];
        NSBitmapImageRep *bitmap = [button bitmapImageRepForCachingDisplayInRect:button.bounds];
        if (!bitmap) qFatal("Missing macOS window button");
        [button cacheDisplayInRect:button.bounds toBitmapImageRep:bitmap];
        NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        auto icon = QImage::fromData(static_cast<const uchar *>(png.bytes), png.length, "PNG");
        if (icon.isNull()) qFatal("Cannot capture macOS window button");
        const qreal y = view.isFlipped ? NSMinY(rect) : NSHeight(view.bounds) - NSMaxY(rect);
        painter.drawImage(QRectF(NSMinX(rect), y, NSWidth(rect), NSHeight(rect)), icon);
    }
}
#endif

// Only the temporary screenshot process sees this state. Update the visible
// delegates just before each frame, since the list can recycle them on scroll.
static void showDemoConnection(QQuickWindow *window) {
    QQmlExpression current(qmlContext(window), window, "currentMainPage()");
    auto page = current.evaluate().value<QObject *>();
    if (!page) qFatal("Missing demo chat page");
    QQmlExpression status(qmlContext(page), page, R"JS(
        connectionStatusPanel.serverAuthed = true
        serverStatus.text = qsTranslate("Main", "Connected")
        homeServerPhase = 4
        homeServerConnected = true
        for (let i = 0; i < chats.count; ++i) {
            const row = chats.itemAtIndex(i)
            if (row) row.serverConnected = true
        }
        if (chats.currentIndex >= 0) {
            onlineStatusIndicator.currentServerConnected = true
            lastOnlineText.currentServerConnected = true
            lastOnlineText.currentLastOnlineText = contactsModel.getLastOnlineDescription(chats.currentIndex)
        }
    )JS");
    status.evaluate();
    if (status.hasError()) qFatal("%s", qPrintable(status.error().toString()));
}

static void capture(QQuickWindow *window, const QString &name, bool mobile) {
    if (!qEnvironmentVariableIsSet("CAPTURE_REQUIRE_CONNECTION") && name.contains("-chat"))
        showDemoConnection(window);
    QImage image = window->grabWindow();
    if (image.isNull()) qFatal("Cannot capture window");
#ifdef Q_OS_MACOS
    if (!mobile) captureMacFrame(window, image);
#endif
    if (mobile) {
        const qreal scale = image.width() / qreal(window->width());
        const int top = qRound(statusBarHeight * scale), bottom = qRound(gestureBarHeight * scale);
        QImage framed(image.width(), top + image.height() + bottom, QImage::Format_ARGB32_Premultiplied);
        const QColor barColor(window->property("currentThemeKey").toString() == "highContrast"
                              ? "#000000" : "#0a0f14");
        framed.fill(barColor);
        QPainter p(&framed);
        image.setDevicePixelRatio(1);
        p.drawImage(0, top, image);
        p.scale(scale, scale);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(Qt::white);
        QFont font("sans-serif");
        font.setPixelSize(13);
        font.setWeight(QFont::DemiBold);
        p.setFont(font);
        p.drawText(14, 18, "09:41");
        int w = window->width();
        p.setBrush(Qt::white);
        p.setPen(Qt::NoPen);
        for (int i = 0; i < 4; ++i)
            p.drawRoundedRect(w-61+i*4, 17-(3+i*2), 3, 3+i*2, 1, 1);
        p.drawPie(QRectF(w-48, 8, 18, 18), 48*16, 84*16);
        p.setPen(QPen(Qt::white, 1));
        p.setBrush(Qt::NoBrush);
        p.drawRoundedRect(w-29, 9, 15, 8, 2, 2);
        p.fillRect(w-27, 11, 10, 4, Qt::white);
        p.fillRect(w-13, 11, 1, 4, Qt::white);
        p.setPen(Qt::NoPen);
        p.setBrush(Qt::white);
        p.drawRoundedRect(QRectF((w-92)/2., window->height()+statusBarHeight+(gestureBarHeight-4)/2., 92, 4), 2, 2);
        p.end();
        roundCorners(framed, 24 * scale);
        image = framed;
    }
    if (!image.save(qEnvironmentVariable("CAPTURE_DIR") + "/" + name + ".png"))
        qFatal("Could not save screenshot");
}

// Keep the incoming view and its contact. Supply only the state that would
// normally arrive from the media session, without connecting or using devices.
static void showActiveCall(QObject *call, QQmlContext *ctx) {
    QObject *view = call;
    if (auto window = qobject_cast<QQuickWindow *>(call)) {
        view = nullptr;
        for (auto item : window->contentItem()->childItems()) {
            if (item->metaObject()->indexOfProperty("callController") >= 0) {
                view = item;
                break;
            }
        }
    }
    if (!view) qFatal("Missing call view");
    QQmlComponent demo(ctx->engine());
    demo.setData(R"QML(
        import QtQuick
        QtObject {
            property bool speakerMuted: false
            property bool microphoneMuted: false
            property int relayLatencyMs: 74
            property real remoteVoiceLevel: 0.35
            property QtObject video: QtObject {
                property bool available: true
                property bool enabled: false
                property bool cameraActive: false
                property bool localVisible: false
                property bool remoteVisible: false
                signal failed(string message)
                function attach(local, remote) {}
            }
        }
    )QML", QUrl());
    auto controller = demo.create(ctx);
    if (!controller) qFatal("%s", qPrintable(demo.errorString()));
    controller->setParent(view);
    if (!view->setProperty("callController", QVariant::fromValue(controller))
        || !view->setProperty("status", "active") || !view->property("talking").toBool())
        qFatal("Could not activate demo call");
    view->setProperty("descriptionCallVisible", true);
    view->setProperty("mainCallInfo", "1 9 2 4  6 7 3 5");
    view->setProperty("acceptedAt", QDateTime::currentMSecsSinceEpoch() - 83000);
    view->setProperty("elapsedSeconds", 83);
}

extern "C" Q_DECL_EXPORT void qt_testability_init() {
#ifdef Q_OS_MACOS
    qApp->installEventFilter(new HideCaptureWindows(qApp));
#endif
    auto timer = new QTimer(qApp);
    timer->setInterval(800);
    QObject::connect(timer, &QTimer::timeout, [timer, stage = -1,
            call = static_cast<QObject *>(nullptr)]() mutable {
        QQuickWindow *main = nullptr;
        for (auto window : QGuiApplication::allWindows()) {
            auto quick = qobject_cast<QQuickWindow *>(window);
            if (quick && quick->isVisible() && quick->metaObject()->indexOfMethod("currentMainPage()") >= 0)
                main = quick;
        }
        if (!main) return;
#ifdef Q_OS_MACOS
        // A hidden macOS app suspends round video previews. Activate only
        // the demo's Qt scene, without bringing its windows to the front.
        if (qGuiApp->applicationState() != Qt::ApplicationActive)
            QWindowSystemInterface::handleApplicationStateChanged(Qt::ApplicationActive);
#endif
        const bool mobile = QCoreApplication::arguments().contains("--mobile_preview");
        auto ctx = qmlContext(main);
        auto eval = [&](const QString &code) {
            QQmlExpression expr(ctx, main, code);
            auto value = expr.evaluate();
            if (expr.hasError()) qFatal("%s", qPrintable(expr.error().toString()));
            return value;
        };
        if (qEnvironmentVariableIsSet("CAPTURE_INIT")) {
            if (!eval("Account.create(CoreCrypto.generate_mnemonicphrase())").toBool())
                qFatal("Failed to create temporary screenshot identity");
            std::_Exit(EXIT_SUCCESS);
        }
        if (mobile != eval("mobilePreviewEnabled").toBool())
            qFatal("Mobile preview requires a Debug build");
        if (stage == -1) {
            // Seed with SQLite first. Desktop protects the temporary profile,
            // then mobile preview reopens it with the same demo password.
            eval("var password = 'screenshot-demo'; "
                 "if (AppSession.locked) AppSession.unlock(password); "
                 "else AppSession.changePassword('', password)");
            ++stage;
            return;
        }
        if (stage == 0) {
            if (eval("AppSession.busy").toBool()) return;
            if (!eval("AppSession.protectedProfile && !AppSession.locked").toBool())
                qFatal("Could not open protected screenshot profile");
        }
        if (mobile && stage == 0) {
            // Reserve the simulated system bars inside the phone's nominal screen.
            const int appHeight = main->property("mobilePreviewSize").toSize().height()
                                  - statusBarHeight - gestureBarHeight;
            if (main->height() != appHeight) {
                main->setMinimumHeight(appHeight);
                main->setMaximumHeight(appHeight);
                main->setHeight(appHeight);
                return; // let the list, its glass backdrop and the compositor resize
            }
        }
        if (stage == 0) {
            // Saved Messages is first. Open the demo conversation directly below it.
            if (!eval("!!currentMainPage() && contactsModel.isSaved(0) && contactsModel.getFirstName(1).length > 0").toBool()) return;
            const auto contacts = eval("contactsModel.getContacts()").toMap();
            for (const auto &contact : contacts) {
                if (!contact.toMap().value("sessionVerified").toBool())
                    qFatal("Unverified screenshot contact");
            }
            if (qEnvironmentVariableIsSet("CAPTURE_REQUIRE_CONNECTION")) {
                if (!eval("connections.isAuthenticated(contactsModel.getServer(1))").toBool()) return;
            } else {
                eval("contactsModel.setContactOnline(contactsModel.getServer(1), "
                     "contactsModel.getPubKeyFingerprint(1), true, 0, 0)");
            }
            auto lock = main->findChild<QQuickItem *>("headerLock");
            if (!lock || !lock->isVisible()) qFatal("Missing chat list lock button");
            // Leave room for the full video note, archive and voice message.
            if (!mobile) main->resize(1024, 752);
            if (mobile) capture(main, "mobile-chats", true);
            eval("currentMainPage().openChat(1, contactsModel.getServer(1), contactsModel.getPubKeyFingerprint(1), 0)");
        } else if (stage == 1) {
            if (!eval("messageModel.rowCount() > 0").toBool()) return;
            // The pin panel and media can change the list height after opening.
            auto page = eval("currentMainPage()").value<QObject *>();
            QQmlExpression align(qmlContext(page), page,
                "if (messagesList.atYEnd) true; else { mainChatContainer.performScrollToBottom(); false; }");
            const auto aligned = align.evaluate();
            if (align.hasError()) qFatal("%s", qPrintable(align.error().toString()));
            if (!aligned.toBool()) return;
            capture(main, mobile ? "mobile-chat" : "desktop-chat", mobile);
            if (!mobile) main->setHeight(720);
        } else if (stage == 3) {
            capture(main, mobile ? "mobile-chat-media" : "desktop-chat-media", mobile);
            if (!mobile) main->setHeight(752);
        } else if (stage == 5) {
            capture(main, mobile ? "mobile-chat-files" : "desktop-chat-files", mobile);
            if (!mobile) main->setHeight(730);
        }
        const int callStage = mobile ? 5 : 7; // Only desktop scrolls to the code sample.
        if (stage >= 1 && stage < callStage) {
            auto page = eval("currentMainPage()").value<QObject *>();
            // Repeat after the delegates have settled at their natural heights.
            const char *anchors[] = {"CAPTURE_VIDEO_ID", "CAPTURE_FILE_ID", "CAPTURE_FORMATTING_ID"};
            const auto anchor = qEnvironmentVariable(anchors[(stage - 1) / 2]);
            QQmlExpression scroll(qmlContext(page), page,
                "mainChatContainer.stopFollowingBottom(); messagesList.forceLayout(); "
                "var idx = messageModel.indexOfMessageId(" + anchor + "); "
                "if (idx < 0) throw new Error('Screenshot message missing'); "
                // Show the first pinned message in the section being captured.
                "var pin = pinPanel.pins.findIndex(p => messageModel.indexOfMessageId(p.mid) >= idx); "
                "if (pin < 0) throw new Error('Screenshot pin missing'); "
                "pinPanel.current = pin; "
                "messagesList.positionViewAtIndex(idx, ListView.Beginning); "
                "var item = messagesList.itemAtIndex(idx); "
                "if (item) messagesList.contentY = item.y - (mobilePreviewEnabled ? 8 : 4)");
            scroll.evaluate();
            if (scroll.hasError()) qFatal("%s", qPrintable(scroll.error().toString()));
        } else if (stage == callStage) {
            if (!mobile) capture(main, "desktop-chat-formatting", false);
            const auto callerName = qEnvironmentVariable("CAPTURE_CALLER");
            QVariantMap caller;
            const auto contacts = eval("contactsModel.getContacts()").toMap();
            for (const auto &contact : contacts) {
                const auto data = contact.toMap();
                if (data.value("firstName").toString() == callerName) {
                    caller = data;
                    break;
                }
            }
            if (caller.isEmpty()) qFatal("Missing demo caller: %s", qPrintable(callerName));
            // The desktop binary's CallManager always opens a desktop window,
            // including in mobile preview. Mount the Android component exactly
            // where CallManager mounts it on a phone.
            const QString file = mobile ? "MobileCallView.qml" : "CallWindow.qml";
            QQmlComponent component(ctx->engine(), QUrl("qrc:/qt/qml/client/" + file));
            QVariantMap props{
                {"type", "incoming"}, {"status", "request"},
                {"mainTitleText", QCoreApplication::translate("CallManager", "Incoming Call")},
                {"mainCallInfo", QCoreApplication::translate("CallManager", "Incoming Call")},
                {"descriptionCallVisible", false},
                {"firstName", caller.value("firstName")},
                {"contactServer", caller.value("server")},
                {"contactPubKey", caller.value("pubkeyFingerprint")},
                {"avatarSource", caller.value("avatarSource")}
            };
            if (!mobile) props.insert("themeSource", QVariant::fromValue(main));
            call = component.createWithInitialProperties(props, ctx);
            if (!call) qFatal("%s", qPrintable(component.errorString()));
            if (mobile) {
                auto item = qobject_cast<QQuickItem *>(call);
                item->setParent(main->contentItem());
                item->setParentItem(main->contentItem());
            } else {
                qobject_cast<QQuickWindow *>(call)->show();
            }
        } else if (stage == callStage + 1) {
            capture(mobile ? main : qobject_cast<QQuickWindow *>(call),
                    mobile ? "mobile-call" : "desktop-call", mobile);
            showActiveCall(call, ctx);
        } else if (stage == callStage + 2) {
            capture(mobile ? main : qobject_cast<QQuickWindow *>(call),
                    mobile ? "mobile-call-active" : "desktop-call-active", mobile);
            timer->stop();
            std::_Exit(EXIT_SUCCESS);
        }
        ++stage;
    });
    timer->start();
}
"""


def cached_image(cache, name, url):
    cache.mkdir(exist_ok=True)
    path = cache / name
    if path.is_file():
        return path
    try:
        data = subprocess.check_output(["curl", "-fsSL", "--retry", "2", "--max-time", "20", url])
        if not data.startswith((b"\xff\xd8\xff", b"\x89PNG\r\n\x1a\n")):
            raise ValueError("expected a JPEG or PNG")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        raise SystemExit(f"Не удалось загрузить изображение {url}: {exc}") from exc
    with tempfile.NamedTemporaryFile(dir=cache, delete=False) as tmp:
        tmp.write(data)
    Path(tmp.name).replace(path)
    return path


def attachment(path, media_type, mime_type, duration=0):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    return {"file_id": digest, "file_name": path.name, "local_path": str(path),
            "file_size": path.stat().st_size, "file_sha256": digest,
            "media_type": media_type, "mime_type": mime_type, "duration_ms": duration}


@dataclass(frozen=True)
class DemoMessage:
    status: tuple
    body: str
    kind: int
    content: dict | list | None
    own_reaction: str = ""
    peer_reaction: str = ""
    pinned: bool = False


def text(status, *parts, **options):
    """Combine plain strings and (string, style) pairs into a text message."""
    body = []
    spans = []
    offset = 0
    for part in parts:
        fragment, style = (part, 0) if isinstance(part, str) else part
        body.append(fragment)
        # QString offsets and lengths count UTF-16 code units.
        length = len(fragment.encode("utf-16-le")) // 2
        if style:
            spans.append((offset, length, style))
        offset += length
    return DemoMessage(status, "".join(body), 0, spans or None, **options)


def document(status, path, mime_type, **options):
    return DemoMessage(status, path.name, 3, attachment(path, "file", mime_type), **options)


def video_note(status, folder, name, seconds, **options):
    video = folder / f"{name}.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-nostdin", "-f", "image2pipe",
                    "-c:v", "webp", "-framerate", f"1/{seconds}", "-i", "pipe:0",
                    "-vf", "fps=24", "-c:v", "libx264", "-pix_fmt", "yuv420p", video],
                   input=base64.b64decode(NOTE_PHOTOS[name]), check=True)
    return DemoMessage(status, "Video", 3, attachment(video, "video_note", "video/mp4", seconds * 1000),
                       **options)


def make_voice(folder):
    speech = folder / ("note.aiff" if MACOS else "note.wav")
    opus = folder / "note.opus"
    voice_command = (["say", "-v", "Samantha", "-r", "155", "-o"] if MACOS else
                     ["espeak-ng", "-v", "en", "-s", "155", "-w"])
    subprocess.run([*voice_command, speech,
                    "I'll bring the photographs. See you at the library tonight."], check=True)
    ffmpeg = ["ffmpeg", "-loglevel", "error", "-nostdin"]
    subprocess.run([*ffmpeg, "-i", speech, "-ac", "1", "-ar", "48000", "-c:a", "libopus",
                    "-application", "voip", "-frame_duration", "20", opus], check=True)
    # Patronus stores a length before each 20 ms Opus packet (voicecliputils.cpp).
    sizes = subprocess.check_output(["ffprobe", "-v", "error", "-show_packets",
                                     "-show_entries", "packet=size", "-of", "json", opus])
    packets = json.loads(sizes)["packets"]
    payload = subprocess.check_output([*ffmpeg, "-i", opus, "-map", "0:a", "-c", "copy",
                                       "-f", "data", "-"])
    duration = 20 * len(packets)
    voice = folder / "library-note.corevoice"
    with voice.open("wb") as out:
        out.write(struct.pack(">8sBII", b"ARCVOIC1", 1, duration, len(packets)))
        offset = 0
        for packet in packets:
            size = int(packet["size"])
            out.write(struct.pack(">I", size))
            out.write(payload[offset:offset + size])
            offset += size
        if offset != len(payload):
            raise ValueError("Incomplete voice clip")
    return attachment(voice, "audio", "application/x-core-voice-opus", duration)


def demo_chats(folder):
    # Library of Congress, March on Washington, August 1963. The catalog URLs
    # are https://www.loc.gov/resource/ppmsca.<number>/ for these originals.
    sources = [("37229", "marchers"), ("37245", "placards"), ("03130", "reflecting-pool")]
    photos = []
    for number, name in sources:
        url = f"https://tile.loc.gov/storage-services/service/pnp/ppmsca/{number[:3]}00/{number}r.jpg"
        photos.append(cached_image(BUILD / "screenshot-media", name + ".jpg", url))
    # Use local documents so the client renders real sizes and file-type icons.
    schedule = folder / "Talk schedule.txt"
    schedule.write_text("Human rights at the library\n\n"
                        "18:30  Doors open and question cards available\n"
                        "19:00  Welcome and introduction\n"
                        "19:10  Photographs from the March on Washington\n"
                        "19:30  Panel discussion\n"
                        "20:00  Questions from the audience\n", encoding="utf-8")
    credits = folder / "Photo credits.csv"
    credits.write_text("Photo,Collection,Source\n" + "".join(
        f"{name}.jpg,Library of Congress,https://www.loc.gov/resource/ppmsca.{number}/\n"
        for number, name in sources), encoding="utf-8")
    archive = folder / "March photos.zip"
    with zipfile.ZipFile(archive, "w") as bundle:
        for path in [*photos, credits]:
            bundle.write(path, path.name)

    # Make an actual six-second MP4 slideshow from the archive photographs.
    for index, photo in enumerate(photos):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-nostdin", "-i", photo, "-vf",
                        "scale=640:360:force_original_aspect_ratio=increase,crop=640:360,setsar=1",
                        "-frames:v", "1", folder / f"frame-{index}.png"], check=True)
    video = folder / "march-on-washington.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-nostdin", "-framerate", "1/2",
                    "-i", folder / "frame-%d.png", "-vf", "fps=24",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", video], check=True)
    album_caption = "March on Washington, 1963"
    album = {"caption": album_caption,
             "items": [attachment(p, "image", "image/jpeg") for p in photos[1:]]}
    # MessageModel::MESSAGE_TYPE: FILE=3, AUDIO=4, ALBUM=5.
    conversation = [
        text(INCOMING, "Coming to the human rights talk tonight?"),
        text(READ, ":nodders: Yeah! Are they taking questions?"),
        text(INCOMING, "They are. You can leave one on a card."),
        text(READ, "Do I have to put my name on it?"),
        text(INCOMING, "Nope. Some people can't speak freely at work."),
        text(READ, "Glad I asked. I'll bring a pen. :noted:"),
        text(INCOMING, "did you push the ", ("password fix", BOLD), "? still seeing ", ("clear()", MONO), " here",
             pinned=True),
        text(READ, "I ", ("thought", ITALIC), " I did. this is what I've got locally"),
        text(READ, ZERO_MEMORY_CODE, peer_reaction="👍"),
        text(READ, "ah, forgot to push :oopsie:"),
        text(READ, "try now"),
        text(INCOMING, "yep, got it", own_reaction="❤️"),
        text(INCOMING, "I'll take a look on the train", own_reaction="🙏"),
        document(INCOMING, schedule, "text/plain", pinned=True),
        document(INCOMING, credits, "text/csv"),
        video_note(READ, folder, "lilacs", 7, peer_reaction="❤️"),
        text(READ, "Lilacs by the library!"),
        text(READ, "I'll put the photo credits on the last slide.", peer_reaction=":noted:"),
        text(INCOMING, "Can I see the slideshow?"),
        text(READ, "Sure, here it is."),
        DemoMessage(READ, "Video", 3, attachment(video, "video", "video/mp4", 6000), peer_reaction="🔥"),
        DemoMessage(INCOMING, album_caption, 5, album, own_reaction="❤️", peer_reaction="👏", pinned=True),
        text(INCOMING, "Here's the photo for tonight."),
        DemoMessage(INCOMING, "Photo", 3, attachment(photos[0], "image", "image/jpeg"),
                    own_reaction="❤️", peer_reaction="❤️", pinned=True),
        video_note(INCOMING, folder, "sunset", 12),
        document(READ, archive, "application/zip"),
        DemoMessage(READ, "Voice message", 4, make_voice(folder), peer_reaction=":nodders:"),
        text(INCOMING, "Thanks for the photos! :peepolove:"),
    ]

    # Avatar order, not display order. Pinning keeps the week-old chat visible.
    # Use a file for SENDING so reconnecting cannot retry an unsent text.
    return [
        ("stfu", "Angel", 0, "09:40", conversation),
        ("sindresorhus", "Fire Smooth", 0, "09:38", [
            document(SENDING, archive, "application/zip")]),
        ("yyx990803", "Shadow", 0, "09:12", [
            text(UNREAD, "I checked the room."),
            text(UNREAD, "The projector works!"),
            text(UNREAD, "Can we get captions for the panel?")]),
        ("mitsuhiko", "Ancient", 1, "18:23", [
            text(SENT, "I'll bring the guide to digital privacy.")]),
        ("tj", "Nebula", 2, "14:35", [
            text(UNREAD, "Found a photo from the first Pride march here.")]),
        (CALLER, "Chill", 6, "11:08", [
            text(DELIVERED, "The wheelchair ramp is by the main door.")]),
        ("gaearon", "Dead", 7, "17:51", [
            text(READ, "The press freedom exhibit opens Friday.")]),
        ("addyosmani", "Aurora", 9, "16:04", [
            text(READ, "I've got the flyers in three languages.")]),
        ("ThePrimeagen", "Glitch", 14, "12:27", [
            text(INCOMING, "I can help set up the projector.")]),
    ]


def demo_session():
    # Synthetic local data only. The contact model requires both a session
    # with a display checkpoint and a verification record for that session.
    uid = os.urandom(16)
    session = {field: list(os.urandom(32)) for field in (
        "root_key", "dh_local_priv", "dh_local_pub", "dh_remote",
        "chain_key_send", "chain_key_receive", "display_checkpoint_v1")}
    session.update(uid=list(uid), seq_num_send=0, seq_num_recv=0, dh_ratchet_step=0,
                   is_initiator=True, error_code=0)
    return json.dumps(session), uid


def seed(profile, *, oled=False, chat_bg=None, lg_border=None, lg_tint=None, lg_highlight=0):
    chats = demo_chats(profile)
    # The simulated phone clock always shows 09:41, even on early morning runs.
    today = dt.date.today()
    anchors = {}
    catalog = (ROOT / "client/NameStylePresets.js").read_text()
    presets = dict(re.findall(r'name:\s*"([^"]+)"\s*,\s*css:\s*"([^"]+)"', catalog))
    with sqlite3.connect(profile / "main.db") as db:
        db.execute("INSERT OR REPLACE INTO intsettings(name,value) VALUES('savedChatPinRank',?)",
                   (max(PIN_RANKS.values()) + 1,))
        db.execute("INSERT OR REPLACE INTO blobsettings(name,value) VALUES('avatar',?)",
                   ((ROOT / "avatars-test/10.jpg").read_bytes(),))
        db.execute("INSERT OR REPLACE INTO boolsettings(name,value) VALUES('callSoundsEnabled',0)")
        db.execute("INSERT OR REPLACE INTO boolsettings(name,value) VALUES('autoCheckUpdates',0)")
        if oled:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('themeKey', 'highContrast')")
        if chat_bg is not None:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('chatWallpaper', ?)",
                       (json.dumps({"strength": chat_bg}),))
        glass = {"borderOpacity": lg_border, "tint": lg_tint, "highlightBrightness": lg_highlight}
        glass = {key: value for key, value in glass.items() if value is not None}
        if glass:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('liquidGlass', ?)",
                       (json.dumps(glass),))
        server, = db.execute("SELECT value FROM textsettings WHERE name='serverAddress'").fetchone()
        for index, (nick, preset, days_ago, clock, messages) in enumerate(chats):
            key = hashlib.sha256(f"demo-{index}".encode()).hexdigest()
            day = today - dt.timedelta(days=days_ago)
            stamp = int(dt.datetime.combine(day, dt.time.fromisoformat(clock)).timestamp())
            seen = dt.datetime.fromtimestamp(stamp, dt.timezone.utc).isoformat()
            picture = ROOT / "avatars-test" / f"{index + 1}.jpg"
            db.execute("INSERT INTO contacts(serverAddress,pubKey,firstName,nameStyle,avatar,lastOnline,pinRank,"
                       "doubleratchet,verifiedSessionUid) VALUES(?,?,?,?,?,?,?,?,?)",
                       (server, key, nick, presets[preset], picture.read_bytes(), seen,
                        PIN_RANKS.get(nick, 0), *demo_session()))
            for i, message in enumerate(messages):
                sent = stamp - (len(messages) - 1 - i) * 60
                db.execute("INSERT INTO messages(id,serverAddress,fromPubKey,type,text,t,content,"
                           "isOwn,isSended,isReceived,isReaded,ownReaction,peerReaction,pinned) "
                           "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                           (sent, server, key, message.kind, message.body, sent,
                            json.dumps(message.content).encode() if message.content else None,
                            *message.status, message.own_reaction, message.peer_reaction, message.pinned))
                if index == 0 and message.content:
                    anchor = "formatting" if message.kind == 0 else message.content.get("media_type")
                    if anchor in ("video", "file", "formatting"):
                        anchors.setdefault(anchor, sent)
    return anchors


@contextmanager
def hidden_display(work, env):
    if MACOS:
        env.update(QT_QPA_PLATFORM="cocoa", QT_MAC_DISABLE_FOREGROUND_APPLICATION_TRANSFORM="1")
        yield
        return
    runtime = work / "runtime"
    runtime.mkdir(mode=0o700)
    env.update(XDG_RUNTIME_DIR=str(runtime), WAYLAND_DISPLAY="patronus-capture",
               QT_QPA_PLATFORM="wayland")
    env.pop("DISPLAY", None)
    env.pop("WAYLAND_SOCKET", None)
    env.pop("SESSION_MANAGER", None)
    with (work / "display.log").open("w+") as log:
        command = ["dbus-run-session", "--", "kwin_wayland", "--virtual", "--no-lockscreen",
                   "--no-global-shortcuts", "--no-kactivities", "--width", "2560",
                   "--height", "1800", "--socket", env["WAYLAND_DISPLAY"]]
        proc = subprocess.Popen(command, env=env, stdout=log, stderr=log, start_new_session=True)
        try:
            deadline = time.monotonic() + 15
            while not (runtime / env["WAYLAND_DISPLAY"]).is_socket():
                if proc.poll() is not None or time.monotonic() >= deadline:
                    log.seek(0)
                    raise SystemExit("Не запустился виртуальный дисплей.\n" + log.read()[-2500:])
                time.sleep(0.1)
            yield
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
                proc.wait(timeout=10)


def parse_args(argv=None):
    parser = argparse.ArgumentParser(
        usage="%(prog)s [-h] [--oled] [--chat-bg-N] [--lg-border-N] [--lg-tint-N] [--lg-highlight-N]",
        allow_abbrev=False,
        description="Сделать скриншоты чатов, входящего звонка и разговора в Patronus.",
        epilog="Нужны CMake, Qt, компилятор C++, curl, ffmpeg и ffprobe. "
               "На macOS используются client/build, Qt GuiPrivate и say, на Linux — client/build-debug, "
               "pkg-config, dbus-run-session, kwin_wayland и espeak-ng. "
               "Снимки сохраняются в docs/assets/screenshots/. "
               "--chat-bg-N задаёт непрозрачность обоев чата, --lg-border-N — обводку панелей, "
               "--lg-tint-N — тонировку стекла (0–100), --lg-highlight-N — яркость блика "
               "(0–200, по умолчанию 0). "
               "Например, --oled --chat-bg-10 --lg-border-40 --lg-tint-60 --lg-highlight-0.")
    parser.add_argument("--oled", action="store_true", help="Тема OLED. По умолчанию обои скрыты.")
    args, extra = parser.parse_known_args(argv)
    values = {}
    for option in extra:
        match = re.fullmatch(r"--(chat-bg|lg-border|lg-tint|lg-highlight)-([0-9]{1,3})", option)
        if not match:
            parser.error(f"Недопустимый параметр {option}. См. --help.")
        limit = 200 if match[1] == "lg-highlight" else 100
        if int(match[2]) > limit:
            parser.error(f"Для --{match[1]}-N укажите целое число от 0 до {limit}.")
        if match[1] in values:
            parser.error(f"Параметр --{match[1]}-N указан дважды")
        values[match[1]] = int(match[2])
    args.chat_bg = values.get("chat-bg", 0 if args.oled else None)
    args.lg_border = values.get("lg-border")
    args.lg_tint = values.get("lg-tint")
    args.lg_highlight = values.get("lg-highlight", 0)
    return args


def build_driver(work, cache, qtlib):
    source = work / ("driver.mm" if MACOS else "driver.cpp")
    source.write_text(DRIVER)
    if MACOS:
        # Use the same Qt frameworks and compiler as the application, including
        # Qt kits that ship CMake targets but no pkg-config files.
        (work / "CMakeLists.txt").write_text("""\
cmake_minimum_required(VERSION 3.19)
project(screenshot_driver LANGUAGES CXX OBJCXX)
find_package(Qt6 REQUIRED COMPONENTS Quick)
if(NOT TARGET Qt6::GuiPrivate)
    find_package(Qt6GuiPrivate REQUIRED)
endif()
add_library(qttestability SHARED driver.mm)
set_target_properties(qttestability PROPERTIES OBJCXX_STANDARD 17)
target_link_libraries(qttestability PRIVATE Qt6::Quick Qt6::GuiPrivate "-framework AppKit")
""")
        subprocess.run(["cmake", "-S", work, "-B", work / "driver",
                        "-DQt6_DIR=" + cache["Qt6_DIR"],
                        "-DCMAKE_CXX_COMPILER=" + cache["CMAKE_CXX_COMPILER"]], check=True)
        subprocess.run(["cmake", "--build", work / "driver"], check=True)
    else:
        flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "Qt6Quick"],
                                        env=dict(os.environ, PKG_CONFIG_PATH=str(qtlib / "pkgconfig")),
                                        text=True)
        subprocess.run([cache["CMAKE_CXX_COMPILER"], "-std=c++17", "-shared", "-fPIC",
                        source, "-o", work / "libqttestability.so", *shlex.split(flags)], check=True)


def main():
    args = parse_args()
    if not (BUILD / "CMakeCache.txt").exists():
        raise SystemExit(f"Сначала соберите клиент в режиме Debug в {BUILD}.")
    subprocess.run(["cmake", "--build", BUILD, "--target", "patronus", "--parallel", "4"],
                   check=True)
    cache = {}
    for line in (BUILD / "CMakeCache.txt").read_text().splitlines():
        if "=" in line and not line.startswith(("#", "//")):
            key, value = line.split("=", 1)
            cache[key.split(":")[0]] = value
    if MACOS and (cache.get("BUILD_MACOS_PKG") != "OFF" or cache.get("CMAKE_BUILD_TYPE") != "Debug"):
        raise SystemExit("Для съёмки нужна сборка Debug с BUILD_MACOS_PKG=OFF и временным профилем.")
    client = BUILD / ("patronus.app/Contents/MacOS/patronus" if MACOS else "patronus")
    # Patronus opens SQLite with NOFOLLOW. macOS usually aliases /var to /private/var.
    with tempfile.TemporaryDirectory(prefix="patronus-screens-", dir=Path(tempfile.gettempdir()).resolve()) as tmp:
        work = Path(tmp)
        qtlib = Path(cache["Qt6_DIR"]).parents[1]
        build_driver(work, cache, qtlib)
        env = os.environ.copy()
        profile = work / "PatronusData"
        profile.mkdir()
        env.update(APPIMAGE=str(work / "patronus"), HOME=tmp, CAPTURE_DIR=tmp, CAPTURE_CALLER=CALLER,
                   XDG_CONFIG_HOME=str(work / "config"), XDG_DATA_HOME=str(work / "data"),
                   XDG_CACHE_HOME=str(work / "cache"),
                   QT_SCALE_FACTOR="1" if MACOS else "2", PULSE_SERVER="unix:/dev/null")
        env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(work / "unused-bus")
        env.pop("CAPTURE_INIT", None)

        def run(*args, init=False):
            with (work / "client.log").open("w+") as log:
                try:
                    subprocess.run([client, "-testability", *args], cwd=work,
                                   env={**env, **({"CAPTURE_INIT": "1"} if init else {})},
                                   stdout=log, stderr=log, timeout=45, check=True)
                    if init and not (profile / "main.db").is_file():
                        log.seek(0)
                        raise SystemExit("Клиент не создал временный профиль.\n" + log.read()[-2500:])
                except (subprocess.SubprocessError, OSError) as exc:
                    log.seek(0)
                    raise SystemExit(f"Клиент не завершил съёмку: {exc}\n{log.read()[-5000:]}")

        with hidden_display(work, env):
            # KWin needs the system Qt. Only the client uses the build kit and driver.
            if MACOS:
                env["DYLD_LIBRARY_PATH"] = str(work / "driver")
            else:
                env["LD_LIBRARY_PATH"] = os.pathsep.join([tmp, str(qtlib), env.get("LD_LIBRARY_PATH", "")])
            run("--mobile_preview", init=True)
            anchors = seed(profile, **vars(args))
            for name, message_id in anchors.items():
                env[f"CAPTURE_{name.upper()}_ID"] = str(message_id)
            run()
            run("--mobile_preview")
        names = ("desktop-chat", "desktop-chat-media", "desktop-chat-files", "desktop-chat-formatting",
                 "desktop-call", "desktop-call-active", "mobile-chats", "mobile-chat",
                 "mobile-chat-media", "mobile-chat-files", "mobile-call", "mobile-call-active")
        for name in names:
            if not (work / f"{name}.png").is_file():
                raise SystemExit(f"Отсутствует снимок {name}")
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for name in names:
            shutil.copyfile(work / f"{name}.png", OUTPUT / f"{name}.png")
            print(OUTPUT / f"{name}.png")


# Square WebP stills for the video notes, embedded so the demo needs no extra assets.
NOTE_PHOTOS = {
    "lilacs": b"""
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
SNyAAA==
""",
    "sunset": b"""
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
""",
}


if __name__ == "__main__":
    main()
