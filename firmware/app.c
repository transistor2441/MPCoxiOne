/*
 * The OXI ONE's side of the controller. It sends what is played and turned,
 * and shows what the MPC's script asks for. What a pad or button does is
 * decided in the script, so most changes need no new firmware. Kept here:
 * animations in time with the tempo, encoder acceleration, auto-repeat, the
 * settings page and the waiting screen.
 */
#include "app.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "controls.h"
#include "display.h"
#include "gfx.h"
#include "leds.h"
#include "midi.h"
#include "power.h"
#include "proto.h"
#include "system.h"

#define PADS                (PADS_COLUMNS * PADS_ROWS)

#define LED_FRAME_MS        20
#define SCREEN_FRAME_MS     40
#define ENCODER_MS          4
#define HELLO_WAIT_MS       500
#define HELLO_LINKED_MS     1500
#define LINK_TIMEOUT_MS     6000
#define TOAST_MS            1400
#define REPEAT_DELAY_MS     400
#define REPEAT_MS           110
#define CLOCK_TIMEOUT_MS    300     /* a tick every 125 ms is 20 BPM */
#define UPDATE_HOLD_MS      2000
#define DIM_AFTER_MS        (10u * 60u * 1000u)  /* the screen */
#define REST_AFTER_MS       (3u * 60u * 1000u)   /* the pads, to half */
#define TREND_SAMPLE_MS     60000u
#define TREND_SAMPLES       10
#define EXT_TIMEOUT_MS      5000    /* the sampler's colours are dropped when they stop coming */
#define REMOTE_TIMEOUT_MS   3000    /* page 3: the plugin's pads and texts, while they keep coming */
#define REMOTE_PING_MS      1000

/*
 * Most the pad LEDs may draw together, as the sum of all their levels. An
 * all-white page at full level would be 128 x 3 x 76 = 29000. This keeps the
 * pads well below what a 500 mA USB port gives, because the rest of the OXI ONE
 * and its charger share that. Halved when the battery is nearly empty.
 */
#define LED_BUDGET          3600
#define LOW_BATTERY         20      /* percent */

typedef struct {
    uint8_t mode, r, g, b;
} pad_colour_t;

/* ---- State ---- */

static bool linked;
static bool need_all;               /* ask the script to send everything again */
static bool version_mismatch;
static uint32_t last_heard, last_hello;

static pad_colour_t pads[PADS];
static uint8_t button_modes[LED_BUTTON_COUNT];
static char texts[TXT_COUNT][TEXT_MAX + 1];
static uint8_t bars[ENC_COUNT];
static bool playing;
static uint8_t recording;
static uint16_t bpm10 = 1200;
static uint32_t toast_at;
static bool toast_on;

static bool route_direct;
static bool route_remote;           /* page 3 */
static bool route_keys;             /* the pads play the notes of CMD_KEYS */
typedef struct {
    uint8_t count;
    uint8_t note[KEY_NOTES];
} key_t8;
static key_t8 key_map[PADS];
static key_t8 key_held[PADS];       /* what each held pad started */
static uint8_t key_sounding[128];   /* how many held pads play this note */
static uint8_t remote_rgb[PADS][3];
static char remote_texts[TXT_COUNT][TEXT_MAX + 1];
static uint8_t remote_bars[ENC_COUNT];
static uint32_t remote_at, remote_ping_at;
static bool remote_seen;
static uint8_t direct_velocity = 100;

static uint8_t overlay[PADS];       /* OVL_ values from the script */
static uint8_t ext_rgb[4][16][3];   /* the sampler's colours: banks A, C, E, G */
static bool ext_banks;              /* format 2: all four banks came */
static uint32_t ext_at;
static bool ext_seen;

static uint8_t cfg_pads = 45;       /* percent */
static uint8_t cfg_buttons = 1;     /* 0-7 */
static uint8_t cfg_contrast = 127;  /* 0-127 */
static uint8_t cfg_accel = 2;       /* 0-3 */
static bool cfg_local;              /* changed on the settings page: keep it over the script's */

static bool in_settings;
static uint32_t update_held_since;
static bool update_held;

