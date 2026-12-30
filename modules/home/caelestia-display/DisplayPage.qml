pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// The settings window's "Display" page: each screen's resolution, refresh
// rate, scale and rotation, and where they stand (the SuccubiDisplay
// service). Changes are made together with Apply, and undone after a few
// seconds unless they're kept: a screen can turn out not to show them.
PageBase {
    id: root

    property string picked: ""
    readonly property var screen: SuccubiDisplay.draft.find(screen => screen.name === picked) ?? SuccubiDisplay.draft[0] ?? null
    readonly property bool several: SuccubiDisplay.draft.length > 1
    readonly property bool ready: !SuccubiDisplay.trying && !SuccubiDisplay.busy

    function change(changes: var): void {
        SuccubiDisplay.change(screen.name, changes);
    }

    title: "Display"

    Component.onCompleted: SuccubiDisplay.reload()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            // The question has to be seen, on a page that may be larger than
            // the window now.
            function onTryingChanged(): void {
                if (SuccubiDisplay.trying)
                    root.flickable.contentY = Math.max(-root.flickable.topMargin, root.flickable.contentHeight + root.flickable.bottomMargin - root.flickable.height);
            }

            target: SuccubiDisplay
        }

        ScreenMap {
            visible: root.several
            current: root.screen?.name ?? ""
            onPicked: name => root.picked = name
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.topMargin: Tokens.spacing.extraSmall
            visible: root.several
            wrapMode: Text.Wrap
            text: "Drag the screens to where they stand on your desk. Click one to change it."
            color: Colours.palette.outline
            font: Tokens.font.label.small
        }

        SectionHeader {
            first: !root.several
            text: root.screen ? (root.screen.title === root.screen.name ? root.screen.name : `${root.screen.title} (${root.screen.name})`) : "Looking for the screens..."
        }

        ChoiceRow {
            first: true
            visible: root.screen !== null
            enabled: root.ready
            label: "Resolution"
            choices: root.screen ? SuccubiDisplay.resolutions(root.screen).map(mode => ({ value: `${mode.width}x${mode.height}`, text: `${mode.width} × ${mode.height}`, icon: "aspect_ratio" })) : []
            current: root.screen ? `${root.screen.width}x${root.screen.height}` : ""
            onChosen: value => {
                const [width, height] = value.split("x").map(Number);
                root.change({ width, height });
            }
        }

        ChoiceRow {
            visible: root.screen !== null
            enabled: root.ready
            label: "Refresh rate"
            choices: root.screen ? SuccubiDisplay.rates(root.screen).map(rate => ({ value: rate, text: `${Number(rate)} Hz`, icon: "speed" })) : []
            current: root.screen?.rate ?? ""
            onChosen: value => root.change({ rate: value })
        }

        ChoiceRow {
            visible: root.screen !== null
            enabled: root.ready
            label: "Scale"
            subtext: "How large everything on it is"
            choices: root.screen ? SuccubiDisplay.scales(root.screen).map(scale => ({ value: scale, text: `${Math.round(scale * 100)}%`, icon: "zoom_in" })) : []
            current: root.screen?.scale ?? 1
            onChosen: value => root.change({ scale: value })
        }

        ChoiceRow {
            last: true
            visible: root.screen !== null
            enabled: root.ready
            label: "Rotation"
            choices: {
                const all = [
                    { value: 0, text: "Normal", icon: "crop_landscape" },
                    { value: 1, text: "90°", icon: "crop_portrait" },
                    { value: 2, text: "180°", icon: "crop_landscape" },
                    { value: 3, text: "270°", icon: "crop_portrait" }
                ];
                // Mirrored ones can only be set by hand.
                const transform = root.screen?.transform ?? 0;
                return transform > 3 ? [...all, { value: transform, text: "Flipped", icon: "flip" }] : all;
            }
            current: root.screen?.transform ?? 0
            onChosen: value => root.change({ transform: value })
        }

        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            first: true
            last: true
            visible: SuccubiDisplay.changed || SuccubiDisplay.trying
            implicitHeight: question.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: question

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: SuccubiDisplay.trying ? "Keep it like this?" : "Not applied yet"
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: {
                            if (!SuccubiDisplay.trying)
                                return "You'll be asked whether to keep it";
                            if (SuccubiDisplay.left <= 0)
                                return "Going back to how it was...";
                            return `Back to how it was in ${SuccubiDisplay.left} second${SuccubiDisplay.left === 1 ? "" : "s"}`;
                        }
                        color: Colours.palette.outline
                        font: Tokens.font.label.small
                    }
                }

                TextButton {
                    type: TextButton.Text
                    isRound: true
                    disabled: SuccubiDisplay.busy
                    text: SuccubiDisplay.trying ? "Go back" : "Undo"
                    onClicked: SuccubiDisplay.trying ? SuccubiDisplay.goBack() : SuccubiDisplay.undo()
                }

                TextButton {
                    type: TextButton.Filled
                    isRound: true
                    disabled: SuccubiDisplay.busy
                    text: SuccubiDisplay.trying ? "Keep" : "Apply"
                    onClicked: SuccubiDisplay.trying ? SuccubiDisplay.keep() : SuccubiDisplay.tryOut()
                }
            }
        }

        RowButton {
            Layout.topMargin: Tokens.spacing.medium
            first: true
            last: true
            visible: SuccubiDisplay.saved && !SuccubiDisplay.trying
            disabled: !root.ready
            icon: "restart_alt"
            text: "Back to this computer's own"
            subtext: "Forgets what was picked here, for every screen"
            onClicked: SuccubiDisplay.reset()
        }
    }
}
