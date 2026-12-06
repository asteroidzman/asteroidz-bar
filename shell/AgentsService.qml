pragma Singleton

// The coding agents running on this machine: which ones, doing what, and where.
//
// Claude Code says what it is doing through hooks, and asteroidz-bar-agent-hook
// is the hook -- it turns each event into a call on the `agents` target below.
// So the bar never asks: it is told when a session starts, when a prompt goes
// in, when one needs a person, when the turn is over, and when the session
// ends. Between those there is nothing to learn, which is why there is no poll
// of anybody's terminal here.
//
// Keyed by session id, the one thing every event carries and nothing reuses.
// Each record holds the state, the last thing the agent asked for, and enough
// about its window to find it again: the kitty process (to find the compositor
// client, and so the monitor and the tag) and the kitty window id plus kitty's
// remote-control address (to type into that exact window, not merely the
// focused one in that kitty).
//
// ── herdr ───────────────────────────────────────────────────────────────────
//
// Sessions run inside herdr (a terminal multiplexer for agents) are not in any
// kitty window of their own: herdr's server outlives the kitty it was started
// from, so the hook finds no kitty above them and kitty remote control has
// nothing to type into. herdr can do all of it instead -- it knows every agent
// pane, its status and its session id, and `herdr agent prompt` submits text to
// one. So when herdr is installed it is polled for its agent list (its events
// are per pane, so there is no single stream to subscribe to), its agents are
// merged into the same records by session id, and prompting, focusing and
// reading output go through herdr for any record that has a pane.
//
// ── surviving a restart ─────────────────────────────────────────────────────
//
// The list is written to $XDG_STATE_HOME/asteroidz-bar/agents.json, beside the
// reminders plugin's state. Without it a bar restart -- a config edit, an
// upgrade -- would forget every agent until each happened to send its next
// event, and an idle one waiting for its next prompt sends nothing at all.
//
// What comes back is checked before it is believed. A record whose agent died
// while the bar was down never got its SessionEnd, so on load, and once a
// minute after, every recorded pid is looked up and the records whose process
// is gone -- or is no longer the program it was -- are dropped. The minute is
// for the same reason: closing a kitty window kills claude without the hook
// ever running, and a list that keeps a closed window forever is a list nobody
// can trust.

import Quickshell
import Quickshell.Io
import QtQuick
import "."

