// NX300M LUT picker — on-camera look selector (EFL, elementary 1.0.99)
// Lists every .cube in the LUT directory, tap to make it active.
// The camera runs NO window manager: this app always has a Close button
// and an auto-close timer, and exits after applying a look.
//
// Env (defaults in parens):
//   LUTSDIR      luts directory (/mnt/mmc/luts, fallback
//                /usr/share/nx300m-companion/luts)
//   NX_AUTOCLOSE auto-close seconds (12; 0 = stay until Close)
//   NX_NO_RESTART=1  skip the lutwatch restart (testing)
//   NX_AUTOTEST=<n>  auto-apply item n after 1.5 s (testing)
//   NX_SHOT=<file>   dump a raw ARGB screenshot at 2.5 s (testing)
#include <Elementary.h>
#include <Ecore_Evas.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAX_LUTS 64

static char g_dir[512];
static char *g_paths[MAX_LUTS];   /* full paths */
static int   g_n = 0;
static char  g_active_name[128];   /* basename of active .cube */
static Evas_Object *g_title;       /* overlay: title + "Applied" feedback */

/* "classic_chrome" -> "Classic Chrome" */
static void
prettify(const char *in, char *out, size_t sz)
{
   size_t o = 0;
   int cap = 1;
   for (const char *p = in; *p && o < sz - 1; p++)
     {
        char c = *p;
        if (c == '_' || c == '-')
          { out[o++] = ' '; cap = 1; }
        else
          {
             if (cap && c >= 'a' && c <= 'z') c -= 32;
             out[o++] = c; cap = 0;
          }
     }
   out[o] = 0;
}

static const char *
base_name(const char *path)
{
   const char *s = strrchr(path, '/');
   return s ? s + 1 : path;
}

static int
cmp_str(const void *a, const void *b)
{
   return strcmp(*(const char *const *)a, *(const char *const *)b);
}

static int
find_dir(void)
{
   const char *env = getenv("LUTSDIR");
   const char *cands[3];
   int n = 0;
   if (env) cands[n++] = env;
   cands[n++] = "/mnt/mmc/luts";
   cands[n++] = "/usr/share/nx300m-companion/luts";
   for (int i = 0; i < n; i++)
     {
        DIR *d = opendir(cands[i]);
        if (!d) continue;
        struct dirent *de;
        int cubes = 0;
        while ((de = readdir(d)))
           if (strstr(de->d_name, ".cube")) cubes++;
        closedir(d);
        if (cubes > 0)
          {
             snprintf(g_dir, sizeof(g_dir), "%s", cands[i]);
             return 1;
          }
     }
   return 0;
}

static void
load_luts(void)
{
   DIR *d = opendir(g_dir);
   struct dirent *de;
   while ((de = readdir(d)) && g_n < MAX_LUTS)
     {
        if (!strstr(de->d_name, ".cube")) continue;
        char full[832];
        snprintf(full, sizeof(full), "%s/%s", g_dir, de->d_name);
        g_paths[g_n++] = strdup(full);
     }
   closedir(d);
   if (g_n > 1) qsort(g_paths, g_n, sizeof(char *), cmp_str);

   /* active look: ACTIVE file (written by a previous pick), else velvia */
   char ap[600];
   snprintf(ap, sizeof(ap), "%s/ACTIVE", g_dir);
   FILE *f = fopen(ap, "r");
   if (f && fgets(g_active_name, sizeof(g_active_name), f))
     {
        g_active_name[strcspn(g_active_name, "\r\n")] = 0;
        const char *b = strrchr(g_active_name, '/');
        if (b) memmove(g_active_name, b + 1, strlen(b + 1) + 1);
     }
   else
     snprintf(g_active_name, sizeof(g_active_name), "velvia.cube");
   if (f) fclose(f);
}

