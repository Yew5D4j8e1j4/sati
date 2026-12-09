package main

import "core:strings"
import "core:testing"

@(test)
gmail_fixture_mailboxes :: proc(test: ^testing.T) {
	demo_init(nil)
	defer demo_deinit()
	ids := make(map[int]bool, context.temp_allocator)
	for &mailbox, account in account_mailboxes {
		counts: [Category_Kind]int
		rich, suspicious, spam: int
		for &thread in mailbox {
			testing.expect(test, !ids[thread.id], "thread IDs must be unique across accounts")
			ids[thread.id] = true
			if gmail_in_inbox(&thread) {counts[thread.category] += 1}
			if thread.fixture_format != .Plain {
				rich += 1
				testing.expect_value(test, thread.recipient, demo_accounts[account].email)
			}
			if thread.fixture_format == .Suspicious {suspicious += 1}
			if thread.spam {spam += 1}
			if thread.fixture_link != "" {
				testing.expect(test, strings.has_prefix(thread.fixture_link, "https://"))
				testing.expect(test, strings.contains(thread.fixture_link, ".example.test/"))
			}
		}
		for count in counts {testing.expect(test, count >= PAGE_SIZE)}
		testing.expect(test, rich > 0 && suspicious > 0 && spam > 0)
	}
}