static uint8_t pad_sent[PADS];      /* channel + 1 the note-on went out on, 0 = not sent */
static bool button_sent[BTN_COUNT];
static uint32_t repeat_at[BTN_COUNT];

static uint32_t enc_last_step[ENC_COUNT];
static uint32_t enc_sent_at;
static int enc_pending[ENC_COUNT];

static uint32_t beat_origin;        /* where the free-running beat starts */
static uint32_t clock_ticks, clock_at;
static bool clock_seen;

static uint16_t trend_mv[TREND_SAMPLES];    /* battery, once a minute, newest last */
static int trend_count;
static uint32_t trend_at;

static uint32_t last_input;
static bool dimmed;
static uint32_t led_at, screen_at;
static uint8_t led_shown[PADS][3];
static bool led_pending;

/* ---- MIDI out ---- */

#define OUT_SIZE 128                /* a power of two */
static uint8_t out[OUT_SIZE][3];
static uint32_t out_head, out_tail;

static void out_flush(void)
{
    if (!midi_usb_connected()) {
        out_tail = out_head;
        return;
    }
    while (out_tail != out_head && midi_write(MIDI_USB, out[out_tail & (OUT_SIZE - 1)], 3)) {
        out_tail++;
    }
}

static void send3(uint8_t status, uint8_t a, uint8_t b)
{
    if (out_head - out_tail >= OUT_SIZE) {
        return;
    }
    uint8_t *m = out[out_head & (OUT_SIZE - 1)];
    m[0] = status;
    m[1] = a & 0x7F;
    m[2] = b & 0x7F;
    out_head++;
}

static void send_note(uint8_t channel, uint8_t note, uint8_t velocity)
{
    send3((uint8_t)((velocity ? 0x90 : 0x80) | channel), note, velocity);
}

static void key_press(uint8_t pad, uint8_t velocity)
{
    key_held[pad] = key_map[pad];
    for (int i = 0; i < key_held[pad].count; i++) {
        uint8_t note = key_held[pad].note[i];
        if (key_sounding[note]++) {
            send_note(CH_KEYS, note, 0);    /* two pads, one note: play it again */
        }
        send_note(CH_KEYS, note, velocity);
    }
}

static void key_release(uint8_t pad)
{
    for (int i = 0; i < key_held[pad].count; i++) {
        uint8_t note = key_held[pad].note[i];
        if (key_sounding[note] && --key_sounding[note] == 0) {
            send_note(CH_KEYS, note, 0);
        }
    }
    key_held[pad].count = 0;
}

/* ---- Link ---- */

static void clear_surface(void)
{
    memset(pads, 0, sizeof(pads));
    memset(button_modes, 0, sizeof(button_modes));
    memset(texts, 0, sizeof(texts));
    memset(bars, 0, sizeof(bars));
    toast_on = false;
    playing = false;
    recording = 0;
    route_direct = false;
    route_remote = false;
    route_keys = false;
    memset(key_map, 0, sizeof(key_map));
    memset(overlay, 0, sizeof(overlay));
    memset(remote_rgb, 0, sizeof(remote_rgb));
    memset(remote_texts, 0, sizeof(remote_texts));
    memset(remote_bars, 0, sizeof(remote_bars));
    remote_seen = false;
}

static void unlink_script(void)
{
    /* Let go of held pads, or a note could hang. Dropped if the cable is out. */
    for (int i = 0; i < PADS; i++) {
        key_release((uint8_t)i);
        if (pad_sent[i]) {
            send_note((uint8_t)(pad_sent[i] - 1), (uint8_t)i, 0);
            pad_sent[i] = 0;
        }
    }
    memset(button_sent, 0, sizeof(button_sent));
    memset(enc_pending, 0, sizeof(enc_pending));
    linked = false;
    need_all = true;
    clear_surface();
}

static void apply_config(void)
{
    leds_buttons_brightness(cfg_buttons);
    display_contrast((uint8_t)(dimmed ? cfg_contrast / 6 : cfg_contrast * 2 + 1));
}

