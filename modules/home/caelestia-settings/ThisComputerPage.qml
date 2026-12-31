pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// The settings window's "This computer" page: who uses the machine (name,
// time zone, language, the SSH keys let in), from ~/.succubi-os's user.json,
// and its keyboard and whether it's set up as a low-end PC, from the
// machine's own variables.nix there. Each field saves when it's left, through
// `succubi-settings` (the SuccubiSettings service), and what it refuses
// shows under the field in its own words. Saving changes ~/.succubi-os
// only: the row at the top says what's waiting for a deploy, and deploys
// it. The low-end switch asks for that deploy itself, right under it: its
// change is to the whole desktop, and nothing shows of it until then.
PageBase {
    id: root

    // The key whose row was clicked once: a second click removes it.
    property int armedKey: -1
    readonly property bool keysFixed: SuccubiSettings.overridden.includes("sshAuthorizedKeys")
    readonly property list<string> keys: (keysFixed ? SuccubiSettings.applied?.sshAuthorizedKeys : SuccubiSettings.saved.sshAuthorizedKeys) ?? []
    readonly property var labels: ({
            userDescription: "Name",
            timeZone: "Time zone",
            defaultLocale: "Language",
            sshAuthorizedKeys: "SSH keys",
            lowMemory: "Low-end PC",
            keyboard: "Keyboard",
            modules: "Modules",
            channel: "Channel"
        })
    // The low-end switch was just flipped: the question under it is up
    // until it's answered, or there's nothing left to deploy.
    property bool askDeploy
    readonly property bool lowEndKnown: SuccubiSettings.loaded && SuccubiSettings.lowMemory !== null
    readonly property bool lowEndWaiting: SuccubiSettings.pending.includes("lowMemory")

    // The keyboards to pick from: the install window's
    // (installer/wizard/installer/Setup.qml; tests/settings-pages.nix
    // checks they're the same), and the machine's own in front when it's
    // none of these.
    readonly property list<var> keyboards: [
        { name: "English (US)", layout: "us", variant: "", model: "" },
        { name: "English (US, international with dead keys)", layout: "us", variant: "intl", model: "" },
        { name: "English (UK)", layout: "gb", variant: "", model: "" },
        { name: "Portuguese (Brazil, ABNT2)", layout: "br", variant: "", model: "abnt2" },
        { name: "Portuguese (Portugal)", layout: "pt", variant: "", model: "" },
        { name: "Spanish (Spain)", layout: "es", variant: "", model: "" },
        { name: "Spanish (Latin America)", layout: "latam", variant: "", model: "" },
        { name: "French", layout: "fr", variant: "", model: "" },
        { name: "German", layout: "de", variant: "", model: "" },
        { name: "Italian", layout: "it", variant: "", model: "" }
    ]
    readonly property bool keyboardKnown: SuccubiSettings.loaded && SuccubiSettings.keyboard !== null
    readonly property string keyboardId: keyboardKnown ? root.idOf(SuccubiSettings.keyboard) : ""
    readonly property string ownKeyboard: keyboardKnown && !keyboards.some(k => root.idOf(k) === keyboardId) ? [SuccubiSettings.keyboard.layout, SuccubiSettings.keyboard.variant, SuccubiSettings.keyboard.model].filter(s => s).join(" ") : ""

    function idOf(k: var): string {
        return `${k.layout}/${k.variant}/${k.model}`;
    }

    // A key by the name after it ("maria@desktop"), or by its start.
    function keyName(key: string): string {
        const parts = key.split(" ");
        return parts.length > 2 ? parts.slice(2).join(" ") : `${parts[0]} ${(parts[1] ?? "").slice(0, 16)}...`;
    }

    title: "This computer"

    Component.onCompleted: SuccubiSettings.reload()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // A deploy that has just ended changed what's waiting for one.
        Connections {
            function onDeployingChanged(): void {
                if (!SuccubiUpdates.deploying)
                    SuccubiSettings.reload();
            }

            target: SuccubiUpdates
        }

        Timer {
            id: disarm

            interval: 4000
            onTriggered: root.armedKey = -1
        }

        InfoRow {
            visible: !SuccubiSettings.loaded
            first: true
            last: true
            icon: "error"
            label: "Not available"
            subtext: "succubi-settings didn't answer: this computer's folder in the repo may be missing"
        }

        // What's saved and not deployed. First, and always there, so
        // that saving a field shows here without moving the others.
        SectionHeader {
            first: true
            visible: SuccubiSettings.loaded
            text: "Changes"
        }

        RowButton {
            readonly property bool waiting: SuccubiSettings.pending.length > 0

            visible: SuccubiSettings.loaded
            first: true
            last: true
            icon: SuccubiUpdates.deploying ? "sync" : waiting ? "rocket_launch" : "check_circle"
            text: SuccubiUpdates.deploying ? "Deploying..." : waiting ? "Deploy" : "Nothing to deploy"
            subtext: waiting ? `Not on this computer yet: ${SuccubiSettings.pending.map(key => root.labels[key] ?? key).join(", ")}` : "This computer runs what's saved"
            disabled: SuccubiUpdates.deploying || !waiting
            onClicked: SuccubiUpdates.deploy(true)
        }

        // User
        SectionHeader {
            visible: SuccubiSettings.loaded
            text: "User"
        }

        InfoRow {
            visible: SuccubiSettings.loaded
            first: true
            label: "Username"
            subtext: "Chosen when installing"
            value: SuccubiSettings.saved.username ?? ""
        }

        SettingField {
            last: true
            key: "userDescription"
            command: "name"
            label: "Name"
            hint: "Shown for the user, as on the login screen"
        }

        // Region
        SectionHeader {
            visible: SuccubiSettings.loaded
            text: "Region"
        }

        SettingField {
            first: true
            key: "timeZone"
            command: "timezone"
            label: "Time zone"
            hint: "As in America/Sao_Paulo"
        }

        // Shown and not for changing: only English (United States) is
        // supported so far.
        SettingField {
            last: true
            key: "defaultLocale"
            command: "locale"
            label: "Language"
            hint: "Only English (United States) is supported at the moment"
            locked: true
        }

        // Keyboard
        SectionHeader {
            visible: root.keyboardKnown
            text: "Keyboard"
        }

        SelectRow {
            id: keyboardRow

            property string problem

            function saved(): MenuItem {
                return menuItems.find(item => item.value === root.keyboardId) ?? null;
            }

            visible: root.keyboardKnown
            first: true
            last: true
            label: "Keyboard layout"
            subtext: SuccubiSettings.pending.includes("keyboard") ? "In use now; deploy to keep it" : "For the desktop"
            enabled: !SuccubiSettings.busy && !SuccubiUpdates.deploying
            opacity: enabled ? 1 : 0.5
            menuItems: root.ownKeyboard ? [ownItem, ...keyboardItems.instances] : keyboardItems.instances
            active: saved()
            onSelected: item => {
                const wanted = root.keyboards.find(k => root.idOf(k) === item.value);
                if (!wanted || item.value === root.keyboardId)
                    return;
                SuccubiSettings.changeKeyboard(wanted, (ok, why) => {
                    keyboardRow.problem = why;
                    // A pick leaves the menu on what was clicked: back to
                    // following what's saved.
                    keyboardRow.active = Qt.binding(() => keyboardRow.saved());
                });
            }

            MenuItem {
                id: ownItem

                text: root.ownKeyboard
                icon: "keyboard"
                value: root.keyboardId
            }

            Variants {
                id: keyboardItems

                model: root.keyboards

                MenuItem {
                    required property var modelData

                    text: modelData.name
                    icon: "keyboard"
                    value: root.idOf(modelData)
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            visible: root.keyboardKnown
            wrapMode: Text.WordWrap
            text: keyboardRow.problem || "Any other layout, or several to switch between: succubi-settings keyboard, in a terminal. The disk's passphrase, at boot, is still typed with the layout chosen when installing."
            color: keyboardRow.problem ? Colours.palette.error : Colours.palette.outline
            font: Tokens.font.label.small
        }

        // Performance
        SectionHeader {
            visible: root.lowEndKnown
            text: "Performance"
        }

        DescribedSwitchRow {
            id: lowEnd

            property string problem

            visible: root.lowEndKnown
            first: true
            last: !deployQuestion.visible
            text: "Low-end PC"
            subtext: "For a computer with little memory (4 GB or so) or slow graphics: no animations, blur, shadows or transparency, and memory settings that keep it responsive. It looks plainer and runs lighter."
            note: problem || (root.lowEndWaiting && !deployQuestion.visible ? (SuccubiSettings.lowMemory ? "On with the next deploy" : "Off with the next deploy") : "")
            failed: problem !== ""
            checked: SuccubiSettings.lowMemory === true
            disabled: SuccubiSettings.busy || SuccubiUpdates.deploying
            onToggled: wanted => {
                SuccubiSettings.change(["low-end", wanted ? "on" : "off"], (ok, why) => {
                    lowEnd.problem = why;
                    root.askDeploy = ok;
                });
            }
        }

        // Asked as soon as the switch is flipped, and there until it's
        // answered: Deploy rebuilds the system now, Later leaves it to
        // the row at the top.
        ConnectedRect {
            id: deployQuestion

            Layout.fillWidth: true
            visible: root.lowEndKnown && root.askDeploy && root.lowEndWaiting && !SuccubiUpdates.deploying
            last: true
            implicitHeight: question.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: question

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: "rocket_launch"
                    color: Colours.palette.primary
                    fontStyle: Tokens.font.icon.medium
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: "Deploy now to apply it?"
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: `The low-end settings go ${SuccubiSettings.lowMemory ? "on" : "off"} with a deploy, which rebuilds the system and asks for the password. Restart afterwards for all of it.`
                        wrapMode: Text.Wrap
                        color: Colours.palette.outline
                        font: Tokens.font.label.small
                    }
                }

                TextButton {
                    type: TextButton.Text
                    isRound: true
                    text: "Later"
                    onClicked: root.askDeploy = false
                }

                TextButton {
                    type: TextButton.Filled
                    isRound: true
                    text: "Deploy"
                    onClicked: {
                        root.askDeploy = false;
                        SuccubiUpdates.deploy(true);
                    }
                }
            }
        }

        // Remote access
        SectionHeader {
            visible: SuccubiSettings.loaded
            text: "Remote access"
        }

        InfoRow {
            visible: SuccubiSettings.loaded && root.keys.length === 0
            first: true
            last: root.keysFixed
            icon: "lock"
            label: "No SSH key is let in"
            subtext: root.keysFixed ? `Set in hosts/${SuccubiSettings.host}/variables.nix` : "Nothing logs in over SSH, and no SSH server runs"
        }

        Repeater {
            model: SuccubiSettings.loaded ? root.keys : []

            RowButton {
                id: keyRow

                required property string modelData
                required property int index
                readonly property bool armed: root.armedKey === index

                first: index === 0
                last: root.keysFixed && index === root.keys.length - 1
                icon: "key"
                text: root.keyName(modelData)
                subtext: root.keysFixed ? `Set in hosts/${SuccubiSettings.host}/variables.nix` : armed ? "Click again to remove it" : "May log in over SSH, as the user and as root"
                trailingIcon: root.keysFixed ? "" : "delete"
                disabled: root.keysFixed
                onClicked: {
                    if (!armed) {
                        root.armedKey = index;
                        disarm.restart();
                        return;
                    }
                    root.armedKey = -1;
                    SuccubiSettings.change(["ssh-key", "remove", String(index + 1)], null);
                }
            }
        }

        TextFieldRow {
            id: addKey

            property string problem

            visible: SuccubiSettings.loaded && !root.keysFixed
            last: true
            label: "Add a key"
            subtext: "The line in a .pub file, as in: ssh-ed25519 AAAA... name"
            errorText: problem
            placeholderText: "Public key"
            onEditingFinished: text => {
                const key = text.trim();
                if (!key || !visible)
                    return;
                SuccubiSettings.change(["ssh-key", "add", key], (ok, why) => {
                    addKey.problem = why;
                    addKey.field.isError = !ok;
                    if (ok)
                        addKey.clear();
                });
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            visible: SuccubiSettings.loaded
            wrapMode: Text.WordWrap
            text: `Saved for this computer only, in the repo's hosts/${SuccubiSettings.host}/user.json (the keyboard and the low-end setting in its variables.nix). Nothing changes until it's deployed.`
            color: Colours.palette.outline
            font: Tokens.font.label.small
        }
    }

    // One of user.json's settings as a text field: saved when the field
    // is left, and what `succubi-settings` refuses shown under it. A
    // setting the machine's variables.nix sets itself shows what the
    // machine uses, and isn't for changing. Nor is a locked one, which
    // says why in its hint.
    component SettingField: TextFieldRow {
        id: setting

        // Its name in user.json, and the command's word for it.
        required property string key
        required property string command
        required property string hint
        property string problem
        property bool locked
        readonly property bool fixed: SuccubiSettings.overridden.includes(key)

        visible: SuccubiSettings.loaded
        enabled: !fixed && !locked
        value: (fixed ? SuccubiSettings.applied?.[key] : SuccubiSettings.saved[key]) ?? ""
        subtext: fixed && !locked ? `Set in hosts/${SuccubiSettings.host}/variables.nix` : hint
        // A field that isn't for changing looks it.
        field.opacity: enabled ? 1 : 0.6
        errorText: problem
        // What was saved, which isn't always what was typed ("pt_BR" is
        // saved as "pt_BR.UTF-8").
        onValueChanged: {
            if (field.text !== value)
                field.text = value;
        }
        onEditingFinished: text => {
            const typed = text.trim();
            if (fixed || locked || !visible)
                return;
            if (typed === value) {
                // Back to what's saved, after a value that was refused.
                field.isError = false;
                return;
            }
            SuccubiSettings.change([command, typed], (ok, why) => {
                setting.problem = why;
                setting.field.isError = !ok;
            });
        }
    }
}
