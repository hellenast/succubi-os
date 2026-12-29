pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services
import qs.modules

// The minimised windows, an icon each, under the bar's workspaces: a click
// brings one back. Nothing at all while none is.
Column {
    id: root

    readonly property real size: Tokens.font.body.small.pointSize * 2

    visible: repeater.count > 0
    spacing: Tokens.spacing.small

    Repeater {
        id: repeater

        model: ScriptModel {
            values: SuccubiWindows.minimised
        }

        MouseArea {
            id: entry

            required property HyprlandToplevel modelData

            implicitWidth: root.size
            implicitHeight: root.size
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: SuccubiWindows.restore(modelData.address)

            WindowIcon {
                size: root.size
                toplevel: entry.modelData
                opacity: entry.containsMouse ? 1 : 0.65

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }
}
