pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// One assistant in the AI tab: its icon, how much of its limits is used,
// and the button to talk to it.
StyledRect {
    id: root

    required property var modelData
    readonly property string name: modelData.name
    readonly property bool mine: SuccubiVoice.open && SuccubiVoice.assistant === name
    readonly property color accent: name === "gemini" ? Colours.palette.tertiary : Colours.palette.primary
    readonly property var limits: SuccubiVoice.usage[name]?.limits ?? []
    readonly property string error: SuccubiVoice.usage[name]?.error ?? ""

    function until(time: var): string {
        if (!time)
            return "";
        const minutes = Math.max(0, Math.round((time * 1000 - clock.now) / 60000));
        if (minutes < 60)
            return `resets in ${minutes}m`;
        if (minutes < 48 * 60)
            return `resets in ${Math.floor(minutes / 60)}h ${minutes % 60}m`;
        return `resets in ${Math.round(minutes / 1440)} days`;
    }

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.large
    implicitHeight: row.implicitHeight + Tokens.padding.large * 2

    Timer {
        id: clock

        property real now: Date.now()

        interval: 30000
        running: true
        repeat: true
        onTriggered: now = Date.now()
    }

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.large

        VoiceIcon {
            icon: root.name === "gemini" ? "auto_awesome" : "emergency"
            accent: root.accent
            speaking: root.mine && SuccubiVoice.phase === "speaking"
            busy: root.mine && SuccubiVoice.phase === "thinking"
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.modelData.title
                    font: Tokens.font.title.medium
                }

                // In a new conversation: Talk goes on with the last one.
                IconButton {
                    objectName: `new-${root.name}`
                    type: ButtonBase.Tonal
                    icon: "add_comment"
                    disabled: SuccubiVoice.open
                    onClicked: SuccubiVoice.talk(root.name, true)
                }

                // Also while it works: the message is added to what it's
                // doing. Not with the other one's open, which it would end.
                IconTextButton {
                    objectName: `talk-${root.name}`
                    icon: "mic"
                    text: "Talk"
                    disabled: !SuccubiVoice.canTalk(root.name)
                    onClicked: SuccubiVoice.talk(root.name, false)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.modelData.models

                    TextButton {
                        required property var modelData
                        readonly property bool current: modelData.model === root.modelData.model

                        objectName: `model-${modelData.name}`
                        type: current ? ButtonBase.Filled : ButtonBase.Tonal
                        verticalPadding: Tokens.padding.extraSmall
                        text: modelData.name[0].toUpperCase() + modelData.name.slice(1)
                        // Not `disabled` for the one in use: it would be
                        // the palest of them.
                        disabled: SuccubiVoice.open && !current
                        onClicked: {
                            if (!current && !SuccubiVoice.open)
                                SuccubiVoice.pickModel(root.name, modelData.name);
                        }
                    }
                }

                // One that's none of those: set for the machine.
                StyledText {
                    Layout.fillWidth: true
                    text: root.modelData.models.some(m => m.model === root.modelData.model) ? "" : root.modelData.model
                    elide: Text.ElideRight
                    font: Tokens.font.body.small
                    color: Colours.palette.onSurfaceVariant
                }
            }

            StyledText {
                objectName: `conversation-${root.name}`
                Layout.fillWidth: true
                // Its elision is no accident: it's a reminder of which one.
                readonly property bool mayBeCut: true
                text: root.modelData.conversation ? `Goes on: ${root.modelData.conversation}` : "A new conversation"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
            }

            Repeater {
                model: root.limits

                ColumnLayout {
                    id: limit

                    required property var modelData

                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true

                        StyledText {
                            text: `${limit.modelData.name}: ${limit.modelData.used}%`
                            font: Tokens.font.body.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            text: root.until(limit.modelData.resets)
                            elide: Text.ElideRight
                            font: Tokens.font.body.small
                            color: Colours.palette.onSurfaceVariant
                        }
                    }

                    StyledProgressBar {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        value: limit.modelData.used / 100
                        fgColour: limit.modelData.used >= 90 ? Colours.palette.error : root.accent
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.limits.length === 0
                text: root.error ? `Usage: ${root.error}` : "Reading the usage..."
                wrapMode: Text.Wrap
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
            }

            Item {
                Layout.fillHeight: true
            }

            VoiceField {
                id: field

                objectName: `type-${root.name}`
                Layout.fillWidth: true
                name: root.name
                placeholderText: `Type to ${root.modelData.title}`
                onAccepted: {
                    // It keeps what's in it when nobody can take it.
                    if (!SuccubiVoice.canType(root.name) || !text.trim())
                        return;
                    SuccubiVoice.say(root.name, text);
                    clear();
                    focus = false;
                }
            }
        }
    }
}
