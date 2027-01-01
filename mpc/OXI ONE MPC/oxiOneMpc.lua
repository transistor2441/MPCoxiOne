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
    quietLevel = 0.003,       -- la meme chose sans aucun son, si la MPC l'accepte (essaye tout seul)
    readLevel = 0.01,         -- page Steps : force (0 a 1) des frappes qui choisissent un pad pour le lire
    qlinkColumns = true,      -- true : memes groupes de 4 Q-Links que la MPC ; false : par lignes
    taktColours = true,       -- page Pads : les couleurs du sampler MPCtakt (son option "OXI Colors")
    keysType = "Notes",       -- clavier de l'OXI, au demarrage : MPC, Notes, Chromatic, Chords, Chrom Chords, Progressions
    keysRoot = "C", keysScale = "Major", keysOctave = 1,
    keysLayout = "Quartes",   -- Quartes, Octaves, Pads 4x4, Piano
    taktName = "MPCtakt",     -- ... sur les pistes dont le nom contient ce texte
};

----------------------------------------- CONSTANTS -------------------------------------------

local deviceName = "oxiOneMpc";    -- nom du fichier, aussi l'identifiant des listeners
local scriptRevision = "1.14";
local portIndex = 0;               -- seule ligne output= du .ini

-- Protocole : garder identique a proto.h
local protocolVersion = 1;
local helloFresh = 64;
local chScript, chDirect, chButtons = 15, 14, 13;
local ccEncoder, ccHello = 16, 119;
local sysexHead = string.char(0x7D, 0x4F, 0x58);
local cmdAlive, cmdConfig, cmdPads, cmdButtons = 0x01, 0x02, 0x03, 0x04;
local cmdText, cmdBar, cmdTransport, cmdPadRoute, cmdBye = 0x05, 0x06, 0x07, 0x08, 0x09;
local cmdOverlay = 0x0A;
-- valeurs de CMD_OVERLAY : banque A, eteint, banques C, E, G (firmware 1.3) ; canal et CC de la page 3
local ovl = { full = 0x10, off = 0x30, [2] = 0x40, [4] = 0x50, [6] = 0x60, ch = 12, cc = 120 };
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
local overlayCache = nil;
local pendingPads, pendingButtons = {}, {};
local bound = {};                  -- groupe -> liste des proprietes ecoutees
local mappedQLinks = {};           -- { cc, ... }
local trackEncoders = {};          -- encodeur -> true : son Q-Link choisit la piste, le script s'en charge
local trackTargets = {};           -- noms de cibles reconnus comme choix de piste

----------------------------------------- FUNCTIONS -------------------------------------------

-- Une fonction absente ou refusee par la MPC ne doit pas arreter le reste
local late = {};                   -- fonctions definies plus bas

local function try(what, fn, ...)
    local ok, result = pcall(fn, ...);
    if not ok then
        print(deviceName .. ": " .. what .. ": " .. tostring(result));
        if late.failed ~= nil then late.failed(tostring(result)); end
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
    if page ~= "pads" or not late.virtualShown() then return; end
    local argb = int(mpc.controlSurface.pads.virtual[virtualPad(column, row)].Colour.value) & fullArgb;
    setPad(column, row, argb == 0 and off or colourOf(argb, 0.7));
end

-- Couleurs de MPCtakt : sur une piste dont le nom contient settings.taktName, la page Pads montre
-- les couleurs que le sampler envoie lui-meme a l'OXI (son option "OXI Colors"). Banque A : les
-- sons ; C, E et G : les actions de la page ouverte dans MPCtakt, dessinees par lui (firmware 1.3,
-- MPCtakt 0.52 ; avant, la couleur du pad assombrie) ; B, D, F et H : eteintes, car elles melangent
-- des sons et des actions. Le firmware ne les montre que tant qu'elles arrivent : sans MPCtakt, ou
-- avec l'option coupee, la page garde les couleurs de la MPC.
local function isTaktTrack()
    local name = tostring(mpc.tracks.currentTrack.Name.value or ""):lower();
    return name:find(tostring(settings.taktName):lower(), 1, true) ~= nil;
end

