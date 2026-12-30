// Lists open X windows: class, size and title, one a line. For the tests, where no other tool is installed.
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
static int quiet(Display *d, XErrorEvent *e) { return 0; }
int main(void)
{
    Display *d = XOpenDisplay(0);
    if (!d) return 1;
    XSetErrorHandler(quiet);
    Atom type, utf = XInternAtom(d, "UTF8_STRING", 0), name = XInternAtom(d, "_NET_WM_NAME", 0);
    int form; unsigned long n, left; unsigned char *list = 0;
    XGetWindowProperty(d, DefaultRootWindow(d), XInternAtom(d, "_NET_CLIENT_LIST", 0), 0, 1024, 0, XA_WINDOW, &type, &form, &n, &left, &list);
    for (unsigned long i = 0; list && i < n; i++) {
        Window w = ((Window *)list)[i];
        XClassHint c = {0}; XWindowAttributes a = {0}; unsigned char *t = 0; unsigned long m;
        if (!XGetWindowAttributes(d, w, &a) || a.map_state != IsViewable) continue;
        XGetClassHint(d, w, &c);
        XGetWindowProperty(d, w, name, 0, 256, 0, utf, &type, &form, &m, &left, &t);
        printf("%s\t%dx%d\t%s\n", c.res_class ? c.res_class : "?", a.width, a.height, t ? (char *)t : "");
    }
    return 0;
}
