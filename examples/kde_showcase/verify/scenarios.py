import datetime
import re


def controls(app):
    d = app.desktop
    x, y, width, height = app.bounds("Slider")
    # The current slider jumps to the track click and immediately grabs the thumb.
    mark = app.trace.mark()
    app.move(x + 10 + round((width - 20) * .60), y + height // 2)
    d.button("left", True)
    app.expect("slider value=60", mark)
    mark = app.trace.mark()
    app.move(x + width - 1, y + height // 2)
    app.expect("slider value=100", mark)
    mark = app.trace.mark()
    app.move(x + 10 + round((width - 20) * .51), y + height // 2)
    app.expect("slider value=51", mark)
    d.button("left", False)
    app.image("slider")

    mark = app.trace.mark()
    app.move(x + width // 2, y + height // 2)
    d.button("middle", True)
    app.expect("slider value=50", mark)
    mark = app.trace.mark()
    app.move(x + width - 1, y + height // 2)
    app.expect("slider value=100", mark)
    mark = app.trace.mark()
    app.move(x - 30, y + height // 2)
    app.expect("slider value=0", mark)
    mark = app.trace.mark()
    app.move(x + 9 + round((width - 20) * .30), y + height // 2)
    app.expect("slider value=30", mark)
    app.move(x + round(width * .31), y + height + 10)
    d.button("middle", False)
    mark = app.trace.mark()
    d.key("End")
    app.expect("slider value=100", mark)

    x, y, width, height = app.bounds("Dial")
    for dx, dy, value in [(99, 50, 20), (50, 1, 27), (1, 50, 20), (50, 99, 13), (50, 50, 20)]:
        mark = app.trace.mark()
        app.click(x + dx, y + dy)
        app.expect(f"dial value={value}", mark)
    mark = app.trace.mark()
    app.move(x + width // 2 - 5, y + height - 1)
    d.button("left", True)
    app.expect("dial value=0", mark)
    mark = app.trace.mark()
    app.move(x + width // 2 + 5, y + height - 1)
    app.expect("dial value=100", mark)
    mark = app.trace.mark()
    app.move(x + width // 2 - 5, y + height - 1)
    app.expect("dial value=0", mark)
    d.button("left", False)

    x, y, _, _ = app.bounds("Time")
    app.click(x + 8, y + 16)
    for keys, value in [(["Up"], "10:30 AM"), (["ctrl+Right", "Down"], "10:29 AM"),
                        (["ctrl+Right", "Up"], "10:29 PM")]:
        mark = app.trace.mark()
        d.key(*keys)
        app.expect(f"time value={value}", mark)

    x, y, _, _ = app.bounds("Shortcut")
    app.click(x + 40, y + 16)
    mark = app.trace.mark()
    d.key("ctrl+j")
    app.expect("shortcut pending=true value=Ctrl+J", mark)
    mark = app.trace.mark()
    d.key("ctrl+shift+f")
    app.expect("shortcut pending=true value=Ctrl+J, Ctrl+Shift+F", mark)
    app.image("shortcut-pending")
    app.expect("shortcut pending=false value=Ctrl+J, Ctrl+Shift+F", mark)
    app.image("shortcut-finished")

    app.click(680, 125)
    d.type("Breeze")
    app.expect("name value=Breeze")
    mark = app.trace.mark()
    app.click(984, 125)
    app.expect("name value=", mark)
    app.click(680, 163)
    d.key("ctrl+a")
    d.type("Travel")
    d.key("Return")
    app.expect("combo accepted=Travel")
    app.click(984, 163)
    app.image("combo-choices")
    d.key("Escape")

    x, y, width, _ = app.bounds("Date")
    app.click(x + width - 10, y + 16)
    app.image("calendar-open")
    app.click(x + 145, y + 46)
    app.image("calendar-months")
    app.click(x + 138, y + 137)
    app.click(x + 223, y + 46)
    d.key("ctrl+a")
    d.type("2031")
    d.key("Return")
    app.click(x + 318, y + 108)
    app.expect("date value=3/1/31")
    app.image("calendar-chosen")
    app.click(x + width - 10, y + 16)
    mark = app.trace.mark()
    d.key("Right")
    app.expect("date value=3/2/31", mark)
    mark = app.trace.mark()
    d.key("Escape")
    app.expect("date value=3/1/31", mark)


def layouts(app):
    d = app.desktop
    app.image("tabs-before")
    x, y, _, _ = app.bounds("Tabs")
    app.move(x + 120, y + 15)
    d.button("left", True)
    app.expect("tabs selected=2 order=1,2,3 moved=false")
    since_press = app.trace.mark()
    wire_mark = app.wire.mark()
    app.move(x + 127, y + 15)
    app.wire.wait(lambda line: re.search(r"wl_pointer#\d+\.motion\(", line), wire_mark, "sub-threshold motion")
    assert not any("moved=true" in line for line in app.trace.lines[since_press:])
    for dx in (132, 138, 152, 164, 194, 214, 234):
        app.move(x + dx, y + 15)
    app.expect("tabs selected=2 order=1,3,2 moved=true", since_press)
    app.image("tabs-mid-drag")
    d.button("left", False)
    app.image("tabs-reordered")
    mark = app.trace.mark()
    d.key("Left")
    app.expect("tabs selected=3 order=1,3,2 moved=false", mark)
    app.click(142, 125)
    app.expect("scroll item=1 checked=true")
    d.command("scroll 8")
    app.image("layout-scroll")
    app.click(166, 90)
    app.click(173, 141)
    app.expect("layout section=1")
    d.key("Down")
    app.expect("layout section=2")


def dialogs(app):
    d = app.desktop
    child = app.dialog("Title", "Enter title", (200, 116), 270, 246)
    app.image("title-open", child)
    before = d.window(app.wid)["layout"]
    origin = d.window(child)["layout"]["tile_pos_in_workspace_view"]
    d.action("move-floating-window", "--id", child, "--x", "+120", "--y", "+80")
    d.wait_window(lambda: d.window(child)["layout"]["tile_pos_in_workspace_view"] != origin, "dialog move")
    assert d.window(app.wid)["layout"] == before
    d.action("set-window-width", "--id", child, "280")
    app.find_window("Enter title", (280, 116))
    mark = app.trace.mark()
    app.click(270, 166)
    assert "dialog opened=Color" not in app.trace.lines[mark:]
    d.action("focus-window", "--id", child)
    d.type("Breeze title")
    d.key("Return")
    app.expect("dialog result=Breeze title", mark)
    app.dialog_closed("Title", child, mark)

    child = app.dialog("Title", "Enter title", (200, 116), 270, 246)
    mark = app.trace.mark()
    d.action("close-window", "--id", child)
    app.dialog_closed("Title", child, mark)
    assert not any(line.startswith("dialog result=") for line in app.trace.lines[mark:])

    child = app.dialog("Color", "Choose color", (546, 450), 270, 166)
    app.expect("color initial=#95979a")
    app.image("color-open", child)
    mark = app.trace.mark()
    app.click(25, 45, child)
    app.click(405, 416, child)
    app.expect("dialog result=#000000", mark)
    app.dialog_closed("Color", child, mark)

    child = app.dialog("Font", "Choose font", (500, 360), 270, 206)
    app.image("font-open", child)
    for width, height, size, capture in [(720, 510, (720, 510), "font-wide"),
                                         (300, 300, (353, 351), "font-minimum"),
                                         (500, 360, (500, 360), None)]:
        d.action("set-window-width", "--id", child, width)
        d.action("set-window-height", "--id", child, height)
        app.find_window("Choose font", size)
        if capture:
            app.image(capture, child)
    app.click(265, 247, child)
    d.type("Z")
    app.expect("font sample=ZAaBbYyZz")
    app.click(477, 247, child)
    d.type("Q")
    app.expect("font sample=ZAaBbYyZzQ")
    app.click(28, 207, child)
    app.click(28, 235, child)
    app.image("font-effects", child)
    app.click(440, 44, child)
    d.key("Down")
    app.expect("font size=11")
    app.image("font-size-step", child)
    mark = app.trace.mark()
    d.key("ctrl+a")
    d.type("18")
    d.key("Return")
    app.expect("dialog result=Noto Sans, 18 pt", mark)
    app.dialog_closed("Font", child, mark)

    child = app.dialog("Font", "Choose font", (500, 360), 270, 206)
    mark = app.trace.mark()
    app.click(440, 44, child)
    d.key("ctrl+a")
    d.type("72")
    app.expect("font size=72", mark)
    app.image("font-72pt", child)
    d.key("Escape")
    app.dialog_closed("Font", child, mark)
    assert not any(line.startswith("dialog result=") for line in app.trace.lines[mark:])

    child = app.dialog("Question", "Keep draft?", (254, 124), 270, 287)
    app.image("question-open", child)
    mark = app.trace.mark()
    d.key("Escape")
    app.expect("dialog result=Draft discarded", mark)
    app.dialog_closed("Question", child, mark)


def editors(app):
    d = app.desktop
    app.image("editor-initial")
    app.click(550, 177)
    d.key("ctrl+End")
    d.type("X")
    app.expect("rich text bytes=97")
    mark = app.trace.mark()
    app.click(642, 127)
    app.expect("rich text bytes=96", mark)
    app.image("editor-after-undo")
    for keys, expected in [
        (("ctrl+End", "Return"), "rich blocks=5 bullets=3"),
        (("BackSpace",), "rich blocks=5 bullets=2"),
        (("ctrl+z",), "rich blocks=5 bullets=3"),
        (("ctrl+shift+z",), "rich blocks=5 bullets=2"),
        (("BackSpace",), "rich blocks=4 bullets=2"),
        (("ctrl+a", "ctrl+c", "ctrl+End", "Return", "Return", "ctrl+v"), "rich blocks=8 bullets=4"),
        (("ctrl+z", "ctrl+z", "ctrl+z"), "rich blocks=4 bullets=2"),
        (("ctrl+a",), "rich selection=0:96"),
    ]:
        mark = app.trace.mark()
        d.key(*keys)
        app.expect(expected, mark)
    mark = app.trace.mark()
    app.click(560, 127)
    app.expect("rich bold toggled", mark)
    app.click(642, 127)
    x, y, _, _ = app.bounds("Editor_Split")
    mark = app.trace.mark()
    app.move(x, y + 200)
    d.button("left", True)
    app.move(x + 320, y + 200)
    app.expect("editor split=709", mark)
    d.button("left", False)
    app.image("editor-narrow")
    mark = app.trace.mark()
    app.click(885, 291)
    app.expect("rich caret=71", mark)


def views(app):
    for x, order in [
        (480, "Cover.png,Guide.md,main.cpp,Notes.md,pages.cpp,pages.h,Photo.png,Preview.png,Release.md"),
        (810, "main.cpp,pages.cpp,pages.h,Guide.md,Notes.md,Release.md,Cover.png,Photo.png,Preview.png"),
        (810, "Cover.png,Photo.png,Preview.png,Guide.md,Notes.md,Release.md,main.cpp,pages.cpp,pages.h"),
    ]:
        mark = app.trace.mark()
        app.click(x, 90)
        app.expect(f"table order={order}", mark)
    app.image("views-type-sort")


def kde_widgets(app):
    d = app.desktop
    app.click(292, 375)
    app.expect("indicator running=true")
    app.image("kde-running")
    app.click(292, 375)
    app.expect("indicator running=false")
    app.click(543, 210)
    app.image("kde-date-popup")
    today = datetime.date.today()
    tomorrow = today + datetime.timedelta(days=1)
    app.click(283, 527)
    tomorrow_log = f"date combo={tomorrow:%-m/%-d/%Y}"
    app.expect(tomorrow_log)
    app.click(397, 210)
    d.key("Down")
    app.expect(f"date combo={today:%-m/%-d/%Y}")
    mark = app.trace.mark()
    d.key("Up")
    app.expect(tomorrow_log, mark)
    child = app.dialog("Color", "Choose color", (546, 450), 380, 172)
    mark = app.trace.mark()
    app.click(25, 45, child)
    app.click(405, 416, child)
    app.expect("color button=#000000", mark)
    app.dialog_closed("Color", child, mark)
    app.image("kde-color-chosen")

    app.click(620, 167)
    d.type("Archive")
    d.key("Return")
    app.expect("items added=Archive")
    app.click(650, 202)
    app.click(950, 325)
    app.expect("items moved=Archive row=1")
    app.click(943, 247)
    app.expect("items removed=Archive")
    app.click(650, 226)
    app.click(620, 167)
    d.key("ctrl+a")
    d.type("Renamed")
    app.expect("items renamed=Renamed row=1")


def navigation(app):
    d = app.desktop
    app.click(44, 48)
    for query, pages, page, capture in [
        ("Increment", "Controls", "Controls", None),
        ("Shared", "Controls", "Controls", "search-combo"),
        ("Name", "Layouts", "Layouts", "search-hidden-tab"),
        ("EdItOrS", "Editors", "Editors", None),
        ("xyzzy", "", "Editors", None),
    ]:
        mark = app.trace.mark()
        d.key("ctrl+a")
        d.type(query)
        app.expect(f'search query="{query.lower()}" visible=bit_set[Page]{{{pages}}} page={page}', mark)
        if capture:
            app.image(capture)
    mark = app.trace.mark()
    app.click(104, 48)
    app.expect('search query="" visible=bit_set[Page]{Controls, Editors, Views, Dialogs, Layouts, KDE_Widgets, Benchmarks, Drag_And_Drop} page=Editors', mark)
    mark = app.trace.mark()
    app.click(51, 12)
    app.expect("menu opened=View", mark)
    assert not any(line.startswith("menu chosen=") for line in app.trace.lines[mark:])
    app.image("view-menu")
    d.key("Down", "Return")
    app.expect("menu chosen=Inspector inspector=true", mark)
    mark = app.trace.mark()
    d.key("alt+g")
    app.expect("menu opened=Go", mark)
    d.key("Return")
    app.expect("menu chosen=Controls inspector=true", mark)
    app.image("inspector")
    app.click(995, 36)
    app.expect("inspector closed", mark)
    mark = app.trace.mark()
    d.key("alt+g")
    app.expect("menu opened=Go", mark)
    d.key("Escape")
    app.click(51, 12)
    d.key("Down", "Return")
    app.expect("menu chosen=Inspector inspector=true", mark)


def drag_and_drop(app):
    d = app.desktop
    for start_x, drop_x, column in [(200, 650, 1), (630, 220, 0)]:
        mark = app.trace.mark()
        app.move(start_x, 170)
        d.button("left", True)
        app.move(start_x + 35, 170)
        app.expect('list drag started="Release notes"', mark)
        app.move(drop_x, 170)
        d.button("left", False)
        app.expect(f'list drag item="Release notes" column={column}', mark)
        app.expect("list drag ended", mark)
    mark = app.trace.mark()
    app.move(200, 170)
    d.button("left", True)
    app.move(235, 170)
    app.expect('list drag started="Release notes"', mark)
    d.key("Escape")
    app.expect("list drag ended", mark)
    d.button("left", False)
    assert not any(line.startswith("list drag item=") for line in app.trace.lines[mark:])


def window_move(app):
    d = app.desktop

    def position():
        return d.window(app.wid)["layout"]["tile_pos_in_workspace_view"]

    before = position()
    x, y = map(round, before)
    mark = app.wire.mark()
    app.move(520, 53)
    d.button("left", True)
    app.wire.wait(lambda line: re.search(r"xdg_toplevel#\d+\.move\(wl_seat#", line), mark,
                  "compositor move request from showcase heading")
    d.move_screen(x + 600, y + 93)
    d.wait_window(lambda: position() != before, "window moves while held")
    d.button("left", False)
    app.image("window-moved")
