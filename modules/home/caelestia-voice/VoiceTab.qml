pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.dashboard.voice

// The dashboard's AI tab: talking to Claude and Gemini, how much of their
// limits is used, and what was said before (services/SuccubiVoice.qml).
Item {
    id: root

    property bool showHistory

    readonly property string time: `${Math.floor(SuccubiVoice.seconds / 60)}:${String(SuccubiVoice.seconds % 60).padStart(2, "0")}`
    readonly property string status: {
        const who = SuccubiVoice.title(SuccubiVoice.assistant);
        if (SuccubiVoice.request)
            return SuccubiVoice.request.blocked ? `${who}'s safety check stopped this. Allow it anyway?` : `${who} asks to do this:`;
        switch (SuccubiVoice.phase) {
        case "starting":
            return "Opening the microphone...";
        case "listening":
            return `${who} is listening · ${root.time}`;
        case "paused":
            return `Paused · ${root.time}`;
        case "sending":
            return "Reading your message...";
        case "editing":
            return "Edit your message, then send it";
        case "thinking":
            return `${who} is working on it...`;
        case "speaking":
            return `${who} is talking`;
        case "waiting":
            return `${who} is done and waits for your message`;
        }
        return SuccubiVoice.said || SuccubiVoice.answer ? "Last message" : "Press Talk and speak: your words show up here";
    }

    implicitWidth: 860
    implicitHeight: 520

    Component.onCompleted: {
        if (Date.now() - SuccubiVoice.usageAt > 60000)
            SuccubiVoice.refreshUsage();
        SuccubiVoice.refresh();
    }

    // Only while the tab is there: asking takes a program of each one's.
    // Sooner when one couldn't be read.
    Timer {
        interval: SuccubiVoice.usageAt > 0 ? 300000 : 30000
        running: true
        repeat: true
        onTriggered: SuccubiVoice.refreshUsage()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small

            StyledText {
                Layout.fillWidth: true
                text: root.showHistory ? "Conversations" : "Talk to an AI"
                font: Tokens.font.title.medium
            }

            IconTextButton {
                objectName: "voice"
                visible: !root.showHistory
                type: ButtonBase.Tonal
                icon: SuccubiVoice.voice ? "volume_up" : "volume_off"
                text: SuccubiVoice.voice ? "Voice on" : "Voice off"
                onClicked: SuccubiVoice.setVoice(!SuccubiVoice.voice)
            }

            IconTextButton {
                objectName: "refresh"
                visible: !root.showHistory
                type: ButtonBase.Tonal
                icon: "refresh"
                text: SuccubiVoice.usageLoading ? "Reading usage..." : "Usage"
                disabled: SuccubiVoice.usageLoading
                onClicked: SuccubiVoice.refreshUsage()
            }

            IconTextButton {
                objectName: "history"
                type: ButtonBase.Tonal
                icon: root.showHistory ? "arrow_back" : "history"
                text: root.showHistory ? "Back" : "History"
                onClicked: {
                    root.showHistory = !root.showHistory;
                    if (root.showHistory)
                        SuccubiVoice.refreshHistory();
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: active
            active: root.showHistory
            sourceComponent: VoiceHistory {
                onOpened: root.showHistory = false
            }
        }

        RowLayout {
            Layout.fillWidth: true
            // As tall as the taller card: what's left is the message's.
            Layout.fillHeight: false
            visible: !root.showHistory
            spacing: Tokens.spacing.medium

            Repeater {
                model: SuccubiVoice.assistants

                VoiceCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                }
            }
        }

        StyledRect {
            objectName: "message"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.showHistory
            color: Colours.tPalette.surfaceContainer
            radius: Tokens.rounding.large

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledRect {
                        visible: SuccubiVoice.recording
                        implicitWidth: 10
                        implicitHeight: 10
                        radius: Tokens.rounding.full
                        color: SuccubiVoice.phase === "listening" ? Colours.palette.error : Colours.palette.outline
                    }

                    StyledText {
                        objectName: "status"
                        Layout.fillWidth: true
                        text: root.status
                        elide: Text.ElideRight
                        color: Colours.palette.onSurfaceVariant
                    }

                    IconTextButton {
                        objectName: "again"
                        visible: !SuccubiVoice.open && SuccubiVoice.answer !== ""
                        type: ButtonBase.Tonal
                        icon: "replay"
                        text: "Repeat"
                        onClicked: SuccubiVoice.again(SuccubiVoice.assistant)
                    }

                    VoiceRecording {
                        visible: SuccubiVoice.recording && SuccubiVoice.phase !== "sending"
                        phase: SuccubiVoice.phase
                    }

                    IconTextButton {
                        objectName: "stop"
                        visible: SuccubiVoice.open && !SuccubiVoice.recording && SuccubiVoice.phase !== "waiting"
                        type: ButtonBase.Tonal
                        icon: "stop"
                        text: "Stop"
                        onClicked: SuccubiVoice.act("stop")
                    }
                }

                // A message that's recorded while it works.
                RowLayout {
                    objectName: "beside"
                    Layout.fillWidth: true
                    visible: SuccubiVoice.beside !== ""
                    spacing: Tokens.spacing.small

                    StyledRect {
                        implicitWidth: 10
                        implicitHeight: 10
                        radius: Tokens.rounding.full
                        color: SuccubiVoice.beside === "listening" ? Colours.palette.error : Colours.palette.outline
                    }

                    StyledText {
                        objectName: "beside-status"
                        Layout.fillWidth: true
                        text: ({
                                starting: "Opening the microphone...",
                                listening: `Your next message · ${root.time}`,
                                paused: `Your next message, paused · ${root.time}`,
                                sending: "Reading your message...",
                                editing: "Edit your next message, then send it"
                            })[SuccubiVoice.beside] ?? ""
                        elide: Text.ElideRight
                        color: Colours.palette.onSurfaceVariant
                    }

                    VoiceRecording {
                        visible: SuccubiVoice.beside !== "sending"
                        phase: SuccubiVoice.beside
                        prefix: "beside-"
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: SuccubiVoice.problem !== ""
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "error"
                        color: Colours.palette.error
                    }

                    StyledText {
                        objectName: "problem"
                        Layout.fillWidth: true
                        text: SuccubiVoice.problem
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: Colours.palette.error
                    }

                    IconTextButton {
                        objectName: "unmute"
                        visible: SuccubiVoice.muted
                        icon: "mic"
                        text: "Unmute"
                        onClicked: SuccubiVoice.act("unmute-microphone")
                    }
                }

                VoiceRequest {
                    objectName: "request"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: SuccubiVoice.request !== null
                }

                // In place of the words: a recorded message, to be edited.
                Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    active: SuccubiVoice.editing
                    visible: active && SuccubiVoice.request === null
                    sourceComponent: VoiceEditor {}
                }

                StyledFlickable {
                    id: view

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: SuccubiVoice.request === null && !SuccubiVoice.editing
                    clip: true
                    flickableDirection: Flickable.VerticalFlick
                    contentHeight: words.implicitHeight
                    // The newest words are the ones to see.
                    onContentHeightChanged: toEnd()
                    onHeightChanged: toEnd()

                    function toEnd(): void {
                        contentY = Math.max(0, contentHeight - height);
                    }

                    ColumnLayout {
                        id: words

                        width: view.width
                        spacing: Tokens.spacing.small

                        StyledText {
                            objectName: "said"
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: SuccubiVoice.said
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font: Tokens.font.body.large
                        }

                        Repeater {
                            model: SuccubiVoice.actions

                            VoiceAction {
                                required property var modelData

                                Layout.fillWidth: true
                                what: modelData.what
                                state: modelData.state
                            }
                        }

                        StyledText {
                            objectName: "answer"
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: SuccubiVoice.answer
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font: Tokens.font.body.medium
                            color: Colours.palette.primary
                        }

                        StyledText {
                            objectName: "adding"
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: SuccubiVoice.adding
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font: Tokens.font.body.large
                        }

                        StyledText {
                            objectName: "queued"
                            Layout.fillWidth: true
                            visible: SuccubiVoice.queued !== ""
                            text: `Not read yet: ${SuccubiVoice.queued}`
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font: Tokens.font.body.medium
                            color: Colours.palette.onSurfaceVariant
                        }
                    }
                }
            }
        }
    }
}
