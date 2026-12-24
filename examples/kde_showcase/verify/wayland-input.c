#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include "pointer.h"
#include "keyboard.h"

static struct wl_seat *seat;
static struct zwlr_virtual_pointer_manager_v1 *pointer_manager;
static struct zwp_virtual_keyboard_manager_v1 *keyboard_manager;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    if (!strcmp(interface, wl_seat_interface.name) && !seat)
        seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
    if (!strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name))
        pointer_manager = wl_registry_bind(registry, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
    if (!strcmp(interface, zwp_virtual_keyboard_manager_v1_interface.name))
        keyboard_manager = wl_registry_bind(registry, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
}

static void removed(void *data, struct wl_registry *registry, uint32_t name)
{
}

static bool send_keymap(struct zwp_virtual_keyboard_v1 *keyboard)
{
    struct xkb_context *context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    if (!context)
        return false;
    const struct xkb_rule_names names = {.layout = "us"};
    struct xkb_keymap *keymap = xkb_keymap_new_from_names(context, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
    char *text = keymap ? xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
    int fd = memfd_create("sati-replay-keymap", MFD_CLOEXEC);
    bool ok = false;
    if (fd >= 0 && text) {
        size_t size = strlen(text) + 1;
        ok = write(fd, text, size) == (ssize_t)size;
        if (ok)
            zwp_virtual_keyboard_v1_keymap(keyboard, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, size);
    }
    if (fd >= 0)
        close(fd);
    free(text);
    xkb_keymap_unref(keymap);
    xkb_context_unref(context);
    return ok;
}

int main(void)
{
    struct wl_display *display = wl_display_connect(NULL);
    if (!display)
        return 1;
    struct wl_registry *registry = wl_display_get_registry(display);
    const struct wl_registry_listener listener = {global, removed};
    wl_registry_add_listener(registry, &listener, NULL);
    if (wl_display_roundtrip(display) < 0 || !seat || !pointer_manager || !keyboard_manager) {
        fputs("Replay requires a Wayland seat and virtual pointer/keyboard protocols\n", stderr);
        return 1;
    }

    struct zwlr_virtual_pointer_v1 *pointer = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pointer_manager, seat);
    struct zwp_virtual_keyboard_v1 *keyboard = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(keyboard_manager, seat);
    if (!send_keymap(keyboard) || wl_display_roundtrip(display) < 0)
        return 1;
    puts("ready");
    fflush(stdout);

    char line[128];
    while (fgets(line, sizeof(line), stdin)) {
        struct timespec clock;
        clock_gettime(CLOCK_MONOTONIC, &clock);
        uint32_t time = clock.tv_sec * 1000 + clock.tv_nsec / 1000000;
        unsigned a, b, width, height;
        int steps;
        if (sscanf(line, "motion %u %u %u %u", &a, &b, &width, &height) == 4) {
            zwlr_virtual_pointer_v1_motion_absolute(pointer, time, a, b, width, height);
        } else if (sscanf(line, "button %u %u", &a, &b) == 2) {
            zwlr_virtual_pointer_v1_button(pointer, time, a, b);
        } else if (sscanf(line, "scroll %d", &steps) == 1) {
            zwlr_virtual_pointer_v1_axis_source(pointer, WL_POINTER_AXIS_SOURCE_WHEEL);
            zwlr_virtual_pointer_v1_axis_discrete(pointer, time, WL_POINTER_AXIS_VERTICAL_SCROLL,
                                                wl_fixed_from_int(15 * steps), steps);
        } else if (sscanf(line, "key %u %u", &a, &b) == 2) {
            zwp_virtual_keyboard_v1_key(keyboard, time, a, b);
        } else if (sscanf(line, "mods %u", &a) == 1) {
            zwp_virtual_keyboard_v1_modifiers(keyboard, a, 0, 0, 0);
        } else {
            fprintf(stderr, "Unrecognized input: %s", line);
            return 1;
        }
        zwlr_virtual_pointer_v1_frame(pointer);
        if (wl_display_roundtrip(display) < 0)
            return 1;
        puts("ok");
        fflush(stdout);
    }
    zwp_virtual_keyboard_v1_destroy(keyboard);
    zwlr_virtual_pointer_v1_destroy(pointer);
    wl_display_disconnect(display);
    return 0;
}