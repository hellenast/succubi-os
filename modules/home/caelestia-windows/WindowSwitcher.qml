pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State as CState
import qs.components
import qs.components.containers
import qs.services

// What Alt+Tab is at, in the middle of the screen in use while Alt is
// held: every window's icon, and the name of the one it goes to. Hyprland
// has the keys and does the going (home/windows/windows.lua); this takes
// neither keys nor clicks.
LazyLoader {
    id: root

    active: SuccubiWindows.switching.length > 0

    StyledWindow {
        id: win

        readonly property HyprlandToplevel chosen: SuccubiWindows.toplevel(SuccubiWindows.switching[SuccubiWindows.current] ?? "")
        readonly property real iconSize: 56
        readonly property real cell: iconSize + Tokens.padding.medium * 2
        readonly property int columns: Math.max(1, Math.min(SuccubiWindows.switching.length, Math.floor((screen.width * 0.7) / cell)))

        screen: Quickshell.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Quickshell.screens[0]
        name: "window-switcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        implicitWidth: panel.implicitWidth
        implicitHeight: panel.implicitHeight

        StyledRect {
            id: panel

            implicitWidth: content.implicitWidth + Tokens.padding.large * 2
            implicitHeight: content.implicitHeight + Tokens.padding.large * 2
            radius: CState.RuntimeState.gameMode ? 0 : Tokens.rounding.large
            color: Colours.palette.surfaceContainer

            ColumnLayout {
                id: content

                anchors.centerIn: parent
                spacing: Tokens.spacing.medium

                GridLayout {
                    Layout.alignment: Qt.AlignHCenter
                    columns: win.columns
                    rowSpacing: 0
                    columnSpacing: 0

                    Repeater {
                        model: SuccubiWindows.switching

                        StyledRect {
                            id: entry

                            required property string modelData
                            required property int index
                            readonly property HyprlandToplevel toplevel: SuccubiWindows.toplevel(modelData)

                            implicitWidth: win.cell
                            implicitHeight: win.cell
                            radius: Tokens.rounding.medium
                            color: index === SuccubiWindows.current ? Colours.palette.secondaryContainer : "transparent"

                            WindowIcon {
                                anchors.centerIn: parent
                                size: win.iconSize
                                toplevel: entry.toplevel
                                opacity: SuccubiWindows.minimised.includes(entry.toplevel) ? 0.5 : 1
                            }
                        }
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: Math.max(320, win.columns * win.cell)
                    text: win.chosen?.title ?? ""
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    font: Tokens.font.body.medium
                }
            }
        }
    }
}
