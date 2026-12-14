import QtQuick
import QtTest
import "../MessageDisplay.js" as MessageDisplay

TestCase {
    name: "MessageDisplay"

    function label(when, today, locale = "ru") {
        return MessageDisplay.chatDate(when.getTime() / 1000, today, Qt.locale(locale), "Вчера")
    }

    function test_localCalendar() {
        const today = new Date(2026, 0, 1, 0, 1)
        compare(MessageDisplay.chatDate(0, today, Qt.locale("ru"), "Вчера"), "")
        compare(label(today, today), "00:01")
        compare(label(new Date(2025, 11, 31, 23, 59), today), "Вчера")
        compare(label(new Date(2025, 11, 30, 23, 59), today), "Вт")
        compare(label(new Date(2025, 11, 24), today), "24.12")
    }

    function test_weekBoundary() {
        const monday = new Date(2026, 2, 9, 12, 0)
        compare(label(new Date(2026, 2, 4), monday), "Ср")
        compare(label(new Date(2026, 2, 4), monday, "en"), "Wed")
        compare(label(new Date(2026, 2, 3, 0, 0), monday), "Вт")
        compare(label(new Date(2026, 2, 2, 23, 59), monday), "02.03")
        compare(label(new Date(2025, 2, 2), monday), "02.03")
    }

    function test_midnight() {
        const when = new Date(2026, 1, 28, 17, 5)
        compare(label(when, when), "17:05")
        compare(label(when, new Date(2026, 2, 1)), "Вчера")
        compare(label(when, new Date(2026, 2, 2)), "Сб")
    }

    function test_statusIcons() {
        compare(MessageDisplay.statusIcon(false, false, false), "resources/sending.svg")
        compare(MessageDisplay.statusIcon(true, false, false), "resources/internet.svg")
        compare(MessageDisplay.statusIcon(true, true, false), "resources/checked.svg")
        compare(MessageDisplay.statusIcon(true, true, true), "resources/double_checked.svg")
        compare(MessageDisplay.statusIcon(true, false, true), "resources/double_checked.svg")
    }
}
