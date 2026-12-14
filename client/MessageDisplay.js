.pragma library

function chatDate(timestamp, today, locale, yesterdayLabel) {
    if (!timestamp)
        return ""
    const when = new Date(timestamp * 1000)
    if (when.toDateString() === today.toDateString())
        return Qt.formatTime(when, "HH:mm")

    const yesterday = new Date(today.getTime())
    yesterday.setDate(yesterday.getDate() - 1)
    if (when.toDateString() === yesterday.toDateString())
        return yesterdayLabel

    const weekdayCutoff = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 6)
    if (when < weekdayCutoff)
        return Qt.formatDate(when, "dd.MM")

    const day = when.toLocaleDateString(locale, "ddd")
    return day.charAt(0).toUpperCase() + day.slice(1)
}

function statusIcon(sent, delivered, read) {
    if (!sent)
        return "resources/sending.svg"
    if (read)
        return "resources/double_checked.svg"
    return delivered ? "resources/checked.svg" : "resources/internet.svg"
}
