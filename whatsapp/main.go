// A single bar-owned linked device. stdin carries commands and stdout carries
// replies and live updates. Closing the bar closes the private pipe.
package main

import (
	"cmp"
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"syscall"
	"time"

	_ "github.com/mattn/go-sqlite3"
	"github.com/skip2/go-qrcode"
	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/proto/waHistorySync"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

type object map[string]any

var ctx = context.Background()
var output = json.NewEncoder(os.Stdout)
var writing sync.Mutex

func emit(v object) {
	writing.Lock()
	defer writing.Unlock()
	if err := output.Encode(v); err != nil {
		log.Fatal(err)
	}
}

type session struct {
	client *whatsmeow.Client
	mu     sync.Mutex
	db     *sql.DB
}

func main() {
	syscall.Umask(0077)
	home, err := os.UserHomeDir()
	if err != nil {
		log.Fatal(err)
	}
	dir := filepath.Join(cmp.Or(os.Getenv("XDG_DATA_HOME"), filepath.Join(home, ".local/share")), "asteroidz-bar", "whatsapp")
	if err = os.MkdirAll(dir, 0700); err != nil {
		log.Fatal(err)
	}
	if err = os.Chdir(dir); err != nil {
		log.Fatal(err)
	}
	store, err := sqlstore.New(ctx, "sqlite3", "file:device.db?_foreign_keys=on&_busy_timeout=5000", nil)
	if err != nil {
		log.Fatal(err)
	}
	device, err := store.GetFirstDevice(ctx)
	if err != nil {
		log.Fatal(err)
	}
	s := session{client: whatsmeow.NewClient(device, nil)}
	s.client.AddEventHandler(s.event)
	if device.ID == nil {
		emit(object{"type": "state", "pair": true})
	} else {
		go s.connect(false)
	}
	input := json.NewDecoder(os.Stdin)
	for {
		var cmd command
		if input.Decode(&cmd) != nil {
			return
		}
		if cmd.Cmd == "pair" && device.GetJID().IsEmpty() {
			go s.connect(true)
			continue
		}
		r, err := s.request(cmd)
		if err != nil {
			log.Print(err)
			r = object{"type": "error", "error": "WhatsApp request failed"}
		}
		r["id"] = cmd.ID
		emit(r)
	}
}

func (s *session) connect(pair bool) {
	var qr <-chan whatsmeow.QRChannelItem
	var err error
	if pair {
		qr, err = s.client.GetQRChannel(ctx)
	}
	if err == nil {
		err = s.client.Connect()
	}
	if err != nil {
		log.Fatal(err)
	}
	if pair {
		for item := range qr {
			switch item.Event {
			case "code":
				png, err := qrcode.Encode(item.Code, qrcode.Medium, -5)
				if err != nil {
					log.Fatal(err)
				}
				emit(object{"type": "state", "qr": "data:image/png;base64," + base64.StdEncoding.EncodeToString(png)})
			case "success":
				return
			default:
				log.Fatal("pairing: ", item.Event)
			}
		}
	}
}

func openHistory(path string) (*sql.DB, error) {
	db, err := sql.Open("sqlite3", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`PRAGMA journal_mode=WAL;
 CREATE TABLE IF NOT EXISTS chats(room TEXT PRIMARY KEY,name TEXT,unread INTEGER DEFAULT 0);
 CREATE TABLE IF NOT EXISTS messages(room TEXT,id TEXT,ts INTEGER,data TEXT,image BLOB,PRIMARY KEY(room,id));
 CREATE INDEX IF NOT EXISTS timeline ON messages(room,ts);`)
	return db, err
}

func (s *session) room(j types.JID) string {
	if j.Server == types.HiddenUserServer {
		if pn, err := s.client.Store.GetAltJID(ctx, j); err == nil && !pn.IsEmpty() {
			j = pn
		}
	}
	return j.ToNonAD().String()
}

func (s *session) event(event any) {
	s.mu.Lock()
	defer s.mu.Unlock()
	switch event.(type) {
	case *events.LoggedOut:
		emit(object{"type": "reset"})
		os.Exit(0)
	case *events.Disconnected:
		emit(object{"type": "state"})
	case *events.Connected:
		user := s.client.Store.GetJID().User
		if s.db == nil {
			var err error
			s.db, err = openHistory(user + ".db")
			if err != nil {
				log.Fatal(err)
			}
		}
		emit(object{"type": "state", "connected": true, "user_id": user})
	default:
		if s.db == nil {
			return
		}
		switch e := event.(type) {
		case *events.HistorySync:
			tx, err := s.db.Begin()
			if err != nil {
				log.Fatal(err)
			}
			// WhatsMeow recovers event handler panics. Never leave the only
			// database connection held by an interrupted import.
			defer tx.Rollback()
			onDemand := e.Data.GetSyncType() == waHistorySync.HistorySync_ON_DEMAND
			for _, c := range e.Data.GetConversations() {
				j, err := types.ParseJID(c.GetID())
				if err != nil {
					continue
				}
				room := s.room(j)
				for _, w := range c.GetMessages() {
					m, err := s.client.ParseWebMessage(j, w.GetMessage())
					if err == nil {
						s.save(tx, m, false)
					}
				}
				if onDemand {
					continue
				}
				_, err = tx.Exec("UPDATE chats SET name=coalesce(nullif(?,''),name),unread=max(unread,?) WHERE room=?", cmp.Or(c.GetDisplayName(), c.GetName()), c.GetUnreadCount(), room)
				if err != nil {
					log.Fatal(err)
				}
			}
			if err = tx.Commit(); err != nil {
				log.Fatal(err)
			}
			if onDemand {
				for _, c := range e.Data.GetConversations() {
					if j, err := types.ParseJID(c.GetID()); err == nil {
						emit(object{"type": "older", "room_id": s.room(j)})
					}
				}
			} else {
				emit(object{"type": "history"})
			}
		case *events.ClearChat:
			s.clear(e.JID, e.Timestamp)
		case *events.DeleteChat:
			s.clear(e.JID, e.Timestamp)
		case *events.Message:
			s.save(s.db, e, true)
		case *events.Contact, *events.PushName, *events.BusinessName:
			// Refresh chat titles below when the contact store changes.
		case *events.MarkChatAsRead:
			if e.FromFullSync {
				return
			}
			count := 1
			if e.Action.GetRead() {
				count = 0
			}
			if _, err := s.db.Exec("UPDATE chats SET unread=? WHERE room=?", count, s.room(e.JID)); err != nil {
				log.Print(err)
			}
		case *events.Receipt:
			if !e.IsFromMe || (e.Type != types.ReceiptTypeRead && e.Type != types.ReceiptTypeReadSelf) {
				return
			}
			if _, err := s.db.Exec("UPDATE chats SET unread=0 WHERE room=? AND NOT EXISTS(SELECT 1 FROM messages WHERE room=chats.room AND ts>?)", s.room(e.Chat), e.Timestamp.UnixMilli()); err != nil {
				log.Print(err)
			}
		default:
			return
		}
	}
	if s.db != nil {
		s.chats()
	}
}

func (s *session) clear(j types.JID, until time.Time) {
	room := s.room(j)
	if _, err := s.db.Exec("DELETE FROM messages WHERE room=? AND ts<=?", room, until.UnixMilli()); err != nil {
		log.Print(err)
		return
	}
	if _, err := s.db.Exec("DELETE FROM chats WHERE room=? AND NOT EXISTS(SELECT 1 FROM messages WHERE room=?)", room, room); err != nil {
		log.Print(err)
	}
	emit(object{"type": "cleared", "room_id": room})
}

// Contacts can arrive after history. Resolve on display so old rows also
// pick up new address-book names, including for linked IDs in group chats.
func (s *session) contactName(j types.JID, fallback string) string {
	contact, _ := s.client.Store.Contacts.GetContact(ctx, j)
	if j.Server == types.HiddenUserServer {
		if pn, err := s.client.Store.GetAltJID(ctx, j); err == nil && !pn.IsEmpty() {
			saved, _ := s.client.Store.Contacts.GetContact(ctx, pn)
			return cmp.Or(saved.FullName, saved.FirstName, contact.FullName, contact.FirstName, saved.BusinessName, contact.BusinessName, contact.PushName, saved.PushName, fallback, pn.User)
		}
	}
	return cmp.Or(contact.FullName, contact.FirstName, contact.BusinessName, contact.PushName, fallback, j.User)
}

var messageWord = regexp.MustCompile(`[^\s\p{Z}]+`)
var emoticons = map[string]string{
	":)": "🙂", ":-)": "🙂", ";)": "😉", ";-)": "😉",
	":D": "😃", ":-D": "😃", "XD": "😆", "xD": "😆",
	":P": "😛", ":-P": "😛", ":p": "😛", ":-p": "😛",
	";P": "😜", ";-P": "😜", ";p": "😜", ";-p": "😜",
	":(": "🙁", ":-(": "🙁", ":'(": "😢", ":'-(": "😢",
	":O": "😮", ":-O": "😮", ":o": "😮", ":-o": "😮",
	":*": "😘", ":-*": "😘", ":/": "😕", ":-/": "😕",
	":|": "😐", ":-|": "😐", "B-)": "😎", "<3": "❤️", "</3": "💔",
}

// Match whole tokens so URLs, times and code embedded in words stay intact.
func expandEmoticons(text string) string {
	return messageWord.ReplaceAllStringFunc(text, func(word string) string {
		face := strings.TrimRight(word, ".,!?")
		if emoji, ok := emoticons[face]; ok {
			return emoji + word[len(face):]
		}
		return word
	})
}

func (s *session) prepareMessage(m object) {
	if body, ok := m["body"].(string); ok {
		m["body"] = expandEmoticons(body)
	}
	if m["own"] == true {
		return
	}
	sender, _ := m["sender"].(string)
	if j, err := types.ParseJID(sender); err == nil {
		fallback, _ := m["sender_name"].(string)
		m["sender_name"] = s.contactName(j, fallback)
	}
}

func (s *session) chats() {
	rows, err := s.db.Query(`SELECT c.room,c.name,c.unread,m.ts,m.data FROM chats c JOIN messages m ON m.rowid=
 (SELECT rowid FROM messages WHERE room=c.room ORDER BY ts DESC,rowid DESC LIMIT 1) ORDER BY m.ts DESC`)
	if err != nil {
		log.Fatal(err)
	}
	defer rows.Close()
	list := []object{}
	for rows.Next() {
		var room, name, data string
		var unread int
		var ts int64
		if err = rows.Scan(&room, &name, &unread, &ts, &data); err != nil {
			log.Fatal(err)
		}
		var m object
		if err = json.Unmarshal([]byte(data), &m); err != nil {
			log.Fatal(err)
		}
		j, _ := types.ParseJID(room)
		s.prepareMessage(m)
		if j.Server != types.GroupServer {
			name = s.contactName(j, name)
		}
		list = append(list, object{"room_id": room, "name": name, "unread": unread, "is_group": j.Server == types.GroupServer, "last_ts": ts, "last_preview": m["body"], "last_sender": m["sender_name"]})
	}
	if rows.Err() != nil {
		log.Fatal(rows.Err())
	}
	emit(object{"type": "chats", "chats": list})
}

type executor interface {
	QueryRow(string, ...any) *sql.Row
	Exec(string, ...any) (sql.Result, error)
}

func (s *session) save(db executor, e *events.Message, live bool) {
	i, m := e.Info, e.Message
	// System events can have metadata without a message payload.
	if m == nil {
		return
	}
	switch i.Chat.Server {
	case types.GroupServer, types.DefaultUserServer, types.HiddenUserServer:
	default:
		return
	}
	room := s.room(i.Chat)
	p := m.GetProtocolMessage()
	if p != nil && p.GetType() == waE2E.ProtocolMessage_REVOKE {
		id := p.GetKey().GetID()
		if _, err := db.Exec("DELETE FROM messages WHERE room=? AND id=?", room, id); err != nil {
			log.Fatal(err)
		}
		if live {
			emit(object{"type": "redacted", "room_id": room, "event_id": id})
		}
		return
	}
	edited := p.GetEditedMessage() != nil
	if edited {
		m = p.GetEditedMessage()
		i.ID = p.GetKey().GetID()
	}
	body := cmp.Or(m.GetConversation(), m.GetExtendedTextMessage().GetText())
	reply := m.GetExtendedTextMessage().GetContextInfo().GetStanzaID()
	kind := "text"
	var image []byte
	switch {
	case e.IsEphemeral || e.SourceWebMsg.GetEphemeralDuration() > 0 ||
		m.GetExtendedTextMessage().GetContextInfo().GetExpiration() > 0 ||
		m.GetImageMessage().GetContextInfo().GetExpiration() > 0:
		body, reply = "[disappearing message]", ""
	case e.IsViewOnce:
		body = "[view once]"
	case m.ImageMessage != nil:
		kind = "image"
		body = m.ImageMessage.GetCaption()
		image, _ = proto.Marshal(m.ImageMessage)
		reply = m.ImageMessage.GetContextInfo().GetStanzaID()
	case m.VideoMessage != nil:
		body = "[video] " + m.VideoMessage.GetCaption()
	case m.DocumentMessage != nil:
		body = "[file] " + m.DocumentMessage.GetFileName()
	case m.AudioMessage != nil:
		body = "[audio]"
	case m.StickerMessage != nil:
		body = "[sticker]"
	case body == "":
		return
	}
	sender := i.Sender.ToNonAD()
	name := cmp.Or(i.PushName, sender.User)
	title := i.Chat.User
	if i.IsFromMe {
		name = "You"
	} else if !i.IsGroup {
		title = name
	}
	msg := object{"event_id": i.ID, "sender": sender.String(), "sender_name": name, "own": i.IsFromMe, "body": body, "kind": kind, "reply_to": reply, "edited": edited}
	if image != nil {
		msg["mediaId"] = room + "/" + i.ID
	}
	data, err := json.Marshal(msg)
	if err != nil {
		log.Fatal(err)
	}
	ts := i.Timestamp.UnixMilli()
	if edited {
		if err = db.QueryRow("SELECT ts FROM messages WHERE room=? AND id=?", room, i.ID).Scan(&ts); err != nil {
			return
		}
	}
	result, err := db.Exec(`INSERT INTO messages VALUES(?,?,?,?,?) ON CONFLICT(room,id) DO UPDATE SET data=excluded.data,image=excluded.image WHERE ?`, room, i.ID, ts, string(data), image, edited)
	if err != nil {
		log.Fatal(err)
	}
	if n, _ := result.RowsAffected(); n == 0 {
		return
	}
	count := 0
	if live && !i.IsFromMe && !edited {
		count = 1
	}
	_, err = db.Exec(`INSERT INTO chats VALUES(?,?,?) ON CONFLICT(room) DO UPDATE SET unread=unread+excluded.unread,name=CASE WHEN name=? THEN excluded.name ELSE name END`, room, title, count, i.Chat.User)
	if err != nil {
		log.Fatal(err)
	}
	msg["ts"] = ts
	if live {
		s.prepareMessage(msg)
		emit(object{"type": "message", "room_id": room, "message": msg})
	}
}

type command struct {
	ID                         int
	Cmd, Body, Before, MediaID string
	Room                       string `json:"room_id"`
	Limit                      int
}

func (s *session) request(c command) (object, error) {
	s.mu.Lock()
	db := s.db
	s.mu.Unlock()
	if db == nil {
		return nil, errors.New("offline")
	}
	j, err := types.ParseJID(c.Room)
	if err != nil && c.Cmd != "media" {
		return nil, err
	}
	timeout, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	switch c.Cmd {
	case "messages":
		rows, err := db.Query(`SELECT data,ts FROM messages WHERE room=? AND (?='' OR (ts,rowid)<(SELECT ts,rowid FROM messages WHERE room=? AND id=?)) ORDER BY ts DESC,rowid DESC LIMIT ?`, c.Room, c.Before, c.Room, c.Before, c.Limit+1)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		var list []object
		for rows.Next() {
			var data string
			var ts int64
			if err = rows.Scan(&data, &ts); err != nil {
				return nil, err
			}
			var m object
			if err = json.Unmarshal([]byte(data), &m); err != nil {
				return nil, err
			}
			m["ts"] = ts
			s.prepareMessage(m)
			list = append(list, m)
		}
		end := len(list) <= c.Limit
		if !end {
			list = list[:c.Limit]
		}
		slices.Reverse(list)
		return object{"type": "messages", "room_id": c.Room, "end": end, "messages": list}, rows.Err()
	case "older":
		first := types.MessageInfo{MessageSource: types.MessageSource{Chat: j}}
		var ts int64
		err = db.QueryRow(`SELECT id,ts,json_extract(data,'$.own') FROM messages
            WHERE room=? ORDER BY ts,rowid LIMIT 1`, c.Room).Scan(&first.ID, &ts, &first.IsFromMe)
		if err != nil {
			return nil, err
		}
		first.Timestamp = time.UnixMilli(ts)
		_, err = s.client.SendPeerMessage(timeout, s.client.BuildHistorySyncRequest(&first, 50))
		if err != nil {
			return nil, err
		}
	case "send":
		c.Body = expandEmoticons(c.Body)
		m := &waE2E.Message{Conversation: &c.Body}
		result, err := s.client.SendMessage(timeout, j, m)
		if err != nil {
			return nil, err
		}
		s.event(&events.Message{
			Info: types.MessageInfo{
				MessageSource: types.MessageSource{
					Chat: j, Sender: s.client.Store.GetJID(), IsFromMe: true,
					IsGroup: j.Server == types.GroupServer,
				},
				ID: result.ID, Timestamp: result.Timestamp,
			},
			Message: m,
		})
	case "mark_read":
		s.mu.Lock()
		var id, sender string
		err = db.QueryRow(`SELECT id,json_extract(data,'$.sender') FROM messages WHERE room=? AND NOT json_extract(data,'$.own') AND (SELECT unread FROM chats WHERE room=?)>0 ORDER BY ts DESC,rowid DESC LIMIT 1`, c.Room, c.Room).Scan(&id, &sender)
		if err == nil {
			_, err = db.Exec("UPDATE chats SET unread=0 WHERE room=?", c.Room)
			s.chats()
		}
		s.mu.Unlock()
		if errors.Is(err, sql.ErrNoRows) {
			break
		}
		if err != nil {
			return nil, err
		}
		from, _ := types.ParseJID(sender)
		if err = s.client.MarkRead(timeout, []string{id}, time.Now(), j, from); err != nil {
			return nil, err
		}
	case "media":
		room, id, _ := strings.Cut(c.MediaID, "/")
		var raw []byte
		if err = db.QueryRow("SELECT image FROM messages WHERE room=? AND id=?", room, id).Scan(&raw); err != nil {
			return nil, err
		}
		var img waE2E.ImageMessage
		if err = proto.Unmarshal(raw, &img); err != nil {
			return nil, err
		}
		data := img.GetJPEGThumbnail()
		if len(data) == 0 {
			if img.GetFileLength() > 16<<20 {
				return nil, errors.New("image too large")
			}
			data, err = s.client.Download(timeout, &img)
			if err != nil {
				return nil, err
			}
		}
		return object{"type": "media", "path": "data:image/jpeg;base64," + base64.StdEncoding.EncodeToString(data)}, nil
	default:
		return nil, fmt.Errorf("unknown command %q", c.Cmd)
	}
	return object{"type": "ok"}, nil
}
