pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// The settings window's "Modules" page: every module this computer can
// leave out (Steam, the Windows VM, an app), by group, each with a switch.
// A switch saves through `succubi-settings module on|off` (the
// SuccubiSettings service), which brings along what the module needs, or
// takes what needs it, and says so in its own words when it refuses.
// Saving changes ~/.succubi-os only: the row at the top says what's
// waiting for a deploy, and deploys it.
PageBase {
    id: root

    // The groups, in the order the lists have them, each with its modules.
    readonly property list<var> groups: {
        const groups = [];
        for (const module of SuccubiSettings.modules) {
            let group = groups.find(g => g.name === module.group);
            if (!group) {
                group = {
                    name: module.group,
                    modules: []
                };
                groups.push(group);
            }
            group.modules.push(module);
        }
        return groups;
    }
    readonly property list<string> waiting: SuccubiSettings.modulesPending
    // The module whose switch was refused, and why.
    property string refused
    property string why

    // "gaming/steam" for "gaming/steam.nix".
    function name(key: string): string {
        return key.replace(/\.nix$/, "");
    }

    title: "Modules"

    Component.onCompleted: SuccubiSettings.reloadModules()

    ColumnLayout {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // A deploy that has just ended changed what's waiting for one.
        Connections {
            function onDeployingChanged(): void {
                if (!SuccubiUpdates.deploying)
                    SuccubiSettings.reloadModules();
            }

            target: SuccubiUpdates
        }

        InfoRow {
            visible: !SuccubiSettings.modulesLoaded
            first: true
            last: true
            icon: SuccubiSettings.modulesProblem ? "error" : "hourglass_empty"
            label: SuccubiSettings.modulesProblem ? "Not available" : "Reading the modules..."
            subtext: SuccubiSettings.modulesProblem
        }

        // What's saved and not deployed. First, and always there, so
        // that a switch shows here without moving the others.
        SectionHeader {
            first: true
            visible: SuccubiSettings.modulesLoaded
            text: "Changes"
        }

        RowButton {
            readonly property bool waiting: root.waiting.length > 0

            visible: SuccubiSettings.modulesLoaded
            first: true
            last: true
            icon: SuccubiUpdates.deploying ? "sync" : waiting ? "rocket_launch" : "check_circle"
            text: SuccubiUpdates.deploying ? "Deploying..." : waiting ? "Deploy" : "Nothing to deploy"
            subtext: waiting ? `Not on this computer yet: ${root.waiting.map(key => root.name(key)).join(", ")}` : "This computer has the modules switched on below"
            disabled: SuccubiUpdates.deploying || !waiting
            onClicked: SuccubiUpdates.deploy(true)
        }

        Repeater {
            model: SuccubiSettings.modulesLoaded ? root.groups : []

            ColumnLayout {
                id: group

                required property var modelData

                Layout.fillWidth: true
                spacing: content.spacing

                SectionHeader {
                    text: group.modelData.name
                }

                Repeater {
                    model: group.modelData.modules

                    DescribedSwitchRow {
                        id: row

                        required property var modelData
                        required property int index
                        // Off, and not for switching on: the secrets, and
                        // what needs them, on a computer with no age key.
                        readonly property bool locked: !modelData.on && modelData.locked !== ""
                        readonly property bool wasRefused: root.refused === modelData.key

                        first: index === 0
                        last: index === group.modelData.modules.length - 1
                        text: root.name(modelData.key)
                        subtext: modelData.description
                        failed: wasRefused
                        note: {
                            if (wasRefused)
                                return root.why;
                            if (locked)
                                return `Can't be switched on: ${modelData.locked}`;
                            if (modelData.deployed !== null && modelData.deployed !== modelData.on)
                                return modelData.on ? "Comes with the next deploy" : "Goes with the next deploy";
                            return "";
                        }
                        checked: modelData.on
                        disabled: locked || SuccubiSettings.busy
                        onToggled: wanted => {
                            const key = modelData.key;
                            SuccubiSettings.change(["module", wanted ? "on" : "off", key], (ok, why) => {
                                root.refused = ok ? "" : key;
                                root.why = why;
                            });
                        }
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            visible: SuccubiSettings.modulesLoaded
            wrapMode: Text.WordWrap
            text: `Saved for this computer only, in the repo's hosts/${SuccubiSettings.host}/variables.nix (disabledModules). A module comes with what it needs, and goes with what needs it. Nothing is installed or removed until it's deployed.`
            color: Colours.palette.outline
            font: Tokens.font.label.small
        }
    }
}
