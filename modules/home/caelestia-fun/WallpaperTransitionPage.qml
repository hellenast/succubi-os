pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// How one wallpaper turns into the next: every way the shell has, a row
// each, a page of its own from the Fun page (a drop-down doesn't scroll,
// and these are more than fit).
PageBase {
    id: root

    // The shell's own names (WallpaperTransition, in its plugin's
    // enums.hpp), in its order. tests/fun-page.nix checks that they're all
    // here.
    readonly property list<string> transitions: ["ChromaticBloom", "ColourDistance", "Crossfade", "Crosshatch", "Crosswarp", "Directional", "DirectionalWipe", "FadeColour", "Glitch", "GlitchDisplace", "HeatMelt", "InkSplash", "InkwellDrop", "Iris", "Morph", "ParametricGlitch", "Perlin", "Pixelate", "PixelfadeWave", "PlasmaFlow", "PolkaDotsCurtain", "PuzzleRight", "RandomSquares", "Smoke", "SoftWarpFade", "VoronoiShatter", "ZoomBlurPull"]
    readonly property string current: {
        CUtils.dependency(GlobalConfig.background.wallpaperTransition);
        return CUtils.enumToString(GlobalConfig.background, "wallpaperTransition");
    }

    title: "Wallpaper transition"
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Repeater {
            model: root.transitions

            RowButton {
                required property string modelData
                required property int index
                readonly property bool chosen: root.current === modelData

                first: index === 0
                last: index === root.transitions.length - 1
                icon: chosen ? "radio_button_checked" : "radio_button_unchecked"
                // "InkSplash": "Ink splash"
                text: modelData.replace(/(.)([A-Z])/g, (_, before, letter) => `${before} ${letter.toLowerCase()}`)
                onClicked: GlobalConfig.background.wallpaperTransition = WallpaperTransition[modelData]
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            wrapMode: Text.Wrap
            text: "The next change of wallpaper uses it."
            color: Colours.palette.outline
            font: Tokens.font.label.small
        }
    }
}
