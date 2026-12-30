pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.services
import qs.modules.nexus.common

// The settings window's "Fun" page: the looks that do nothing but look
// good, in one place. The shell's own are settings of its (saved in
// shell.json, like the other pages'), which it has no switch for or has
// one elsewhere; the windows' are Hyprland's, through `succubi-effects`
// (the SuccubiEffects service). A change is there at once, no deploy.
PageBase {
    id: root

    readonly property var clock: GlobalConfig.background.desktopClock
    readonly property var bars: GlobalConfig.background.visualiser
    readonly property bool windowsReady: SuccubiEffects.loaded && !SuccubiEffects.busy

    // A number set by hand in shell.json shows as the choice nearest it.
    function nearest(choices: var, value: real): real {
        return choices.reduce((best, choice) => Math.abs(choice.value - value) < Math.abs(best - value) ? choice.value : best, choices[0].value);
    }

    title: "Fun"

    Component.onCompleted: SuccubiEffects.reload()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.small
            visible: RuntimeState.gameMode
            wrapMode: Text.Wrap
            text: "Game mode is on, and holds all of this off until it's over."
            color: Colours.palette.outline
            font: Tokens.font.label.small
        }

        SectionHeader {
            first: true
            text: "Desktop"
        }

        DescribedSwitchRow {
            first: true
            last: !root.clock.enabled
            text: "Clock"
            subtext: "The time and the date on the wallpaper"
            checked: root.clock.enabled
            onToggled: wanted => root.clock.enabled = wanted
        }

        ChoiceRow {
            visible: root.clock.enabled
            label: "Clock's place"
            choices: [
                { value: "top-left", text: "Top left", icon: "north_west" },
                { value: "top-center", text: "Top", icon: "north" },
                { value: "top-right", text: "Top right", icon: "north_east" },
                { value: "middle-left", text: "Left", icon: "west" },
                { value: "middle-center", text: "Centre", icon: "filter_center_focus" },
                { value: "middle-right", text: "Right", icon: "east" },
                { value: "bottom-left", text: "Bottom left", icon: "south_west" },
                { value: "bottom-center", text: "Bottom", icon: "south" },
                { value: "bottom-right", text: "Bottom right", icon: "south_east" }
            ]
            current: root.clock.position
            onChosen: value => root.clock.position = value
        }

        ChoiceRow {
            visible: root.clock.enabled
            label: "Clock's size"
            choices: [
                { value: 0.7, text: "Small", icon: "text_decrease" },
                { value: 1, text: "Medium", icon: "text_fields" },
                { value: 1.5, text: "Large", icon: "text_increase" }
            ]
            current: root.nearest(choices, root.clock.scale)
            onChosen: value => root.clock.scale = value
        }

        DescribedSwitchRow {
            visible: root.clock.enabled
            last: true
            text: "Frosted panel behind the clock"
            subtext: "Easier to read on a busy wallpaper"
            checked: root.clock.background.enabled
            onToggled: wanted => root.clock.background.enabled = wanted
        }

        DescribedSwitchRow {
            Layout.topMargin: Tokens.spacing.medium
            first: true
            last: !root.bars.enabled
            text: "Music bars"
            subtext: "Bars along the bottom of the wallpaper that move with what's playing"
            checked: root.bars.enabled
            onToggled: wanted => root.bars.enabled = wanted
        }

        DescribedSwitchRow {
            visible: root.bars.enabled
            last: true
            text: "Hide the bars behind windows"
            subtext: "They show on an empty workspace, or one with only floating windows"
            checked: root.bars.autoHide
            onToggled: wanted => root.bars.autoHide = wanted
        }

        SectionHeader {
            text: "Wallpaper"
        }

        NavRow {
            first: true
            icon: "transition_fade"
            text: "Transition"
            subtext: {
                CUtils.dependency(GlobalConfig.background.wallpaperTransition);
                return CUtils.enumToString(GlobalConfig.background, "wallpaperTransition").replace(/(.)([A-Z])/g, (_, before, letter) => `${before} ${letter.toLowerCase()}`);
            }
            onClicked: root.nState.openSubPage(1)
        }

        InfoRow {
            last: true
            icon: "movie"
            label: "Moving wallpapers"
            subtext: "Pick a video in Wallpaper & style"
        }

        SectionHeader {
            text: "Windows"
        }

        ChoiceRow {
            first: true
            enabled: root.windowsReady
            label: "Glow"
            subtext: "In the wallpaper's colour, on the window in use"
            choices: [
                { value: "off", text: "Off", icon: "light_off" },
                { value: "inside", text: "Inside the edge", icon: "select_all" },
                { value: "around", text: "Around the window", icon: "flare" }
            ]
            current: SuccubiEffects.values.glow
            onChosen: value => SuccubiEffects.set("glow", value)
        }

        DescribedSwitchRow {
            disabled: !root.windowsReady
            text: "Gradient border"
            subtext: "Two of the wallpaper's colours around the window in use"
            checked: SuccubiEffects.values.border === "gradient"
            onToggled: wanted => SuccubiEffects.set("border", wanted ? "gradient" : "plain")
        }

        ChoiceRow {
            enabled: root.windowsReady
            label: "Windows not in use"
            choices: [
                { value: "normal", text: "Normal", icon: "select_window" },
                { value: "dimmed", text: "Dimmed", icon: "brightness_4" },
                { value: "see-through", text: "See-through", icon: "opacity" }
            ]
            current: SuccubiEffects.values.inactive
            onChosen: value => SuccubiEffects.set("inactive", value)
        }

        ChoiceRow {
            enabled: root.windowsReady
            label: "Wobbly windows"
            subtext: "They bend as you drag them"
            choices: [
                { value: "off", text: "Off", icon: "crop_square" },
                { value: "gentle", text: "Gentle", icon: "waves" },
                { value: "jelly", text: "Jelly", icon: "icecream" }
            ]
            current: SuccubiEffects.values.wobble
            onChosen: value => SuccubiEffects.set("wobble", value)
        }

        DescribedSwitchRow {
            last: true
            disabled: !root.windowsReady
            text: "Motion blur"
            subtext: "On windows being moved or resized. Takes more of the graphics card"
            checked: SuccubiEffects.values["motion-blur"] === "on"
            onToggled: wanted => SuccubiEffects.set("motion-blur", wanted ? "on" : "off")
        }

        SectionHeader {
            text: "Shell"
        }

        ChoiceRow {
            first: true
            menuOnTop: true
            label: "Panels' stretch"
            subtext: "How much they wobble as they open and move"
            choices: [
                { value: 0, text: "None", icon: "crop_square" },
                { value: 1, text: "Normal", icon: "water_drop" },
                { value: 2, text: "Stretchy", icon: "waves" },
                { value: 4, text: "Jelly", icon: "icecream" }
            ]
            current: root.nearest(choices, GlobalConfig.appearance.deformScale)
            onChosen: value => GlobalConfig.appearance.deformScale = value
        }

        DescribedSwitchRow {
            text: "Now playing"
            subtext: "A message with the song's name whenever it changes"
            checked: GlobalConfig.utilities.toasts.nowPlaying
            onToggled: wanted => GlobalConfig.utilities.toasts.nowPlaying = wanted
        }

        DescribedSwitchRow {
            last: true
            text: "Wallpaper on the lock screen"
            subtext: "In place of a blurred picture of the open windows"
            checked: GlobalConfig.lock.useWallpaper
            onToggled: wanted => GlobalConfig.lock.useWallpaper = wanted
        }
    }
}
