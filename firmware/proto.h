#ifndef PROTO_H
#define PROTO_H
/*
 * Protocol between this firmware and oxiOneMpc.lua, the controller script on
 * the MPC. Keep both files in step and raise PROTO_VERSION on any change that
 * breaks the other side.
 *
 * OXI -> MPC: notes and CCs only, because the MPC hands SysEx to scripts as
 * source text, which breaks on some bytes. Channels are zero-based.
 */
#define PROTO_VERSION       1

#define CH_SCRIPT           15  /* pads for the script: note = y * 16 + x; also the CCs below */
#define CH_DIRECT           14  /* pads mapped straight to the MPC's pads, same note numbers */
#define CH_BUTTONS          13  /* function buttons: note = button_t, velocity 127 press, 64 auto-repeat */
#define CH_REMOTE           12  /* page 3: pads (note = y * 16 + x) and encoders for a plugin (below) */
#define CH_KEYS             0   /* route 3: real notes, for the track; not mapped by the script, so MPC plays them */
/* Channels 1-11 stay free for notes the OXI ONE will generate itself. */

#define CC_ENCODER          16  /* 16-19, relative: 1-63 clockwise, 127-65 anti-clockwise */
#define CC_HELLO            119 /* heartbeat: PROTO_VERSION, plus HELLO_FRESH if everything must be sent again */
#define HELLO_FRESH         64
#define CC_FEATURES         118 /* before each heartbeat: what this firmware can do beyond the version, as bits */
#define FEATURE_KEYS        1   /* CMD_KEYS and route 3 */
#define CC_REMOTE           120 /* on CH_REMOTE: 1 about every second while page 3 is shown, 0 when it is left */

/* MPC -> OXI: F0 7D 4F 58 <command> <data> F7, at most 256 bytes. */
#define SYX_ID0             0x7D    /* the ID for non-commercial use */
#define SYX_ID1             0x4F
#define SYX_ID2             0x58
#define SYX_HEAD            5       /* F0, the ID, the command */

#define CMD_ALIVE           0x01    /* answer to the heartbeat: <version> */
#define CMD_CONFIG          0x02    /* <pad level %> <button LEDs 0-7> <contrast 0-127> <encoder acceleration 0-3> */
#define CMD_PADS            0x03    /* n x <note> <mode> <r> <g> <b> */
#define CMD_BUTTONS         0x04    /* n x <button_led_t> <mode> */
#define CMD_TEXT            0x05    /* <field> <ASCII...> */
#define CMD_BAR             0x06    /* <encoder> <0-127>, 0-127 = bar; an empty name hides it */
#define CMD_TRANSPORT       0x07    /* <playing> <record: 0 off, 1 primed, 2 on> <BPM x 10, 14 bits, high first> */
#define CMD_PAD_ROUTE       0x08    /* <0 script, 1 direct, 2 remote, 3 keys> <velocity for direct and keys> */
#define CMD_BYE             0x09    /* the script is being unloaded */
#define CMD_OVERLAY         0x0A    /* <first note> n x <value>: which pads show the sampler's colours (below) */

/*
 * From another program on the MPC, not from the script: the 16 pad colours of the MPCtakt sampler
 * (github.com/transistor2441/MPCtakt), sent about every 2 s while its option "OXI Colors" is on.
 * Format 1: <1> 16 x <r> <g> <b>, the pads' colours. Format 2 (MPCtakt 0.52): <2> 64 x <r> <g> <b>: banks A, C, E
 * and G, each drawn by MPCtakt after what it does on the page it shows. It does not count as the script's heartbeat. The script says with CMD_OVERLAY
 * which pads show them; they are shown only while they keep coming (EXT_TIMEOUT_MS in app.c).
 * Both are additions: an older script or an older MPCtakt simply never sends them.
 */
#define CMD_EXT_COLOURS     0x0B
#define EXT_COLOURS_FORMAT  1
#define EXT_COLOURS_BANKS   2       /* the format with 4 banks */

/*
 * Page 3 (route 2, "remote"): the pads and the encoders go to CH_REMOTE, the buttons stay on CH_BUTTONS, and the
 * pads, texts and bars come from a plugin that listens to this port itself (MPCbeatGen 0.3, its option "OXI Control"),
 * not from the script. Like CMD_EXT_COLOURS they keep no link alive. Without them for REMOTE_TIMEOUT_MS, the page shows
 * the script's own pads and texts (which say the plugin is missing).
 */
#define CMD_REMOTE_PADS     0x0C    /* <first note> n x <r> <g> <b> */
#define CMD_REMOTE_TEXT     0x0D    /* <field> <ASCII...>, as CMD_TEXT (a toast is shown at once) */
#define CMD_REMOTE_BAR      0x0E    /* <encoder> <0-127> */

/* CMD_OVERLAY values: the script's own colour, or one of the sampler's 16 pads (low 4 bits). */
#define OVL_NONE            0x00
#define OVL_FULL            0x10    /* the pad's colour */
#define OVL_DIM             0x20    /* the pad's colour, dimmed */
#define OVL_OFF             0x30    /* dark */
#define OVL_BANK_C          0x40    /* bank C's colour (format 2), else the pad's colour dimmed */
#define OVL_BANK_E          0x50
#define OVL_BANK_G          0x60

/*
 * Route 3, "keys": the OXI ONE is a keyboard. The script says which notes each pad plays (none to KEY_NOTES: a chord),
 * and the pads send them on CH_KEYS. A held pad lets go of the notes it started, whatever the map says by then.
 */
#define CMD_KEYS            0x0F    /* n x <pad> <count> <count notes> */
#define KEY_NOTES           6

enum { MODE_SOLID, MODE_PULSE, MODE_BLINK, MODE_FAST, MODE_COUNT };

enum {
    TXT_HEADER,         /* 16 characters */
    TXT_INFO,           /* 21 */
    TXT_TAG,            /* 3 */
    TXT_TOAST,          /* 25, shown for a moment instead of the info line */
    TXT_ENC_NAME,       /* 4 fields, 12 */
    TXT_ENC_VALUE = TXT_ENC_NAME + 4,   /* 4 fields, 12 */
    TXT_COUNT = TXT_ENC_VALUE + 4,
};
#define TEXT_MAX            25

#endif
