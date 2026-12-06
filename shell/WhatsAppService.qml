pragma Singleton

// WhatsApp, as the Matrix client sees it.
//
// The chats are bridged into Matrix, and the Matrix client (matrix-rust) runs
// a background process that holds the session -- the sync loop, the crypto
// store, the media cache -- and serves the bridged chats on a socket. That
// split is deliberate: a Matrix session is minutes of state to build and a
// shell is restarted on every config edit, so the shell is a CLIENT of the
// session rather than the owner of one.
//
// The protocol is the compositor's shape, which is why this goes through
// Ipc.qml with a different path instead of a socket of its own: one JSON line
// in; `watch` streams, everything else answers one line and hangs up. Ipc
// already knows how to rebuild a Socket whose connect failed -- a failed
// attempt is terminal per Socket object, see the long note there -- and
// matrix-service not running yet is the ordinary case at login, not an error.
//
// What arrives on the watch:
//   {"type":"state","connected":bool,"user_id":str}
//   {"type":"chats","chats":[...]}            the full list, newest first
//   {"type":"message","room_id":..,"message":{...}}   new, or an edit of one
//   {"type":"redacted","room_id":..,"event_id":..}
// and the one-shot commands are `messages`, `send`, `mark_read` and `media`.

import Quickshell
import Quickshell.Io
import QtQuick
import "."

