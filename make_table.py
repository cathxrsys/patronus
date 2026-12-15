#!/usr/bin/env python3
"""Render table_en.jpg and table_ru.jpg from COMPARISON.md using the OLED theme.

Requires PyQt6 with Qt Quick and SVG support. Run ./make_table.py to render both
languages or pass --lang en or --lang ru for a single image.
"""

import argparse
import os
from pathlib import Path

from PyQt6.QtCore import QEventLoop, QTimer, QUrl
from PyQt6.QtGui import QFontDatabase, QGuiApplication
from PyQt6.QtQml import QQmlComponent
from PyQt6.QtQuick import QQuickView

ROOT = Path(__file__).resolve().parent
CLIENT = ROOT / "client"

ICONS = ("lock", "navigation/chats", "profile")


def comparison(lang):
    markdown = (ROOT / "COMPARISON.md").read_text(encoding="utf-8")
    language = 0 if lang == "en" else 1
    groups = []
    names = []
    for icon, section in zip(ICONS, markdown.split("\n## ")[1:], strict=True):
        heading, body = section.split("\n", 1)
        title = heading.split(" · ")[language]
        table = [[cell.strip() for cell in line.strip("|").split("|")]
                 for line in body.splitlines() if line.startswith("|")]
        if not names:
            names = table[0][2:]
            if not names or names[0] != "Patronus":
                raise ValueError("The first comparison column must be Patronus")
        if table[0][2:] != names or len(table) < 3:
            raise ValueError(f"Inconsistent columns or missing rows in {title}")
        rows = []
        for cells in table[2:]:
            label = cells[language].replace("<br>", "\n")
            marks = cells[2:]
            if len(marks) != len(names) or not set(marks) <= {"✅", "❌", "❗"}:
                raise ValueError(f"Invalid ratings for {label}")
            rows.append(dict(label=label, marks=marks))
        groups.append(dict(title=title, icon=icon, rows=rows))
    return dict(names=[n.replace(" / ", " /\n") for n in names], groups=groups,
                legend=["Есть", "Нет", "Частично или зависит от условий"] if lang == "ru" else
                       ["Yes", "No", "Partial or conditional"])


