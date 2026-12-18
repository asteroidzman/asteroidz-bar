pragma Singleton

// The clipboard's keybind end, and nothing else.
//
// This exists because of a mistake worth recording: the IpcHandler started out
// inside modules/Clipboard.qml, which is instantiated ONCE PER BAR. On a second
// monitor quickshell logged
//
//   Handler was registered but will not be used because another handler is
//   registered for target clipboard
//
// and the bind quietly half-worked. The handler that won belonged to one
// particular bar, and the signal it raised was that bar's own -- so the panel
// could only ever open on that monitor, and pressing the bind while looking at
// the other one did nothing at all. A singleton is registered once no matter
// how many bars exist, and its signal reaches every one of them, which is why
// NotificationService owns the `notify` handler rather than the bell pill.
//
// The history itself is the C++ Clipboard singleton; this file does not touch
// it except to pass through the two commands that are not "open the panel".

import Quickshell
import Quickshell.Io
import Asteroidz.Bar
import "."

Singleton {
    id: root

    IpcHandler {
        target: "clipboard"

        // Opens the panel on the focused screen, or closes it; see Popovers.
        function toggle(): string {
            return Popovers.toggle("clipboard");
        }

        function pause(): string {
            Clipboard.paused = !Clipboard.paused;
            return Clipboard.paused ? "paused" : "recording";
        }

        function clear(): string {
            const n = Clipboard.entries.length;
            Clipboard.clear();
            return "cleared " + n;
        }
    }
}
