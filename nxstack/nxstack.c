/*
 * nxstack — multi-frame noise reduction for the Samsung NX300M (C port)
 *
 * Phone-style night mode, ported 1:1 from the validated Python reference
 * (nxstack/nxstack.py — see nxstack/README.md for measured results):
 *
 *   JPEG frames -> inverse sRGB gamma -> align (phase correlation,
 *   sub-pixel) -> average in linear light -> forward gamma -> JPEG
 *
 * Modes:  tripod (pure average) | global (one sub-pixel translation per
 * frame, found by phase correlation on a power-of-two CENTER CROP at full
 * resolution — no scaling, direct full-res shifts).
 *
 * HDR+ trick: --ev -2 brightens an underexposed burst inside the merge.
 *
 * Links only against the camera's own libjpeg + libm. ARM softfp/NEON.
 *
 * Usage:
 *   nxstack <burst_dir> -o merged.jpg [--mode global] [--ev -2] [-q 95]
 *   nxstack f0.jpg f1.jpg ... -o merged.jpg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <math.h>
#include <dirent.h>
#include <sys/stat.h>
#include <jpeglib.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* ---------- JPEG header size probe (burst detection helper) ---------- */

/* parse SOFn for dimensions; returns 0 on success */
static int
jpeg_size(const char *path, int *w, int *h)
{
    FILE *f = fopen(path, "rb");
    if (!f) return -1;
    unsigned char b[4];
    if (fread(b, 1, 2, f) != 2 || b[0] != 0xFF || b[1] != 0xD8) {
        fclose(f);
        return -1;
    }
    for (;;) {
        if (fread(b, 1, 2, f) != 2 || b[0] != 0xFF) { fclose(f); return -1; }
        unsigned char m = b[1];
        if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) continue; /* no len */
        if (fread(b, 1, 2, f) != 2) { fclose(f); return -1; }
        int len = (b[0] << 8) | b[1];
        if (len < 2) { fclose(f); return -1; }
        /* SOF0..SOF15 except DHT(C4) JPG(C8) DAC(CC) */
        if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
            unsigned char sof[7];
            if (fread(sof, 1, 7, f) != 7) { fclose(f); return -1; }
            *h = (sof[1] << 8) | sof[2];
            *w = (sof[3] << 8) | sof[4];
            fclose(f);
            return 0;
        }
        if (m == 0xDA) { fclose(f); return -1; }  /* hit the scan data */
        if (fseek(f, len - 2, SEEK_CUR)) { fclose(f); return -1; }
    }
}

/* ---------- sRGB <-> linear ---------- */

static float g_srgb2lin[256];      /* uint8 -> linear float */

static void
init_gamma(void)
{
    for (int i = 0; i < 256; i++) {
        float c = i / 255.0f;
        g_srgb2lin[i] = (c <= 0.04045f) ? c / 12.92f
                                       : powf((c + 0.055f) / 1.055f, 2.4f);
    }
}

/* linear [0,1] -> sRGB uint8 via 4096-entry LUT + lerp (fast on softfp) */
#define LIN_LUT_N 4096
static unsigned char g_lin2srgb[LIN_LUT_N + 1];

static void
init_gamma_inv(void)
{
    for (int i = 0; i <= LIN_LUT_N; i++) {
        float c = (float)i / LIN_LUT_N;
        float s = (c <= 0.0031308f) ? c * 12.92f
                                    : 1.055f * powf(c, 1.0f / 2.4f) - 0.055f;
        float v = s * 255.0f + 0.5f;
        if (v < 0) v = 0;
        if (v > 255) v = 255;
        g_lin2srgb[i] = (unsigned char)v;
    }
}

static unsigned char
lin_to_srgb8(float c)
{
    if (c <= 0.0f) return g_lin2srgb[0];
    if (c >= 1.0f) return g_lin2srgb[LIN_LUT_N];
    float x = c * LIN_LUT_N;
    int i = (int)x;
    float f = x - i;
    /* lerp (the LUT is smooth; 4096 steps keep error well under 0.5/255) */
    int a = g_lin2srgb[i], b = g_lin2srgb[i + 1];
    return (unsigned char)(a + f * (b - a) + 0.5f);
}

/* ---------- image buffers ---------- */