QML = """
import QtQuick
import QtQuick.Controls.impl

Rectangle {
    id: page
    required property var dataModel
    required property string family
    property int paintedPanels: 0
    ThemeHighContrast { id: theme }
    // Same composite and 1% white lift as Main.qml's messageBubbleFill / Rim.
    readonly property color fillColor: Qt.tint(theme.background, theme.aroundZeroAccent)
    readonly property color rim: Qt.tint(fillColor, Qt.rgba(1, 1, 1, 0.01))
    readonly property int first: 312
    readonly property int cell: 106
    readonly property int pad: 18
    width: 2 * pad + first + cell * dataModel.names.length + 8
    height: panels.y + panels.height + pad
    color: theme.background

    component Label: Text {
        font.family: page.family
        font.pixelSize: 16
        font.weight: Font.Normal
        color: theme.text
        verticalAlignment: Text.AlignVCenter
        renderType: Text.NativeRendering
        textFormat: Text.PlainText
    }
    component Mark: Item {
        required property string rating
        width: 24
        height: 24
        IconImage {
            anchors.centerIn: parent
            visible: rating !== "❗"
            source: rating === "✅" ? "resources/checked.svg" : "resources/cancel.svg"
            sourceSize: Qt.size(width * 3, height * 3)
            width: rating === "✅" ? 25 : 19
            height: width
            color: rating === "✅" ? "#42db80" : theme.redAccent
        }
        Label {
            visible: rating === "❗"
            anchors.centerIn: parent
            text: "!"
            font.pixelSize: 21
            font.weight: Font.Bold
            color: theme.yellowAccent
        }
    }

    Row {
        x: page.pad + 6
        height: 82
        spacing: 12
        IconImage {
            anchors.verticalCenter: parent.verticalCenter
            source: "resources/logo.svg"
            sourceSize: Qt.size(108, 120)
            width: 36; height: 40
            color: theme.text
        }
        Label { height: parent.height; text: "Patronus"; font.pixelSize: 30; font.weight: Font.DemiBold }
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: page.pad + 8
        height: 82
        spacing: 18
        Repeater {
            model: dataModel.legend
            Row {
                height: 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Mark { rating: ["✅", "❌", "❗"][index] }
                Label { height: 24; text: modelData; font.pixelSize: 15; opacity: 0.84 }
            }
        }
    }

    Column {
        id: panels
        x: page.pad; y: 82
        spacing: 14
        Repeater {
            model: dataModel.groups
            Rectangle {
                id: panel
                required property var modelData
                width: page.width - 2 * page.pad
                height: features.y + features.height + 10
                radius: 14
                color: page.fillColor
                PanelBorder {
                    edgeColor: page.rim
                    property bool ready: false
                    onPainted: if (!ready) {
                        ready = true
                        page.paintedPanels++
                    }
                }
                Rectangle {
                    x: page.first + 2; y: 6
                    width: page.cell - 4; height: parent.height - 12
                    radius: 11
                    color: theme.minimumAccent
                    opacity: 0.42
                }
                IconImage {
                    x: 18; y: 17; width: 22; height: 22
                    sourceSize: Qt.size(66, 66)
                    source: "resources/" + panel.modelData.icon + ".svg"
                    color: theme.text
                }
                Label {
                    x: 49; height: 56; width: page.first - x - 6
                    text: panel.modelData.title
                    font.pixelSize: 19; minimumPixelSize: 15
                    fontSizeMode: Text.HorizontalFit
                    font.weight: Font.DemiBold
                }
                Row {
                    x: page.first
                    Repeater {
                        model: dataModel.names
                        Label {
                            width: page.cell; height: 56
                            text: modelData
                            font.weight: Font.DemiBold
                            color: index === 0 ? "#8cc9c9" : theme.text
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
                Column {
                    id: features
                    y: 56
                    Repeater {
                        model: panel.modelData.rows
                        Item {
                            id: feature
                            required property var modelData
                            required property int index
                            width: panel.width
                            height: Math.max(34, name.implicitHeight + 10)
                            Rectangle {
                                x: 18; width: parent.width - 36; height: 1
                                color: feature.index === 0 ? theme.minimumAccent : theme.aroundZeroAccent
                            }
                            Label {
                                id: name
                                x: 20; width: page.first - 28
                                anchors.verticalCenter: parent.verticalCenter
                                text: feature.modelData.label
                                wrapMode: Text.WordWrap
                                opacity: 0.9
                            }
                            Row {
                                x: page.first
                                anchors.verticalCenter: parent.verticalCenter
                                Repeater {
                                    model: feature.modelData.marks
                                    Mark {
                                        required property string modelData
                                        width: page.cell
                                        rating: modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
"""


def render(lang, family):
    model = comparison(lang)
    view = QQuickView()
    component = QQmlComponent(view.engine())
    url = QUrl.fromLocalFile(str(CLIENT / "Comparison.qml"))
    component.setData(QML.encode("utf-8"), url)
    root = component.createWithInitialProperties({
        "dataModel": model, "family": family,
    })
    if root is None:
        raise RuntimeError(component.errorString())
    view.setContent(url, component, root)

    # Wait for the actual Canvas strokes, including the tapered corners.
    loop = QEventLoop()
    timeout = QTimer()
    timeout.setSingleShot(True)
    timeout.timeout.connect(loop.quit)

    def check_panels():
        if root.property("paintedPanels") == len(model["groups"]):
            QTimer.singleShot(0, loop.quit)

    root.paintedPanelsChanged.connect(check_panels)
    view.show()
    timeout.start(5000)
    loop.exec()
    if root.property("paintedPanels") != len(model["groups"]):
        raise RuntimeError("Panel borders did not finish painting")
    image = view.grabWindow()
    target = ROOT / f"table_{lang}.jpg"
    if not image.save(str(target), "JPEG", 97):
        raise RuntimeError(f"Cannot save {target}")
    print(f"{target} ({image.width()} x {image.height()})")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lang", choices=["en", "ru"], help="Render only this language")
    args = parser.parse_args()
    os.environ.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", QT_SCALE_FACTOR="3")
    app = QGuiApplication([])
    app.setQuitOnLastWindowClosed(False)
    font = QFontDatabase.addApplicationFont(str(CLIENT / "resources/fonts/geologica.ttf"))
    if font < 0:
        raise RuntimeError("Cannot load Geologica")
    family = QFontDatabase.applicationFontFamilies(font)[0]
    for lang in [args.lang] if args.lang else ["en", "ru"]:
        render(lang, family)


if __name__ == "__main__":
    main()