Singleton {
    id: root

    // session id -> { session_id, started, cwd, state, message, claude_pid,
    //                 kitty_pid, kitty_window_id, listen_on, updated,
    //                 herdr_pane, title }
    property var agents: ({})

    readonly property int count: Object.keys(agents).length
    readonly property bool needsYou:
        Object.values(agents).some(a => a.state === "needs_you")

    // A new object rather than a mutation, for the reason Frecency gives: a
    // binding reading `agents` does not see a change to the object it already
    // holds.
    function put(sessionId, record) {
        const next = Object.assign({}, agents);
        if (record)
            next[sessionId] = record;
        else
            delete next[sessionId];
        agents = next;
        writer.setText(JSON.stringify(agents));
    }

    function report(sessionId, state, cwd, message, claudePid, kittyPid,
                    windowId, listenOn) {
        const old = agents[sessionId] || {};
        // Over the old record, not instead of it: herdr's fields are not the
        // hook's to forget.
        put(sessionId, Object.assign({}, old, {
            session_id: sessionId,
            // When the bar first heard of it, which is what the panel orders
            // by -- see the note there on why it is not ordered by state.
            started: old.started || Date.now(),
            cwd: cwd || old.cwd || "",
            state: state,
            // Kept past the moment it was asked: "what did it last want" is
            // still the useful line once it has gone back to work, and the
            // state beside it says whether it is still waiting.
            message: message || old.message || "",
            claude_pid: claudePid,
            kitty_pid: kittyPid,
            kitty_window_id: windowId,
            listen_on: listenOn,
            updated: Date.now()
        }));
    }

    // ── where ───────────────────────────────────────────────────────────────

    function folderOf(a) {
        const p = String(a.cwd || "").replace(/\/+$/, "");
        return p.slice(p.lastIndexOf("/") + 1) || p || "?";
    }

    // The compositor client the agent's kitty owns. By pid, which is what both
    // sides know: the hook found kitty's pid in /proc, and every client in
    // `all-clients` carries its own. One kitty process per window is what this
    // desktop runs; a single-instance kitty with several windows would match
    // its first.
    function clientOf(a) {
        void Compositor.generation;
        if (!a.kitty_pid)
            return null;
        for (const c of Compositor.clients)
            if (c.pid === a.kitty_pid)
                return c;
        return null;
    }

    // "DP-1 · 3": the monitor and the tag, which is how you would go and find
    // the window by hand.
    function placeOf(a) {
        if (a.herdr_pane)
            return "herdr " + a.herdr_pane;
        const c = clientOf(a);
        if (!c)
            return "";
        const tags = (c.tags || []).join(",");
        return tags !== "" ? c.monitor + " · " + tags : c.monitor;
    }

    function canType(a) {
        return !!a.herdr_pane || (a.listen_on !== "" && a.kitty_window_id > 0);
    }

    // Focus the window, and inside kitty the tab and split it is in.
    //
    // The compositor's half alone puts the right kitty in front, still showing
    // whichever tab was last used in it; kitty's half alone selects the right
    // tab in a window that may be on another tag. Each is a no-op where the
    // other would have been enough.
    function focus(a) {
        if (a.herdr_pane) {
            herdrFocus.pane = a.herdr_pane;
            herdrFocus.running = true;
            return;
        }
        const c = clientOf(a);
        if (c)
            Ipc.dispatch("dispatch client," + c.id + ",focus_id");
        if (canType(a))
            Quickshell.execDetached(["kitty", "@", "--to", a.listen_on,
                "focus-window", "--match", "id:" + a.kitty_window_id]);
    }

    // ── typing into it ──────────────────────────────────────────────────────
    //
    // kitty remote control, to the agent's own window by id -- so it lands in
    // that session even when the kitty holds several, and even when it is not
    // the focused one.
    //
    // Two sends, the text and then the Enter. As one string the carriage return
    // would arrive inside the same paste as the text, and a newline inside a
    // paste is a line break in Claude Code's prompt, not a submit. The pause
    // between them is the same thing from the other side: an Enter arriving in
    // the same read as the paste can be taken as part of it.
    //
    // The text goes through send-text's escape parsing, so its backslashes are
    // doubled to arrive as typed; the `\r` of the second send is that same
    // parsing producing a carriage return.
    property string sendError: ""
    property string sendErrorSession: ""

    function send(a, text) {
        if (!canType(a) || text === "" || sender.running)
            return false;
        sendError = "";
        sender.session = a.session_id;
        // herdr submits the prompt itself, Enter included, and takes the text
        // as one literal argument.
        if (a.herdr_pane) {
            sender.command = ["herdr", "agent", "prompt", a.herdr_pane, text];
            sender.running = true;
            return true;
        }
        sender.command = ["sh", "-c",
            "kitty @ --to \"$1\" send-text --match \"id:$2\" "
            + "--bracketed-paste auto -- \"$3\" && sleep 0.1 && "
            + "kitty @ --to \"$1\" send-text --match \"id:$2\" -- '\\r'",
            "sh", a.listen_on, String(a.kitty_window_id),
            text.replace(/\\/g, "\\\\")];
        sender.running = true;
        return true;
    }

    Process {
        id: sender
        property string session: ""
        stderr: StdioCollector { id: senderErr }
        // kitty answers a refused or unreachable socket with a nonzero exit and
        // a line on stderr, which is the hint worth showing: nearly always
        // remote control not being enabled in kitty.conf.
        onExited: code => {
            if (code !== 0) {
                root.sendErrorSession = session;
                root.sendError = senderErr.text.trim().split("\n").pop()
                    || (command[0] + " exited " + code);
            }
        }
    }

    // ── herdr's agents ──────────────────────────────────────────────────────

    function herdrState(status) {
        if (status === "working")
            return "working";
        if (status === "blocked")
            return "needs_you";
        return "idle";
    }

    Process {
        id: herdrList
        command: ["herdr", "agent", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list;
                try {
                    list = JSON.parse(text).result.agents;
                } catch (e) {
                    return;
                }
                const next = Object.assign({}, root.agents);
                const seen = {};
                for (const h of list) {
                    const id = (h.agent_session && h.agent_session.value)
                        || ("herdr:" + h.pane_id);
                    seen[id] = true;
                    const old = next[id] || {};
                    const state = root.herdrState(h.agent_status);
                    next[id] = Object.assign({}, old, {
                        session_id: id,
                        started: old.started || Date.now(),
                        cwd: old.cwd || h.cwd || "",
                        state: state,
                        message: old.message || "",
                        claude_pid: old.claude_pid || 0,
                        kitty_pid: old.kitty_pid || 0,
                        kitty_window_id: old.kitty_window_id || 0,
                        listen_on: old.listen_on || "",
                        herdr_pane: h.pane_id,
                        title: h.terminal_title_stripped || "",
                        updated: state === old.state && old.updated
                            ? old.updated : Date.now()
                    });
                }
                // A pane herdr no longer lists is an agent that is gone, even
                // if its SessionEnd never ran.
                for (const id in next)
                    if (next[id].herdr_pane && !seen[id])
                        delete next[id];
                const json = JSON.stringify(next);
                if (json !== JSON.stringify(root.agents)) {
                    root.agents = next;
                    writer.setText(json);
                }
            }
        }
        // Not installed, or its server not running: ask again rarely.
        onExited: code => herdrTimer.interval = code === 0 ? 2000 : 30000
    }

    Timer {
        id: herdrTimer
        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!herdrList.running) herdrList.running = true
    }

    // Going to a herdr agent is two steps: select its pane in herdr, and bring
    // up the kitty window the herdr client is attached in. That window is
    // found the way the hook finds kitty -- up the parent chain, from the
    // client process this time -- with one `ps` instead of /proc reads.
    Process {
        id: herdrFocus
        property string pane: ""
        command: ["ps", "-eo", "pid=,ppid=,comm=,args="]
        stdout: StdioCollector {
            onStreamFinished: {
                const procs = {};
                const clients = [];
                for (const line of text.split("\n")) {
                    const m = line.trim().match(/^(\d+)\s+(\d+)\s+(\S+)\s*(.*)$/);
                    if (!m)
                        continue;
                    procs[m[1]] = { ppid: m[2], comm: m[3] };
                    if (m[3] === "herdr" && !/\bserver\b/.test(m[4]))
                        clients.push(m[1]);
                }
                for (const pid of clients) {
                    let p = procs[pid];
                    let cur = pid;
                    while (p && p.comm !== "kitty" && cur !== "1") {
                        cur = p.ppid;
                        p = procs[cur];
                    }
                    if (!p)
                        continue;
                    void Compositor.generation;
                    for (const c of Compositor.clients)
                        if (String(c.pid) === cur)
                            Ipc.dispatch("dispatch client," + c.id + ",focus_id");
                    break;
                }
                Quickshell.execDetached(["herdr", "agent", "focus",
                                         herdrFocus.pane]);
            }
        }
    }

    // The tail of an agent's terminal, for the panel to show what it is
    // saying without going there. One read at a time, for one session.
    property string peekSession: ""
    property string peekText: ""

    function peek(a) {
        if (!a || !a.herdr_pane || herdrRead.running)
            return;
        herdrRead.session = a.session_id;
        herdrRead.command = ["herdr", "agent", "read", a.herdr_pane,
                             "--source", "recent", "--lines", "16"];
        herdrRead.running = true;
    }

    Process {
        id: herdrRead
        property string session: ""
        stdout: StdioCollector {
            onStreamFinished: {
                root.peekSession = herdrRead.session;
                root.peekText = text.replace(/\s+$/, "");
            }
        }
    }

    // ── pruning the dead ────────────────────────────────────────────────────
    //
    // One `ps` for every recorded pid, rather than a file read per agent: it
    // prints the ones that exist, with their command name, and stays silent
    // about the rest. The name is checked as well as the pid because pids are
    // reused, and a record that outlived its claude by a day could otherwise be
    // kept alive by whatever now has the number.
    function prune() {
        if (pruner.running)
            return;
        const pids = [];
        for (const id in agents) {
            const a = agents[id];
            if (a.claude_pid > 0)
                pids.push(a.claude_pid);
            else if (a.kitty_pid > 0)
                pids.push(a.kitty_pid);
        }
        if (pids.length === 0)
            return;
        pruner.command = ["ps", "-o", "pid=,comm=", "-p", pids.join(",")];
        pruner.running = true;
    }

    Process {
        id: pruner
        stdout: StdioCollector {
            onStreamFinished: {
                const alive = {};
                for (const line of text.split("\n")) {
                    const f = line.trim().split(/\s+/);
                    if (f.length === 2)
                        alive[f[0]] = f[1];
                }
                const next = {};
                let dropped = false;
                for (const id in root.agents) {
                    const a = root.agents[id];
                    // A record with neither pid is one the hook could not place
                    // at all; there is nothing to check it against, so it stays
                    // until its own SessionEnd.
                    const keep = a.claude_pid > 0
                        ? alive[a.claude_pid] === "claude"
                        : a.kitty_pid > 0 ? alive[a.kitty_pid] === "kitty"
                        : true;
                    if (keep)
                        next[id] = a;
                    else
                        dropped = true;
                }
                if (dropped) {
                    root.agents = next;
                    writer.setText(JSON.stringify(next));
                }
            }
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.count > 0
        onTriggered: root.prune()
    }

    // ── on disk ─────────────────────────────────────────────────────────────

    readonly property string path:
        (Quickshell.env("XDG_STATE_HOME")
         || (Quickshell.env("HOME") + "/.local/state"))
        + "/asteroidz-bar/agents.json"

    FileView {
        id: reader
        path: root.path
        preload: true
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object")
                    root.agents = parsed;
            } catch (e) {
                // A corrupt file costs the list until each agent's next event,
                // which is not worth a warning.
            }
            root.prune();
        }
    }

    FileView {
        id: writer
        path: root.path
        preload: false
        atomicWrites: true
        printErrors: false
    }

    // ── the keybind and the hook ────────────────────────────────────────────

    // Every bar hears this; exactly one acts on it. See ClipboardService for
    // why the handler is here and not in the pill.
    signal toggleRequested(string monitor)

    IpcHandler {
        target: "agents"

        // What the hook calls, once per event. Pids and the window id are 0
        // when the hook could not find them, and listenOn is empty when kitty
        // has no remote-control socket -- the panel then says so instead of
        // offering a field that cannot send.
        function report(session: string, state: string, cwd: string,
                        message: string, claudePid: int, kittyPid: int,
                        windowId: int, listenOn: string): string {
            if (session === "")
                return "no session";
            if (["working", "idle", "needs_you"].indexOf(state) < 0)
                return "unknown state " + state;
            root.report(session, state, cwd, message, claudePid, kittyPid,
                        windowId, listenOn);
            return state;
        }

        function end(session: string): string {
            if (!root.agents[session])
                return "unknown";
            root.put(session, null);
            return "ended";
        }

        function list(): string {
            return JSON.stringify(Object.values(root.agents));
        }

        // The panel's two actions, by session id, for a script or a bind
        // that already knows which agent it means.
        function send(session: string, text: string): string {
            const a = root.agents[session];
            if (!a)
                return "unknown";
            if (!root.canType(a))
                return "no kitty remote control for this agent";
            return root.send(a, text) ? "sent" : "busy";
        }

        function focus(session: string): string {
            const a = root.agents[session];
            if (!a)
                return "unknown";
            root.focus(a);
            return "focused";
        }

        function toggle(): string {
            const mon = Compositor.focusedMonitor
                || (Quickshell.screens.length > 0 ? Quickshell.screens[0].name
                                                  : "");
            if (mon === "")
                return "no screens";
            root.toggleRequested(mon);
            return mon;
        }
    }
}
