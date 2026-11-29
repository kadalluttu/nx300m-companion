// minimal test: does evas_object_text render under ELM_ENGINE=buffer?
#include <Elementary.h>
#include <Ecore_Evas.h>
#include <stdio.h>

static Eina_Bool
_shot_cb(void *data)
{
   Evas_Object *win = data;
   Evas *e = evas_object_evas_get(win);
   Ecore_Evas *ee = ecore_evas_ecore_evas_get(e);
   int w = 400, h = 200;
   ecore_evas_geometry_get(ee, NULL, NULL, &w, &h);
   const unsigned int *px = ecore_evas_buffer_pixels_get(ee);
   FILE *f = fopen(getenv("NX_SHOT") ? getenv("NX_SHOT") : "/tmp/t.raw", "wb");
   if (f && px) fwrite(px, 4, w * h, f);
   if (f) fclose(f);
   fprintf(stderr, "SHOT %dx%d first px %08x\n", w, h, px ? px[0] : 0);
   elm_exit();
   return ECORE_CALLBACK_CANCEL;
}

EAPI_MAIN int
elm_main(int argc, char **argv)
{
   Evas_Object *win = elm_win_add(NULL, "t", ELM_WIN_BASIC);
   ecore_timer_add(1.5, _shot_cb, win);
   elm_win_autodel_set(win, EINA_TRUE);

   Evas_Object *bg = evas_object_rectangle_add(evas_object_evas_get(win));
   evas_object_color_set(bg, 16, 16, 16, 255);
   evas_object_resize(bg, 400, 200);
   evas_object_show(bg);

   Evas_Object *t = evas_object_text_add(evas_object_evas_get(win));
   evas_object_text_font_set(t, "HelveticaNeue", 30);
   evas_object_text_text_set(t, "TEST 123");
   evas_object_color_set(t, 255, 255, 255, 255);
   evas_object_size_hint_min_set(t, 0, 44);
   evas_object_size_hint_weight_set(t, EVAS_HINT_EXPAND, 0.0);
   evas_object_size_hint_align_set(t, 0.5, 0.5);

   Evas_Object *lbl = elm_label_add(win);      /* control: themed label */
   elm_object_text_set(lbl, "LABEL 456");

   /* scenario A: fixed position (proven working) — text above box */
   evas_object_move(t, 20, 40);
   evas_object_show(t);
   evas_object_move(lbl, 20, 100);
   evas_object_show(lbl);

   /* scenario B: same objects packed in an elm_box, lower half only */
   Evas_Object *box = elm_box_add(win);
   elm_box_horizontal_set(box, EINA_FALSE);
   evas_object_move(box, 0, 100);
   evas_object_resize(box, 400, 100);
   evas_object_show(box);

   Evas_Object *bg2 = evas_object_rectangle_add(evas_object_evas_get(win));
   evas_object_color_set(bg2, 30, 30, 30, 255);
   evas_object_size_hint_weight_set(bg2, EVAS_HINT_EXPAND, EVAS_HINT_EXPAND);
   evas_object_size_hint_align_set(bg2, EVAS_HINT_FILL, EVAS_HINT_FILL);
   elm_box_pack_end(box, bg2);
   evas_object_show(bg2);

   Evas_Object *t2 = evas_object_text_add(evas_object_evas_get(win));
   evas_object_text_font_set(t2, "HelveticaNeue", 30);
   evas_object_text_text_set(t2, "BOXED TEXT");
   evas_object_color_set(t2, 255, 255, 255, 255);
   evas_object_size_hint_min_set(t2, 0, 44);
   evas_object_size_hint_weight_set(t2, EVAS_HINT_EXPAND, 0.0);
   evas_object_size_hint_align_set(t2, 0.5, 0.5);
   elm_box_pack_end(box, t2);
   evas_object_show(t2);

   const char *fname = NULL; int fsize = 0;
   evas_object_text_font_get(t, &fname, &fsize);
   fprintf(stderr, "text obj: %p font=%s size=%d\n", t, fname ? fname : "?", fsize);

   evas_object_resize(win, 400, 200);
   evas_object_show(win);
   elm_run();
   return 0;
}
ELM_MAIN()
