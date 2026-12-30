pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// A switch with a description that takes the lines it needs, where the
// shell's ToggleRow cuts its one line short: a module's description, the
// low-end setting's. `toggled(wanted)` is what a click asks for; the
// switch goes on showing `checked`, which is the owner's to change once
// the change is made (a command may refuse it).
ConnectedRect {
    id: root

    property string text
    property string subtext
    // A line under the description: what's waiting for a deploy, or why
    // the switch can't be flipped. In the error colour when `failed`.
    property string note
    property bool failed
    property bool checked
    property bool disabled

    signal toggled(wanted: bool)

    Layout.fillWidth: true
    implicitHeight: row.implicitHeight + Tokens.padding.medium * 2

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Tokens.padding.largeIncreased
        anchors.rightMargin: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.text
                font: Tokens.font.body.small
                elide: Text.ElideRight
                opacity: root.disabled ? 0.6 : 1
            }

            StyledText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtext
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Colours.palette.outline
                font: Tokens.font.label.small
            }

            StyledText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.note
                wrapMode: Text.Wrap
                color: root.failed ? Colours.palette.error : Colours.palette.primary
                font: Tokens.font.label.small
            }
        }

        StyledSwitch {
            checked: root.checked
            disabled: root.disabled
            cLayer: 2
            // A click sets `checked` itself, which would end its following
            // of root.checked: tied back, since what a click does is the
            // owner's to say.
            onToggled: {
                const wanted = checked;
                checked = Qt.binding(() => root.checked);
                root.toggled(wanted);
            }
        }
    }
}
