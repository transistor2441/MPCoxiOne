-----------------------------------------------------------------------------------------------
-- oxiOneMpc.lua
--
-- OXI ONE (MK1) avec le firmware "OXI ONE MPC" comme surface de controle de la MPC (MPC 3.11).
-- Le firmware envoie ce qui est joue et affiche ce que ce script demande (voir proto.h) :
-- pour changer le role d'un bouton, il suffit donc de modifier ce fichier.
-----------------------------------------------------------------------------------------------

------------------------------------- REGLAGES A MODIFIER -------------------------------------

local settings = {
    padLevel = 45,            -- luminosite des pads, 5 a 100 % (plus = batterie qui se vide plus vite)
    buttonLevel = 1,          -- luminosite des boutons, 0 a 7
    contrast = 127,           -- luminosite de l'ecran, 0 a 127
    acceleration = 2,         -- encodeurs : 0 = aucune, 3 = forte
    launchView = true,        -- vue au demarrage : true = arrangement en haut et scenes a droite,
                              -- false = 16 pistes x 6 clips. Arranger passe de l'une a l'autre
    followScreen = true,      -- la fenetre de l'OXI et la vue Matrix de la MPC se deplacent ensemble
    selectOnLaunch = false,   -- true : lancer un clip selectionne aussi sa piste
    padVelocity = 100,        -- page Pads : velocite (Shift tenu = 127)
    showWindow = false,       -- true : cadre "OXI" sur l'ecran de la MPC. MPC 3.11.0 plante alors si le
                              -- script est recharge sans redemarrer la MPC
    readLevel = 0.01,         -- page Steps : force (0 a 1) des frappes qui choisissent un pad pour le lire
    qlinkColumns = true,      -- true : memes groupes de 4 Q-Links que la MPC ; false : par lignes
};

----------------------------------------- CONSTANTS -------------------------------------------

local deviceName = "oxiOneMpc";    -- nom du fichier, aussi l'identifiant des listeners
local scriptRevision = "1.6";
local portIndex = 0;               -- seule ligne output= du .ini

-- Protocole : garder identique a proto.h
local protocolVersion = 1;
local helloFresh = 64;
local chScript, chDirect, chButtons = 15, 14, 13;
local ccEncoder, ccHello = 16, 119;
local sysexHead = string.char(0x7D, 0x4F, 0x58);
local cmdAlive, cmdConfig, cmdPads, cmdButtons = 0x01, 0x02, 0x03, 0x04;
local cmdText, cmdBar, cmdTransport, cmdPadRoute, cmdBye = 0x05, 0x06, 0x07, 0x08, 0x09;
local solid, pulse, blink, fast = 0, 1, 2, 3;
local txtHeader, txtInfo, txtTag, txtToast, txtName, txtValue = 0, 1, 2, 3, 4, 8;
local padsPerMessage = 48;         -- 48 x 5 octets : sous la limite de 256 du firmware

local columns, clipRows = 16, 6;
local muteRow, stopRow = 6, 7;     -- lignes du bas (0 = en haut)
local encoderCount = 4;

-- button_t de controls.h
local B = {
    ARP = 0, SEQ4 = 1, LEFT = 2, END = 3, KEYBOARD = 4, SEQ3 = 5, UP = 6, INIT = 7,
    ARRANGER = 8, SEQ2 = 9, DOWN = 10, SAVE = 11, BACK = 12, SEQ1 = 13, RIGHT = 14, LOAD = 15,
    ENC1 = 16, SHIFT = 17, MOD = 18, COPY = 19, ENC2 = 20, STOP = 21, DIVISION = 22, PASTE = 23,
    ENC3 = 24, PLAY = 25, LFO = 26, UNDO = 27, ENC4 = 28, REC = 29, STEP_CHORD = 30, RANDOM = 31,
    MUTE = 32,
};
local buttonCount = 33;

-- button_led_t de leds.h (seulement celles utilisees)
local L = {
    ARRANGER = 2, KEYBOARD = 4, SHIFT = 8, STOP = 9, SEQ1 = 10, REC = 11, PLAY = 12,
    SEQ1_SEL = 16, SEQ2 = 17, SEQ2_SEL = 18, MUTE = 19, CLEAR = 25, DUPLICATE = 26, PASTE = 27, COPY = 28,
    MOD = 37, LEFT = 46, UP = 48, RIGHT = 50, DOWN = 52,
};

-- Etats des clips (api-reference.md, "Clip state values")
local stEmpty, stReady, stWillPlay, stPlaying, stWillStop = 1, 2, 3, 4, 5;
local stWillRecord, stRecording, stWillStopRecording = 6, 7, 8;
local stWillOverdub, stOverdubbing, stWillStopOverdubbing = 9, 10, 11;

local modeMain, modeMatrix, modePadMute = "Main Mode", "Clip Matrix", "Pad Mute";
local noPopup = "No Popup";

local fullArgb = 0xFFFFFF;
local off = { 0, 0, 0 };
local grey = { 26, 26, 26 };
local white = { 110, 110, 110 };
local red, dimRed = { 127, 0, 0 }, { 34, 0, 0 };
local orange, green = { 127, 50, 0 }, { 0, 127, 0 };
local yellow, dimYellow = { 127, 95, 0 }, { 34, 25, 0 };

local timerMs = 30;
local stepTimerMs = 25;            -- page Steps
local echoMs = 150;                -- apres avoir deplace la vue de la MPC : ignorer son propre echo
local settleMs = 1000;             -- apres le chargement : laisser les ports et le projet se preparer

------------------------------------- SHARED VARIABLES ----------------------------------------

local aperture = nil;
local ready, timerRunning = false, false;
local page = "clips";              -- "clips", "pads" ou "steps"
local encoderMode = "qlinks";      -- "qlinks" ou "mix"
local qlinkBank = 0;
local launchView = settings.launchView;   -- garde quand l'OXI est rebranche
local held = {};                   -- bouton -> true
local used = {};                   -- bouton tenu qui a deja servi avec un pad
local copyMode, pasteMode = "copy", "paste";
local armedHere = {};              -- piste -> true : armee par Rec + clip, a desarmer apres
local pushedAt = nil;              -- heure du dernier deplacement envoye a la vue de la MPC
local copySource = nil;            -- { clip = true, column, row } ou { row } (matrice globale)
local queuedMutes = {};            -- piste -> true, appliques en relachant Mute

local parts = {};                  -- cle -> fonction qui redessine cette partie
local padCache, buttonCache, textCache = {}, {}, {};
local barCache, transportCache, routeCache = {}, nil, nil;
local pendingPads, pendingButtons = {}, {};
local late = {};                   -- fonctions definies plus bas
local bound = {};                  -- groupe -> liste des proprietes ecoutees
local mappedQLinks = {};           -- { cc, ... }
local trackEncoders = {};          -- encodeur -> true : son Q-Link choisit la piste, le script s'en charge
local trackTargets = {};           -- noms de cibles reconnus comme choix de piste

----------------------------------------- FUNCTIONS -------------------------------------------

-- Une fonction absente ou refusee par la MPC ne doit pas arreter le reste
local function try(what, fn, ...)
    local ok, result = pcall(fn, ...);
    if not ok then
        print(deviceName .. ": " .. what .. ": " .. tostring(result));
        return nil;
    end
    return result;
end

-- Les etats peuvent etre des booleens ou des nombres, et 0 est "vrai" en Lua
local function truthy(v)
    return not (v == nil or v == false or v == 0);
end

local function clamp(v, low, high)
    if v < low then return low; end
    if v > high then return high; end
    return v;
end

local function int(v)
    return math.floor((tonumber(v) or 0) + 0.5);
end

-- Envoi vers l'OXI -----------------------------------------------------------------------------

local function send(cmd, data)
    oxiOneMpc.midiOut.SendMIDISysex(sysexHead .. string.char(cmd) .. (data or ""), portIndex);
end

-- L'ecran de l'OXI ne connait que l'ASCII : enlever les accents courants
local accents = {
    ["\u{E0}"] = "a", ["\u{E2}"] = "a", ["\u{E4}"] = "a", ["\u{E7}"] = "c", ["\u{E8}"] = "e",
    ["\u{E9}"] = "e", ["\u{EA}"] = "e", ["\u{EB}"] = "e", ["\u{EE}"] = "i", ["\u{EF}"] = "i",
    ["\u{F4}"] = "o", ["\u{F6}"] = "o", ["\u{F9}"] = "u", ["\u{FB}"] = "u", ["\u{FC}"] = "u",
    ["\u{C0}"] = "A", ["\u{C7}"] = "C", ["\u{C8}"] = "E", ["\u{C9}"] = "E", ["\u{CA}"] = "E",
    ["\u{221E}"] = "inf",
};

local function ascii(s, length)
    s = tostring(s or ""):gsub("[\xC2-\xF4][\x80-\xBF]+", function(c) return accents[c] or "?"; end);
    s = s:gsub("[^\x20-\x7E]", "?");
    return s:sub(1, length);
end

