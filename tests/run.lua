local dir = arg_dir or "tests/";
local M = dofile(dir .. "fake_mpc.lua");
local model = M.model;
local realPrint, scriptErrors = print, {};
print = function(...) local s = table.concat({ ... }, " "); if not s:find("revision") then scriptErrors[#scriptErrors + 1] = s; end end;

local B = { LEFT = 2, KEYBOARD = 4, SEQ3 = 5, UP = 6, ARRANGER = 8, SEQ2 = 9, DOWN = 10, SAVE = 11, BACK = 12, SEQ1 = 13, RIGHT = 14, LOAD = 15,
    ENC1 = 16, SHIFT = 17, MOD = 18, COPY = 19, ENC2 = 20, STOP = 21, PASTE = 23, PLAY = 25, UNDO = 27, ENC4 = 28, REC = 29, MUTE = 32 };
local LED = { SHIFT = 8, STOP = 9, SEQ1 = 10, REC = 11, PLAY = 12, KEYBOARD = 4, MUTE = 19, ARRANGER = 2, MOD = 37 };

local attached = false;
local queue = {};
local oxiOut = {};
function from_oxi(...) oxiOut[#oxiOut + 1] = { ... }; if attached then queue[#queue + 1] = { ... }; end end
local function sentSince(n, status, a, b)   -- was this message sent after oxiOut[n]?
    for i = n + 1, #oxiOut do local m = oxiOut[i]; if m[1] == status and m[2] == a and (b == nil or m[3] == b) then return true; end end
    return false;
end
local function run(ms)
    for _ = 1, ms do
        hw.tick();
        local q = queue; queue = {};
        for _, m in ipairs(q) do M.receive(table.unpack(m)); end
        if M.now then M.tick(); end
    end
end
local function plug() hw.usb(true); attached = true; oxiOneMpc.OnLoad(); M.sync(); end
local function unplug() hw.usb(false); attached = false; oxiOneMpc.OnUnload(); end
local function pad(x, y) hw.pad(x, y, true); run(20); hw.pad(x, y, false); run(80); end
local function down(b) hw.button(b, true); run(60); end
local function up(b) hw.button(b, false); run(60); end
local function click(b) down(b); up(b); end
local function led(x, y) return { hw.led(x, y) }; end
local function dark(x, y) local c = led(x, y); return c[1] + c[2] + c[3] == 0; end
local function sum(x, y) local c = led(x, y); return c[1] + c[2] + c[3]; end
local function last() local c = M.calls[#M.calls]; return c and table.concat({ table.unpack(c) }, " ") or ""; end
local function count(name) local n = 0; for _, c in ipairs(M.calls) do if c[1] == name then n = n + 1; end end; return n; end
local function clip(c, r) return model.clips[c .. "," .. r]; end

-- Screen text, by matching the font against the frame
local glyphs = {};
do
    local i = 32;
    for line in io.lines(dir .. "../firmware/font.h") do
        local a, b, c, d, e = line:match("{(0x%x+), (0x%x+), (0x%x+), (0x%x+), (0x%x+)}");
        if a then glyphs[string.char(tonumber(a), tonumber(b), tonumber(c), tonumber(d), tonumber(e))] = string.char(i); i = i + 1; end
    end
end
local function text(y, x, n, inverted)
    local s, o = hw.oled(), {};
    for k = 0, n - 1 do
        local g = {};
        for col = 0, 4 do
            local v = 0;
            for bit = 0, 6 do
                local px, py = x + k * 5 + col, y + bit;
                local lit = px < 128 and (s:byte((py // 8) * 128 + px + 1) >> (py % 8)) & 1 or 0;
                if inverted then lit = 1 - lit; end
                v = v | lit << bit;
            end
            g[#g + 1] = string.char(v);
        end
        o[#o + 1] = glyphs[table.concat(g)] or "~";
    end
    return (table.concat(o):gsub("%s+$", ""));
end
local function header() return text(1, 2, 16, true); end
local function info() return text(11, 0, 21); end
local function toastText() return text(11, 2, 25, true); end

local shots = {};
local function shot(name)
    local pads, buttons = {}, {};
    for y = 0, 7 do for x = 0, 15 do local c = led(x, y); pads[#pads + 1] = string.format("%d,%d,%d", c[1], c[2], c[3]); end end
    for i = 0, 54 do if hw.bled(i) then buttons[#buttons + 1] = i; end end
    local hex = hw.oled():gsub(".", function(c) return string.format("%02x", c:byte()); end);
    shots[#shots + 1] = string.format('"%s":{"pads":[%s],"buttons":[%s],"oled":"%s"}', name, "[" .. table.concat(pads, "],[") .. "]", table.concat(buttons, ","), hex);
end

local passed, failed = 0, 0;
local function check(what, ok, extra)
    if ok then passed = passed + 1; else failed = failed + 1; realPrint("FAIL " .. what .. (extra and "  -> " .. tostring(extra) or "")); end
end
local function eq(what, got, want) check(what, got == want, tostring(got) .. " instead of " .. tostring(want)); end

-- Before the MPC -------------------------------------------------------------------------------
run(500);
eq("waiting screen", text(24, 4, 24), "Branche l'USB sur la MPC");
local moving = false; for x = 0, 15 do for y = 0, 7 do moving = moving or not dark(x, y); end end
check("waiting animation", moving);
hw.usb(true); run(700);
eq("USB but no script", text(18, 1, 25), "USB ok, attente du script"); shot("waiting");
hw.usb(false); run(50);

-- MPC start: the project is not there yet when the script loads
M.load(dir .. "../mpc/OXI ONE MPC/oxiOneMpc.lua");
plug(); run(1600);
eq("starts with arrangement and scenes", header(), "P1-15 A L1-5"); check("Arranger lit", hw.bled(LED.ARRANGER));
click(B.ARRANGER); run(1500); eq("Arranger: the whole grid for clips", header(), "P1-16 L1-6");
local names = { "Kick", "Snare", "Hats", "Perc", "Basse \u{E9}l\u{E9}c", "Pad", "Lead", "Vox", "FX", "Strings", "Arp", "Sub", "Choir", "Rhodes", "Bell", "Noise", "Extra 1", "Extra 2" };
local colours = { 0xFF3020, 0xFF8000, 0xFFD000, 0x80FF00, 0x00FF40, 0x00FFC0, 0x00B0FF, 0x3050FF, 0x8030FF, 0xE030FF, 0xFF30A0, 0xFF3020, 0xFF8000, 0xFFD000, 0x00FF40, 0x00B0FF };
for i, n in ipairs(names) do M.addTrack(n, i <= 4 and "Drum" or "Plugin", colours[(i - 1) % 16 + 1]); end
for c = 0, 17 do for r = 1, 8 do if (c * 7 + r * 3) % 5 < 3 then M.setClip(c, r, { state = 2, colour = 0xFF000000 | colours[c % 16 + 1], name = "Clip " .. r }); end end end
run(200);
check("clip pads light once the project is loaded", not dark(0, 1), sum(0, 1));
eq("current track shown", info(), "Kick");
eq("Q-Link bank shown", text(11, 118, 2), "Q1");
eq("Q-Link name", text(21, 0, 12), "Param 12");
eq("Q-Link 2 is the one below it", text(21, 66, 12), "Param 8");
check("STOP lit when stopped", hw.bled(LED.STOP) and not hw.bled(LED.PLAY));

-- Clips
model.clips["0,1"] = { state = 2, colour = 0xFFFF3020, name = "Boum" }; M.sync(); run(50);
pad(0, 0); eq("launch reaches the clip", clip(0, 1).state, 3);
eq("toast with the names", toastText(), "Boum / Kick"); eq("launching does not change the track", model.cur, 0);
M.launchPoint(); run(60); eq("clip plays", clip(0, 1).state, 4);
local hi, lo = 0, 999; for _ = 1, 60 do run(10); hi = math.max(hi, sum(0, 0)); lo = math.min(lo, sum(0, 0)); end
check("a playing clip pulses", hi > lo * 1.8 and lo > 0, hi .. "/" .. lo);
run(1500); eq("toast goes away", info(), "Kick");
click(B.PLAY); check("play", model.playing and hw.bled(LED.PLAY)); shot("clips");
model.bpm = 98.5; M.sync(); run(80); eq("tempo", text(1, 106, 4, true), "98.5");

-- Track rows
pad(3, 6); check("mute", model.tracks[4].Mute); local m = sum(3, 6); pad(3, 6); check("unmute", not model.tracks[4].Mute); check("muted is darker", sum(3, 6) > m * 2, sum(3, 6) .. "/" .. m);
down(B.MUTE); pad(1, 6); pad(2, 6); check("prepared mutes wait", not model.tracks[2].Mute); shot("mutes");
pad(5, 7); check("solo", model.tracks[6].Solo); up(B.MUTE);
check("prepared mutes land together", model.tracks[2].Mute and model.tracks[3].Mute); model.tracks[6].Solo = false;
down(B.MUTE); pad(1, 6); pad(1, 6); up(B.MUTE); check("a mute prepared twice is cancelled", model.tracks[2].Mute);
down(B.SHIFT); pad(4, 6); eq("select track", model.cur, 4); pad(4, 7); check("arm", model.tracks[5].RecArm); run(1500); shot("shift"); up(B.SHIFT);
eq("accents removed", info(), "Basse elec"); model.tracks[5].RecArm = false;
pad(0, 7); eq("stop the track's clips", clip(0, 1).state, 5); M.launchPoint();

-- Edit clips
model.clips["5,3"] = nil; M.sync();
down(B.SHIFT); pad(5, 2); check("Shift + empty slot makes a clip", clip(5, 3)); up(B.SHIFT); eq("and selects it", model.selected, "5,3");
model.clips["0,5"] = nil; M.sync();
down(B.COPY); pad(0, 0); up(B.COPY); down(B.PASTE); pad(0, 4); up(B.PASTE); eq("copy and paste", clip(0, 5) and clip(0, 5).name, "Boum");
local n = count("CopyClip"); down(B.PASTE); pad(6, 4); up(B.PASTE); eq("no paste onto another track type", count("CopyClip"), n);
down(B.SHIFT); down(B.PASTE); up(B.SHIFT); pad(0, 4); up(B.PASTE); check("delete", not clip(0, 5));
for r = 2, 4 do model.clips["0," .. r] = { state = 2, colour = 0xFF00FF00, name = "x" }; end; M.sync();
down(B.SHIFT); down(B.COPY); pad(0, 0); up(B.COPY); up(B.SHIFT); eq("duplicate to the next free slot", last(), "CopyClip 0 1 0 5");
click(B.COPY); run(60); check("Copy alone forgets the copy", not hw.bled(28)); eq("and says so", toastText(), "Copie annulee");
click(B.UNDO); eq("undo", last(), "Undo"); down(B.SHIFT); click(B.UNDO); up(B.SHIFT); eq("redo", last(), "Redo");

-- Record
down(B.REC); pad(2, 1); up(B.REC); check("Rec + clip overdubs", model.dub > 0 and model.tracks[3].RecArm and model.cur == 2); check("Rec lit", hw.bled(LED.REC));
click(B.REC); check("Rec again stops recording", model.dub == 0 and model.rec == 0);
-- A track left armed would answer to every pad
local function armed() local s = {}; for i, t in ipairs(model.tracks) do if t.RecArm then s[#s + 1] = i - 1; end end; return table.concat(s, ","); end
model.tracks[8].RecArm = true; M.sync(); down(B.REC); pad(4, 1); up(B.REC); eq("Rec + clip arms that track only", armed(), "4"); click(B.REC); eq("still armed while selected", armed(), "4");
model.cur = 1; M.sync(); run(60); eq("disarmed when leaving the track", armed(), "");
down(B.REC); pad(5, 1); pad(6, 1); up(B.REC); eq("several clips in one go", armed(), "5,6"); model.cur = 2; M.sync(); run(60); eq("kept while recording", armed(), "5,6"); click(B.REC); run(60); eq("disarmed when recording stops", armed(), "");
down(B.SHIFT); pad(3, 7); pad(4, 7); up(B.SHIFT); model.cur = 3; M.sync(); run(100); eq("tracks armed by hand are left alone", armed(), "3,4");
click(B.KEYBOARD); eq("the pads page warns", toastText(), "2 pistes armees");
click(B.ARRANGER); eq("Arranger comes back from the pads page", header(), "P1-15 A L1-5"); check("on the clips page", hw.bled(LED.SEQ1) and hw.bled(LED.ARRANGER));
down(B.SHIFT); pad(15, 7); up(B.SHIFT); eq("Shift + stop all: only the current track stays armed", armed(), "3"); model.tracks[4].RecArm = false; M.sync();
click(B.KEYBOARD); click(B.KEYBOARD); eq("Keyboard goes back too", header(), "P1-15 A L1-5"); click(B.ARRANGER); eq("and Arranger still toggles", header(), "P1-16 L1-6"); model.cur = 2; M.sync(); run(1500);
down(B.SHIFT); click(B.REC); up(B.SHIFT); check("Shift + Rec records", model.rec == 2); click(B.REC);
model.popup = "Save"; M.sync(); n = count("TriggerClip"); down(B.REC); pad(2, 1); up(B.REC); eq("no recording under a window", count("TriggerClip"), n); model.popup = "No Popup"; M.sync();
eq("and Rec itself did nothing", model.dub + model.rec, 0);

-- Move
click(B.DOWN); eq("down", model.oy, 2); click(B.UP); click(B.UP); eq("never onto the arrangement", model.oy, 1);
click(B.RIGHT); eq("right", model.ox, 1); click(B.RIGHT); click(B.RIGHT); eq("stops at the last track", model.ox, 2); run(100); eq("window in the header", header(), "P3-18 L1-6");
pad(0, 6); check("pads follow the window", not model.tracks[3].Mute); pad(0, 6); down(B.SHIFT); click(B.LEFT); up(B.SHIFT); eq("Shift jumps", model.ox, 0);
hw.button(B.DOWN, true); run(1000); hw.button(B.DOWN, false); run(50); check("arrows repeat", model.oy >= 5 and model.oy <= 8, model.oy);
down(B.SHIFT); for _ = 1, 4 do click(B.UP); end; up(B.SHIFT);

-- The MPC's own view and the OXI's window move together
run(300); eq("both start at the same place", model.sx * 100 + model.sy, model.ox * 100 + model.oy);
model.sx, model.sy = 1, 4; M.sync(); run(300); eq("scrolling on the MPC moves the OXI", model.ox * 100 + model.oy, 104); eq("header follows", header(), "P2-17 L4-9");
click(B.LEFT); click(B.UP); run(300); eq("arrows on the OXI move the MPC", model.sx * 100 + model.sy, 3); eq("and the OXI stays there", model.ox * 100 + model.oy, 3);
hw.button(B.DOWN, true); run(1200); hw.button(B.DOWN, false); run(400); check("repeating arrows never jump back", model.oy == model.sy and model.oy >= 9, model.oy .. "/" .. model.sy);
for i = 2, 30 do model.sx = i % 9; model.sy = i; M.sync(); run(7); end; model.sx, model.sy = 0, 1; M.sync(); run(300); eq("a fast swipe ends in the right place", model.ox * 100 + model.oy, 1);

-- Arrangement and scenes
click(B.ARRANGER); check("launch view", hw.bled(LED.ARRANGER) and model.cols == 15 and model.rows == 5); eq("15 tracks, 5 lines", header(), "P1-15 A L1-5");
check("arrangement line lit", not dark(0, 0) and not dark(14, 0) and not dark(15, 0)); check("scenes lit", not dark(15, 1) and not dark(15, 5)); shot("launch");
pad(1, 2); eq("clips are one line lower", last(), "TriggerClip 1 1"); eq("the right clip", clip(1, 2) and clip(1, 2).state or "none", clip(1, 2) and 3 or "none"); M.launchPoint();
pad(3, 0); eq("arrangement of one track", last(), "TriggerArrangeTrack 3"); eq("toast", toastText(), "Arrangement: Perc"); check("shown as playing", model.arrange[3] and sum(3, 0) > 0);
hi, lo = 0, 999; for _ = 1, 80 do run(10); hi = math.max(hi, sum(3, 0)); lo = math.min(lo, sum(3, 0)); end; check("arrangement pulses", hi > lo, hi .. "/" .. lo);
n = count("TriggerArrangeTrack"); pad(15, 0); eq("arrangement of every track", count("TriggerArrangeTrack") - n, #model.tracks);
pad(15, 2); eq("scene launch", last(), "TriggerRow 1"); eq("scene name", toastText(), "Refrain"); M.launchPoint(); run(80); shot("scenes");
check("a launched scene takes over from the arrangement", not model.arrange[0] or not clip(0, 2));
down(B.SHIFT); pad(15, 3); up(B.SHIFT); eq("capture", last(), "InsertRowAndCapture 3"); down(B.SHIFT); pad(4, 0); up(B.SHIFT); eq("Shift + arrangement selects the track", last(), "SelectTrack 4"); model.cur = 0; M.sync();
down(B.COPY); pad(15, 1); up(B.COPY); down(B.PASTE); pad(15, 5); up(B.PASTE); eq("scene copy", last(), "CopyRow 1 5");
click(B.DOWN); pad(15, 1); eq("scenes follow the window", last(), "TriggerRow 0"); eq("line 2", header(), "P1-15 A L2-6"); click(B.UP);
click(B.RIGHT); pad(0, 0); eq("arrangement follows the window", last(), "TriggerArrangeTrack 1"); click(B.LEFT);
model.tracks[9].Mute = true; M.sync(); pad(15, 6); check("unmute all", not model.tracks[9].Mute and not model.tracks[2].Mute); pad(15, 7); eq("stop all", last(), "StopAllClips");
click(B.ARRANGER); eq("16 tracks again", model.cols * 100 + model.rows, 1606);

-- Encoders
hw.turn(0, 1); run(20); eq("encoder 1 turns Q-Link 1", M.toQLinks[#M.toQLinks][1], 12); eq("by one step", M.toQLinks[#M.toQLinks][2], 1);
M.sync(); run(100); eq("value on the screen", text(29, 0, 12), tostring(model.qlinks[12].value));
run(300); local v = model.qlinks[8].value; for _ = 1, 5 do hw.turn(1, -1); run(12); end; check("fast turns accelerate", model.qlinks[8].value <= v - 13, v - model.qlinks[8].value);
run(300); v = model.qlinks[8].value; down(B.SHIFT); check("fine adjust on", M.fine); for _ = 1, 5 do hw.turn(1, -1); run(12); end; up(B.SHIFT); eq("Shift: no acceleration", model.qlinks[8].value, v - 5); check("fine adjust off", not M.fine);
click(B.ENC2); hw.turn(0, 1); run(20); eq("bank 2", M.toQLinks[#M.toQLinks][1], 13); run(60); eq("bank 2 names", text(21, 0, 12), "Param 13");
hw.turn(3, 300); run(60); eq("nothing lost in a big turn", model.qlinks[1].value, 127);
model.cur = 4; M.sync(); click(B.MOD); run(60); eq("mixer page", text(21, 0, 12), "Volume"); eq("mixer value", text(29, 0, 12), "0.0 dB"); check("MOD lit", hw.bled(LED.MOD));
hw.turn(1, 10); run(60); check("pan", model.tracks[5].Pan > 0.55); shot("mix"); hw.turn(0, 1000); run(200); eq("volume stops at the top", model.tracks[5].Volume, 1);
down(B.SHIFT); pad(6, 6); up(B.SHIFT); hw.turn(2, 5); run(60); check("mixer follows the track", model.tracks[7].Send1 > 0 and model.tracks[5].Send1 == 0);
click(B.ENC1); eq("back to Q-Links", text(21, 0, 12), "Param 12");

-- A Q-Link that selects the track: one track per step, both ways
for _, name in ipairs({ "Track", "Main Track" }) do
    local plain = model.qlinks[8]; M.trackQLink(8, name); model.cur = 6; M.sync(); run(300);
    for _ = 1, 4 do hw.turn(1, -1); run(150); end; eq(name .. " Q-Link, 4 steps down", model.cur, 2);
    for _ = 1, 4 do hw.turn(1, 1); run(150); end; eq(name .. " Q-Link, 4 steps up", model.cur, 6);
    for _ = 1, 5 do hw.turn(1, 1); run(12); end; eq(name .. " Q-Link, 5 fast steps up", model.cur, 11);
    run(100); eq("its value on the screen", text(29, 66, 12), "Sub");
    n = #M.toQLinks; hw.turn(0, 1); run(20); eq("the other encoders stay direct", #M.toQLinks, n + 1);
    model.qlinks[8] = plain; M.sync(); run(100); hw.turn(1, 1); run(20); eq("direct again for another target", M.toQLinks[#M.toQLinks][1], 8);
    model.cur = 6; M.sync(); run(100);
end

-- Pads page
for _, t in ipairs(model.tracks) do t.Was = t.Type; t.Type = "Drum"; end;
for i = 0, 127 do model.padColour[i] = i % 16 < 12 and (0xFF000000 | colours[i // 16 + 1]) or 0; end; M.sync();
click(B.KEYBOARD); check("pads page", hw.bled(LED.KEYBOARD) and not hw.bled(LED.SEQ1)); eq("pads header", header(), "PADS A-H"); shot("pads");
pad(0, 7); eq("bottom left is A01", M.toPads[#M.toPads][2], 0); eq("released", M.toPads[#M.toPads][1], false); eq("velocity", M.toPads[#M.toPads - 1][3], 100);
pad(4, 7); eq("B01", M.toPads[#M.toPads][2], 16); pad(15, 0); eq("top right is H16", M.toPads[#M.toPads][2], 127); check("unassigned pad dark", dark(0, 4)); check("assigned pad lit", not dark(0, 7));
down(B.SHIFT); hw.pad(1, 7, true); run(20); eq("Shift = full velocity", M.toPads[#M.toPads][3], 127); hw.pad(1, 7, false); up(B.SHIFT);
do  -- Shift + Keyboard with a firmware before 1.5: the MPC's Pad Perform window
    M.oldFirmware = true; oxiOneMpc.HandleMIDICC(15, 118, 0); run(100);
    local cur, kind = model.cur, model.tracks[model.cur + 1].Type;
    local function both() down(B.SHIFT); click(B.KEYBOARD); up(B.SHIFT); M.sync(); run(20); end
    model.tracks[cur + 1].Type = "Plugin"; M.sync(); both(); eq("Pad Perform opens", model.popup, "Pad Perform"); eq("the pads stay", header(), "PADS A-H"); eq("says where", toastText(), "Regle sur l'ecran MPC");
    pad(0, 7); eq("pads play under the window", M.toPads[#M.toPads][2], 0); both(); eq("and closes", model.popup, "No Popup"); eq("still the pads", header(), "PADS A-H");
    click(B.KEYBOARD); both(); eq("from the clips too", model.popup, "Pad Perform"); eq("on the pads page", header(), "PADS A-H"); both();
    model.popup = "Save"; M.sync(); both(); eq("another window stays", model.popup, "Save"); model.popup = "No Popup"; M.sync();
    model.tracks[cur + 1].Type = "Drum"; M.sync(); both(); eq("not on a drum track", model.popup, "No Popup"); eq("and says so", toastText(), "Sans effet: piste Drum");
    model.tracks[cur + 1].Type = kind; M.oldFirmware = nil; M.sync(); run(3000);
end
click(B.MUTE); eq("pad mute screen", model.mode, "Pad Mute"); eq("shown", header(), "PADS: MUTES"); click(B.MUTE); eq("and back", model.mode, "Main Mode");
click(B.RIGHT); eq("arrows change the track here", model.cur, 7);
hw.pad(2, 7, true); run(20); click(B.SEQ1); hw.pad(2, 7, false); run(20); check("a pad held across pages is let go", M.toPads[#M.toPads][1] == false and M.toPads[#M.toPads][2] == 2);
check("clips page again", hw.bled(LED.SEQ1) and not dark(0, 0));

-- The OXI's own keyboard: real notes for the track (firmware 1.5)
do
    local cur, was = model.cur, #M.unmapped;
    local track = model.tracks[cur + 1]; local name, kind = track.Name, track.Was;
    local function named(n, t) track.Name, track.Type = n, t; M.sync(); run(150); end
    local function since(from) local on, off = {}, {}; for i = from + 1, #M.unmapped do local m = M.unmapped[i]; if m[1] == 0x90 and m[3] > 0 then on[#on + 1] = m[2]; elseif m[1] == 0x80 or m[1] == 0x90 then off[#off + 1] = m[2]; end end; return table.concat(on, " "), table.concat(off, " "); end
    local function play(x, y) local from = #M.unmapped; hw.pad(x, y, true); run(20); local on = since(from); hw.pad(x, y, false); run(20); local _, off = since(from); eq("what starts stops " .. x .. "," .. y, off, on); return on; end
    local function setting(i, value) for _ = 1, 80 do if text(29 + i // 2 * 22, i % 2 * 66, 12) == value then return; end; hw.turn(i, 1); run(40); end; for _ = 1, 80 do if text(29 + i // 2 * 22, i % 2 * 66, 12) == value then return; end; hw.turn(i, -1); run(40); end; eq("setting " .. i, text(29 + i // 2 * 22, i % 2 * 66, 12), value); end
    local function panel() down(B.SHIFT); click(B.KEYBOARD); up(B.SHIFT); run(120); end
    for _, t in ipairs(model.tracks) do t.Type = t.Was or t.Type; end
    click(B.KEYBOARD); named("Synth", "Plugin"); eq("keyboard header", header(), "C Major 1"); shot("keys");
    eq("C1", play(0, 7), "36"); eq("next degree", play(1, 7), "38"); eq("a fourth up in the scale", play(0, 6), "41"); eq("top right", play(15, 0), "98"); eq("velocity", M.unmapped[#M.unmapped - 1][3], 100);
    check("the root stands out", led(0, 7)[1] + led(0, 7)[2] + led(0, 7)[3] > led(1, 7)[1] + led(1, 7)[2] + led(1, 7)[3]);
    down(B.SHIFT); hw.pad(0, 7, true); run(20); eq("Shift = full velocity", M.unmapped[#M.unmapped][3], 127); hw.pad(0, 7, false); up(B.SHIFT); run(20);
    hw.pad(7, 7, true); run(40); check("the same note elsewhere lights up", led(4, 6)[1] >= 8, table.concat(led(4, 6), " ")); hw.pad(7, 7, false); run(40);
    click(B.UP); eq("octave up", play(0, 7), "48"); click(B.DOWN); eq("and down", play(0, 7), "36");
    panel(); eq("panel 1", text(21, 0, 12), "Type"); eq("type", text(29, 0, 12), "Notes"); eq("root", text(21, 66, 12) .. "=" .. text(29, 66, 12), "Tonique=C"); eq("scale", text(43, 0, 12) .. "=" .. text(51, 0, 12), "Gamme=Major"); eq("octave", text(51, 66, 12), "1"); shot("keys settings");
    setting(2, "Minor"); setting(1, "D"); eq("D minor", play(0, 7) .. " " .. play(2, 7), "38 41"); eq("in the header", header(), "D Minor 1");
    setting(0, "Chromatic"); eq("chromatic", play(0, 7) .. " " .. play(1, 7) .. " " .. play(0, 6), "38 39 43"); check("notes out of the scale are dim", led(1, 7)[1] < led(2, 7)[1]);
    setting(0, "Chords"); eq("D minor triad", play(0, 7), "38 41 45"); eq("E dim", play(1, 7), "40 43 46");
    panel(); eq("panel 2", text(21, 0, 12), "Disposition"); setting(1, "7th"); eq("with its 7th", play(0, 7), "38 41 45 48"); setting(1, "Triad"); setting(2, "Renvers 1"); eq("inverted", play(0, 7), "50 41 45"); setting(2, "Normal");
    setting(0, "Octaves"); eq("rows are octaves", play(0, 6), "50 53 57"); setting(0, "Piano"); eq("piano: white keys in the scale", play(1, 7), "38 41 45"); eq("silent outside", play(0, 6), ""); setting(0, "Quartes");
    local from = #M.unmapped; hw.pad(0, 7, true); run(20); hw.pad(2, 7, true); run(20); hw.pad(0, 7, false); run(20); local _, off = since(from); check("a note two chords share goes on", not (" " .. off:match("45(.*)$") .. " "):find(" 45 ", 1, true), off); hw.pad(2, 7, false); run(20);
    local sounding = {}; for i = from + 1, #M.unmapped do local m = M.unmapped[i]; sounding[m[2]] = m[1] == 0x90 and m[3] > 0 or nil; end; eq("nothing hangs", next(sounding), nil);
    from = #M.unmapped; hw.pad(0, 7, true); run(20); panel(); eq("third press closes the panel", text(11, 113, 3) ~= "KEY", true); panel(); setting(0, "Notes"); hw.pad(0, 7, false); run(20); sounding = {}; for i = from + 1, #M.unmapped do local m = M.unmapped[i]; sounding[m[2]] = m[1] == 0x90 and m[3] > 0 or nil; end; eq("nothing hangs when the map changes under a held pad", next(sounding), nil);
    setting(0, "Chrom Chords"); panel(); setting(1, "Min7"); eq("minor 7th anywhere", play(1, 7), "39 42 46 49"); panel(); panel();
    setting(0, "Progressions"); eq("a progression: 1 5 6 4 of D minor", play(0, 7) .. "/" .. play(1, 7) .. "/" .. play(2, 7) .. "/" .. play(3, 7), "38 41 45/45 48 52/46 50 53/43 46 50"); eq("then with 7ths", play(4, 7), "38 41 45 48"); check("header", header():sub(1, 6) == "PROG D", header()); shot("keys progressions");
    setting(0, "MPC"); M.toPads = {}; pad(0, 7); eq("MPC: back to its pads", #M.toPads, 2); eq("as before", header(), "PADS A-H"); setting(0, "Notes");
    -- another track keeps its own type, the key is shared
    named("Bass", "Keygroup"); eq("same key on a new track", play(0, 7), "38"); setting(3, "0"); eq("own octave", play(0, 7), "26"); named("Synth", "Plugin"); eq("the other one kept its octave", play(0, 7), "38");
    named("Kit", "Drum"); M.toPads = {}; pad(0, 7); eq("a drum track keeps the MPC's pads", #M.toPads, 2); eq("its header", header(), "PADS A-H");
    -- the rule for MPCtakt
    named("MPCtakt 1", "Plugin"); eq("MPCtakt", header(), "MPCTAKT C-2"); eq("pad 1 is C-2", play(0, 7), "0"); eq("second row of the bank", play(0, 6), "4"); eq("bank B", play(4, 7), "16"); eq("bank E", play(0, 3), "64"); eq("last", play(15, 0), "127"); click(B.UP); eq("arrows do not shift it", play(0, 7), "0"); eq("settings", text(29, 0, 12) .. "," .. text(29, 66, 12) .. "," .. text(51, 0, 12) .. "," .. text(51, 66, 12), "Chromatic,C,Chromatic,-2");
    named("Synth", "Plugin"); eq("the song's key is untouched", header(), "D Minor 1"); setting(2, "Major"); setting(1, "C"); setting(0, "Notes");
    click(B.SEQ1); check("leaving closes the panel", text(21, 0, 12) ~= "Type"); eq("clips", header(), "P1-16 L1-6"); click(B.KEYBOARD); eq("and back", play(0, 7), "36");
    click(B.MUTE); M.toPads = {}; pad(0, 7); eq("Pad Mute uses the MPC's pads", #M.toPads, 2); click(B.MUTE);
    -- an older firmware
    M.oldFirmware = true; oxiOneMpc.HandleMIDICC(15, 118, 0); run(150); M.toPads = {}; pad(0, 7); eq("firmware before 1.5: as before", #M.toPads, 2); panel(); eq("and the MPC's window", model.popup, "Pad Perform"); panel(); M.oldFirmware = nil; run(3000); eq("keyboard again", play(0, 7), "36");
    -- unplugged script with a chord held
    hw.pad(0, 7, true); run(20); from = #M.unmapped; oxiOneMpc.OnUnload(); run(50); local _, gone = since(from); eq("script gone: the note stops", gone, "36"); hw.pad(0, 7, false); oxiOneMpc.OnLoad(); M.sync(); run(3000); click(B.KEYBOARD); eq("keyboard after a reload", play(0, 7), "36");
    named(name, kind); click(B.SEQ1); while #M.unmapped > was do table.remove(M.unmapped); end; run(200);
end

-- MPCtakt's colours on the Pads page (sent by the sampler itself, not by the script)
local function takt(cols)
    local t = { "\xF0\x7D\x4F\x58\x0B\x01" };
    for k = 1, 16 do t[#t + 1] = string.char(cols[k][1], cols[k][2], cols[k][3]); end
    hw.midi(table.concat(t) .. "\xF7");
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]; end
local tc = {}; for k = 1, 16 do tc[k] = k == 5 and { 0, 0, 0 } or { 120, 4 * k, 0 }; end
local taktTrack = model.tracks[model.cur + 1]; taktTrack.Type = "Drum"; M.sync();
click(B.KEYBOARD); run(100); local mpcA01, mpcB01 = led(0, 7), led(4, 7);
takt(tc); run(60); check("sampler colours alone change nothing", same(led(0, 7), mpcA01));
local trackName = model.tracks[model.cur + 1].Name;
model.tracks[model.cur + 1].Name = "Drums MPCtakt"; M.sync(); run(100); takt(tc); run(60);
local a01 = led(0, 7); check("A01 in the sampler's colour", a01[1] > a01[2] and a01[2] > 0 and a01[3] == 0, table.concat(a01, ","));
check("A05 without sound is dark", dark(0, 6)); check("B01 is dark", dark(4, 7)); check("F01 is dark", dark(4, 3));
check("C01 is dimmer", sum(8, 7) > 0 and sum(8, 7) < sum(0, 7)); check("E01 and G01 too", sum(0, 3) > 0 and sum(0, 3) < sum(0, 7) and sum(8, 3) > 0);
shot("pads mpctakt");
local function takt2(banks)
    local t = { "\xF0\x7D\x4F\x58\x0B\x02" };
    for b = 1, 4 do for k = 1, 16 do local c = banks[b][k]; t[#t + 1] = string.char(c[1], c[2], c[3]); end end
    hw.midi(table.concat(t) .. "\xF7");
end
local b4 = { tc, {}, {}, {} }; for k = 1, 16 do b4[2][k] = { 0, 0, 100 }; b4[3][k] = { 0, 100, 0 }; b4[4][k] = k == 1 and { 0, 0, 0 } or { 100, 100, 0 }; end
takt2(b4); run(60);
local c01, e01 = led(8, 7), led(0, 3);
check("format 2: bank C in its own colour", c01[3] > 0 and c01[1] == 0 and c01[2] == 0, table.concat(c01, ","));
check("format 2: bank E too", e01[2] > 0 and e01[1] == 0 and e01[3] == 0, table.concat(e01, ","));
check("format 2: dark where the sampler says so", dark(8, 3)); check("format 2: bank A unchanged", same(led(0, 7), a01));
takt(tc); run(60); check("format 1 again: bank C dimmed A", sum(8, 7) > 0 and led(8, 7)[1] > 0);
hw.pad(0, 7, true); run(30); local p = led(0, 7); check("a pressed pad is still white", p[1] == p[2] and p[3] >= p[1] and p[1] > 0, table.concat(p, ",")); hw.pad(0, 7, false); run(80);
click(B.MUTE); run(60); check("not in Pad Mute", same(led(0, 7), mpcA01)); click(B.MUTE); run(60);
check("back after Pad Mute", same(led(0, 7), a01));
run(5500); check("the MPC's colours once the sampler stops", same(led(0, 7), mpcA01) and same(led(4, 7), mpcB01));
takt(tc); run(60); check("and its colours when it starts again", same(led(0, 7), a01));
model.tracks[model.cur + 1].Name = trackName; M.sync(); run(100); check("another track: the MPC's colours", same(led(0, 7), mpcA01));
model.tracks[model.cur + 1].Name = "MPCTAKT 2"; M.sync(); run(100); takt(tc); run(60); check("name in any case", same(led(0, 7), a01));
taktTrack.Type = "Plugin"; M.sync(); run(100); takt(tc); run(60); eq("with the keyboard too", header() .. tostring(same(led(0, 7), a01)) .. tostring(dark(4, 7)), "MPCTAKT C-2truetrue"); taktTrack.Type = "Drum"; M.sync(); run(100);
click(B.SEQ1); run(100); takt(tc); run(60); check("clips page untouched", not dark(0, 0)); click(B.KEYBOARD); run(100); taktTrack.Type = taktTrack.Was; M.sync(); run(100);
check("pads page again", same(led(0, 7), a01));
model.tracks[model.cur + 1].Name = trackName; M.sync(); click(B.SEQ1); run(5500);

-- Page 3: MPCbeatGen (firmware 1.4, script 1.12). The plugin listens to the port itself: simulated here by hand.
local function remote(cmd, bytes) hw.midi("\xF0\x7D\x4F\x58" .. string.char(cmd) .. bytes .. "\xF7"); end
local function remotePads(first, cols) local t = { string.char(first) }; for i = 1, 64 do local c = cols[i] or { 0, 0, 0 }; t[#t + 1] = string.char(c[1], c[2], c[3]); end; remote(0x0C, table.concat(t)); end
local n0, unmapped0 = #oxiOut, #M.unmapped;
click(B.SEQ3); run(100);
check("page 3: the firmware says it is shown", sentSince(n0, 0xBC, 120, 1));
eq("page 3 without MPCbeatGen", header(), "GENERATIF"); check("page 3 without MPCbeatGen: dark pads", dark(0, 0) and dark(15, 7));
local n1 = #oxiOut; pad(3, 0); check("page 3: a pad goes to CH_REMOTE", sentSince(n1, 0x9C, 3, 127));
local n2 = #oxiOut; hw.turn(1, 2); run(30); check("page 3: an encoder goes to CH_REMOTE", sentSince(n2, 0xBC, 17));
eq("page 3: nothing reaches the tracks", #M.unmapped, unmapped0);
local undos = count("Undo"); click(B.UNDO); eq("page 3: UNDO is MPCbeatGen's", count("Undo"), undos);
local n3 = #oxiOut; run(1100); check("page 3: said again every second", sentSince(n3, 0xBC, 120, 1));
remotePads(0, { { 120, 0, 0 } }); remote(0x0D, "\0BEATGEN STYLE"); remote(0x0D, "\4Density"); remote(0x0E, "\0\64"); run(60);
local r = led(0, 0); check("page 3: MPCbeatGen's pads", r[1] > 0 and r[2] == 0 and r[3] == 0, table.concat(r, ","));
eq("page 3: MPCbeatGen's header", header(), "BEATGEN STYLE"); shot("page 3 mpcbeatgen");
remotePads(64, { [64] = { 0, 0, 100 } }); run(60); local b = led(15, 7); check("page 3: the second half", b[3] > 0 and b[1] == 0, table.concat(b, ","));
remote(0x0D, "\3Generated 12 lines"); run(60); eq("page 3: a toast from MPCbeatGen", toastText(), "Generated 12 lines");
run(3500); check("page 3: back to dark when MPCbeatGen stops", dark(0, 0)); eq("page 3: and to the script's texts", header(), "GENERATIF");
remotePads(0, { { 120, 0, 0 } }); run(60);
local n4 = #oxiOut; click(B.SEQ3); run(100);
check("page 3 left: said", sentSince(n4, 0xBC, 120, 0));
local n5 = #oxiOut; pad(3, 3); check("clips page: pads to the script again", sentSince(n5, 0x9F, 51, 127));
remotePads(0, { { 0, 120, 0 } }); run(60); local c = led(0, 0); check("MPCbeatGen's pads only on page 3", not (c[2] > 0 and c[1] == 0 and c[3] == 0));

-- Transport and the rest
click(B.STOP); check("stop", not model.playing); click(B.STOP); eq("stop twice: beginning", last(), "JumpToBeginning");
down(B.SHIFT); click(B.STOP); eq("Shift + Stop", last(), "StopAllClips"); click(B.PLAY); eq("tap tempo", last(), "tapTempo.Press"); up(B.SHIFT);
click(B.BACK); eq("matrix screen", model.mode, "Clip Matrix"); click(B.BACK); eq("main screen", model.mode, "Main Mode");
click(B.SAVE); eq("save", last(), "RequestModeChange Save"); click(B.LOAD); eq("browser", model.mode, "Browser");

-- Steps page: the notes of 8 pads, read from the MPC's step lights
do
    local seq = M.seq;
    local function put(p, bar, list) for _, st in ipairs(list) do seq.notes[M.noteKey(p, bar, st)] = true; end end
    local function grid(p, st) return led(st - 1, 7 - (p - 1) % 8); end
    local function lit(p, st) local c = grid(p, st); return c[1] > 9 and c[1] > c[3] + 6 or c[1] > 25; end
    local function rowText(p) local o = {}; for st = 1, 16 do o[st] = lit(p, st) and "x" or "."; end; return table.concat(o); end
    local function title() return text(1, 2, 17, true); end
    local function count() local n = 0; for _ in pairs(seq.notes) do n = n + 1; end; return n; end
    local function clipState(row, state) model.clips["0," .. row] = { state = state, colour = 0xFFFF0000, name = "C" }; M.sync(); end
    local function play() model.playing = true; seq.position, seq.abs, seq.start = 0, 0, 0; clipState(1, 4); end
    local function stop() model.playing = false; clipState(1, 2); end
    -- the column that shows the playhead on an empty row, or nil
    local function head(p) for st = 1, 16 do local c = grid(p, st); if c[1] >= 6 and math.abs(c[1] - c[2]) <= 2 and math.abs(c[2] - c[3]) <= 3 then return st; end end end
    model.mode = "Main Mode"; seq.pad, seq.lane = 3, 3; clipState(2, 2); stop();
    put(1, 0, { 1, 5, 9, 13 }); put(2, 0, { 5, 13 }); put(3, 0, { 1, 3, 5, 7, 9, 11, 13, 15 }); put(8, 0, { 16 }); put(1, 1, { 1, 4, 7 }); put(9, 0, { 2 });
    M.worstTick = 0; click(B.SEQ2); run(4000);
    eq("steps header", title(), "STEPS 1/? A01-A08"); check("button 2 lit", hw.bled(17) and hw.bled(18) and not hw.bled(LED.SEQ1));
    eq("A01 read", rowText(1), "x...x...x...x..."); eq("A02 read", rowText(2), "....x.......x..."); eq("A03 read", rowText(3), "x.x.x.x.x.x.x.x."); eq("A08 read", rowText(8), "...............x"); eq("A04 empty", rowText(4), "................");
    check("empty steps are visible", not dark(0, 4) and not dark(1, 4)); eq("the pad chosen before is back", seq.pad, 3); eq("pad shown", text(11, 113, 3), "A03"); check("found the silent press", seq.heard < 0.0039, seq.heard);
    check("no long stall of the MPC", M.worstTick <= 9, M.worstTick); shot("steps");
    local before = seq.presses; run(5000); eq("then it leaves the pads alone", seq.presses, before);
    pad(2, 7); check("a tap shows at once", lit(1, 3)); run(500); check("and reached the MPC", seq.notes[M.noteKey(1, 0, 3)]); pad(2, 7); run(500); check("again takes it away", not seq.notes[M.noteKey(1, 0, 3)] and not lit(1, 3));
    for i = 0, 3 do hw.pad(i, 3, true); run(5); hw.pad(i, 3, false); run(5); end; run(900); check("quick taps all land", seq.notes[M.noteKey(5, 0, 1)] and seq.notes[M.noteKey(5, 0, 2)] and seq.notes[M.noteKey(5, 0, 3)] and seq.notes[M.noteKey(5, 0, 4)]); eq("and stay", rowText(5), "xxxx............");
    run(2000); seq.notes[M.noteKey(6, 0, 8)] = true; run(5000); check("a change made on the MPC shows up on any pad", lit(6, 8)); seq.notes[M.noteKey(6, 0, 8)] = nil; run(5000); check("and goes", not lit(6, 8));
    seq.pad, seq.lane = 7, 7; seq.changed = M.now; run(900); eq("a pad hit on the MPC is followed", text(11, 113, 3), "A07");
    -- the end of the clip, stopped: guessed
    click(B.RIGHT); run(4000); eq("bar 2", title(), "STEPS 2/? A01-A08"); eq("bar 2 read", rowText(1), "x..x..x........."); pad(15, 7); run(500); check("edits land in bar 2", seq.notes[M.noteKey(1, 1, 16)]);
    click(B.RIGHT); run(6000); eq("there is no bar 3", title(), "STEPS 2/? A01-A08"); check("the MPC shows bar 2 too", seq.bar == 1); click(B.RIGHT); for _ = 1, 60 do run(100); if toastText():sub(1, 3) == "Fin" then break; end; end; eq("asks before going on", toastText(), "Fin ? Encore pour forcer"); run(4000); eq("still bar 2", title(), "STEPS 2/? A01-A08");
    pad(1, 7); run(500); check("edits still land in bar 2", seq.notes[M.noteKey(1, 1, 2)]); pad(1, 7); run(500);
    click(B.LEFT); run(200); eq("bar 1 at once from memory", rowText(1), "x...x...x...x..."); run(3000);
    click(B.UP); run(4000); eq("next 8 pads", title(), "STEPS 1/? A09-A16"); check("A09 read", lit(9, 2)); click(B.DOWN); run(4000);
    down(B.SHIFT); pad(0, 6); up(B.SHIFT); check("Shift plays the pad", seq.pad == 2 and seq.heard > 0.5); check("without editing", seq.notes[M.noteKey(2, 0, 1)] == nil); run(500);
    -- playing: the length comes from the green light, and the playhead stays with its bar
    before = seq.presses; seq.cuts = 0; play(); run(9500); eq("the length is learned", title(), "STEPS 1/2 A01-A08");
    check("the MPC's step page is locked", not seq.follow and not seq.shift);
    run(6000); do local good, bad, bars = 0, 0, {}; for _ = 1, 200 do run(40); local at = seq.abs // 240 % 32; if at % 16 > 1 then local b = math.tointeger(at // 16); bars[b] = true; local want = b == 0 and "x...x...x...x" or "x..x..x......"; if title() == "STEPS " .. (b + 1) .. "/2 A01-A08" and rowText(1):sub(1, 13) == want then good = good + 1; else bad = bad + 1; end end end; check("the grid follows the bar that plays", good > 100 and bad == 0 and bars[0] and bars[1], good .. "/" .. bad); end
    down(B.SHIFT); click(B.RIGHT); up(B.SHIFT); eq("Shift + right stays", toastText(), "Reste sur la mesure"); if title():find("2/2", 1, true) then click(B.LEFT); end; run(500);
    local seen, wrong = {}, 0;
    for _ = 1, 240 do run(50); local h, at = head(4), seq.abs // 240 % 32; if h then seen[h] = true; if at // 16 ~= 0 and at ~= 16 or math.abs(h - 1 - at % 16) > 1 and at ~= 16 then wrong = wrong + 1; end end end
    local k = 0; for _ in pairs(seen) do k = k + 1; end; check("the playhead runs through bar 1", k >= 15, k); eq("and never while bar 2 plays", wrong, 0);
    before = seq.presses; click(B.RIGHT); run(300); eq("bar 2 from memory while playing", rowText(1), "x..x..x........x"); run(3000); click(B.RIGHT); eq("no bar 3", toastText(), "Fin: 2 mes. Encore ?"); eq("right arrow off", hw.bled(LED.RIGHT or 50), false); click(B.LEFT); run(2000); eq("turning bars presses no pad", seq.presses, before);
    eq("never an audible press while playing", seq.cuts, 0);
    seq.follow = true; run(45000); check("Follow set by hand is put back to Lock", not seq.follow); eq("and the length is right again", title():sub(8, 9), "/2");
    seq.bars = 3; run(40000); eq("a longer clip is noticed", title(), "STEPS 1/3 A01-A08"); seq.bars = 2; run(40000); eq("a shorter one too", title(), "STEPS 1/2 A01-A08");
    seq.start = seq.abs // 3840 * 3840 + 3840; run(15000); eq("a relaunched clip keeps its length", title(), "STEPS 1/2 A01-A08"); wrong = 0; for _ = 1, 160 do run(50); local h, at = head(4), (seq.abs - seq.start) // 240 % 32; if h and at > 16 then wrong = wrong + 1; end end; eq("and its playhead", wrong, 0);
    clipState(1, 2); run(9000); eq("a stopped clip shows no playhead for long", head(4), nil); clipState(1, 4); stop(); run(500);
    -- a MPC that refuses the silent press
    for _, kind in ipairs({ "nothing", "half" }) do
        seq.quiet = kind; click(B.SEQ1); oxiOneMpc.OnUnload(); M.sync(); run(100); oxiOneMpc.OnLoad(); M.sync(); run(3000); seq.pad, seq.lane = 3, 3; click(B.SEQ2); run(5000);
        eq(kind .. ": still reads A01", rowText(1), "x...x...x...x..."); eq(kind .. ": A02", rowText(2), "....x.......x..."); eq(kind .. ": A08", rowText(8), "...............x"); check(kind .. ": audible press", seq.heard == 0.01, seq.heard);
        play(); seq.cuts = 0; run(20000); eq(kind .. ": nothing is cut unasked", seq.cuts, 0); eq(kind .. ": length", title(), "STEPS 1/2 A01-A08"); click(B.RIGHT); run(5000); eq(kind .. ": bar 2", rowText(1), "x..x..x........x"); check(kind .. ": one press a pad", seq.cuts <= 8, seq.cuts);
        before = seq.cuts; click(B.LEFT); run(2000); click(B.RIGHT); run(2000); click(B.LEFT); run(1000); eq(kind .. ": then none", seq.cuts, before); stop(); down(B.SHIFT); click(B.LEFT); up(B.SHIFT); click(B.SEQ2); run(5000); play(); seq.cuts = 0; run(30000); check(kind .. ": following costs one press a pad", seq.cuts <= 9, seq.cuts); down(B.SHIFT); click(B.RIGHT); up(B.SHIFT); stop(); run(3000);
    end
    seq.quiet = "works"; click(B.SEQ1); oxiOneMpc.OnUnload(); M.sync(); run(100); oxiOneMpc.OnLoad(); M.sync(); run(3000); seq.pad, seq.lane = 3, 3; click(B.SEQ2); run(5000);
    -- as played: a one bar clip made from the OXI, then made longer on the MPC, on its clip screen
    local function fresh(playing) seq.follow = true; stop(); click(B.SEQ1); for key in pairs(seq.notes) do if key:sub(1, 4) == "0:4:" then seq.notes[key] = nil; end end; seq.bars = 1; seq.selected = { 0, 4 }; clipState(4, playing and 4 or 2); model.playing = playing; seq.position, seq.abs, seq.start = 0, 0, 0; M.sync(); model.mode = "Main Mode"; click(B.SEQ2); run(3000); end
    for _, playing in ipairs({ false, true }) do
        local at = playing and "playing: " or "stopped: ";
        fresh(playing); pad(0, 6); run(600); pad(4, 5); run(600); check(at .. "writes at once", seq.notes[M.noteKey(2, 0, 1)] and seq.notes[M.noteKey(3, 0, 5)]); run(10000); if not playing then click(B.RIGHT); run(6000); eq(at .. "one bar", title(), "STEPS 1/? A01-A08"); end;
        if playing then eq(at .. "one bar", title(), "STEPS 1/1 A01-A08"); down(B.SHIFT); click(B.LEFT); up(B.SHIFT); eq("Shift + left follows", toastText(), "Suit la lecture"); end
        model.mode = "Clip Editor"; M.sync(); run(1000); seq.bars = 2; run(playing and 20000 or 3000);
        pad(8, 4); run(900); check(at .. "writes on another pad", seq.notes[M.noteKey(4, 0, 9)] or playing and seq.notes[M.noteKey(4, 1, 9)]); 
        if playing then
            eq(at .. "two bars", title(), "STEPS 1/2 A01-A08");
            down(B.SHIFT); click(B.RIGHT); up(B.SHIFT); if title():find("2/2", 1, true) then click(B.LEFT); end; run(500); local hits, late = 0, 0; for _ = 1, 160 do run(50); local h = head(8); if h then hits = hits + 1; if (seq.abs - seq.start) // 240 % 32 > 16 then late = late + 1; end end end; check(at .. "the playhead shows", hits > 60, hits); eq(at .. "only on its bar", late, 0);
        end
        click(B.RIGHT); run(4500); eq(at .. "goes to bar 2", title(), playing and "STEPS 2/2 A01-A08" or "STEPS 2/? A01-A08");
        pad(2, 3); run(900); check(at .. "writes in bar 2", seq.notes[M.noteKey(5, 1, 3)]);
    end
    for i, screen in ipairs({ "Pad Mute", "Clip Matrix", "Step Sequencer", "Next Sequence" }) do
        model.mode = screen; M.sync(); run(1000); local n = count(); pad(3, 1 + i % 2); run(1200); eq(screen .. ": writes from Main", model.mode, "Main Mode"); check(screen .. ": one note", math.abs(count() - n) == 1);
    end
    stop(); model.clips["0,4"] = nil; for key in pairs(seq.notes) do if key:sub(1, 4) == "0:4:" then seq.notes[key] = nil; end end; seq.selected = { 0, 1 }; seq.bars = 2; run(5000);
    model.dub = 2; M.sync(); run(300); pad(0, 0); eq("no reading while recording", toastText(), "Rec: ce pad seulement"); model.dub = 0; M.sync(); run(300);
    model.popup = "Save"; M.sync(); run(1000); pad(3, 7); eq("nothing under a window", toastText(), "Ferme d'abord la fenetre"); model.popup = "No Popup"; M.sync(); run(100);
    seq.selected = { 0, 2 }; put(1, 0, { 2 }); run(5000); down(B.SHIFT); click(B.SEQ2); up(B.SHIFT); eq("another clip is read by itself", rowText(1), ".x.............."); seq.selected = { 0, 1 }; run(5000); eq("and back", rowText(1), "x...x...x...x...");
    -- an empty slot: the first note makes the clip
    for _, slot in ipairs({ { 0, 3 }, { -1, -1 } }) do
        local at = "slot " .. slot[1] .. ": "; if slot[1] < 0 then model.cur = 0; end
        local free = slot[1] < 0 and 4 or 3; model.clips["0," .. free] = nil; M.sync(); seq.selected = slot; run(5000); check(at .. "no clip made yet", model.clips["0," .. free] == nil);
        pad(4, 6); pad(6, 5); eq(at .. "says so", toastText(), "Nouveau clip"); run(2500); check(at .. "clip made", model.clips["0," .. free] ~= nil); eq(at .. "selected", seq.selected[2], free);
        check(at .. "both notes written", seq.notes[M.noteKey(2, 0, 5)] and seq.notes[M.noteKey(3, 0, 7)]); eq(at .. "shown", rowText(2), "....x..........."); model.clips["0,5"] = nil; run(3000); eq(at .. "still shown", rowText(3), "......x.........");
    end
    model.clips["0,3"] = nil; seq.selected = { 0, 1 }; run(5000);
    seq.size = false; click(B.SEQ2); run(5000); eq("works without the note count", rowText(1), "x...x...x...x..."); seq.size = true;
    seq.ignoreVirtual = true; click(B.SEQ2); run(6000); eq("works through the pad bank too", rowText(1), "x...x...x...x..."); seq.ignoreVirtual = false;
    seq.ignoreVirtual, seq.deaf = true, true; click(B.SEQ2); run(6000); local n = count(); pad(0, 2); run(600); eq("never writes on the wrong pad", count(), n); eq("and says so", toastText(), "Pad A06 non choisi"); seq.ignoreVirtual, seq.deaf = false, false;
    model.mode = "Pad Mute"; M.sync(); down(B.SHIFT); pad(0, 2); up(B.SHIFT); eq("no pad pressed on a mute screen", toastText(), "MPC: va sur l'ecran Main"); down(B.SHIFT); click(B.SEQ2); up(B.SHIFT); check("report", toastText():find("Pad Mute", 1, true), toastText()); click(B.SEQ1); run(300);
    model.mode = "Clip Matrix"; M.sync(); click(B.SEQ2); run(5000); eq("goes to Main to read", model.mode, "Main Mode"); eq("reads there", rowText(1), "x...x...x...x..."); click(B.SEQ1); eq("gives the screen back", model.mode, "Clip Matrix"); model.mode = "Main Mode"; click(B.SEQ2); run(3000);
    click(B.SEQ1); eq("back to the clips", header(), "P1-16 L1-6"); run(500); check("timer sleeps again", M.interval == nil); model.mode = "Browser"; M.sync();
end

-- Settings on the OXI
down(B.SHIFT); n = #M.calls; hw.button(B.BACK, true); run(60); hw.button(B.BACK, false); up(B.SHIFT); eq("settings", text(1, 2, 8, true), "REGLAGES"); eq("the MPC sees nothing of it", #M.calls, n); check("Shift not stuck", not hw.bled(LED.SHIFT)); shot("settings");
hw.turn(0, -4); run(60); eq("pad level", text(11, 60, 4), "25%"); eq("battery details", text(46, 0, 17), "Bat 78% 3.90V USB"); hw.button(B.BACK, true); run(60); hw.button(B.BACK, false); run(60); eq("settings closed", header(), "P1-16 L1-6"); eq("mode unchanged", model.mode, "Browser");
local function boot() local _, _, b = hw.info(); return b; end; boot();
down(B.SHIFT); click(B.BACK); up(B.SHIFT); hw.button(B.ENC4, true); run(1500); check("not yet", not boot()); run(700); check("long push: update mode", boot()); hw.button(B.ENC4, false); run(20); click(B.BACK);

-- Link
local before = M.sent; run(20000); check("quiet when nothing happens", M.sent - before < 20, M.sent - before); eq("still linked", header(), "P1-16 L1-6"); check("timer asleep", M.interval == nil);
model.tracks[1].Mute = true; model.clips["1,1"] = { state = 2, colour = 0xFF00FF00, name = "" }; M.sync(); run(100); check("changes on the MPC show up", sum(1, 0) > 0);
attached = false; hw.usb(false); run(30); eq("cable out", text(24, 4, 24), "Branche l'USB sur la MPC"); oxiOneMpc.OnUnload(); eq("no listener left", M.listenerCount(), 0);
check("no mapping left", not next(M.map.script) and not next(M.map.scriptCC) and not next(M.map.virtual) and not next(M.map.qlink));
plug(); run(1700); eq("cable back in", header(), "P1-16 L1-6"); check("colours back", not dark(1, 0));
oxiOneMpc.OnUnload(); run(50); eq("script unloaded: waiting", text(18, 1, 25), "USB ok, attente du script"); takt(tc); run(60); eq("the sampler's colours keep no link alive", text(18, 1, 25), "USB ok, attente du script"); oxiOneMpc.OnLoad(); run(1700); eq("script reloaded", header(), "P1-16 L1-6");
click(B.KEYBOARD); hw.pad(0, 7, true); run(20); local keep = attached; attached = true; M.interval = nil; local hc = oxiOneMpc.HandleMIDICC; oxiOneMpc.HandleMIDICC = function() end; run(8000);
eq("MPC stops answering: waiting", text(18, 1, 25), "USB ok, attente du script"); check("held pad let go", M.toPads[#M.toPads][1] == false); hw.pad(0, 7, false); oxiOneMpc.HandleMIDICC = hc; run(1700); eq("and recovers by itself", header(), "PADS A-H"); click(B.SEQ1);
-- Congested USB: nothing may be lost
hw.block(true); hw.pad(8, 6, true); run(5); hw.pad(8, 6, false); run(5); hw.block(false); local mu = model.tracks[9].Mute; run(100); check("late but not lost", model.tracks[9].Mute ~= mu);
-- Another version of the script
hw.midi("\xF0\x7D\x4F\x58\x01\x09\xF7"); run(60); eq("version check", text(20, 14, 20), "Versions differentes");
hw.midi("\xF0\x7D\x4F\x58\x01\x01\xF7"); run(1800); eq("right version again", header(), "P1-16 L1-6");
-- Fewer tracks than before
model.cur = 0; while #model.tracks > 2 do table.remove(model.tracks); end; M.sync(); run(100); check("removed tracks go dark", dark(5, 6) and dark(5, 0)); pad(9, 6); pad(9, 0); pad(9, 7);
-- Power: everything white
for y = 0, 7 do for i = 0, 15 do hw.midi("\xF0\x7D\x4F\x58\x03" .. string.char(y * 16 + i, 0, 127, 127, 127) .. "\xF7"); end end; run(60);
local total = 0; for y = 0, 7 do for x = 0, 15 do total = total + sum(x, y); end end; check("LED power is limited", total <= 3600 and total > 2000, total);
-- Dimming
for _ = 1, 110 do hw.jump(4000); run(1600); end; local _, c = hw.info(); check("screen dims when unused", c < 60, c);
down(B.SHIFT); click(B.BACK); up(B.SHIFT); eq("battery trend over ten minutes", text(46, 0, 22), "Bat 78% 3.90V USB +0mV"); click(B.BACK);
-- Malformed input must not crash
math.randomseed(7); for _ = 1, 20000 do local t = { "\xF0" }; if math.random(4) > 1 then t[2] = "\x7D\x4F\x58"; end; for _ = 1, math.random(0, 40) do t[#t + 1] = string.char(math.random(0, 127)); end; hw.midi(table.concat(t) .. "\xF7"); if math.random(20) == 1 then run(1); end end; run(3000);

eq("no window outline: MPC 3.11.0 crashes on it after a script reload", count("Show") + count("Hide"), 0);
-- Only the heartbeat may reach the MPC's tracks, while no script is loaded
for _, m in ipairs(M.unmapped) do check("message nobody handles", m[1] == 0xBF and (m[2] == 119 or m[2] == 118), table.concat(m, " ")); end
for _, e in ipairs(scriptErrors) do failed = failed + 1; realPrint("SCRIPT ERROR " .. e); end
local f = assert(io.open(dir .. "shots.json", "w")); f:write("{" .. table.concat(shots, ",") .. "}"); f:close();
realPrint(passed .. " passed, " .. failed .. " failed");
if failed > 0 then error("tests failed"); end
