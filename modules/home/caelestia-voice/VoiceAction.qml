import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// One thing an assistant did on the computer, and how it went.
RowLayout {
    id: root

    property string what
    property string state: "done"
    readonly property bool bad: ["failed", "refused", "stopped"].includes(state)

    spacing: Tokens.spacing.small

    MaterialIcon {
        Layout.alignment: Qt.AlignTop
        text: ({ running: "pending", done: "check", failed: "error", refused: "block", stopped: "stop_circle" })[root.state] ?? "check"
        color: root.bad ? Colours.palette.error : Colours.palette.onSurfaceVariant
        fontStyle: Tokens.font.icon.small
    }

    StyledText {
        Layout.fillWidth: true
        text: root.bad ? `${root.what} (${root.state})` : root.what
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font: Tokens.font.mono.small
        color: Colours.palette.onSurfaceVariant
    }
}
