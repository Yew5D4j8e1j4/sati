package main

import sati "../../src"
import "core:fmt"

Gmail_Fixture_Format :: enum {Plain, Newsletter, Invitation, Receipt, Alert, Suspicious}

Gmail_Mail_Fixture :: struct {
	sender, mailbox, initials, subject, body: string,
	format: Gmail_Fixture_Format,
	link, file: string,
}

GMAIL_INBOX_FIXTURES :: [Category_Kind][8]Gmail_Mail_Fixture{
	.Primary = {
		{"Avery", "avery", "A", "Coffee before the market?", "I’ll be near the market around ten. If you’re free, let’s grab coffee and catch up before the stalls get busy.", .Plain, "", ""},
		{"Jules", "jules", "J", "Re: Kitchen shelf dimensions", "I measured the recess again: the narrowest point is 76 cm. Let’s buy the shorter shelf and leave room on either side.", .Plain, "", ""},
		{"Harbor Library", "library", "HL", "Your book is ready for pickup", "A copy has come in and will be held at the front desk through Friday. Bring your library card or the pickup email.", .Plain, "", ""},
		{"Neighborhood Desk", "desk", "ND", "Lobby keypad replacement", "The technician will be in the building from 9:00 to 11:00. The side entrance stays open during the work.", .Alert, "", ""},
		{"Sam Rivera", "sam", "SR", "Notes from our planning call", "We picked the smaller room and moved registration to the main desk. The last page has a short list of things to confirm.", .Receipt, "", "planning-notes.pdf"},
		{"Weekend Table", "weekendtable", "WT", "Dinner on Saturday", "We’re making a big tray of lasagna. Please let us know if you’re bringing anyone or need a vegetarian portion.", .Invitation, "https://weekendtable.example.test/rsvp", ""},
		{"Nia", "nia", "N", "Photos from the walk", "The light came out just as we reached the bridge. I picked a few photos to share at the next meetup.", .Plain, "", ""},
		{"Local Credit Desk", "credit-desk", "CD", "An unexpected payment request", "This simulated message claims that a balance must be settled before the end of the day. The sender and destination are part of the training mailbox.", .Suspicious, "https://billing-review.example.test/payment", ""},
	},
	.Promotions = {
		{"Fern & Finch", "fern-finch", "FF", "The winter reading sale", "Paperbacks, journals and desk lamps are on the front table this week. Sale pricing is marked on the shelf.", .Newsletter, "https://fern-finch.example.test/sale", ""},
		{"Bramble Coffee", "bramble", "BC", "Two new coffees just landed", "Try the cocoa-forward house roast or a lighter citrus blend. Our tasting notes are in this month’s newsletter.", .Newsletter, "https://bramble.example.test/menu", ""},
		{"Market District", "marketdistrict", "MD", "Weekend market offers", "The bakery has a bread-and-jam bundle, and the ceramics table is clearing older glazes. Both are while supplies last.", .Newsletter, "https://marketdistrict.example.test/offers", ""},
		{"Signal Sound", "signalsound", "SS", "Refurbished headphones back in stock", "The latest batch has been cleaned and tested, with a fresh set of pads included.", .Newsletter, "https://signalsound.example.test/catalog", ""},
		{"Common Ground Classes", "classes", "CG", "Early pricing for the ceramics workshop", "The class covers hand-building a small bowl and glazing it in a second session. Aprons and tools are included.", .Invitation, "https://commonground.example.test/classes", ""},
		{"Blue Basket", "bluebasket", "BB", "Your weekend grocery picks", "Here are this week’s seasonal staples and a recipe that uses most of them in one pot.", .Plain, "", ""},
		{"Lumen Cycling", "lumen", "LC", "Tune-up packages and winter gear", "Drop off your bike by Thursday for a weekend pickup. Reflective straps are on the accessories rack.", .Newsletter, "https://lumen.example.test/tune-ups", ""},
		{"Reward Survey", "reward-survey", "RS", "Unsolicited survey reward", "This simulated giveaway claims a prize is available after a survey. It illustrates a reward scam with an unrelated destination.", .Suspicious, "https://bonus-claim.example.test/survey", ""},
	},
	.Social = {
		{"Maple Makers", "maplemakers", "MM", "Someone replied to your project", "The comments have a suggestion for finishing the edges and a photo showing how the corner joint was assembled.", .Plain, "", ""},
		{"Book Circle", "bookcircle", "BC", "Pick our next book", "There are three options on the shortlist. Vote for the one you’d actually want to finish before the next meeting.", .Invitation, "https://bookcircle.example.test/poll", ""},
		{"Weekend Walkers", "walkers", "WW", "New route posted for Sunday", "We’ll use the shorter loop because part of the river trail is closed. Meet by the south gate and wear shoes you don’t mind getting wet.", .Invitation, "https://walkers.example.test/events", ""},
		{"Photo Commons", "photocommons", "PC", "Your photo was added to a collection", "The winter light collection is now up. The editors included a few horizon shots and a pair of portraits.", .Newsletter, "https://photocommons.example.test/collections", ""},
		{"Community Board", "community-board", "CB", "Updates from four groups you follow", "The repair group posted Saturday hours, the seed swap has a date, and the bulletin board has new volunteer shifts.", .Newsletter, "https://community-board.example.test/digest", ""},
		{"Rooftop Cinema Club", "cinemaclub", "RC", "The poll results are in", "We’re watching the mystery film first. Bring a cushion if you plan to sit in the back row.", .Plain, "", ""},
		{"Sketch Exchange", "sketchexchange", "SE", "You have a new sketch prompt", "Draw a familiar room from an unfamiliar angle. The thread will stay open through the weekend.", .Plain, "", ""},
		{"Profile Review Desk", "profile-review", "PR", "Unexpected profile verification notice", "This simulated message claims a social account is under review. The displayed address is a reserved test destination.", .Suspicious, "https://profile-confirm.example.test/review", ""},
	},
	.Updates = {
		{"Parcel Harbor", "parcelharbor", "PH", "Package delivered to the front desk", "The parcel was left with the reception team. Pickup is available after the desk opens.", .Receipt, "https://parcelharbor.example.test/receipt", "delivery-confirmation.pdf"},
		{"City Water Desk", "citywater", "CW", "Your monthly statement is ready", "This statement includes the latest meter reading and an itemized summary for the billing period.", .Receipt, "https://citywater.example.test/statements", "monthly-statement.pdf"},
		{"Juniper Dental", "juniper", "JD", "Appointment reminder", "Your visit is on the calendar. Please arrive a few minutes early if your contact information needs updating.", .Invitation, "https://juniper.example.test/appointments", ""},
		{"Harbor Rail", "harborrail", "HR", "Service change for the morning route", "The first train will leave from the alternate platform. Follow the signs from the main entrance.", .Alert, "https://harborrail.example.test/service", ""},
		{"Cloud Shed", "cloudshed", "CS", "Weekly backup report", "Your files were checked overnight. The report lists the folders included and notes a skipped temporary cache.", .Receipt, "", "backup-summary.txt"},
		{"Northside Books", "northside", "NB", "Order confirmation", "Your order is queued for packing. The receipt includes a summary of the items and the estimated pickup window.", .Receipt, "https://northside.example.test/orders", "order-receipt.pdf"},
		{"Accessible Arts Center", "artscenter", "AC", "The rehearsal room has changed", "We’ll meet in the smaller hall next to the lift. The previous room booking has been released.", .Plain, "", ""},
		{"Parcel Exception Desk", "parcel-exception", "PE", "An unexpected delivery fee", "This simulated delivery scam asks for a small fee to release a parcel. The sender and destination do not match the sample courier above.", .Suspicious, "https://parcel-release.example.test/fee", ""},
	},
}