typedef struct {
    int w, h;
    float *rgb;          /* w*h*3, linear */
    float *gray;         /* w*h, linear luminance */
} frame_t;

static void
frame_free(frame_t *f)
{
    free(f->rgb);
    free(f->gray);
}

/* decode a JPEG into a linear-light frame; returns 0 on success */
static int
load_frame(const char *path, frame_t *f, float ev_gain)
{
    FILE *fin = fopen(path, "rb");
    if (!fin) { fprintf(stderr, "nxstack: cannot open %s\n", path); return -1; }

    struct jpeg_decompress_struct ci;
    struct jpeg_error_mgr jerr;
    ci.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&ci);
    jpeg_stdio_src(&ci, fin);
    int rc = -1;
    if (jpeg_read_header(&ci, TRUE) != JPEG_HEADER_OK) {
        fprintf(stderr, "nxstack: %s: not a JPEG\n", path);
        goto out;
    }
    ci.out_color_space = JCS_RGB;
    jpeg_start_decompress(&ci);

    f->w = ci.output_width;
    f->h = ci.output_height;
    f->rgb = malloc((size_t)f->w * f->h * 3 * sizeof(float));
    f->gray = malloc((size_t)f->w * f->h * sizeof(float));
    if (!f->rgb || !f->gray) { fprintf(stderr, "nxstack: OOM\n"); goto out; }

    JSAMPARRAY row = (*ci.mem->alloc_sarray)
        ((j_common_ptr)&ci, JPOOL_IMAGE, f->w * 3, 1);
    for (int y = 0; y < f->h; y++) {
        jpeg_read_scanlines(&ci, row, 1);
        float *px = f->rgb + (size_t)y * f->w * 3;
        float *gy = f->gray + (size_t)y * f->w;
        for (int x = 0; x < f->w; x++) {
            float r = g_srgb2lin[row[0][x * 3 + 0]];
            float g = g_srgb2lin[row[0][x * 3 + 1]];
            float b = g_srgb2lin[row[0][x * 3 + 2]];
            if (ev_gain != 1.0f) { r *= ev_gain; g *= ev_gain; b *= ev_gain; }
            px[x * 3 + 0] = r; px[x * 3 + 1] = g; px[x * 3 + 2] = b;
            gy[x] = 0.2126f * r + 0.7152f * g + 0.0722f * b;
        }
    }
    rc = 0;
out:
    jpeg_destroy_decompress(&ci);
    fclose(fin);
    return rc;
}

/* ---------- FFT (iterative radix-2, in-place, n = power of two) ---------- */

static void
fft1(float *re, float *im, int n, int inverse)
{
    /* bit-reversal permutation */
    for (int i = 1, j = 0; i < n; i++) {
        int bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            float t;
            t = re[i]; re[i] = re[j]; re[j] = t;
            t = im[i]; im[i] = im[j]; im[j] = t;
        }
    }
    for (int len = 2; len <= n; len <<= 1) {
        float ang = (inverse ? 2.0f : -2.0f) * (float)M_PI / len;
        float wr = cosf(ang), wi = sinf(ang);
        for (int i = 0; i < n; i += len) {
            float cr = 1.0f, ci2 = 0.0f;
            for (int k = 0; k < len / 2; k++) {
                int a = i + k, b = i + k + len / 2;
                float tr = re[b] * cr - im[b] * ci2;
                float ti = re[b] * ci2 + im[b] * cr;
                re[b] = re[a] - tr; im[b] = im[a] - ti;
                re[a] += tr;         im[a] += ti;
                float ncr = cr * wr - ci2 * wi;
                ci2 = cr * wi + ci2 * wr;
                cr = ncr;
            }
        }
    }
    if (inverse) {
        for (int i = 0; i < n; i++) { re[i] /= n; im[i] /= n; }
    }
}

/* 2D FFT on an n x n array (row-major), in place */
static void
fft2(float *re, float *im, int n, int inverse)
{
    float *tr = malloc((size_t)n * sizeof(float));
    float *ti = malloc((size_t)n * sizeof(float));
    for (int y = 0; y < n; y++)          /* rows */
        fft1(re + (size_t)y * n, im + (size_t)y * n, n, inverse);
    for (int x = 0; x < n; x++) {        /* columns via temp copy */
        for (int y = 0; y < n; y++) {
            tr[y] = re[(size_t)y * n + x];
            ti[y] = im[(size_t)y * n + x];
        }
        fft1(tr, ti, n, inverse);
        for (int y = 0; y < n; y++) {
            re[(size_t)y * n + x] = tr[y];
            im[(size_t)y * n + x] = ti[y];
        }
    }
    free(tr); free(ti);
}

