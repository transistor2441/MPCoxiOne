-- A strict stand-in for the MPC's scripting interface. Only members listed in Akai's
-- api-reference.md exist; anything else is an error.
local M = { props = {}, calls = {}, log = {} };

local function strict(name, t)
    return setmetatable(t, {
        __index = function(_, k) error("no member " .. name .. "." .. tostring(k), 2); end,
        __newindex = function(_, k) error("cannot add " .. name .. "." .. tostring(k), 2); end });
end
M.strict = strict;

-- get reads the model; listeners fire from M.sync() when the value changed
local function prop(name, get, set)
    local p = { listeners = {}, last = get(), get = get };
    M.props[#M.props + 1] = p;
    p.object = setmetatable({
        listen = function(_, fn, id) assert(type(fn) == "function" and id, "listen " .. name); p.listeners[id] = fn; end,
        stopListening = function(_, id) p.listeners[id] = nil; end,
    }, {
        __index = function(_, k) if k == "value" then return get(); end; error("no member " .. name .. "." .. tostring(k), 2); end,
        __newindex = function(_, k, v)
            if k ~= "value" or not set then error(name .. "." .. tostring(k) .. " is read-only", 2); end
            set(v); M.sync();
        end });
    return p.object;
end

function M.sync()
    for _ = 1, 5 do
        local changed = false;
        for _, p in ipairs(M.props) do
            local v = p.get();
            if v ~= p.last then
                p.last = v; changed = true;
                for _, fn in pairs(p.listeners) do fn(v); end
            end
        end
        if not changed then return; end
    end
end

function M.listenerCount()
    local n = 0;
    for _, p in ipairs(M.props) do for _ in pairs(p.listeners) do n = n + 1; end end
    return n;
end

local function call(name, fn)
    return function(...)
        M.calls[#M.calls + 1] = { name, ... };
        local r = fn and fn(...);
        M.sync();
        return r;
    end;
end

-- The model ------------------------------------------------------------------------------------
local model = { tracks = {}, clips = {}, cur = 0, playing = false, rec = 0, dub = 0, bpm = 120.0, mode = "Main Mode",
    popup = "No Popup", sx = 0, sy = 1, ox = 0, oy = 1, cols = 8, rows = 8, minY = 0, arrange = {}, selected = nil, qlinks = {}, padColour = {}, bank = 0 };
M.model = model;
local gridRows = 33;

-- A Q-Link that selects the track, as seen on a Live III: the knob position is rounded down to a
-- track and read back from it, so small clockwise turns are lost
function M.trackQLink(i, name)
    model.qlinks[i] = setmetatable({ name = name, twist = function(d)
        local n = #model.tracks;
        local position = math.max(0, math.min(127, math.ceil(model.cur * 127 / n) + d));
        model.cur = math.min(n - 1, position * n // 127);
    end }, { __index = function(_, k) if k == "value" then return model.tracks[model.cur + 1].Name; end end });
    M.sync();
end

local function clipAt(c, r) return model.clips[c .. "," .. r]; end
function M.setClip(c, r, clip) model.clips[c .. "," .. r] = clip; M.sync(); end
function M.addTrack(name, type_, colour)
    model.tracks[#model.tracks + 1] = { Name = name, Type = type_ or "Drum", Colour = 0xFF000000 | (colour or 0xFF8000),
        Mute = false, Solo = false, RecArm = false, Volume = 0.7, VolumeDB = 0.0, Pan = 0.5, Send1 = 0.0, Send2 = 0.0, Send3 = 0.0, Send4 = 0.0 };
    M.sync();
end
for i = 0, 15 do model.qlinks[i] = { name = "Param " .. i, value = 64 }; end

local function clipState(c, r)
    if c >= #model.tracks then return 0; end
    if r == 0 then return 2; end
    local clip = clipAt(c, r);
    return clip and clip.state or 1;
end

-- The MPC's step buttons: the last hit pad, one bar; the lights follow after 90 ms, each call costs 3 ms
local seq = { pad = 1, bar = 0, notes = {}, changed = -1000, shown = {}, calls = 0, selected = { 0, 1 }, bars = 2, position = 0, lane = 1, abs = 0, start = 0, quiet = "works", presses = 0, cuts = 0, odd = -1000, size = true, follow = true, shift = false };
M.seq = seq;
local function noteKey(pad, bar, step) return seq.selected[1] .. ":" .. seq.selected[2] .. ":" .. pad .. ":" .. bar .. ":" .. step; end
M.noteKey = noteKey;
local function touchSeq() seq.changed = M.now or 0; end
local function slow(fn) return function(...) assert(model.popup == "No Popup", "native call under a popup"); seq.calls = seq.calls + 1; return fn(...); end end
local function latch()
    if (M.now or 0) - seq.changed >= 90 then
        for i = 1, 16 do seq.shown[i] = seq.notes[noteKey(seq.lane, seq.bar, i)] == true; end
    end
end
M.latch = latch;
-- A press that selects a pad. Under MIDI velocity 1 it may select it without a sound ("works"), do nothing
-- ("nothing"), or only change LastHitPad ("half")
local function hit(p, v)
    seq.presses = seq.presses + 1;
    if v < 0.0039 then
        if seq.quiet == "nothing" then return; end
        seq.pad, seq.heard = p, v;
        if seq.quiet == "works" then seq.lane = p; touchSeq(); end
        return;
    end
    if model.playing then seq.cuts = seq.cuts + 1; end
    seq.pad, seq.lane, seq.heard = p, p, v; touchSeq();
end
local function turn(by)
    if seq.shift then seq.follow = by < 0; return; end
    local bar = seq.bar + by;
    if bar < 0 or bar >= seq.bars then seq.odd = M.now or 0; else seq.bar = bar; touchSeq(); end
end
local function sounding() local c = model.playing and clipAt(seq.selected[1], seq.selected[2]); return c and c.state == 4; end
local ap = {};
local function moveX(d) model.ox = math.max(0, math.min(128 - model.cols, model.ox + d)); end
local function moveY(d) model.oy = math.max(1, model.minY, math.min(gridRows - model.rows, model.oy + d)); end

local function build(device)
    local function indexed(name, n, make)
        local t = {};
        for i = 0, n - 1 do t[i] = make(i); end
        return t, name;
    end

    local function trackObject(i)
        local names, t = { "Name", "Type", "Colour", "Mute", "Solo", "RecArm", "Volume", "VolumeDB", "Pan", "Send1", "Send2", "Send3", "Send4" }, {};
        local readonly = { Type = true, VolumeDB = true, Colour = true };
        for _, n in ipairs(names) do
            t[n] = prop("track" .. i .. "." .. n, function() local tr = model.tracks[i + 1]; if tr then return tr[n]; end; return n == "Type" and "Drum" or n == "Name" and "" or 0; end,
                not readonly[n] and function(v) assert(model.tracks[i + 1], "no track " .. i); assert(type(v) == type(model.tracks[i + 1][n]), n .. " type"); model.tracks[i + 1][n] = v; end or nil);
        end
        return strict("track", t);
    end
    local normal = indexed("normalTracks", 128, trackObject);
    normal.Count = prop("Count", function() return #model.tracks; end);

    local clipProps = indexed("clipProperties", 16, function(c)
        return (indexed("col", 16, function(r)
            local function gc() return model.ox + c; end
            local function gr() return model.oy + r; end
            return strict("clip", {
                State = prop("clip.State", function() return clipState(gc(), gr()); end),
                Colour = prop("clip.Colour", function() local k = clipAt(gc(), gr()); return k and k.colour or 0; end),
                Name = prop("clip.Name", function() local k = clipAt(gc(), gr()); return k and k.name or ""; end),
                Selected = prop("clip.Selected", function() return model.selected == gc() .. "," .. gr(); end),
                IsArrangement = prop("clip.IsArrangement", function() return gr() == 0; end),
            });
        end));
    end);
    local sceneProps = indexed("sceneProperties", 16, function(r)
        local function gr() return model.oy + r; end
        local function state()
            local s = 1;
            for c = 0, #model.tracks - 1 do local k = clipAt(c, gr()); if k and k.state > s then s = k.state; end end
            return s;
        end
        return strict("scene", {
            State = prop("scene.State", state), Colour = prop("scene.Colour", function() return 0xFF20C0FF; end),
            Name = prop("scene.Name", function() return gr() == 2 and "Refrain" or ""; end),
            Selected = prop("scene.Selected", function() return false; end),
            IsArrangement = prop("scene.IsArrangement", function() return gr() == 0; end) });
    end);
    local trackProps = indexed("trackProperties", 16, function(c)
        local function t() return model.tracks[model.ox + c + 1]; end
        return strict("trackProperties", {
            Colour = prop("tp.Colour", function() return t() and t().Colour or 0; end),
            Type = prop("tp.Type", function() return "1:1:0"; end),
            Name = prop("tp.Name", function() return t() and t().Name or ""; end),
            Selected = prop("tp.Selected", function() return model.cur == model.ox + c; end),
            State = prop("tp.State", function()
                local s = t() and (model.arrange[model.ox + c] and 4 or 1) or 0;
                for r = 1, gridRows - 1 do local k = clipAt(model.ox + c, r); if k and k.state >= 3 then s = k.state; end end
                return s;
            end) });
    end);

    local function trigger(c, r)
        if clipState(c, r) >= 2 then
            for row = 1, gridRows - 1 do local k = clipAt(c, row); if k and k.state == 4 and row ~= r then k.state = 5; end end
            clipAt(c, r).state = 3; model.arrange[c] = nil;
        end
    end
    -- What the MPC does at the next launch point
    function M.launchPoint()
        for _, k in pairs(model.clips) do
            if k.state == 3 then k.state = 4; elseif k.state == 5 then k.state = 2; end
        end
        M.sync();
    end
    local function inside(c, r) assert(c >= 0 and c < model.cols and (r or 0) >= 0 and (r or 0) < model.rows, "outside the window"); end

    local aperture = strict("clipMatrixAperture", {
        clipProperties = clipProps, sceneProperties = sceneProps, trackProperties = trackProps,
        OriginX = prop("OriginX", function() return model.ox; end), OriginY = prop("OriginY", function() return model.oy; end),
        CanMoveLeft = prop("CanMoveLeft", function() return model.ox > 0; end),
        CanMoveRight = prop("CanMoveRight", function() return model.ox < 128 - model.cols; end),
        CanMoveUp = prop("CanMoveUp", function() return model.oy > model.minY; end),
        CanMoveDown = prop("CanMoveDown", function() return model.oy < gridRows - model.rows; end),
        ActiveMatrix = prop("ActiveMatrix", function() return "Normal"; end, function(v) assert(v == "Normal"); end),
        SetFollowsTUI = call("SetFollowsTUI"), SetFollowsTUIActiveMatrix = call("SetFollowsTUIActiveMatrix"),
        SetColumns = call("SetColumns", function(n) assert(n <= 16); model.cols = n; end), SetRows = call("SetRows", function(n) model.rows = n; end),
        SetMinY = call("SetMinY", function(n) model.minY = n; end), MoveToRow = call("MoveToRow", function(n) model.oy = math.max(1, n); end), MoveToColumn = call("MoveToColumn", function(n) model.ox = math.max(0, math.min(128 - model.cols, n)); end),
        SetLabel = call("SetLabel"), Show = call("Show"), Hide = call("Hide"),
        MoveLeft = call("MoveLeft", function(n) moveX(-n); end), MoveRight = call("MoveRight", function(n) moveX(n); end),
        MoveUp = call("MoveUp", function(n) moveY(-n); end), MoveDown = call("MoveDown", function(n) moveY(n); end),
        ToGlobalColumn = function(c) return model.ox + c; end, ToGlobalRow = function(r) return model.oy + r; end,
        TriggerClip = call("TriggerClip", function(c, r) inside(c, r); trigger(model.ox + c, model.oy + r); end),
        TriggerRow = call("TriggerRow", function(r) inside(0, r); for c = 0, #model.tracks - 1 do trigger(c, model.oy + r); end end),
        StopClipsOnTrack = call("StopClipsOnTrack", function(c) inside(c); for r = 1, gridRows - 1 do local k = clipAt(model.ox + c, r); if k and k.state == 4 then k.state = 5; end end end),
        SelectClip = call("SelectClip", function(c, r) inside(c, r); model.selected = (model.ox + c) .. "," .. (model.oy + r); end),
        SelectTrack = call("SelectTrack", function(c) inside(c); model.cur = model.ox + c; end),
    });

    M.map = { script = {}, scriptCC = {}, virtual = {}, qlink = {} };
    local function key(ch, n) assert(ch >= 0 and ch < 16 and n >= 0 and n < 128 and math.type(n) == "integer"); return ch * 128 + n; end
    device.mappings = strict("mappings", {
        script = strict("mappings.script", {
            AddNoteToScript = function(c, n) M.map.script[key(c, n)] = true; end, RemoveNoteToScript = function(c, n) M.map.script[key(c, n)] = nil; end,
            AddCCToScript = function(c, n) M.map.scriptCC[key(c, n)] = true; end, RemoveCCToScript = function(c, n) M.map.scriptCC[key(c, n)] = nil; end }),
        pads = strict("mappings.pads", {
            AddNoteToVirtualPad = function(c, n, p) assert(p >= 0 and p < 128); M.map.virtual[key(c, n)] = p; end,
            RemoveNoteToVirtualPad = function(c, n) M.map.virtual[key(c, n)] = nil; end }),
        controlSurface = strict("mappings.controlSurface", { qlinks = strict("mappings.qlinks", {
            AddInfiniteCCToQLink = function(c, n, q) assert(q >= 0 and q < 16); M.map.qlink[key(c, n)] = q; end,
            RemoveInfiniteCCToQLink = function(c, n) M.map.qlink[key(c, n)] = nil; end,
            SetQLinkFineAdjust = function(f) assert(type(f) == "boolean"); M.fine = f; end }) }) });
    device.midiOut = strict("midiOut", { SendMIDISysex = function(s, port) assert(port == 0); M.sent = (M.sent or 0) + 1; hw.midi("\xF0" .. s .. "\xF7"); end });
    device.timer = strict("timer", { Start = function(ms) M.interval, M.due = ms, M.now + ms; end, Stop = function() M.interval = nil; end, Now = function() return M.now; end });
    device.clipMatrixAperture = aperture;

    local q = {};
    for i = 0, 15 do
        q[i] = strict("qlink", { TargetName = prop("TargetName", function() return model.qlinks[i].name; end),
            ValueString = prop("ValueString", function() return tostring(model.qlinks[i].value); end), GetPosition = function() local v = model.qlinks[i].value; return type(v) == "number" and v or math.ceil(model.cur * 127 / #model.tracks); end });
    end
    q.GetNumQLinks = function() return 16; end;
    local virtual = {};
    for i = 0, 127 do virtual[i] = strict("virtualPad", { Colour = prop("pad.Colour", function() return model.padColour[i] or 0; end) }); end

    local function cur() return model.tracks[model.cur + 1]; end
    mpc = strict("mpc", {
        sequencer = strict("sequencer", {
            Playing = prop("Playing", function() return model.playing; end), RecordState = prop("RecordState", function() return model.rec; end),
            OverdubState = prop("OverdubState", function() return model.dub; end),
            TogglePlay = call("TogglePlay", function() model.playing = not model.playing; end), Stop = call("Stop", function() model.playing = false; model.rec, model.dub = 0, 0; end),
            JumpToBeginning = call("JumpToBeginning"), Record = call("Record", function() model.rec = model.playing and 2 or 1; end),
            Overdub = call("Overdub", function() model.dub = model.playing and 2 or 1; end), PlayheadPosition = slow(function() return math.floor(seq.position); end), GetEndOrLoop = function() return 15360; end, GetLoopStart = function() return 0; end, RecordOff = call("RecordOff", function() model.rec, model.dub = 0, 0; end) }),
        project = strict("project", { BPM = prop("BPM", function() return model.bpm; end, function(v) model.bpm = v; end) }),
        tracks = strict("tracks", { normalTracks = normal, currentTrack = strict("currentTrack", { Type = prop("cur.Type", function() local t = model.tracks[model.cur + 1]; return t and t.Type or "Drum"; end),
            Name = prop("cur.Name", function() return cur() and cur().Name or ""; end), Index = prop("cur.Index", function() return model.cur; end),
            Next = call("Next", function() model.cur = math.min(#model.tracks - 1, model.cur + 1); end), Previous = call("Previous", function() model.cur = math.max(0, model.cur - 1); end) }) }),
        engineMode = strict("engineMode", { CurrentMode = prop("CurrentMode", function() return model.mode; end), CurrentPopup = prop("CurrentPopup", function() return model.popup; end),
            RequestModeChange = call("RequestModeChange", function(m) if m == "Pad Perform" then model.popup = m; elseif m ~= "Save" then model.mode = m; end end) }),
        clipMatrixAperture = strict("mpc.clipMatrixAperture", {      -- the MPC's own view, 8 x 5
            OriginX = prop("screen.OriginX", function() return model.sx; end), OriginY = prop("screen.OriginY", function() return model.sy; end),
            MoveToColumn = call("screen.MoveToColumn", function(x) model.sx = math.max(0, math.min(120, x)); end),
            MoveToRow = call("screen.MoveToRow", function(y) model.sy = math.max(1, math.min(gridRows - 5, y)); end) }),
        commandManager = strict("commandManager", { Undo = call("Undo"), Redo = call("Redo") }),
        ui = strict("ui", { ShowTUIFeedback = call("ShowTUIFeedback"), popups = strict("popups", { CloseCurrentPopup = call("CloseCurrentPopup", function() model.popup = "No Popup"; end) }) }),
        clipMatrix = strict("clipMatrix", {
            StopAllClips = call("StopAllClips", function() for _, k in pairs(model.clips) do if k.state == 4 then k.state = 5; end end end),
            CreateClip = call("CreateClip", function(c, r) assert(not clipAt(c, r)); model.clips[c .. "," .. r] = { state = 2, colour = 0xFFFF0000, name = "" }; end),
            SelectClip = call("matrix.SelectClip", function(c, r) seq.selected = { c, r }; touchSeq(); end),
            HasClip = function(c, r) return r == 0 or clipAt(c, r) ~= nil; end, GetRows = function() return gridRows; end,
            DeleteClip = call("DeleteClip", function(c, r) model.clips[c .. "," .. r] = nil; end),
            CopyClip = call("CopyClip", function(a, b, c, d) local k = assert(clipAt(a, b)); model.clips[c .. "," .. d] = { state = 2, colour = k.colour, name = k.name }; end),
            selectedClip = strict("selectedClip", { events = strict("events", { GetSize = function()
                if not seq.size then error("Event list does not exist"); end
                local n, prefix = 0, seq.selected[1] .. ":" .. seq.selected[2] .. ":"; for k in pairs(seq.notes) do if k:sub(1, #prefix) == prefix then n = n + 1; end end; return n; end }) }),
            GetSelectedClipColumn = function() return seq.selected[1]; end, GetSelectedClipRow = function() return seq.selected[2]; end, CopyRow = call("CopyRow"), ClipIsPlaying = function(c, r) if r == 0 then return model.arrange[c] == true; end; local k = clipAt(c, r); return k ~= nil and k.state == 4; end,
            TriggerArrangeTrack = call("TriggerArrangeTrack", function(c)
                assert(c >= 0 and c < #model.tracks, "no track"); model.arrange[c] = true;
                for r = 1, gridRows - 1 do local k = clipAt(c, r); if k and k.state >= 3 then k.state = 2; end end
            end), InsertRowAndCapture = call("InsertRowAndCapture") }),
        controlSurface = strict("controlSurface", { shift = strict("shift", { Hold = function() seq.shift = true; end, Release = function() seq.shift = false; end }), qlinks = q, tapTempo = strict("tapTempo", { Press = call("tapTempo.Press") }), stepSeqNext = strict("stepSeqNext", { Press = slow(function() turn(1); end) }),
            stepSeqPrev = strict("stepSeqPrev", { Press = slow(function() turn(-1); end) }),
            stepSequencer = strict("stepSequencer", {
                Tap = slow(function(i) assert(i >= 1 and i <= 16); if not clipAt(seq.selected[1], seq.selected[2]) then return; end; local k = noteKey(seq.lane, seq.bar, i); seq.notes[k] = not seq.notes[k] or nil; touchSeq(); end),
                LightRGBColour = slow(function(i) assert(i >= 1 and i <= 16);
                    if (M.now or 0) - seq.odd < 400 then return i == 1 and "{ff0000}" or "{ffffff}"; end
                    if sounding() then
                        local at = (seq.abs - seq.start) // 240 % (seq.bars * 16);
                        if at == seq.bar * 16 + i - 1 then return "{00ff00}"; end
                    elseif seq.bar == 0 and i == 1 and (M.now or 0) // 250 % 2 == 0 then return "{00ff00}"; end
                    return seq.shown[i] and "{ff0000}" or "{ffffff}"; end) }),
            pads = strict("pads", { virtual = virtual, CurrentBank = prop("CurrentBank", function() return model.bank; end, function(v) model.bank = v; end),
                LastHitPad = slow(function() return seq.pad; end),
                PressVirtual = slow(function(p, v) assert(p >= 1 and p <= 128 and v > 0 and v <= 1); assert(model.rec + model.dub == 0 or v > 0.5, "ghost note recorded"); assert(not ({ ["Pad Mute"] = 1, ["Track Mute"] = 1, ["Clip Matrix"] = 1, ["Step Sequencer"] = 1, ["Next Sequence"] = 1 })[model.mode], "pad pressed on screen " .. model.mode); if seq.ignoreVirtual then return; end; hit(p, v); end), ReleaseVirtual = slow(function() end),
                Press = slow(function(p, v) assert(not ({ ["Pad Mute"] = 1, ["Track Mute"] = 1, ["Clip Matrix"] = 1, ["Step Sequencer"] = 1, ["Next Sequence"] = 1 })[model.mode], "pad pressed on screen " .. model.mode); if seq.deaf then return; end; hit(model.bank * 16 + p, v); end), Release = slow(function() end) }) }),
    });
end

function M.load(path)
    M.now = 0;
    oxiOneMpc = {};
    build(oxiOneMpc);
    assert(loadfile(path))();
end

-- A message from the OXI, routed as the MPC does
M.toPads, M.toQLinks, M.unmapped = {}, {}, {};
function M.receive(status, a, b)
    local ch, kind, k = status & 15, status & 0xF0, (status & 15) * 128 + a;
    if M.oldFirmware and a == 118 then b = 0; end
    if kind == 0xB0 then
        if M.map.scriptCC[k] then oxiOneMpc.HandleMIDICC(ch, a, b);
        elseif M.map.qlink[k] then
            local q, d = model.qlinks[M.map.qlink[k]], b < 64 and b or b - 128;
            if q.twist then q.twist(d); else q.value = math.max(0, math.min(127, q.value + d)); end
            M.toQLinks[#M.toQLinks + 1] = { M.map.qlink[k], d };
        else M.unmapped[#M.unmapped + 1] = { status, a, b }; end
    else
        local on = kind == 0x90 and b > 0;
        assert(not (M.map.script[k] and M.map.virtual[k]), "mapped twice");
        if M.map.script[k] then (on and oxiOneMpc.HandleMIDINoteOn or oxiOneMpc.HandleMIDINoteOff)(ch, a, b);
        elseif M.map.virtual[k] then M.toPads[#M.toPads + 1] = { on, M.map.virtual[k], b };
        else M.unmapped[#M.unmapped + 1] = { status, a, b }; end
    end
    M.sync();
end

function M.tick()
    M.now = M.now + 1;
    if seq.follow and sounding() then
        local at = math.tointeger((seq.abs - seq.start) // 3840 % seq.bars);
        if at ~= seq.bar then seq.bar = at; touchSeq(); end
    end
    latch();
    if model.playing then seq.position = (seq.position + 1.92) % 15360; seq.abs = seq.abs + 1.92; end
    if M.interval and M.now >= M.due then M.due = M.now + M.interval; local before = seq.calls; oxiOneMpc.HandleTimer(); M.sync(); M.worstTick = math.max(M.worstTick or 0, seq.calls - before); end
end
return M;