gmail_seed_category_mail :: proc(account: int) {
	fixtures := GMAIL_INBOX_FIXTURES
	recipient := demo_accounts[account].email
	dates := [?]string{"Dec 7", "Dec 4", "Dec 2", "Nov 28", "Nov 24", "Nov 20", "Nov 16"}
	subject_suffixes := [?]string{"", " — latest update", " — evening edition", " — this week", " — follow-up", " — reminder", " — earlier notice"}
	colors := [?]u32{0x1967d2, 0x00897b, 0x7e57c2, 0xc26401}
	for category in Category_Kind {
		for date, edition in dates {
			for i in 0 ..< len(fixtures[category]) {
				index := (i + account * 3 + edition) % len(fixtures[category])
				f := fixtures[category][index]
				id := 1000 + account * 1000 + int(category) * 100 + edition * 10 + index
				thread := Email_Thread{
					id = id, sender = f.sender,
					sender_email = gmail_clone_str(fmt.tprintf("%s@example.test", f.mailbox)),
					recipient = recipient, initials = f.initials,
					avatar_color = gmail_color(colors[(index + account) % len(colors)]),
					subject = gmail_clone_str(fmt.tprintf("%s%s", f.subject, subject_suffixes[edition])),
					snippet = f.body, body = f.body, time = date, category = category,
					important = category == .Primary && index == 2 && edition == 0,
					unread = (index + edition + account) % 5 == 0,
					starred = (index * 3 + edition + account) % 17 == 0,
					is_purchase = f.format == .Receipt && f.file != "" && category == .Updates,
					fixture_format = f.format, fixture_link = f.link, fixture_file = f.file,
				}
				thread.replies.allocator = context.allocator
				append(&threads, thread)
			}
		}
	}
	// Extra samples already routed to Spam; inbox category counts are independent.
	for category in Category_Kind {
		f := fixtures[category][7]
		append(&threads, Email_Thread{
			id = 3000 + account * 10 + int(category), sender = f.sender,
			sender_email = gmail_clone_str(fmt.tprintf("%s@example.test", f.mailbox)),
			recipient = recipient, initials = f.initials,
			avatar_color = gmail_color(0xb3261e), subject = f.subject, snippet = f.body, body = f.body,
			time = "Dec 7", category = category, spam = true, unread = true,
			fixture_format = .Suspicious, fixture_link = f.link,
		})
	}
}