/* ---------- phase correlation (same convention as the Python ref):
 * returns (dy, dx) to APPLY to `mov` so it aligns with `ref` ---------- */

static int
phase_correlation(const float *ref, const float *mov, int n,
                  float *out_dy, float *out_dx)
{
    size_t sz = (size_t)n * n;
    float *ar = malloc(sz * sizeof(float)), *ai = malloc(sz * sizeof(float));
    float *br = malloc(sz * sizeof(float)), *bi = malloc(sz * sizeof(float));
    if (!ar || !ai || !br || !bi) return -1;

    for (size_t i = 0; i < sz; i++) { ar[i] = ref[i]; ai[i] = 0.0f; }
    for (size_t i = 0; i < sz; i++) { br[i] = mov[i]; bi[i] = 0.0f; }
    fft2(ar, ai, n, 0);
    fft2(br, bi, n, 0);

    /* cross = R * conj(M), normalized by magnitude */
    for (size_t i = 0; i < sz; i++) {
        float cr = ar[i] * br[i] + ai[i] * bi[i];
        float ci = ai[i] * br[i] - ar[i] * bi[i];
        float m = sqrtf(cr * cr + ci * ci);
        if (m < 1e-12f) m = 1e-12f;
        ar[i] = cr / m; ai[i] = ci / m;
    }
    fft2(ar, ai, n, 1);     /* inverse -> correlation surface (real) */

    /* peak with wraparound */
    int py = 0, px = 0;
    float best = -1e30f;
    for (int y = 0; y < n; y++)
        for (int x = 0; x < n; x++) {
            float v = ar[(size_t)y * n + x];
            if (v > best) { best = v; py = y; px = x; }
        }

    float val(int y, int x)
    {
        y = (y % n + n) % n; x = (x % n + n) % n;
        return ar[(size_t)y * n + x];
    }
    int wy = (py < n / 2) ? py : py - n;
    int wx = (px < n / 2) ? px : px - n;

    /* parabolic sub-pixel, clipped to +/-0.5 (as in the reference) */
    float dyc = 0.5f * (val(py - 1, px) - val(py + 1, px));
    float dyr = val(py - 1, px) - 2.0f * val(py, px) + val(py + 1, px);
    if (fabsf(dyr) > 1e-12f) {
        dyc /= dyr;
        if (dyc > 0.5f) dyc = 0.5f;
        if (dyc < -0.5f) dyc = -0.5f;
    } else dyc = 0.0f;

    float dxc = 0.5f * (val(py, px - 1) - val(py, px + 1));
    float dxr = val(py, px - 1) - 2.0f * val(py, px) + val(py, px + 1);
    if (fabsf(dxr) > 1e-12f) {
        dxc /= dxr;
        if (dxc > 0.5f) dxc = 0.5f;
        if (dxc < -0.5f) dxc = -0.5f;
    } else dxc = 0.0f;

    *out_dy = wy + dyc;
    *out_dx = wx + dxc;
    free(ar); free(ai); free(br); free(bi);
    return 0;
}

/* ---------- sub-pixel bilinear shift, border-replicate:
 * out[y,x] = img[y - dy, x - dx]   (same convention as the reference) --- */

static void
shift_add(const frame_t *f, float dy, float dx, float *acc, int first)
{
    int w = f->w, h = f->h;
    for (int y = 0; y < h; y++) {
        float sy = y - dy;
        int y0 = (int)sy;
        float fy = sy - y0;
        if (y0 < 0) { y0 = 0; fy = 0; }
        if (y0 > h - 2) { y0 = h - 2; if (y0 < 0) y0 = 0; fy = 0; }
        const float *r0 = f->rgb + (size_t)y0 * w * 3;
        const float *r1 = r0 + (size_t)w * 3;
        float *o = acc + (size_t)y * w * 3;
        for (int x = 0; x < w; x++) {
            float sx = x - dx;
            int x0 = (int)sx;
            float fx = sx - x0;
            if (x0 < 0) { x0 = 0; fx = 0; }
            if (x0 > w - 2) { x0 = w - 2; if (x0 < 0) x0 = 0; fx = 0; }
            int i0 = x0 * 3, i1 = i0 + 3;
            for (int c = 0; c < 3; c++) {
                float top = r0[i0 + c] * (1 - fx) + r0[i1 + c] * fx;
                float bot = r1[i0 + c] * (1 - fx) + r1[i1 + c] * fx;
                float v = top * (1 - fy) + bot * fy;
                if (first) o[x * 3 + c] = v;
                else o[x * 3 + c] += v;
            }
        }
    }
}