static void set_text(int field, const uint8_t *s, size_t len)
{
    if (field >= TXT_COUNT) {
        return;
    }
    if (len > TEXT_MAX) {
        len = TEXT_MAX;
    }
    memcpy(texts[field], s, len);
    texts[field][len] = '\0';
    if (field == TXT_TOAST) {
        toast_on = len > 0;
        toast_at = system_millis();
    }
}

static void handle_sysex(const uint8_t *m, size_t len)
{
    if (len < SYX_HEAD + 1 || m[1] != SYX_ID0 || m[2] != SYX_ID1 || m[3] != SYX_ID2) {
        return;
    }
    const uint8_t *d = &m[SYX_HEAD];
    size_t n = len - SYX_HEAD - 1;      /* without F7 */
    uint8_t cmd = m[4];

    if (cmd == CMD_REMOTE_PADS || cmd == CMD_REMOTE_TEXT || cmd == CMD_REMOTE_BAR) {   /* a plugin: keeps no link alive */
        if (cmd == CMD_REMOTE_PADS && n >= 1) {
            for (size_t i = 0; d[0] + i < PADS && 1 + i * 3 + 2 < n; i++) {
                memcpy(remote_rgb[d[0] + i], d + 1 + i * 3, 3);
            }
        } else if (cmd == CMD_REMOTE_TEXT && n >= 1 && d[0] < TXT_COUNT) {
            if (d[0] == TXT_TOAST) {
                set_text(TXT_TOAST, d + 1, n - 1);
            } else {
                size_t len = n - 1 > TEXT_MAX ? TEXT_MAX : n - 1;
                memcpy(remote_texts[d[0]], d + 1, len);
                remote_texts[d[0]][len] = '\0';
            }
        } else if (cmd == CMD_REMOTE_BAR && n >= 2 && d[0] < ENC_COUNT) {
            remote_bars[d[0]] = d[1];
        }
        remote_at = system_millis();
        remote_seen = true;
        return;
    }
    if (cmd == CMD_EXT_COLOURS) {       /* not the script: keeps no link alive */
        if (n >= 1 + 4 * 16 * 3 && d[0] == EXT_COLOURS_BANKS) {
            memcpy(ext_rgb, d + 1, sizeof(ext_rgb));
            ext_banks = true;
        } else if (n >= 1 + 16 * 3 && d[0] == EXT_COLOURS_FORMAT) {
            memcpy(ext_rgb[0], d + 1, sizeof(ext_rgb[0]));
            ext_banks = false;
        } else {
            return;
        }
        ext_at = system_millis();
        ext_seen = true;
        return;
    }

    if (cmd == CMD_BYE) {
        unlink_script();
        return;
    }
    if (cmd == CMD_ALIVE && n >= 1) {
        version_mismatch = d[0] != PROTO_VERSION;
        if (version_mismatch) {
            unlink_script();
            return;
        }
    }
    if (version_mismatch) {
        return;
    }
    if (!linked) {
        linked = true;
        last_input = system_millis();
    }
    last_heard = system_millis();

    switch (cmd) {
    case CMD_CONFIG:
        need_all = false;       /* the first message of a complete update */
        if (n >= 4 && !cfg_local) {
            cfg_pads = d[0] < 5 ? 5 : d[0] > 100 ? 100 : d[0];
            cfg_buttons = d[1] > 7 ? 7 : d[1];
            cfg_contrast = d[2];
            cfg_accel = d[3] > 3 ? 3 : d[3];
            apply_config();
        }
        break;
    case CMD_PADS:
        for (; n >= 5; n -= 5, d += 5) {
            pads[d[0]] = (pad_colour_t){d[1] < MODE_COUNT ? d[1] : MODE_SOLID, d[2], d[3], d[4]};
        }
        break;
    case CMD_BUTTONS:
        for (; n >= 2; n -= 2, d += 2) {
            if (d[0] < LED_BUTTON_COUNT) {
                button_modes[d[0]] = d[1];
            }
        }
        break;
    case CMD_TEXT:
        if (n >= 1) {
            set_text(d[0], d + 1, n - 1);
        }
        break;
    case CMD_BAR:
        if (n >= 2 && d[0] < ENC_COUNT) {
            bars[d[0]] = d[1];
        }
        break;
    case CMD_TRANSPORT:
        if (n >= 4) {
            if (d[0] && !playing) {
                beat_origin = system_millis();
            }
            playing = d[0] != 0;
            recording = d[1];
            uint16_t bpm = (uint16_t)(d[2] << 7 | d[3]);
            if (bpm >= 200 && bpm <= 9999) {
                bpm10 = bpm;
            }
        }
        break;
    case CMD_OVERLAY:
        if (n >= 1) {
            for (size_t i = 1; i < n && d[0] + i - 1 < PADS; i++) {
                overlay[d[0] + i - 1] = d[i];
            }
        }
        break;
    case CMD_KEYS:
        for (size_t i = 0; i + 1 < n && i + 1 + d[i + 1] < n; i += 2u + d[i + 1]) {
            if (d[i] < PADS && d[i + 1] <= KEY_NOTES) {
                key_t8 *k = &key_map[d[i]];
                k->count = d[i + 1];
                for (int j = 0; j < k->count; j++) {
                    k->note[j] = d[i + 2 + j] & 0x7F;
                }
            }
        }
        break;
    case CMD_PAD_ROUTE:
        if (n >= 2) {
            bool was = route_remote;
            route_direct = d[0] == 1;
            route_remote = d[0] == 2;
            route_keys = d[0] == 3;
            direct_velocity = d[1] ? d[1] : 1;
            if (route_remote != was) {
                send3(0xB0 | CH_REMOTE, CC_REMOTE, route_remote ? 1 : 0);
                remote_ping_at = system_millis();
            }
        }
        break;
    default:
        break;
    }
}

