import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls
import qs.services

// The buttons of a message that's being recorded. `phase` is how far it is,
// and `prefix` goes before the buttons' names: there's one of these for the
// first message and one for what's added while the assistant works.
RowLayout {
    id: root

    required property string phase
    property string prefix: ""

    spacing: Tokens.spacing.small

    IconTextButton {
        objectName: `${root.prefix}pause`
        type: ButtonBase.Tonal
        disabled: root.phase === "starting"
        icon: root.phase === "paused" ? "mic" : "pause"
        text: root.phase === "paused" ? "Resume" : "Pause"
        onClicked: SuccubiVoice.act("pause")
    }

    IconTextButton {
        objectName: `${root.prefix}send`
        disabled: SuccubiVoice.seconds === 0
        icon: "send"
        text: "Send"
        onClicked: SuccubiVoice.act("send")
    }

    IconTextButton {
        objectName: `${root.prefix}discard`
        type: ButtonBase.Tonal
        icon: "delete"
        text: "Discard"
        onClicked: SuccubiVoice.act("discard")
    }
}
