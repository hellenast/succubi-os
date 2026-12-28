pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// The settings window's "Updates" page, in place of the shell's "under
// construction": what the bar's count and its popout say (the
// SuccubiUpdates service: the commits not deployed here, the files a
// config repo's sync has waiting, a new machine's install still to
// finish), with the popout's two buttons, Check now and Deploy, and with
// room for the whole list and for what this computer runs now.
PageBase {
    id: root

    // What the running system says about itself (the Process below):
    // the commit of SuccubiOS it was built with, the commit of its own
    // config (a system built with uncommitted changes says "-dirty" after
    // either; one that names none says nothing), NixOS's version, and
    // which generation it is, since when.
    property string osRev
    property string configRev
    property string nixos
    property string generation
    property var deployedAt: null

    // The channel was changed, and this computer still runs the other's.
    readonly property bool channelWaiting: SuccubiSettings.pending.includes("channel")
    readonly property bool channelKnown: SuccubiSettings.loaded && SuccubiSettings.channel !== null
    readonly property bool channelChoice: ["stable", "unstable"].includes(SuccubiSettings.channel)
    // The change being made (it asks GitHub, so it takes a moment), and
    // why the last one wasn't.
    property bool channelChanging
    property string channelProblem
    readonly property list<MenuItem> channelItems: [
        MenuItem {
            text: "Stable"
            icon: "verified"
            value: "stable"
        },
        MenuItem {
            text: "Unstable"
            icon: "science"
            value: "unstable"
        }
    ]

    readonly property bool waiting: SuccubiUpdates.count > 0 || syncLines.length > 0
    // The files waiting, a line per folder.
    readonly property list<string> syncLines: SuccubiUpdates.syncLines
    // The commits in the list, and how many more there are than it holds.
    readonly property int more: Math.max(0, SuccubiUpdates.count - SuccubiUpdates.commits.length)

    readonly property string headline: {
        if (SuccubiUpdates.setup > 0)
            return SuccubiUpdates.deploying ? "Finishing the install..." : "The install isn't finished";
        if (SuccubiUpdates.deploying)
            return "Deploying...";
        if (channelWaiting)
            return `Ready to switch to ${SuccubiSettings.channel}`;
        if (SuccubiUpdates.pending === 0)
            return SuccubiUpdates.problem === "no-repo" ? "Can't check for updates" : SuccubiUpdates.problem === "offline" ? "Couldn't reach GitHub" : "Up to date";
        if (SuccubiUpdates.count === 0)
            return "Files to bring down";
        return SuccubiUpdates.count === 1 ? "1 commit not deployed here" : `${SuccubiUpdates.count} commits not deployed here`;
    }
    readonly property string detail: {
        if (SuccubiUpdates.setup > 0)
            return SuccubiUpdates.deploying ? `Downloading the rest of this computer: ${SuccubiUpdates.setup} modules beyond the core. A notification says when it's done.` : `${SuccubiUpdates.setup} of this computer's modules are still to be downloaded. It starts by itself once online; Deploy starts it now.`;
        if (SuccubiUpdates.deploying)
            return "Pulling what's new and rebuilding the system. A notification says when it's done.";
        if (channelWaiting)
            return "Deploy rebuilds the system with that version of SuccubiOS; it asks for the password.";
        if (SuccubiUpdates.problem === "no-repo")
            return "This computer's config isn't a git checkout yet, and GitHub couldn't be reached to make it one. Check now tries again.";
        if (SuccubiUpdates.problem === "offline")
            return "Counted against the last check that reached GitHub. Check now tries again.";
        if (SuccubiUpdates.pending === 0)
            return "This computer runs the newest SuccubiOS and its own config as they are.";
        return "Deploy pulls what's new and rebuilds the system; it asks for the password.";
    }
    readonly property string statusIcon: {
        if (SuccubiUpdates.deploying)
            return "sync";
        if (SuccubiUpdates.setup > 0)
            return "downloading";
        if (channelWaiting || SuccubiUpdates.pending > 0)
            return "system_update_alt";
        return SuccubiUpdates.problem ? "cloud_off" : "check_circle";
    }

    // "7c1b7c4" for a whole commit, with or without "-dirty".
    function short(rev: string): string {
        return rev.replace(/-dirty$/, "").slice(0, 7);
    }

    function refresh(): void {
        about.running = true;
        SuccubiSettings.reload();
    }

    function savedChannel(): MenuItem {
        return channelItems.find(item => item.value === SuccubiSettings.channel) ?? null;
    }

    // Saved right away; the count that follows is the new channel's.
    function changeChannel(wanted: string): void {
        if (wanted === SuccubiSettings.channel || channelChanging)
            return;
        channelChanging = true;
        channelProblem = "";
        SuccubiSettings.change(["channel", wanted], (ok, why) => {
            root.channelChanging = false;
            root.channelProblem = why;
            // The menu keeps what was clicked, whatever came of it: back
            // to what's saved.
            channelRow.active = Qt.binding(root.savedChannel);
            if (ok)
                SuccubiUpdates.check();
        });
    }

    title: "Updates"

    Component.onCompleted: refresh()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // A deploy that has just ended changed what this computer runs.
        Connections {
            function onDeployingChanged(): void {
                if (!SuccubiUpdates.deploying)
                    root.refresh();
            }

            target: SuccubiUpdates
        }

        Process {
            id: about

            command: ["sh", "-c", `
                echo "os=$(cat /run/current-system/etc/succubios/os-rev 2>/dev/null)"
                echo "config=$(/run/current-system/sw/bin/nixos-version --configuration-revision 2>/dev/null)"
                echo "nixos=$(/run/current-system/sw/bin/nixos-version 2>/dev/null)"
                echo "generation=$(readlink /nix/var/nix/profiles/system 2>/dev/null)"
                echo "since=$(stat -c %Y /nix/var/nix/profiles/system 2>/dev/null)"
            `]
            stdout: StdioCollector {
                onStreamFinished: {
                    const said = {};
                    for (const line of text.split("\n")) {
                        const at = line.indexOf("=");
                        if (at > 0)
                            said[line.slice(0, at).trim()] = line.slice(at + 1).trim();
                    }
                    root.osRev = said.os ?? "";
                    root.configRev = said.config ?? "";
                    root.nixos = said.nixos ?? "";
                    // "system-82-link"
                    root.generation = (said.generation ?? "").replace(/^system-(\d+)-link$/, "$1");
                    root.deployedAt = Number(said.since) > 0 ? new Date(Number(said.since) * 1000) : null;
                }
            }
        }

        // Where things stand, and the popout's two buttons.
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: status.implicitHeight + Tokens.padding.largeIncreased * 2

            ColumnLayout {
                id: status

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: root.statusIcon
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.large
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.headline
                        font: Tokens.font.title.medium
                        elide: Text.ElideRight
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.detail
                    wrapMode: Text.Wrap
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                }

                // How far the deploy has got, as in the bar's popout.
                StyledProgressBar {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    visible: SuccubiUpdates.progress >= 0
                    value: Math.max(0, SuccubiUpdates.progress)
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text !== ""
                    elide: Text.ElideMiddle
                    text: SuccubiUpdates.progressText + (SuccubiUpdates.deploying && SuccubiUpdates.step === "fetching" && SuccubiUpdates.fetching !== "" ? `. Now: ${SuccubiUpdates.fetching}` : "")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                }

                // What the last Check now found: "Up to date" reads the
                // same before and after a check that finds nothing new.
                StyledText {
                    Layout.fillWidth: true
                    visible: SuccubiUpdates.checking || SuccubiUpdates.lastChecked !== null
                    wrapMode: Text.Wrap
                    text: {
                        if (SuccubiUpdates.checking)
                            return "Checking GitHub...";
                        if (SuccubiUpdates.checkFailed)
                            return "The check failed: journalctl --user -u succubi-updates says why.";
                        return SuccubiUpdates.lastChecked ? `Checked at ${Qt.formatTime(SuccubiUpdates.lastChecked, Qt.locale().timeFormat(Locale.ShortFormat))}` : "";
                    }
                    color: SuccubiUpdates.checkFailed && !SuccubiUpdates.checking ? Colours.palette.m3error : Colours.palette.m3outline
                    font: Tokens.font.label.small
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: SuccubiUpdates.dirty
                    wrapMode: Text.Wrap
                    text: "This computer runs changes that aren't committed."
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.spacing.small
                    spacing: Tokens.spacing.small

                    // The same width, whatever each says.
                    IconTextButton {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        inactiveColour: Colours.palette.m3primaryContainer
                        inactiveOnColour: Colours.palette.m3onPrimaryContainer
                        verticalPadding: Tokens.padding.small
                        disabled: SuccubiUpdates.checking || SuccubiUpdates.deploying
                        text: SuccubiUpdates.checking ? "Checking..." : "Check now"
                        icon: "refresh"

                        onClicked: SuccubiUpdates.check()
                    }

                    // git pull + deploy (deploy-from-bar, polkit asks for
                    // the password).
                    IconTextButton {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        inactiveColour: Colours.palette.m3primary
                        inactiveOnColour: Colours.palette.m3onPrimary
                        verticalPadding: Tokens.padding.small
                        disabled: (SuccubiUpdates.pending === 0 && !root.channelWaiting) || root.channelChanging || SuccubiUpdates.checking || SuccubiUpdates.deploying
                        text: SuccubiUpdates.deploying ? "Deploying..." : "Deploy"
                        icon: "system_update_alt"

                        // A change of channel can be to one with no commit
                        // to count, and is a rebuild all the same.
                        onClicked: SuccubiUpdates.deploy(root.channelWaiting)
                    }
                }
            }
        }

        // Which SuccubiOS the updates bring.
        SectionHeader {
            visible: root.channelKnown
            text: "Channel"
        }

        SelectRow {
            id: channelRow

            visible: root.channelKnown && root.channelChoice
            first: true
            last: true
            label: "Update from"
            subtext: SuccubiSettings.channel === "unstable" ? "The next version, as it's being made" : "Released versions only"
            enabled: !root.channelChanging && !SuccubiSettings.busy && !SuccubiUpdates.deploying && !SuccubiUpdates.checking
            opacity: enabled ? 1 : 0.5
            menuItems: root.channelItems
            active: root.savedChannel()
            onSelected: item => root.changeChannel(item.value)
        }

        InfoRow {
            visible: root.channelKnown && !root.channelChoice
            first: true
            last: true
            icon: "alt_route"
            label: SuccubiSettings.channel === "checkout" ? "Built from a folder on this computer" : "Its own SuccubiOS"
            subtext: SuccubiSettings.channel === "checkout" ? "osCheckout in the config's variables.nix names it" : "The config's flake.nix names it: change it there"
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            visible: channelRow.visible
            wrapMode: Text.Wrap
            text: {
                if (root.channelChanging)
                    return "Getting that version from GitHub...";
                if (root.channelProblem)
                    return root.channelProblem;
                if (root.channelWaiting && SuccubiSettings.channel === "stable")
                    return "Stable is older than what this computer runs. An app may not open what its newer version saved, and a setting that only the newer SuccubiOS has goes away, this one included if stable doesn't have it yet.";
                if (SuccubiSettings.channel === "unstable")
                    return "Unstable gets every change as it's made, and things may break. It goes for every computer that shares this config.";
                return "Unstable gets every change before it's released, and things may break. The choice goes for every computer that shares this config.";
            }
            color: root.channelProblem && !root.channelChanging ? Colours.palette.m3error : Colours.palette.m3outline
            font: Tokens.font.label.small
        }

        // What Deploy would bring: the commits, newest first, then the
        // files.
        SectionHeader {
            visible: root.waiting
            text: "Not on this computer yet"
        }

        Repeater {
            model: SuccubiUpdates.commits

            InfoRow {
                required property string modelData
                required property int index

                first: index === 0
                last: index === SuccubiUpdates.commits.length - 1 && root.more === 0 && root.syncLines.length === 0
                icon: "commit"
                // "3a9cf1c fix: the shell's pickers ..."
                label: modelData.replace(/^\S+\s+/, "")
                value: modelData.split(" ")[0]
            }
        }

        InfoRow {
            visible: root.more > 0
            last: root.syncLines.length === 0
            icon: "more_horiz"
            label: root.more === 1 ? "and 1 more commit" : `and ${root.more} more commits`
        }

        Repeater {
            model: root.syncLines

            InfoRow {
                required property string modelData
                required property int index

                first: index === 0 && SuccubiUpdates.count === 0
                last: index === root.syncLines.length - 1
                icon: "cloud_download"
                label: modelData
            }
        }

        // What it runs now.
        SectionHeader {
            text: "This computer runs"
        }

        InfoRow {
            first: true
            icon: "deployed_code"
            label: "SuccubiOS"
            subtext: (root.osRev || root.configRev).endsWith("-dirty") ? "Built with changes that weren't committed" : "The commit it was built from"
            // Without an OS commit of its own on record, the config
            // repo's stands in.
            value: root.short(root.osRev || root.configRev) || "Not recorded"
        }

        InfoRow {
            visible: root.osRev !== "" && root.configRev !== ""
            icon: "tune"
            label: "This computer's config"
            subtext: root.configRev.endsWith("-dirty") ? "Built with changes that weren't committed" : "The commit of its own settings"
            value: root.short(root.configRev)
        }

        InfoRow {
            icon: "ac_unit"
            label: "NixOS"
            subtext: "What SuccubiOS is built on"
            value: root.nixos || "..."
        }

        InfoRow {
            last: true
            icon: "history"
            label: "Last deployed"
            subtext: root.generation ? `Generation ${root.generation}: the boot menu keeps the ones before it` : ""
            value: root.deployedAt ? root.deployedAt.toLocaleString(Qt.locale(), Locale.ShortFormat) : "..."
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            wrapMode: Text.WordWrap
            text: "Counted are the commits of SuccubiOS and of this computer's own config that it doesn't run yet. It checks by itself every two hours, and the bar shows the count."
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }
    }
}
