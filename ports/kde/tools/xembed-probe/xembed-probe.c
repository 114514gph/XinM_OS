/*
 * XinM XEmbed tray probe.
 *
 * A minimal legacy system-tray client: creates a 32x32 icon window, asks the
 * _NET_SYSTEM_TRAY_S0 owner to dock it with SYSTEM_TRAY_REQUEST_DOCK, and
 * keeps running. Used to verify that xembedsniproxy really republishes legacy
 * XEmbed icons as StatusNotifierItems in the Plasma 6 tray, and that the
 * reverse path works: a click on the tray icon must reach this window as a
 * real button event. On the first left-button press the icon switches its
 * field from #7C3AED to #A855F7, so activation is visible in a screenshot as
 * well as in the log. Middle, right and wheel events get their own counter
 * and a white marker in the bottom row of the icon, because Plasma maps them
 * to SecondaryActivate, ContextMenu and Scroll and all three have to survive
 * the SNI -> XEmbed translation.
 *
 * SPDX-License-Identifier: MIT
 */
#define _DEFAULT_SOURCE
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TRAY_ICON_SIZE 32
#define SYSTEM_TRAY_REQUEST_DOCK 0

static Display *dpy;
static Window win;
static Pixmap icon_pixmap;
static Atom tray_opcode_atom;
static Atom tray_selection_atom;
static Atom xembed_atom;
static Atom net_wm_name_atom;
static Atom utf8_string_atom;

/* Set by the first left-button press. xembedsniproxy forwards tray clicks to
 * the docked window as synthetic button events (Direct inject mode), so
 * receiving one proves the activate chain is wired end to end. */
static int activated;
static int press_count;

/* Per-button counters. Index 1..7, 0 unused. Plasma's tray turns a middle
 * click into SecondaryActivate, a right click into ContextMenu and a wheel
 * step into Scroll; the proxy replays each of them as these button numbers. */
static int button_seen[8];

static unsigned long named_color(const char *name)
{
    XColor color;
    XAllocNamedColor(dpy, DefaultColormap(dpy, DefaultScreen(dpy)), name, &color, &color);
    return color.pixel;
}

static void draw_icon(void)
{
    GC gc = XCreateGC(dpy, icon_pixmap, 0, NULL);
    /* xembedsniproxy builds a heuristic mask from the corner colour, so a
     * uniform square would lose its background. A deep-purple frame around
     * a #7C3AED field keeps the field opaque and still matches the XinM
     * palette: #7C3AED main, #4C1D95 deep. */
    XSetForeground(dpy, gc, named_color("#4C1D95"));
    XFillRectangle(dpy, icon_pixmap, gc, 0, 0, TRAY_ICON_SIZE, TRAY_ICON_SIZE);
    XSetForeground(dpy, gc, named_color(activated ? "#A855F7" : "#7C3AED"));
    XFillRectangle(dpy, icon_pixmap, gc, 4, 4, TRAY_ICON_SIZE - 8, TRAY_ICON_SIZE - 8);
    XSetForeground(dpy, gc, WhitePixel(dpy, DefaultScreen(dpy)));
    XDrawString(dpy, icon_pixmap, gc, 11, 21, "X", 1);
    /* Bottom row markers, left to right: middle click, right click, wheel.
     * The white "X" glyph ends at y=21, so this band stays free of it and a
     * screenshot can tell which event kinds arrived. */
    if (button_seen[2])
        XFillRectangle(dpy, icon_pixmap, gc, 6, 23, 5, 3);
    if (button_seen[3])
        XFillRectangle(dpy, icon_pixmap, gc, 13, 23, 5, 3);
    if (button_seen[4] || button_seen[5])
        XFillRectangle(dpy, icon_pixmap, gc, 20, 23, 5, 3);
    XFreeGC(dpy, gc);
}

static void set_window_name(void)
{
    const char *name = "XinM XEmbed Probe";
    XStoreName(dpy, win, name);
    XChangeProperty(dpy, win, net_wm_name_atom, utf8_string_atom, 8,
                    PropModeReplace, (const unsigned char *)name, (int)strlen(name));
}

static void send_dock_request(Window owner)
{
    XEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.xclient.type = ClientMessage;
    ev.xclient.window = owner;
    ev.xclient.message_type = tray_opcode_atom;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = CurrentTime;
    ev.xclient.data.l[1] = SYSTEM_TRAY_REQUEST_DOCK;
    ev.xclient.data.l[2] = (long)win;
    XSendEvent(dpy, owner, False, NoEventMask, &ev);
    XFlush(dpy);
}

/* Repaint from the current counters. Called after every press so the panel
 * icon shows the accumulated state. */
static void repaint_icon(void)
{
    draw_icon();
    XSetWindowBackgroundPixmap(dpy, win, icon_pixmap);
    XClearWindow(dpy, win);
    XFlush(dpy);
}