gmail_render_fixture_body :: proc(t: ^Email_Thread, gp: Gmail_Palette, ctx: ^sati.Context) {
	title, badge, action := t.sender, "NEWSLETTER", "View newsletter"
	accent, tint := gmail_color(0x0b57d0), gmail_color(0xe8f0fe)
	switch t.fixture_format {
	case .Plain:
	case .Newsletter:
	case .Invitation:
		badge, action = "INVITATION", "View invitation"
		accent, tint = gmail_color(0x146c2e), gmail_color(0xe6f4ea)
	case .Receipt:
		badge, action = "CONFIRMATION", "View details"
	case .Alert:
		badge, action = "SERVICE NOTICE", "View update"
		accent, tint = gmail_color(0x794d00), gmail_color(0xfef7e0)
	case .Suspicious:
		title, badge, action = "This message looks suspicious", "SIMULATED SCAM", "Inspect demo link"
		accent, tint = gmail_color(0xb3261e), gmail_color(0xfce8e6)
	}
	if gmail_dark {
		tint = gp.surface_hover
		accent = t.fixture_format == .Suspicious ? gp.error_red : gp.primary
	}
	outline := [1]sati.Border{{width = sati.insets(1), color = gp.border}}
	sati.box({
		width = sati.grow(max = 680), layout_direction = .TopToBottom,
		color = gp.surface, border = outline[:], corner_radius = sati.corners(16),
		clip = {horizontal = true, vertical = true},
	}, "formatted_mail", ctx)
	{
		sati.box({
			width = sati.grow(), padding = sati.insets(18), child_gap = 6,
			layout_direction = .TopToBottom, color = tint,
		}, "mail_banner", ctx)
		sati.text(badge, {font_size = 11, color = accent}, ctx)
		sati.text(title, {font_size = 23, color = gp.text, wrap_mode = .Words}, ctx)
	}
	{
		sati.box({
			width = sati.grow(), padding = sati.insets(18), child_gap = 14,
			layout_direction = .TopToBottom,
		}, "mail_content", ctx)
		sati.text(t.body, {font_size = 14, color = gp.text, wrap_mode = .Words}, ctx)
		if t.fixture_file != "" {
			sati.box({
				width = sati.grow(), padding = sati.insets(10), child_gap = 8,
				layout_direction = .LeftToRight, alignment = {y = .Center},
				color = gp.row_read_bg, corner_radius = sati.corners(8),
			}, "sample_attachment", ctx)
			draw_ms_icon(ICON_ATTACH_FILE, 18, gp.text_muted, ctx = ctx)
			sati.text(fmt.tprintf("%s · sample attachment", t.fixture_file), {font_size = 13, color = gp.text}, ctx)
		}
		if t.fixture_link != "" {
			{
				sati.box({
					height = sati.fixed(36), padding = {left = 14, right = 14}, alignment = {y = .Center},
					color = tint, corner_radius = sati.corners(18),
				}, "fixture_action", ctx)
				r := sati.interact({}, {}, ctx)
				if r.hovered || r.focused {
					sati.draw_rect({0, 0, 1, 1}, gp.surface_hover, sati.corners(18), .Normalized, .Background, ctx)
					sati.set_cursor(.Pointer, ctx)
				}
				if r.activated {gmail_show_snackbar("Demo link only. Nothing was opened.")}
				sati.text(action, {font_size = 14, color = accent}, ctx)
			}
			sati.text(t.fixture_link, {font_size = 12, color = gp.text_muted, wrap_mode = .Words}, ctx)
		}
	}
}
