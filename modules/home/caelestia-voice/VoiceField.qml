import QtQuick
import Caelestia.Config
import qs.components.controls
import qs.services

// Somewhere to type in the AI tab. The dashboard has no keyboard of its
// own, and closes when the pointer leaves it: `SuccubiVoice.typing` gives
// it one and keeps it open (modules/drawers, patched in caelestia.nix),
// and what's typed is there again after it was closed.
StyledTextField {
    id: root

    required property string name

    verticalPadding: Tokens.padding.small
    horizontalPadding: Tokens.padding.medium

    Component.onCompleted: text = SuccubiVoice.drafts[name] ?? ""
    Component.onDestruction: {
        if (SuccubiVoice.typing === name)
            SuccubiVoice.typing = "";
    }
    onTextChanged: SuccubiVoice.drafts[name] = text
    onFocusChanged: {
        if (focus)
            SuccubiVoice.typing = name;
        else if (SuccubiVoice.typing === name)
            SuccubiVoice.typing = "";
    }
    onVisibleChanged: {
        if (!visible)
            focus = false;
    }
    Keys.onEscapePressed: focus = false
}
