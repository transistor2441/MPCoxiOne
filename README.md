# MPCoxiOne

**English** · [Français](README.fr.md)

![MPCoxiOne tile](docs/tile.png)

Turns the **OXI ONE MK1** into a control surface for a **standalone MPC** (MPC OS 3.11): clips, scenes, mutes,
transport, Q-Links, mixer and the 128 pads, with the MPC's colours and names on the OXI.

![Pages shown by the OXI ONE, drawn by the simulation](docs/apercu.png)

> **In development.** Tested on an **MPC Live III** (MPC OS 3.11.0) only: clips, arrangement, scenes, mutes, pads, recording and step grid.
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

- **Button 1, Clips:** launch clips and scenes, mute, solo, arm, copy, record.
- **Keyboard, Pads:** the track's 128 pads.
- **Button 2, Steps:** the grid of the selected clip.
- **Button 3:** the page of [MPCbeatGen](https://github.com/transistor2441/MPCbeatGen).
- **Encoders:** Q-Links, or volume, pan and sends of the track after **Mod**.

**Every button, gesture and setting is in the [user manual](docs/MANUAL.md).**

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