static void read_midi(void)
{
    midi_msg_t msg;
    while (midi_read(&msg)) {
        if (msg.port != MIDI_USB) {
            continue;
        }
        switch (msg.data[0]) {
        case 0xF0:
            handle_sysex(msg.data, msg.len);
            break;
        case 0xF8:
            clock_ticks++;
            clock_at = system_millis();
            clock_seen = true;
            break;
        case 0xFA:
            clock_ticks = (uint32_t)-1;     /* the next tick is the first of the bar */
            break;
        default:
            break;
        }
    }
}

static void link_tick(uint32_t now)
{
    if (!midi_usb_connected()) {
        if (linked) {
            unlink_script();
        }
        version_mismatch = false;
        last_hello = now - HELLO_WAIT_MS;
        return;
    }
    if (linked && now - last_heard > LINK_TIMEOUT_MS) {
        unlink_script();
    }
    if (linked && route_remote && now - remote_ping_at >= REMOTE_PING_MS) {
        remote_ping_at = now;
        send3(0xB0 | CH_REMOTE, CC_REMOTE, 1);
    }
    if (now - last_hello >= (linked && !need_all ? HELLO_LINKED_MS : HELLO_WAIT_MS)) {
        last_hello = now;
        send3(0xB0 | CH_SCRIPT, CC_FEATURES, FEATURE_KEYS);
        send3(0xB0 | CH_SCRIPT, CC_HELLO, (uint8_t)(PROTO_VERSION + (need_all ? HELLO_FRESH : 0)));
    }
}

/* ---- Beat ---- */

/* 0-255 through the current beat: from the MPC's clock if it sends one, else free-running. */
static uint8_t beat_phase(uint32_t now)
{
    if (clock_seen && now - clock_at < CLOCK_TIMEOUT_MS) {
        return (uint8_t)(clock_ticks % 24 * 256 / 24);
    }
    clock_seen = false;
    uint32_t beat_ms = 600000u / bpm10;
    return (uint8_t)((now - beat_origin) % beat_ms * 256 / beat_ms);
}

/* ---- Controls ---- */

static bool is_arrow(button_t b)
{
    return b == BTN_LEFT || b == BTN_RIGHT || b == BTN_UP || b == BTN_DOWN;
}

static void adjust(uint8_t *value, int steps, int low, int high)
{
    int v = *value + steps;
    *value = (uint8_t)(v < low ? low : v > high ? high : v);
}

static void settings_button(const control_event_t *e, uint32_t now)
{
    if (e->pressed && e->button == BTN_BACK) {
        in_settings = false;
        update_held = false;
    } else if (e->button == BTN_ENC4) {
        update_held = e->pressed;
        update_held_since = now;
    }
}

