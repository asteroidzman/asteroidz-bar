package main

import (
	"context"
	"testing"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waCommon"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/proto/waHistorySync"
	"go.mau.fi/whatsmeow/proto/waWeb"
	"go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

func TestTimeline(t *testing.T) {
	db, err := openHistory(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	s := session{db: db, client: &whatsmeow.Client{Store: &store.Device{Contacts: &store.NoopStore{}}}}
	chat := types.NewJID("123", types.DefaultUserServer)
	m := &events.Message{Info: types.MessageInfo{
		MessageSource: types.MessageSource{Chat: chat, Sender: chat},
		ID:            "history", Timestamp: time.Unix(100, 0),
	}, Message: &waE2E.Message{Conversation: proto.String("hello")}}
	s.save(db, m, false)
	// A live replay of history and duplicate delivery must not inflate the badge.
	s.save(db, m, true)
	m.Info.ID = "new"
	s.save(db, m, true)
	s.save(db, m, true)
	var unread int
	if err = db.QueryRow("SELECT unread FROM chats WHERE room=?", chat.String()).Scan(&unread); err != nil || unread != 1 {
		t.Fatalf("unread = %d, err = %v", unread, err)
	}
	// WhatsApp timestamps have second precision. Both rows must remain reachable.
	c := command{Cmd: "messages", Room: chat.String(), Limit: 1}
	for _, id := range []string{"new", "history"} {
		r, err := s.request(c)
		if err != nil {
			t.Fatal(err)
		}
		page := r["messages"].([]object)
		if len(page) != 1 || page[0]["event_id"] != id || r["end"] != (id == "history") {
			t.Fatalf("unexpected page: %v", r)
		}
		c.Before = id
	}
}

func TestHistoryWithSystemEntry(t *testing.T) {
	db, err := openHistory(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	s := session{db: db, client: &whatsmeow.Client{Store: &store.Device{Contacts: &store.NoopStore{}}}}
	room := "123@s.whatsapp.net"
	s.event(&events.HistorySync{Data: &waHistorySync.HistorySync{
		Conversations: []*waHistorySync.Conversation{{ID: &room, Messages: []*waHistorySync.HistorySyncMsg{
			{Message: &waWeb.WebMessageInfo{Key: &waCommon.MessageKey{ID: proto.String("system")}}},
			{Message: &waWeb.WebMessageInfo{Key: &waCommon.MessageKey{ID: proto.String("normal")}, Message: &waE2E.Message{Conversation: proto.String("hello")}}},
		}}},
	}})
	if db.Stats().InUse != 0 {
		t.Fatal("history retained the only connection")
	}
	r, err := s.request(command{Cmd: "messages", Room: room, Limit: 50})
	if err != nil || len(r["messages"].([]object)) != 1 {
		t.Fatalf("history: %v %v", r, err)
	}
}

type testContacts struct {
	store.NoopStore
	info types.ContactInfo
}

func (c *testContacts) GetContact(context.Context, types.JID) (types.ContactInfo, error) {
	return c.info, nil
}

func TestLateContactName(t *testing.T) {
	db, err := openHistory(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	contacts := &testContacts{}
	s := session{db: db, client: &whatsmeow.Client{Store: &store.Device{Contacts: contacts}}}
	chat := types.NewJID("123", types.DefaultUserServer)
	s.save(db, &events.Message{Info: types.MessageInfo{
		MessageSource: types.MessageSource{Chat: chat, Sender: chat}, ID: "first",
	}, Message: &waE2E.Message{Conversation: proto.String("hi")}}, false)
	contacts.info.PushName = "Profile"
	for _, want := range []string{"Profile", "Saved"} {
		r, err := s.request(command{Cmd: "messages", Room: chat.String(), Limit: 1})
		if err != nil {
			t.Fatal(err)
		}
		if got := r["messages"].([]object)[0]["sender_name"]; got != want {
			t.Fatalf("got %v, want %s", got, want)
		}
		contacts.info.FullName = "Saved"
	}
}

func TestExpandEmoticons(t *testing.T) {
	for input, want := range map[string]string{
		":) ;)":               "🙂 😉",
		"hey  :-D!\n;-),\t<3": "hey  😃!\n😉,\t❤️",
		":'( :P :-( :*":       "😢 😛 🙁 😘",
		"https://example.org/:) 12:30 a<3 x:/foo 🙂": "https://example.org/:) 12:30 a<3 x:/foo 🙂",
	} {
		if got := expandEmoticons(input); got != want {
			t.Errorf("%q became %q, want %q", input, got, want)
		}
	}
}