static void print_summary(void)
{
    printf("summary left=%d middle=%d right=%d wheel_up=%d wheel_down=%d "
           "wheel_right=%d wheel_left=%d total=%d\n",
           button_seen[1], button_seen[2], button_seen[3], button_seen[4],
           button_seen[5], button_seen[6], button_seen[7], press_count);
    fflush(stdout);
}

int main(int argc, char **argv)
{
    int check_only = argc > 1 && strcmp(argv[1], "--check") == 0;
    dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "xembed-probe: cannot open display\n");
        return 2;
    }

    int screen = DefaultScreen(dpy);
    Window root = RootWindow(dpy, screen);
    tray_selection_atom = XInternAtom(dpy, "_NET_SYSTEM_TRAY_S0", False);
    tray_opcode_atom = XInternAtom(dpy, "_NET_SYSTEM_TRAY_OPCODE", False);
    xembed_atom = XInternAtom(dpy, "_XEMBED", False);
    net_wm_name_atom = XInternAtom(dpy, "_NET_WM_NAME", False);
    utf8_string_atom = XInternAtom(dpy, "UTF8_STRING", False);

    struct timespec start, now;
    clock_gettime(CLOCK_MONOTONIC, &start);

    Window owner = None;
    /* One immediate probe for --check (the session loops), otherwise wait
     * up to 60 s for xembedsniproxy to claim the selection. */
    int attempts = check_only ? 1 : 120;
    for (int i = 0; i < attempts; i++) {
        owner = XGetSelectionOwner(dpy, tray_selection_atom);
        if (owner != None)
            break;
        usleep(500000);
    }
    if (check_only) {
        printf("tray_owner=0x%lx\n", (unsigned long)owner);
        XCloseDisplay(dpy);
        return owner == None ? 1 : 0;
    }
    if (owner == None) {
        fprintf(stderr, "xembed-probe: no _NET_SYSTEM_TRAY_S0 owner\n");
        XCloseDisplay(dpy);
        return 3;
    }
    clock_gettime(CLOCK_MONOTONIC, &now);
    long wait_ms = (now.tv_sec - start.tv_sec) * 1000L + (now.tv_nsec - start.tv_nsec) / 1000000L;
    printf("tray_owner=0x%lx wait_ms=%ld\n", (unsigned long)owner, wait_ms);

    win = XCreateSimpleWindow(dpy, root, 0, 0, TRAY_ICON_SIZE, TRAY_ICON_SIZE,
                              0, BlackPixel(dpy, screen), BlackPixel(dpy, screen));
    XSelectInput(dpy, win, StructureNotifyMask | ExposureMask | ButtonPressMask | ButtonReleaseMask);
    set_window_name();

    icon_pixmap = XCreatePixmap(dpy, root, TRAY_ICON_SIZE, TRAY_ICON_SIZE,
                                DefaultDepth(dpy, screen));
    draw_icon();
    XSetWindowBackgroundPixmap(dpy, win, icon_pixmap);
    XClearWindow(dpy, win);

    send_dock_request(owner);
    printf("docked_window=0x%lx\n", (unsigned long)win);
    print_summary();
    fflush(stdout);

    /* xembedsniproxy reparents and maps us. Just serve Expose and stay alive. */
    for (;;) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type == Expose) {
            XClearWindow(dpy, win);
        } else if (ev.type == ButtonPress) {
            unsigned int b = ev.xbutton.button;
            press_count++;
            if (b < 8)
                button_seen[b]++;
            switch (b) {
            case Button1:
                /* First left press flips the field colour; later ones just
                 * count, so a stray double click cannot hide the state. */
                if (!activated)
                    activated = 1;
                printf("activated=1 press_count=%d button=%u at=%d,%d\n",
                       press_count, b, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            case Button2:
                printf("secondary_activate=1 press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            case Button3:
                printf("context_menu=1 press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            case Button4:
                printf("scroll=up press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            case Button5:
                printf("scroll=down press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            /* Xlib only names Button1..Button5; 6/7 are the horizontal
             * wheel steps xembedsniproxy sends for Scroll("horizontal"). */
            case 6:
                printf("scroll=right press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            case 7:
                printf("scroll=left press_count=%d at=%d,%d\n",
                       press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            default:
                printf("button_press=%u press_count=%d at=%d,%d\n",
                       b, press_count, ev.xbutton.x_root, ev.xbutton.y_root);
                break;
            }
            repaint_icon();
            print_summary();
        } else if (ev.type == ButtonRelease) {
            printf("button_release=%u\n", ev.xbutton.button);
            fflush(stdout);
        } else if (ev.type == ClientMessage && ev.xclient.message_type == xembed_atom) {
            printf("xembed_message=%ld\n", ev.xclient.data.l[1]);
            fflush(stdout);
        }
    }
}
