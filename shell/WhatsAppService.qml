pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import "."

Singleton {
    id: root

    readonly property bool running: client.running
    property bool needsPairing: false
    property string qr: ""
    property int nextId: 0
    property var pending: ({})

    Timer {
        id: restart
        interval: 5000
        onTriggered: client.running = true
    }

    Process {
        id: client
        command: ["asteroidz-whatsapp"]
        stdinEnabled: true
        running: true
        stdout: SplitParser {
            onRead: line => root.onEvent(JSON.parse(line))
        }
        onExited: {
            root.online = false;
            root.qr = "";
            root.pending = ({});
            root.mediaPending = ({});
            root.loadingOlder = false;
            restart.restart();
        }
    }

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

    function onEvent(ev) {
        if (ev.id !== undefined) {
            const callback = pending[ev.id];
            delete pending[ev.id];
            if (callback)
                callback(ev);
        } else if (ev.type === "reset" || ev.pair) {
            root.open("");
            root.chats = [];
            root.media = ({});
            root.online = false;
            root.needsPairing = !!ev.pair;
        } else if (ev.type === "cleared") {
            if (root.room === ev.room_id) {
                root.open("");
                root.media = ({});
            }
        } else if (ev.type === "older" && ev.room_id === root.room) {
            historyTimeout.stop();
            root.atStart = false;
            root.loadOlder();
        } else if (ev.type === "history") {
            if (root.viewers && root.room)
                root.open(root.room);
        } else if (ev.type === "state") {
            root.qr = ev.qr || "";
            root.online = !!ev.connected;
            root.userId = ev.user_id || "";
            if (root.online && root.viewers && root.room)
                root.open(root.room);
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
    readonly property bool waitingForPhone: historyTimeout.running

    Timer {
        id: historyTimeout
        interval: 30000
    }

    function requestOlder() {
        if (!online || !room || waitingForPhone || !messages.count)
            return;
        historyTimeout.restart();
        const chat = room;
        request({ cmd: "older", room_id: chat }, r => {
            if (r.type === "error" && root.room === chat)
                historyTimeout.stop();
        });
    }

    // How many messages a page is. Enough to fill the view and some, so the
    // first scroll up is already into history rather than into a fetch.
    readonly property int pageSize: 50

    // Roles must be ONE type per role for a ListModel, and the protocol sends
    // null for an absent mediaId or reply. Normalised on the way in, so every row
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
            mediaId: m.mediaId || "",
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
        if (!running)
            return;
        obj.id = ++nextId;
        if (done)
            pending[obj.id] = done;
        client.write(JSON.stringify(obj) + "\n");
    }

    function open(roomId) {
        historyTimeout.stop();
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
    // Reassigned rather than mutated, because a property holding a JS object
    // does not notify when a key is added to it -- the image waiting on the
    // answer would never see it arrive.
    property var media: ({})
    property var mediaPending: ({})

    function fetchMedia(mediaId) {
        if (mediaId === "" || media[mediaId] !== undefined || mediaPending[mediaId])
            return;
        mediaPending[mediaId] = true;
        request({ cmd: "media", mediaId: mediaId }, r => {
            delete root.mediaPending[mediaId];
            if (r.type !== "media")
                return;
            const next = Object.assign({}, root.media);
            next[mediaId] = r.path;
            root.media = next;
        });
    }

    // ── the keybind ─────────────────────────────────────────────────────────
    //
    // `qs ipc call whatsapp toggle`, the same shape as `notify toggle`; see
    // Popovers.
    //
    // It exists only while the pill does -- the pill is what constructs this
    // singleton -- which is right: with no pill there is nothing to open the
    // panel under.
    IpcHandler {
        target: "whatsapp"

        function toggle(): string {
            return Popovers.toggle("whatsapp");
        }
    }
}
