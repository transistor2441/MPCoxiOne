#include "gfx.h"

#include <stdint.h>
#include <string.h>

#include "display.h"
#include "font.h"

static uint8_t frame[DISPLAY_PAGES][DISPLAY_WIDTH];
static uint8_t shown[DISPLAY_PAGES][DISPLAY_WIDTH];
static bool shown_valid;

static void pixel(int x, int y, bool on)
{
    if (x < 0 || x >= DISPLAY_WIDTH || y < 0 || y >= DISPLAY_HEIGHT) {
        return;
    }
    uint8_t bit = (uint8_t)(1u << (y & 7));
    if (on) {
        frame[y >> 3][x] |= bit;
    } else {
        frame[y >> 3][x] &= (uint8_t)~bit;
    }
}

void gfx_clear(void)
{
    memset(frame, 0, sizeof(frame));
}

void gfx_rect(int x, int y, int w, int h, bool on)
{
    for (int j = 0; j < h; j++) {
        for (int i = 0; i < w; i++) {
            pixel(x + i, y + j, on);
        }
    }
}

int gfx_text(int x, int y, const char *s, int max_chars, bool on)
{
    for (int n = 0; *s && n < max_chars; s++, n++, x += FONT_WIDTH) {
        char c = *s < FONT_FIRST || *s > FONT_LAST ? '?' : *s;
        for (int col = 0; col < FONT_WIDTH; col++) {
            uint8_t bits = font[c - FONT_FIRST][col];
            for (int row = 0; row < FONT_HEIGHT; row++) {
                if (bits & (1u << row)) {
                    pixel(x + col, y + row, on);
                }
            }
        }
    }
    return x;
}

int gfx_text_right(int right, int y, const char *s, int max_chars, bool on)
{
    int len = (int)strlen(s);
    if (len > max_chars) {
        len = max_chars;
    }
    return gfx_text(right - len * FONT_WIDTH, y, s, max_chars, on);
}

void gfx_text_centre(int y, const char *s, bool on)
{
    gfx_text((DISPLAY_WIDTH - (int)strlen(s) * FONT_WIDTH) / 2, y, s, 99, on);
}

void gfx_play(int x, int y, bool on)
{
    for (int i = 0; i < 4; i++) {
        gfx_rect(x + i, y + i, 1, 7 - 2 * i, on);
    }
}

void gfx_dot(int x, int y, bool on)
{
    gfx_rect(x + 1, y, 3, 5, on);
    gfx_rect(x, y + 1, 5, 3, on);
}

void gfx_flush(void)
{
    for (int page = 0; page < DISPLAY_PAGES; page++) {
        if (shown_valid && memcmp(frame[page], shown[page], DISPLAY_WIDTH) == 0) {
            continue;
        }
        display_write(page, 0, frame[page], DISPLAY_WIDTH);
        memcpy(shown[page], frame[page], DISPLAY_WIDTH);
    }
    shown_valid = true;
}