local function setText(field, s, length)
    s = ascii(s, length);
    if textCache[field] ~= s then
        textCache[field] = s;
        send(cmdText, string.char(field) .. s);
    end
end

local function toast(s)
    send(cmdText, string.char(txtToast) .. ascii(s, 25));
end

local function setPad(column, row, colour, mode)
    local note = row * columns + column;
    local spec = string.char(note, mode or solid, colour[1], colour[2], colour[3]);
    if padCache[note] ~= spec then
        padCache[note] = spec;
        pendingPads[#pendingPads + 1] = spec;
    end
end

-- mode : 0 eteint, 1 allume, 2 clignote, 3 clignote vite ; ou un booleen
local function setButton(led, mode)
    if type(mode) == "boolean" then mode = mode and 1 or 0; end
    if buttonCache[led] ~= mode then
        buttonCache[led] = mode;
        pendingButtons[#pendingButtons + 1] = string.char(led, mode);
    end
end

local function flush()
    for first = 1, #pendingPads, padsPerMessage do
        send(cmdPads, table.concat(pendingPads, "", first, math.min(first + padsPerMessage - 1, #pendingPads)));
    end
    if #pendingButtons > 0 then
        send(cmdButtons, table.concat(pendingButtons));
    end
    pendingPads, pendingButtons = {}, {};
end

-- Dessin differe : les listeners notent la partie a redessiner, le timer dessine tout ensemble --

local function wake()
    if not timerRunning then
        timerRunning = true;
        oxiOneMpc.timer.Start(page == "steps" and stepTimerMs or timerMs);
    end
end

local function mark(key, fn)
    parts[key] = fn;
    wake();
end

local function unbind(group)
    for _, property in ipairs(bound[group] or {}) do
        try("stopListening", function() property:stopListening(deviceName); end);
    end
    bound[group] = {};
end

local function bind(group, property, key, fn)
    if property == nil then return; end
    property:listen(function() mark(key, fn); end, deviceName);
    local list = bound[group];
    list[#list + 1] = property;
end

-- Pistes et couleurs ---------------------------------------------------------------------------

local function trackCount()
    return mpc.tracks.normalTracks.Count.value;
end

local function gridColumns()
    return launchView and columns - 1 or columns;
end

-- Vue Lancement : la ligne du haut est l'arrangement, les clips commencent une ligne plus bas
local function clipTop()
    return launchView and 1 or 0;
end

local function visibleRows()
    return clipRows - clipTop();
end

local function trackIndexAt(column)
    if column >= gridColumns() then return nil; end
    local index = aperture.OriginX.value + column;
    if index < 0 or index >= trackCount() then return nil; end
    return index;
end

local function trackAt(column)
    local index = trackIndexAt(column);
    if index == nil then return nil; end
    return mpc.tracks.normalTracks[index], index;
end

local function currentTrack()
    local index = mpc.tracks.currentTrack.Index.value;
    if index < 0 or index >= trackCount() then return nil; end
    return mpc.tracks.normalTracks[index], index;
end

-- Couleur ARGB de la MPC -> 7 bits, avec un facteur de luminosite
local function colourOf(argb, scale)
    local c = int(argb) & fullArgb;
    if c == 0 then c = 0x808080; end
    return {
        clamp(math.floor(((c >> 16) & 0xFF) / 2 * scale), 0, 127),
        clamp(math.floor(((c >> 8) & 0xFF) / 2 * scale), 0, 127),
        clamp(math.floor((c & 0xFF) / 2 * scale), 0, 127),
    };
end

-- Clip ou scene : couleur et animation
local function slotLook(slot, ready_)
    local state = slot.State.value;
    if state == stPlaying then return colourOf(slot.Colour.value, 1), pulse; end
    if state == stWillPlay then return green, fast; end
    if state == stWillStop then return colourOf(slot.Colour.value, 1), fast; end
    if state == stRecording then return red, pulse; end
    if state == stWillRecord or state == stWillStopRecording then return red, fast; end
    if state == stOverdubbing then return orange, pulse; end
    if state == stWillOverdub or state == stWillStopOverdubbing then return orange, fast; end
    if state == stReady then
        return colourOf(slot.Colour.value, slot.Selected.value and 0.75 or ready_), solid;
    end
    if state == stEmpty and slot.Selected.value then return grey, solid; end
    return off, solid;
end

-- Page Clips -----------------------------------------------------------------------------------

local function paintClip(column, row)
    if page ~= "clips" or column >= gridColumns() then return; end
    local clip = aperture.clipProperties[column][row];
    if clip.IsArrangement.value then
        setPad(column, row + clipTop(), off);
        return;
    end
    local colour, mode = slotLook(clip, 0.45);
    if copySource ~= nil and copySource.clip and copySource.column == aperture.OriginX.value + column
        and copySource.row == aperture.OriginY.value + row then
        colour, mode = white, blink;
    end
    setPad(column, row + clipTop(), colour, mode);
end

local function paintScene(row)
    if page ~= "clips" or not launchView then return; end
    local scene = aperture.sceneProperties[row];
    if scene.IsArrangement.value then
        setPad(columns - 1, row + clipTop(), off);
        return;
    end
    local colour, mode = slotLook(scene, 0.7);
    if colour == off then colour = grey; end
    if copySource ~= nil and not copySource.clip and copySource.row == aperture.OriginY.value + row then
        colour, mode = white, blink;
    end
    setPad(columns - 1, row + clipTop(), colour, mode);
end

-- Ligne Arrangement. Aucune propriete ne donne son etat : ClipIsPlaying sur la ligne 0 de la
-- matrice est lu quand l'etat de la piste change.
local arrangeDim = { 48, 48, 48 };

local function paintArrange(column)
    if page ~= "clips" or not launchView then return; end
    if column >= gridColumns() then
        setPad(column, 0, white);              -- toutes les pistes
        return;
    end
    local track, index = trackAt(column);
    if track == nil then
        setPad(column, 0, off);
    elseif truthy(try("arrangement", mpc.clipMatrix.ClipIsPlaying, index, 0)) then
        setPad(column, 0, colourOf(track.Colour.value, 1), pulse);
    else
        setPad(column, 0, arrangeDim);
    end
end

-- Les deux lignes du bas changent de role avec Mute et Shift tenus
local function paintTrack(column)
    if page ~= "clips" then return; end
    if column >= gridColumns() then
        setPad(column, muteRow, grey);         -- tout demuter
        setPad(column, stopRow, dimRed);       -- tout arreter
        return;
    end
    local track, index = trackAt(column);
    if track == nil then
        setPad(column, muteRow, off);
        setPad(column, stopRow, off);
        return;
    end
    local muted = truthy(track.Mute.value);

    if held[B.SHIFT] then
        local selected = mpc.tracks.currentTrack.Index.value == index;
        setPad(column, muteRow, selected and white or colourOf(track.Colour.value, 0.4));
        setPad(column, stopRow, truthy(track.RecArm.value) and red or dimRed);
        return;
    end
    if queuedMutes[index] then
        setPad(column, muteRow, muted and colourOf(track.Colour.value, 1) or white, fast);
    else
        setPad(column, muteRow, colourOf(track.Colour.value, muted and 0.2 or 0.8));
    end
    if held[B.MUTE] then
        setPad(column, stopRow, truthy(track.Solo.value) and yellow or dimYellow);
        return;
    end
    local state = aperture.trackProperties[column].State.value;
    if state == stWillStop then
        setPad(column, stopRow, red, fast);
    elseif state >= stWillPlay then
        setPad(column, stopRow, { 80, 0, 0 });
    else
        setPad(column, stopRow, { 14, 14, 14 });
    end
end

-- Page Pads : les 128 pads de la MPC, banques A-D en bas et E-H en haut ------------------------

local function virtualPad(column, row)
    local bank = (row < 4 and 4 or 0) + column // 4;
    return bank * 16 + (3 - row % 4) * 4 + column % 4;
end

local function paintVirtual(column, row)
    if page ~= "pads" then return; end
    local argb = int(mpc.controlSurface.pads.virtual[virtualPad(column, row)].Colour.value) & fullArgb;
    setPad(column, row, argb == 0 and off or colourOf(argb, 0.7));
end

-- Page Steps ------------------------------------------------------------------------------------
--
-- Un script ne peut pas lire les notes d'un clip. Mais les 16 boutons de steps de la MPC montrent
-- celles d'un pad (le dernier frappe) sur une mesure, et leurs lumieres se lisent. La page balaie
-- donc 8 pads : une frappe presque muette choisit le pad, puis les 16 lumieres sont lues.
-- Merci a drj-io/MPC-Control et sd88me/MPC-ForceLink, qui ont mesure tout cela sur une Live III :
-- une lecture prend 2 a 3 ms, les lumieres suivent en moins de 100 ms, et la lumiere verte est
-- la tete de lecture, note ou pas.

local steps = {
    lanes = 8, count = 16,
    first = 0,             -- premier pad affiche (0 = A01), en bas
    bar = 0,               -- mesure affichee
    mpcBar = 0,            -- mesure que montrent les boutons de la MPC, comptee depuis la mesure 1
    lane = nil,            -- pad que montrent les boutons de la MPC (0-127)
    home = nil,            -- pad choisi avant le balayage, a rendre a la fin
    key = nil,             -- clip et piste affiches
    cache = {},            -- cle -> pad * 1000 + mesure -> { [1..16] = true / false / nil si inconnu }
    jobs = {},             -- travaux dans l'ordre : home, tap, read, back
    waitUntil = nil,       -- les lumieres ne sont pas encore a jour avant cette heure
    ticks = 0, cursor = 0, playColumn = nil,
    pressesHome = 16,      -- Prev jusqu'a la mesure 1, a coup sur
    settleLane = 100, settleTap = 50, settleBar = 80, settleHome = 500,       -- ms
    readsPerTick = 6, greenTries = 10,
};

local emptyBeat, emptyStep, unsure = { 34, 34, 34 }, { 10, 10, 10 }, { 40, 30, 0 };
local laneBeat, laneStep = { 24, 24, 60 }, { 10, 10, 36 };

function steps.now()
    return oxiOneMpc.timer.Now() & 0xFFFFFFFF;
end

function steps.wait(ms)
    steps.waitUntil = (steps.now() + ms) & 0xFFFFFFFF;
end

function steps.waiting()
    if steps.waitUntil == nil then return false; end
    local left = (steps.waitUntil - steps.now()) & 0xFFFFFFFF;
    if left == 0 or left > 0x7FFFFFFF then
        steps.waitUntil = nil;
        return false;
    end
    return true;
end

function steps.padName(pad)
    return string.char(65 + pad // 16) .. string.format("%02d", pad % 16 + 1);
end

-- Les 16 steps connus d'un pad sur une mesure
function steps.row(pad, bar)
    local clip = steps.cache[steps.key];
    if clip == nil then
        clip = {};
        steps.cache[steps.key] = clip;
    end
    local id = pad * 1000 + bar;
    if clip[id] == nil then clip[id] = {}; end
    return clip[id];
end

function steps.shown(pad)
    return pad >= steps.first and pad < steps.first + steps.lanes;
end

function steps.paintCell(pad, step)
    if page ~= "steps" or not steps.shown(pad) or steps.key == nil then return; end
    local state = steps.row(pad, steps.bar)[step];
    local playing = steps.playColumn == step;
    local colour;
    if state == true then
        local argb = int(mpc.controlSurface.pads.virtual[pad].Colour.value) & fullArgb;
        local track = currentTrack();
        if argb == 0 and track ~= nil then argb = track.Colour.value; end
        colour = playing and steps.live and white or colourOf(argb, 0.9);
    elseif state == "?" then
        colour = unsure;
    elseif state == nil then
        colour = off;
    elseif playing then
        colour = steps.live and { 60, 60, 60 } or { 20, 20, 20 };
    elseif pad == steps.lane then
        colour = step % 4 == 1 and laneBeat or laneStep;
    else
        colour = step % 4 == 1 and emptyBeat or emptyStep;
    end
    setPad(step - 1, steps.lanes - 1 - (pad - steps.first), colour);
end

function steps.paint()
    for pad = steps.first, steps.first + steps.lanes - 1 do
        for step = 1, steps.count do steps.paintCell(pad, step); end
    end
end

function steps.paintLane(pad)
    if pad == nil then return; end
    for step = 1, steps.count do steps.paintCell(pad, step); end
end

function steps.recording()
    return truthy(mpc.sequencer.RecordState.value) or truthy(mpc.sequencer.OverdubState.value);
end

-- Ailleurs que sur ces ecrans, une frappe de pad peut couper un son ou lancer un clip
function steps.safeScreen()
    local mode = mpc.engineMode.CurrentMode.value;
    return mode == modeMain or mode == "Grid View";
end

function steps.selectedKey()
    local matrix = mpc.clipMatrix;
    return table.concat({ mpc.tracks.currentTrack.Index.value, int(matrix.GetSelectedClipColumn()),
        int(matrix.GetSelectedClipRow()) }, ":");
end

-- Montrer un pad sur les boutons de steps de la MPC. Rend true quand c'est fait.
function steps.ensureLane(pad, settle)
    if steps.lane == pad then return true; end
    if steps.recording() or not steps.safeScreen() then return nil; end     -- la frappe serait enregistree
    local pads = mpc.controlSurface.pads;
    pads.PressVirtual(pad + 1, settings.readLevel);
    pads.ReleaseVirtual(pad + 1);
    local before = steps.lane;
    steps.lane = pad;
    steps.wait(settle);
    steps.paintLane(before);
    steps.paintLane(pad);
    mark("header", late.paintHeader);
    return false;
end

function steps.ensureBar(bar)
    if steps.mpcBar == bar then return true; end
    local forward = bar > steps.mpcBar;
    mpc.controlSurface[forward and "stepSeqNext" or "stepSeqPrev"].Press();
    steps.mpcBar = steps.mpcBar + (forward and 1 or -1);
    steps.wait(steps.settleBar);
    return false;
end

-- La lumiere du step : true = note, false = vide, nil = verte (tete de lecture, note ou pas)
function steps.light(step)
    local hex = tostring(mpc.controlSurface.stepSequencer.LightRGBColour(step)):lower():match("%x%x%x%x%x%x");
    if hex == "00ff00" then
        steps.greenAt = steps.ticks;
        return nil;
    end
    return hex ~= nil and hex ~= "ffffff" and hex ~= "000000";
end

function steps.read(pad, bar, step)
    local light = steps.light(step);
    local row = steps.row(pad, bar);
    if light == nil then return false; end
    if row[step] ~= light then
        row[step] = light;
        if bar == steps.bar then steps.paintCell(pad, step); end
    end
    return true;
end

-- Balayer les 8 pads affiches, celui deja choisi d'abord ; les frappes deja demandees restent
function steps.scan()
    local jobs = {};
    for _, job in ipairs(steps.jobs) do
        if job.kind == "tap" or job.kind == "home" then jobs[#jobs + 1] = job; end
    end
    if steps.home == nil then steps.home = steps.lane; end
    if steps.lane ~= nil and steps.shown(steps.lane) then
        jobs[#jobs + 1] = { kind = "read", pad = steps.lane, bar = steps.bar };
    end
    for pad = steps.first, steps.first + steps.lanes - 1 do
        if pad ~= steps.lane then jobs[#jobs + 1] = { kind = "read", pad = pad, bar = steps.bar }; end
    end
    jobs[#jobs + 1] = { kind = "back" };
    steps.jobs = jobs;
    wake();
end

function steps.goHome()
    table.insert(steps.jobs, 1, { kind = "home", left = steps.pressesHome });
end

function steps.runRead(job)
    if job.todo == nil then
        job.todo, job.tries = {}, 0;
        for step = 1, steps.count do job.todo[step] = step; end
    end
    local left = {};
    for i, step in ipairs(job.todo) do
        if i > steps.readsPerTick then
            left[#left + 1] = step;
        elseif not steps.read(job.pad, job.bar, step) then
            job.green = job.green or {};
            job.green[#job.green + 1] = step;      -- la tete de lecture est dessus : y revenir
        end
    end
    if #left == 0 and job.green ~= nil then
        job.tries = job.tries + 1;
        if job.tries <= steps.greenTries then
            left, job.green = job.green, nil;
        else
            local row = steps.row(job.pad, job.bar);
            for _, step in ipairs(job.green) do
                if row[step] == nil then row[step] = "?"; end
                if job.bar == steps.bar then steps.paintCell(job.pad, step); end
            end
        end
    end
    job.todo = left;
    return #left == 0;
end

function steps.onPad(pad)
    return int(mpc.controlSurface.pads.LastHitPad()) == pad + 1;
end

function steps.giveUp(job, why)
    table.remove(steps.jobs, 1);
    if job.kind == "tap" then                      -- rien n'a ete ecrit
        steps.row(job.pad, job.bar)[job.step] = nil;
        steps.paintCell(job.pad, job.step);
        toast(why);
    elseif not steps.warned then
        toast(why);
        steps.warned = true;
    end
end

-- Une action par passage ; rend true tant qu'il y a du travail
function steps.runJob()
    local job = steps.jobs[1];
    if job == nil then return false; end
    if steps.waiting() then return true; end
    if job.kind == "home" then
        if job.left > 0 then
            for _ = 1, math.min(4, job.left) do mpc.controlSurface.stepSeqPrev.Press(); end
            job.left = job.left - 4;
            return true;
        end
        steps.mpcBar = 0;
        steps.wait(steps.settleHome);
        table.remove(steps.jobs, 1);
        return true;
    end
    if job.kind == "back" then
        table.remove(steps.jobs, 1);
        if steps.home ~= nil then steps.ensureLane(steps.home, steps.settleLane); end
        steps.home = nil;
        steps.compareBars();
        return true;
    end
    local lane = steps.ensureLane(job.pad, job.kind == "tap" and steps.settleTap or steps.settleLane);
    if lane == nil then
        steps.giveUp(job, steps.recording() and "Stop Rec pour lire" or "MPC: ecran Main ou Grid");
        return true;
    end
    if not lane or not steps.ensureBar(job.bar) then return true; end
    -- Lire ou ecrire sur un autre pad que prevu serait pire que ne rien faire
    if (job.kind == "tap" or job.todo == nil) and not steps.onPad(job.pad) then
        if job.retried or steps.recording() or not steps.safeScreen() then
            steps.lane = nil;
            steps.giveUp(job, "Pad " .. steps.padName(job.pad) .. " non choisi");
            return true;
        end
        job.retried = true;                        -- deuxieme essai, par la banque
        local pads = mpc.controlSurface.pads;
        pads.CurrentBank.value = job.pad // 16;
        pads.Press(job.pad % 16 + 1, settings.readLevel);
        pads.Release(job.pad % 16 + 1);
        steps.wait(steps.settleLane);
        return true;
    end
    if job.kind == "tap" then
        table.remove(steps.jobs, 1);
        mpc.controlSurface.stepSequencer.Tap(job.step);
        steps.check = { pad = job.pad, bar = job.bar, step = job.step, at = steps.ticks + 6 };
        steps.home = nil;                          -- le pad edite reste choisi
        steps.wait(10);
        return true;
    end
    if steps.runRead(job) then
        table.remove(steps.jobs, 1);
        if not steps.onPad(job.pad) then           -- un pad joue sur la MPC pendant la lecture
            steps.lane = nil;
            if not job.again then
                table.insert(steps.jobs, 1, { kind = "read", pad = job.pad, bar = job.bar, again = true });
            end
        end
    end
    return true;
end

-- Next ne fait rien sur la derniere mesure du clip, et rien ne le dit au script
function steps.compareBars()
    if steps.bar == 0 or steps.compared == steps.bar then return; end
    steps.compared = steps.bar;
    local notes = 0;
    for pad = steps.first, steps.first + steps.lanes - 1 do
        local here, before = steps.row(pad, steps.bar), steps.row(pad, steps.bar - 1);
        for step = 1, steps.count do
            if here[step] ~= before[step] then return; end
            if here[step] == true then notes = notes + 1; end
        end
    end
    if notes > 0 then toast("Pareil que mes. " .. steps.bar .. ": fin ?"); end
end

function steps.reset(key)
    steps.key = key;
    steps.jobs, steps.check, steps.home, steps.compared = {}, nil, nil, nil;
    steps.bar = 0;
    steps.warned = false;
    steps.goHome();
    steps.scan();
    mark("header", late.paintHeader);
    mark("buttons", late.paintButtons);
    steps.paint();
end

-- Ce qui a pu changer sur la MPC : autre clip, autre piste, autre pad frappe
function steps.follow()
    local key = steps.selectedKey();
    if key ~= steps.key then
        steps.lane = nil;
        steps.reset(key);
        return;
    end
    if #steps.jobs > 0 or steps.check ~= nil then return; end
    local hit = int(mpc.controlSurface.pads.LastHitPad()) - 1;
    if hit >= 0 and hit ~= steps.lane then
        local before = steps.lane;
        steps.lane = hit;
        steps.paintLane(before);
        steps.paintLane(hit);
        mark("header", late.paintHeader);
        if steps.shown(hit) then steps.jobs = { { kind = "read", pad = hit, bar = steps.bar } }; end
    end
end

function steps.playhead()
    local column = nil;
    if truthy(mpc.sequencer.Playing.value) then
        column = int(mpc.sequencer.PlayheadPosition()) // 240 % steps.count + 1;
    end
    -- Verte vue il y a moins de 2 s : le clip joue bien la mesure affichee ; sinon, tete attenuee
    local live = steps.greenAt ~= nil and steps.ticks - steps.greenAt < 80 and steps.mpcBar == steps.bar;
    if column == steps.playColumn and live == steps.live then return; end
    steps.live = live;
    local before = steps.playColumn;
    steps.playColumn = column;
    for pad = steps.first, steps.first + steps.lanes - 1 do
        if before ~= nil then steps.paintCell(pad, before); end
        if column ~= nil then steps.paintCell(pad, column); end
    end
end

function steps.tick()
    -- Avec une fenetre ouverte sur la MPC, ces appels peuvent la faire planter
    if mpc.engineMode.CurrentPopup.value ~= noPopup then return; end
    steps.ticks = steps.ticks + 1;
    if steps.ticks % 2 == 0 then steps.playhead(); end
    if steps.ticks % 12 == 0 then steps.follow(); end
    local check = steps.check;
    if #steps.jobs == 0 and check ~= nil and steps.ticks >= check.at then
        if check.pad ~= steps.lane or check.bar ~= steps.mpcBar or steps.read(check.pad, check.bar, check.step)
            or steps.ticks > check.at + 20 then
            steps.check = nil;
        end
        return;
    end
    if steps.runJob() then return; end
    -- Au repos : relire le pad choisi, un step a la fois
    if steps.ticks % 4 == 0 and steps.lane ~= nil and steps.shown(steps.lane) and steps.mpcBar == steps.bar then
        if steps.playColumn ~= nil and steps.ticks % 8 == 0 then
            steps.read(steps.lane, steps.bar, steps.playColumn);
            return;
        end
        steps.cursor = steps.cursor % steps.count + 1;
        steps.read(steps.lane, steps.bar, steps.cursor);
    end
end

function steps.press(column, line)
    if mpc.engineMode.CurrentPopup.value ~= noPopup then
        toast("Ferme d'abord la fenetre");
        return;
    end
    local pad, step = steps.first + steps.lanes - 1 - line, column + 1;
    if held[B.SHIFT] then
        -- Ecouter et choisir ce pad
        if not steps.safeScreen() then
            toast("MPC: ecran Main ou Grid");
            return;
        end
        local pads = mpc.controlSurface.pads;
        pads.PressVirtual(pad + 1, settings.padVelocity / 127);
        pads.ReleaseVirtual(pad + 1);
        local before = steps.lane;
        steps.lane, steps.home = pad, nil;
        steps.wait(steps.settleLane);
        steps.paintLane(before);
        steps.paintLane(pad);
        table.insert(steps.jobs, 1, { kind = "read", pad = pad, bar = steps.bar });
        mark("header", late.paintHeader);
        return;
    end
    if steps.recording() and pad ~= steps.lane then
        toast("Rec: ce pad seulement");
        return;
    end
    -- Montrer tout de suite ; la lumiere de la MPC confirme juste apres
    local row = steps.row(pad, steps.bar);
    row[step] = row[step] ~= true;
    steps.paintCell(pad, step);
    local at = 1;
    while steps.jobs[at] ~= nil and (steps.jobs[at].kind == "tap" or steps.jobs[at].kind == "home") do at = at + 1; end
    table.insert(steps.jobs, at, { kind = "tap", pad = pad, bar = steps.bar, step = step });
    if #steps.jobs == 1 then steps.runJob(); end
    wake();
end

function steps.move(direction)
    if direction == "LEFT" or direction == "RIGHT" then
        if direction == "LEFT" and steps.bar == 0 then
            steps.reset(steps.key);                -- recaler sur la mesure 1
            return;
        end
        steps.bar = steps.bar + (direction == "RIGHT" and 1 or -1);
    else
        local by = held[B.SHIFT] and 16 or steps.lanes;
        steps.first = clamp(steps.first + (direction == "UP" and by or -by), 0, 128 - steps.lanes);
    end
    steps.paint();
    steps.scan();
    mark("header", late.paintHeader);
    mark("buttons", late.paintButtons);
end

function steps.enter()
    steps.playColumn, steps.waitUntil, steps.greenAt, steps.live = nil, nil, nil, nil;
    steps.screen = nil;
    if not steps.safeScreen() and mpc.engineMode.CurrentPopup.value == noPopup then
        steps.screen = mpc.engineMode.CurrentMode.value;       -- rendu en quittant la page
        mpc.engineMode.RequestModeChange(modeMain);
        steps.wait(150);
    end
    local matrix = mpc.clipMatrix;
    local x, y = int(matrix.GetSelectedClipColumn()), int(matrix.GetSelectedClipRow());
    if x >= 0 and y > 0 and not matrix.HasClip(x, y) then toast("Shift + pad cree un clip"); end
    steps.lane = int(mpc.controlSurface.pads.LastHitPad()) - 1;
    if steps.lane < 0 then steps.lane = nil; end
    if steps.lane ~= nil then steps.first = steps.lane // steps.lanes * steps.lanes; end
    steps.reset(steps.selectedKey());
end

function steps.leave()
    if steps.home ~= nil and steps.home ~= steps.lane and not steps.recording() then
        try("pad", steps.ensureLane, steps.home, 0);
    end
    steps.jobs, steps.check, steps.home = {}, nil, nil;
    if steps.screen ~= nil and mpc.engineMode.CurrentMode.value == modeMain
        and mpc.engineMode.CurrentPopup.value == noPopup then
        mpc.engineMode.RequestModeChange(steps.screen);
    end
    steps.screen = nil;
end

-- Ecran et boutons -----------------------------------------------------------------------------

local function paintHeader()
    if page == "pads" then
        setText(txtHeader, mpc.engineMode.CurrentMode.value == modePadMute and "PADS: MUTES" or "PADS A-H", 16);
    elseif page == "steps" then
        setText(txtHeader, string.format("STEPS M%d %s-%s", steps.bar + 1, steps.padName(steps.first),
            steps.padName(steps.first + steps.lanes - 1)), 17);
    else
        local x, y = aperture.OriginX.value, aperture.OriginY.value;
        setText(txtHeader, string.format(launchView and "P%d-%d A L%d-%d" or "P%d-%d L%d-%d",
            x + 1, x + gridColumns(), y, y + visibleRows() - 1), 16);
    end
    setText(txtInfo, mpc.tracks.currentTrack.Name.value, 21);
    local tag = encoderMode == "mix" and "MIX" or "Q" .. (qlinkBank + 1);
    if page == "steps" then tag = steps.lane ~= nil and steps.padName(steps.lane) or "-"; end
    setText(txtTag, tag, 3);
end
late.paintHeader = paintHeader;

local function paintTransport()
    local record = math.max(int(mpc.sequencer.RecordState.value), int(mpc.sequencer.OverdubState.value));
    local bpm = clamp(int(mpc.project.BPM.value * 10), 0, 9999);
    local spec = string.char(truthy(mpc.sequencer.Playing.value) and 1 or 0, clamp(record, 0, 2), bpm >> 7, bpm & 0x7F);
    if spec ~= transportCache then
        transportCache = spec;
        send(cmdTransport, spec);
    end
end

local function paintButtons()
    local playing = truthy(mpc.sequencer.Playing.value);
    local record = math.max(int(mpc.sequencer.RecordState.value), int(mpc.sequencer.OverdubState.value));
    local clips, stepping = page == "clips", page == "steps";
    setButton(L.PLAY, playing);
    setButton(L.STOP, not playing);
    setButton(L.REC, record >= 2 and 1 or record == 1 and 3 or 0);
    setButton(L.SEQ1, clips);
    setButton(L.SEQ1_SEL, clips);
    setButton(L.SEQ2, stepping);
    setButton(L.SEQ2_SEL, stepping);
    setButton(L.KEYBOARD, page == "pads");
    setButton(L.ARRANGER, clips and launchView);
    setButton(L.MOD, encoderMode == "mix");
    setButton(L.SHIFT, held[B.SHIFT] == true);
    setButton(L.MUTE, held[B.MUTE] == true or (not clips and mpc.engineMode.CurrentMode.value == modePadMute));
    setButton(L.COPY, held[B.COPY] and copyMode == "copy" or copySource ~= nil and 2 or false);
    setButton(L.DUPLICATE, held[B.COPY] == true and copyMode == "duplicate");
    setButton(L.PASTE, held[B.PASTE] == true and pasteMode == "paste");
    setButton(L.CLEAR, held[B.PASTE] == true and pasteMode == "clear");
    if stepping then
        setButton(L.UP, steps.first + steps.lanes < 128);
        setButton(L.DOWN, steps.first > 0);
        setButton(L.LEFT, steps.bar > 0);
        setButton(L.RIGHT, true);
        return;
    end
    setButton(L.UP, clips and truthy(aperture.CanMoveUp.value));
    setButton(L.DOWN, clips and truthy(aperture.CanMoveDown.value));
    setButton(L.LEFT, not clips or truthy(aperture.CanMoveLeft.value));
    setButton(L.RIGHT, not clips or aperture.OriginX.value + gridColumns() < trackCount());
end
late.paintButtons = paintButtons;

-- Encodeurs ------------------------------------------------------------------------------------

-- La MPC numerote ses Q-Links depuis le bas : la premiere colonne de 4 est 12, 8, 4, 0
local function qlinkIndex(encoder)
    if mpc.controlSurface.qlinks.GetNumQLinks() < 16 then
        return qlinkBank * 4 + encoder;
    end
    if settings.qlinkColumns then
        return 12 - 4 * encoder + qlinkBank;
    end
    return 12 - 4 * qlinkBank + encoder;
end

-- Un Q-Link qui choisit la piste arrondit vers le bas : un cran a droite se perd, un cran a gauche
-- passe. On le reconnait a son nom, ou a son nom et a sa valeur, qui est le nom de la piste.
local trackNames = { ["track"] = true, ["current track"] = true, ["selected track"] = true,
    ["track select"] = true, ["select track"] = true, ["track selection"] = true };

local function selectsTrack(q)
    local target = q.TargetName.value or "";
    if trackTargets[target] then return true; end
    local name, value, track = target:lower(), q.ValueString.value or "", mpc.tracks.currentTrack.Name.value or "";
    if trackNames[name] or (name:find("track", 1, true) and track ~= "" and value:find(track, 1, true)) then
        trackTargets[target] = true;
        return true;
    end
    return false;
end

local mixNames = { "Volume", "Pan", "Send 1", "Send 2" };
local mixProperties = { "Volume", "Pan", "Send1", "Send2" };

local function mixText(encoder, track)
    local value = track[mixProperties[encoder + 1]].value;
    if encoder == 0 then
        local db = track.VolumeDB.value;
        return db <= -100 and "-inf dB" or string.format("%.1f dB", db);
    elseif encoder == 1 then
        local pan = int((value - 0.5) * 100);
        return pan == 0 and "Centre" or pan < 0 and "G " .. -pan or "D " .. pan;
    end
    return int(value * 100) .. " %";
end

local function setBar(encoder, value)
    value = clamp(int(value), 0, 127);
    if barCache[encoder] ~= value then
        barCache[encoder] = value;
        send(cmdBar, string.char(encoder, value));
    end
end

local function paintEncoder(encoder)
    local name, value, bar = "", "", 0;
    if encoderMode == "mix" then
        local track = currentTrack();
        if track ~= nil then
            name, value = mixNames[encoder + 1], mixText(encoder, track);
            bar = track[mixProperties[encoder + 1]].value * 127;
        end
    else
        local index = qlinkIndex(encoder);
        if index < mpc.controlSurface.qlinks.GetNumQLinks() then
            local q = mpc.controlSurface.qlinks[index];
            name, value = q.TargetName.value, q.ValueString.value;
            if name ~= "" then bar = q.GetPosition(); end
            if selectsTrack(q) ~= (trackEncoders[encoder] == true) then late.routeEncoders(true); end
        end
    end
    setText(txtName + encoder, name, 12);
    setText(txtValue + encoder, value, 12);
    setBar(encoder, bar);
end

local function paintEncoders()
    for encoder = 0, encoderCount - 1 do
        try("encoder", paintEncoder, encoder);
    end
end

-- Q-Links : la MPC recoit les CC directement (latence minimale). Mixer : le script s'en occupe.
local function routeEncoders(on)
    local qlinks = oxiOneMpc.mappings.controlSurface.qlinks;
    for _, cc in ipairs(mappedQLinks) do
        qlinks.RemoveInfiniteCCToQLink(chScript, cc);
    end
    mappedQLinks, trackEncoders = {}, {};
    for encoder = 0, encoderCount - 1 do
        oxiOneMpc.mappings.script.RemoveCCToScript(chScript, ccEncoder + encoder);
    end
    if not on then return; end
    local count = mpc.controlSurface.qlinks.GetNumQLinks();
    for encoder = 0, encoderCount - 1 do
        local cc, index = ccEncoder + encoder, qlinkIndex(encoder);
        if encoderMode == "qlinks" and index < count and selectsTrack(mpc.controlSurface.qlinks[index]) then
            trackEncoders[encoder] = true;
            oxiOneMpc.mappings.script.AddCCToScript(chScript, cc);
        elseif encoderMode == "qlinks" and index < count then
            qlinks.AddInfiniteCCToQLink(chScript, cc, index);
            mappedQLinks[#mappedQLinks + 1] = cc;
        else
            oxiOneMpc.mappings.script.AddCCToScript(chScript, cc);
        end
    end
end

late.routeEncoders = routeEncoders;

local function bindEncoders()
    unbind("encoders");
    for encoder = 0, encoderCount - 1 do
        local key, fn = "encoder" .. encoder, function() try("encoder", paintEncoder, encoder); end;
        if encoderMode == "mix" then
            local track = currentTrack();
            if track ~= nil then
                bind("encoders", track[mixProperties[encoder + 1]], key, fn);
                if encoder == 0 then bind("encoders", track.VolumeDB, key, fn); end
            end
        else
            local index = qlinkIndex(encoder);
            if index < mpc.controlSurface.qlinks.GetNumQLinks() then
                local q = mpc.controlSurface.qlinks[index];
                bind("encoders", q.TargetName, key, fn);
                bind("encoders", q.ValueString, key, fn);
            end
        end
    end
    mark("encoders", paintEncoders);
end

local function turnMix(encoder, steps)
    local track = currentTrack();
    if track == nil then return; end
    local property = track[mixProperties[encoder + 1]];
    local v = clamp(property.value + steps / 127, 0, 1);
    if encoder == 1 and math.abs(v - 0.5) < 0.004 then v = 0.5; end
    property.value = v;
end

-- Listeners ------------------------------------------------------------------------------------

local function paintGrid()
    if page == "pads" then
        for column = 0, columns - 1 do
            for row = 0, 7 do paintVirtual(column, row); end
        end
        return;
    elseif page == "steps" then
        steps.paint();
        return;
    end
    for column = 0, columns - 1 do
        for row = 0, visibleRows() - 1 do paintClip(column, row); end
        paintArrange(column);
        paintTrack(column);
    end
    for row = 0, visibleRows() - 1 do paintScene(row); end
end

local function paintTracks()
    for column = 0, columns - 1 do paintTrack(column); end
end

local function refresh()
    mark("grid", paintGrid);
    mark("header", paintHeader);
    mark("buttons", paintButtons);
end

local function bindTracks()
    unbind("tracks");
    if page ~= "clips" then return; end
    for column = 0, gridColumns() - 1 do
        local track = trackAt(column);
        if track ~= nil then
            local key, fn = "track" .. column, function() paintTrack(column); end;
            for _, name in ipairs({ "Mute", "Solo", "RecArm", "Colour" }) do
                bind("tracks", track[name], key, fn);
            end
        end
    end
end

-- La fenetre ou la liste des pistes a change : les colonnes montrent d'autres pistes
local function windowChanged()
    bindTracks();
    refresh();
end

-- La vue Matrix de l'ecran de la MPC a sa propre fenetre : on aligne le coin haut gauche des deux
local function pushWindow()
    if not settings.followScreen then return; end
    local screen = mpc.clipMatrixAperture;
    local x, y = aperture.OriginX.value, aperture.OriginY.value;
    pushedAt = oxiOneMpc.timer.Now();
    if screen.OriginX.value ~= x then screen.MoveToColumn(x); end
    if screen.OriginY.value ~= y then screen.MoveToRow(y); end
end

local function pullWindow()
    if pushedAt ~= nil then
        if ((oxiOneMpc.timer.Now() - pushedAt) & 0xFFFFFFFF) < echoMs then
            mark("pull", pullWindow);      -- trop tot : regarder au prochain passage
            return;
        end
        pushedAt = nil;
    end
    local screen = mpc.clipMatrixAperture;
    local x, y = screen.OriginX.value, math.max(1, screen.OriginY.value);
    if aperture.OriginX.value ~= x then aperture.MoveToColumn(x); end
    if aperture.OriginY.value ~= y then aperture.MoveToRow(y); end
end

local function bindGrid()
    unbind("grid");
    if page == "pads" then
        for column = 0, columns - 1 do
            for row = 0, 7 do
                bind("grid", mpc.controlSurface.pads.virtual[virtualPad(column, row)].Colour,
                    "pad" .. column .. "," .. row, function() paintVirtual(column, row); end);
            end
        end
    elseif page == "clips" then
        for column = 0, gridColumns() - 1 do
            for row = 0, visibleRows() - 1 do
                local clip = aperture.clipProperties[column][row];
                local key, fn = "clip" .. column .. "," .. row, function() paintClip(column, row); end;
                bind("grid", clip.State, key, fn);
                bind("grid", clip.Colour, key, fn);
                bind("grid", clip.Selected, key, fn);
            end
            bind("grid", aperture.trackProperties[column].State, "playing" .. column, function()
                paintTrack(column);
                paintArrange(column);
            end);
        end
        if launchView then
            for row = 0, visibleRows() - 1 do
                local scene = aperture.sceneProperties[row];
                local key, fn = "scene" .. row, function() paintScene(row); end;
                bind("grid", scene.State, key, fn);
                bind("grid", scene.Colour, key, fn);
                bind("grid", scene.Selected, key, fn);
            end
        end
    end
    windowChanged();
end

-- Une piste armee joue tout ce qui est joue sur les pads, meme si une autre est selectionnee.
-- Celles que Rec + clip a armees sont donc desarmees des qu'on n'enregistre plus, sauf la piste choisie.
local function isRecording()
    return truthy(mpc.sequencer.RecordState.value) or truthy(mpc.sequencer.OverdubState.value);
end

local function tidyArms()
    if isRecording() or held[B.REC] then return; end
    local count, current = trackCount(), mpc.tracks.currentTrack.Index.value;
    for index in pairs(armedHere) do
        if index ~= current then
            armedHere[index] = nil;
            if index < count then mpc.tracks.normalTracks[index].RecArm.value = false; end
        end
    end
end

local function armedCount()
    local n = 0;
    for index = 0, trackCount() - 1 do
        if truthy(mpc.tracks.normalTracks[index].RecArm.value) then n = n + 1; end
    end
    return n;
end

local function disarmOthers(keep)
    for index = 0, trackCount() - 1 do
        local track = mpc.tracks.normalTracks[index];
        if not keep[index] and truthy(track.RecArm.value) then track.RecArm.value = false; end
    end
end

local function currentTrackChanged()
    tidyArms();
    if encoderMode == "mix" then bindEncoders(); end
    if held[B.SHIFT] then mark("tracks", paintTracks); end
    mark("header", paintHeader);
end

local function transportChanged()
    paintTransport();
    paintButtons();
    tidyArms();
end

local function modeChanged()
    paintHeader();
    paintButtons();
end

local function bindGlobal()
    unbind("global");
    bind("global", mpc.sequencer.Playing, "transport", transportChanged);
    bind("global", mpc.sequencer.RecordState, "transport", transportChanged);
    bind("global", mpc.sequencer.OverdubState, "transport", transportChanged);
    bind("global", mpc.project.BPM, "transport", transportChanged);
    bind("global", mpc.engineMode.CurrentMode, "mode", modeChanged);
    bind("global", mpc.tracks.currentTrack.Name, "header", paintHeader);
    bind("global", mpc.tracks.currentTrack.Index, "currentTrack", currentTrackChanged);
    bind("global", mpc.tracks.normalTracks.Count, "window", windowChanged);
    bind("global", aperture.OriginX, "window", windowChanged);
    bind("global", aperture.OriginY, "window", windowChanged);
    if settings.followScreen then
        bind("global", mpc.clipMatrixAperture.OriginX, "pull", pullWindow);
        bind("global", mpc.clipMatrixAperture.OriginY, "pull", pullWindow);
        mark("pull", pullWindow);
    end
    for _, name in ipairs({ "CanMoveUp", "CanMoveDown", "CanMoveLeft", "CanMoveRight" }) do
        bind("global", aperture[name], "buttons", paintButtons);
    end
end

-- Actions : clips ------------------------------------------------------------------------------

local function clipName(clip, column)
    local name = clip.Name.value;
    local track = aperture.trackProperties[column].Name.value;
    if name == nil or name == "" then return track; end
    return name .. " / " .. track;
end

local function recordClip(column, row)
    local track, index = trackAt(column);
    if mpc.engineMode.CurrentPopup.value ~= noPopup then
        toast("Ferme d'abord la fenetre");
        return;
    end
    -- Le premier clip d'un appui sur Rec repart d'une seule piste armee ; les suivants s'ajoutent
    if not used[B.REC] then armedHere = {}; end
    used[B.REC] = true;
    armedHere[index] = true;
    disarmOthers(armedHere);
    track.RecArm.value = true;
    aperture.SelectClip(column, row);
    aperture.SelectTrack(column);
    if held[B.SHIFT] then
        if not truthy(mpc.sequencer.RecordState.value) then mpc.sequencer.Record(); end
        toast("Rec: piste " .. index + 1);
    else
        if not truthy(mpc.sequencer.OverdubState.value) then mpc.sequencer.Overdub(); end
        toast("Overdub: piste " .. index + 1);
    end
    aperture.TriggerClip(column, row);
end

local function copyClip(column, row)
    local clip = aperture.clipProperties[column][row];
    if clip.State.value < stReady then
        toast("Pas de clip ici");
        return;
    end
    local from, x = aperture.ToGlobalRow(row), aperture.ToGlobalColumn(column);
    if copyMode == "duplicate" then
        for to = from + 1, mpc.clipMatrix.GetRows() - 1 do
            if not mpc.clipMatrix.HasClip(x, to) then
                mpc.clipMatrix.CopyClip(x, from, x, to);
                toast("Duplique en ligne " .. to);
                return;
            end
        end
        toast("Pas de place dessous");
        return;
    end
    copySource = { clip = true, column = x, row = from };
    toast("Copie: " .. clipName(clip, column));
end

local function pasteClip(column, row)
    local x, y = aperture.ToGlobalColumn(column), aperture.ToGlobalRow(row);
    if pasteMode == "clear" then
        if mpc.clipMatrix.HasClip(x, y) then
            mpc.clipMatrix.DeleteClip(x, y);
            toast("Clip efface (Undo: retour)");
        end
        return;
    end
    if copySource == nil or not copySource.clip then
        toast("Copie d'abord un clip");
        return;
    end
    local tracks = mpc.tracks.normalTracks;
    if copySource.column >= trackCount() or not mpc.clipMatrix.HasClip(copySource.column, copySource.row) then
        copySource = nil;
        toast("Le clip copie n'existe plus");
        return;
    end
    if tracks[copySource.column].Type.value ~= tracks[x].Type.value then
        toast("Pistes de types differents");
        return;
    end
    if copySource.column ~= x or copySource.row ~= y then
        mpc.clipMatrix.CopyClip(copySource.column, copySource.row, x, y);
        toast("Colle");
    end
end

local function clipPad(column, row)
    local clip = aperture.clipProperties[column][row];
    if clip.IsArrangement.value or trackAt(column) == nil then return; end
    if held[B.REC] then
        recordClip(column, row);
        used[B.REC] = true;
    elseif held[B.COPY] then
        used[B.COPY] = true;
        copyClip(column, row);
        refresh();
    elseif held[B.PASTE] then
        pasteClip(column, row);
        refresh();
    elseif held[B.SHIFT] then
        if clip.State.value == stEmpty then
            mpc.clipMatrix.CreateClip(aperture.ToGlobalColumn(column), aperture.ToGlobalRow(row));
            toast("Nouveau clip");
        else
            toast(clipName(clip, column));
        end
        aperture.SelectClip(column, row);
        aperture.SelectTrack(column);
    else
        if settings.selectOnLaunch then
            aperture.SelectClip(column, row);
            aperture.SelectTrack(column);
        end
        aperture.TriggerClip(column, row);
        if clip.State.value >= stReady then toast(clipName(clip, column)); end
    end
end

local function scenePad(row)
    local scene = aperture.sceneProperties[row];
    if scene.IsArrangement.value then return; end
    local y = aperture.ToGlobalRow(row);
    if held[B.COPY] then
        used[B.COPY] = true;
        copySource = { row = y };
        toast("Scene " .. y .. " copiee");
        refresh();
    elseif held[B.PASTE] then
        if pasteMode == "clear" then
            toast("Efface clip par clip");
        elseif copySource == nil or copySource.clip then
            toast("Copie d'abord une scene");
        elseif copySource.row ~= y then
            mpc.clipMatrix.CopyRow(copySource.row, y);
            toast("Scene collee");
        end
        refresh();
    elseif held[B.SHIFT] then
        mpc.clipMatrix.InsertRowAndCapture(y);
        toast("Clips captures: scene " .. y);
    else
        aperture.TriggerRow(row);
        local name = scene.Name.value;
        toast(name ~= nil and name ~= "" and name or "Scene " .. y);
    end
end

-- Ligne du haut : rendre la main a l'arrangement, pour une piste ou pour toutes
local function arrangePad(column)
    if column >= gridColumns() then
        for index = 0, trackCount() - 1 do mpc.clipMatrix.TriggerArrangeTrack(index); end
        toast("Arrangement: tout");
    else
        local track, index = trackAt(column);
        if track == nil then return; end
        if held[B.SHIFT] then
            aperture.SelectTrack(column);
        else
            mpc.clipMatrix.TriggerArrangeTrack(index);
            toast("Arrangement: " .. track.Name.value);
        end
    end
    mark("arrange", function()
        for c = 0, columns - 1 do paintArrange(c); end
    end);
end

local function stopAll()
    mpc.clipMatrix.StopAllClips();
    toast("Tous les clips: stop");
end

local function trackPad(column, row)
    if column >= gridColumns() then
        if row == stopRow and held[B.SHIFT] then
            disarmOthers({ [mpc.tracks.currentTrack.Index.value] = true });
            armedHere = {};
            toast("Autres pistes desarmees");
        elseif row == stopRow then
            stopAll();
        else
            for index = 0, trackCount() - 1 do
                local track = mpc.tracks.normalTracks[index];
                if truthy(track.Mute.value) then track.Mute.value = false; end
            end
            toast("Toutes les pistes actives");
        end
        return;
    end
    local track, index = trackAt(column);
    if track == nil then return; end
    if row == muteRow then
        if held[B.SHIFT] then
            aperture.SelectTrack(column);
        elseif held[B.MUTE] then
            queuedMutes[index] = not queuedMutes[index] or nil;
            paintTrack(column);
            wake();
        else
            track.Mute.value = not truthy(track.Mute.value);
        end
    elseif held[B.SHIFT] then
        track.RecArm.value = not truthy(track.RecArm.value);
    elseif held[B.MUTE] then
        track.Solo.value = not truthy(track.Solo.value);
    else
        aperture.StopClipsOnTrack(column);
    end
end

local function applyQueuedMutes()
    local count = trackCount();
    for index in pairs(queuedMutes) do
        if index < count then
            local track = mpc.tracks.normalTracks[index];
            track.Mute.value = not truthy(track.Mute.value);
        end
    end
    queuedMutes = {};
end

-- Actions : navigation et pages ----------------------------------------------------------------

-- Pas a pas : les fonctions Bank... ne bougent pas toujours quand la place manque
local function moveWindow(direction)
    if page == "pads" then
        if direction == "LEFT" then mpc.tracks.currentTrack.Previous(); end
        if direction == "RIGHT" then mpc.tracks.currentTrack.Next(); end
        return;
    end
    if page == "steps" then
        steps.move(direction);
        return;
    end
    local vertical = direction == "UP" or direction == "DOWN";
    local distance = not held[B.SHIFT] and 1 or vertical and visibleRows() or gridColumns();
    for _ = 1, distance do
        if direction == "LEFT" and truthy(aperture.CanMoveLeft.value) then
            aperture.MoveLeft(1);
        elseif direction == "RIGHT" and aperture.OriginX.value + gridColumns() < trackCount() then
            aperture.MoveRight(1);
        elseif direction == "UP" and truthy(aperture.CanMoveUp.value) and aperture.OriginY.value > 1 then
            aperture.MoveUp(1);
        elseif direction == "DOWN" and truthy(aperture.CanMoveDown.value) then
            aperture.MoveDown(1);
        end
    end
    mark("window", windowChanged);
    mark("push", pushWindow);
end

local function sendRoute()
    local spec = string.char(page == "pads" and 1 or 0, clamp(settings.padVelocity, 1, 127));
    if spec ~= routeCache then
        routeCache = spec;
        send(cmdPadRoute, spec);
    end
end

local function setPage(newPage)
    if page == newPage then return; end
    if page == "steps" then steps.leave(); end
    page = newPage;
    timerRunning = false;          -- la cadence depend de la page
    wake();
    sendRoute();
    bindGrid();
    if page == "steps" then steps.enter(); end
    if page == "pads" then
        local armed = armedCount();
        if armed > 1 then toast(armed .. " pistes armees"); end
    end
end

local function toggleLaunchView()
    -- Depuis la page Pads : revenir a la vue Lancement
    if page == "steps" then steps.leave(); end
    local fromPads = page ~= "clips";
    launchView = fromPads or not launchView;
    page = "clips";
    sendRoute();
    aperture.SetColumns(gridColumns());
    aperture.SetRows(visibleRows());
    bindGrid();
    toast(launchView and "Arrangement et scenes" or "16 pistes x 6 clips");
end

local function setEncoders(mode, bank)
    encoderMode, qlinkBank = mode, bank;
    routeEncoders(true);
    bindEncoders();
    mark("header", paintHeader);
    mark("buttons", paintButtons);
end

local function stopPressed()
    if held[B.SHIFT] then
        stopAll();
    elseif truthy(mpc.sequencer.Playing.value) then
        mpc.sequencer.Stop();
    else
        mpc.sequencer.JumpToBeginning();
        toast("Retour au debut");
    end
end

local recordShift = false;         -- Shift tenu au moment ou Rec a ete enfonce

local function recordReleased()
    if truthy(mpc.sequencer.RecordState.value) or truthy(mpc.sequencer.OverdubState.value) then
        mpc.sequencer.RecordOff();
    elseif recordShift then
        mpc.sequencer.Record();
    else
        mpc.sequencer.Overdub();
    end
end

local pressed = {
    [B.PLAY] = function()
        if held[B.SHIFT] then mpc.controlSurface.tapTempo.Press(); else mpc.sequencer.TogglePlay(); end
    end,
    [B.STOP] = stopPressed,
    [B.UNDO] = function()
        if held[B.SHIFT] then mpc.commandManager.Redo(); toast("Redo");
        else mpc.commandManager.Undo(); toast("Undo"); end
    end,
    [B.REC] = function() recordShift = held[B.SHIFT] == true; end,
    [B.SAVE] = function() mpc.engineMode.RequestModeChange("Save"); end,
    [B.LOAD] = function() mpc.engineMode.RequestModeChange("Browser"); end,
    [B.BACK] = function()
        local matrix = mpc.engineMode.CurrentMode.value == modeMatrix;
        mpc.engineMode.RequestModeChange(matrix and modeMain or modeMatrix);
    end,
    [B.SEQ1] = function() setPage("clips"); end,
    [B.SEQ2] = function()
        if page == "steps" then
            toast("Relecture");
            if not steps.safeScreen() then
                mpc.engineMode.RequestModeChange(modeMain);
                steps.wait(150);
            end
            steps.reset(steps.selectedKey());
        else
            setPage("steps");
        end
    end,
    [B.SEQ3] = function() toast("Effets: plus tard"); end,
    [B.SEQ4] = function() toast("Generatif: etape 3"); end,
    [B.KEYBOARD] = function() setPage(page == "pads" and "clips" or "pads"); end,
    [B.ARRANGER] = toggleLaunchView,
    [B.MOD] = function() setEncoders(encoderMode == "mix" and "qlinks" or "mix", qlinkBank); end,
    [B.ENC1] = function() setEncoders("qlinks", 0); end,
    [B.ENC2] = function() setEncoders("qlinks", 1); end,
    [B.ENC3] = function() setEncoders("qlinks", 2); end,
    [B.ENC4] = function() setEncoders("qlinks", 3); end,
    [B.COPY] = function() copyMode = held[B.SHIFT] and "duplicate" or "copy"; end,
    [B.PASTE] = function() pasteMode = held[B.SHIFT] and "clear" or "paste"; end,
    [B.SHIFT] = function() oxiOneMpc.mappings.controlSurface.qlinks.SetQLinkFineAdjust(true); end,
    [B.MUTE] = function()
        if page == "pads" then
            local muting = mpc.engineMode.CurrentMode.value == modePadMute;
            mpc.engineMode.RequestModeChange(muting and modeMain or modePadMute);
        end
    end,
};

local arrows = { [B.LEFT] = "LEFT", [B.RIGHT] = "RIGHT", [B.UP] = "UP", [B.DOWN] = "DOWN" };

local released = {
    [B.SHIFT] = function() oxiOneMpc.mappings.controlSurface.qlinks.SetQLinkFineAdjust(false); end,
    [B.MUTE] = applyQueuedMutes,
    [B.COPY] = function()              -- Copy seul : oublier la copie
        if not used[B.COPY] and copySource ~= nil then
            copySource = nil;
            toast("Copie annulee");
            refresh();
        end
    end,
    [B.REC] = function()
        if not used[B.REC] then recordReleased(); end
        mark("arms", tidyArms);
    end,
};

local function modifiersChanged()
    mark("tracks", paintTracks);
    mark("buttons", paintButtons);
end

-- Etat complet ---------------------------------------------------------------------------------

local function sendEverything()
    padCache, buttonCache, textCache, barCache = {}, {}, {}, {};
    transportCache, routeCache = nil, nil;
    pendingPads, pendingButtons = {}, {};
    -- La configuration d'abord : elle dit a l'OXI qu'un envoi complet commence
    send(cmdAlive, string.char(protocolVersion));
    send(cmdConfig, string.char(clamp(settings.padLevel, 5, 100), clamp(settings.buttonLevel, 0, 7),
        clamp(settings.contrast, 0, 127), clamp(settings.acceleration, 0, 3)));
    sendRoute();
    mark("transport", transportChanged);
    mark("encoders", paintEncoders);
    refresh();
end

local function hello(value)
    if value % helloFresh ~= protocolVersion then
        send(cmdAlive, string.char(protocolVersion));      -- l'OXI affiche "Versions differentes"
        return;
    end
    if value >= helloFresh then
        held, used, queuedMutes = {}, {}, {};
        sendEverything();
    else
        send(cmdAlive, string.char(protocolVersion));
    end
end

local function setUp()
    ready = true;
    -- Une fenetre a nous sur la matrice, toujours sur les pistes normales ; la ligne 0 est l'arrangement
    aperture.SetFollowsTUI(false);
    aperture.SetFollowsTUIActiveMatrix(false);
    aperture.ActiveMatrix.value = "Normal";
    aperture.SetColumns(gridColumns());
    aperture.SetRows(visibleRows());
    aperture.SetMinY(1);
    if aperture.OriginY.value < 1 then aperture.MoveToRow(1); end
    if settings.showWindow then
        aperture.SetLabel("OXI");
        aperture.Show();
    end

    routeEncoders(true);
    bindGlobal();
    bindGrid();
    bindEncoders();
    sendEverything();
    print(deviceName .. ": revision " .. scriptRevision);
    mpc.ui.ShowTUIFeedback("OXI ONE", "Script " .. scriptRevision);
end

local function resetState()
    aperture = oxiOneMpc.clipMatrixAperture;
    ready, timerRunning = false, false;
    page, encoderMode, qlinkBank = "clips", "qlinks", 0;
    held, used, queuedMutes, copySource, pushedAt, armedHere = {}, {}, {}, nil, nil, {};
    parts, bound, mappedQLinks = {}, {}, {};
    trackEncoders, trackTargets = {}, {};
    steps.cache, steps.jobs, steps.key, steps.lane, steps.home, steps.check = {}, {}, nil, nil, nil, nil;
    padCache, buttonCache, textCache, barCache = {}, {}, {}, {};
    transportCache, routeCache = nil, nil;
    pendingPads, pendingButtons = {}, {};
end

--------------------------- REQUIRED FUNCTIONS -------------------------
---------------------------- Called from MPC ---------------------------

function oxiOneMpc.HandleMIDINoteOn(channel, note, velocity)
    if not ready then return; end
    if channel == chButtons then
        local arrow = arrows[note];
        if arrow ~= nil then
            moveWindow(arrow);
            return;
        end
        held[note] = true;
        used[note] = nil;
        if pressed[note] ~= nil then try("button " .. note, pressed[note]); end
        modifiersChanged();
    elseif channel == chScript and page == "steps" then
        try("step", steps.press, note % columns, note // columns);
    elseif channel == chScript and page == "clips" then
        local column, row = note % columns, note // columns;
        if row >= muteRow then
            try("track pad", trackPad, column, row);
        elseif row < clipTop() then
            try("arrangement pad", arrangePad, column);
        elseif column >= gridColumns() then
            try("scene pad", scenePad, row - clipTop());
        else
            try("clip pad", clipPad, column, row - clipTop());
        end
    end
end

function oxiOneMpc.HandleMIDINoteOff(channel, note, velocity)
    if not ready or channel ~= chButtons or not held[note] then return; end
    if released[note] ~= nil then try("button " .. note, released[note]); end
    held[note] = nil;
    modifiersChanged();
end

function oxiOneMpc.HandleMIDICC(channel, cc, value)
    if not ready or channel ~= chScript then return; end
    if cc == ccHello then
        hello(value);
    elseif cc < ccEncoder or cc >= ccEncoder + encoderCount then
        return;
    elseif trackEncoders[cc - ccEncoder] then
        -- Une piste par cran, sans tenir compte de l'acceleration
        try("track", value < 64 and mpc.tracks.currentTrack.Next or mpc.tracks.currentTrack.Previous);
    elseif encoderMode == "mix" then
        try("mix", turnMix, cc - ccEncoder, (value < 64 and value or value - 128) / (held[B.SHIFT] and 4 or 1));
    end
end

function oxiOneMpc.HandleMIDISysex(sysexChars)
end

function oxiOneMpc.HandleTimer()
    if not ready then
        oxiOneMpc.timer.Stop();
        timerRunning = false;
        setUp();
    end
    if page == "steps" then try("steps", steps.tick); end
    local todo = parts;
    parts = {};
    for key, fn in pairs(todo) do
        try(key, fn);
    end
    flush();
    if next(parts) == nil and page ~= "steps" then
        timerRunning = false;
        oxiOneMpc.timer.Stop();     -- rien a faire : le prochain listener le relance
    end
end

function oxiOneMpc.OnLoad()
    resetState();
    for note = 0, 127 do
        oxiOneMpc.mappings.script.AddNoteToScript(chScript, note);
        oxiOneMpc.mappings.pads.AddNoteToVirtualPad(chDirect, note, virtualPad(note % columns, note // columns));
    end
    for button = 0, buttonCount - 1 do
        oxiOneMpc.mappings.script.AddNoteToScript(chButtons, button);
    end
    oxiOneMpc.mappings.script.AddCCToScript(chScript, ccHello);
    timerRunning = true;
    oxiOneMpc.timer.Start(settleMs);     -- la suite dans setUp
end

function oxiOneMpc.OnUnload()
    oxiOneMpc.timer.Stop();
    timerRunning = false;
    for group in pairs(bound) do unbind(group); end
    try("encoders", routeEncoders, false);
    try("fine", oxiOneMpc.mappings.controlSurface.qlinks.SetQLinkFineAdjust, false);
    for note = 0, 127 do
        oxiOneMpc.mappings.script.RemoveNoteToScript(chScript, note);
        oxiOneMpc.mappings.pads.RemoveNoteToVirtualPad(chDirect, note);
    end
    for button = 0, buttonCount - 1 do
        oxiOneMpc.mappings.script.RemoveNoteToScript(chButtons, button);
    end
    oxiOneMpc.mappings.script.RemoveCCToScript(chScript, ccHello);
    if ready then
        if settings.showWindow then aperture.Hide(); end
        send(cmdBye);
    end
    ready = false;
end
