#ifndef GFX_H
#define GFX_H
#include <stdbool.h>

/* A frame buffer for the OLED. gfx_flush() only sends the strips that changed. */
void gfx_clear(void);
void gfx_rect(int x, int y, int w, int h, bool on);
/* Lit pixels only. Returns the x after the last character; max_chars cuts the text. */
int gfx_text(int x, int y, const char *s, int max_chars, bool on);
int gfx_text_right(int right, int y, const char *s, int max_chars, bool on);
void gfx_text_centre(int y, const char *s, bool on);
void gfx_play(int x, int y, bool on);
void gfx_dot(int x, int y, bool on);
void gfx_flush(void);
#endif
