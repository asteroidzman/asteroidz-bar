// The agents, one row each: where it is, what it is doing, what it last asked,
// and a line to answer it from.
//
// Clicking the top of a row opens it: for an agent in herdr, the tail of its
// terminal, kept fresh while it is open, so you can follow what it says from
// here. The arrow goes to the agent's window. The field under it types into the
// agent without going there -- which is most of the point: "yes, carry on" to
// an agent on another monitor should not cost the window you are working in.
//
// ── why the rows are not sorted by state ────────────────────────────────────
//
// Putting whoever needs you at the top was the obvious order, and it fights
// the field. A Repeater rebuilds its delegates whenever its model array is
// replaced, and with the order derived from state, every event from any agent
// replaced it -- so a half-typed answer vanished, focus and all, because some
// OTHER session had just finished a turn. The rows are therefore held as a
// list of session ids that changes only when an agent arrives or leaves, in
// the order the bar first heard of them; each row reads its own record live.
// The agent that needs you is marked in the accent colour instead.

import QtQuick
import "."

Item {
    id: root

    signal closeRequested()

    implicitWidth: Math.max(Cfg.em(24), Cfg.popoverWidth)
    implicitHeight: col.implicitHeight

    // Newest first.
    property var ids: []
    function syncIds() {
        const a = AgentsService.agents;
        const next = Object.keys(a).sort((x, y) => a[y].started - a[x].started);
        if (next.join("\n") !== ids.join("\n"))
            ids = next;
    }
    Component.onCompleted: syncIds()
    Connections {
        target: AgentsService
        function onAgentsChanged() { root.syncIds(); }
    }

    // An age rather than the clock time the notification centre shows, and
    // for a reason that does not apply there: a notification is an event, and
    // the question is when; an agent is a state, and the question is how long
    // -- "working for 12m" is the thing you want to know about it. The ticking
    // this needs exists only while the panel is open.
    property real now: Date.now()
    Timer {
        interval: 10000
        running: true
        repeat: true
        onTriggered: root.now = Date.now()
    }
    function age(ms) {
        const s = Math.max(0, Math.floor((root.now - ms) / 1000));
        if (s < 60)
            return s + "s";
        if (s < 3600)
            return Math.floor(s / 60) + "m";
        if (s < 86400)
            return Math.floor(s / 3600) + "h";
        return Math.floor(s / 86400) + "d";
    }

    // The open row, by session id, and its output re-read while it is open.
    property string expanded: ""
    Timer {
        interval: 2000
        repeat: true
        running: root.expanded !== ""
        triggeredOnStart: true
        onTriggered: AgentsService.peek(AgentsService.agents[root.expanded])
    }

    readonly property var stateText: ({
        working: "working",
        idle: "idle",
        needs_you: "needs you"
    })

    readonly property color dim:
        Qt.rgba(Cfg.fg.r, Cfg.fg.g, Cfg.fg.b, Cfg.fg.a * 0.6)

    Column {
        id: col
        width: parent.width
        spacing: Cfg.spacing

        Text {
            width: parent.width
            text: AgentsService.count === 1 ? "1 agent"
                                            : AgentsService.count + " agents"
            color: Cfg.fg
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSize
            font.weight: Cfg.fontWeightEmphasis
            font.hintingPreference: Font.PreferFullHinting
        }

        // Scrolls rather than grows, for the reason MpdList does: the popover
        // caps its own height and silently loses what is past the cap.
        Flickable {
            width: parent.width
            height: Math.min(rows.implicitHeight, Cfg.em(24))
            contentWidth: width
            contentHeight: rows.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: rows
                width: parent.width
                spacing: 6

                Repeater {
                    model: root.ids

                    delegate: Rectangle {
                        id: row
                        required property string modelData
                        readonly property var agent:
                            AgentsService.agents[modelData] || null
                        readonly property bool needs:
                            agent !== null && agent.state === "needs_you"

                        width: rows.width
                        height: body.implicitHeight + 12
                        radius: Cfg.themeRadius
                        color: Qt.rgba(1, 1, 1, 0.06)
                        border.width: needs ? 2 : 0
                        border.color: Cfg.focusBg

                        Column {
                            id: body
                            visible: row.agent !== null
                            x: 6
                            y: 6
                            width: parent.width - 12
                            spacing: 4

                            // The part that goes to the window.
                            Item {
                                width: parent.width
                                height: head.implicitHeight
                                         + (msg.visible ? msg.implicitHeight : 0)

                                Row {
                                    id: head
                                    width: parent.width - goTo.width - 6
                                    spacing: 6

                                    Text {
                                        id: folder
                                        width: Math.min(implicitWidth,
                                            head.width - status.width - 12)
                                        elide: Text.ElideRight
                                        text: row.agent
                                            ? AgentsService.folderOf(row.agent) : ""
                                        color: Cfg.fg
                                        font.family: Cfg.fontFamily
                                        font.pointSize: Cfg.fontSizeSmall
                                        font.weight: Cfg.fontWeightEmphasis
                                        font.hintingPreference: Font.PreferFullHinting
                                    }

                                    Text {
                                        width: head.width - folder.width
                                               - status.width - 12
                                        elide: Text.ElideRight
                                        text: row.agent
                                            ? AgentsService.placeOf(row.agent) : ""
                                        color: root.dim
                                        font.family: Cfg.fontFamily
                                        font.pointSize: Cfg.fontSizeSmall
                                        font.weight: Cfg.fontWeight
                                        font.hintingPreference: Font.PreferFullHinting
                                    }

                                    Text {
                                        id: status
                                        text: row.agent
                                            ? (root.stateText[row.agent.state]
                                               || row.agent.state)
                                              + " · " + root.age(row.agent.updated)
                                            : ""
                                        color: row.needs ? Cfg.focusBg : root.dim
                                        font.family: Cfg.fontFamily
                                        font.pointSize: Cfg.fontSizeSmall
                                        font.weight: row.needs ? Cfg.fontWeightEmphasis
                                                               : Cfg.fontWeight
                                        font.hintingPreference: Font.PreferFullHinting
                                    }
                                }

                                Text {
                                    id: msg
                                    anchors.top: head.bottom
                                    width: parent.width
                                    visible: text !== ""
                                    // What it last asked for, else herdr's
                                    // title for the session, which is what it
                                    // is working on.
                                    text: row.agent
                                        ? (row.agent.message || row.agent.title || "")
                                        : ""
                                    elide: Text.ElideRight
                                    color: row.needs ? Cfg.fg : root.dim
                                    font.family: Cfg.fontFamily
                                    font.pointSize: Cfg.fontSizeSmall
                                    font.weight: Cfg.fontWeight
                                    font.hintingPreference: Font.PreferFullHinting
                                }

                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: root.expanded =
                                        root.expanded === row.modelData
                                            ? "" : row.modelData
                                }

                                // Declared after the row's TapHandler so it
                                // takes the click on top of it.
                                Text {
                                    id: goTo
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    text: "↗"
                                    color: Cfg.fg
                                    font.family: Cfg.fontFamily
                                    font.pointSize: Cfg.fontSizeSmall
                                    font.hintingPreference: Font.PreferFullHinting

                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            AgentsService.focus(row.agent);
                                            root.closeRequested();
                                        }
                                    }
                                }
                            }

                            // The tail of its terminal, as herdr renders it --
                            // monospace, because Claude Code draws boxes and
                            // rules that only line up in one.
                            Rectangle {
                                width: parent.width
                                visible: root.expanded === row.modelData
                                         && row.agent !== null
                                         && !!row.agent.herdr_pane
                                height: visible ? out.implicitHeight + 8 : 0
                                radius: Cfg.themeRadius
                                color: Qt.rgba(0, 0, 0, 0.25)
                                clip: true

                                Text {
                                    id: out
                                    x: 4
                                    y: 4
                                    width: parent.width - 8
                                    wrapMode: Text.WrapAnywhere
                                    textFormat: Text.PlainText
                                    text: AgentsService.peekSession === row.modelData
                                        ? AgentsService.peekText : "…"
                                    color: Cfg.fg
                                    font.family: "monospace"
                                    font.pointSize: Cfg.fontSizeSmall
                                }
                            }

                            Field {
                                width: parent.width
                                visible: row.agent !== null
                                         && AgentsService.canType(row.agent)
                                placeholder: "prompt, Enter to send"
                                onCommitted: typed => {
                                    if (AgentsService.send(row.agent, typed))
                                        text = "";
                                }
                            }

                            // Said rather than greyed out: a disabled field
                            // does not tell you what would enable it.
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                visible: text !== ""
                                text: {
                                    if (!row.agent)
                                        return "";
                                    if (AgentsService.sendErrorSession
                                            === row.agent.session_id
                                        && AgentsService.sendError !== "")
                                        return AgentsService.sendError;
                                    if (AgentsService.canType(row.agent))
                                        return "";
                                    return row.agent.kitty_pid > 0
                                        ? "kitty has no remote control socket"
                                          + " (listen_on in kitty.conf)"
                                        : "not running in a kitty window";
                                }
                                color: root.dim
                                font.family: Cfg.fontFamily
                                font.pointSize: Cfg.fontSizeSmall
                                font.weight: Cfg.fontWeight
                                font.hintingPreference: Font.PreferFullHinting
                            }
                        }
                    }
                }
            }
        }
    }
}
