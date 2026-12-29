pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Services.SystemTray
import Caelestia.Config
import qs.services

// "Messages only from Beeper" (the settings window's Notifications page):
// Beeper has the messages of WhatsApp, Discord and Signal too, so with one
// of their own apps open as well, each message was notified twice. With the
// switch on, what those apps send is dropped for as long as Beeper runs.
// Beeper is running when it has a window or, with none, its tray icon.
Singleton {
    id: root

    // The apps, by the name they send or by their .desktop file's.
    readonly property list<string> others: ["vesktop", "discord", "zapzap", "com.rtosta.zapzap", "signal", "signal-desktop"]
    readonly property bool beeperRunning: SystemTray.items.values.some(item => item.id.toLowerCase().startsWith("beeper")) || Hypr.toplevels.values.some(window => window.lastIpcObject?.class?.toLowerCase().startsWith("beeper"))

    function isDouble(notif: Notification): bool {
        if (!GlobalConfig.notifs.beeperOnly || !root.beeperRunning)
            return false;
        return [notif.appName, notif.desktopEntry].some(name => root.others.includes((name ?? "").toLowerCase()));
    }
}
