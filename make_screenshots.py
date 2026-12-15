#!/usr/bin/env python3
"""Capture Patronus on Linux. Run ./make_screenshots.py --help for options.

Requires the client/build-debug CMake build (see BUILD.md), its Qt development
kit, pkg-config, a C++ compiler, dbus-run-session, kwin_wayland, curl, ffmpeg, ffprobe and espeak-ng.
The small Qt testability driver is built in
a temporary directory and loaded only by the screenshot client.
"""

from contextlib import contextmanager
from dataclasses import dataclass
import argparse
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
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "client/build-debug"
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
#include <QGuiApplication>
#include <QQuickWindow>
#include <QQuickItem>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQmlEngine>
#include <QPainter>
#include <QTimer>

constexpr int statusBarHeight = 26;
constexpr int gestureBarHeight = 20;

static void capture(QQuickWindow *window, const QString &name, bool mobile) {
    QImage image = window->grabWindow();
    if (image.isNull()) qFatal("Cannot capture window");
    if (mobile) {
        const qreal scale = image.width() / qreal(window->width());
        const int top = qRound(statusBarHeight * scale), bottom = qRound(gestureBarHeight * scale);
        QImage framed(image.width(), top + image.height() + bottom, QImage::Format_RGB32);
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
        image = framed;
    }
    if (!image.save(qEnvironmentVariable("CAPTURE_DIR") + "/" + name + ".png"))
        qFatal("Could not save screenshot");
}

extern "C" Q_DECL_EXPORT void qt_testability_init() {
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
            if (qEnvironmentVariableIsSet("CAPTURE_REQUIRE_CONNECTION") &&
                !eval("connections.isAuthenticated(contactsModel.getServer(1))").toBool()) return;
            auto lock = main->findChild<QQuickItem *>("headerLock");
            if (!lock || !lock->isVisible()) qFatal("Missing chat list lock button");
            // Leave room for the archive between the photo and the voice note.
            if (!mobile) main->resize(1024, 736);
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
                "if (item) messagesList.contentY = item.y - (mobilePreviewEnabled ? 12 : 4)");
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


def make_voice(folder):
    wav = folder / "note.wav"
    opus = folder / "note.opus"
    subprocess.run(["espeak-ng", "-v", "en", "-s", "155", "-w", wav,
                    "I'll bring the photographs. See you at the library tonight."], check=True)
    ffmpeg = ["ffmpeg", "-loglevel", "error", "-nostdin"]
    subprocess.run([*ffmpeg, "-i", wav, "-ac", "1", "-ar", "48000", "-c:a", "libopus",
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
        text(INCOMING, "I'll take a look on the train"),
        document(INCOMING, schedule, "text/plain", pinned=True),
        text(INCOMING, "We have half an hour for questions."),
        text(READ, "Do you have the photo credits?"),
        document(INCOMING, credits, "text/csv", own_reaction="🙏"),
        text(INCOMING, "Links go to the library catalog."),
        text(READ, "I'll put the credits on the last slide.", peer_reaction=":noted:"),
        text(INCOMING, "Can I see the slideshow?"),
        text(READ, "Sure, here it is."),
        DemoMessage(READ, "Video", 3, attachment(video, "video", "video/mp4", 6000), peer_reaction="🔥"),
        DemoMessage(INCOMING, album_caption, 5, album, own_reaction="❤️", peer_reaction="👏", pinned=True),
        text(INCOMING, "Here's the photo for tonight."),
        DemoMessage(INCOMING, "Photo", 3, attachment(photos[0], "image", "image/jpeg"),
                    own_reaction="❤️", peer_reaction="❤️", pinned=True),
        document(READ, archive, "application/zip"),
        DemoMessage(READ, "Voice message", 4, make_voice(folder), peer_reaction=":nodders:"),
        text(INCOMING, "Thanks for bringing the photos! :peepolove:"),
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


def seed(profile, *, oled=False, chat_bg=None, lg_border=None):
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
        if oled:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('themeKey', 'highContrast')")
        if chat_bg is not None:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('chatWallpaper', ?)",
                       (json.dumps({"strength": chat_bg}),))
        if lg_border is not None:
            db.execute("INSERT OR REPLACE INTO textsettings (name, value) VALUES ('liquidGlass', ?)",
                       (json.dumps({"borderOpacity": lg_border}),))
        server, = db.execute("SELECT value FROM textsettings WHERE name='serverAddress'").fetchone()
        for index, (nick, preset, days_ago, clock, messages) in enumerate(chats):
            key = hashlib.sha256(f"demo-{index}".encode()).hexdigest()
            day = today - dt.timedelta(days=days_ago)
            stamp = int(dt.datetime.combine(day, dt.time.fromisoformat(clock)).timestamp())
            seen = dt.datetime.fromtimestamp(stamp, dt.timezone.utc).isoformat()
            picture = ROOT / "avatars-test" / f"{index + 1}.jpg"
            db.execute("INSERT INTO contacts(serverAddress,pubKey,firstName,nameStyle,avatar,lastOnline,pinRank) "
                       "VALUES(?,?,?,?,?,?,?)",
                       (server, key, nick, presets[preset], picture.read_bytes(), seen, PIN_RANKS.get(nick, 0)))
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
        usage="%(prog)s [-h] [--oled] [--chat-bg-N] [--lg-border-N]",
        allow_abbrev=False,
        description="Сделать скриншоты Patronus.",
        epilog="--chat-bg-N задаёт непрозрачность обоев чата, а --lg-border-N управляет "
               "обводкой панелей Liquid Glass. N — целое число от 0 до 100. "
               "Например, --oled --chat-bg-10 --lg-border-40.")
    parser.add_argument("--oled", action="store_true", help="Тема OLED. По умолчанию обои скрыты.")
    args, extra = parser.parse_known_args(argv)
    values = {}
    for option in extra:
        match = re.fullmatch(r"--(chat-bg|lg-border)-([0-9]{1,3})", option)
        if not match or int(match[2]) > 100:
            parser.error(f"Недопустимый параметр {option}. Ожидается --chat-bg-N или --lg-border-N, N от 0 до 100.")
        if match[1] in values:
            parser.error(f"Параметр --{match[1]}-N указан дважды")
        values[match[1]] = int(match[2])
    args.chat_bg = values.get("chat-bg", 0 if args.oled else None)
    args.lg_border = values.get("lg-border")
    return args


