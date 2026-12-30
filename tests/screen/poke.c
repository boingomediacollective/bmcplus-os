// Drives a pretend screen: reads commands from stdin and moves a pretend mouse and keyboard.
// See session.sh for the commands. Coordinates are in the shell's own units, as passed: poke WIDTH HEIGHT
#define _GNU_SOURCE
#include "poke-client.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

static struct wl_display *d;
static struct wl_seat *seat;
static struct zwlr_virtual_pointer_manager_v1 *pm;
static struct zwp_virtual_keyboard_manager_v1 *km;
static struct zwlr_virtual_pointer_v1 *p;
static struct zwp_virtual_keyboard_v1 *k;
static struct xkb_keymap *map;
static int W, H;

static void found(void *a, struct wl_registry *r, uint32_t n, const char *i, uint32_t v)
{
    (void)a; (void)v;
    if (!strcmp(i, "wl_seat")) seat = wl_registry_bind(r, n, &wl_seat_interface, 1);
    else if (!strcmp(i, "zwlr_virtual_pointer_manager_v1")) pm = wl_registry_bind(r, n, &zwlr_virtual_pointer_manager_v1_interface, 1);
    else if (!strcmp(i, "zwp_virtual_keyboard_manager_v1")) km = wl_registry_bind(r, n, &zwp_virtual_keyboard_manager_v1_interface, 1);
}
static void gone(void *a, struct wl_registry *r, uint32_t n) { (void)a; (void)r; (void)n; }
static uint32_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000 + t.tv_nsec / 1000000; }
static void nap(double s) { wl_display_roundtrip(d); usleep(s * 1e6); }
static void move(int x, int y) { zwlr_virtual_pointer_v1_motion_absolute(p, now(), x, y, W, H); zwlr_virtual_pointer_v1_frame(p); nap(.02); }
static void button(int b, int down) { zwlr_virtual_pointer_v1_button(p, now(), b, down); zwlr_virtual_pointer_v1_frame(p); nap(.05); }
static void stroke(xkb_keysym_t sym, uint32_t mods)
{
    for (xkb_keycode_t c = xkb_keymap_min_keycode(map); c <= xkb_keymap_max_keycode(map); c++)
        for (int level = 0; level < 2; level++) {
            const xkb_keysym_t *s;
            if (xkb_keymap_key_get_syms_by_level(map, c, 0, level, &s) != 1 || s[0] != sym) continue;
            zwp_virtual_keyboard_v1_modifiers(k, mods | level, 0, 0, 0);
            zwp_virtual_keyboard_v1_key(k, now(), c - 8, 1); nap(.012);
            zwp_virtual_keyboard_v1_key(k, now(), c - 8, 0);
            zwp_virtual_keyboard_v1_modifiers(k, 0, 0, 0, 0); nap(.012);
            return;
        }
    fprintf(stderr, "no such key\n");
}

int main(int argc, char **argv)
{
    if (argc < 3 || !(d = wl_display_connect(NULL))) return 1;
    W = atoi(argv[1]); H = atoi(argv[2]);
    static const struct wl_registry_listener l = {found, gone};
    wl_registry_add_listener(wl_display_get_registry(d), &l, NULL);
    wl_display_roundtrip(d);
    if (!seat || !pm || !km) return 2;
    p = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pm, seat);
    k = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(km, seat);
    map = xkb_keymap_new_from_names(xkb_context_new(0), &(struct xkb_rule_names){.layout = "us"}, 0);
    char *text = xkb_keymap_get_as_string(map, XKB_KEYMAP_FORMAT_TEXT_V1);
    int fd = memfd_create("keys", 0);
    if (write(fd, text, strlen(text) + 1) < 0) return 3;
    zwp_virtual_keyboard_v1_keymap(k, 1, fd, strlen(text) + 1);
    move(W / 2, 5);
    if (argc > 3) nap(atof(argv[3]));

    char line[512], *w[8];
    while (fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "\n")] = 0;
        char all[512]; strcpy(all, line);
        int n = 0;
        for (char *t = strtok(line, " "); t && n < 8; t = strtok(NULL, " ")) w[n++] = t;
        if (!n || w[0][0] == '#') continue;
        if (!strcmp(w[0], "wait")) nap(atof(w[1]));
        else if (!strcmp(w[0], "move")) { move(atoi(w[1]), atoi(w[2])); nap(.15); }
        else if (!strcmp(w[0], "double")) { move(atoi(w[1]), atoi(w[2])); for (int i = 0; i < 2; i++) { button(0x110, 1); nap(.03); button(0x110, 0); nap(.08); } nap(.3); }
        else if (!strcmp(w[0], "click")) { int b = n > 3 ? 0x111 : 0x110; move(atoi(w[1]), atoi(w[2])); button(b, 1); button(b, 0); nap(.35); }
        else if (!strcmp(w[0], "scroll")) { zwlr_virtual_pointer_v1_axis(p, now(), 0, wl_fixed_from_int(atoi(w[1]))); zwlr_virtual_pointer_v1_frame(p); nap(.3); }
        else if (!strcmp(w[0], "drag")) {
            int x = atoi(w[1]), y = atoi(w[2]), X = atoi(w[3]), Y = atoi(w[4]);
            move(x, y); button(0x110, 1);
            for (int i = 1; i <= 12; i++) { move(x + (X - x) * i / 12, y + (Y - y) * i / 12); nap(.04); }
            if (n > 5) { nap(.3); char c[600]; snprintf(c, sizeof c, "grim '%s'", w[5]); if (system(c)) fprintf(stderr, "no picture\n"); }
            button(0x110, 0); nap(.3);
        } else if (!strcmp(w[0], "type")) { for (char *c = all + 5; *c; c++) stroke(xkb_utf32_to_keysym(*c), 0); nap(.1); }
        else if (!strcmp(w[0], "key")) {
            uint32_t m = 0; char *s = w[1], *q;
            while ((q = strchr(s, '+'))) { *q = 0; m |= !strcmp(s, "shift") ? 1 : !strcmp(s, "ctrl") ? 4 : !strcmp(s, "alt") ? 8 : 64; s = q + 1; }
            stroke(xkb_keysym_from_name(s, 0), m); nap(.2);
        } else if (!strcmp(w[0], "shot")) { char c[600]; snprintf(c, sizeof c, "grim '%s'", w[1]); nap(0); if (system(c)) fprintf(stderr, "no picture\n"); }
        else if (!strcmp(w[0], "say")) { char c[300]; snprintf(c, sizeof c, "dbus-send --session --type=method_call --dest=tv.bmcplus.Shell /Shell tv.bmcplus.Shell.trigger string:%s", w[1]); if (system(c)) fprintf(stderr, "not said\n"); nap(.4); }
        else if (!strcmp(w[0], "ctrl")) { int on = !strcmp(w[1], "down"); zwp_virtual_keyboard_v1_key(k, now(), 29, on); zwp_virtual_keyboard_v1_modifiers(k, on ? 4 : 0, 0, 0, 0); nap(.15); }
        else fprintf(stderr, "unknown: %s\n", all);
    }
    return 0;
}