static void
restart_lutwatch(void)
{
   /* kill any running lutwatch (scan /proc — no pidof/pkill assumptions).
      NX_PROC_PATH overrides the scan root for testing. */
   const char *pp = getenv("NX_PROC_PATH");
   if (!pp) pp = "/proc";
   DIR *d = opendir(pp);
   if (d)
     {
        struct dirent *de;
        char path[256], buf[512];
        while ((de = readdir(d)))
          {
             if (de->d_name[0] < '0' || de->d_name[0] > '9') continue;
             snprintf(path, sizeof(path), "/proc/%s/cmdline", de->d_name);
             int fd = open(path, O_RDONLY);
             if (fd < 0) continue;
             int r = read(fd, buf, sizeof(buf) - 1);
             close(fd);
             if (r > 0)
               {
                  buf[r] = 0;
                  if (strstr(buf, "lutwatch"))
                     kill(atoi(de->d_name), SIGTERM);
               }
          }
        closedir(d);
     }
   if (system("/mnt/mmc/lutwatch.sh >/dev/null 2>&1 &") != 0)
      fprintf(stderr, "lutwatch relaunch returned nonzero\n");
}

static void
apply_look(const char *path)
{
   char ap[600], pretty[128];
   snprintf(ap, sizeof(ap), "%s/ACTIVE", g_dir);
   FILE *f = fopen(ap, "w");
   if (!f)
      fprintf(stderr, "cannot write %s: %s\n", ap, strerror(errno));
   else
     { fprintf(f, "%s\n", path); fclose(f); }
   if (!getenv("NX_NO_RESTART")) restart_lutwatch();
   prettify(base_name(path), pretty, sizeof(pretty));
   char msg[320];
   snprintf(msg, sizeof(msg), "Applied: %s", pretty);
   evas_object_text_text_set(g_title, msg);
}