def main():
    args = parse_args()
    if not (BUILD / "CMakeCache.txt").exists():
        raise SystemExit("Сначала соберите debug-клиент по инструкции в BUILD.md.")
    subprocess.run(["cmake", "--build", BUILD, "--target", "patronus", "--parallel", "4"],
                   check=True)
    cache = {}
    for line in (BUILD / "CMakeCache.txt").read_text().splitlines():
        if "=" in line and not line.startswith(("#", "//")):
            key, value = line.split("=", 1)
            cache[key.split(":")[0]] = value
    with tempfile.TemporaryDirectory(prefix="patronus-screens-") as tmp:
        work = Path(tmp)
        qtlib = Path(cache["Qt6_DIR"]).parents[1]
        env = dict(os.environ, PKG_CONFIG_PATH=str(qtlib / "pkgconfig"))
        flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "Qt6Quick"],
                                        env=env, text=True)
        source = work / "driver.cpp"
        source.write_text(DRIVER)
        subprocess.run([cache["CMAKE_CXX_COMPILER"], "-std=c++17", "-shared", "-fPIC",
                        source, "-o", work / "libqttestability.so", *shlex.split(flags)], check=True)
        profile = work / "PatronusData"
        profile.mkdir()
        env.update(APPIMAGE=str(work / "patronus"), HOME=tmp, CAPTURE_DIR=tmp, CAPTURE_CALLER=CALLER,
                   XDG_CONFIG_HOME=str(work / "config"), XDG_DATA_HOME=str(work / "data"),
                   XDG_CACHE_HOME=str(work / "cache"),
                   QT_SCALE_FACTOR="2", PULSE_SERVER="unix:/dev/null")
        env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(work / "unused-bus")
        env.pop("CAPTURE_INIT", None)

        def run(*args, init=False):
            with (work / "client.log").open("w+") as log:
                try:
                    subprocess.run([BUILD / "patronus", "-testability", *args], cwd=work,
                                   env={**env, **({"CAPTURE_INIT": "1"} if init else {})},
                                   stdout=log, stderr=log, timeout=45, check=True)
                except (subprocess.SubprocessError, OSError) as exc:
                    log.seek(0)
                    raise SystemExit(f"Клиент не завершил съёмку: {exc}\n{log.read()[-5000:]}")

        with hidden_display(work, env):
            # KWin needs the system Qt. Only the client uses the build kit and driver.
            env["LD_LIBRARY_PATH"] = os.pathsep.join([tmp, str(qtlib), env.get("LD_LIBRARY_PATH", "")])
            run("--mobile_preview", init=True)
            anchors = seed(profile, **vars(args))
            for name, message_id in anchors.items():
                env[f"CAPTURE_{name.upper()}_ID"] = str(message_id)
            run()
            run("--mobile_preview")
        output = ROOT / "screenshots"
        names = ("desktop-chat", "desktop-chat-media", "desktop-chat-files", "desktop-chat-formatting",
                 "desktop-call", "mobile-chats", "mobile-chat", "mobile-chat-media", "mobile-chat-files",
                 "mobile-call")
        for name in names:
            if not (work / f"{name}.png").is_file():
                raise SystemExit(f"Отсутствует снимок {name}")
        output.mkdir(exist_ok=True)
        for name in names:
            shutil.copyfile(work / f"{name}.png", output / f"{name}.png")
            print(output / f"{name}.png")


if __name__ == "__main__":
    main()
