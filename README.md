# MPCoxiOne

**English** · [Français](README.fr.md)

Turns the **OXI ONE MK1** into a control surface for a **standalone MPC** (MPC OS 3.11): clips, scenes, mutes,
transport, Q-Links, mixer and the 128 pads, with the MPC's colours and names on the OXI.

![Pages shown by the OXI ONE, drawn by the simulation](docs/apercu.png)

> **Tested on an MPC Live III** (MPC OS 3.11.0) only: clips, arrangement, scenes, mutes, pads, recording and step grid.
> Other MPCs have not been tried: reports are welcome in the
> [issues](https://github.com/transistor2441/MPCoxiOne/issues). A personal project, not affiliated with OXI Instruments
> or Akai Professional.

> **This replaces the OXI's own firmware**, and therefore its generative modes, for as long as it is installed. You can
> [go back to the official firmware](#going-back-to-the-official-firmware) at any time.

The project has two halves, to be installed together:

- a **firmware** for the OXI, built on the [OXI Instruments SDK](https://github.com/transistor2441/OXI-ONE-MK1-SDK);
- a Lua **controller script** for the MPC, which decides what each pad and button does.

| Folder | Contents |
|---|---|
| `install` | the firmware ready to send, and OXI's upload tool |
| `mpc` | the folder to copy to the MPC |
| `firmware` | the firmware's code; the protocol is described in `proto.h` |
| `tests` | the firmware and the script connected to a fake MPC |

The texts on the OXI's screen are in French.

## Install

Download the project: **Code > Download ZIP**, or `git clone`.

### Before you start

Back up your OXI projects with the OXI app and keep the official firmware file at hand. This firmware never writes to
the project memory, but a copy is safer.

### 1. The firmware, on the OXI

Turn the OXI off, hold **Mute**, turn it on and connect it to the computer. **No drive appears**: the OXI becomes a MIDI
port named "OXI ONE FW Update". Close the OXI app and your music software.

From the project's folder, on macOS or Linux:

```sh
cd install
python3 -m venv ~/oxi-venv
~/oxi-venv/bin/pip install python-rtmidi
~/oxi-venv/bin/python oxi_one_upload.py ports
~/oxi-venv/bin/python oxi_one_upload.py upload oxi_one_mpc.syx
```

The `ports` command must list "OXI ONE FW Update" before you upload. The OXI then restarts by itself and waits for the
MPC. Send the `.syx` with this tool only: an ordinary SysEx program does not wait for the acknowledgements.

- **Port missing:** really turn the OXI off (it has a battery), hold Mute before and during power-on, and try another
  cable: some only charge.
- **`pip install` fails on a Mac:** with Python 3.13 or later, you need `xcode-select --install`.

### 2. The script, on the MPC

1. Open the MPC's internal drive from the computer: over the network with **Network SMB File Share** (Preferences >
   Enhancements), or over USB in controller mode.
2. Copy the whole `mpc/OXI ONE MPC` folder into `MPC Documents/Devices/`. Create `Devices` if it does not exist.
3. Eject the drive. In **Preferences > Enhancements**, turn on **Unverified Controller Scripts**. If it was already on,
   restart the MPC.

### 3. Connect

Connect the OXI's USB-C to a USB-A port of the MPC. After a second or two, the MPC shows "OXI ONE" and the clips light
up on the OXI.

### Going back to the official firmware

Hold **Mute** at power-on and install the official firmware in the same way. Mute at power-on always works, even if a
firmware is faulty.

## Controls

### Clips page (button 1)

At start-up, the **Launch** view shows the arrangement at the top, the scenes on the right and 15 tracks × 5 clips.
**Arranger** switches to the **Clips** view (16 tracks × 6 clips) and back; from the Pads page, it returns to the Launch
view.

| Gesture | Effect |
|---|---|
| White pad, row 1 (Launch view) | give the track back to the arrangement; last pad: all tracks |
| Pad, column 16 (Launch view) | launch the scene; row 7: unmute all; row 8: stop all (with Shift: disarm the other tracks) |
| Pad, other rows above the mutes | launch the clip |
| Pad, row 7 | mute the track (dark = muted) |
| Pad, row 8 | stop the track's clips |
| Shift + clip | select; on an empty slot, create a clip |
| Shift + row 7 / row 8 | select / arm the track |
| Hold Mute + row 7 | prepare several mutes, applied together on release |
| Hold Mute + row 8 | solo |
| Hold Rec + clip | overdub into this clip (with Shift: record). Arms only this track; several clips in the same hold add up |
| Copy + clip, then Paste + clip | copy, paste. Copy alone: forget the copy |
| Shift + Copy + clip | duplicate into the next free slot below |
| Shift + Paste + clip | erase (Undo to get it back) |
| Arrows 16 32 48 64 | move the window; with Shift, by a page. The MPC's Matrix view follows, and the other way round |
| Shift + scene | capture the playing clips into a new scene |

### Pads page (Keyboard)

The track's 128 pads: banks A to D at the bottom, E to H at the top. Shift = velocity 127. Mute opens the MPC's Pad Mute
screen. Arrows 16 and 64 change track.

**MPCtakt colours** (firmware 1.3, script 1.11, MPCtakt 0.52). The [MPCtakt](https://github.com/transistor2441/MPCtakt)
sampler sends its own colours to the OXI when its **OXI Colors** option (MIDI page) is on. On a track whose name contains
"MPCtakt", the Pads page shows them. Bank A: the sounds, darker when muted. Banks C, E and G: the actions of the page
open in MPCtakt (GEN: Keep, new sound, similar sound; MUTE: mute in red, solo in yellow, held mute; KITS: slots 1 to 48,
the current one in white, empty ones dark; SIMILAR: the pad, next, previous; elsewhere: select, copy, paste). Banks B, D,
F and H are dark. Elsewhere, on the Pad Mute screen, or 5 seconds after MPCtakt last sent something (option off, plugin
removed), the page goes back to the MPC's colours. Turn the option on in one MPCtakt instance only. The settings
`taktColours` and `taktName` are at the top of the script.

### Steps page (button 2)

The grid of the selected clip: 8 of the MPC's pads (lowest at the bottom) × 16 steps, one bar at a time. Existing notes
appear in the pad's colour. The bluish row is the pad selected on the MPC.

| Gesture | Effect |
|---|---|
| Pad | add or remove the note |
| Shift + pad | hear and select this pad on the MPC |
| Arrows 16 / 64 (left, right) | previous, next bar. Left on bar 1: resynchronise |
| Arrows 48 / 32 (down, up) | 8 pads lower, higher; with Shift, 16 |
| Shift + left | the grid follows the playing bar (as at start-up) |
| Shift + right, or left / right during playback | stay on one bar |
| Button 2 | read the grid again |
| Shift + button 2 | show the script's state, useful when you report a problem |

On an empty slot, the first note creates the clip.

A script cannot read a clip's notes directly. It therefore selects each pad with an almost silent hit, then reads the
lights of the MPC's 16 step buttons. What has been read stays in memory: changing bars no longer hits any pad. At the
first reading, "Lecture muette: oui" (silent reading: yes) means that the MPC accepts a hit with no sound at all; the
script then reads changes made on the MPC by itself. With "non" (no), it reads nothing by itself during playback, and a
new page can briefly cut a sound.

- On the MPC's Mute, Matrix, Step Sequencer and Next Sequence screens, a pad hit would do something else: the OXI reads
  nothing there, and switches to Main when you write on another pad. The other screens are fine.
- The OXI puts the MPC's 16 step buttons in **Lock** mode (Shift + Next on the MPC), which the reading needs. To go back
  to Follow mode on the MPC afterwards: Shift + Prev.
- During recording, the grid is not read again and only the selected pad can be edited.
- Turn off **Full Level** on the MPC, or the reading hits could be heard.
- The steps are sixteenth notes in 4/4.
- The MPC does not give the clip's length. The OXI learns it while the clip plays, after one full pass at the latest
  ("1/4" replaces "1/?" on the screen). When stopped, a bar identical to the previous one on the 8 pads is taken for the
  end; press the arrow again within 3 seconds to go on.
- If you lengthen a clip on the MPC, the new length is learned by playing it. When stopped, press the right arrow twice.
- `readLevel` and `quietLevel`, at the top of `oxiOneMpc.lua`, set the strength of the reading hits.

### Encoders

Turning them sets the Q-Links. Pressing encoder 1 to 4 chooses the Q-Link bank. Mod switches to the track's mixer
(volume, pan, send 1, send 2). Shift = fine adjustment.

### Everywhere

Play, Stop (twice: back to the start), Rec = overdub, Shift + Rec = record, Shift + Play = tap tempo, Shift + Stop = stop
all clips, Undo, Shift + Undo = redo, Save, Load = browser, Back = Matrix or Main screen, Shift + Back = OXI settings.

## If it does not work

- **The OXI stays on "attente du script" (waiting for the script):** check the Unverified Controller Scripts option and
  that both files are in the same folder. Then look at the exact name of the OXI's port in the MPC's MIDI settings: it
  must appear on the `input=` and `output=` lines of `oxiOneMpc.ini`.
- **The pads play several tracks at once:** those tracks are armed. **Shift + last pad of row 8** (Launch view) disarms
  every track except the selected one.
- **"Versions differentes" (different versions):** install the firmware and the script from the same version of the
  project.
- **Blinking tempo:** it follows the BPM. To lock it exactly to the beats, send MIDI clock to the OXI's port in the MPC's
  sync settings.
- **The OXI's battery drains while connected to the MPC:** the OXI can ask for more than 500 mA, more than an ordinary
  USB port gives. **Shift + Back** shows the voltage, "USB" if a power supply is recognised, and the change over 10
  minutes. If it drops, lower the pad brightness (encoder 1) or put a **powered** USB hub between the MPC and the OXI.
  Without "USB" on the screen, change cable or port.
- **"Oops! Your MPC recovered from an internal error":** MPC 3.11.0 can crash when you turn Unverified Controller Scripts
  off and on again. Since script 1.2 this works, but restarting the MPC is still the safest. After a crash, the MPC turns
  off every Enhancements option: turn scripts back on and, if you use it, network sharing.

## Customise

The first settings in `oxiOneMpc.lua` can be changed without touching the firmware: brightness, acceleration, start-up
view, velocity. Restart the MPC afterwards to reload the script.

## Build and test

You need CMake, `arm-none-eabi-gcc` and the SDK with its submodules:

```sh
git clone --recursive https://github.com/transistor2441/OXI-ONE-MK1-SDK
cmake -S firmware -B build -DOXI_SDK=$PWD/OXI-ONE-MK1-SDK
cmake --build build
tests/run.sh $PWD/OXI-ONE-MK1-SDK      # gcc, pkg-config and liblua5.4-dev
```

## What comes next

- [x] Step 1: clips, arrangement, scenes, mutes, transport, Q-Links, mixer, pads
- [ ] Step 2: step sequencer and effects on the pads
- [ ] Step 3: a generative engine that runs while controlling the MPC. First piece (firmware 1.4, script 1.12): button
  **3** opens the page of [MPCbeatGen](https://github.com/transistor2441/MPCbeatGen) 0.3 (OXI Control option), which
  draws it and listens to it itself through the OXI's port (pads and encoders on channel 13, CC 120 = page shown).

## Credits

`install/oxi_one_upload.py` comes from the OXI Instruments SDK (MIT licence, `install/LICENCE-SDK-OXI.txt`), on which the
firmware is built. The screen font is the X11 5x7 font, in the public domain.

## Thanks

The Steps page builds on what [drj-io/MPC-Control](https://github.com/drj-io/MPC-Control) and
[sd88me/MPC-ForceLink](https://github.com/sd88me/MPC-ForceLink), an Akai Force that drives an MPC Live III, measured and
shared.

## Licence

MPCoxiOne's code is under the MIT licence, see [LICENSE](LICENSE). The compiled firmware (`install/oxi_one_mpc.bin` and
`.syx`) also contains the OXI Instruments SDK, TinyUSB, STMicroelectronics drivers, CMSIS and newlib, which keep their own
licences: `install/LICENCE-SDK-OXI.txt` and `install/LICENCES-TIERCES.txt`.
