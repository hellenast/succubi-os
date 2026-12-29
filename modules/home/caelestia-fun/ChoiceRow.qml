pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.components.controls
import qs.modules.nexus.common

// A drop-down made from a list of `{ value, text, icon }`, which goes on
// showing `current`, the owner's to change: `chosen(value)` is what a pick
// asks for. (The menu on its own keeps what was clicked, whatever came
// of it.)
SelectRow {
    id: root

    required property var choices
    required property var current

    signal chosen(value: var)

    function shown(): MenuItem {
        return items.instances.find(item => item.value === current) ?? null;
    }

    opacity: enabled ? 1 : 0.5
    menuItems: items.instances
    active: shown()
    onSelected: item => {
        const value = item.value;
        active = Qt.binding(root.shown);
        root.chosen(value);
    }

    Variants {
        id: items

        model: root.choices

        MenuItem {
            required property var modelData

            text: modelData.text
            icon: modelData.icon
            value: modelData.value
        }
    }
}