Singleton {
    id: root

    // Under XDG_RUNTIME_DIR for the reason MPD's socket is: it is already
    // scoped to this user, and a chat history is not something anything else
    // on the machine should be able to dial.
    readonly property string socketPath:
        (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000")
        + "/matrix-service.sock"

    // ── the subscription ────────────────────────────────────────────────────
    //
    // Opened once, for the life of the shell. The server replays the full
    // state and chat list on every (re)subscribe, so a restart of the service
    // converges without this having to know it happened.
    property var watcher: null

    // Whether the SOCKET is up -- the service is running. Not the same as
    // `online`, which is whether the service itself has a working Matrix
    // session: it can be running and still be logging in, or offline.
    readonly property bool running:
        watcher !== null && watcher.sock !== null && watcher.sock.connected

    property bool online: false
    property string userId: ""
    property var chats: []

    // What the pill shows. Summed here rather than asked for, because the
    // chat list already carries it and a second number from the server could
    // only ever disagree with the list drawn under it.
    readonly property int unread: {
        let n = 0;
        for (const c of chats)
            n += c.unread || 0;
        return n;
    }

    Component.onCompleted: {
        root.watcher = Ipc.watch(JSON.stringify({ cmd: "watch" }),
                                 ev => root.onEvent(ev), root.socketPath);
    }

    function onEvent(ev) {
        if (ev.type === "state") {
            root.online = !!ev.connected;
            root.userId = ev.user_id || "";
            // A new connection. Anything that was being fetched on the old
            // one may never be answered, so forget that it was asked: the
            // next delegate that wants it asks again.
            root.mediaPending = ({});
        } else if (ev.type === "chats") {
            root.chats = ev.chats || [];
        } else if (ev.type === "message") {
            if (ev.room_id !== root.room || !ev.message)
                return;
            // Read as it arrives, but only if somebody is LOOKING. A chat left
            // selected in a closed panel is not a chat being read, and marking
            // it would quietly swallow the very messages the pill exists to
            // point at. Only for a NEW message: an edit of one already shown
            // adds nothing unread.
            if (root.put(ev.message) && root.viewers > 0 && !ev.message.own)
                root.markRead(root.room);
        } else if (ev.type === "redacted") {
            if (ev.room_id !== root.room)
                return;
            const i = root.indexOf(ev.event_id);
            if (i >= 0)
                messages.remove(i);
        }
    }

    // ── the open chat ───────────────────────────────────────────────────────
    //
    // Kept HERE rather than in the panel, because the panel is built each time
    // it opens and thrown away when it closes, while live messages for the
    // chat arrive on this singleton's subscription either way. Keeping it here
    // is also what makes reopening the panel land on the chat you left.
    property string room: ""

    // How many panels are showing. A count, not a flag: with a bar per screen
    // a panel opening on one can be constructed before the one it replaced on
    // another is destroyed, and a flag would be cleared by the wrong one.
    property int viewers: 0

    // The loaded slice of the open chat, oldest first.
    //
    // A ListModel rather than the plain arrays everything else here uses,
    // because this list is edited in the MIDDLE and at the TOP: older pages
    // are inserted above what is on screen, edits replace a row, redactions
    // remove one. A ListView handed a fresh array resets to its start on every
    // assignment, so scrolling up to load history would throw you back to the
    // newest message each time a page landed.
    readonly property ListModel messages: ListModel {}

    // Whether the oldest message of the chat has been loaded.
    property bool atStart: false
    property bool loadingOlder: false

    // How many messages a page is. Enough to fill the view and some, so the
    // first scroll up is already into history rather than into a fetch.
    readonly property int pageSize: 50

    // Roles must be ONE type per role for a ListModel, and the protocol sends
    // null for an absent mxc or reply. Normalised on the way in, so every row
    // has the same shape whichever arrived first.
    function norm(m) {
        return {
            event_id: m.event_id || "",
            sender: m.sender || "",
            sender_name: m.sender_name || m.sender || "",
            own: !!m.own,
            ts: m.ts || 0,
            body: m.body || "",
            kind: m.kind || "text",
            mxc: m.mxc || "",
            reply_to: m.reply_to || "",
            edited: !!m.edited
        };
    }

    function indexOf(eventId) {
        for (let i = 0; i < messages.count; i++)
            if (messages.get(i).event_id === eventId)
                return i;
        return -1;
    }

    // A new message, or a new version of one already shown: an edit keeps its
    // event_id, so it replaces the row in place rather than arriving as a
    // second copy at the bottom. True when the message is new.
    function put(m) {
        const i = indexOf(m.event_id);
        if (i >= 0) {
            messages.set(i, norm(m));
            return false;
        }
        messages.append(norm(m));
        return true;
    }

    function request(obj, done) {
        Ipc.request(JSON.stringify(obj), done || null, root.socketPath);
    }

    function open(roomId) {
        root.room = roomId;
        messages.clear();
        root.atStart = false;
        root.loadingOlder = false;
        if (roomId === "")
            return;
        request({ cmd: "messages", room_id: roomId, limit: root.pageSize,
                  before: null }, r => {
            // Answers for a chat that is no longer open are dropped: two quick
            // clicks would otherwise draw the first chat's history under the
            // second chat's name.
            if (r.type !== "messages" || r.room_id !== root.room)
                return;
            messages.clear();
            for (const m of r.messages || [])
                messages.append(root.norm(m));
            root.atStart = !!r.end;
        });
        markRead(roomId);
    }

    function loadOlder() {
        if (root.room === "" || root.atStart || root.loadingOlder
            || messages.count === 0)
            return;
        root.loadingOlder = true;
        const roomId = root.room;
        request({ cmd: "messages", room_id: roomId, limit: root.pageSize,
                  before: messages.get(0).event_id }, r => {
            if (roomId !== root.room)
                return;
            root.loadingOlder = false;
            if (r.type !== "messages")
                return;
            const older = r.messages || [];
            // Inserted from the newest backwards, each at the top, so the page
            // ends up in order above what was already there -- and anything
            // that arrived live in the meantime and is already shown is not
            // shown twice.
            let added = 0;
            for (let i = older.length - 1; i >= 0; i--) {
                if (root.indexOf(older[i].event_id) < 0) {
                    messages.insert(0, root.norm(older[i]));
                    added++;
                }
            }
            root.atStart = !!r.end;
            root.olderInserted(added);
        });
    }

    // So the view can keep its place. The rows went in at the very top, which
    // is exactly where the view was looking when it asked for them, and a
    // ListView does not shift its position for an insert at the first visible
    // index -- it just shows the new rows, and the reader is thrown fifty
    // messages back in time.
    signal olderInserted(int count)

    function markRead(roomId) {
        request({ cmd: "mark_read", room_id: roomId });
    }

    // `done(ok, error)`. Not called at all if the service is not there to
    // answer -- the caller keeps what was typed, which is the right outcome
    // for a message that was not sent.
    function send(body, done) {
        request({ cmd: "send", room_id: root.room, body: body }, r => {
            done(r.type === "ok", r.error || "");
        });
    }

    // ── media ───────────────────────────────────────────────────────────────
    //
    // An mxc:// URI is resolved by the service into a file it has downloaded,
    // and remembered here for the life of the shell: the same image is drawn
    // again every time a chat is reopened, and asking for it again would cost
    // a round trip for a path that does not change.
    //
    // Reassigned rather than mutated, because a property holding a JS object
    // does not notify when a key is added to it -- the image waiting on the
    // answer would never see it arrive.
    property var media: ({})
    property var mediaPending: ({})

    function fetchMedia(mxc) {
        if (mxc === "" || media[mxc] !== undefined || mediaPending[mxc])
            return;
        mediaPending[mxc] = true;
        request({ cmd: "media", mxc: mxc }, r => {
            if (r.type !== "media")
                return;
            const next = Object.assign({}, root.media);
            next[mxc] = r.path;
            root.media = next;
        });
    }

    // ── the keybind ─────────────────────────────────────────────────────────
    //
    // `qs ipc call whatsapp toggle`, the same shape as `notify toggle` and
    // resolved the same way: the service picks the focused bar's monitor once,
    // and every pill compares against it, so exactly one of them opens.
    //
    // It exists only while the pill does -- the pill is what constructs this
    // singleton -- which is right: with no pill there is nothing to open the
    // panel under.
    signal toggleRequested(string monitor)

    IpcHandler {
        target: "whatsapp"

        function toggle(): string {
            const mon = NotificationService.focusedBarMonitor();
            if (mon === "")
                return "no screens";
            root.toggleRequested(mon);
            return mon;
        }
    }
}