static void read_controls(uint32_t now)
{
    control_event_t e;
    while (controls_read(&e)) {
        last_input = now;
        if (e.is_pad) {
            uint8_t note = (uint8_t)(e.y * PADS_COLUMNS + e.x);
            if (!e.pressed) {
                key_release(note);
                if (pad_sent[note]) {
                    send_note((uint8_t)(pad_sent[note] - 1), note, 0);
                    pad_sent[note] = 0;
                }
            } else if (linked && route_keys) {
                key_press(note, button_pressed(BTN_SHIFT) ? 127 : direct_velocity);
            } else if (linked) {
                uint8_t channel = route_remote ? CH_REMOTE : route_direct ? CH_DIRECT : CH_SCRIPT;
                uint8_t velocity = !route_direct || button_pressed(BTN_SHIFT) ? 127 : direct_velocity;
                send_note(channel, note, velocity);
                pad_sent[note] = (uint8_t)(channel + 1);
            }
            continue;
        }

        if (!e.pressed && button_sent[e.button]) {
            button_sent[e.button] = false;
            send_note(CH_BUTTONS, (uint8_t)e.button, 0);
            continue;
        }
        if (in_settings) {
            settings_button(&e, now);
            continue;
        }
        if (!e.pressed) {
            continue;
        }
        if (e.button == BTN_BACK && button_pressed(BTN_SHIFT)) {
            in_settings = true;
            update_held = false;
            continue;
        }
        if (linked) {
            button_sent[e.button] = true;
            repeat_at[e.button] = now + REPEAT_DELAY_MS;
            send_note(CH_BUTTONS, (uint8_t)e.button, 127);
        }
    }

    for (int b = 0; b < BTN_COUNT; b++) {
        if (button_sent[b] && is_arrow((button_t)b) && (int32_t)(now - repeat_at[b]) >= 0) {
            repeat_at[b] = now + REPEAT_MS;
            send_note(CH_BUTTONS, (uint8_t)b, 64);
        }
    }

    if (in_settings && update_held && now - update_held_since >= UPDATE_HOLD_MS) {
        gfx_clear();
        gfx_text_centre(20, "MODE MISE A JOUR", true);
        gfx_text_centre(34, "Port: OXI ONE FW Update", true);
        gfx_flush();
        system_enter_bootloader();
    }
}

static int accelerate(int i, int steps, uint32_t now)
{
    uint32_t gap = now - enc_last_step[i];
    enc_last_step[i] = now;
    if (button_pressed(BTN_SHIFT)) {
        return steps;               /* fine */
    }
    int factor = gap < 25 ? 4 : gap < 50 ? 3 : gap < 90 ? 2 : 1;
    if (factor > 1 + cfg_accel) {
        factor = 1 + cfg_accel;
    }
    return steps * factor;
}

static void read_encoders(uint32_t now)
{
    if (now - enc_sent_at < ENCODER_MS) {
        return;
    }
    enc_sent_at = now;
    for (int i = 0; i < ENC_COUNT; i++) {
        int steps = enc_read(i);
        if (steps != 0) {
            last_input = now;
        }
        if (in_settings) {
            if (steps == 0) {
                continue;
            }
            switch (i) {
            case 0: adjust(&cfg_pads, steps * 5, 5, 100); break;
            case 1: adjust(&cfg_buttons, steps, 0, 7); break;
            case 2: adjust(&cfg_contrast, steps * 5, 0, 127); break;
            default: adjust(&cfg_accel, steps, 0, 3); break;
            }
            cfg_local = true;
            apply_config();
            continue;
        }
        if (!linked) {
            continue;
        }
        if (steps != 0) {
            enc_pending[i] += accelerate(i, steps, now);
        }
        /* Not more than the queue takes; the rest follows in the next pass. */
        if (enc_pending[i] != 0 && out_head - out_tail < OUT_SIZE / 2) {
            int v = enc_pending[i] > 63 ? 63 : enc_pending[i] < -63 ? -63 : enc_pending[i];
            enc_pending[i] -= v;
            send3((uint8_t)(0xB0 | (route_remote ? CH_REMOTE : CH_SCRIPT)), (uint8_t)(CC_ENCODER + i), (uint8_t)(v & 0x7F));
        }
    }
}

