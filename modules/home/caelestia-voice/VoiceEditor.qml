import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.services

// The words of a recorded message, to be changed before it's sent. Enter
// sends it, Shift+Enter starts a new line and Escape leaves the box. The
// keyboard is VoiceField's matter too: `SuccubiVoice.typing` asks for it.
StyledRect {
    id: root

    color: Colours.tPalette.surfaceContainerHighest
    radius: Tokens.rounding.medium
    border.width: edit.activeFocus ? 2 : 1
    border.color: edit.activeFocus ? Colours.palette.primary : Colours.palette.outline

    StyledFlickable {
        id: view

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        clip: true
        flickableDirection: Flickable.VerticalFlick
        contentHeight: edit.height

        // The line with the cursor is the one to see.
        function follow(): void {
            const line = edit.cursorRectangle;
            if (line.y < contentY)
                contentY = line.y;
            else if (line.y + line.height > contentY + height)
                contentY = Math.max(0, line.y + line.height - height);
        }

        TextEdit {
            id: edit

            objectName: "edit-message"
            width: view.width
            // All of the box can be clicked, not only the words.
            height: Math.max(implicitHeight, view.height)
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            font: Tokens.font.body.large
            color: Colours.palette.onSurface
            selectionColor: Colours.palette.primary
            selectedTextColor: Colours.palette.onPrimary

            Component.onCompleted: {
                text = SuccubiVoice.edited;
                cursorPosition = length;
                // Not when the dashboard is only opened again.
                if (SuccubiVoice.editAsked)
                    forceActiveFocus();
                SuccubiVoice.editAsked = false;
            }
            Component.onDestruction: {
                if (SuccubiVoice.typing === "message")
                    SuccubiVoice.typing = "";
            }
            onTextChanged: SuccubiVoice.edited = text
            onCursorRectangleChanged: view.follow()
            onFocusChanged: {
                if (focus)
                    SuccubiVoice.typing = "message";
                else if (SuccubiVoice.typing === "message")
                    SuccubiVoice.typing = "";
            }
            onVisibleChanged: {
                if (!visible)
                    focus = false;
            }
            Keys.onEscapePressed: focus = false
            Keys.onPressed: event => {
                if (![Qt.Key_Return, Qt.Key_Enter].includes(event.key) || event.modifiers & Qt.ShiftModifier)
                    return;
                event.accepted = true;
                SuccubiVoice.sendEdited();
            }
        }
    }
}
