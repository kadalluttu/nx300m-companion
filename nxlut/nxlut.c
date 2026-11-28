/*
 * nxlut — in-camera 3D LUT developer for the Samsung NX300M
 *
 * Applies a .cube 3D LUT (Adobe/Resolve format) to JPEG photos,
 * writing a graded copy. Runs on the camera (ARM softfp, links
 * against the camera's own libjpeg) or under qemu for testing.
 *
 * Usage:
 *   nxlut <input.jpg> <lut.cube> <output.jpg> [-q N]
 *   nxlut <dir>       <lut.cube>              [-q N]   (batch: *_LUT.jpg)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <math.h>
#include <dirent.h>
#include <sys/stat.h>
#include <jpeglib.h>

typedef struct {
    int size;
    float *data;        /* 3*size^3 floats, [idx][3], idx = r + g*size + b*size*size */
    float dmin[3], dmax[3];
} lut3d;

static int
load_cube(const char *fn, lut3d *L)
{
    FILE *f = fopen(fn, "r");
    char line[512];
    if (!f) { fprintf(stderr, "nxlut: cannot open LUT %s\n", fn); return -1; }

    L->size = 0;
    L->dmin[0] = L->dmin[1] = L->dmin[2] = 0.0f;
    L->dmax[0] = L->dmax[1] = L->dmax[2] = 1.0f;

    /* first pass: find LUT_3D_SIZE and DOMAIN */
    while (fgets(line, sizeof(line), f)) {
        if (!strncmp(line, "LUT_3D_SIZE", 11))
            L->size = atoi(line + 11);
        else if (!strncmp(line, "DOMAIN_MIN", 10))
            sscanf(line + 10, "%f %f %f", &L->dmin[0], &L->dmin[1], &L->dmin[2]);
        else if (!strncmp(line, "DOMAIN_MAX", 10))
            sscanf(line + 10, "%f %f %f", &L->dmax[0], &L->dmax[1], &L->dmax[2]);
    }
    if (L->size < 2 || L->size > 129) {
        fprintf(stderr, "nxlut: bad/missing LUT_3D_SIZE in %s\n", fn);
        fclose(f); return -2;
    }
    int total = L->size * L->size * L->size;
    L->data = malloc((size_t)total * 3 * sizeof(float));
    if (!L->data) { fclose(f); return -3; }

    rewind(f);
    int i = 0;
    while (fgets(line, sizeof(line), f) && i < total) {
        if (line[0] == '#' || line[0] == '\n' || line[0] == '\r') continue;
        float r, g, b;
        if (sscanf(line, "%f %f %f", &r, &g, &b) == 3) {
            L->data[i * 3 + 0] = r;
            L->data[i * 3 + 1] = g;
            L->data[i * 3 + 2] = b;
            i++;
        }
    }
    fclose(f);
    if (i < total) {
        fprintf(stderr, "nxlut: expected %d LUT entries, got %d in %s\n", total, i, fn);
        free(L->data); return -4;
    }
    return 0;
}

/* trilinear interpolation through the 3D grid; in/out are 0..1 */
static void
lut_apply(const lut3d *L, float *r, float *g, float *b)
{
    const int s1 = L->size - 1;
    float dr = (L->dmax[0] - L->dmin[0]) ? (L->dmax[0] - L->dmin[0]) : 1.0f;
    float dg = (L->dmax[1] - L->dmin[1]) ? (L->dmax[1] - L->dmin[1]) : 1.0f;
    float db = (L->dmax[2] - L->dmin[2]) ? (L->dmax[2] - L->dmin[2]) : 1.0f;

    float x = ((*r - L->dmin[0]) / dr) * s1;
    float y = ((*g - L->dmin[1]) / dg) * s1;
    float z = ((*b - L->dmin[2]) / db) * s1;

    if (x < 0) x = 0; if (x > s1) x = s1;
    if (y < 0) y = 0; if (y > s1) y = s1;
    if (z < 0) z = 0; if (z > s1) z = s1;

    int x0 = (int)x, y0 = (int)y, z0 = (int)z;
    int x1 = (x0 < s1) ? x0 + 1 : x0;
    int y1 = (y0 < s1) ? y0 + 1 : y0;
    int z1 = (z0 < s1) ? z0 + 1 : z0;
    float fx = x - x0, fy = y - y0, fz = z - z0;

    const float *d = L->data;
    const int S = L->size;
#define IDX(xx, yy, zz) (((xx) + (yy) * S + (zz) * S * S) * 3)
    float out[3] = {0, 0, 0};
    /* 8 corners */
    for (int c = 0; c < 8; c++) {
        int xx = (c & 1) ? x1 : x0;
        int yy = (c & 2) ? y1 : y0;
        int zz = (c & 4) ? z1 : z0;
        float wx = (c & 1) ? fx : (1 - fx);
        float wy = (c & 2) ? fy : (1 - fy);
        float wz = (c & 4) ? fz : (1 - fz);
        float w = wx * wy * wz;
        const float *p = &d[IDX(xx, yy, zz)];
        out[0] += w * p[0];
        out[1] += w * p[1];
        out[2] += w * p[2];
    }
#undef IDX
    *r = out[0]; *g = out[1]; *b = out[2];
}

