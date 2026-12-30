import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// A line of explanation or warning with an icon in front, in a soft box.
StyledRect {
    id: root

    property string icon: "info"
    property string text
    property bool error

    Layout.fillWidth: true
    visible: text.length > 0
    implicitHeight: row.implicitHeight + Tokens.padding.medium * 2
    radius: Tokens.rounding.medium
    color: error ? Colours.palette.errorContainer : Colours.layer(Colours.palette.surfaceContainer, 1)

    RowLayout {
        id: row

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        MaterialIcon {
            Layout.alignment: Qt.AlignTop
            text: root.icon
            fontStyle: Tokens.font.icon.medium
            color: root.error ? Colours.palette.onErrorContainer : Colours.palette.primary
        }

        StyledText {
            Layout.fillWidth: true
            text: root.text
            wrapMode: Text.Wrap
            color: root.error ? Colours.palette.onErrorContainer : Colours.palette.onSurfaceVariant
            font: Tokens.font.body.medium
        }
    }
}
