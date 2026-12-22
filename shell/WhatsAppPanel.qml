// The chats, and one of them open: the WhatsApp pill's panel.
//
// Two columns rather than a list that is replaced by a conversation, because
// what this is FOR is answering one message and glancing at the rest -- the
// unread badges stay in view while a reply is typed, and switching chats is
// one click instead of a back button and a hunt.
//
// Everything stateful lives in WhatsAppService: this panel is built each time
// the popover opens and destroyed when it closes, while the open chat and its
// messages have to survive that and keep receiving live updates.

import Quickshell
import QtQuick
import Qt5Compat.GraphicalEffects
import "."

Item {
    id: root

    signal closeRequested()

    // Wide, and tall for a popover: a conversation is read in lines of text,
    // and a chat list beside it needs room for a name and a preview. Fixed
    // rather than grown from the content, because the content is a scrolling
    // history whose natural height is "all of it".
    implicitWidth: Cfg.em(36)
    implicitHeight: Cfg.em(24)

    readonly property var chat: {
        for (const c of WhatsAppService.chats)
            if (c.room_id === WhatsAppService.room)
                return c;
        return null;
    }

    readonly property color dim: Qt.rgba(Cfg.fg.r, Cfg.fg.g, Cfg.fg.b,
                                         Cfg.fg.a * 0.6)

    // An open panel is a reader. Reopening also re-fetches the chat that was
    // left open, which is what marks it read -- whatever arrived while the
    // panel was closed was not seen, and must not have been marked then.
    Component.onCompleted: {
        WhatsAppService.viewers++;
        if (WhatsAppService.room !== "")
            WhatsAppService.open(WhatsAppService.room);
    }
    Component.onDestruction: WhatsAppService.viewers--

    // Today as a time, this week as a day, anything older as a date: the
    // question a chat list answers is "how recent", and a full timestamp is
    // three times the width to say the same thing.
    function when(ts) {
        if (!ts)
            return "";
        const d = new Date(ts);
        const now = new Date();
        if (d.toDateString() === now.toDateString())
            return Qt.formatDateTime(d, "HH:mm");
        if (now - d < 6 * 86400000)
            return Qt.formatDateTime(d, "ddd");
        return Qt.formatDateTime(d, "d MMM");
    }

    // A message's time, with the day in front once it is not today's -- a
    // bare 17:25 under something from last week reads as this afternoon.
    function stamp(ts) {
        const d = new Date(ts);
        const t = Qt.formatDateTime(d, "HH:mm");
        return d.toDateString() === new Date().toDateString()
            ? t : when(ts) + " " + t;
    }

    // ── the header ──────────────────────────────────────────────────────────
    Item {
        id: heading
        width: parent.width
        height: Math.max(28, Math.round(Cfg.fontPixelSize * 1.6))

        Text {
            id: title
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "WhatsApp"
            color: Cfg.fg
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSize
            font.weight: Cfg.fontWeightEmphasis
            font.hintingPreference: Font.PreferFullHinting
        }

        // What state the session is in, because the panel can be open while
        // it changes underneath -- and a reply typed into a service that is
        // gone should not look like one that is about to be sent.
        Text {
            anchors.left: title.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
            textFormat: Text.PlainText
            text: !WhatsAppService.running ? "WhatsApp client unavailable"
                : WhatsAppService.qr ? "Scan to link"
                : WhatsAppService.needsPairing ? "Not linked"
                : !WhatsAppService.online ? "offline"
                : WhatsAppService.userId
            color: WhatsAppService.running && WhatsAppService.online
                ? root.dim : Cfg.urgent
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSizeSmall
            font.weight: Cfg.fontWeight
            font.hintingPreference: Font.PreferFullHinting
        }
    }

    // ── the chats ───────────────────────────────────────────────────────────
    ListView {
        id: chatList
        anchors.top: heading.bottom
        anchors.topMargin: Cfg.spacing
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: Cfg.em(13)
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        model: WhatsAppService.chats

        delegate: Rectangle {
            id: chatRow
            required property var modelData

            readonly property bool here: modelData.room_id === WhatsAppService.room
            readonly property color ink: here
                ? Cfg.legibleOn(Cfg.focusFg, Cfg.focusBg) : Cfg.fg

            width: chatList.width
            height: Cfg.em(2.6)
            radius: Cfg.themeRadius
            color: here ? Cfg.focusBg
                 : (chatHov.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")

            // The avatar, or the first letter of the name on a disc when
            // there is none -- a row of identical blanks is a list you have
            // to read every name of.
            Rectangle {
                id: avatar
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: Cfg.em(2)
                height: width
                radius: width / 2
                color: Qt.rgba(1, 1, 1, 0.12)

                Text {
                    anchors.centerIn: parent
                    visible: face.status !== Image.Ready
                    text: (chatRow.modelData.name || "?").charAt(0).toUpperCase()
                    color: chatRow.ink
                    font.family: Cfg.fontFamily
                    font.pointSize: Cfg.fontSizeSmall
                    font.weight: Cfg.fontWeightEmphasis
                }

                Image {
                    id: face
                    anchors.fill: parent
                    source: chatRow.modelData.avatar
                        ? "file://" + chatRow.modelData.avatar : ""
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    visible: status === Image.Ready
                    // Round, like the disc it replaces. A square photo beside
                    // round initials reads as two kinds of thing.
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: Rectangle {
                            width: face.width
                            height: face.height
                            radius: width / 2
                        }
                    }
                }
            }

            Column {
                anchors.left: avatar.right
                anchors.leftMargin: 6
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Item {
                    width: parent.width
                    height: nameText.implicitHeight

                    Text {
                        id: nameText
                        anchors.left: parent.left
                        anchors.right: timeText.left
                        anchors.rightMargin: 4
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: chatRow.modelData.name || ""
                        color: chatRow.ink
                        font.family: Cfg.fontFamily
                        font.pointSize: Cfg.fontSizeSmall
                        font.weight: chatRow.modelData.unread > 0
                            ? Cfg.fontWeightEmphasis : Cfg.fontWeight
                        font.hintingPreference: Font.PreferFullHinting
                    }
                    Text {
                        id: timeText
                        anchors.right: parent.right
                        text: root.when(chatRow.modelData.last_ts)
                        color: Qt.rgba(chatRow.ink.r, chatRow.ink.g,
                                       chatRow.ink.b, chatRow.ink.a * 0.6)
                        font.family: Cfg.fontFamily
                        font.pointSize: Cfg.fontSizeSmall * 0.85
                        font.weight: Cfg.fontWeight
                    }
                }

                Item {
                    width: parent.width
                    height: previewText.implicitHeight

                    // Who said it, in a group: "Sam: on my way" rather than
                    // a line that could have come from any of twelve people.
                    Text {
                        id: previewText
                        anchors.left: parent.left
                        anchors.right: badge.visible ? badge.left : parent.right
                        anchors.rightMargin: 4
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        textFormat: Text.PlainText
                        text: (chatRow.modelData.is_group
                               && chatRow.modelData.last_sender
                                   ? chatRow.modelData.last_sender + ": " : "")
                              + String(chatRow.modelData.last_preview || "")
                                    .replace(/\n/g, " ")
                        color: Qt.rgba(chatRow.ink.r, chatRow.ink.g,
                                       chatRow.ink.b, chatRow.ink.a * 0.6)
                        font.family: Cfg.fontFamily
                        font.pointSize: Cfg.fontSizeSmall * 0.9
                        font.weight: Cfg.fontWeight
                        font.hintingPreference: Font.PreferFullHinting
                    }

                    // The unread count. Urgent when one of them mentions you,
                    // which is the one a person scanning the list wants first.
                    Rectangle {
                        id: badge
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: chatRow.modelData.unread > 0
                        height: badgeText.implicitHeight + 2
                        width: Math.max(height, badgeText.implicitWidth + 8)
                        radius: height / 2
                        color: chatRow.modelData.highlight > 0 ? Cfg.urgent
                             : chatRow.here ? chatRow.ink : Cfg.focusBg

                        Text {
                            id: badgeText
                            anchors.centerIn: parent
                            text: String(chatRow.modelData.unread)
                            color: Cfg.legibleOn(Cfg.focusFg, parent.color)
                            font.family: Cfg.fontFamily
                            font.pointSize: Cfg.fontSizeSmall * 0.8
                            font.weight: Cfg.fontWeightEmphasis
                        }
                    }
                }
            }

            HoverHandler { id: chatHov; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: WhatsAppService.open(chatRow.modelData.room_id)
            }
        }

        Text {
            anchors.fill: parent
            visible: chatList.count === 0
            wrapMode: Text.WordWrap
            text: WhatsAppService.online ? "No chats." : ""
            color: root.dim
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSizeSmall
            font.weight: Cfg.fontWeight
        }
    }

    // ── the open chat ───────────────────────────────────────────────────────
    Item {
        id: convo
        anchors.top: heading.bottom
        anchors.topMargin: Cfg.spacing
        anchors.left: chatList.right
        anchors.leftMargin: Cfg.spacing * 2
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        Text {
            anchors.centerIn: parent
            visible: root.chat === null && !WhatsAppService.qr
            text: WhatsAppService.needsPairing ? "Link a device" :
                  WhatsAppService.online ? "Pick a chat." : "Connecting…"
            TapHandler {
                enabled: WhatsAppService.needsPairing
                onTapped: {
                    WhatsAppService.needsPairing = false;
                    WhatsAppService.request({ cmd: "pair" });
                }
            }
            color: WhatsAppService.needsPairing ? Cfg.focusBg : root.dim
            font.underline: WhatsAppService.needsPairing
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSizeSmall
            font.weight: Cfg.fontWeight
        }

        Image {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height)
            height: width
            source: WhatsAppService.qr
            smooth: false
            cache: false
        }

        Text {
            id: chatName
            width: parent.width
            visible: root.chat !== null
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.chat ? root.chat.name : ""
            color: Cfg.fg
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSize
            font.weight: Cfg.fontWeightEmphasis
            font.hintingPreference: Font.PreferFullHinting
        }

        ListView {
            id: view
            anchors.top: chatName.bottom
            anchors.topMargin: Cfg.spacing
            anchors.bottom: reply.top
            anchors.bottomMargin: Cfg.spacing
            width: parent.width
            visible: root.chat !== null
            clip: true
            spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            model: WhatsAppService.messages

            readonly property bool isGroup: root.chat !== null && root.chat.is_group
            readonly property int bubbleMax: Math.round(width * 0.78)

            // Held at the newest message while you are AT the newest message,
            // and left alone once you have scrolled away from it: a reply
            // arriving should not yank you out of the history you went up to
            // read.
            //
            // Followed through height changes as well as new rows, because an
            // image that finishes loading grows its bubble after the row was
            // added, and would otherwise push the newest line out of view.
            property bool stick: true
            onCountChanged: if (stick) Qt.callLater(view.positionViewAtEnd)
            onContentHeightChanged:
                if (stick && !moving) Qt.callLater(view.positionViewAtEnd)
            onContentYChanged: {
                stick = atYEnd;
                // Near the top of what is loaded: fetch the page before it.
                // The service ignores this while a page is in flight or once
                // the start of the chat has been reached.
                if (count > 0 && contentHeight > height
                    && contentY - originY < Cfg.em(3))
                    WhatsAppService.loadOlder();
            }

            Connections {
                target: WhatsAppService
                function onRoomChanged() {
                    view.stick = true;
                    // A failed send belongs to the chat it was typed into.
                    sendError.text = "";
                }
                // Back to the message that was at the top before the page
                // landed above it -- see the signal in the service.
                function onOlderInserted(count) {
                    if (count > 0)
                        view.positionViewAtIndex(count, ListView.Beginning);
                }
            }

            // An Item around the Text rather than the Text sized by its own
            // implicitHeight: a Text whose height is bound to that is a
            // binding loop as soon as the ListView lays the header out.
            header: Item {
                readonly property bool shown:
                    WhatsAppService.atStart || WhatsAppService.loadingOlder
                width: view.width
                height: shown ? edge.implicitHeight + 6 : 0

                Text {
                    id: edge
                    width: parent.width
                    visible: parent.shown
                    horizontalAlignment: Text.AlignHCenter
                    text: WhatsAppService.loadingOlder ? "loading…"
                        : WhatsAppService.waitingForPhone ? "waiting for phone…"
                        : "Load older messages from phone"
                    font.underline: WhatsAppService.atStart && !WhatsAppService.waitingForPhone
                    TapHandler {
                        enabled: WhatsAppService.atStart && WhatsAppService.online
                        onTapped: WhatsAppService.requestOlder()
                    }
                    color: root.dim
                    font.family: Cfg.fontFamily
                    font.pointSize: Cfg.fontSizeSmall * 0.85
                    font.weight: Cfg.fontWeight
                }
            }

            delegate: Item {
                id: msg
                required property int index
                required property string event_id
                required property string sender
                required property string sender_name
                required property bool own
                required property real ts
                required property string body
                required property string kind
                required property string mediaId
                required property string reply_to
                required property bool edited

                // A name over a run of messages from one person, in a group,
                // and only at the start of the run -- the same name on every
                // line of a burst of five is noise.
                //
                // The row before can be briefly missing while a redaction is
                // removing it -- this re-evaluates against the old index
                // before the delegate is told its new one.
                readonly property bool showName: {
                    if (!view.isGroup || own)
                        return false;
                    const prev = index > 0
                        ? WhatsAppService.messages.get(index - 1) : undefined;
                    return prev === undefined || prev.sender !== sender;
                }

                // The message being answered, if it is loaded. A reply to
                // something further back than the loaded history simply shows
                // without its quote; fetching it would be a request per row.
                readonly property var quoted: {
                    if (reply_to === "")
                        return null;
                    const i = WhatsAppService.indexOf(reply_to);
                    return i >= 0 ? WhatsAppService.messages.get(i) : null;
                }

                readonly property bool isImage: kind === "image" && mediaId !== ""
                readonly property string imagePath:
                    isImage && WhatsAppService.media[mediaId] !== undefined
                        ? WhatsAppService.media[mediaId] : ""

                // An image's body is its caption when it has one and its
                // FILENAME when it does not; a filename under a picture is
                // nothing anyone wrote, so it is not drawn.
                readonly property bool bodyIsFilename:
                    isImage && /^[^\s\/]+\.[A-Za-z0-9]{2,5}$/.test(body)

                readonly property string shownBody: {
                    if (kind === "emote")
                        return "* " + sender_name + " " + body;
                    if (kind === "video")
                        return "[video] " + body;
                    if (kind === "file")
                        return "[file] " + body;
                    if (bodyIsFilename)
                        return "";
                    return body;
                }

                readonly property color ink: own
                    ? Cfg.legibleOn(Cfg.focusFg, Cfg.focusBg) : Cfg.fg

                Component.onCompleted: if (isImage) WhatsAppService.fetchMedia(mediaId)

                width: view.width
                height: bubble.height

                Rectangle {
                    id: bubble
                    anchors.right: msg.own ? parent.right : undefined
                    anchors.left: msg.own ? undefined : parent.left
                    width: content.width + 16
                    height: content.height + 10
                    radius: Cfg.themeRadius
                    color: msg.own ? Cfg.focusBg : Qt.rgba(1, 1, 1, 0.08)

                    Column {
                        id: content
                        x: 8
                        y: 5
                        spacing: 2
                        width: Math.min(view.bubbleMax - 16, Math.max(
                            nameLine.visible ? nameLine.implicitWidth : 0,
                            quote.visible ? quoteText.implicitWidth + 8 : 0,
                            picture.visible ? picture.width : 0,
                            bodyText.visible ? bodyText.implicitWidth : 0,
                            meta.implicitWidth))

                        Text {
                            id: nameLine
                            visible: msg.showName
                            width: parent.width
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: msg.sender_name
                            // The accent where it reads, the foreground where
                            // it does not: on a theme whose accent is a dark
                            // fill colour, accent-on-dark-panel was a name
                            // nobody could make out.
                            color: Cfg.legibleOn(Cfg.focusBg, Cfg.popoverColor)
                            font.family: Cfg.fontFamily
                            font.pointSize: Cfg.fontSizeSmall * 0.9
                            font.weight: Cfg.fontWeightEmphasis
                        }

                        Rectangle {
                            id: quote
                            visible: msg.quoted !== null
                            width: parent.width
                            height: quoteText.implicitHeight + 4
                            radius: 3
                            color: Qt.rgba(0, 0, 0, 0.15)

                            Rectangle {
                                width: 3
                                height: parent.height
                                radius: 1
                                color: msg.ink
                                opacity: 0.6
                            }
                            Text {
                                id: quoteText
                                x: 8
                                y: 2
                                width: parent.width - 10
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                text: msg.quoted
                                    ? msg.quoted.sender_name + ": " + msg.quoted.body
                                    : ""
                                color: Qt.rgba(msg.ink.r, msg.ink.g, msg.ink.b,
                                               msg.ink.a * 0.7)
                                font.family: Cfg.fontFamily
                                font.pointSize: Cfg.fontSizeSmall * 0.85
                                font.weight: Cfg.fontWeight
                            }
                        }

                        // Sized before it has loaded, so the row does not
                        // jump from nothing to a picture under the reader.
                        Image {
                            id: picture
                            visible: msg.isImage
                            width: Math.min(view.bubbleMax - 16, Cfg.em(12))
                            height: status === Image.Ready && implicitWidth > 0
                                ? Math.round(width * implicitHeight / implicitWidth)
                                : Cfg.em(6)
                            source: msg.imagePath
                            sourceSize.width: width * 2
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true

                            Text {
                                anchors.centerIn: parent
                                visible: parent.status !== Image.Ready
                                text: parent.status === Image.Error
                                    ? "image unavailable" : "image…"
                                color: Qt.rgba(msg.ink.r, msg.ink.g, msg.ink.b,
                                               msg.ink.a * 0.6)
                                font.family: Cfg.fontFamily
                                font.pointSize: Cfg.fontSizeSmall * 0.85
                                font.weight: Cfg.fontWeight
                            }
                        }

                        Text {
                            id: bodyText
                            visible: msg.shownBody !== ""
                            width: parent.width
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: msg.shownBody
                            color: msg.kind === "notice"
                                ? Qt.rgba(msg.ink.r, msg.ink.g, msg.ink.b,
                                          msg.ink.a * 0.7)
                                : msg.ink
                            font.family: Cfg.fontFamily
                            font.pointSize: Cfg.fontSizeSmall
                            font.weight: Cfg.fontWeight
                            font.italic: msg.kind === "emote" || msg.kind === "notice"
                            font.hintingPreference: Font.PreferFullHinting
                        }

                        Text {
                            id: meta
                            anchors.right: parent.right
                            text: (msg.edited ? "edited · " : "")
                                  + root.stamp(msg.ts)
                            color: Qt.rgba(msg.ink.r, msg.ink.g, msg.ink.b,
                                           msg.ink.a * 0.55)
                            font.family: Cfg.fontFamily
                            font.pointSize: Cfg.fontSizeSmall * 0.75
                            font.weight: Cfg.fontWeight
                        }
                    }
                }
            }
        }

        // ── the reply ───────────────────────────────────────────────────────
        //
        // Enter sends. The field is emptied only once the service says the
        // message went: a send into a service that has just gone away keeps
        // what was typed, rather than clearing it as though it had worked.
        Field {
            id: reply
            anchors.bottom: sendError.visible ? sendError.top : parent.bottom
            width: parent.width
            visible: root.chat !== null
            placeholder: WhatsAppService.online ? "message, Enter to send"
                                                 : "not connected"
            onCommitted: text => {
                if (text.trim() === "" || !WhatsAppService.online)
                    return;
                sendError.text = "";
                WhatsAppService.send(text, (ok, error) => {
                    if (ok) {
                        reply.text = "";
                        reply.lastCommitted = "";
                    } else {
                        sendError.text = error || "not sent";
                    }
                });
            }
        }

        Text {
            id: sendError
            anchors.bottom: parent.bottom
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: Cfg.urgent
            font.family: Cfg.fontFamily
            font.pointSize: Cfg.fontSizeSmall * 0.85
            font.weight: Cfg.fontWeight
        }
    }
}
