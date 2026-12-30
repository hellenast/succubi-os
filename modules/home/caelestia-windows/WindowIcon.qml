import QtQuick
import Caelestia.Scheme
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.components
import qs.services
import qs.utils

// A window's icon: its app's, or for an app that has none the symbol the
// bar's workspaces show for it.
Item {
    id: root

    property HyprlandToplevel toplevel
    property real size
    readonly property string appClass: toplevel?.lastIpcObject.class ?? ""
    readonly property string source: appClass ? Icons.getAppIcon(appClass, "") : ""

    implicitWidth: size
    implicitHeight: size

    IconImage {
        anchors.fill: parent
        visible: root.source !== ""
        source: root.source
    }

    MaterialIcon {
        anchors.centerIn: parent
        visible: root.source === ""
        text: Icons.getAppCategoryIcon(root.appClass, "terminal")
        color: Colours.palette.onSurfaceVariant
        font.pointSize: Math.max(1, root.size * 0.6)
    }
}