/* ---------- encode ---------- */

static int
save_frame(const char *path, const float *acc, int n, int w, int h, int quality)
{
    FILE *fout = fopen(path, "wb");
    if (!fout) { fprintf(stderr, "nxstack: cannot write %s\n", path); return -1; }

    struct jpeg_compress_struct co;
    struct jpeg_error_mgr jerr;
    co.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&co);
    jpeg_stdio_dest(&co, fout);
    co.image_width = w;
    co.image_height = h;
    co.input_components = 3;
    co.in_color_space = JCS_RGB;
    jpeg_set_defaults(&co);
    jpeg_set_quality(&co, quality, TRUE);
    co.comp_info[0].h_samp_factor = 1; co.comp_info[0].v_samp_factor = 1;
    co.comp_info[1].h_samp_factor = 1; co.comp_info[1].v_samp_factor = 1;
    co.comp_info[2].h_samp_factor = 1; co.comp_info[2].v_samp_factor = 1;
    jpeg_start_compress(&co, TRUE);

    JSAMPARRAY row = (*co.mem->alloc_sarray)
        ((j_common_ptr)&co, JPOOL_IMAGE, w * 3, 1);
    float inv_n = 1.0f / n;
    for (int y = 0; y < h; y++) {
        const float *px = acc + (size_t)y * w * 3;
        for (int x = 0; x < w; x++)
            for (int c = 0; c < 3; c++)
                row[0][x * 3 + c] = lin_to_srgb8(px[x * 3 + c] * inv_n);
        jpeg_write_scanlines(&co, row, 1);
    }
    jpeg_finish_compress(&co);
    jpeg_destroy_compress(&co);
    fclose(fout);
    return 0;
}

/* ---------- burst collection ---------- */