static Eina_Bool
_quit_cb(void *data)
{
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

static void
_item_cb(void *data, Evas_Object *obj, void *ev)
{
   apply_look((const char *)data);
   ecore_timer_add(1.2, _quit_cb, NULL);   /* show "Applied", then leave */
}

static void
_close_cb(void *data, Evas_Object *obj, void *ev)
{
   elm_exit();
}

/* plain canvas text as a FIXED-POSITION overlay — elm_box in elementary 1.0
   does not lay out raw evas objects (verified), but absolute positioning
   renders perfectly. elm_label is unusable on dark UI: its theme carries a
   white panel and color markup is unsupported. */
static Evas_Object *
text_overlay(Evas_Object *win, const char *text, int size, int x, int y)
{
   Evas_Object *t = evas_object_text_add(evas_object_evas_get(win));
   evas_object_text_font_set(t, "HelveticaNeue", size);
   evas_object_text_text_set(t, text);
   evas_object_color_set(t, 255, 255, 255, 255);
   evas_object_move(t, x, y);
   evas_object_raise(t);
   evas_object_show(t);
   return t;
}

static Eina_Bool
_shot_cb(void *data)
{
   Evas_Object *win = data;
   Evas *e = evas_object_evas_get(win);
   Ecore_Evas *ee = ecore_evas_ecore_evas_get(e);
   int w = 400, h = 300;
   ecore_evas_geometry_get(ee, NULL, NULL, &w, &h);
   const unsigned int *px = ecore_evas_buffer_pixels_get(ee);
   const char *out = getenv("NX_SHOT");
   if (!out) out = "/tmp/shot.raw";
   FILE *f = fopen(out, "wb");
   if (f && px) fwrite(px, 4, w * h, f);
   if (f) fclose(f);
   fprintf(stderr, "SHOT %dx%d\n", w, h);
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

static Eina_Bool
_autotest_cb(void *data)
{
   const char *e = getenv("NX_AUTOTEST");
   int idx = e ? atoi(e) : 0;
   if (idx >= 1 && idx <= g_n)
     {
        apply_look(g_paths[idx - 1]);
        fprintf(stderr, "AUTOTEST applied item %d: %s\n", idx, g_paths[idx - 1]);
     }
   return ECORE_CALLBACK_CANCEL;
}

static Eina_Bool
_autoclose_cb(void *data)
{
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

EAPI_MAIN int
elm_main(int argc, char **argv)
{
   Evas_Object *win, *box, *btn;

   if (!find_dir())
     {
        fprintf(stderr, "no LUT directory with .cube files found\n");
        return 1;
     }
   load_luts();
   if (g_n == 0)
     {
        fprintf(stderr, "no .cube files in %s\n", g_dir);
        return 1;
     }
   fprintf(stderr, "luts: %d from %s (active: %s)\n", g_n, g_dir, g_active_name);

   win = elm_win_add(NULL, "nx-lutpicker", ELM_WIN_BASIC);
   if (getenv("NX_SHOT"))
     ecore_timer_add(2.5, _shot_cb, win);
   if (getenv("NX_AUTOTEST"))
     ecore_timer_add(1.5, _autotest_cb, NULL);
   if (!getenv("NX_SHOT") && !getenv("NX_AUTOTEST"))
     {
        double t = 12.0;
        const char *e = getenv("NX_AUTOCLOSE");
        if (e) t = atof(e);
        if (t > 0) ecore_timer_add(t, _autoclose_cb, NULL);
     }
   elm_win_title_set(win, "LUT");
   elm_win_autodel_set(win, EINA_TRUE);
   evas_object_smart_callback_add(win, "delete,request", _close_cb, NULL);

   /* window-filling dark background FIRST (resize objects stack in add
      order — box must come after so buttons sit above it) */
   Evas_Object *bg = evas_object_rectangle_add(evas_object_evas_get(win));
   evas_object_color_set(bg, 16, 16, 16, 255);
   elm_win_resize_object_add(win, bg);
   evas_object_show(bg);

   box = elm_box_add(win);
   elm_box_horizontal_set(box, EINA_FALSE);
   evas_object_size_hint_weight_set(box, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
   elm_win_resize_object_add(win, box);
   evas_object_show(box);

   /* top spacer: reserves the title strip AND enforces the window min width
      (raw evas objects don't get box slots — the overlay is absolutely
      positioned, the box just keeps its buttons below that strip) */
   Evas_Object *pad_top = evas_object_rectangle_add(evas_object_evas_get(win));
   evas_object_color_set(pad_top, 0, 0, 0, 0);
   evas_object_size_hint_min_set(pad_top, 420, 60);
   evas_object_size_hint_weight_set(pad_top, EVAS_HINT_EXPAND, 0.0);
   evas_object_size_hint_align_set(pad_top, EVAS_HINT_FILL, 0.0);
   elm_box_pack_end(box, pad_top);
   evas_object_show(pad_top);

   g_title = text_overlay(win, "Pick a look:", 28, 24, 14);

   /* 2-column grid of look buttons (buttons are the proven-reliable widget
      with tizen-hd; elm_list rendered empty). Screen is 800x480 -> keep the
      window under ~470px tall. */
   int cols = 2;
   int rows = (g_n + cols - 1) / cols;
   Evas_Object *row = elm_box_add(box);
   elm_box_horizontal_set(row, EINA_TRUE);
   evas_object_size_hint_weight_set(row, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
   elm_box_pack_end(box, row);
   evas_object_show(row);
   for (int c = 0; c < cols; c++)
     {
        Evas_Object *col = elm_box_add(row);
        elm_box_horizontal_set(col, EINA_FALSE);
        evas_object_size_hint_weight_set(col, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
        elm_box_pack_end(row, col);
        evas_object_show(col);
        for (int r = 0; r < rows; r++)
          {
             int i = c * rows + r;
             if (i >= g_n) break;
             char label[320], pretty[128];
             prettify(base_name(g_paths[i]), pretty, sizeof(pretty));
             if (!strcmp(base_name(g_paths[i]), g_active_name))
                snprintf(label, sizeof(label), "> %s", pretty);
             else
                snprintf(label, sizeof(label), "%s", pretty);
             Evas_Object *b = elm_button_add(col);
             elm_object_text_set(b, label);
             evas_object_smart_callback_add(b, "clicked", _item_cb, g_paths[i]);
             evas_object_size_hint_weight_set(b, EVAS_HINT_EXPAND, 0.0);
             elm_box_pack_end(col, b);
             evas_object_show(b);
          }
     }

   /* status feedback lives in the title overlay ("Applied: …") */

   btn = elm_button_add(box);
   elm_object_text_set(btn, "Close");
   evas_object_smart_callback_add(btn, "clicked", _close_cb, NULL);
   evas_object_size_hint_weight_set(btn, EVAS_HINT_EXPAND, 0.0);
   elm_box_pack_end(box, btn);
   evas_object_show(btn);

   evas_object_resize(win, 420, 360);
   evas_object_show(win);

   elm_run();
   return 0;
}
ELM_MAIN()