local function sendOverlay()
    local on = settings.taktColours and page == "pads" and mpc.engineMode.CurrentMode.value ~= modePadMute
        and isTaktTrack() and late.taktNotes();
    if overlayCache == on then return; end
    overlayCache = on;
    local values = {};
    for note = 0, columns * 8 - 1 do
        local v = 0;
        if on then
            local vp = virtualPad(note % columns, note // columns);
            local bank, pad = vp // 16, vp % 16;
            v = bank == 0 and (ovl.full | pad) or ovl[bank] and (ovl[bank] | pad) or ovl.off;
        end
        values[#values + 1] = string.char(v);
    end
    send(cmdOverlay, string.char(0) .. table.concat(values));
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
    clips = {},            -- cle -> ce qu'on sait du clip (voir steps.clip)
    jobs = {},             -- travaux dans l'ordre : home, tap, read, back
    quiet = nil,           -- la frappe muette choisit-elle le pad ? nil : pas encore su
    abs = 0, last = nil,   -- position du morceau, sans ses retours en arriere
    waitUntil = nil,       -- les lumieres ne sont pas encore a jour avant cette heure
    ticks = 0, cursor = 0, playColumn = nil,
    pressesHome = 16,      -- Prev jusqu'a la mesure 1, a coup sur
    settleLane = 100, settleTap = 50, settleBar = 80, settleHome = 500,       -- ms
    group = 4,             -- mesures lues d'avance ensemble
    following = true,      -- pendant la lecture, afficher la mesure jouee
    maxBars = 64, barPulses = 3840, stepPulses = 240,
    readsPerTick = 6, greenTries = 24,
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

-- rows : pad * 1000 + mesure -> { [1..16] = true / false / "?" / nil, done = lue en entier }
-- bars : longueur apprise ; guess : longueur supposee ; exists : derniere mesure sure
-- phase, pass, seen : ce que la lumiere verte a dit de la lecture (voir steps.observe)
function steps.clip()
    local clip = steps.clips[steps.key];
    if clip == nil then
        clip = { rows = {}, exists = 0, misfits = 0, seen = {} };
        steps.clips[steps.key] = clip;
    end
    return clip;
end

-- Les 16 steps connus d'un pad sur une mesure
function steps.row(pad, bar)
    local rows = steps.clip().rows;
    local id = pad * 1000 + bar;
    if rows[id] == nil then rows[id] = {}; end
    return rows[id];
end

function steps.playing()
    return truthy(mpc.sequencer.Playing.value);
end

-- Lire sans que l'utilisateur l'ait demande : seulement si cela ne peut pas couper un son
function steps.free()
    return (steps.quiet == true or not steps.playing()) and not steps.recording() and steps.safeScreen();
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
        colour = playing and white or colourOf(argb, 0.9);
    elseif state == "?" then
        colour = unsure;
    elseif playing then
        colour = { 80, 80, 80 };
    elseif state == nil then
        colour = off;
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

-- Sur ces ecrans, une frappe de pad coupe un son, lance un clip ou ecrit un step
function steps.safeScreen()
    local mode = tostring(mpc.engineMode.CurrentMode.value);
    for _, word in ipairs({ "Mute", "Step", "Next Seq", "Matrix", "MIDI Control", "Song", "Browser", "Save", "Load" }) do
        if mode:find(word, 1, true) then return false; end
    end
    return true;
end

function steps.selectedKey()
    local matrix = mpc.clipMatrix;
    return table.concat({ mpc.tracks.currentTrack.Index.value, int(matrix.GetSelectedClipColumn()),
        int(matrix.GetSelectedClipRow()) }, ":");
end

-- Montrer un pad sur les boutons de steps de la MPC. Rend true quand c'est fait.
function steps.ensureLane(pad, settle, quietly)
    if steps.lane == pad then return true; end
    if steps.recording() or not steps.safeScreen() then return nil; end     -- la frappe serait enregistree
    local pads = mpc.controlSurface.pads;
    pads.PressVirtual(pad + 1, (quietly or steps.quiet) and settings.quietLevel or settings.readLevel);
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
    -- Au-dela de la fin du clip, les lumieres sont fausses un moment
    local clip = steps.clip();
    local sure = clip.bars ~= nil or steps.mpcBar <= clip.exists;
    steps.wait(sure and steps.settleBar or steps.settleHome);
    return false;
end

-- La lumiere du step : true = note, false = vide, nil = verte (tete de lecture, note ou pas)
function steps.light(step)
    local hex = tostring(mpc.controlSurface.stepSequencer.LightRGBColour(step)):lower():match("%x%x%x%x%x%x");
    if hex == "00ff00" then return nil; end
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

-- Les 16 boutons de la MPC ont deux modes : Follow (Shift + Prev), ou ils changent de mesure avec la
-- lecture, et Lock (Shift + Next), ou ils restent en place. Tout ce qui suit demande Lock.
function steps.lock()
    local surface = mpc.controlSurface;
    try("shift", surface.shift.Hold);
    try("lock", surface.stepSeqNext.Press);
    try("shift", surface.shift.Release);
end

-- La grille suit-elle la lecture en ce moment ?
function steps.tracking()
    return steps.following and steps.rolling and steps.clip().bars ~= nil;
end

-- Les mesures utiles : celle affichee, et ses voisines quand la longueur du clip est connue
function steps.wanted()
    local bars = steps.clip().bars;
    if bars == nil then return { steps.bar }; end
    if steps.tracking() and bars <= 16 then
        local all = {};
        for bar = 0, bars - 1 do all[#all + 1] = bar; end
        return all;
    end
    local list, from = {}, steps.bar // steps.group * steps.group;
    for bar = from, math.min(from + steps.group, bars) - 1 do list[#list + 1] = bar; end
    return list;
end

-- Parmi ces mesures, celles qui ne sont pas encore lues pour ce pad
function steps.missing(pad, bars)
    local list = {};
    for _, bar in ipairs(bars) do
        if not steps.row(pad, bar).done then list[#list + 1] = bar; end
    end
    return list;
end

function steps.anyMissing()
    local bars = steps.wanted();
    for pad = steps.first, steps.first + steps.lanes - 1 do
        if #steps.missing(pad, bars) > 0 then return true; end
    end
    return false;
end

-- Lire ce qui manque des 8 pads affiches, celui deja choisi d'abord ; les frappes demandees restent
function steps.scan()
    local jobs, lanes = {}, {};
    for _, job in ipairs(steps.jobs) do
        if job.kind == "tap" or job.kind == "home" then jobs[#jobs + 1] = job; end
    end
    if steps.home == nil then steps.home = steps.lane; end
    if steps.lane ~= nil and steps.shown(steps.lane) then lanes[1] = steps.lane; end
    for pad = steps.first, steps.first + steps.lanes - 1 do
        if pad ~= steps.lane then lanes[#lanes + 1] = pad; end
    end
    local function add(bars)
        for _, pad in ipairs(lanes) do
            local list = steps.missing(pad, bars);
            if #list > 0 then jobs[#jobs + 1] = { kind = "read", pad = pad, bars = list }; end
        end
    end
    -- Sans bruit : d'abord ce qui est affiche, puis le reste. Sinon une seule frappe par pad pour tout.
    if steps.free() then add({ steps.bar }); end
    local shown = #jobs;
    if shown == 0 or not steps.free() then add(steps.wanted()); end
    jobs[#jobs + 1] = { kind = "back" };
    steps.jobs = jobs;
    wake();
end

function steps.goHome()
    table.insert(steps.jobs, 1, { kind = "home", left = math.max(steps.pressesHome, steps.mpcBar + 2) });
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
    if #left > 0 then return false; end
    steps.row(job.pad, job.bar).done = true;
    return true;
end

function steps.onPad(pad)
    return int(mpc.controlSurface.pads.LastHitPad()) == pad + 1;
end

function steps.giveUp(job, why)
    table.remove(steps.jobs, 1);
    steps.blocked = true;                          -- ne pas reessayer sans fin
    if job.kind == "tap" then                      -- rien n'a ete ecrit
        steps.row(job.pad, job.bar)[job.step] = nil;
        steps.paintCell(job.pad, job.step);
        toast(why);
    elseif not steps.warned then
        toast(why);
        steps.warned = true;
    end
end

-- La frappe muette marche si elle montre les memes steps que la frappe audible, et que ces steps
-- different de ceux du pad d'avant. Sinon, impossible a dire : reessayer sur le pad suivant.
function steps.judge(job)
    local loud, before = steps.row(job.pad, job.bar), steps.row(job.from, job.bar);
    local same, moved = true, false;
    for step = 1, steps.count do
        local a, b, c = job.silent[step], loud[step], before[step];
        if type(a) == "boolean" and type(b) == "boolean" and a ~= b then same = false; end
        if type(b) == "boolean" and type(c) == "boolean" and b ~= c then moved = true; end
    end
    if moved or not same then
        steps.quiet = same;
        toast("Lecture muette: " .. (same and "oui" or "non"));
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
        -- Rendre le pad d'origine, sauf si cela risque de couper un son, et la mesure affichee
        if steps.home ~= nil and steps.free() then steps.ensureLane(steps.home, steps.settleLane); end
        steps.home = nil;
        if not steps.tracking() and not steps.ensureBar(steps.bar) then return true; end
        table.remove(steps.jobs, 1);
        steps.checkEnd();
        return true;
    end
    if job.kind == "read" and job.bar == nil then
        -- Commencer par le bout le plus proche de la mesure montree par la MPC
        local bars = job.bars;
        if math.abs(bars[#bars] - steps.mpcBar) < math.abs(bars[1] - steps.mpcBar) then
            local turned = {};
            for i = #bars, 1, -1 do turned[#turned + 1] = bars[i]; end
            job.bars = turned;
        end
        job.index, job.bar = 1, job.bars[1];
        if steps.quiet == nil and steps.lane ~= nil and steps.lane ~= job.pad
            and steps.row(steps.lane, job.bar).done then
            job.from, job.quietly = steps.lane, true;          -- essayer la frappe muette ici
        end
    end
    local lane = steps.ensureLane(job.pad, job.kind == "tap" and steps.settleTap or steps.settleLane, job.quietly);
    if lane == nil and job.kind == "tap" and not steps.recording() and not job.moved then
        job.moved = true;                          -- ecrire est voulu : passer sur l'ecran Main
        mpc.engineMode.RequestModeChange(modeMain);
        steps.wait(200);
        return true;
    end
    if lane == nil then
        steps.giveUp(job, steps.recording() and "Stop Rec pour lire" or "MPC: va sur l'ecran Main");
        return true;
    end
    if not lane then
        job.pressed = true;
        return true;
    end
    if not steps.ensureBar(job.bar) then return true; end
    -- Lire ou ecrire sur un autre pad que prevu serait pire que ne rien faire
    if (job.kind == "tap" or job.todo == nil) and not steps.onPad(job.pad) then
        if not job.pressed then                    -- un autre pad vient d'etre joue sur la MPC
            steps.lane, job.pressed = nil, true;
            return true;
        end
        if job.retried or steps.recording() or not steps.safeScreen() then
            steps.lane = nil;
            steps.giveUp(job, "Pad " .. steps.padName(job.pad) .. " non choisi");
            return true;
        end
        if steps.quiet then
            steps.quiet = nil;                     -- a verifier de nouveau
        elseif job.quietly then
            steps.quiet, job.quietly = false, nil;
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
        steps.check = { pad = job.pad, bar = job.bar, step = job.step, at = steps.ticks + 6, again = job.again };
        steps.home = nil;                          -- le pad edite reste choisi
        steps.clip().size = nil;
        steps.wait(10);
        return true;
    end
    if not steps.runRead(job) then return true; end
    if not steps.onPad(job.pad) then               -- un pad joue sur la MPC pendant la lecture
        table.remove(steps.jobs, 1);
        steps.row(job.pad, job.bar).done = nil;
        steps.lane = nil;
        if not job.again then
            table.insert(steps.jobs, 1, { kind = "read", pad = job.pad, bars = job.bars, again = true });
        end
        return true;
    end
    if job.quietly then
        -- Relire apres une frappe audible, et comparer
        job.silent, job.quietly, job.todo, job.green = {}, nil, nil, nil;
        for step = 1, steps.count do job.silent[step] = steps.row(job.pad, job.bar)[step]; end
        if steps.recording() or not steps.safeScreen() then
            steps.row(job.pad, job.bar).done = nil;
            steps.giveUp(job, "Lecture interrompue");
            return true;
        end
        local pads = mpc.controlSurface.pads;
        pads.PressVirtual(job.pad + 1, settings.readLevel);
        pads.ReleaseVirtual(job.pad + 1);
        steps.wait(steps.settleLane);
        return true;
    end
    if job.silent ~= nil then
        steps.judge(job);
        job.silent = nil;
    end
    job.index = job.index + 1;
    job.bar, job.todo, job.green = job.bars[job.index], nil, nil;
    if job.bar == nil then table.remove(steps.jobs, 1); end
    return true;
end

-- Next ne fait rien sur la derniere mesure du clip, et rien ne le dit au script. Tant que la
-- longueur n'est pas connue, une mesure identique a la precedente sur les 8 pads est prise pour
-- la fin : revenir, et n'aller plus loin que si l'utilisateur insiste.
function steps.checkEnd()
    local clip, bar = steps.clip(), steps.bar;
    if bar == 0 or clip.bars ~= nil or bar <= clip.exists or clip.forced == bar then return; end
    for pad = steps.first, steps.first + steps.lanes - 1 do
        local here, before = steps.row(pad, bar), steps.row(pad, bar - 1);
        if not here.done or not before.done then return; end
        for step = 1, steps.count do
            if type(here[step]) == "boolean" and type(before[step]) == "boolean" and here[step] ~= before[step] then
                clip.exists = bar;
                return;
            end
        end
    end
    for id in pairs(clip.rows) do
        if id % 1000 >= bar then clip.rows[id] = nil; end
    end
    clip.guess = bar;
    steps.bar = bar - 1;
    steps.askForce();
    steps.goHome();
    steps.jobs[#steps.jobs + 1] = { kind = "back" };
    steps.refresh();
end

function steps.askForce()
    steps.forceUntil = steps.ticks + 120;          -- 3 s
    toast("Fin ? Encore pour forcer");
end

function steps.refresh()
    steps.paint();
    mark("header", late.paintHeader);
    mark("buttons", late.paintButtons);
end

function steps.limit()
    local clip = steps.clip();
    return clip.bars or clip.guess;
end

-- Le nombre de notes du clip, si la MPC le donne : il change quand on edite ailleurs
function steps.size()
    local ok, size = pcall(function() return mpc.clipMatrix.selectedClip.events.GetSize(); end);
    size = ok and tonumber(size) or nil;
    if size == 0 then                              -- parfois 0 pour un clip plein : ne pas y croire
        for _, row in pairs(steps.clip().rows) do
            for step = 1, steps.count do if row[step] == true then return nil; end end
        end
    end
    return size;
end

function steps.forget()
    for _, row in pairs(steps.clip().rows) do row.done = nil; end
end

function steps.reset(key, fresh)
    steps.key = key;
    if fresh then steps.clips[key] = nil; end
    local clip = steps.clip();
    local size = steps.size();
    if size == nil or size ~= clip.size then steps.forget(); end
    clip.size = size;
    clip.phase, clip.pass, clip.seen = nil, nil, {};
    clip.lost, clip.misfits = nil, 0;
    steps.jobs, steps.check, steps.home, steps.blocked, steps.forceUntil = {}, nil, nil, nil, nil;
    steps.bar = 0;
    steps.warned = false;
    steps.lock();
    steps.goHome();
    steps.scan();
    steps.refresh();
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
        if steps.shown(hit) then steps.jobs = { { kind = "read", pad = hit, bars = { steps.tracking() and steps.mpcBar or steps.bar } } }; end
        return;
    end
    if not steps.free() then
        -- Pour suivre la lecture, il faut avoir lu tout le clip : une seule frappe par pad, une seule fois
        local clip = steps.clip();
        if steps.tracking() and clip.fetched ~= steps.first and not steps.recording() and steps.safeScreen()
            and steps.anyMissing() then
            clip.fetched = steps.first;
            steps.scan();
        end
        return;
    end
    -- Au calme : relire ce qui a change ailleurs, et lire d'avance ce qui manque
    if steps.ticks % 48 == 0 then
        local clip, size = steps.clip(), steps.size();
        if clip.size ~= nil and size ~= nil and size ~= clip.size then
            steps.forget();
            steps.blocked = nil;
        end
        clip.size = size;
    end
    if not steps.blocked and steps.anyMissing() then steps.scan(); end
end

function steps.position()
    local pos = int(mpc.sequencer.PlayheadPosition());
    if steps.last ~= nil then
        local moved = pos - steps.last;
        if moved < 0 then
            moved = moved + math.max(0, int(mpc.sequencer.GetEndOrLoop()) - int(mpc.sequencer.GetLoopStart()));
        end
        steps.abs = steps.abs + math.max(0, moved);
    end
    steps.last = pos;
    return pos;
end

-- La MPC ne donne ni la longueur d'un clip ni l'endroit ou il en est. Mais la lumiere verte passe
-- sur la mesure affichee chaque fois que le clip y revient : cela donne les deux.
-- (La methode est celle de drj-io/MPC-Control, verifiee sur une Live III.)
function steps.fits(clip)
    local count, shortest = 0, nil;
    for bars = clip.bars or 1, clip.bars or steps.maxBars do
        local ok = true;
        for _, look in ipairs(clip.seen) do
            local at = ((look.at - clip.phase) // steps.stepPulses) % (bars * steps.count);
            if (at == look.bar * steps.count + look.step - 1) ~= look.lit then
                ok = false;
                break;
            end
        end
        if ok then count, shortest = count + 1, shortest or bars; end
    end
    return count, shortest;
end

function steps.observe(step, lit, pos)
    local clip = steps.clip();
    local x, y = steps.key:match(":(%-?%d+):(%-?%d+)$");
    x, y = int(x), int(y);
    if y <= 0 or steps.selectedKey() ~= steps.key or not mpc.clipMatrix.ClipIsPlaying(x, y) then return; end
    local into = pos % steps.stepPulses;
    if into < 48 or into > 192 then return; end    -- trop pres d'un changement de step
    local at = steps.abs - into + steps.stepPulses // 2;
    if lit then
        clip.pass = steps.abs - into - (steps.mpcBar * steps.count + step - 1) * steps.stepPulses;
        if clip.phase == nil or ((at - clip.phase) // steps.stepPulses) % steps.count ~= step - 1 then
            clip.phase, clip.seen = clip.pass, {};
        end
    end
    if clip.phase == nil or clip.lost then return; end
    local last = clip.seen[#clip.seen];
    if last ~= nil and last.lit == lit and last.at // 960 == at // 960 then return; end      -- un par temps
    clip.seen[#clip.seen + 1] = { at = at, bar = steps.mpcBar, step = step, lit = lit };
    if #clip.seen > 160 then table.remove(clip.seen, 1); end
    local count, shortest = steps.fits(clip);
    if count == 0 then
        -- Relance entre-temps, longueur changee, ou mesure mal comptee : reprendre
        clip.phase, clip.seen = nil, {};
        clip.misfits = clip.misfits + 1;
        if clip.misfits % 2 == 0 then
            clip.bars, clip.guess, clip.exists, clip.rows = nil, nil, 0, {};
            clip.lost = clip.misfits >= 6;
            steps.bar = 0;
            steps.lock();
            steps.goHome();
            steps.scan();
            steps.refresh();
        end
    elseif clip.bars == nil and count == 1 and shortest == 1 and not clip.relocked then
        -- Verte a chaque mesure : clip d'une mesure, ou boutons repasses en Follow. Verifier.
        clip.relocked = true;
        clip.phase, clip.pass, clip.seen = nil, nil, {};
        steps.lock();
        steps.goHome();
        steps.jobs[#steps.jobs + 1] = { kind = "back" };
    elseif clip.bars == nil and count == 1 then
        clip.bars, clip.guess = shortest, nil;
        if steps.bar >= shortest then
            steps.bar = shortest - 1;
            steps.goHome();
            steps.scan();
        end
        steps.refresh();
    elseif clip.bars ~= nil and #clip.seen >= 40 then
        clip.misfits = 0;
    end
end

-- La mesure et le step que joue le clip, ou nil
function steps.heard(pos)
    local clip = steps.clip();
    if steps.key:match(":0$") then return pos // steps.barPulses, pos // steps.stepPulses % steps.count + 1; end
    local start = clip.bars ~= nil and not clip.lost and clip.phase or clip.pass;
    if start == nil then return nil; end
    local at = steps.abs - start;
    local bar = at // steps.barPulses;
    if start == clip.phase and clip.bars ~= nil then bar = bar % clip.bars; end
    return bar, at // steps.stepPulses % steps.count + 1;
end

function steps.playhead()
    local column = nil;
    if steps.playing() then
        if not steps.rolling then                  -- Play : les clips repartent de leur debut
            local clip = steps.clip();
            clip.phase, clip.pass, clip.seen = nil, nil, {};
            clip.lost, clip.misfits = nil, 0;
            steps.last = nil;
        end
        steps.rolling = true;
        local bar, step = steps.heard(steps.position());
        if bar ~= nil and bar ~= steps.bar and steps.tracking() and steps.clip().phase ~= nil then
            steps.bar, steps.playColumn = bar, step;
            steps.refresh();
            return;
        end
        if bar == steps.bar then column = step; end
    else
        steps.rolling = false;
    end
    if column == steps.playColumn then return; end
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
    if #steps.jobs == 0 and steps.waiting() then return; end
    local check = steps.check;
    if #steps.jobs == 0 and check ~= nil then
        if steps.ticks < check.at then return; end             -- les lumieres ne suivent pas encore
        if check.pad ~= steps.lane or check.bar ~= steps.mpcBar or steps.ticks > check.at + 40 then
            steps.check = nil;
            return;
        end
        local light = steps.light(check.step);
        if light == steps.row(check.pad, check.bar)[check.step] then
            steps.check = nil;                     -- la MPC confirme
        elseif light ~= nil and steps.ticks > check.at + 12 then
            steps.check = nil;
            if steps.quiet and not check.again then
                steps.quiet, steps.lane = false, nil;          -- la frappe muette ne suffit donc pas
                steps.jobs[1] = { kind = "tap", pad = check.pad, bar = check.bar, step = check.step, again = true };
                return;
            end
            steps.row(check.pad, check.bar)[check.step] = light;
            steps.paintCell(check.pad, check.step);
            toast("Refuse par la MPC");
        end
        return;
    end
    if steps.runJob() then return; end
    -- Au repos : relire le pad choisi, un step a la fois, et suivre la lumiere verte
    if steps.ticks % 4 ~= 0 then return; end
    local clip = steps.clip();
    local step;
    if steps.rolling and (clip.bars == nil or clip.phase == nil or steps.ticks % 8 == 0) then
        local start = clip.phase or 0;
        local at = steps.position();
        if clip.phase ~= nil then at = steps.abs; end
        step = (at - start) // steps.stepPulses % steps.count + 1;
    end
    local under = step;
    if step == nil or steps.ticks % 32 == 0 then
        steps.cursor = steps.cursor % steps.count + 1;
        step = steps.cursor;
    end
    local known = steps.lane ~= nil and steps.shown(steps.lane);
    local pos = steps.rolling and steps.position() or nil;
    local dark;
    if known then dark = steps.read(steps.lane, steps.mpcBar, step); else dark = steps.light(step) ~= nil; end
    if not dark and step == steps.cursor then steps.cursor = steps.cursor - 1; end     -- verte : y revenir
    if pos ~= nil and (not dark or step == under) then steps.observe(step, not dark, pos); end
end

-- Les boutons de steps n'ecrivent que dans un clip : en creer un si l'emplacement choisi est vide
function steps.ensureClip()
    local matrix = mpc.clipMatrix;
    local x, y = int(matrix.GetSelectedClipColumn()), int(matrix.GetSelectedClipRow());
    if x >= 0 and y == 0 then return; end          -- l'arrangement
    if x < 0 or y < 0 then
        x, y = int(mpc.tracks.currentTrack.Index.value), 1;
        while y < matrix.GetRows() and matrix.HasClip(x, y) do y = y + 1; end
    elseif matrix.HasClip(x, y) then
        return;
    end
    matrix.CreateClip(x, y);
    matrix.SelectClip(x, y);
    steps.key = table.concat({ mpc.tracks.currentTrack.Index.value, x, y }, ":");
    steps.clips[steps.key] = nil;
    steps.bar, steps.jobs, steps.check, steps.home, steps.warned = 0, {}, nil, nil, false;
    for pad = 0, 127 do                            -- un clip neuf est vide : rien a lire
        local row = steps.row(pad, 0);
        for step = 1, steps.count do row[step] = false; end
        row.done = true;
    end
    steps.goHome();
    steps.wait(200);
    toast("Nouveau clip");
    steps.refresh();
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
            toast("MPC: va sur l'ecran Main");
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
        table.insert(steps.jobs, 1, { kind = "read", pad = pad, bars = { steps.bar } });
        mark("header", late.paintHeader);
        return;
    end
    if steps.recording() and pad ~= steps.lane then
        toast("Rec: ce pad seulement");
        return;
    end
    steps.blocked = nil;
    steps.ensureClip();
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
        if held[B.SHIFT] then                      -- comme Shift + Prev / Next sur la MPC
            steps.following = direction == "LEFT";
            toast(steps.following and "Suit la lecture" or "Reste sur la mesure");
            return;
        end
        if steps.tracking() then
            steps.following = false;
            toast("Reste sur la mesure");
        end
        if direction == "LEFT" and steps.bar == 0 then
            steps.reset(steps.key);                -- recaler sur la mesure 1
            return;
        end
        local clip = steps.clip();
        if direction == "RIGHT" then
            local again = steps.forceUntil ~= nil and steps.ticks <= steps.forceUntil;
            if clip.bars ~= nil and steps.bar + 1 >= clip.bars then
                if not again then                  -- la longueur a pu changer depuis : laisser essayer
                    steps.forceUntil = steps.ticks + 120;
                    toast("Fin: " .. clip.bars .. " mes. Encore ?");
                    return;
                end
                clip.exists, clip.guess = clip.bars - 1, clip.bars;
                clip.bars, clip.phase, clip.seen = nil, nil, {};
                for id in pairs(clip.rows) do
                    if id % 1000 > steps.bar then clip.rows[id] = nil; end
                end
            elseif clip.guess ~= nil and steps.bar + 1 >= clip.guess and again then
                clip.forced = steps.bar + 1;
            end
            if clip.guess ~= nil and steps.bar + 1 >= clip.guess then clip.guess = nil; end
            steps.forceUntil = nil;
        end
        steps.bar = steps.bar + (direction == "RIGHT" and 1 or -1);
    else
        local by = held[B.SHIFT] and 16 or steps.lanes;
        steps.first = clamp(steps.first + (direction == "UP" and by or -by), 0, 128 - steps.lanes);
    end
    steps.blocked = nil;
    steps.scan();
    steps.refresh();
end

-- Shift + bouton 2 : ce que le script croit, pour comprendre un probleme
function steps.report()
    local clip = steps.clip();
    toast(string.format("%s%s%d r%d %s %s/%s %s", steps.quiet == nil and "?" or steps.quiet and "o" or "n",
        steps.following and "s" or "f", #steps.jobs,
        steps.recording() and 1 or 0, steps.lane and steps.padName(steps.lane) or "-", steps.bar + 1,
        clip.bars or clip.guess and "~" .. clip.guess or "?", tostring(mpc.engineMode.CurrentMode.value)));
end

function late.failed(message)
    if page ~= "steps" or steps.failure == message then return; end
    steps.failure = message;                       -- une seule fois par erreur
    toast("Err " .. message:gsub("^.-:(%d+): ", "%1 "));
end

function steps.enter()
    steps.playColumn, steps.waitUntil, steps.last, steps.rolling = nil, nil, nil, false;
    steps.screen = nil;
    if not steps.safeScreen() and mpc.engineMode.CurrentPopup.value == noPopup then
        steps.screen = mpc.engineMode.CurrentMode.value;       -- rendu en quittant la page
        mpc.engineMode.RequestModeChange(modeMain);
        steps.wait(150);
    end
    local matrix = mpc.clipMatrix;
    local x, y = int(matrix.GetSelectedClipColumn()), int(matrix.GetSelectedClipRow());
    if x >= 0 and y > 0 and not matrix.HasClip(x, y) then toast("Clip vide: tape un pad"); end
    steps.lane = int(mpc.controlSurface.pads.LastHitPad()) - 1;
    if steps.lane < 0 then steps.lane = nil; end
    if steps.lane ~= nil then steps.first = steps.lane // steps.lanes * steps.lanes; end
    steps.reset(steps.selectedKey());
end

function steps.leave()
    if steps.home ~= nil and steps.home ~= steps.lane and not steps.recording() then
        if steps.free() then try("pad", steps.ensureLane, steps.home, 0); end
    end
    if steps.check == nil and steps.key ~= nil and steps.selectedKey() == steps.key then
        steps.clip().size = steps.size();
    end
    steps.jobs, steps.check, steps.home = {}, nil, nil;
    if steps.screen ~= nil and mpc.engineMode.CurrentMode.value == modeMain
        and mpc.engineMode.CurrentPopup.value == noPopup then
        mpc.engineMode.RequestModeChange(steps.screen);
    end
    steps.screen = nil;
end

-- Clavier de l'OXI (page Pads, firmware 1.5) ------------------------------------------------------
--
-- Un script ne peut ni jouer une note, ni lire ou changer Pad Perform. Ici l'OXI joue donc lui-meme de
-- vraies notes MIDI sur la piste : le script lui dit quelles notes jouent chaque pad (CMD_KEYS), et
-- tout se regle aux encodeurs. Type "MPC" rend les pads a la MPC, comme avant.

local keys = {
    command = 0x0F, featuresCC = 118,      -- CMD_KEYS et CC_FEATURES de proto.h
    usable = false,        -- le firmware sait le faire (CC 118)
    songs = nil,           -- tonique et gamme, communes a toutes les pistes
    tracks = {},           -- nom de piste -> reglages
    last = nil,            -- dernier reglage fait : modele des nouvelles pistes
    sent = {},             -- pad -> notes connues de l'OXI
    turned = {},           -- encodeur -> crans en attente
    types = { "MPC", "Notes", "Chromatic", "Chords", "Chrom Chords", "Progressions" },
    layouts = { "Quartes", "Octaves", "Pads 4x4", "Piano" },
    roots = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" },
    scales = {
        { "Major", 0, 2, 4, 5, 7, 9, 11 }, { "Minor", 0, 2, 3, 5, 7, 8, 10 },
        { "Harm Minor", 0, 2, 3, 5, 7, 8, 11 }, { "Melo Minor", 0, 2, 3, 5, 7, 9, 11 },
        { "Dorian", 0, 2, 3, 5, 7, 9, 10 }, { "Phrygian", 0, 1, 3, 5, 7, 8, 10 },
        { "Lydian", 0, 2, 4, 6, 7, 9, 11 }, { "Mixolydian", 0, 2, 4, 5, 7, 9, 10 },
        { "Locrian", 0, 1, 3, 5, 6, 8, 10 }, { "Maj Penta", 0, 2, 4, 7, 9 },
        { "Min Penta", 0, 3, 5, 7, 10 }, { "Blues", 0, 3, 5, 6, 7, 10 },
        { "Phryg Dom", 0, 1, 4, 5, 7, 8, 10 }, { "Hungarian", 0, 2, 3, 6, 7, 8, 11 },
        { "Dbl Harmonic", 0, 1, 4, 5, 7, 8, 11 }, { "Hirajoshi", 0, 2, 3, 7, 8 },
        { "In Sen", 0, 1, 5, 7, 10 }, { "Whole Tone", 0, 2, 4, 6, 8, 10 },
        { "Dim HW", 0, 1, 3, 4, 6, 7, 9, 10 }, { "Chromatic", 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 },
    },
    -- en degres de la gamme, depuis la note du pad
    chords = {
        { "Triad", 0, 2, 4 }, { "7th", 0, 2, 4, 6 }, { "9th", 0, 2, 4, 6, 8 }, { "Add9", 0, 2, 4, 8 },
        { "6th", 0, 2, 4, 5 }, { "Sus2", 0, 1, 4 }, { "Sus4", 0, 3, 4 }, { "Power", 0, 4, 7 }, { "Octave", 0, 7 },
    },
    -- en demi-tons
    chromChords = {
        { "Major", 0, 4, 7 }, { "Minor", 0, 3, 7 }, { "7", 0, 4, 7, 10 }, { "Maj7", 0, 4, 7, 11 },
        { "Min7", 0, 3, 7, 10 }, { "9", 0, 4, 7, 10, 14 }, { "Maj9", 0, 4, 7, 11, 14 }, { "Min9", 0, 3, 7, 10, 14 },
        { "6", 0, 4, 7, 9 }, { "Min6", 0, 3, 7, 9 }, { "Sus2", 0, 2, 7 }, { "Sus4", 0, 5, 7 }, { "Dim", 0, 3, 6 },
        { "Dim7", 0, 3, 6, 9 }, { "Min7b5", 0, 3, 6, 10 }, { "Aug", 0, 4, 8 }, { "Power", 0, 7, 12 },
    },
    voicings = { "Normal", "Renvers 1", "Renvers 2", "Ouvert", "+ Basse" },
    -- une ligne de pads chacune, de bas en haut ; degres 1 a 7
    progressions = { { 1, 5, 6, 4 }, { 1, 6, 4, 5 }, { 6, 4, 1, 5 }, { 2, 5, 1, 6 }, { 1, 4, 5, 4 }, { 1, 7, 6, 7 },
        { 1, 3, 4, 5 }, { 4, 5, 3, 6 } },
    piano = { [0] = 0, 2, 4, 5, 7, 9, 11 },
    sharps = { [0] = 1, 3, false, 6, 8, 10, false },     -- touche noire au-dessus a droite de chaque blanche
};

function keys.indexOf(list, name, default)
    for i, item in ipairs(list) do
        if (type(item) == "table" and item[1] or item):lower() == tostring(name):lower() then return i; end
    end
    return default;
end

-- Reglages de la piste choisie, ou nil : piste Drum, audio... ou firmware trop ancien
function keys.record()
    if not keys.usable then return nil; end
    local track = mpc.tracks.currentTrack;
    local kind, name = track.Type.value, tostring(track.Name.value or "");
    if kind ~= "Plugin" and kind ~= "Keygroup" and kind ~= "MIDI" and kind ~= "CV" then return nil; end
    if keys.songs == nil then
        keys.songs = { root = keys.indexOf(keys.roots, settings.keysRoot, 1) - 1,
            scale = keys.indexOf(keys.scales, settings.keysScale, 1) };
        keys.last = { type = keys.indexOf(keys.types, settings.keysType, 2),
            layout = keys.indexOf(keys.layouts, settings.keysLayout, 1), chord = 1, voicing = 1 };
    end
    local record = keys.tracks[name];
    if record == nil then
        if keys.isTakt() then
            -- MPCtakt : Chromatic, C, une note par pad depuis C-2, comme ses banques
            record = { type = 3, layout = 3, octave = -2, chord = 1, voicing = 1, root = 0, scale = #keys.scales };
        else
            local l = keys.last;
            record = { type = l.type, layout = l.layout, octave = settings.keysOctave, chord = l.chord, voicing = l.voicing };
        end
        keys.tracks[name] = record;
    end
    return record;
end

function keys.isTakt()
    return mpc.tracks.currentTrack.Type.value == "Plugin"
        and tostring(mpc.tracks.currentTrack.Name.value):lower():find(tostring(settings.taktName):lower(), 1, true) ~= nil;
end

-- Le pad de chaque banque joue-t-il la note que MPCtakt attend ? Alors ses couleurs sont justes
function keys.likeTakt(record)
    return record.type == 3 and record.layout == 3 and record.octave == -2 and (record.root or keys.songs.root) == 0;
end

-- Le clavier joue-t-il en ce moment ?
function keys.active()
    if page ~= "pads" or mpc.engineMode.CurrentMode.value == modePadMute then return nil; end
    local record = keys.record();
    return record ~= nil and record.type > 1 and record or nil;
end

function keys.key(record)
    return record.root or keys.songs.root, keys.scales[record.scale or keys.songs.scale];
end

-- Degre de la gamme -> demi-tons au-dessus de la tonique
function keys.degree(scale, d)
    local n = #scale - 1;
    return d // n * 12 + scale[d % n + 2];
end

-- Position d'un pad dans la suite des notes, selon la disposition ; nil : pad muet
function keys.position(record, column, row, chromatic, perOctave)
    local up = 7 - row;
    if record.layout == 1 then return column + up * (chromatic and 5 or 3); end
    if record.layout == 2 then return column + up * perOctave; end
    return virtualPad(column, row);
end

function keys.spread(notes, voicing)
    if voicing == 2 or voicing == 3 then
        for i = 1, math.min(voicing - 1, #notes - 1) do notes[i] = notes[i] + 12; end
    elseif voicing == 4 and #notes > 2 then
        notes[2] = notes[2] + 12;
    elseif voicing == 5 then
        table.insert(notes, 1, notes[1] - 12);
    end
    return notes;
end

-- Notes d'un pad, et ce qui decide de sa couleur : "root", "in", "out"
function keys.notes(record, column, row)
    local root, scale = keys.key(record);
    local base = (record.octave + 2) * 12 + root;
    local steps, notes, role = #scale - 1, {}, "in";
    if record.type == 6 then
        -- 4 accords par progression : simples, avec 7e, renverses, puis une octave plus haut
        local d = (keys.progressions[8 - row][column % 4 + 1] - 1) % steps;
        local form = column // 4;
        for _, step in ipairs(form == 1 and { 0, 2, 4, 6 } or { 0, 2, 4 }) do
            notes[#notes + 1] = base + keys.degree(scale, d + step) + (form == 3 and 12 or 0);
        end
        keys.spread(notes, form == 2 and 2 or record.voicing);
        role = d == 0 and "root" or "in";
    elseif record.layout == 4 then
        -- Piano : deux lignes par octave de clavier, les noires au-dessus des blanches
        local up = 7 - row;
        local octave, white = up // 2 * 2 + column // 7, column % 7;
        local semitone = up % 2 == 0 and keys.piano[white] or keys.sharps[white];
        if not semitone then return {}, "none"; end
        local note = (record.octave + 2 + octave) * 12 + semitone;
        local degree = nil;
        for i = 2, #scale do if scale[i] == (note - root) % 12 then degree = i - 2; end end
        role = degree == nil and "out" or degree == 0 and "root" or "in";
        if degree == nil and (record.type == 2 or record.type == 4) then return {}, "none"; end
        notes = keys.build(record, scale, note, degree);
    elseif record.type == 2 or record.type == 4 then
        local d = keys.position(record, column, row, false, steps);
        role = d % steps == 0 and "root" or "in";
        notes = keys.build(record, scale, base + keys.degree(scale, d), d % steps);
    else
        local p = keys.position(record, column, row, true, 12);
        role = "out";
        for i = 2, #scale do if scale[i] == p % 12 then role = i == 2 and "root" or "in"; end end
        notes = keys.build(record, scale, base + p, nil);
    end
    local kept = {};
    for _, note in ipairs(notes) do
        if note >= 0 and note <= 127 then kept[#kept + 1] = note; end
    end
    -- un accord dont la fondamentale sort du clavier ne veut plus rien dire
    if #kept < #notes and (#kept == 0 or notes[1] > 127) then return {}, "none"; end
    return kept, role;
end

-- L'accord ou la note dont la fondamentale est `note`, le degre `d` de la gamme
function keys.build(record, scale, note, d)
    local notes = {};
    if record.type == 4 then
        local chord = keys.chords[math.min(record.chord, #keys.chords)];
        for i = 2, #chord do notes[#notes + 1] = note + keys.degree(scale, d + chord[i]) - keys.degree(scale, d); end
        return keys.spread(notes, record.voicing);
    elseif record.type == 5 then
        local chord = keys.chromChords[math.min(record.chord, #keys.chromChords)];
        for i = 2, #chord do notes[#notes + 1] = note + chord[i]; end
        return keys.spread(notes, record.voicing);
    end
    return { note };
end

function keys.paint(record)
    local track = currentTrack();
    local colour = track ~= nil and track.Colour.value or 0;
    local look = { root = colourOf(colour, 0.9), ["in"] = { 34, 34, 34 }, out = { 7, 7, 7 }, none = off };
    for column = 0, columns - 1 do
        for row = 0, 7 do
            local _, role = keys.notes(record, column, row);
            if record.type == 6 then
                -- un groupe de 4 sur deux plus clair, pour s'y retrouver
                look["in"] = column // 4 % 2 == 0 and { 40, 40, 40 } or { 16, 16, 30 };
            end
            setPad(column, row, look[role]);
        end
    end
end

-- Tenir l'OXI au courant ; rend la route des pads : 1 MPC, 3 clavier
function keys.sync()
    local record = keys.active();
    if record == nil then return 1; end
    local out, size = {}, 0;
    local function push()
        if size > 0 then send(keys.command, table.concat(out)); end
        out, size = {}, 0;
    end
    for pad = 0, columns * 8 - 1 do
        local notes = keys.notes(record, pad % columns, pad // columns);
        local entry = string.char(#notes, table.unpack(notes));
        if keys.sent[pad] ~= entry then
            keys.sent[pad] = entry;
            if size + 1 + #entry > 240 then push(); end
            out[#out + 1] = string.char(pad) .. entry;
            size = size + 1 + #entry;
        end
    end
    push();
    return 3;
end

-- Reglages aux encodeurs : deux ecrans, Shift + Keyboard passe de l'un a l'autre puis ferme
function keys.fields()
    local record = keys.record();
    if record == nil then return {}; end
    local root, scale = keys.key(record);
    if encoderMode == "keys1" then
        return {
            { "Type", keys.types[record.type], record.type, #keys.types, function(v) record.type = v; end },
            { "Tonique", keys.roots[root + 1], root + 1, 12, function(v)
                if record.root ~= nil then record.root = v - 1; else keys.songs.root = v - 1; end end },
            { "Gamme", scale[1], record.scale or keys.songs.scale, #keys.scales, function(v)
                if record.scale ~= nil then record.scale = v; else keys.songs.scale = v; end end },
            { "Octave", tostring(record.octave), record.octave + 3, 9, function(v) record.octave = v - 3; end },
        };
    end
    local chords = record.type == 5 and keys.chromChords or keys.chords;
    local chord = math.min(record.chord, #chords);
    local chordal = record.type == 4 or record.type == 5;
    return {
        { "Disposition", record.type == 6 and "-" or keys.layouts[record.layout], record.layout, #keys.layouts,
            record.type ~= 6 and function(v) record.layout = v; end or nil },
        { "Accord", chordal and chords[chord][1] or "-", chord, #chords, chordal and function(v) record.chord = v; end or nil },
        { "Voicing", record.type >= 4 and keys.voicings[record.voicing] or "-", record.voicing, #keys.voicings,
            record.type >= 4 and function(v) record.voicing = v; end or nil },
        { "Velocite", tostring(settings.padVelocity), settings.padVelocity, 127, function(v) settings.padVelocity = v; end, true },
    };
end

function keys.turn(encoder, ticks)
    local field = keys.fields()[encoder + 1];
    if field == nil or field[5] == nil then return; end
    local by = ticks;
    if not field[6] then                           -- une liste : deux crans par pas, sans acceleration
        local sum = (keys.turned[encoder] or 0) + (ticks > 0 and 1 or -1);
        if sum * ticks < 0 then sum = ticks > 0 and 1 or -1; end
        if math.abs(sum) < 2 then
            keys.turned[encoder] = sum;
            return;
        end
        keys.turned[encoder], by = 0, ticks > 0 and 1 or -1;
    end
    local value = clamp(field[3] + by, 1, field[4]);
    if value == field[3] then return; end
    field[5](value);
    if not keys.isTakt() then keys.last = keys.record(); end
    keys.changed();
end

function late.virtualShown()
    local record = keys.active();
    return record == nil or keys.isTakt() and keys.likeTakt(record);
end

function late.taktNotes()
    local record = keys.active();
    return record == nil or keys.likeTakt(record);
end

function keys.changed()
    mark("header", late.paintHeader);
    mark("buttons", late.paintButtons);
    mark("route", late.sendRoute);
    mark("grid", late.paintGrid);
    mark("encoders", late.paintEncoders);
end

function keys.shift(by)
    local record = keys.active();
    if record == nil or late.virtualShown() then return; end    -- MPCtakt : ses pads ne se decalent pas
    record.octave = clamp(record.octave + by, -2, 6);
    toast("Octave " .. record.octave);
    keys.changed();
end

function keys.title(record)
    local root, scale = keys.key(record);
    if keys.isTakt() and keys.likeTakt(record) then return "MPCTAKT C-2"; end
    local kind = ({ "", "", "", "ACC ", "ACC ", "PROG " })[record.type];
    return kind .. keys.roots[root + 1] .. " " .. scale[1] .. " " .. record.octave;
end

-- Ecran et boutons -----------------------------------------------------------------------------

local function paintHeader()
    sendOverlay();                 -- la piste, la page ou le mode ont pu changer
    if page == "gen" then
        -- Remplace par les textes de MPCbeatGen tant qu'il repond
        setText(txtHeader, "GENERATIF", 16);
        setText(txtInfo, "MPCbeatGen: OXI Control", 21);
        setText(txtTag, "GEN", 3);
        return;
    end
    if page == "pads" then
        local record = keys.active();
        setText(txtHeader, mpc.engineMode.CurrentMode.value == modePadMute and "PADS: MUTES"
            or record ~= nil and keys.title(record) or "PADS A-H", 17);
        -- la piste ou son nom ont pu changer : autres notes, autres couleurs
        local state = record ~= nil and tostring(mpc.tracks.currentTrack.Name.value) or "";
        if state ~= keys.state then
            keys.state = state;
            keys.changed();
        end
    elseif page == "steps" then
        local bars = steps.key ~= nil and steps.clip().bars;
        local line = string.format("%d/%s %s-%s", steps.bar + 1, bars or "?", steps.padName(steps.first),
            steps.padName(steps.first + steps.lanes - 1));
        setText(txtHeader, #line <= 11 and "STEPS " .. line or "ST " .. line, 17);
    else
        local x, y = aperture.OriginX.value, aperture.OriginY.value;
        setText(txtHeader, string.format(launchView and "P%d-%d A L%d-%d" or "P%d-%d L%d-%d",
            x + 1, x + gridColumns(), y, y + visibleRows() - 1), 16);
    end
    setText(txtInfo, mpc.tracks.currentTrack.Name.value, 21);
    local tag = encoderMode == "mix" and "MIX" or encoderMode:find("keys", 1, true) and "KEY" or "Q" .. (qlinkBank + 1);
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
    setButton(L.KEYBOARD, page == "pads" and (encoderMode:find("keys", 1, true) and 2 or 1) or 0);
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
        setButton(L.RIGHT, steps.key == nil or steps.limit() == nil or steps.bar + 1 < steps.limit());
        return;
    end
    local record = not late.virtualShown() and keys.active() or nil;
    setButton(L.UP, clips and truthy(aperture.CanMoveUp.value) or record ~= nil and record.octave < 6);
    setButton(L.DOWN, clips and truthy(aperture.CanMoveDown.value) or record ~= nil and record.octave > -2);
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
    elseif encoderMode:find("keys", 1, true) then
        local field = keys.fields()[encoder + 1];
        if field ~= nil then
            name, value = field[1], field[2];
            bar = field[5] ~= nil and (field[3] - 1) * 127 // math.max(1, field[4] - 1) or 0;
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
late.paintEncoders = paintEncoders;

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
        elseif encoderMode == "qlinks" then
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
        local record = keys.active();
        if record ~= nil and not (keys.isTakt() and keys.likeTakt(record)) then
            keys.paint(record);
            return;
        end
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

late.paintGrid = paintGrid;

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
    if page == "gen" then
        -- Page 3 : le firmware montre ce que MPCbeatGen dessine ; sans lui, tout reste eteint
        for column = 0, columns - 1 do
            for row = 0, 7 do setPad(column, row, off); end
        end
        windowChanged();
        return;
    end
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
    if page == "pads" then keys.changed(); end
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
    bind("global", mpc.tracks.currentTrack.Type, "header", paintHeader);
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
    if page == "gen" then return; end   -- les fleches sont pour MPCbeatGen
    if page == "pads" then
        if direction == "LEFT" then mpc.tracks.currentTrack.Previous(); end
        if direction == "RIGHT" then mpc.tracks.currentTrack.Next(); end
        if direction == "UP" then keys.shift(1); end
        if direction == "DOWN" then keys.shift(-1); end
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
    local spec = string.char(page == "pads" and keys.sync() or page == "gen" and 2 or 0, clamp(settings.padVelocity, 1, 127));
    if spec ~= routeCache then
        routeCache = spec;
        send(cmdPadRoute, spec);
    end
    sendOverlay();
end
late.sendRoute = sendRoute;

local function setPage(newPage)
    if page == newPage then return; end
    late.closeKeys();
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
    late.closeKeys();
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
    mark("buttons", paintButtons);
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

function late.closeKeys()
    if encoderMode:find("keys", 1, true) then setEncoders("qlinks", qlinkBank); end
end

local pressed = {
    [B.PLAY] = function()
        if held[B.SHIFT] then mpc.controlSurface.tapTempo.Press(); else mpc.sequencer.TogglePlay(); end
    end,
    [B.STOP] = stopPressed,
    [B.UNDO] = function()
        if page == "gen" then return; end   -- l'Undo de MPCbeatGen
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
        if page == "steps" and held[B.SHIFT] then
            steps.report();
        elseif page == "steps" then
            toast("Relecture");
            if not steps.safeScreen() then
                mpc.engineMode.RequestModeChange(modeMain);
                steps.wait(150);
            end
            steps.reset(steps.selectedKey(), true);
        else
            setPage("steps");
        end
    end,
    [B.SEQ3] = function() setPage(page == "gen" and "clips" or "gen"); end,
    [B.SEQ4] = function() toast("Effets: plus tard"); end,
    [B.KEYBOARD] = function()
        if not held[B.SHIFT] then
            setPage(page == "pads" and "clips" or "pads");
            return;
        end
        setPage("pads");
        local track = currentTrack();
        if keys.record() ~= nil then
            if encoderMode == "keys2" then late.closeKeys();
            else setEncoders(encoderMode == "keys1" and "keys2" or "keys1", qlinkBank); end
            return;
        elseif track ~= nil and keys.usable then
            toast("Piste " .. tostring(track.Type.value) .. ": pads MPC");
            return;
        end
        -- Ancien firmware : la fenetre Pad Perform de la MPC, que les pads suivent
        local popup = mpc.engineMode.CurrentPopup.value;
        if popup == "Pad Perform" then
            mpc.ui.popups.CloseCurrentPopup();
            return;
        elseif popup ~= noPopup then
            toast("Ferme d'abord la fenetre");
            return;
        end
        if track ~= nil and track.Type.value == "Drum" then
            toast("Sans effet: piste Drum");
            return;
        end
        mpc.engineMode.RequestModeChange("Pad Perform");
        toast("Regle sur l'ecran MPC");
    end,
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
    transportCache, routeCache, overlayCache = nil, nil, nil;
    keys.sent = {};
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
    steps.clips, steps.jobs, steps.key, steps.lane, steps.home, steps.check = {}, {}, nil, nil, nil, nil;
    padCache, buttonCache, textCache, barCache = {}, {}, {}, {};
    transportCache, routeCache, overlayCache = nil, nil, nil;
    keys.sent = {};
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
    elseif cc == keys.featuresCC then
        local usable = value & 1 == 1;
        if usable ~= keys.usable then
            keys.usable = usable;
            keys.changed();
        end
    elseif cc < ccEncoder or cc >= ccEncoder + encoderCount then
        return;
    elseif trackEncoders[cc - ccEncoder] then
        -- Une piste par cran, sans tenir compte de l'acceleration
        try("track", value < 64 and mpc.tracks.currentTrack.Next or mpc.tracks.currentTrack.Previous);
    elseif encoderMode:find("keys", 1, true) then
        try("keys", keys.turn, cc - ccEncoder, value < 64 and value or value - 128);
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
    -- Page 3 (canal ovl.ch) : pris par le script, qui les ignore, pour qu'ils n'aillent pas jouer sur la piste ;
    -- MPCbeatGen ecoute lui-meme le port de l'OXI
    for note = 0, 127 do oxiOneMpc.mappings.script.AddNoteToScript(ovl.ch, note); end
    for cc = ccEncoder, ccEncoder + encoderCount - 1 do oxiOneMpc.mappings.script.AddCCToScript(ovl.ch, cc); end
    oxiOneMpc.mappings.script.AddCCToScript(ovl.ch, ovl.cc);
    oxiOneMpc.mappings.script.AddCCToScript(chScript, ccHello);
    oxiOneMpc.mappings.script.AddCCToScript(chScript, keys.featuresCC);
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
    for note = 0, 127 do oxiOneMpc.mappings.script.RemoveNoteToScript(ovl.ch, note); end
    for cc = ccEncoder, ccEncoder + encoderCount - 1 do oxiOneMpc.mappings.script.RemoveCCToScript(ovl.ch, cc); end
    oxiOneMpc.mappings.script.RemoveCCToScript(ovl.ch, ovl.cc);
    oxiOneMpc.mappings.script.RemoveCCToScript(chScript, ccHello);
    oxiOneMpc.mappings.script.RemoveCCToScript(chScript, keys.featuresCC);
    if ready then
        if settings.showWindow then aperture.Hide(); end
        send(cmdBye);
    end
    ready = false;
end
