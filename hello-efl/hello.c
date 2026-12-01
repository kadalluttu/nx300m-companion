// NX300M companion EFL app — hello world + package version stamp
// Compile: cross ARM softfp, links against camera's own EFL (elementary 1.0.99)
// The version line is the on-camera package check: bump PKG_VERSION with
// EVERY sdcard-package.zip release so a stale card is visible at a glance.
#include <Elementary.h>
#include <Ecore_Evas.h>
#include <stdio.h>
#include <stdlib.h>

#define PKG_VERSION "package v11 (2026-11-30)"

static Evas_Object *g_lbl, *g_btn, *g_bg, *g_ver;

static void
_win_del_cb(void *data, Evas_Object *obj, void *ev)
{
   elm_exit();
}

static Eina_Bool
_autokill_cb(void *data)
{
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

/* production auto-close (default 10s, NX_AUTOCLOSE=seconds, 0=stay) —
   without a window manager, an unclosable window would block the camera */
static Eina_Bool
_autoclose_cb(void *data)
{
   fprintf(stderr, "autoclose fired\n");
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

static void
_close_cb(void *data, Evas_Object *obj, void *ev)
{
   elm_exit();
}

static Eina_Bool
_shot_cb(void *data)
{
   Evas_Object *win = data;
   Evas *e = evas_object_evas_get(win);
   Ecore_Evas *ee = ecore_evas_ecore_evas_get(e);
   int wx = -1, wy = -1, ww = -1, wh = -1;
   evas_object_geometry_get(win, &wx, &wy, &ww, &wh);
   int ew = 0, eh = 0;
   ecore_evas_geometry_get(ee, NULL, NULL, &ew, &eh);
   fprintf(stderr, "GEO win: %d,%d %dx%d | ee: %dx%d\n", wx, wy, ww, wh, ew, eh);
   Eina_List *objs = evas_objects_in_rectangle_get(e, -1000, -1000, 5000, 5000, EINA_TRUE, EINA_TRUE);
   fprintf(stderr, "canvas objects: %d\n", eina_list_count(objs));
   for (int i = 0; i < 3; i++) {
      Evas_Object *o = i == 0 ? g_bg : (i == 1 ? g_lbl : g_btn);
      if (o) { int ox, oy, ow, oh; evas_object_geometry_get(o, &ox, &oy, &ow, &oh);
               fprintf(stderr, "  w%d: %s geo=%d,%d %dx%d visible=%d\n", i,
                       evas_object_type_get(o), ox, oy, ow, oh, evas_object_visible_get(o)); }
      else fprintf(stderr, "  w%d: NULL\n", i);
   }
   Eina_List *l; Evas_Object *o;
   EINA_LIST_FOREACH(objs, l, o)
     {
        int ox, oy, ow, oh;
        evas_object_geometry_get(o, &ox, &oy, &ow, &oh);
        fprintf(stderr, "  obj %p type=%s geo=%d,%d %dx%d visible=%d\n",
                o, evas_object_type_get(o), ox, oy, ow, oh, evas_object_visible_get(o));
     }
   const unsigned int *px = ecore_evas_buffer_pixels_get(ee);
   const char *out = getenv("NX_SHOT");
   if (!out) out = "/tmp/shot.raw";
   /* use the ACTUAL window size — the theme may have resized it */
   int w = 400, h = 300;
   ecore_evas_geometry_get(ee, NULL, NULL, &w, &h);
   FILE *f = fopen(out, "wb");
   if (f && px)
     {
        /* dump raw ARGB words for offline analysis + a few samples to stdout */
        fwrite(px, 4, w * h, f);
        fprintf(stderr, "SHOT %dx%d: %08x %08x %08x %08x\n", w, h,
                px[0], px[w*150+w/2], px[w*(h*14/15)+w/2], px[w*h-1]);
     }
   if (f) fclose(f);
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}


EAPI_MAIN int
elm_main(int argc, char **argv)
{
   Evas_Object *win, *box, *lbl, *ver, *btn;

   /* headless test mode: exit cleanly after 3s */
   if (getenv("NX_AUTOKILL"))
     ecore_timer_add(3.0, _autokill_cb, NULL);

   /* production auto-close: default 10s so the demo never blocks the camera
      (NX_AUTOCLOSE=seconds overrides, 0 = stay until Close) */
   if (!getenv("NX_AUTOKILL"))
     {
        double t = 10.0;
        const char *e = getenv("NX_AUTOCLOSE");
        if (e) t = atof(e);
        if (t > 0)
          ecore_timer_add(t, _autoclose_cb, NULL);
     }

   win = elm_win_add(NULL, "nx-hello", ELM_WIN_BASIC);
   if (getenv("NX_SHOT"))
     ecore_timer_add(2.5, _shot_cb, win);
   elm_win_title_set(win, "NX300M Companion");
   elm_win_autodel_set(win, EINA_TRUE);
   evas_object_smart_callback_add(win, "delete,request", _win_del_cb, NULL);

   box = elm_box_add(win);
   elm_box_horizontal_set(box, EINA_FALSE);
   evas_object_size_hint_weight_set(box, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
   elm_win_resize_object_add(win, box);
   evas_object_show(box);

   /* plain evas rect background: theme-independent, always sizes correctly,
      and clears stale canvas content between layout passes */
   Evas_Object *bg = evas_object_rectangle_add(evas_object_evas_get(win));
   evas_object_color_set(bg, 255, 255, 255, 255);
   evas_object_size_hint_weight_set(bg, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
   evas_object_size_hint_align_set(bg, EVAS_HINT_FILL, EVAS_HINT_FILL);
   elm_box_pack_end(box, bg);
   evas_object_show(bg);

   lbl = elm_label_add(box); g_lbl = lbl;
   elm_object_text_set(lbl, "Hello from the SD card!");
   evas_object_size_hint_weight_set(lbl, EVAS_HINT_EXPAND, 0.0);
   evas_object_size_hint_align_set(lbl, EVAS_HINT_FILL, 0.5);
   elm_box_pack_end(box, lbl);
   evas_object_show(lbl);

   ver = elm_label_add(box); g_ver = ver;
   elm_object_text_set(ver, PKG_VERSION);
   evas_object_size_hint_weight_set(ver, EVAS_HINT_EXPAND, 0.0);
   evas_object_size_hint_align_set(ver, EVAS_HINT_FILL, 0.5);
   elm_box_pack_end(box, ver);
   evas_object_show(ver);

   btn = elm_button_add(box); g_btn = btn;
   elm_object_text_set(btn, "Close");
   evas_object_smart_callback_add(btn, "clicked", _close_cb, NULL);
   evas_object_size_hint_weight_set(btn, EVAS_HINT_EXPAND, 0.0);
   elm_box_pack_end(box, btn);
   evas_object_show(btn);

   evas_object_resize(win, 400, 300);
   evas_object_show(win);

   elm_run();
   return 0;
}
ELM_MAIN()