static int
cmp_str(const void *a, const void *b)
{
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

static int
ends_with_jpeg(const char *s)
{
    size_t n = strlen(s);
    return n > 4 && (!strcasecmp(s + n - 4, ".jpg") ||
                     !strcasecmp(s + n - 5, ".jpeg"));
}

static int
collect(const char *dir, char ***out_paths, int *out_n)
{
    DIR *d = opendir(dir);
    if (!d) return -1;
    struct dirent *e;
    char **paths = NULL;
    int n = 0, cap = 0;
    while ((e = readdir(d))) {
        if (!ends_with_jpeg(e->d_name)) continue;
        if (n == cap) {
            cap = cap ? cap * 2 : 16;
            paths = realloc(paths, cap * sizeof(char *));
            if (!paths) { closedir(d); return -1; }
        }
        char *p = malloc(strlen(dir) + strlen(e->d_name) + 2);
        sprintf(p, "%s/%s", dir, e->d_name);
        paths[n++] = p;
    }
    closedir(d);
    if (n > 1) qsort(paths, n, sizeof(char *), cmp_str);
    *out_paths = paths;
    *out_n = n;
    return 0;
}

/* ---------- main ---------- */

int
main(int argc, char **argv)
{
    /* burst-detection helper for stackwatch: print WxH of one JPEG */
    if (argc == 3 && !strcmp(argv[1], "--size")) {
        int w, h;
        if (jpeg_size(argv[2], &w, &h)) return 1;
        printf("%dx%d\n", w, h);
        return 0;
    }

    const char *out = "merged.jpg";
    const char *mode = "global";
    float ev = 0.0f;
    int quality = 95;

    char **paths = NULL;
    int npaths = 0;

    int i = 1;
    for (; i < argc; i++) {
        if (!strcmp(argv[i], "-o") && i + 1 < argc) out = argv[++i];
        else if (!strcmp(argv[i], "--mode") && i + 1 < argc) mode = argv[++i];
        else if (!strcmp(argv[i], "--ev") && i + 1 < argc) ev = atof(argv[++i]);
        else if (!strcmp(argv[i], "-q") && i + 1 < argc) quality = atoi(argv[++i]);
        else {
            struct stat st;
            if (stat(argv[i], &st) == 0 && S_ISDIR(st.st_mode)) {
                char **dp; int dn;
                if (collect(argv[i], &dp, &dn) == 0 && dn > 0) {
                    paths = dp; npaths = dn;
                } else {
                    fprintf(stderr, "nxstack: no JPEGs in %s\n", argv[i]);
                    return 1;
                }
            } else {
                paths = realloc(paths, (npaths + 1) * sizeof(char *));
                paths[npaths++] = argv[i];
            }
        }
    }
    if (npaths < 2) {
        fprintf(stderr,
                "nxstack — multi-frame noise reduction (NX300M)\n"
                "usage: nxstack <burst_dir | f1.jpg f2.jpg ...> -o out.jpg\n"
                "       [--mode tripod|global] [--ev -2] [-q 95]\n");
        return 1;
    }
    if (strcmp(mode, "tripod") && strcmp(mode, "global")) {
        fprintf(stderr, "nxstack: unknown mode %s (tripod|global)\n", mode);
        return 1;
    }

    init_gamma();
    init_gamma_inv();
    float ev_gain = (ev != 0.0f) ? powf(2.0f, -ev) : 1.0f;

    frame_t ref;
    if (load_frame(paths[0], &ref, ev_gain)) return 2;
    fprintf(stderr, "nxstack: %d frames %dx%d mode=%s ev=%+.1f\n",
            npaths, ref.w, ref.h, mode, ev);

    float *acc = malloc((size_t)ref.w * ref.h * 3 * sizeof(float));
    if (!acc) return 2;

    /* phase-correlation crop size: largest power of two <= min(w,h), <=1024 */
    int n = 1;
    while (n * 2 <= ref.w && n * 2 <= ref.h && n < 1024) n *= 2;
    int cy = (ref.h - n) / 2, cx = (ref.w - n) / 2;
    float *crop_ref = NULL, *crop_mov = NULL;
    if (!strcmp(mode, "global")) {
        crop_ref = malloc((size_t)n * n * sizeof(float));
        crop_mov = malloc((size_t)n * n * sizeof(float));
        for (int y = 0; y < n; y++)
            memcpy(crop_ref + (size_t)y * n,
                   ref.gray + (size_t)(cy + y) * ref.w + cx,
                   n * sizeof(float));
    }

    shift_add(&ref, 0.0f, 0.0f, acc, 1);
    double t_align = 0.0;

    for (int k = 1; k < npaths; k++) {
        frame_t f;
        if (load_frame(paths[k], &f, ev_gain)) {
            fprintf(stderr, "nxstack: skipping unreadable frame %s\n", paths[k]);
            shift_add(&ref, 0.0f, 0.0f, acc, 0);   /* keep the count right */
            continue;
        }
        if (f.w != ref.w || f.h != ref.h) {
            fprintf(stderr, "nxstack: size mismatch in %s, skipping\n", paths[k]);
            shift_add(&ref, 0.0f, 0.0f, acc, 0);
            frame_free(&f);
            continue;
        }
        float dy = 0.0f, dx = 0.0f;
        if (!strcmp(mode, "global")) {
            for (int y = 0; y < n; y++)
                memcpy(crop_mov + (size_t)y * n,
                       f.gray + (size_t)(cy + y) * ref.w + cx,
                       n * sizeof(float));
            if (phase_correlation(crop_ref, crop_mov, n, &dy, &dx)) {
                dy = dx = 0.0f;
            }
        }
        fprintf(stderr, "  frame %d: shift %+.2f,%+.2f\n", k, dy, dx);
        shift_add(&f, dy, dx, acc, 0);
        frame_free(&f);
    }
    (void)t_align;

    if (save_frame(out, acc, npaths, ref.w, ref.h, quality)) return 3;
    fprintf(stderr, "nxstack: merged %d frames -> %s\n", npaths, out);

    free(acc);
    free(crop_ref); free(crop_mov);
    frame_free(&ref);
    return 0;
}
