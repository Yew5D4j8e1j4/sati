package main

import sati "../../src"
import "core:fmt"
import "core:strings"
import "core:time"

Folder_Kind :: enum u8 {
	Inbox,
	Starred,
	Snoozed,
	Sent,
	Drafts,
	Purchases,
	Important,
	Scheduled,
	All_Mail,
	Trash,
	Spam,
}

Category_Kind :: enum u8 {
	Primary,
	Promotions,
	Social,
	Updates,
}

DEMO_ACCOUNTS :: [?]struct{name, email, initial: string}{
	{"Morgan Lee", "morgan@example.test", "M"},
	{"Riley Chen", "riley@example.test", "R"},
}
demo_accounts := DEMO_ACCOUNTS

Email_Reply :: struct {
	sender: string,
	email:  string,
	time:   string,
	body:   string,
}

Email_Thread :: struct {
	id:           int,
	sender:       string,
	sender_email: string,
	recipient:    string,
	initials:     string,
	avatar_color: sati.RGBA,
	subject:      string,
	snippet:      string,
	body:         string,
	time:         string,
	label:        string,
	label_color:  sati.RGBA,
	category:     Category_Kind,
	is_purchase:  bool,
	important:    bool,
	unsubscribed: bool,
	unread:       bool,
	starred:      bool,
	selected:     bool,
	archived:     bool,
	snoozed:      bool,
	trashed:      bool,
	spam:         bool,
	muted:        bool,
	is_sent:      bool,
	is_draft:     bool,
	is_scheduled: bool,
	fixture_format: Gmail_Fixture_Format,
	fixture_link:   string,
	fixture_file:   string,
	replies:      [dynamic]Email_Reply,
}

Undo_Entry :: struct {
	thread_id: int,
	archived:  bool,
	snoozed:   bool,
	trashed:   bool,
	spam:      bool,
	unread:    bool,
	muted:     bool,
	category:  Category_Kind,
	label:     string,
	label_color: sati.RGBA,
}

gmail_ready          := false
gmail_dark           := false
sidebar_open         := true
more_expanded        := false
companion_open       := true
companion_panel:     string
mail_more_open:      bool
select_menu_open:    bool
search_options_open: bool
pending_draft_id     := -1
send_undo_id         := -1
active_account       := -1
account_mailboxes:   [len(DEMO_ACCOUNTS)][dynamic]Email_Thread
mobile_drawer_open   := false
mobile_tab           := 0 // 0 = Mail, 1 = Meet
active_folder        := Folder_Kind.Inbox
active_category      := Category_Kind.Primary
active_label_filter  := ""
open_thread_id       := -1
compose_open         := false
compose_minimized    := false
compose_editing_id   := -1
compose_error:       string = ""
reply_open           := false
page_offset          := 0
PAGE_SIZE            :: 50

search_buf:          [dynamic]u8
compose_to_buf:      [dynamic]u8
compose_subj_buf:    [dynamic]u8
compose_body_buf:    [dynamic]u8
reply_buf:           [dynamic]u8
threads:             [dynamic]Email_Thread
owned_strings:       [dynamic]string
undo_entries:        [dynamic]Undo_Entry
next_thread_id       := 4000

snackbar_msg:        string
snackbar_expires_at: time.Tick
snackbar_active      := false

gmail_clone_str :: proc(s: string) -> string {
	c, err := strings.clone(s, context.allocator)
	if err == nil {
		append(&owned_strings, c)
		return c
	}
	return s
}

gmail_show_snackbar :: proc(msg: string, with_undo := false) {
	if !with_undo {gmail_clear_undo()}
	delete(snackbar_msg)
	snackbar_msg = strings.clone(msg)
	snackbar_expires_at = time.tick_add(time.tick_now(), 5 * time.Second)
	snackbar_active = true
}

gmail_tick_snackbar :: proc(ctx: ^sati.Context) {
	if !snackbar_active {return}
	if time.tick_diff(time.tick_now(), snackbar_expires_at) <= 0 {
		snackbar_active = false
		delete(snackbar_msg)
		snackbar_msg = ""
		clear(&undo_entries)
		send_undo_id = -1
	} else {
		sati.request_frame(ctx)
	}
}