/* ---- Pads and button LEDs ---- */

/* 7-bit colour to LED level: squared, because the eye sees low levels as much brighter. */
static uint8_t level(uint8_t c, unsigned bright, bool blue)
{
    if (c == 0 || bright == 0) {
        return 0;
    }
    /* In hundredths of a level, in an order that stays within 32 bits. */
    unsigned v = (unsigned)c * c * LEDS_MAX_LEVEL / 127u * bright * cfg_pads / (127u * 255u);
    if (blue) {
        v = v * 115 / 100;
    }
    v = (v + 50) / 100;
    return (uint8_t)(v < 1 ? 1 : v > LEDS_MAX_LEVEL ? LEDS_MAX_LEVEL : v);
}

static unsigned mode_brightness(uint8_t mode, uint8_t phase)
{
    switch (mode) {
    case MODE_PULSE:
        return 255u - phase * 170u / 255u;      /* bright on the beat, then fading */
    case MODE_BLINK:
        return phase < 128 ? 255 : 30;
    case MODE_FAST:
        return (phase & 0x40) == 0 ? 255 : 30;
    default:
        return 255;
    }
}

static bool remote_fresh(uint32_t now)
{
    return route_remote && remote_seen && now - remote_at < REMOTE_TIMEOUT_MS;
}

/* The sampler's colour for this pad, if the script asked for it and the colours are recent. */
static bool overlay_colour(int i, uint32_t now, pad_colour_t *c)
{
    uint8_t v = overlay[i];
    if (v == OVL_NONE || !ext_seen || now - ext_at > EXT_TIMEOUT_MS) {
        return false;
    }
    const uint8_t *rgb = ext_rgb[0][v & 0x0F];
    uint8_t role = v & 0xF0;
    if (role >= OVL_BANK_C && role <= OVL_BANK_G) {
        if (ext_banks) {
            rgb = ext_rgb[1 + ((role - OVL_BANK_C) >> 4)][v & 0x0F];
            role = OVL_FULL;
        } else {
            role = OVL_DIM;
        }
    }
    switch (role) {
    case OVL_FULL:
        *c = (pad_colour_t){MODE_SOLID, rgb[0], rgb[1], rgb[2]};
        return true;
    case OVL_DIM:
        *c = (pad_colour_t){MODE_SOLID, (uint8_t)(rgb[0] * 3 / 10), (uint8_t)(rgb[1] * 3 / 10), (uint8_t)(rgb[2] * 3 / 10)};
        return true;
    case OVL_OFF:
        *c = (pad_colour_t){0};
        return true;
    default:
        return false;
    }
}

static void render_pads(uint32_t now, uint8_t phase)
{
    static uint8_t next[PADS][3];
    unsigned total = 0;
    unsigned budget = power_battery_mv() > 0 && power_battery_percent() < LOW_BATTERY ? LED_BUDGET / 2 : LED_BUDGET;
    bool resting = now - last_input > REST_AFTER_MS;
    for (int i = 0; i < PADS; i++) {
        int x = i % PADS_COLUMNS, y = i / PADS_COLUMNS;
        pad_colour_t c = pads[i];
        if (linked && remote_fresh(now)) {
            c = (pad_colour_t){MODE_SOLID, remote_rgb[i][0], remote_rgb[i][1], remote_rgb[i][2]};
        } else if (linked) {
            overlay_colour(i, now, &c);
        }
        if (linked && route_keys && key_map[i].count == 1 && key_sounding[key_map[i].note[0]]) {
            c = (pad_colour_t){MODE_SOLID, 70, 70, 70};     /* the same note as a held pad */
        }
        unsigned bright = mode_brightness(c.mode, phase);
        if (pad_pressed(x, y)) {
            c = (pad_colour_t){MODE_SOLID, 100, 100, 100};
            bright = 255;
        } else if (!linked) {
            /* Waiting: a slow diagonal wave, so it is clear the firmware runs. */
            int d = (int)((now / 90) % 40) - (x + y);
            c = d >= 0 && d < 4 ? (pad_colour_t){MODE_SOLID, 0, (uint8_t)(60 - d * 14), (uint8_t)(75 - d * 16)}
                                : (pad_colour_t){0};
        }
        if (resting) {
            bright = bright / 2 + 1;
        }
        next[i][0] = level(c.r, bright, false);
        next[i][1] = level(c.g, bright, false);
        next[i][2] = level(c.b, bright, true);
        total += next[i][0] + next[i][1] + next[i][2];
    }
    if (total > budget) {
        for (int i = 0; i < PADS; i++) {
            for (int c = 0; c < 3; c++) {
                unsigned v = next[i][c];
                next[i][c] = (uint8_t)(v ? (v * budget / total ? v * budget / total : 1) : 0);
            }
        }
    }
    if (memcmp(next, led_shown, sizeof(next)) != 0) {
        memcpy(led_shown, next, sizeof(next));
        for (int i = 0; i < PADS; i++) {
            leds_set(i % PADS_COLUMNS, i / PADS_COLUMNS, next[i][0], next[i][1], next[i][2]);
        }
        led_pending = true;
    }
}

