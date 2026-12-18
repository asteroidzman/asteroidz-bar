// WhatsApp: the unread count, and the chats behind a click.
//
// The data comes from matrix-service -- see WhatsAppService.qml -- and the
// pill takes the stance the MPD pill takes about its daemon: present while the
// service is, absent while it is not. A button that opens a panel saying
// "matrix-service is not running" is worse than no button, and the service not
// being up yet is ordinary for the first seconds of a session. It reappears by
// itself once the socket does.

import Quickshell
import QtQuick
import ".."

Pill {
    id: root

    property var bar: null

    readonly property int unread: WhatsAppService.unread

    shown: WhatsAppService.running

    icons: ["asteroidz-bar/whatsapp.svg"]

    // The accent when something is waiting, as the bell does it -- the glyph
    // carries the state and the pill is never filled, so the tint stays
    // legible against the panel rather than vanishing into an accent slab.
    //
    // Dimmed while the service is up but its Matrix session is not: the count
    // may be stale, and a full-strength icon would claim otherwise.
    iconTint: unread > 0 ? Cfg.focusBg
            : WhatsAppService.online ? Cfg.fg
            : Qt.rgba(Cfg.fg.r, Cfg.fg.g, Cfg.fg.b, Cfg.fg.a * 0.45)

    // The number, once there is one. Not a zero: an icon alone already says
    // "nothing new", and a 0 beside it would be a label that never helps.
    text: unread > 0 ? String(unread) : ""
    paddingX: unread > 0 ? Cfg.pillPadding : 0

    onClicked: button => {
        if (button === Qt.LeftButton && bar)
            bar.showPanel(root, panel);
    }

    // The keybind's end of `ipc call whatsapp toggle` -- see the service.
    Connections {
        target: Popovers
        function onToggleRequested(kind, monitor) {
            if (kind === "whatsapp" && root.bar && root.bar.screenName === monitor)
                root.bar.showPanel(root, panel);
        }
    }

    // `bar` resolves in this Component rather than inside the panel's file: a
    // Component captures the scope it is DECLARED in. The same arrangement the
    // MPD pill and the notification centre use.
    Component {
        id: panel
        WhatsAppPanel {
            onCloseRequested: root.bar.closeMenu()
        }
    }
}