gmail_add_seed :: proc(
	id: int,
	sender, email, recipient, initials: string,
	avatar: sati.RGBA,
	subject, snippet, body, time_str: string,
	label: string,
	label_color: sati.RGBA,
	category: Category_Kind,
	unread, starred, archived, snoozed, trashed, is_sent, is_draft: bool,
	is_purchase: bool = false,
	is_scheduled: bool = false,
) {
	t := Email_Thread{
		id           = id,
		sender       = sender,
		sender_email = email,
		recipient    = recipient,
		initials     = initials,
		avatar_color = avatar,
		subject      = subject,
		snippet      = snippet,
		body         = body,
		time         = time_str,
		label        = label,
		label_color  = label_color,
		category     = category,
		is_purchase  = is_purchase,
		is_scheduled = is_scheduled,
		unread       = unread,
		starred      = starred,
		archived     = archived,
		snoozed      = snoozed,
		trashed      = trashed,
		is_sent      = is_sent,
		is_draft     = is_draft,
	}
	t.replies.allocator = context.allocator
	append(&threads, t)
}

demo_init :: proc(ctx: ^sati.Context) {
	if gmail_ready {return}
	gmail_ready = true

	search_buf.allocator       = context.allocator
	compose_to_buf.allocator   = context.allocator
	compose_subj_buf.allocator = context.allocator
	compose_body_buf.allocator = context.allocator
	reply_buf.allocator        = context.allocator
	threads.allocator          = context.allocator
	owned_strings.allocator    = context.allocator
	undo_entries.allocator     = context.allocator

	c_blue   := sati.RGBA{0.102, 0.451, 0.910, 1}
	c_green  := sati.RGBA{0.118, 0.557, 0.243, 1}
	c_teal   := sati.RGBA{0.000, 0.537, 0.482, 1}
	c_purple := sati.RGBA{0.576, 0.204, 0.918, 1}
	c_amber  := sati.RGBA{0.890, 0.455, 0.000, 1}
	c_red    := sati.RGBA{0.851, 0.188, 0.145, 1}
	c_indigo := sati.RGBA{0.247, 0.318, 0.710, 1}

	// 16 Primary Inbox threads (populates full desktop viewport cleanly)
	gmail_add_seed(1, "Pediatric Care", "care@childrens-hospital.org", "me@childrens-hospital.org", "PC", c_teal,
		"Playroom Tablet Setup — Morning Checklist",
		"All 14 bedside tablets in Wing B are charged, sanitized, and updated for morning rounds...",
		"Hi team,\n\nAll 14 bedside tablets in Wing B are charged, sanitized, and updated for the morning round. Please let us know if any room needs extra headphones or protective bumpers before 9:00 AM.\n\nWarmly,\nPediatric Care Coordination",
		"Dec 5", "", c_teal, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(2, "GitHub", "noreply@github.com", "me@childrens-hospital.org", "GH", c_indigo,
		"[sati-phoenix] Vulkan glyph atlas & Material Symbols check passed",
		"All 108 headless unit tests and 3 layout engine tests completed with zero memory leaks...",
		"Build #412 succeeded on main:\n- 108/108 src tests passed (0 leaks)\n- 3/3 layout tests passed\n- Android arm64-v8a APK signed and verified",
		"Dec 5", "", c_indigo, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(3, "Dr. Elena Vasquez", "evasquez@childrens-hospital.org", "me@childrens-hospital.org", "EV", c_blue,
		"Updated Volunteer Storytime Schedule",
		"Attached the revised afternoon reading slots for Pediatrics 3W and the family lounge...",
		"Hello everyone,\n\nAttached is the revised afternoon reading schedule for Pediatrics 3W and the Oncology family lounge. Wednesday's puppet show moved to 3:30 PM.\n\nThanks,\nDr. Elena Vasquez",
		"Dec 5", "", c_blue, .Primary, true, true, false, false, false, false, false)

	gmail_add_seed(4, "Child Life Studio", "studio@childrens-hospital.org", "me@childrens-hospital.org", "CL", c_purple,
		"Art Therapy Cart — Watercolor & Origami Restock",
		"Thank you for organizing the washable watercolor sets and origami paper donation for Floor 4...",
		"Hi!\n\nThank you so much for organizing the washable watercolor sets and origami paper donation. The kids on Floor 4 already filled two display boards this afternoon!",
		"Dec 5", "", c_purple, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(5, "Hospital Pharmacy", "pharmacy@childrens-hospital.org", "me@childrens-hospital.org", "HP", c_red,
		"Allergy-Safe Snack Cart Restock Confirmed",
		"Nut-free, gluten-free, and dairy-free snack packs arrived at Central Supply this morning...",
		"Quick confirmation:\n\nNut-free, gluten-free, and dairy-free snack packs have arrived at Central Supply and are tagged for delivery to the Family Resource Center.",
		"Dec 4", "", c_red, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(6, "Supply Orders", "orders@medequip-kids.org", "me@childrens-hospital.org", "SO", c_green,
		"Order Receipt #4089 — 24 Protective Silicone Tablet Cases",
		"Thank you for your order! Your shipment of 24 kid-safe pastel tablet bumpers is on the way...",
		"Order #4089 Confirmed:\n- 24x Kid-Safe Silicone Tablet Cases (Pastel Mint / Sky Blue)\n- Estimated delivery: Dec 8",
		"Dec 4", "", c_green, .Primary, false, false, false, false, false, false, false, true)

	gmail_add_seed(7, "Marcus Chen", "mchen@childrens-hospital.org", "me@childrens-hospital.org", "MC", c_blue,
		"Music Therapy Ukulele & Chime Cart Schedule",
		"Friday morning's acoustic visit will start in Sunroom 2A at 10:15 AM before moving upstairs...",
		"Hi team,\n\nFriday morning's acoustic visit will start in Sunroom 2A at 10:15 AM before moving up to Floor 3.",
		"Dec 1", "", c_blue, .Primary, true, false, false, false, false, false, false)

	gmail_add_seed(8, "Family Resource Desk", "desk@childrens-hospital.org", "me@childrens-hospital.org", "FR", c_amber,
		"Bilingual Welcome Booklets Printed & Ready",
		"200 copies of the illustrated family welcome guide are ready for pickup at the main desk...",
		"Hi!\n\n200 copies of the illustrated bilingual family welcome guide are boxed and ready at the main welcome desk.",
		"Nov 30", "", c_amber, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(9, "Nurse Priya Nair", "pnair@childrens-hospital.org", "me@childrens-hospital.org", "PN", c_teal,
		"Quiet Hours Display Brightness Preset Update",
		"Evening warm-light mode now activates automatically at 8:00 PM across all hallway kiosks...",
		"Evening warm-light mode now activates automatically at 8:00 PM across all hallway kiosks and bedside units.",
		"Nov 30", "", c_teal, .Primary, true, false, false, false, false, false, false)

	gmail_add_seed(10, "IT Security", "security@childrens-hospital.org", "me@childrens-hospital.org", "IT", c_indigo,
		"Annual Workstation Badge Tap Renewal Completed",
		"Your smartcard tap-to-sign-in certificate has been renewed for the next 12 months...",
		"Your smartcard tap-to-sign-in certificate has been renewed cleanly for the next 12 months. No further action is required.",
		"Nov 30", "", c_indigo, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(11, "Therapy Dogs Program", "paws@childrens-hospital.org", "me@childrens-hospital.org", "TD", c_amber,
		"Barnaby & Maple Thursday Visit Roster",
		"Both golden retrievers are cleared for Thursday's 2:00 PM lobby and playroom visits...",
		"Good news! Both Barnaby and Maple are cleared for Thursday's 2:00 PM playroom visits.",
		"Nov 30", "", c_amber, .Primary, false, true, false, false, false, false, false)

	gmail_add_seed(12, "Book Cart Library", "books@childrens-hospital.org", "me@childrens-hospital.org", "BC", c_green,
		"✅ New Pop-Up Storybooks Added to Rolling Cart #3",
		"Added 35 board books, dinosaur pop-up books, and illustrated space atlases...",
		"We just added 35 new board books, dinosaur pop-up books, and illustrated space atlases to Rolling Cart #3.",
		"Nov 29", "", c_green, .Primary, false, false, false, false, false, false, false, true)

	gmail_add_seed(13, "Facilities Team", "facilities@childrens-hospital.org", "me@childrens-hospital.org", "FT", c_blue,
		"Courtyard Fountain & Fairy Lights Winter Check",
		"Completed timer setup for the garden courtyard string lights visible from Wing A windows...",
		"Completed the timer setup for the garden courtyard string lights so children in Wing A can see them from 5:00 PM to 9:00 PM.",
		"Nov 29", "", c_blue, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(14, " Volunteer Services", "volunteers@childrens-hospital.org", "me@childrens-hospital.org", "VS", c_purple,
		"New Orientation Packet for Weekend Helpers",
		"Updated locker codes, badge pickup instructions, and hand-hygiene station map...",
		"Here is the updated orientation packet for weekend helpers, including badge pickup instructions and playroom guidelines.",
		"Nov 29", "", c_purple, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(15, "Biomedical Engineering", "biomed@childrens-hospital.org", "me@childrens-hospital.org", "BE", c_teal,
		" Quarterly Charger Dock Inspection Passed",
		"All USB-C charging carts in Wings A, B, and C passed electrical safety inspection...",
		"All USB-C multi-bay charging carts in Wings A, B, and C passed quarterly inspection this afternoon.",
		"Nov 29", "", c_teal, .Primary, false, false, false, false, false, false, false)

	gmail_add_seed(16, "Starlight Gaming", "kiosks@starlight-kids.org", "me@childrens-hospital.org", "SG", c_indigo,
		"Winter Co-op Puzzle Games Installed on Cart #2",
		"Four offline co-op puzzle and drawing titles have been preloaded for offline play...",
		"Four new offline co-op puzzle and drawing apps are ready on Rolling Gaming Cart #2.",
		"Nov 29", "", c_indigo, .Primary, false, false, false, false, false, false, false)

	// Promotions, Social, Updates & other folders
	gmail_add_seed(17, "Hospital Gift Shop", "shop@childrens-hospital.org", "me@childrens-hospital.org", "GS", c_green,
		"Winter Plushies & Warm Socks — Staff 20% Discount",
		"New arrival of soft fleece blankets and storybook bundles in the main lobby...",
		"Stop by the main lobby gift shop this week for 20% off storybook bundles and fleece blankets.",
		"Dec 1", "", c_green, .Promotions, false, false, false, false, false, false, false, true)

	gmail_add_seed(18, "Family Advisory Council", "families@childrens-hospital.org", "me@childrens-hospital.org", "FA", c_amber,
		"Courtyard Acoustic Sing-Along Recap & Photos",
		"Wonderful turnout at Friday's courtyard lullaby and hot cocoa gathering...",
		"Thank you to everyone who joined Friday's courtyard acoustic sing-along!",
		"Dec 3", "", c_amber, .Social, true, false, false, false, false, false, false)

	gmail_add_seed(19, "Portal Notifications", "portal@childrens-hospital.org", "me@childrens-hospital.org", "PN", c_blue,
		"Weekly Schedule Sync Completed",
		"Calendar shifts for Dec 7–14 have been published to the staff calendar...",
		"Your department shifts for Dec 7–14 have been published.",
		"Dec 4", "Updates", c_blue, .Updates, true, false, false, false, false, false, false)

	gmail_add_seed(20, "Dr. Hannah Park", "hpark@childrens-hospital.org", "me@childrens-hospital.org", "HP", c_indigo,
		"Re: Weekend Comfort Kit Packing List",
		"I'll bring the extra coloring books and sticker sheets Saturday morning...",
		"Sounds great! I will bring the extra coloring books and sticker sheets Saturday morning before rounds.",
		"Nov 28", "Schedules", c_blue, .Primary, false, false, false, true, false, false, false)

	gmail_add_seed(21, "me", "me@childrens-hospital.org", "volunteers@childrens-hospital.org", "ME", c_blue,
		"Welcome Note for New Volunteers",
		"Welcome to the weekend care team! Here is a quick map of Floors 2-4...",
		"Hi everyone,\n\nWelcome to the weekend care team! Here is a quick map of the playrooms and supply closets on Floors 2–4.",
		"Nov 28", "", c_blue, .Primary, false, false, false, false, false, true, false)

	gmail_add_seed(22, "Draft", "me@childrens-hospital.org", "supplies@childrens-hospital.org", "DR", c_amber,
		"January Craft Fair Supply Request",
		"Need 40 packs of washable markers and pastel construction paper...",
		"Need 40 packs of washable markers, safety scissors, and pastel construction paper for the January craft fair.",
		"Nov 27", "", c_amber, .Primary, false, false, false, false, false, false, true)

	gmail_add_seed(23, "Old Printer Notice", "it@childrens-hospital.org", "me@childrens-hospital.org", "IT", c_red,
		"Completed: Lobby Kiosk Toner Replacement",
		"Ticket #8821 has been closed and verified by floor support...",
		"Ticket #8821 has been resolved and verified.",
		"Nov 20", "", c_red, .Primary, false, false, false, false, true, false, false)

	gmail_add_seed(24, "me", DEMO_ACCOUNTS[0].email, "team@example.test", "ME", c_blue,
		"December volunteer check-in", "Reminder for the next volunteer check-in.",
		"Hi team,\n\nA quick reminder about our December volunteer check-in.",
		"Dec 8", "", {}, .Primary, false, false, false, false, false, false, false, is_scheduled = true)

	for &t in threads {
		t.important = t.id == 3 || t.id == 7
		if t.sender_email == "me@childrens-hospital.org" {t.sender_email = DEMO_ACCOUNTS[0].email}
		if t.recipient == "me@childrens-hospital.org" {t.recipient = DEMO_ACCOUNTS[0].email}
	}
	gmail_seed_category_mail(0)
	account_mailboxes[0] = threads
	threads = nil
	threads.allocator = context.allocator
	gmail_add_seed(50, "Demo Team", "team@example.test", DEMO_ACCOUNTS[1].email, "DT", c_blue,
		"Welcome to your demo inbox", "Try a reply, star this message, or archive it and use Undo.",
		"Hi Riley,\n\nThis is your local demo mailbox. Try composing a message to morgan@example.test. It will appear in your Sent folder.",
		"Dec 6", "", {}, .Primary, true, false, false, false, false, false, false)
	gmail_add_seed(51, "Community Library", "library@example.test", DEMO_ACCOUNTS[1].email, "CL", c_teal,
		"Saturday book swap", "The book swap starts at 10 a.m.",
		"Bring a book to trade at Saturday's book swap. See you at 10 a.m.!",
		"Dec 5", "", {}, .Primary, false, false, false, false, false, false, false)
	gmail_seed_category_mail(1)
	account_mailboxes[1] = threads
	threads = nil
	gmail_init_sidebar()
}

gmail_switch_account :: proc(account: int) {
	sati.close_window(&gmail_message_window)
	gmail_reset_sign_in()
	sidebar_dialog_open = false
	if active_account >= 0 {
		if compose_open {gmail_close_compose_save_draft()}
		account_mailboxes[active_account] = threads
	}
	active_account = account
	threads = account >= 0 ? account_mailboxes[account] : nil
	gmail_change_view(.Inbox)
	active_category = .Primary
	companion_panel = ""
	mail_more_open, search_options_open, select_menu_open = false, false, false
	pending_draft_id = -1
	gmail_clear_undo()
	delete(snackbar_msg)
	snackbar_msg = ""
	snackbar_active = false
}

demo_deinit :: proc() {
	delete(snackbar_msg)
	snackbar_msg = ""
	snackbar_active = false
	if active_account >= 0 {account_mailboxes[active_account] = threads}
	for &mailbox in account_mailboxes {
		for &t in mailbox {delete(t.replies)}
		delete(mailbox)
		mailbox = nil
	}
	gmail_deinit_sidebar()
	gmail_reset_sign_in()
	widgets_playground_deinit()
	delete(sign_in_query)
	sign_in_query = nil
	active_account = -1
	for s in owned_strings {
		delete(s)
	}
	delete(owned_strings)
	delete(undo_entries)
	delete(search_buf)
	delete(compose_to_buf)
	delete(compose_subj_buf)
	delete(compose_body_buf)
	delete(reply_buf)
	threads          = nil
	owned_strings    = nil
	undo_entries     = nil
	search_buf       = nil
	compose_to_buf   = nil
	compose_subj_buf = nil
	compose_body_buf = nil
	reply_buf        = nil
	demo_deinit_fonts()
	gmail_ready      = false
}

gmail_find_thread :: proc(id: int) -> ^Email_Thread {
	for &t in threads {
		if t.id == id {return &t}
	}
	return nil
}

gmail_in_inbox :: proc(t: ^Email_Thread) -> bool {
	return !t.archived && !t.snoozed && !t.trashed && !t.spam && !t.is_sent && !t.is_draft && !t.is_scheduled
}

gmail_matches_filter :: proc(t: ^Email_Thread, query: string) -> bool {
	if query != "" {
		if query == "in:trash" {return t.trashed}
		if query == "in:spam" {return t.spam && !t.trashed}
		if t.trashed || t.spam {return false}
		if query == "is:unread" {return t.unread}
		if query == "is:starred" {return t.starred}
		if query == "is:important" {return t.important}
		if query == "is:scheduled" {return t.is_scheduled}
		if query == "is:muted" {return t.muted}
		if strings.has_prefix(query, "from:") {
			return strings.equal_fold(t.sender_email, query[len("from:"):])
		}
		q := strings.to_lower(query, context.temp_allocator)
		return strings.contains(strings.to_lower(t.sender, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.sender_email, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.recipient, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.subject, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.snippet, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.body, context.temp_allocator), q) ||
		       strings.contains(strings.to_lower(t.label, context.temp_allocator), q)
	}

	if active_label_filter != "" {
		return !t.trashed && !t.spam && t.label == active_label_filter
	}

	switch active_folder {
	case .Inbox:     return gmail_in_inbox(t) && t.category == active_category
	case .Starred:   return t.starred && !t.trashed && !t.spam
	case .Snoozed:   return t.snoozed && !t.trashed && !t.spam
	case .Sent:      return (t.is_sent || len(t.replies) != 0) && !t.trashed && !t.spam
	case .Drafts:    return t.is_draft && !t.trashed && !t.spam
	case .Purchases: return t.is_purchase && !t.trashed && !t.spam
	case .Important: return t.important && !t.trashed && !t.spam
	case .Scheduled: return t.is_scheduled && !t.trashed && !t.spam
	case .All_Mail:  return !t.trashed && !t.spam
	case .Trash:     return t.trashed
	case .Spam:      return t.spam && !t.trashed
	}
	return false
}

gmail_unread_count :: proc(folder: Folder_Kind) -> int {
	n := 0
	for &t in threads {
		switch folder {
		case .Inbox:     if gmail_in_inbox(&t) && t.unread {n += 1}
		case .Starred:   if t.starred && !t.trashed && t.unread {n += 1}
		case .Snoozed:   if t.snoozed && !t.trashed && t.unread {n += 1}
		case .Drafts:    if t.is_draft && !t.trashed {n += 1}
		case .Purchases: if t.is_purchase && !t.trashed && t.unread {n += 1}
		case .Important: if t.important && !t.trashed && !t.spam && t.unread {n += 1}
		case .Scheduled: if t.is_scheduled && !t.trashed && !t.spam {n += 1}
		case .Sent, .All_Mail, .Trash, .Spam:
		}
	}
	return n
}

gmail_record_undo :: proc(t: ^Email_Thread) {
	append(&undo_entries, Undo_Entry{
		thread_id = t.id,
		archived  = t.archived,
		snoozed   = t.snoozed,
		trashed   = t.trashed,
		spam      = t.spam,
		unread    = t.unread,
		muted     = t.muted,
		category  = t.category,
		label     = t.label,
		label_color = t.label_color,
	})
}

gmail_clear_undo :: proc() {
	clear(&undo_entries)
	send_undo_id = -1
}

gmail_archive_threads :: proc(ids: []int) {
	gmail_clear_undo()
	for id in ids {
		if t := gmail_find_thread(id); t != nil {
			gmail_record_undo(t)
			t.archived = true
			t.snoozed = false
			t.selected = false
			if open_thread_id == id {open_thread_id = -1}
		}
	}
	if len(ids) == 1 {
		gmail_show_snackbar("Conversation archived.", with_undo = true)
	} else if len(ids) > 1 {
		gmail_show_snackbar(fmt.tprintf("%d conversations archived.", len(ids)), with_undo = true)
	}
}

gmail_snooze_threads :: proc(ids: []int) {
	gmail_clear_undo()
	for id in ids {
		if t := gmail_find_thread(id); t != nil {
			gmail_record_undo(t)
			t.snoozed = true
			t.archived = false
			t.selected = false
			if open_thread_id == id {open_thread_id = -1}
		}
	}
	if len(ids) == 1 {
		gmail_show_snackbar("Conversation snoozed.", with_undo = true)
	} else if len(ids) > 1 {
		gmail_show_snackbar(fmt.tprintf("%d conversations snoozed.", len(ids)), with_undo = true)
	}
}

gmail_trash_threads :: proc(ids: []int) {
	gmail_clear_undo()
	for id in ids {
		if t := gmail_find_thread(id); t != nil {
			gmail_record_undo(t)
			t.trashed = true
			t.selected = false
			if open_thread_id == id {open_thread_id = -1}
		}
	}
	if len(ids) == 1 {
		gmail_show_snackbar("Conversation moved to Trash.", with_undo = true)
	} else if len(ids) > 1 {
		gmail_show_snackbar(fmt.tprintf("%d conversations moved to Trash.", len(ids)), with_undo = true)
	}
}

gmail_set_spam :: proc(ids: []int, spam: bool) {
	gmail_clear_undo()
	for id in ids {
		if t := gmail_find_thread(id); t != nil && t.spam != spam {
			gmail_record_undo(t)
			t.spam = spam
			t.selected = false
			if open_thread_id == id {open_thread_id = -1}
		}
	}
	gmail_show_snackbar(spam ? "Moved to Spam." : "Removed from Spam.", with_undo = true)
}

gmail_mark_unread_threads :: proc(ids: []int, unread: bool) {
	gmail_clear_undo()
	for id in ids {
		if t := gmail_find_thread(id); t != nil {
			if t.unread != unread {gmail_record_undo(t)}
			t.unread = unread
			t.selected = false
			if unread && open_thread_id == id {open_thread_id = -1}
		}
	}
	gmail_show_snackbar(unread ? "Marked as unread." : "Marked as read.", with_undo = true)
}

gmail_perform_undo :: proc() {
	for u in undo_entries {
		if t := gmail_find_thread(u.thread_id); t != nil {
			t.archived = u.archived
			t.snoozed  = u.snoozed
			t.trashed  = u.trashed
			t.spam     = u.spam
			t.unread   = u.unread
			t.muted    = u.muted
			t.category = u.category
			t.label    = u.label
			t.label_color = u.label_color
		}
	}
	if t := gmail_find_thread(send_undo_id); t != nil {
		t.is_sent = false
		t.is_draft = true
		t.sender = "Draft"
		t.initials = "DR"
		if !compose_open {gmail_open_draft(t)}
		if open_thread_id == t.id {open_thread_id = -1}
	}
	gmail_clear_undo()
	snackbar_active = false
	delete(snackbar_msg)
	snackbar_msg = ""
}

gmail_open_compose_new :: proc() {
	if compose_open {
		compose_minimized = false
		return
	}
	clear(&compose_to_buf)
	clear(&compose_subj_buf)
	clear(&compose_body_buf)
	compose_editing_id = -1
	compose_error = ""
	compose_minimized = false
	compose_open = true
}

gmail_open_draft :: proc(t: ^Email_Thread) {
	clear(&compose_to_buf)
	clear(&compose_subj_buf)
	clear(&compose_body_buf)
	if len(t.recipient) > 0 {append(&compose_to_buf, ..transmute([]u8)t.recipient)}
	if len(t.subject) > 0 {append(&compose_subj_buf, ..transmute([]u8)t.subject)}
	if len(t.body) > 0 {append(&compose_body_buf, ..transmute([]u8)t.body)}
	compose_editing_id = t.id
	compose_error = ""
	compose_minimized = false
	compose_open = true
}

gmail_close_compose_save_draft :: proc() {
	has_content := len(compose_to_buf) > 0 || len(compose_subj_buf) > 0 || len(compose_body_buf) > 0
	if has_content || compose_editing_id >= 0 {
		to := strings.trim_space(string(compose_to_buf[:]))
		subj := strings.trim_space(string(compose_subj_buf[:]))
		body := string(compose_body_buf[:])
		if compose_editing_id >= 0 {
			if t := gmail_find_thread(compose_editing_id); t != nil {
				t.recipient = gmail_clone_str(to)
				t.subject = gmail_clone_str(subj)
				t.body = gmail_clone_str(body)
				t.snippet = t.body
				t.time = "Just now"
			}
		} else {
			id := next_thread_id
			next_thread_id += 1
			gmail_add_seed(
				id, "Draft", demo_accounts[active_account].email, gmail_clone_str(to), "DR",
				sati.RGBA{0.890, 0.455, 0.000, 1},
				gmail_clone_str(subj), gmail_clone_str(body), gmail_clone_str(body),
				"Just now", "", sati.RGBA{}, .Primary, false, false, false, false, false, false, true,
			)
		}
	}
	clear(&compose_to_buf)
	clear(&compose_subj_buf)
	clear(&compose_body_buf)
	compose_editing_id = -1
	compose_error = ""
	compose_open = false
}

gmail_discard_compose :: proc() {
	if compose_editing_id >= 0 {
		if t := gmail_find_thread(compose_editing_id); t != nil {
			t.trashed = true
		}
	}
	clear(&compose_to_buf)
	clear(&compose_subj_buf)
	clear(&compose_body_buf)
	compose_editing_id = -1
	compose_error = ""
	compose_open = false
	gmail_clear_undo()
	gmail_show_snackbar("Draft discarded.")
}

gmail_recipients_valid :: proc(value: string) -> bool {
	for raw in strings.split(value, ",", context.temp_allocator) {
		address := strings.trim_space(raw)
		at := strings.index_byte(address, '@')
		if at <= 0 || at == len(address) - 1 || strings.contains(address[at+1:], "@") ||
		   strings.contains_any(address, " \t\r\n<>;") {return false}
	}
	return value != ""
}

gmail_send_compose :: proc() {
	to := strings.trim_space(string(compose_to_buf[:]))
	if !gmail_recipients_valid(to) {
		compose_error = "Please specify at least one valid recipient."
		return
	}
	subj := strings.trim_space(string(compose_subj_buf[:]))
	body := string(compose_body_buf[:])
	sent_id := compose_editing_id

	if compose_editing_id >= 0 {
		if t := gmail_find_thread(compose_editing_id); t != nil {
			t.sender = "me"
			t.sender_email = demo_accounts[active_account].email
			t.initials = "ME"
			t.recipient = gmail_clone_str(to)
			t.subject = gmail_clone_str(subj)
			t.body = gmail_clone_str(body)
			t.snippet = t.body
			t.time = "Just now"
			t.is_draft = false
			t.is_sent = true
		}
	} else {
		id := next_thread_id
		sent_id = id
		next_thread_id += 1
		gmail_add_seed(
			id, "me", demo_accounts[active_account].email, gmail_clone_str(to), "ME",
			sati.RGBA{0.102, 0.451, 0.910, 1},
			gmail_clone_str(subj), gmail_clone_str(body), gmail_clone_str(body),
			"Just now", "", sati.RGBA{}, .Primary, false, false, false, false, false, true, false,
		)
	}
	clear(&compose_to_buf)
	clear(&compose_subj_buf)
	clear(&compose_body_buf)
	compose_editing_id = -1
	compose_error = ""
	compose_open = false
	gmail_clear_undo()
	send_undo_id = sent_id
	gmail_show_snackbar("Saved to Sent (offline demo).", with_undo = true)
}

gmail_send_reply :: proc(thread_id: int) {
	if len(strings.trim_space(string(reply_buf[:]))) == 0 {return}
	if t := gmail_find_thread(thread_id); t != nil {
		body := gmail_clone_str(string(reply_buf[:]))
		append(&t.replies, Email_Reply{
			sender = "You",
			email  = demo_accounts[active_account].email,
			time   = "Just now",
			body   = body,
		})
		clear(&reply_buf)
		reply_open = false
		gmail_clear_undo()
		gmail_show_snackbar("Reply saved (offline demo).")
	}
}
