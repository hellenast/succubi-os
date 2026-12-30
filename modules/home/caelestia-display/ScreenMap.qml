pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// The screens as they stand next to each other, for the settings window's
// Display page: a click picks the one the page is about, and one that's
// dragged goes where it's let go of (SuccubiDisplay.move).
StyledRect {
    id: root

    required property string current
    signal picked(name: string)

    readonly property var boxes: SuccubiDisplay.draft.map(SuccubiDisplay.box)
    readonly property real leftmost: Math.min(...boxes.map(box => box.x))
    readonly property real topmost: Math.min(...boxes.map(box => box.y))
    readonly property real across: Math.max(...boxes.map(box => box.x + box.width)) - leftmost
    readonly property real down: Math.max(...boxes.map(box => box.y + box.height)) - topmost
    // With room around them to drag one to any side.
    readonly property real factor: boxes.length > 0 ? Math.min(width * 0.7 / across, height * 0.7 / down) : 1
    readonly property real startX: (width - across * factor) / 2
    readonly property real startY: (height - down * factor) / 2

    Layout.fillWidth: true
    implicitHeight: 170
    clip: true
    radius: Tokens.rounding.extraLarge
    color: Colours.tPalette.surfaceContainer

    Repeater {
        model: root.boxes.length

        StyledRect {
            id: screen

            required property int index
            readonly property var box: root.boxes[index] ?? { x: 0, y: 0, width: 0, height: 0 }
            readonly property string name: SuccubiDisplay.draft[index]?.name ?? ""
            readonly property string title: SuccubiDisplay.draft[index]?.title ?? ""
            readonly property bool isCurrent: name === root.current

            // How far it has been dragged.
            property real offX: 0
            property real offY: 0

            function drop(): void {
                const x = box.x + offX / root.factor;
                const y = box.y + offY / root.factor;
                const moved = Math.hypot(offX, offY) > 6;
                offX = 0;
                offY = 0;
                if (moved)
                    SuccubiDisplay.move(name, x, y);
            }

            x: root.startX + (box.x - root.leftmost) * root.factor + offX + 1
            y: root.startY + (box.y - root.topmost) * root.factor + offY + 1
            z: area.pressed ? 1 : 0
            width: box.width * root.factor - 2
            height: box.height * root.factor - 2

            radius: Tokens.rounding.small
            color: isCurrent ? Colours.palette.primary : Colours.palette.secondaryContainer
            opacity: area.pressed ? 0.85 : 1

            Column {
                anchors.centerIn: parent
                width: parent.width - Tokens.padding.small * 2

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: screen.title
                    color: screen.isCurrent ? Colours.palette.onPrimary : Colours.palette.onSecondaryContainer
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    visible: screen.title !== screen.name
                    horizontalAlignment: Text.AlignHCenter
                    text: screen.name
                    color: screen.isCurrent ? Colours.palette.onPrimary : Colours.palette.onSecondaryContainer
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                id: area

                property point from

                anchors.fill: parent
                // The page would scroll with it.
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                onPressed: event => {
                    from = mapToItem(root, event.x, event.y);
                    root.picked(screen.name);
                }
                onPositionChanged: event => {
                    if (!pressed || SuccubiDisplay.trying || SuccubiDisplay.busy)
                        return;
                    const at = mapToItem(root, event.x, event.y);
                    screen.offX = at.x - from.x;
                    screen.offY = at.y - from.y;
                }
                onReleased: screen.drop()
                onCanceled: {
                    screen.offX = 0;
                    screen.offY = 0;
                }
            }
        }
    }
}
