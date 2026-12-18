// The agents pill: how many coding agents are running, and whether one of
// them is waiting on you.
//
// Present only while there are agents, the call Mpd and Clipboard make about
// their own backends: a pill that opens a panel saying "no agents" is worse
// than an absent one.
//
// The number is the count of sessions, not of the ones needing you. That one
// is a yes or no -- the whole pill turns the accent colour -- and what you want
// from the number is "how many have I got going", which is also what tells you
// the pill is alive while every one of them is quietly working.

import Quickshell
import QtQuick
import ".."

Pill {
    id: root

    property var bar: null

    shown: AgentsService.count > 0

    icons: ["asteroidz-bar/agents.svg"]
    // The glyph and the number both, rather than a filled pill: the bell
    // learned that an accent-tinted icon on an accent fill is an icon that
    // vanishes exactly when it matters.
    iconTint: AgentsService.needsYou ? Cfg.focusBg : Cfg.fg
    fg: AgentsService.needsYou ? Cfg.focusBg : Cfg.fg

    text: String(AgentsService.count)

    onClicked: button => {
        if (button === Qt.LeftButton && bar)
            bar.showPanel(root, panel);
    }

    Connections {
        target: Popovers
        function onToggleRequested(kind, monitor) {
            if (kind === "agents" && root.bar && root.bar.screenName === monitor)
                root.bar.showPanel(root, panel);
        }
    }

    // Declared here so `bar` resolves; see Mpd.qml.
    Component {
        id: panel
        AgentsPanel {
            onCloseRequested: bar.closeMenu()
        }
    }
}
