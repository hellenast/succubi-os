pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// What was said before, to either assistant: the conversations on the
// left, the picked one on the right.
RowLayout {
    id: root

    property string file
    // Those with all of the words searched for, in what anyone said.
    readonly property var found: {
        const words = search.text.toLowerCase().split(/\s+/).filter(w => w);
        return SuccubiVoice.conversations.filter(c => {
            const all = c.messages.map(m => m.text).join("\n").toLowerCase();
            return words.every(w => all.includes(w));
        });
    }
    readonly property var picked: found.find(c => c.file === file) ?? found[0] ?? null

    signal opened

    spacing: Tokens.spacing.medium

    StyledText {
        Layout.fillWidth: true
        visible: SuccubiVoice.conversations.length === 0
        horizontalAlignment: Text.AlignHCenter
        text: SuccubiVoice.historyLoading ? "Reading..." : "No conversations yet"
        color: Colours.palette.onSurfaceVariant
    }

    ColumnLayout {
        Layout.preferredWidth: 280
        Layout.fillWidth: false
        Layout.fillHeight: true
        visible: SuccubiVoice.conversations.length > 0
        spacing: Tokens.spacing.small

        VoiceField {
            id: search

            objectName: "search"
            Layout.fillWidth: true
            name: "search"
            placeholderText: "Search"
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.found.length === 0
            text: "Nothing found"
            horizontalAlignment: Text.AlignHCenter
            color: Colours.palette.onSurfaceVariant
        }

        StyledListView {
            id: list

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Tokens.spacing.extraSmall
            model: root.found

            delegate: StyledRect {
                id: entry

                required property var modelData
                readonly property bool current: modelData.file === root.picked?.file

                width: list.width
                implicitHeight: words.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.medium
                color: current ? Colours.palette.secondaryContainer : "transparent"

                StateLayer {
                    onClicked: root.file = entry.modelData.file
                }

                ColumnLayout {
                    id: words

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Tokens.padding.medium
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: entry.modelData.messages[0].text.replace(/\s+/g, " ")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font: Tokens.font.body.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: `${SuccubiVoice.title(entry.modelData.assistant)} · ${entry.modelData.messages[entry.modelData.messages.length - 1].at}`
                        elide: Text.ElideRight
                        font: Tokens.font.body.small
                        color: Colours.palette.onSurfaceVariant
                    }
                }
            }
        }

    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: SuccubiVoice.conversations.length > 0
        spacing: Tokens.spacing.small

        IconTextButton {
            objectName: "go-on"
            Layout.alignment: Qt.AlignRight
            visible: root.picked !== null
            disabled: SuccubiVoice.open
            icon: "forum"
            text: `Go on with this one`
            onClicked: {
                SuccubiVoice.goOn(root.picked);
                root.opened();
            }
        }

        StyledListView {
            id: messages

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Tokens.spacing.small
            model: root.picked?.messages ?? []

            delegate: Item {
                id: message

                required property var modelData
                readonly property bool own: modelData.who === "You"
                readonly property bool action: modelData.who === "Action"

                width: messages.width
                implicitHeight: action ? did.implicitHeight : bubble.implicitHeight

                VoiceAction {
                    id: did

                    // "COMMAND (done)", as it's written down.
                    readonly property var parts: message.modelData.text.match(/^(.*) \((\w+)\)$/)

                    visible: message.action
                    width: parent.width
                    what: parts?.[1] ?? message.modelData.text
                    state: parts?.[2] ?? "done"
                }

                StyledRect {
                    id: bubble

                    visible: !message.action
                    anchors.right: message.own ? parent.right : undefined
                    anchors.left: message.own ? undefined : parent.left
                    implicitWidth: Math.min(message.width * 0.85, text.implicitWidth + Tokens.padding.medium * 2)
                    implicitHeight: text.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.medium
                    color: message.own ? Colours.palette.primaryContainer : Colours.tPalette.surfaceContainerHigh

                    StyledText {
                        id: text

                        anchors.verticalCenter: parent.verticalCenter
                        x: Tokens.padding.medium
                        width: Math.min(implicitWidth, message.width * 0.85 - Tokens.padding.medium * 2)
                        text: message.modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font: Tokens.font.body.medium
                        color: message.own ? Colours.palette.onPrimaryContainer : Colours.palette.onSurface
                    }
                }
            }
        }
    }
}