static int
process_file(const char *in, const char *out, const lut3d *L, int quality)
{
    FILE *fin = fopen(in, "rb");
    if (!fin) { fprintf(stderr, "nxlut: cannot open %s\n", in); return -1; }

    struct jpeg_decompress_struct ci;
    struct jpeg_compress_struct co;
    struct jpeg_error_mgr jerr_in, jerr_out;
    int rc = -1;

    ci.err = jpeg_std_error(&jerr_in);
    jpeg_create_decompress(&ci);
    jpeg_stdio_src(&ci, fin);
    if (jpeg_read_header(&ci, TRUE) != JPEG_HEADER_OK) {
        fprintf(stderr, "nxlut: %s: not a JPEG\n", in);
        goto out;
    }
    ci.out_color_space = JCS_RGB;   /* converts YCbCr (and CMYK) to RGB */
    jpeg_start_decompress(&ci);

    FILE *fout = fopen(out, "wb");
    if (!fout) { fprintf(stderr, "nxlut: cannot write %s\n", out); goto out; }

    co.err = jpeg_std_error(&jerr_out);
    jpeg_create_compress(&co);
    jpeg_stdio_dest(&co, fout);
    co.image_width = ci.output_width;
    co.image_height = ci.output_height;
    co.input_components = 3;
    co.in_color_space = JCS_RGB;
    jpeg_set_defaults(&co);
    jpeg_set_quality(&co, quality, TRUE);
    /* 4:4:4 chroma — no subsampling: keep the graded colors exact */
    co.comp_info[0].h_samp_factor = 1; co.comp_info[0].v_samp_factor = 1;
    co.comp_info[1].h_samp_factor = 1; co.comp_info[1].v_samp_factor = 1;
    co.comp_info[2].h_samp_factor = 1; co.comp_info[2].v_samp_factor = 1;
    jpeg_start_compress(&co, TRUE);

    JSAMPARRAY row = (*ci.mem->alloc_sarray)
        ((j_common_ptr)&ci, JPOOL_IMAGE, ci.output_width * 3, 1);
    while (ci.output_scanline < ci.output_height) {
        jpeg_read_scanlines(&ci, row, 1);
        for (JDIMENSION x = 0; x < ci.output_width; x++) {
            float r = row[0][x * 3 + 0] / 255.0f;
            float g = row[0][x * 3 + 1] / 255.0f;
            float b = row[0][x * 3 + 2] / 255.0f;
            lut_apply(L, &r, &g, &b);
            row[0][x * 3 + 0] = (JSAMPLE)(r < 0 ? 0 : (r > 1 ? 255 : r * 255.0f + 0.5f));
            row[0][x * 3 + 1] = (JSAMPLE)(g < 0 ? 0 : (g > 1 ? 255 : g * 255.0f + 0.5f));
            row[0][x * 3 + 2] = (JSAMPLE)(b < 0 ? 0 : (b > 1 ? 255 : b * 255.0f + 0.5f));
        }
        jpeg_write_scanlines(&co, row, 1);
    }
    jpeg_finish_compress(&co);
    jpeg_destroy_compress(&co);
    fclose(fout);
    rc = 0;
out:
    jpeg_destroy_decompress(&ci);
    fclose(fin);
    return rc;
}

static int
ends_with_jpg(const char *s)
{
    size_t n = strlen(s);
    return n > 4 && !strcasecmp(s + n - 4, ".jpg");
}

int
main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr,
                "nxlut — 3D LUT developer for Samsung NX300M\n"
                "usage: nxlut <input.jpg|dir> <lut.cube> [output.jpg] [-q N]\n"
                "  dir mode: writes <name>_LUT.jpg next to each JPEG, skips existing\n");
        return 1;
    }
    const char *in = argv[1], *lutfile = argv[2], *out = NULL;
    int quality = 92;
    for (int i = 3; i < argc; i++) {
        if (!strcmp(argv[i], "-q") && i + 1 < argc) quality = atoi(argv[++i]);
        else out = argv[i];
    }

    lut3d L;
    if (load_cube(lutfile, &L)) return 2;

    struct stat st;
    if (stat(in, &st) == 0 && S_ISDIR(st.st_mode)) {
        DIR *d = opendir(in);
        if (!d) { fprintf(stderr, "nxlut: cannot open dir %s\n", in); return 3; }
        struct dirent *e;
        char path[1024], opath[1024];
        int ok = 0, skip = 0, fail = 0;
        while ((e = readdir(d))) {
            if (!ends_with_jpg(e->d_name)) continue;
            snprintf(path, sizeof(path), "%s/%s", in, e->d_name);
            snprintf(opath, sizeof(opath), "%s/%.*s_LUT.jpg", in,
                     (int)(strlen(e->d_name) - 4), e->d_name);
            struct stat ost;
            if (stat(opath, &ost) == 0) { skip++; continue; }
            if (!process_file(path, opath, &L, quality)) {
                ok++;
                fprintf(stderr, "nxlut: %s -> %s\n", path, opath);
            } else fail++;
        }
        closedir(d);
        fprintf(stderr, "nxlut: done: %d ok, %d skipped, %d failed\n", ok, skip, fail);
        return fail ? 4 : 0;
    }

    if (!out) {
        size_t n = strlen(in);
        out = malloc(n + 9);
        snprintf((char *)out, n + 9, "%.*s_LUT.jpg", (int)(n - 4), in);
    }
    int rc = process_file(in, out, &L, quality);
    if (!rc) fprintf(stderr, "nxlut: %s -> %s (q%d, %dx%d LUT)\n",
                     in, out, quality, L.size, L.size);
    return rc ? 5 : 0;
}
