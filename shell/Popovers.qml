pragma Singleton

// One popover on screen, session-wide.
//
// Each bar owns a Popover of its own -- the object cannot be shared, because a
// popup is anchored to the window it belongs to -- so "exactly one popover" is
// a rule someone has to enforce, and nothing did: opening a menu on one
// monitor and then a menu on another left BOTH up, each holding its own
// full-output click catcher and each asking for Exclusive keyboard focus,
// which only one of them can actually have. Escape then closed whichever one
// the compositor happened to favour while the other sat unanswerable.
//
// The rule lives here rather than in each bar comparing state with its
// siblings: a bar announces that it is opening, and every other bar closes.

import Quickshell
import QtQuick
import "."

Singleton {
    id: root

    signal opened(var owner)

    // ── a keybind opening a pill's panel ────────────────────────────────────
    //
    // `qs ipc call notify toggle` and its siblings (clipboard, agents,
    // whatsapp) all mean "that pill's panel, on the screen I am looking at".
    // A key press does not know which screen that is and the compositor cannot
    // pass it -- the bind spawns a command line, and that process has no
    // notion of focus by the time it runs. The shell has it, so it is resolved
    // here, ONCE: with every bar comparing against Compositor.focusedMonitor
    // itself, a moment when focus is unknown opens the panel on every monitor
    // at once.
    //
    // Every pill of that kind hears the signal; the one whose bar is on
    // `monitor` calls showPanel, which is itself a toggle, so pressing the
    // bind twice is open-then-close rather than open-then-open.
    signal toggleRequested(string kind, string monitor)

    function toggle(kind): string {
        const screens = Quickshell.screens;
        // Before the first focus event -- at startup, or on a compositor that
        // never sent one -- somewhere is better than nowhere.
        const mon = Compositor.focusedMonitor
            || (screens && screens.length > 0 ? screens[0].name : "");
        if (mon === "")
            return "no screens";
        root.toggleRequested(kind, mon);
        return mon;
    }
}