static void render_buttons(uint8_t phase)
{
    for (int i = 0; i < LED_BUTTON_COUNT; i++) {
        uint8_t mode = button_modes[i];     /* 0 off, 1 on, 2 blink, 3 fast */
        bool on = mode == 1 || (mode == 2 && phase < 128) || (mode == 3 && (phase & 0x40) == 0);
        if (in_settings) {
            on = i == LED_BACK || i == LED_CONFIG;
        }
        leds_button((button_led_t)i, on);
    }
}

/* ---- Screen ---- */

static void draw_battery(int y)
{
    char s[26];
    snprintf(s, sizeof(s), "Batterie %d%%%s", power_battery_percent(), power_external() ? " (USB)" : "");
    gfx_text(0, y, s, 25, true);
}

/* Voltage, supply and how the voltage moved: the way to see whether a USB port keeps up. */
static void draw_battery_details(int y)
{
    char s[48], trend[16] = "";
    unsigned mv = power_battery_mv() + 5u;
    if (trend_count >= 3) {
        int d = trend_mv[trend_count - 1] - trend_mv[0];
        snprintf(trend, sizeof(trend), " %+dmV", d);
    }
    snprintf(s, sizeof(s), "Bat %d%% %u.%02uV%s%s", power_battery_percent(), mv / 1000, mv % 1000 / 10,
             power_external() ? " USB" : "", trend);
    gfx_text(0, y, s, 25, true);
}

static void sample_battery(uint32_t now)
{
    if (power_battery_mv() == 0 || (trend_count > 0 && now - trend_at < TREND_SAMPLE_MS)) {
        return;
    }
    trend_at = now;
    if (trend_count == TREND_SAMPLES) {
        memmove(trend_mv, trend_mv + 1, sizeof(trend_mv) - sizeof(trend_mv[0]));
        trend_count--;
    }
    trend_mv[trend_count++] = power_battery_mv();
}

static void draw_settings(uint32_t now)
{
    char s[26];
    gfx_rect(0, 0, DISPLAY_WIDTH, 9, true);
    gfx_text(2, 1, "REGLAGES", 20, false);
    gfx_text_right(126, 1, "v" APP_VERSION, 8, false);
    snprintf(s, sizeof(s), "1 Pads      %d%%", cfg_pads);
    gfx_text(0, 11, s, 25, true);
    snprintf(s, sizeof(s), "2 Boutons   %d", cfg_buttons);
    gfx_text(0, 19, s, 25, true);
    snprintf(s, sizeof(s), "3 Ecran     %d%%", cfg_contrast * 100 / 127);
    gfx_text(0, 27, s, 25, true);
    snprintf(s, sizeof(s), "4 Vitesse   x%d", 1 + cfg_accel);
    gfx_text(0, 35, s, 25, true);
    draw_battery_details(46);
    if (update_held) {
        int w = (int)((now - update_held_since) * DISPLAY_WIDTH / UPDATE_HOLD_MS);
        gfx_rect(0, 55, w > DISPLAY_WIDTH ? DISPLAY_WIDTH : w, 9, true);
    } else {
        gfx_text(0, 56, "Appui long 4: mise a jour", 25, true);
    }
}

