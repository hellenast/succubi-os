#!/usr/bin/env python3
"""A tray icon with a menu, for the tray menu's test (tests/tray-menu.nix).

tray.py ID: an icon called ID, with a menu whose last entry, "Quit", ends
the program.

tray.py ID MARK HOW: the same, and once the file MARK is there (the shell
makes it when it has the menu open) what the menu shows goes away, the way
HOW says:

  rebuilt  most of the entries are taken out, a second apart, as a
           program does that rebuilds its menu; then the program ends
  killed   the program is gone at once, with nothing said to anyone
"""
import os
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
from gi.repository import AyatanaAppIndicator3 as AppIndicator  # noqa: E402
from gi.repository import GLib, Gtk  # noqa: E402

name = sys.argv[1]
mark, how = (sys.argv[2], sys.argv[3]) if len(sys.argv) > 3 else (None, None)

indicator = AppIndicator.Indicator.new(name, "application-x-executable", AppIndicator.IndicatorCategory.APPLICATION_STATUS)
indicator.set_status(AppIndicator.IndicatorStatus.ACTIVE)

menu = Gtk.Menu()
entries = [
    Gtk.MenuItem(label="One"),
    Gtk.MenuItem(label="Two"),
    Gtk.SeparatorMenuItem(),
    Gtk.MenuItem(label="Three"),
    Gtk.MenuItem(label="Quit"),
]
inside = Gtk.Menu()
inside.append(Gtk.MenuItem(label="Inside"))
entries[1].set_submenu(inside)
entries[-1].connect("activate", lambda _entry: Gtk.main_quit())
for entry in entries:
    menu.append(entry)
menu.show_all()
indicator.set_menu(menu)

ticks = 0


def tick() -> bool:
    global ticks
    if mark is None or not os.path.exists(mark):
        return True
    if how == "killed":
        os._exit(0)
    ticks += 1
    if ticks in (1, 3, 5):
        # An entry at a time: the menu the shell shows changes under it.
        menu.remove(entries.pop(0))
    elif ticks == 8:
        Gtk.main_quit()
        return False
    return True


GLib.timeout_add(500, tick)
Gtk.main()
