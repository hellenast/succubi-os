import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// What an assistant waits to be allowed: all of it, to read, and the two
// answers. Nobody's answer within five minutes is a no.
ColumnLayout {
    id: root

    readonly property var request: SuccubiVoice.request

    spacing: Tokens.spacing.small

    // One request can follow another right under the pointer: a click meant
    // for the first mustn't allow the second.
    onRequestChanged: {
        view.contentY = 0;
        settle.restart();
    }

    Timer {
        id: settle

        interval: 700
        running: true
    }

    StyledRect {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: Colours.tPalette.surfaceContainerHighest
        radius: Tokens.rounding.medium

        StyledFlickable {
            id: view

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            clip: true
            flickableDirection: Flickable.VerticalFlick
            contentHeight: detail.implicitHeight

            StyledText {
                id: detail

                objectName: "request-detail"
                width: view.width
                text: root.request?.detail ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                font: Tokens.font.mono.small
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        StyledText {
            objectName: "request-reason"
            Layout.fillWidth: true
            // There's more to read than there's room for.
            text: view.contentHeight > view.height + 1 && !view.atYEnd ? "Scroll down to read all of it" : root.request?.reason ?? ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font: Tokens.font.body.small
            color: Colours.palette.onSurfaceVariant
        }

        IconTextButton {
            objectName: "deny"
            type: ButtonBase.Tonal
            disabled: settle.running
            icon: "block"
            text: "Deny"
            onClicked: SuccubiVoice.answerRequest(root.request.id, false)
        }

        IconTextButton {
            objectName: "allow"
            disabled: settle.running
            icon: "check"
            text: "Allow once"
            onClicked: SuccubiVoice.answerRequest(root.request.id, true)
        }
    }
}