static void draw_waiting(uint32_t now)
{
    gfx_rect(0, 0, DISPLAY_WIDTH, 11, true);
    gfx_text_centre(2, "OXI ONE > MPC", false);
    if (version_mismatch) {
        gfx_text_centre(20, "Versions differentes", true);
        gfx_text_centre(32, "Installe le script et le", true);
        gfx_text_centre(41, "firmware du meme paquet", true);
    } else if (!midi_usb_connected()) {
        gfx_text_centre(24, "Branche l'USB sur la MPC", true);
    } else {
        static const char *const dots[] = {"", ".", "..", "..."};
        gfx_text(1, 18, "USB ok, attente du script", 25, true);
        gfx_text(57, 25, dots[now / 400 % 4], 3, true);
        gfx_text_centre(36, "MPC: Preferences >", true);
        gfx_text_centre(45, "Enhancements", true);
    }
    draw_battery(56);
}

static void draw_linked(uint32_t now)
{
    char s[12];
    bool remote = remote_fresh(now);
    char (*t)[TEXT_MAX + 1] = remote ? remote_texts : texts;
    const uint8_t *bar = remote ? remote_bars : bars;
    gfx_rect(0, 0, DISPLAY_WIDTH, 9, true);
    gfx_text(2, 1, t[TXT_HEADER], 17, false);
    snprintf(s, sizeof(s), "%d.%d", bpm10 / 10, bpm10 % 10);
    gfx_text_right(126, 1, s, 5, false);
    if (recording == 2 || (recording == 1 && now / 250 % 2)) {
        gfx_dot(93, 2, false);
    } else if (playing) {
        gfx_play(94, 1, false);
    }

    if (toast_on && now - toast_at >= TOAST_MS) {
        toast_on = false;
    }
    bool low = power_battery_mv() > 0 && power_battery_percent() < LOW_BATTERY;
    if (toast_on) {
        gfx_rect(0, 10, DISPLAY_WIDTH, 9, true);
        gfx_text(2, 11, texts[TXT_TOAST], 25, false);
    } else {
        if (low && now / 1000 % 4 == 0) {
            draw_battery(11);
        } else {
            gfx_text(0, 11, t[TXT_INFO], 21, true);
        }
        gfx_text_right(128, 11, t[TXT_TAG], 3, true);
    }

    for (int i = 0; i < ENC_COUNT; i++) {
        const char *name = t[TXT_ENC_NAME + i];
        int x = i % 2 * 66, y = 21 + i / 2 * 22;
        if (!name[0]) {
            gfx_text(x, y, "-", 1, true);
            continue;
        }
        gfx_text(x, y, name, 12, true);
        gfx_text(x, y + 8, t[TXT_ENC_VALUE + i], 12, true);
        gfx_rect(x, y + 18, 61, 1, true);
        gfx_rect(x, y + 17, 1 + bar[i] * 60 / 127, 3, true);
    }
}

static void render_screen(uint32_t now)
{
    bool dim = now - last_input > DIM_AFTER_MS;
    if (dim != dimmed) {
        dimmed = dim;
        apply_config();
    }
    gfx_clear();
    if (in_settings) {
        draw_settings(now);
    } else if (linked) {
        draw_linked(now);
    } else {
        draw_waiting(now);
    }
    gfx_flush();
}

/* ---- */

void app_init(void)
{
    need_all = true;
    last_input = system_millis();
    apply_config();
}

void app_tick(void)
{
    read_midi();
    uint32_t now = system_millis();
    link_tick(now);
    read_controls(now);
    read_encoders(now);
    out_flush();
    sample_battery(now);

    if (now - led_at >= LED_FRAME_MS) {
        led_at = now;
        uint8_t phase = beat_phase(now);
        render_pads(now, phase);
        render_buttons(phase);
    }
    if (led_pending && leds_show()) {
        led_pending = false;
    }
    if (now - screen_at >= SCREEN_FRAME_MS) {
        screen_at = now;
        render_screen(now);
    }
}
