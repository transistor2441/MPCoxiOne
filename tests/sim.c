/* The firmware's own app.c and gfx.c on a computer, with simulated hardware, driven from Lua. */
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <lauxlib.h>
#include <lua.h>
#include <lualib.h>

#include "app.h"
#include "controls.h"
#include "display.h"
#include "leds.h"
#include "midi.h"
#include "power.h"
#include "system.h"

static lua_State *L;
static uint32_t now_ms = 5;
static bool pad[PADS_ROWS][PADS_COLUMNS], button[BTN_COUNT];
static int enc[ENC_COUNT];
static control_event_t ev[64];
static unsigned ev_h, ev_t;
static uint8_t led_buf[LEDS_ROWS][LEDS_COLUMNS][3], led_out[LEDS_ROWS][LEDS_COLUMNS][3];
static bool bled[LED_BUTTON_COUNT];
static uint8_t oled[DISPLAY_PAGES][DISPLAY_WIDTH];
static bool usb;
static uint32_t led_busy_until;
static int contrast, bootloader, out_blocked;
static jmp_buf boot_jump;

#define INQ 4096
static struct { uint8_t d[MIDI_SYSEX_MAX]; size_t n; } in[INQ];
static unsigned in_h, in_t;

uint32_t system_millis(void) { return now_ms; }
uint32_t system_micros(void) { return now_ms * 1000; }
void system_enter_bootloader(void) { bootloader = 1; longjmp(boot_jump, 1); }
bool pad_pressed(int x, int y) { return pad[y][x]; }
bool button_pressed(button_t b) { return button[b]; }
int enc_read(int i) { int v = enc[i]; enc[i] = 0; return v; }
bool controls_read(control_event_t *e) { if (ev_h == ev_t) return false; *e = ev[ev_t++ % 64]; return true; }
void leds_set(int x, int y, uint8_t r, uint8_t g, uint8_t b)
{
    if (r > LEDS_MAX_LEVEL || g > LEDS_MAX_LEVEL || b > LEDS_MAX_LEVEL) luaL_error(L, "LED level over the limit");
    led_buf[y][x][0] = r; led_buf[y][x][1] = g; led_buf[y][x][2] = b;
}
bool leds_show(void)
{
    if (now_ms < led_busy_until) return false;
    memcpy(led_out, led_buf, sizeof(led_out)); led_busy_until = now_ms + 4; return true;
}
void leds_button(button_led_t l, bool on) { bled[l] = on; }
void leds_buttons_brightness(uint8_t l) { (void)l; }
void display_contrast(uint8_t l) { contrast = l; }
void display_write(int page, int col, const uint8_t *d, size_t n) { memcpy(&oled[page][col], d, n); }
uint16_t power_battery_mv(void) { return 3900; }
int power_battery_percent(void) { return 78; }
bool power_external(void) { return true; }
bool midi_usb_connected(void) { return usb; }
bool midi_write(midi_port_t p, const uint8_t *b, size_t n)
{
    if (!usb || p != MIDI_USB || out_blocked) return false;
    lua_getglobal(L, "from_oxi");
    for (size_t i = 0; i < n; i++) lua_pushinteger(L, b[i]);
    lua_call(L, (int)n, 0);
    return true;
}
bool midi_read(midi_msg_t *m)
{
    if (in_h == in_t) return false;
    m->port = MIDI_USB; m->data = in[in_t % INQ].d; m->len = in[in_t % INQ].n; in_t++;
    return true;
}

static int l_midi(lua_State *l)
{
    size_t n; const char *s = luaL_checklstring(l, 1, &n);
    if (n > MIDI_SYSEX_MAX) return luaL_error(l, "SysEx of %d bytes, the firmware drops it", (int)n);
    if ((uint8_t)s[0] == 0xF0) for (size_t i = 1; i + 1 < n; i++) if (s[i] & 0x80) return luaL_error(l, "8-bit byte in SysEx");
    if (in_h - in_t >= INQ) return luaL_error(l, "input queue full");
    if (!usb) return 0;
    memcpy(in[in_h % INQ].d, s, n); in[in_h % INQ].n = n; in_h++;
    return 0;
}
static int l_tick(lua_State *l) { (void)l; now_ms++; if (!setjmp(boot_jump)) app_tick(); return 0; }
static int l_pad(lua_State *l)
{
    int x = (int)luaL_checkinteger(l, 1), y = (int)luaL_checkinteger(l, 2); bool on = lua_toboolean(l, 3);
    pad[y][x] = on; ev[ev_h++ % 64] = (control_event_t){.is_pad = true, .pressed = on, .x = (uint8_t)x, .y = (uint8_t)y, .time = now_ms};
    return 0;
}
static int l_button(lua_State *l)
{
    int b = (int)luaL_checkinteger(l, 1); bool on = lua_toboolean(l, 2);
    button[b] = on; ev[ev_h++ % 64] = (control_event_t){.pressed = on, .button = (button_t)b, .time = now_ms};
    return 0;
}
static int l_turn(lua_State *l) { enc[luaL_checkinteger(l, 1)] += (int)luaL_checkinteger(l, 2); return 0; }
static int l_usb(lua_State *l) { usb = lua_toboolean(l, 1); in_t = in_h; return 0; }
static int l_block(lua_State *l) { out_blocked = lua_toboolean(l, 1); return 0; }
static int l_led(lua_State *l)
{
    uint8_t *c = led_out[luaL_checkinteger(l, 2)][luaL_checkinteger(l, 1)];
    for (int i = 0; i < 3; i++) lua_pushinteger(l, c[i]);
    return 3;
}
static int l_bled(lua_State *l) { lua_pushboolean(l, bled[luaL_checkinteger(l, 1)]); return 1; }
static int l_oled(lua_State *l) { lua_pushlstring(l, (const char *)oled, sizeof(oled)); return 1; }
static int l_info(lua_State *l) { lua_pushinteger(l, now_ms); lua_pushinteger(l, contrast); lua_pushboolean(l, bootloader); bootloader = 0; return 3; }
static int l_jump(lua_State *l) { now_ms += (uint32_t)luaL_checkinteger(l, 1); return 0; }

int main(int argc, char **argv)
{
    L = luaL_newstate();
    luaL_openlibs(L);
    static const luaL_Reg f[] = {{"midi", l_midi}, {"tick", l_tick}, {"pad", l_pad}, {"button", l_button}, {"turn", l_turn},
        {"usb", l_usb}, {"block", l_block}, {"led", l_led}, {"bled", l_bled}, {"oled", l_oled}, {"info", l_info}, {"jump", l_jump}, {NULL, NULL}};
    luaL_newlib(L, f);
    lua_setglobal(L, "hw");
    app_init();
    if (luaL_dofile(L, argc > 1 ? argv[1] : "run.lua")) { fprintf(stderr, "%s\n", lua_tostring(L, -1)); return 1; }
    return 0;
}
