pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import M3Shapes
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.services

// An assistant's icon, with bars around it that move with its voice while
// it talks: the Media tab's (media/CoverVisualiser.qml), smaller. They
// follow what the computer plays, as those do.
Item {
    id: root

    required property string icon
    property bool speaking
    property bool busy
    property color accent: Colours.palette.primary

    readonly property int count: 32
    readonly property real inner: face.implicitSize / 2 + 5
    readonly property real reach: implicitWidth / 2 - inner - 2

    implicitWidth: 116
    implicitHeight: implicitWidth

    Loader {
        anchors.fill: parent
        active: opacity > 0
        opacity: root.speaking && GlobalConfig.appearance.anim.durations.effectiveScale > 0 ? 1 : 0

        sourceComponent: Item {
            // Listens to the sound only while the bars are there.
            ServiceRef {
                service: Audio.cava
            }

            Repeater {
                model: root.count

                Item {
                    id: bar

                    required property int index
                    // The low notes, where a voice is, on both sides.
                    readonly property int band: Math.floor(Math.min(index, root.count - index) * Audio.cava.values.length / root.count)
                    readonly property real value: Math.max(0.05, Math.min(1, Audio.cava.values[band] ?? 0))

                    anchors.centerIn: parent
                    rotation: index * 360 / root.count

                    StyledRect {
                        x: -width / 2
                        y: -root.inner - height
                        implicitWidth: 4
                        implicitHeight: 4 + bar.value * (root.reach - 4)
                        radius: Tokens.rounding.full
                        color: root.accent
                    }
                }
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    MaterialShape {
        id: face

        anchors.centerIn: parent
        implicitSize: 64
        shape: MaterialShape.Cookie9Sided
        color: root.speaking || root.busy ? root.accent : Colours.palette.secondaryContainer

        RotationAnimation on rotation {
            running: root.busy && GlobalConfig.appearance.anim.durations.effectiveScale > 0
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 6000
        }

        Behavior on color {
            CAnim {}
        }
    }

    MaterialIcon {
        anchors.centerIn: parent
        text: root.icon
        fill: 1
        color: root.speaking || root.busy ? Colours.palette.surface : Colours.palette.onSecondaryContainer
        fontStyle: Tokens.font.icon.large
    }
}
