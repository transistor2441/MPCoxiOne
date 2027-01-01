# MPCoxiOne: user manual

**English** · [Français](MANUAL.fr.md) · [Back to the README](../README.md)

Firmware 1.5, script 1.14. MPCoxiOne is **in development**: controls can still change. Tested on an MPC Live III only.
Rows are counted from the top: row 1 is the highest, row 8 the lowest.

## Easy to confuse

| These | Difference |
|---|---|
| **Rec** / **Shift + Rec** | Overdub adds to what is there / a normal recording. |
| **Row 7** / **Mute held + row 7** | Mutes at once / prepares several mutes, applied when you release Mute. |
| **Row 8** / **Shift + row 8** / **Mute held + row 8** | Stops the track's clips / arms the track / solo. |
| **Shift + Paste** | Erases the clip. It pastes nothing. |
| **Stop** / **Shift + Stop** | Stops the transport / stops the clips. |

## Every button

| Button | Press | With Shift |
|---|---|---|
| **1** | Clips page | |
| **2** | Steps page; again: reads the grid again | shows the script's state |
| **3** | page of [MPCbeatGen](https://github.com/transistor2441/MPCbeatGen); again: Clips page | |
| **4** | nothing yet ("Effets: plus tard", effects later) | |
| **Keyboard** (Preview) | Pads page; again: Clips page | keyboard settings: scale, chords… |
| **Arranger** | Launch view / Clips view | |
| **Play** | play / stop | tap tempo |
| **Stop** | stop; when stopped, back to the start | stop all clips |
| **Rec** | overdub; again: ends the recording | record |
| **Undo** | undo | redo |
| **Copy** | hold + clip or scene: copy. Alone: forget the copy | hold + clip: duplicate |
| **Paste** | hold + clip or scene: paste | hold + clip: erase |
| **Mute** | hold + rows 7 and 8: grouped mutes, solo. On the Pads page: the MPC's Pad Mute screen | |
| **Save** | the MPC's Save screen | |
| **Load** | the MPC's browser | |
| **Back** | Matrix screen / Main screen | OXI settings |
| **Mod** | encoders: Q-Links / mixer of the track | |
| **Encoders 1 to 4** (press) | Q-Link bank 1 to 4 | |
| **Arrows** | move the window; hold to repeat | by a page |

The other buttons do nothing on the Clips, Pads and Steps pages. On page 3, MPCbeatGen uses RANDOM, UNDO, INIT and the
arrows: see [its README](https://github.com/transistor2441/MPCbeatGen#control-from-an-oxi-one).

## Clips page (button 1)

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

## Pads page (Keyboard)

The track's 128 pads: banks A to D at the bottom, E to H at the top. Shift = velocity 127. Mute opens the MPC's Pad Mute
screen. Arrows 16 and 64 change track.

### The OXI's keyboard (firmware 1.5, script 1.14)

On a Plugin, Keygroup, MIDI or CV track, the OXI plays its own notes, without Pad Perform. Root notes have the track's
colour; a held pad lights the other pads that play the same note. Arrows 48 and 32: octave.

**Shift + Keyboard** opens the settings on the 4 encoders, again: the second screen, again: close. You can keep playing
while you change them.

| Screen | Encoder 1 | 2 | 3 | 4 |
|---|---|---|---|---|
| 1 | **Type** | **Tonique** (root) | **Gamme** (scale, 20) | **Octave** (-2 to 6) |
| 2 | **Disposition** (layout) | **Accord** (chord) | **Voicing** | **Velocite** (velocity) |

- **Type.** *Notes*: the scale only. *Chromatic*: every note, those outside the scale dimmed. *Chords*: the scale's chords.
  *Chrom Chords*: the same chord everywhere. *Progressions*: one progression per row (bottom to top 1-5-6-4, 1-6-4-5,
  6-4-1-5, 2-5-1-6, 1-4-5-4, 1-7-6-7, 1-3-4-5, 4-5-3-6), in groups of 4 pads: plain, with sevenths, inverted, an octave up.
  *MPC*: the MPC's pads, which follow Pad Perform.
- **Disposition.** *Quartes* (fourths), *Octaves* (one per row), *Pads 4x4* (the MPC's banks), *Piano*.
- Root and scale are shared by all tracks; the rest is kept for each track. A script cannot save anything: these choices go
  back to the start-up ones when the MPC restarts. The start-up ones are at the top of the script.
- **MPCtakt rule.** On a Plugin track whose name contains "MPCtakt": Chromatic, C, Pads 4x4, first note C-2. The script
  cannot see the plugin, only the track's name.
- The track must receive the OXI's MIDI (MIDI input "All Ports"). A Drum track keeps the MPC's pads.
- The Steps page still goes through the MPC's pads, and so through Pad Perform.
- With a firmware before 1.5, Shift + Keyboard opens the MPC's Pad Perform window.

**MPCtakt colours** (firmware 1.3, script 1.11, MPCtakt 0.52). The [MPCtakt](https://github.com/transistor2441/MPCtakt)
sampler sends its own colours to the OXI when its **OXI Colors** option (MIDI page) is on. On a track whose name contains
"MPCtakt", the Pads page shows them. Bank A: the sounds, darker when muted. Banks C, E and G: the actions of the page
open in MPCtakt (GEN: Keep, new sound, similar sound; MUTE: mute in red, solo in yellow, held mute; KITS: slots 1 to 48,
the current one in white, empty ones dark; SIMILAR: the pad, next, previous; elsewhere: select, copy, paste). Banks B, D,
F and H are dark. Elsewhere, on the Pad Mute screen, or 5 seconds after MPCtakt last sent something (option off, plugin
removed), the page goes back to the MPC's colours. Turn the option on in one MPCtakt instance only. The settings
`taktColours` and `taktName` are at the top of the script.

## Steps page (button 2)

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

## Encoders

Turning them sets the Q-Links. Pressing encoder 1 to 4 chooses the Q-Link bank. Mod switches to the track's mixer
(volume, pan, send 1, send 2). Shift = fine adjustment.

## Everywhere

Play, Stop (twice: back to the start), Rec = overdub, Shift + Rec = record, Shift + Play = tap tempo, Shift + Stop = stop
all clips, Undo, Shift + Undo = redo, Save, Load = browser, Back = Matrix or Main screen, Shift + Back = OXI settings.

## OXI settings (Shift + Back)

The names on the screen are in French. Back leaves this page. Changes last until the OXI is turned off; to keep them, set
them in the script.

| Encoder | On the screen | What it sets |
|---|---|---|
| 1 | Pads | Pad brightness, 5 to 100 %. Lower saves the battery. |
| 2 | Boutons | Button brightness, 0 to 7. |
| 3 | Ecran | Screen brightness. |
| 4 | Vitesse | Encoder acceleration, x1 to x4. |
| 4, held 2 s | mise a jour | Restarts the OXI in **firmware update** mode. |

The bottom line shows the battery: charge, voltage, "USB" if a supply is recognised, and the change over 10 minutes.

## Script settings

At the top of `oxiOneMpc.lua`. Restart the MPC after a change.

| Setting | Default | What it does |
|---|---|---|
| `padLevel` | 45 | Pad brightness, 5 to 100. |
| `buttonLevel` | 1 | Button brightness, 0 to 7. |
| `contrast` | 127 | Screen brightness, 0 to 127. |
| `acceleration` | 2 | Encoders: 0 none, 3 strong. |
| `launchView` | true | Start in the Launch view; false: Clips view. |
| `followScreen` | true | The OXI's window and the MPC's Matrix view move together. |
| `selectOnLaunch` | false | true: launching a clip also selects its track. |
| `padVelocity` | 100 | Velocity on the Pads page. |
| `showWindow` | false | Shows an "OXI" frame on the MPC. Leave it off: MPC 3.11.0 can crash when the script is reloaded. |
| `quietLevel`, `readLevel` | 0.003, 0.01 | Strength of the hits that read the Steps page. |
| `qlinkColumns` | true | Same groups of 4 Q-Links as the MPC; false: by rows. |
| `keysType`, `keysRoot`, `keysScale`, `keysOctave`, `keysLayout` | Notes, C, Major, 1, Quartes | Keyboard at start-up. |
| `taktColours`, `taktName` | true, "MPCtakt" | MPCtakt's colours on the Pads page, on tracks whose name contains this text. |
