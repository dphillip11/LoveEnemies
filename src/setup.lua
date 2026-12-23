local Archetypes = require("src.archetypes")
local Collision = require("src.collision")
local Levels = require("src.levels")
local Tilemap = require("src.tilemap")
local Platforms = require("src.platforms")
local Hazards = require("src.hazards")
local Decor = require("src.decor")
local Objective = require("src.objective")
local Boss = require("src.boss")
local Chase = require("src.chase")
local Lure = require("src.lure")
local UI = require("src.ui")

local Setup = {}
Setup.__index = Setup

Setup.DEFAULT_PLAYER_SPAWN = {
    tx = 11,
    ty = 21,
    archetype = "walk_jump_ranged",
}

Setup.DEFAULT_ENEMY_SPAWNS = {
    { archetype = "walk_melee",       tx = 35, ty = 21 },
    { archetype = "walk_ranged",      tx = 16, ty = 10 },
    { archetype = "jump_melee",       tx = 36, ty = 17 },
    { archetype = "walk_jump_ranged", tx = 35, ty = 8  },
    { archetype = "fly_ranged",       tx = 12, ty = 4  },
    { archetype = "fly_melee",        tx = 29, ty = 4  },
}

-- Editable per-actor stats shown on the config screen
Setup.STATS = {
    { key = "maxHp",   label = "Max HP",     step = 5,    min = 10,  max = 999, decimals = 0 },
    { key = "moveSpeed", label = "Move Speed", step = 10, min = 20,  max = 600, decimals = 0 },
    { key = "damage",  label = "Damage",      step = 2,    min = 0,   max = 200, decimals = 0 },
    { key = "cooldown", label = "Atk Cooldown", step = 0.04, min = 0.05, max = 3.0, decimals = 2 },
}

-- Editable patrol area fields (enemies only). The patrol area is a tile-aligned
-- bounding box (inclusive tile bounds); aggro is the detection radius in pixels.
Setup.PATROL_FIELDS = {
    { key = "tx1",   label = "Patrol Min X", step = 1,  min = 1,  max = 240, decimals = 0, store = "patrol" },
    { key = "ty1",   label = "Patrol Min Y", step = 1,  min = 1,  max = 120, decimals = 0, store = "patrol" },
    { key = "tx2",   label = "Patrol Max X", step = 1,  min = 1,  max = 240, decimals = 0, store = "patrol" },
    { key = "ty2",   label = "Patrol Max Y", step = 1,  min = 1,  max = 120, decimals = 0, store = "patrol" },
    { key = "aggro", label = "Aggro Range",  step = 20, min = 60, max = 900, decimals = 0, store = "patrol" },
    { key = "aggroCooldown", label = "Aggro Cooldown", step = 0.5, min = 0, max = 20, decimals = 1, store = "patrol" },
}

Setup.DEFAULT_PATROL = { halfW = 4, halfH = 3, aggro = 340, aggroCooldown = 5.0 }

Setup.DEFAULT_OBJECTIVE = {
    enabled = true,
    carrierIndex = 1,
}

-- HUD button hitboxes (screen coordinates)
Setup.BTN_CLEAR   = { x = 884,  y = 4, w = 70,  h = 24 }
Setup.BTN_DEFAULT = { x = 958,  y = 4, w = 92,  h = 24 }
Setup.BTN_SAVE    = { x = 1054, y = 4, w = 92,  h = 24 }
Setup.BTN_START   = { x = 1152, y = 4, w = 120, h = 24 }

Setup.STAT_PANEL = { x = 876, y = 64, w = 392, h = 400 }
local STAT_ROW_H = 26
local STAT_FIRST_ROW_Y = 76
local STAT_PATROL_ROW_Y = 216

local function statRowRect(i)
    local p = Setup.STAT_PANEL
    local y
    if i <= #Setup.STATS then
        y = p.y + STAT_FIRST_ROW_Y + (i - 1) * STAT_ROW_H
    else
        y = p.y + STAT_PATROL_ROW_Y + (i - #Setup.STATS - 1) * STAT_ROW_H
    end
    return { x = p.x + 12, y = y, w = p.w - 24, h = STAT_ROW_H - 2 }
end

local function statButtonRects(i)
    local r = statRowRect(i)
    local minus = { x = r.x + r.w - 104, y = r.y - 1, w = 22, h = r.h + 2 }
    local plus = { x = r.x + r.w - 44, y = r.y - 1, w = 22, h = r.h + 2 }
    return minus, plus
end

local function pointInRect(px, py, r)
    if not r then return false end
    return px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h
end

Setup.TOOLS = { "actors", "tiles", "platforms", "hazards", "decor", "goal", "chase", "boss" }
Setup.BTN_ACTORS = { x = 8, y = 34, w = 98, h = 22 }
Setup.BTN_TILES = { x = 110, y = 34, w = 86, h = 22 }
Setup.BTN_PLATFORMS = { x = 200, y = 34, w = 120, h = 22 }
Setup.BTN_HAZARDS = { x = 324, y = 34, w = 104, h = 22 }
Setup.BTN_DECOR = { x = 432, y = 34, w = 106, h = 22 }
Setup.BTN_ADD_COLS = { x = 560, y = 34, w = 92, h = 22 }
Setup.BTN_ADD_ROWS = { x = 656, y = 34, w = 92, h = 22 }
Setup.BTN_GOAL = { x = 752, y = 34, w = 112, h = 22 }
Setup.BTN_CHASE = { x = 876, y = 34, w = 112, h = 22 }
Setup.BTN_BOSS = { x = 992, y = 34, w = 112, h = 22 }

-- Chase demon tool. Demon fields come first; the selected section's follow.
Setup.CHASE_PANEL = { x = 876, y = 64, w = 392, h = 476 }
Setup.CHASE_BTN_TOGGLE = { x = 886, y = 116, w = 176, h = 24 }
Setup.CHASE_BTN_ADD_SECTION = { x = 1072, y = 116, w = 186, h = 24 }
Setup.CHASE_LIST_ROWS = 6
Setup.CHASE_FIELDS = {
    { key = "startX",   label = "Start X",      step = 16,  min = -2000, max = 8000, decimals = 0 },
    { key = "delay",    label = "Delay s",      step = 0.1, min = 0,     max = 30,   decimals = 1 },
    { key = "gap",      label = "Target gap",   step = 10,  min = 50,    max = 2000, decimals = 0 },
    { key = "minSpeed", label = "Min speed",    step = 5,   min = 0,     max = 1000, decimals = 0 },
    { key = "maxSpeed", label = "Max speed",    step = 5,   min = 0,     max = 1000, decimals = 0 },
}
Setup.CHASE_SECTION_FIELDS = {
    { key = "tx",    label = "Section column", step = 1, min = 1, max = 240,  decimals = 0 },
    { key = "speed", label = "Section speed",  step = 5, min = 0, max = 1000, decimals = 0 },
}

Setup.GOAL_PANEL = { x = 876, y = 64, w = 392, h = 376 }
Setup.GOAL_BTN_TOGGLE = { x = 886, y = 116, w = 176, h = 24 }
Setup.GOAL_BTN_CARRIER = { x = 1072, y = 116, w = 186, h = 24 }

Setup.VIEW_W = 1280
Setup.VIEW_H = 704
Setup.WORLD_TOP = 32
Setup.WORLD_BOTTOM = 686
Setup.HELP_Y = 686
Setup.GROW_STEP = 8
Setup.PAN_SPEED = 64

Setup.TILE_PANEL = { x = 876, y = 64, w = 392, h = 200 }
Setup.PLATFORM_PANEL = { x = 876, y = 64, w = 392, h = 300 }
Setup.PLATFORM_BTN_ADD_GLIDE = { x = 886, y = 102, w = 88, h = 22 }
Setup.PLATFORM_BTN_ADD_SWING = { x = 978, y = 102, w = 88, h = 22 }
Setup.PLATFORM_BTN_ADD_CRUMBLE = { x = 1070, y = 102, w = 96, h = 22 }
Setup.PLATFORM_BTN_DELETE = { x = 1170, y = 102, w = 88, h = 22 }

Setup.PLATFORM_FIELDS = {
    glide = {
        { key = "w",      label = "Width",  step = 4,    min = 16, max = 320, decimals = 0 },
        { key = "period", label = "Period", step = 0.2,  min = 0.4, max = 20, decimals = 1 },
        { key = "phase",  label = "Phase",  step = 0.05, min = 0,   max = 1,  decimals = 2 },
    },
    swing = {
        { key = "w",        label = "Width",     step = 4,    min = 16,  max = 320, decimals = 0 },
        { key = "length",   label = "Length",    step = 8,    min = 32,  max = 420, decimals = 0 },
        { key = "maxAngle", label = "Max Angle", step = 0.02, min = 0.05, max = 1.4, decimals = 2 },
        { key = "omega",    label = "Omega",     step = 0.05, min = 0.2, max = 6,   decimals = 2 },
    },
    crumble = {
        { key = "w", label = "Width", step = 4, min = 16, max = 320, decimals = 0 },
    },
}

Setup.HAZARD_PANEL = { x = 876, y = 64, w = 392, h = 440 }
Setup.HAZARD_BTN_ADD_BOUNCE = { x = 886, y = 102, w = 92, h = 22 }
Setup.HAZARD_BTN_ADD_SPIKE = { x = 982, y = 102, w = 82, h = 22 }
Setup.HAZARD_BTN_ADD_WATER = { x = 1068, y = 102, w = 82, h = 22 }
Setup.HAZARD_BTN_DELETE = { x = 1154, y = 102, w = 104, h = 22 }
Setup.HAZARD_BTN_ADD_GATE = { x = 886, y = 128, w = 58, h = 22 }
Setup.HAZARD_BTN_ADD_LEVER = { x = 946, y = 128, w = 58, h = 22 }
Setup.HAZARD_BTN_ADD_PLATE = { x = 1006, y = 128, w = 58, h = 22 }
Setup.HAZARD_BTN_ADD_ECHO = { x = 1066, y = 128, w = 58, h = 22 }
Setup.HAZARD_BTN_ADD_TARGET = { x = 1126, y = 128, w = 64, h = 22 }
Setup.HAZARD_BTN_ADD_NET = { x = 1192, y = 128, w = 66, h = 22 }
Setup.HAZARD_BTN_ADD_LAVA = { x = 886, y = 154, w = 120, h = 22 }
Setup.HAZARD_BTN_ADD_FIREBALL = { x = 1012, y = 154, w = 120, h = 22 }
Setup.HAZARD_BTN_ADD_SHIFTER = { x = 1138, y = 154, w = 120, h = 22 }

local CHANNEL_FIELD = { key = "channel", label = "Channel", values = { "", "A", "B", "C", "D" }, decimals = 0 }
local PULSE_FIELD = { key = "pulse", label = "Pulse s", step = 0.5, min = 0, max = 30, decimals = 1 }

Setup.HAZARD_FIELDS = {
    lava = {
        { key = "w",      label = "Width",  step = 8,  min = 16, max = 2048, decimals = 0 },
        { key = "h",      label = "Height", step = 8,  min = 8,  max = 512,  decimals = 0 },
        { key = "damage", label = "Damage", step = 5,  min = 0,  max = 200,  decimals = 0 },
        { key = "launch", label = "Launch", step = 20, min = 0,  max = 1200, decimals = 0 },
    },
    fireball = {
        { key = "rise",   label = "Rise",     step = 8,    min = 16,  max = 800, decimals = 0 },
        { key = "flight", label = "Flight s", step = 0.1,  min = 0.3, max = 6,   decimals = 1 },
        { key = "period", label = "Period",   step = 0.1,  min = 0.3, max = 20,  decimals = 1 },
        { key = "phase",  label = "Phase",    step = 0.05, min = 0,   max = 1,   decimals = 2 },
        { key = "damage", label = "Damage",   step = 5,    min = 0,   max = 200, decimals = 0 },
    },
    shifter = {
        { key = "w",        label = "Width",     step = 8,   min = 8,     max = 1024, decimals = 0 },
        { key = "h",        label = "Height",    step = 8,   min = 8,     max = 1024, decimals = 0 },
        { key = "dx",       label = "Move X",    step = 8,   min = -2048, max = 2048, decimals = 0 },
        { key = "dy",       label = "Move Y",    step = 8,   min = -2048, max = 2048, decimals = 0 },
        { key = "time",     label = "Time s",    step = 0.1, min = 0.05,  max = 20,   decimals = 2 },
        { key = "triggerX", label = "Trigger X", step = 16,  min = 0,     max = 7680, decimals = 0 },
    },
    bounce = {
        { key = "w",        label = "Width",    step = 8,  min = 16, max = 512, decimals = 0 },
        { key = "h",        label = "Height",   step = 4,  min = 8,  max = 128, decimals = 0 },
        { key = "angle",    label = "Angle",    step = 15, min = 0,  max = 360, decimals = 0, wrap = 360 },
        { key = "strength", label = "Strength", step = 50, min = 100, max = 2400, decimals = 0 },
        CHANNEL_FIELD,
        { key = "redirectAngle", label = "Active Angle", step = 15, min = 0, max = 360, decimals = 0, wrap = 360 },
    },
    spike = {
        { key = "w",      label = "Width",  step = 8,  min = 16, max = 512, decimals = 0 },
        { key = "h",      label = "Height", step = 4,  min = 8,  max = 128, decimals = 0 },
        { key = "damage", label = "Damage", step = 5,  min = 0,  max = 200, decimals = 0 },
        CHANNEL_FIELD,
    },
    water = {
        { key = "w",        label = "Width",     step = 8,  min = 24,  max = 640, decimals = 0 },
        { key = "h",        label = "Height",    step = 8,  min = 24,  max = 400, decimals = 0 },
        { key = "buoyancy", label = "Buoyancy",  step = 50, min = 50,  max = 2400, decimals = 0 },
    },
    net = {
        { key = "w", label = "Width", step = 8, min = 24, max = 512, decimals = 0 },
        { key = "h", label = "Height", step = 8, min = 24, max = 256, decimals = 0 },
        CHANNEL_FIELD,
    },
    gate = {
        { key = "w", label = "Width", step = 4, min = 8, max = 512, decimals = 0 },
        { key = "h", label = "Height", step = 8, min = 8, max = 512, decimals = 0 },
        CHANNEL_FIELD,
        { key = "invert", label = "Mode", values = { false, true },
          valueLabels = { [false] = "Normal", [true] = "Inverted" }, decimals = 0 },
    },
    lever = {
        { key = "w", label = "Width", step = 2, min = 8, max = 128, decimals = 0 },
        { key = "h", label = "Height", step = 2, min = 8, max = 128, decimals = 0 },
        CHANNEL_FIELD,
        PULSE_FIELD,
    },
    plate = {
        { key = "w", label = "Width", step = 4, min = 16, max = 256, decimals = 0 },
        { key = "h", label = "Height", step = 2, min = 8, max = 64, decimals = 0 },
        CHANNEL_FIELD,
        PULSE_FIELD,
    },
    echo_sensor = {
        { key = "w", label = "Width", step = 2, min = 12, max = 128, decimals = 0 },
        { key = "h", label = "Height", step = 2, min = 12, max = 128, decimals = 0 },
        CHANNEL_FIELD,
        PULSE_FIELD,
    },
    attack_switch = {
        { key = "w", label = "Width", step = 2, min = 12, max = 128, decimals = 0 },
        { key = "h", label = "Height", step = 2, min = 12, max = 128, decimals = 0 },
        CHANNEL_FIELD,
        PULSE_FIELD,
    },
}

Setup.DECOR_PANEL = { x = 876, y = 64, w = 392, h = 280 }
Setup.DECOR_BTN_ADD_HILL = { x = 886,  y = 102, w = 78,  h = 22 }
Setup.DECOR_BTN_ADD_TREE = { x = 968,  y = 102, w = 78,  h = 22 }
Setup.DECOR_BTN_ADD_STAR = { x = 1050, y = 102, w = 78,  h = 22 }
Setup.DECOR_BTN_DELETE   = { x = 1132, y = 102, w = 126, h = 22 }
Setup.DECOR_BTN_LAYER_BG = { x = 886,  y = 130, w = 118, h = 22 }
Setup.DECOR_BTN_LAYER_MG = { x = 1008, y = 130, w = 118, h = 22 }
Setup.DECOR_BTN_LAYER_FG = { x = 1130, y = 130, w = 128, h = 22 }

local function clamp(value, lo, hi)
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end
local function roundTo(value, decimals)
    local mult = 10 ^ (decimals or 0)
    return math.floor(value * mult + 0.5) / mult
end

local function numberOr(value, fallback)
    if type(value) == "number" then return value end
    return fallback
end

local function copyTable(src)
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local function copyStringList(list)
    local out = {}
    for i, v in ipairs(list) do
        out[i] = v
    end
    return out
end

local function normalizeLayout(layout)
    if Tilemap.validateLayout(layout) then
        return copyStringList(layout)
    end
    return Tilemap.defaultLayout()
end

local function normalizePlatformConfig(cfg, worldW, worldH)
    if type(cfg) ~= "table" then return nil end
    worldW = worldW or Tilemap.MAX_COLS * Tilemap.TILE_SIZE
    worldH = worldH or Tilemap.MAX_ROWS * Tilemap.TILE_SIZE
    if cfg.kind == "swing" then
        return {
            kind = "swing",
            pivotX = clamp(numberOr(cfg.pivotX, worldW * 0.5), 0, worldW),
            pivotY = clamp(numberOr(cfg.pivotY, 64), 0, worldH),
            length = clamp(numberOr(cfg.length, 148), 32, 420),
            maxAngle = clamp(numberOr(cfg.maxAngle, 0.5), 0.05, 1.4),
            omega = clamp(numberOr(cfg.omega, 1.85), 0.2, 6),
            phase = clamp(numberOr(cfg.phase, 0), 0, 1),
            w = clamp(numberOr(cfg.w, 64), 16, 320),
            h = clamp(numberOr(cfg.h, 12), 4, 64),
            oneWay = cfg.oneWay ~= false,
        }
    elseif cfg.kind == "glide" then
        return {
            kind = "glide",
            x1 = clamp(numberOr(cfg.x1, worldW * 0.4), 0, worldW),
            y1 = clamp(numberOr(cfg.y1, worldH * 0.4), 0, worldH),
            x2 = clamp(numberOr(cfg.x2, worldW * 0.6), 0, worldW),
            y2 = clamp(numberOr(cfg.y2, worldH * 0.4), 0, worldH),
            w = clamp(numberOr(cfg.w, 64), 16, 320),
            h = clamp(numberOr(cfg.h, 12), 4, 64),
            period = clamp(numberOr(cfg.period, 4.5), 0.4, 20),
            phase = clamp(numberOr(cfg.phase, 0), 0, 1),
            oneWay = cfg.oneWay ~= false,
        }
    elseif cfg.kind == "crumble" then
        return {
            kind = "crumble",
            x = clamp(numberOr(cfg.x, worldW * 0.5), 0, worldW),
            y = clamp(numberOr(cfg.y, worldH * 0.5), 0, worldH),
            w = clamp(numberOr(cfg.w, 64), 16, 320),
            h = clamp(numberOr(cfg.h, 12), 4, 64),
        }
    end
    return nil
end

local function normalizePlatformList(list, worldW, worldH)
    local out = {}
    for _, cfg in ipairs(list or {}) do
        local norm = normalizePlatformConfig(cfg, worldW, worldH)
        if norm then
            out[#out + 1] = norm
        end
    end
    return out
end

local function tilePaletteRect(i)
    local p = Setup.TILE_PANEL
    local col = (i - 1) % 4
    local row = math.floor((i - 1) / 4)
    return { x = p.x + 10 + col * 95, y = p.y + 38 + row * 58, w = 88, h = 52 }
end

local function platformListRect(i)
    local p = Setup.PLATFORM_PANEL
    return { x = p.x + 10, y = p.y + 68 + (i - 1) * 20, w = p.w - 20, h = 18 }
end

local function platformFieldRect(i)
    local p = Setup.PLATFORM_PANEL
    return { x = p.x + 10, y = p.y + 190 + (i - 1) * 24, w = p.w - 20, h = 22 }
end

local function platformFieldButtonRects(i)
    local r = platformFieldRect(i)
    local minus = { x = r.x + r.w - 104, y = r.y, w = 22, h = r.h }
    local plus = { x = r.x + r.w - 44, y = r.y, w = 22, h = r.h }
    return minus, plus
end

local function dist2(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy
end

local function hazardListRect(i)
    local p = Setup.HAZARD_PANEL
    return { x = p.x + 10, y = p.y + 122 + (i - 1) * 20, w = p.w - 20, h = 18 }
end

local function hazardFieldRect(i)
    local p = Setup.HAZARD_PANEL
    return { x = p.x + 10, y = p.y + 254 + (i - 1) * 24, w = p.w - 20, h = 22 }
end

local function hazardFieldButtonRects(i)
    local r = hazardFieldRect(i)
    local minus = { x = r.x + r.w - 104, y = r.y, w = 22, h = r.h }
    local plus = { x = r.x + r.w - 44, y = r.y, w = 22, h = r.h }
    return minus, plus
end

local function chaseListRect(i)
    local p = Setup.CHASE_PANEL
    return { x = p.x + 10, y = p.y + 232 + (i - 1) * 20, w = p.w - 20, h = 18 }
end

local function chaseFieldRect(i)
    local p = Setup.CHASE_PANEL
    local y = (i <= #Setup.CHASE_FIELDS) and (p.y + 84 + (i - 1) * 24)
        or (p.y + 362 + (i - #Setup.CHASE_FIELDS - 1) * 24)
    return { x = p.x + 10, y = y, w = p.w - 20, h = 22 }
end

local function chaseFieldButtonRects(i)
    local r = chaseFieldRect(i)
    return { x = r.x + r.w - 104, y = r.y, w = 22, h = r.h }, { x = r.x + r.w - 44, y = r.y, w = 22, h = r.h }
end

-- Lists longer than their panel show the page holding the selection.
-- Returns the first and last index to show.
local function listPage(selected, count, rows)
    local first = math.floor(((selected or 1) - 1) / rows) * rows + 1
    return first, math.min(count, first + rows - 1)
end

local PLATFORM_LABELS = { glide = "Glide", swing = "Swing", crumble = "Crumble" }

local function hazardLabel(kind)
    if kind == "bounce" then return "Bounce" end
    if kind == "spike" then return "Spike" end
    if kind == "water" then return "Water" end
    if kind == "gate" then return "Gate" end
    if kind == "net" then return "Net" end
    if kind == "lever" then return "Lever" end
    if kind == "plate" then return "Plate" end
    if kind == "echo_sensor" then return "Echo" end
    if kind == "attack_switch" then return "Target" end
    if kind == "lava" then return "Lava" end
    if kind == "fireball" then return "Fireball" end
    if kind == "shifter" then return "Shifter" end
    return kind or "?"
end

local function decorListRect(i)
    local p = Setup.DECOR_PANEL
    return { x = p.x + 10, y = p.y + 100 + (i - 1) * 18, w = p.w - 20, h = 16 }
end

local function defaultStats(def)
    local mv = Archetypes.MOVEMENT[def.movement]
    local atk = Archetypes.ATTACK[def.attack]
    return {
        maxHp = def.maxHp or 100,
        moveSpeed = mv.moveSpeed,
        damage = atk.damage,
        cooldown = atk.cooldown,
    }
end

local function normalizePatrol(p, tx, ty)
    tx = tx or 1
    ty = ty or 1
    local src = (type(p) == "table") and p or {}
    local tx1, ty1, tx2, ty2
    if type(src.tx1) == "number" and type(src.ty1) == "number"
       and type(src.tx2) == "number" and type(src.ty2) == "number" then
        tx1, ty1, tx2, ty2 = src.tx1, src.ty1, src.tx2, src.ty2
    elseif type(src.rx) == "number" or type(src.ry) == "number" then
        -- Legacy center+radius patrol format -> bounding box around spawn.
        local rx = numberOr(src.rx, Setup.DEFAULT_PATROL.halfW)
        local ry = numberOr(src.ry, Setup.DEFAULT_PATROL.halfH)
        tx1, tx2 = tx - rx, tx + rx
        ty1, ty2 = ty - ry, ty + ry
    else
        tx1 = tx - Setup.DEFAULT_PATROL.halfW
        tx2 = tx + Setup.DEFAULT_PATROL.halfW
        ty1 = ty - Setup.DEFAULT_PATROL.halfH
        ty2 = ty + Setup.DEFAULT_PATROL.halfH
    end
    tx1, tx2 = math.floor(math.min(tx1, tx2) + 0.5), math.floor(math.max(tx1, tx2) + 0.5)
    ty1, ty2 = math.floor(math.min(ty1, ty2) + 0.5), math.floor(math.max(ty1, ty2) + 0.5)
    return {
        tx1 = clamp(tx1, 1, Tilemap.MAX_COLS),
        ty1 = clamp(ty1, 1, Tilemap.MAX_ROWS),
        tx2 = clamp(tx2, 1, Tilemap.MAX_COLS),
        ty2 = clamp(ty2, 1, Tilemap.MAX_ROWS),
        aggro = clamp(numberOr(src.aggro, Setup.DEFAULT_PATROL.aggro), 60, 900),
        aggroCooldown = clamp(numberOr(src.aggroCooldown, Setup.DEFAULT_PATROL.aggroCooldown), 0, 20),
        requiresLOS = src.requiresLOS == true,
    }
end

-- Boss spawns carry the boss id plus its arena: areas and lair in tile columns.
local function normalizeBoss(src)
    if type(src) ~= "table" or not Boss.DEFS[src.id] or type(src.areas) ~= "table" or #src.areas == 0 then
        return nil
    end
    local areas = {}
    for i, a in ipairs(src.areas) do
        areas[i] = { tx1 = numberOr(a.tx1, 1), tx2 = numberOr(a.tx2, 1) }
    end
    local holes
    if type(src.holes) == "table" then
        holes = {}
        for i, h in ipairs(src.holes) do
            holes[i] = { tx = numberOr(h.tx, 1), channel = tostring(h.channel or "A") }
        end
    end
    return { id = src.id, areas = areas, lair = numberOr(src.lair, areas[#areas].tx2), holes = holes }
end

local function normalizeSpawn(sp)
    local def = sp and Archetypes.get(sp.archetype)
    if not def then
        return nil
    end
    local stats = defaultStats(def)
    if type(sp.stats) == "table" then
        for _, sd in ipairs(Setup.STATS) do
            if type(sp.stats[sd.key]) == "number" then
                stats[sd.key] = sp.stats[sd.key]
            end
        end
    end
    local tx = sp.tx or def.tx
    local ty = sp.ty or def.ty
    return {
        archetype = sp.archetype,
        tx = tx,
        ty = ty,
        stats = stats,
        guard = sp.guard == true,
        anchored = sp.anchored == true,
        ignoresBone = sp.ignoresBone == true,
        boss = normalizeBoss(sp.boss),
        patrol = normalizePatrol(sp.patrol, tx, ty),
    }
end

local function cloneEnemyList(list)
    local out = {}
    for _, sp in ipairs(list or {}) do
        local norm = normalizeSpawn(sp)
        if norm then
            out[#out + 1] = norm
        end
    end
    return out
end

local function normalizeObjective(src, playerSpawn)
    local s = (type(src) == "table") and src or {}
    local spawn = playerSpawn or Setup.DEFAULT_PLAYER_SPAWN
    local dh = (type(s.doghouse) == "table") and s.doghouse or {}
    return {
        enabled = s.enabled ~= false,
        carrierIndex = clamp(math.floor(numberOr(s.carrierIndex, 1) + 0.5), 1, 99),
        startWithPlayer = s.startWithPlayer == true,
        doghouse = {
            tx = clamp(math.floor(numberOr(dh.tx, spawn.tx) + 0.5), 1, Tilemap.MAX_COLS),
            ty = clamp(math.floor(numberOr(dh.ty, spawn.ty) + 0.5), 1, Tilemap.MAX_ROWS),
        },
    }
end

function Setup.new()
    local self = setmetatable({}, Setup)
    self.playerSpawn = normalizeSpawn({
        tx = Setup.DEFAULT_PLAYER_SPAWN.tx,
        ty = Setup.DEFAULT_PLAYER_SPAWN.ty,
        archetype = Setup.DEFAULT_PLAYER_SPAWN.archetype,
    })
    self.objective = normalizeObjective(nil, self.playerSpawn)
    self.enemySpawns = cloneEnemyList(Setup.DEFAULT_ENEMY_SPAWNS)
    self.lureConfig = Lure.normalizeConfig(nil)
    self.brushIndex = 1
    self.selected = nil -- nil, "player", or integer enemy index
    self.dragging = false
    self.patrolDrag = nil
    self.statIndex = 1
    self.savePrompt = false
    self.saveName = ""
    self.saveFlash = 0
    self.saveMessage = nil

    self.tool = "actors"
    self.tileLayout = Tilemap.defaultLayout()
    self.tileIndex = 2 -- start on the full solid tile
    self.platformConfigs = Platforms.defaultConfigs()
    self.platformSelected = nil
    self.platformFieldIndex = 1
    self.platformDrag = nil
    self.goalDrag = nil
    self.chaseFieldIndex = 1
    self.hazardConfigs = Hazards.defaultConfigs()
    self.hazardSelected = nil
    self.hazardFieldIndex = 1
    self.hazardDrag = nil
    local worldW, worldH = self:getWorldSize()
    self.decorConfigs = Decor.normalizeList(Decor.defaultConfigs(), worldW, worldH)
    self.decorSelected = nil
    self.decorLayer = "midground"
    self.decorBrushKind = "tree"
    self.decorDrag = nil
    self.tilePainting = nil
    self.levelDirty = false
    self.camX = 0
    self.camY = 0
    self.panDrag = nil
    self:clampCamera()
    return self
end

-- Where new pieces appear: the middle of the map area left of the panel.
function Setup:newPiecePos()
    local worldW, worldH = self:getWorldSize()
    local x = self.camX + Setup.HAZARD_PANEL.x * 0.5
    local y = self.camY + (Setup.WORLD_TOP + Setup.WORLD_BOTTOM) * 0.5
    local ts = Tilemap.TILE_SIZE
    return clamp(math.floor(x / ts + 0.5) * ts, 0, worldW), clamp(math.floor(y / ts + 0.5) * ts, 0, worldH)
end

function Setup:setTool(tool)
    if tool == "actors" or tool == "tiles" or tool == "platforms" or tool == "hazards" or tool == "decor" or tool == "goal" or tool == "chase" or tool == "boss" then
        self.tool = tool
        self.dragging = false
        self.patrolDrag = nil
        self.platformDrag = nil
        self.hazardDrag = nil
        self.decorDrag = nil
        self.goalDrag = nil
        self.chaseDrag = nil
        self.bossDrag = nil
        self.tilePainting = nil
    end
end

function Setup:setDoghouseTile(tx, ty)
    local cols, rows = Tilemap.dimensions(self.tileLayout)
    self.objective.doghouse.tx = clamp(math.floor(tx + 0.5), 1, cols)
    self.objective.doghouse.ty = clamp(math.floor(ty + 0.5), 1, rows)
end

function Setup:resetDoghouseToPlayer()
    self.objective.doghouse.tx = self.playerSpawn.tx
    self.objective.doghouse.ty = self.playerSpawn.ty
end

function Setup:cycleCarrier(dir)
    local n = math.max(1, #self.enemySpawns)
    local idx = clamp(self.objective.carrierIndex or 1, 1, n) + (dir or 1)
    if idx < 1 then
        idx = n
    elseif idx > n then
        idx = 1
    end
    self.objective.carrierIndex = idx
end

function Setup:markLevelDirty()
    self.levelDirty = true
end

function Setup:consumeLevelDirty()
    local dirty = self.levelDirty
    self.levelDirty = false
    return dirty
end

function Setup:getWorldSize()
    local cols, rows = Tilemap.dimensions(self.tileLayout)
    return cols * Tilemap.TILE_SIZE, rows * Tilemap.TILE_SIZE
end

function Setup:clampCamera()
    local ww, wh = self:getWorldSize()
    self.camX = clamp(self.camX, 0, math.max(0, ww - Setup.VIEW_W))
    self.camY = clamp(self.camY, 0, math.max(0, wh - Setup.VIEW_H))
end

function Setup:panCamera(dx, dy)
    self.camX = self.camX + dx
    self.camY = self.camY + dy
    self:clampCamera()
end

function Setup:centerCameraOn(wx, wy)
    self.camX = wx - Setup.VIEW_W * 0.5
    self.camY = wy - Setup.VIEW_H * 0.5
    self:clampCamera()
end

function Setup:extendCols(n)
    local cols, rows = Tilemap.dimensions(self.tileLayout)
    local add = math.min(n or Setup.GROW_STEP, Tilemap.MAX_COLS - cols)
    if add <= 0 then
        return
    end
    local newLayout = {}
    for r = 1, rows do
        local row = self.tileLayout[r]
        if r == 1 or r == rows then
            newLayout[r] = row .. string.rep("#", add)
        else
            -- Open the old right border so the extension connects to the level
            if row:sub(cols, cols) == "#" then
                row = row:sub(1, cols - 1) .. "."
            end
            newLayout[r] = row .. string.rep(".", add - 1) .. "#"
        end
    end
    self.tileLayout = newLayout
    self:markLevelDirty()
end

function Setup:extendRows(n)
    local cols, rows = Tilemap.dimensions(self.tileLayout)
    local add = math.min(n or Setup.GROW_STEP, Tilemap.MAX_ROWS - rows)
    if add <= 0 then
        return
    end
    local newLayout = {}
    for r = 1, rows - 1 do
        newLayout[r] = self.tileLayout[r]
    end
    -- Open the old bottom border so the extension connects to the level
    local bottom = self.tileLayout[rows]
    if cols >= 3 then
        newLayout[rows] = bottom:sub(1, 1) .. string.rep(".", cols - 2) .. bottom:sub(cols, cols)
    else
        newLayout[rows] = bottom
    end
    for i = 1, add - 1 do
        newLayout[rows + i] = "#" .. string.rep(".", cols - 2) .. "#"
    end
    newLayout[rows + add] = string.rep("#", cols)
    self.tileLayout = newLayout
    self:markLevelDirty()
end

function Setup:setTile(tx, ty, tid)
    local cols, rows = Tilemap.dimensions(self.tileLayout)
    if tx < 1 or tx > cols or ty < 1 or ty > rows then
        return
    end
    local ch = Tilemap.TILE_TO_CHAR[tid]
    if not ch then
        return
    end
    local row = self.tileLayout[ty]
    if row:sub(tx, tx) == ch then
        return
    end
    self.tileLayout[ty] = row:sub(1, tx - 1) .. ch .. row:sub(tx + 1)
    self:markLevelDirty()
end

function Setup:currentTileId()
    return Tilemap.TILE_ORDER[self.tileIndex] or 0
end

function Setup:cycleTileBrush(dir)
    local n = #Tilemap.TILE_ORDER
    self.tileIndex = ((self.tileIndex - 1 + dir) % n) + 1
end

function Setup:getSelectedPlatform()
    if self.platformSelected and self.platformConfigs[self.platformSelected] then
        return self.platformConfigs[self.platformSelected]
    end
    return nil
end

function Setup:addPlatform(kind)
    local x, y = self:newPiecePos()
    local cfg
    if kind == "swing" then
        cfg = {
            kind = "swing",
            pivotX = x,
            pivotY = math.max(64, y - 148),
            length = 148,
            maxAngle = 0.5,
            omega = 1.85,
            phase = 0,
            w = 68,
            h = 12,
            oneWay = true,
        }
    elseif kind == "crumble" then
        cfg = { kind = "crumble", x = x, y = y, w = 64, h = 12 }
    else
        cfg = {
            kind = "glide",
            x1 = math.max(0, x - 128),
            y1 = y,
            x2 = x + 128,
            y2 = y,
            w = 72,
            h = 12,
            period = 4.5,
            phase = 0,
            oneWay = true,
        }
    end
    self.platformConfigs[#self.platformConfigs + 1] = cfg
    self.platformSelected = #self.platformConfigs
    self.platformFieldIndex = 1
    self.platformDrag = nil
    self:markLevelDirty()
end

function Setup:deleteSelectedPlatform()
    if self.platformSelected and self.platformConfigs[self.platformSelected] then
        table.remove(self.platformConfigs, self.platformSelected)
        if #self.platformConfigs == 0 then
            self.platformSelected = nil
        elseif self.platformSelected > #self.platformConfigs then
            self.platformSelected = #self.platformConfigs
        end
        self.platformDrag = nil
        self:markLevelDirty()
    end
end

function Setup:cyclePlatform(dir)
    local n = #self.platformConfigs
    if n == 0 then
        self.platformSelected = nil
        return
    end
    local idx = self.platformSelected or 1
    self.platformSelected = ((idx - 1 + dir) % n) + 1
    self.platformFieldIndex = 1
end

function Setup:adjustPlatformField(dir)
    local cfg = self:getSelectedPlatform()
    if not cfg then
        return
    end
    local fields = Setup.PLATFORM_FIELDS[cfg.kind]
    local fd = fields and fields[self.platformFieldIndex]
    if not fd then
        return
    end
    local value = cfg[fd.key] or fd.min
    value = clamp(value + fd.step * dir, fd.min, fd.max)
    cfg[fd.key] = roundTo(value, fd.decimals)
    self:markLevelDirty()
end

function Setup:platformHitTest(x, y, platforms)
    if not platforms then
        return nil
    end
    for i, p in ipairs(platforms.list) do
        if p.kind == "glide" then
            if dist2(x, y, p.x1, p.y1) <= 64 then
                return i, "end1"
            end
            if dist2(x, y, p.x2, p.y2) <= 64 then
                return i, "end2"
            end
        elseif p.kind == "swing" then
            if dist2(x, y, p.pivotX, p.pivotY) <= 81 then
                return i, "pivot"
            end
        end
        if x >= p.x - p.halfW and x <= p.x + p.halfW and y >= p.y - p.halfH and y <= p.y + p.halfH then
            return i, "body"
        end
    end
    return nil
end

function Setup:updatePlatformDrag(x, y)
    local drag = self.platformDrag
    local cfg = self:getSelectedPlatform()
    if not drag or not cfg then
        return
    end
    local worldW, worldH = self:getWorldSize()
    local orig = drag.orig
    if drag.part == "body" then
        local dx = x - drag.startX
        local dy = y - drag.startY
        if cfg.kind == "glide" then
            cfg.x1 = clamp(orig.x1 + dx, 0, worldW)
            cfg.y1 = clamp(orig.y1 + dy, 0, worldH)
            cfg.x2 = clamp(orig.x2 + dx, 0, worldW)
            cfg.y2 = clamp(orig.y2 + dy, 0, worldH)
        elseif cfg.kind == "crumble" then
            cfg.x = clamp(orig.x + dx, 0, worldW)
            cfg.y = clamp(orig.y + dy, 0, worldH)
        else
            cfg.pivotX = clamp(orig.pivotX + dx, 0, worldW)
            cfg.pivotY = clamp(orig.pivotY + dy, 0, worldH)
        end
    elseif drag.part == "end1" then
        cfg.x1 = clamp(x, 0, worldW)
        cfg.y1 = clamp(y, 0, worldH)
    elseif drag.part == "end2" then
        cfg.x2 = clamp(x, 0, worldW)
        cfg.y2 = clamp(y, 0, worldH)
    elseif drag.part == "pivot" then
        cfg.pivotX = clamp(x, 0, worldW)
        cfg.pivotY = clamp(y, 0, worldH)
    end
    self:markLevelDirty()
end

function Setup:getSelectedHazard()
    if self.hazardSelected and self.hazardConfigs[self.hazardSelected] then
        return self.hazardConfigs[self.hazardSelected]
    end
    return nil
end

function Setup:addHazard(kind)
    local x, y = self:newPiecePos()
    local cfg
    if kind == "bounce" then
        cfg = {
            kind = "bounce", x = x, y = y,
            w = 96, h = 16, angle = 270, strength = 900,
        }
    elseif kind == "spike" then
        cfg = {
            kind = "spike", x = x, y = y,
            w = 64, h = 16, damage = 20,
        }
    elseif kind == "water" then
        cfg = {
            kind = "water", x = x, y = y,
            w = 192, h = 96, buoyancy = 700,
        }
    elseif kind == "net" then
        cfg = { kind = "net", x = x, y = y, w = 80, h = 64, channel = "A" }
    elseif kind == "gate" then
        cfg = { kind = "gate", x = x, y = y, w = 32, h = 96, channel = "A" }
    elseif kind == "lever" then
        cfg = { kind = "lever", x = x, y = y, w = 28, h = 36, channel = "A" }
    elseif kind == "plate" then
        cfg = { kind = "plate", x = x, y = y, w = 64, h = 12, channel = "A" }
    elseif kind == "echo_sensor" then
        cfg = { kind = "echo_sensor", x = x, y = y, w = 28, h = 28, channel = "A" }
    elseif kind == "attack_switch" then
        cfg = { kind = "attack_switch", x = x, y = y, w = 28, h = 28, channel = "A" }
    elseif kind == "lava" then
        cfg = { kind = "lava", x = x, y = y, w = 128, h = 32, damage = 15, launch = 560 }
    elseif kind == "fireball" then
        cfg = { kind = "fireball", x = x, y = y, w = 24, h = 24, rise = 180, flight = 1.2, period = 2.4, phase = 0, damage = 15 }
    elseif kind == "shifter" then
        cfg = { kind = "shifter", x = x, y = y, w = 64, h = 64, dx = 0, dy = -96, time = 0.6, triggerX = math.max(0, x - 160) }
    else
        return
    end
    self.hazardConfigs[#self.hazardConfigs + 1] = cfg
    self.hazardSelected = #self.hazardConfigs
    self.hazardFieldIndex = 1
    self.hazardDrag = nil
    self:markLevelDirty()
end

function Setup:deleteSelectedHazard()
    if self.hazardSelected and self.hazardConfigs[self.hazardSelected] then
        table.remove(self.hazardConfigs, self.hazardSelected)
        if #self.hazardConfigs == 0 then
            self.hazardSelected = nil
        elseif self.hazardSelected > #self.hazardConfigs then
            self.hazardSelected = #self.hazardConfigs
        end
        self.hazardDrag = nil
        self:markLevelDirty()
    end
end

function Setup:cycleHazard(dir)
    local n = #self.hazardConfigs
    if n == 0 then
        self.hazardSelected = nil
        return
    end
    local idx = self.hazardSelected or 1
    self.hazardSelected = ((idx - 1 + dir) % n) + 1
    self.hazardFieldIndex = 1
end

function Setup:adjustHazardField(dir)
    local cfg = self:getSelectedHazard()
    if not cfg then
        return
    end
    local fields = Setup.HAZARD_FIELDS[cfg.kind]
    local fd = fields and fields[self.hazardFieldIndex]
    if not fd then
        return
    end
    if fd.values then
        local cur = cfg[fd.key] or fd.values[1]
        local idx = 1
        for i, v in ipairs(fd.values) do
            if v == cur then
                idx = i
                break
            end
        end
        idx = ((idx - 1 + dir) % #fd.values) + 1
        cfg[fd.key] = fd.values[idx]
    else
        local value = (cfg[fd.key] or fd.min) + fd.step * dir
        if fd.wrap then
            value = value % fd.wrap
            if value < 0 then value = value + fd.wrap end
        else
            value = clamp(value, fd.min, fd.max)
        end
        cfg[fd.key] = roundTo(value, fd.decimals)
        if cfg.kind == "water" and (fd.key == "w" or fd.key == "h") then
            cfg.points = nil
        elseif cfg.kind == "fireball" then
            -- One leap has to finish before the next starts.
            cfg.period = math.max(cfg.period, cfg.flight)
        end
    end
    self:markLevelDirty()
end

-- Extra drag handles of a selected shifter (destination, trigger) or fireball (peak).
function Setup.hazardHandles(cfg)
    if cfg.kind == "fireball" then
        return { { part = "rise", x = cfg.x, y = cfg.y - cfg.rise } }
    elseif cfg.kind == "shifter" then
        local out = { { part = "trigger", x = cfg.triggerX, y = cfg.y } }
        if math.abs(cfg.dx) + math.abs(cfg.dy) >= 16 then -- else it would cover the block
            out[2] = { part = "dest", x = cfg.x + cfg.dx, y = cfg.y + cfg.dy }
        end
        return out
    end
    return {}
end

function Setup:hazardHitTest(x, y)
    local sel = self:getSelectedHazard()
    for _, h in ipairs(sel and Setup.hazardHandles(sel) or {}) do
        if dist2(x, y, h.x, h.y) <= 81 then
            return self.hazardSelected, h.part
        end
    end
    for i, cfg in ipairs(self.hazardConfigs) do
        if cfg.kind == "bounce" then
            local ang = math.rad(cfg.angle or 270)
            local hx = cfg.x + math.cos(ang) * 32
            local hy = cfg.y + math.sin(ang) * 32
            if dist2(x, y, hx, hy) <= 100 then
                return i, "dir"
            end
        end
        local x0 = cfg.x - cfg.w * 0.5
        local x1 = cfg.x + cfg.w * 0.5
        local y0 = cfg.y - cfg.h * 0.5
        local y1 = cfg.y + cfg.h * 0.5
        if x >= x0 and x <= x1 and y >= y0 and y <= y1 then
            return i, "body"
        end
    end
    return nil
end

function Setup:updateHazardDrag(x, y)
    local drag = self.hazardDrag
    local cfg = self:getSelectedHazard()
    if not drag or not cfg then
        return
    end
    local worldW, worldH = self:getWorldSize()
    local orig = drag.orig
    if drag.part == "dir" then
        cfg.angle = math.deg(math.atan2(y - cfg.y, x - cfg.x)) % 360
    elseif drag.part == "rise" then
        cfg.rise = clamp(roundTo(cfg.y - y), 16, 800)
    elseif drag.part == "trigger" then
        cfg.triggerX = clamp(roundTo(x), 0, worldW)
    elseif drag.part == "dest" then
        cfg.dx = clamp(roundTo((x - cfg.x) / 8) * 8, -2048, 2048)
        cfg.dy = clamp(roundTo((y - cfg.y) / 8) * 8, -2048, 2048)
    else
        local dx = x - drag.startX
        local dy = y - drag.startY
        cfg.x = clamp(orig.x + dx, 0, worldW)
        cfg.y = clamp(orig.y + dy, 0, worldH)
        if cfg.kind == "shifter" then -- the trigger keeps its distance
            cfg.triggerX = clamp(orig.triggerX + cfg.x - orig.x, 0, worldW)
        end
        if cfg.kind == "water" and orig.points then
            cfg.points = {}
            for pi, p in ipairs(orig.points) do
                cfg.points[pi] = {
                    x = clamp(p.x + dx, 0, worldW),
                    y = clamp(p.y + dy, 0, worldH),
                }
            end
        end
    end
    self:markLevelDirty()
end

function Setup:getSelectedDecor()
    if self.decorSelected and self.decorConfigs[self.decorSelected] then
        return self.decorConfigs[self.decorSelected]
    end
    return nil
end

function Setup:addDecor(kind)
    local worldW, worldH = self:getWorldSize()
    local cfg = {
        kind = kind,
        layer = self.decorLayer or "midground",
        x = clamp(self.camX + Setup.VIEW_W * 0.5, 0, worldW),
        y = clamp(self.camY + Setup.VIEW_H * 0.55, 0, worldH),
        scale = 1,
        flip = false,
    }
    local norm = Decor.normalizeConfig(cfg, worldW, worldH)
    if not norm then
        return
    end
    self.decorConfigs[#self.decorConfigs + 1] = norm
    self.decorSelected = #self.decorConfigs
    self.decorBrushKind = kind
    self.decorDrag = nil
    self:markLevelDirty()
end

function Setup:deleteSelectedDecor()
    if self.decorSelected and self.decorConfigs[self.decorSelected] then
        table.remove(self.decorConfigs, self.decorSelected)
        if #self.decorConfigs == 0 then
            self.decorSelected = nil
        elseif self.decorSelected > #self.decorConfigs then
            self.decorSelected = #self.decorConfigs
        end
        self.decorDrag = nil
        self:markLevelDirty()
    end
end

function Setup:cycleDecor(dir)
    local n = #self.decorConfigs
    if n == 0 then
        self.decorSelected = nil
        return
    end
    local idx = self.decorSelected or 1
    self.decorSelected = ((idx - 1 + dir) % n) + 1
end

function Setup:setDecorLayer(layer)
    if layer ~= "background" and layer ~= "midground" and layer ~= "foreground" then
        return
    end
    self.decorLayer = layer
    local cfg = self:getSelectedDecor()
    if cfg then
        cfg.layer = layer
        self:markLevelDirty()
    end
end

function Setup:adjustDecorScale(dir)
    local cfg = self:getSelectedDecor()
    if not cfg then
        return
    end
    cfg.scale = roundTo(clamp((cfg.scale or 1) + 0.1 * dir, 0.2, 5), 2)
    self:markLevelDirty()
end

function Setup:decorHitTest(x, y)
    for i = #self.decorConfigs, 1, -1 do
        local d = self.decorConfigs[i]
        local hw, hh = Decor.bounds(d.kind, d.scale)
        if x >= d.x - hw and x <= d.x + hw and y >= d.y - hh and y <= d.y + hh then
            return i
        end
    end
    return nil
end

function Setup:updateDecorDrag(x, y)
    local drag = self.decorDrag
    local cfg = self:getSelectedDecor()
    if not drag or not cfg then
        return
    end
    local worldW, worldH = self:getWorldSize()
    local dx = x - drag.startX
    local dy = y - drag.startY
    cfg.x = clamp(drag.orig.x + dx, 0, worldW)
    cfg.y = clamp(drag.orig.y + dy, 0, worldH)
    self:markLevelDirty()
end

function Setup.getWorldPos(archetypeId, tx, ty, tilemap)
    local def = Archetypes.get(archetypeId)
    local x, y = tilemap:tileToWorldCenter(tx, ty)
    if def.movement ~= "fly" then
        local surfaceY = tilemap:getGroundSurfaceY(tx, ty)
        y = surfaceY - def.size * 0.5
    end
    return x, y
end

function Setup.canPlaceAt(archetypeId, tx, ty, tilemap)
    if tx < 2 or tx > tilemap.cols - 1 or ty < 2 or ty > tilemap.rows - 1 then
        return false
    end
    if tilemap:isFullSolidTile(tx, ty) then
        return false
    end
    local def = Archetypes.get(archetypeId)
    local x, y = Setup.getWorldPos(archetypeId, tx, ty, tilemap)
    local half = def.size * 0.5 - 0.5
    return not Collision.overlapsSolid(tilemap, x, y, half, half)
end

function Setup:findSpawnAtTile(tx, ty)
    if self.playerSpawn.tx == tx and self.playerSpawn.ty == ty then
        return "player"
    end
    for i, sp in ipairs(self.enemySpawns) do
        if sp.tx == tx and sp.ty == ty then
            return i
        end
    end
    return nil
end

function Setup:findSpawnAtPoint(px, py, tilemap)
    local pxW, pyW = Setup.getWorldPos(self.playerSpawn.archetype, self.playerSpawn.tx, self.playerSpawn.ty, tilemap)
    if math.abs(px - pxW) <= 16 and math.abs(py - pyW) <= 16 then
        return "player"
    end
    for i, sp in ipairs(self.enemySpawns) do
        local ex, ey = Setup.getWorldPos(sp.archetype, sp.tx, sp.ty, tilemap)
        if math.abs(px - ex) <= 16 and math.abs(py - ey) <= 16 then
            return i
        end
    end
    local tx, ty = tilemap:worldToTile(px, py)
    return self:findSpawnAtTile(tx, ty)
end

-- World-space rectangle for a patrol bounding box.
function Setup.getPatrolWorldRect(p, ts)
    local x1 = (p.tx1 - 1) * ts
    local y1 = (p.ty1 - 1) * ts
    local x2 = p.tx2 * ts
    local y2 = p.ty2 * ts
    return x1, y1, x2, y2
end

-- Return which patrol box corner (tl/tr/bl/br) is under the world point.
function Setup:patrolHandleAt(wx, wy, tilemap)
    if self.tool ~= "actors" or type(self.selected) ~= "number" then
        return nil
    end
    local sp = self.enemySpawns[self.selected]
    if not sp then
        return nil
    end
    local p = normalizePatrol(sp.patrol, sp.tx, sp.ty)
    local x1, y1, x2, y2 = Setup.getPatrolWorldRect(p, tilemap.tileSize)
    local corners = {
        tl = { x1, y1 },
        tr = { x2, y1 },
        bl = { x1, y2 },
        br = { x2, y2 },
    }
    local r = 8
    for id, c in pairs(corners) do
        if math.abs(wx - c[1]) <= r and math.abs(wy - c[2]) <= r then
            return id
        end
    end
    return nil
end

function Setup:updatePatrolDrag(wx, wy, tilemap)
    local drag = self.patrolDrag
    if not drag then
        return
    end
    local sp = self:getSelectedSpawn()
    if not sp then
        self.patrolDrag = nil
        return
    end
    local tx, ty = tilemap:worldToTile(wx, wy)
    tx = clamp(tx, 1, tilemap.cols)
    ty = clamp(ty, 1, tilemap.rows)
    local p = normalizePatrol(sp.patrol, sp.tx, sp.ty)
    if drag.corner == "tl" then
        p.tx1 = math.min(tx, p.tx2)
        p.ty1 = math.min(ty, p.ty2)
    elseif drag.corner == "tr" then
        p.tx2 = math.max(tx, p.tx1)
        p.ty1 = math.min(ty, p.ty2)
    elseif drag.corner == "bl" then
        p.tx1 = math.min(tx, p.tx2)
        p.ty2 = math.max(ty, p.ty1)
    elseif drag.corner == "br" then
        p.tx2 = math.max(tx, p.tx1)
        p.ty2 = math.max(ty, p.ty1)
    end
    sp.patrol = normalizePatrol(p, sp.tx, sp.ty)
end

function Setup:getActiveArchetypeIndex()
    if self.selected == "player" then
        return Archetypes.get(self.playerSpawn.archetype).index
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        return Archetypes.get(self.enemySpawns[self.selected].archetype).index
    end
    return self.brushIndex
end

function Setup:applyArchetypeIndex(index)
    local count = #Archetypes.LIST
    if index < 1 then
        index = count
    elseif index > count then
        index = 1
    end
    local def = Archetypes.get(index)
    if self.selected == "player" then
        self.playerSpawn.archetype = def.id
        self.playerSpawn.stats = defaultStats(def)
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        local sp = self.enemySpawns[self.selected]
        if sp.boss then return end -- the Boss tool picks a boss's body
        sp.archetype = def.id
        sp.stats = defaultStats(def)
        self.brushIndex = index
    else
        self.brushIndex = index
    end
end

-- Spawn currently being inspected/edited (player or selected enemy), or nil
function Setup:getSelectedSpawn()
    if self.selected == "player" then
        return self.playerSpawn
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        return self.enemySpawns[self.selected]
    end
    return nil
end

-- Fields shown in the stat panel for the current selection. Enemies also get
-- the patrol area fields; the player does not.
function Setup:getFields()
    local fields = {}
    for _, sd in ipairs(Setup.STATS) do
        fields[#fields + 1] = sd
    end
    if type(self.selected) == "number" then
        for _, sd in ipairs(Setup.PATROL_FIELDS) do
            fields[#fields + 1] = sd
        end
    end
    return fields
end

function Setup:getStatPanelRect()
    local p = Setup.STAT_PANEL
    local h = p.h
    if self.selected == "player" then
        h = 214
    elseif self.selected == nil then
        h = 150
    end
    return { x = p.x, y = p.y, w = p.w, h = h }
end

local function fieldValue(sp, sd)
    if sd.store == "patrol" then
        local p = sp.patrol
        return (p and p[sd.key]) or sd.min
    end
    return (sp.stats and sp.stats[sd.key]) or sd.min
end

local function formatFieldValue(sd, value)
    if sd.decimals and sd.decimals > 0 then
        return ("%." .. sd.decimals .. "f"):format(value)
    end
    return tostring(math.floor(value + 0.5))
end

local function setFieldValue(sp, sd, value)
    if sd.store == "patrol" then
        sp.patrol = normalizePatrol(sp.patrol, sp.tx, sp.ty)
        sp.patrol[sd.key] = value
        sp.patrol = normalizePatrol(sp.patrol, sp.tx, sp.ty)
    else
        sp.stats = sp.stats or {}
        sp.stats[sd.key] = value
    end
end

function Setup:cycleStat(dir)
    local n = #self:getFields()
    if n == 0 then
        return
    end
    self.statIndex = ((self.statIndex - 1 + dir) % n) + 1
end

function Setup:adjustStat(dir)
    local sp = self:getSelectedSpawn()
    if not sp then
        return
    end
    local fields = self:getFields()
    if self.statIndex > #fields then
        self.statIndex = 1
    end
    local sd = fields[self.statIndex]
    if not sd then
        return
    end
    local value = fieldValue(sp, sd)
    value = value + sd.step * dir
    if value < sd.min then value = sd.min end
    if value > sd.max then value = sd.max end
    local mult = 10 ^ (sd.decimals or 0)
    setFieldValue(sp, sd, math.floor(value * mult + 0.5) / mult)
end

function Setup:toData()
    local function copySpawn(sp)
        local stats = {}
        for _, sd in ipairs(Setup.STATS) do
            stats[sd.key] = sp.stats and sp.stats[sd.key] or nil
        end
        local patrol = normalizePatrol(sp.patrol, sp.tx, sp.ty)
        return {
            archetype = sp.archetype,
            tx = sp.tx,
            ty = sp.ty,
            stats = stats,
            guard = sp.guard == true,
            anchored = sp.anchored == true,
            ignoresBone = sp.ignoresBone == true,
            boss = normalizeBoss(sp.boss),
            patrol = {
                tx1 = patrol.tx1,
                ty1 = patrol.ty1,
                tx2 = patrol.tx2,
                ty2 = patrol.ty2,
                aggro = patrol.aggro,
                aggroCooldown = patrol.aggroCooldown,
                requiresLOS = patrol.requiresLOS,
            },
        }
    end
    local enemies = {}
    for i, sp in ipairs(self.enemySpawns) do
        enemies[i] = copySpawn(sp)
    end
    local platformConfigs = {}
    for i, cfg in ipairs(self.platformConfigs) do
        platformConfigs[i] = copyTable(cfg)
    end
    local hazardConfigs = {}
    for i, cfg in ipairs(self.hazardConfigs) do
        local c = copyTable(cfg)
        if cfg.points then
            c.points = {}
            for pi, p in ipairs(cfg.points) do
                c.points[pi] = { x = p.x, y = p.y }
            end
        end
        hazardConfigs[i] = c
    end
    local decorConfigs = {}
    for i, cfg in ipairs(self.decorConfigs) do
        decorConfigs[i] = copyTable(cfg)
    end
    local objective = normalizeObjective(self.objective, self.playerSpawn)
    return {
        playerSpawn = copySpawn(self.playerSpawn),
        enemySpawns = enemies,
        tileLayout = copyStringList(self.tileLayout),
        platforms = platformConfigs,
        hazards = hazardConfigs,
        decor = decorConfigs,
        objective = objective,
        lure = copyTable(self.lureConfig or Lure.normalizeConfig(nil)),
        chase = Chase.normalizeConfig(self.chaseConfig),
    }
end

function Setup:fromData(data)
    if type(data) ~= "table" then
        self:resetAll()
        return
    end
    local player = normalizeSpawn(data.playerSpawn) or normalizeSpawn({
        tx = Setup.DEFAULT_PLAYER_SPAWN.tx,
        ty = Setup.DEFAULT_PLAYER_SPAWN.ty,
        archetype = Setup.DEFAULT_PLAYER_SPAWN.archetype,
    })
    self.playerSpawn = player
    self.objective = normalizeObjective(data.objective, self.playerSpawn)
    self.enemySpawns = cloneEnemyList(data.enemySpawns)
    self.lureConfig = Lure.normalizeConfig(data.lure)
    self.chaseConfig = Chase.normalizeConfig(data.chase)
    self.chaseRemoved, self.chaseSelected, self.chaseDrag = nil, nil, nil
    self.bossRemoved, self.bossPart, self.bossDrag = nil, nil, nil
    self.bossFieldIndex = 1

    local layout = data.tileLayout or data.layout
    self.tileLayout = normalizeLayout(layout)
    local worldW, worldH = self:getWorldSize()

    if type(data.platforms) == "table" then
        self.platformConfigs = normalizePlatformList(data.platforms, worldW, worldH)
    else
        self.platformConfigs = normalizePlatformList(Platforms.defaultConfigs(), worldW, worldH)
    end

    if type(data.hazards) == "table" then
        self.hazardConfigs = Hazards.normalizeList(data.hazards, worldW, worldH)
    else
        self.hazardConfigs = Hazards.normalizeList(Hazards.defaultConfigs(), worldW, worldH)
    end

    if type(data.decor) == "table" then
        self.decorConfigs = Decor.normalizeList(data.decor, worldW, worldH)
    else
        self.decorConfigs = Decor.normalizeList(Decor.defaultConfigs(), worldW, worldH)
    end

    self.selected = nil
    self.dragging = false
    self.patrolDrag = nil
    self.statIndex = 1
    self.platformSelected = nil
    self.platformFieldIndex = 1
    self.platformDrag = nil
    self.hazardSelected = nil
    self.hazardFieldIndex = 1
    self.hazardDrag = nil
    self.decorSelected = nil
    self.decorDrag = nil
    self.tilePainting = nil
    self.panDrag = nil
    self.camX = 0
    self.camY = 0
    local ts = Tilemap.TILE_SIZE
    self:centerCameraOn(
        (self.playerSpawn.tx - 0.5) * ts,
        (self.playerSpawn.ty - 0.5) * ts
    )
end

function Setup:resetAll()
    self.playerSpawn = normalizeSpawn({
        tx = Setup.DEFAULT_PLAYER_SPAWN.tx,
        ty = Setup.DEFAULT_PLAYER_SPAWN.ty,
        archetype = Setup.DEFAULT_PLAYER_SPAWN.archetype,
    })
    self:resetDefaults()
    self.statIndex = 1
end

function Setup:update(dt)
    if self.saveFlash > 0 then
        self.saveFlash = math.max(0, self.saveFlash - dt)
    end
end

function Setup:textinput(text)
    if self.savePrompt then
        if #self.saveName < 32 then
            self.saveName = self.saveName .. text
        end
    end
end

function Setup:openSavePrompt()
    self.savePrompt = true
    if not self.saveName or self.saveName == "" then
        self.saveName = "level_" .. os.date("%m%d_%H%M")
    end
end

function Setup:commitSave()
    local name = Levels.sanitize(self.saveName)
    local ok, result = Levels.save(name, self:toData())
    self.savePrompt = false
    if ok then
        self.saveMessage = "Saved: " .. result
    else
        self.saveMessage = "Save failed: " .. tostring(result)
    end
    self.saveFlash = 3.0
end

function Setup:resetDefaults()
    self.chaseConfig = nil
    self.chaseRemoved, self.chaseSelected, self.chaseDrag = nil, nil, nil
    self.bossRemoved, self.bossPart, self.bossDrag = nil, nil, nil
    self.bossFieldIndex = 1
    self.enemySpawns = cloneEnemyList(Setup.DEFAULT_ENEMY_SPAWNS)
    self.objective = normalizeObjective(nil, self.playerSpawn)
    self.lureConfig = Lure.normalizeConfig(nil)
    self.tileLayout = Tilemap.defaultLayout()
    self.platformConfigs = Platforms.defaultConfigs()
    self.selected = nil
    self.dragging = false
    self.patrolDrag = nil
    self.platformSelected = nil
    self.platformFieldIndex = 1
    self.platformDrag = nil
    self.hazardConfigs = Hazards.defaultConfigs()
    self.hazardSelected = nil
    self.hazardFieldIndex = 1
    self.hazardDrag = nil
    local worldW, worldH = self:getWorldSize()
    self.decorConfigs = Decor.normalizeList(Decor.defaultConfigs(), worldW, worldH)
    self.decorSelected = nil
    self.decorDrag = nil
    self.goalDrag = nil
    self.decorLayer = "midground"
    self.decorBrushKind = "tree"
    self.tilePainting = nil
    self.panDrag = nil
    self:clampCamera()
    self:markLevelDirty()
end

function Setup:clearEnemies()
    self.enemySpawns = {}
    self.selected = nil
    self.dragging = false
    self.patrolDrag = nil
end

function Setup:removeSelectedEnemy()
    if type(self.selected) == "number" and self.enemySpawns[self.selected] then
        table.remove(self.enemySpawns, self.selected)
        self.selected = nil
        self.dragging = false
        self.patrolDrag = nil
    end
end

function Setup:keypressed(key)
    if self.savePrompt then
        if key == "return" or key == "kpenter" then
            self:commitSave()
        elseif key == "escape" then
            self.savePrompt = false
        elseif key == "backspace" then
            self.saveName = self.saveName:sub(1, -2)
        end
        return nil
    end

    if key == "left" then
        self:panCamera(-Setup.PAN_SPEED, 0)
        return nil
    elseif key == "right" then
        self:panCamera(Setup.PAN_SPEED, 0)
        return nil
    elseif key == "up" then
        self:panCamera(0, -Setup.PAN_SPEED)
        return nil
    elseif key == "down" then
        self:panCamera(0, Setup.PAN_SPEED)
        return nil
    end

    if key == "a" then
        self:setTool("actors")
        return nil
    elseif key == "t" then
        self:setTool("tiles")
        return nil
    elseif key == "p" then
        self:setTool("platforms")
        return nil
    elseif key == "h" then
        self:setTool("hazards")
        return nil
    elseif key == "g" then
        self:setTool("decor")
        return nil
    elseif key == "o" then
        self:setTool("goal")
        return nil
    elseif key == "c" then
        self:setTool("chase")
        return nil
    elseif key == "k" then
        self:setTool("boss")
        return nil
    end

    if self.tool == "boss" then
        self:bossKeypressed(key)
    elseif self.tool == "chase" then
        if key == "[" then
            self:cycleChaseSection(-1)
        elseif key == "]" then
            self:cycleChaseSection(1)
        elseif key == "delete" or key == "backspace" then
            self:deleteChaseSelection()
        elseif key == "-" or key == "_" then
            self:adjustChaseField(-1)
        elseif key == "=" or key == "+" then
            self:adjustChaseField(1)
        elseif key == "e" then
            self:toggleChase()
        elseif key == "escape" then
            self.chaseSelected = nil
            self.chaseDrag = nil
        end
    elseif self.tool == "goal" then
        if key == "[" then
            self:cycleCarrier(-1)
        elseif key == "]" then
            self:cycleCarrier(1)
        elseif key == "b" then
            self.objective.startWithPlayer = not self.objective.startWithPlayer
        elseif key == "e" then
            self.objective.enabled = not self.objective.enabled
        end
    elseif self.tool == "tiles" then
        if key == "[" then
            self:cycleTileBrush(-1)
        elseif key == "]" then
            self:cycleTileBrush(1)
        end
    elseif self.tool == "platforms" then
        if key == "[" then
            self:cyclePlatform(-1)
        elseif key == "]" then
            self:cyclePlatform(1)
        elseif key == "delete" or key == "backspace" then
            self:deleteSelectedPlatform()
        elseif key == "-" or key == "_" then
            self:adjustPlatformField(-1)
        elseif key == "=" or key == "+" then
            self:adjustPlatformField(1)
        end
    elseif self.tool == "hazards" then
        if key == "[" then
            self:cycleHazard(-1)
        elseif key == "]" then
            self:cycleHazard(1)
        elseif key == "delete" or key == "backspace" then
            self:deleteSelectedHazard()
        elseif key == "-" or key == "_" then
            self:adjustHazardField(-1)
        elseif key == "=" or key == "+" then
            self:adjustHazardField(1)
        elseif key == "escape" then
            self.hazardSelected = nil
            self.hazardDrag = nil
        end
    elseif self.tool == "decor" then
        if key == "[" then
            self:cycleDecor(-1)
        elseif key == "]" then
            self:cycleDecor(1)
        elseif key == "delete" or key == "backspace" then
            self:deleteSelectedDecor()
        elseif key == "-" or key == "_" then
            self:adjustDecorScale(-1)
        elseif key == "=" or key == "+" then
            self:adjustDecorScale(1)
        elseif key == "1" then
            self:setDecorLayer("background")
        elseif key == "2" then
            self:setDecorLayer("midground")
        elseif key == "3" then
            self:setDecorLayer("foreground")
        elseif key == "escape" then
            self.decorSelected = nil
            self.decorDrag = nil
        end
    end

    if key == "return" or key == "space" then
        self.dragging = false
        self.platformDrag = nil
        self.hazardDrag = nil
        self.decorDrag = nil
        self.tilePainting = nil
        return "start"
    elseif key == "x" and self.tool == "actors" then
        self:clearEnemies()
    elseif key == "d" then
        self:resetDefaults()
    elseif key == "s" then
        self:openSavePrompt()
    elseif key == "m" then
        return "menu"
    elseif self.tool == "actors" then
        if key == "delete" or key == "backspace" then
            self:removeSelectedEnemy()
        elseif key == "[" then
            self:cycleStat(-1)
        elseif key == "]" then
            self:cycleStat(1)
        elseif key == "-" or key == "_" then
            self:adjustStat(-1)
        elseif key == "=" or key == "+" then
            self:adjustStat(1)
        elseif key == "q" then
            self:applyArchetypeIndex(self:getActiveArchetypeIndex() - 1)
        elseif key == "e" or key == "tab" then
            self:applyArchetypeIndex(self:getActiveArchetypeIndex() + 1)
        elseif key == "escape" then
            self.selected = nil
            self.dragging = false
        else
            local num = tonumber(key)
            if num and num >= 1 and num <= #Archetypes.LIST then
                self:applyArchetypeIndex(num)
            end
        end
    elseif key == "escape" then
        self.selected = nil
        self.platformSelected = nil
        self.hazardSelected = nil
        self.dragging = false
        self.platformDrag = nil
        self.hazardDrag = nil
    end
    return nil
end

---------------------------------------------------------------------------
-- Chase demon tool. `chaseSelected` is "demon", a section index or nil.

function Setup:toggleChase()
    if self.chaseConfig then
        self.chaseRemoved = self.chaseConfig -- so adding it back keeps its settings
        self.chaseConfig = nil
        self.chaseSelected = nil
    else
        self.chaseConfig = self.chaseRemoved or Chase.normalizeConfig({})
        self.chaseSelected = "demon"
    end
    self.chaseFieldIndex = 1
    self.chaseDrag = nil
end

function Setup:getSelectedSection()
    return self.chaseConfig and self.chaseConfig.sections[self.chaseSelected]
end

-- The demon uses the last section at or before it, so they stay in column order.
function Setup:setSectionColumn(section, tx)
    section.tx = clamp(tx, 1, (Tilemap.dimensions(self.tileLayout)))
    local sections = self.chaseConfig.sections
    table.sort(sections, function(a, b) return a.tx < b.tx end)
    for i, s in ipairs(sections) do
        if s == section then self.chaseSelected = i end
    end
end

function Setup:addChaseSection()
    local cfg = self.chaseConfig
    if not cfg then return end
    local tx = math.floor(self:newPiecePos() / Tilemap.TILE_SIZE) + 1
    local speed = cfg.sections[1].speed
    for _, s in ipairs(cfg.sections) do
        if s.tx <= tx then speed = s.speed end
    end
    local section = { tx = tx, speed = speed }
    cfg.sections[#cfg.sections + 1] = section
    self:setSectionColumn(section, tx)
    self.chaseFieldIndex = #Setup.CHASE_FIELDS + 2
end

-- Removes the selected section, or the demon when that is selected. A demon
-- always keeps one section.
function Setup:deleteChaseSelection()
    if self.chaseSelected == "demon" then
        self:toggleChase()
    elseif self:getSelectedSection() and #self.chaseConfig.sections > 1 then
        table.remove(self.chaseConfig.sections, self.chaseSelected)
        self.chaseSelected = math.min(self.chaseSelected, #self.chaseConfig.sections)
    end
    self.chaseDrag = nil
end

function Setup:cycleChaseSection(dir)
    if not self.chaseConfig then return end
    local n = #self.chaseConfig.sections
    local cur = self:getSelectedSection() and self.chaseSelected or (dir > 0 and 0 or 1)
    self.chaseSelected = (cur - 1 + dir) % n + 1
    self.chaseFieldIndex = #Setup.CHASE_FIELDS + 2
end

-- Field definition i and the table it edits.
function Setup:chaseField(i)
    local n = #Setup.CHASE_FIELDS
    if i <= n then
        return Setup.CHASE_FIELDS[i], self.chaseConfig
    end
    local section = self:getSelectedSection()
    if section then
        return Setup.CHASE_SECTION_FIELDS[i - n], section
    end
end

function Setup:adjustChaseField(dir)
    if not self.chaseConfig then return end
    local fd, target = self:chaseField(self.chaseFieldIndex)
    if not fd then return end
    local value = roundTo(clamp(target[fd.key] + fd.step * dir, fd.min, fd.max), fd.decimals)
    if fd.key == "tx" then
        self:setSectionColumn(target, value)
        return
    end
    target[fd.key] = value
    if fd.key == "minSpeed" then
        target.maxSpeed = math.max(target.maxSpeed, value)
    elseif fd.key == "maxSpeed" then
        target.minSpeed = math.min(target.minSpeed, value)
    end
end

-- The start is usually left of the map, where its marker waits at the edge.
function Setup:chaseMarkerX(which)
    if which == "demon" then
        return clamp(self.chaseConfig.startX, 6, (self:getWorldSize()))
    end
    return (self.chaseConfig.sections[which].tx - 1) * Tilemap.TILE_SIZE
end

function Setup:chaseHitTest(x)
    if not self.chaseConfig then return nil end
    local best, bestD = nil, 8
    for i = 0, #self.chaseConfig.sections do
        local which = (i == 0) and "demon" or i
        local d = math.abs(self:chaseMarkerX(which) - x)
        if d < bestD or (d == bestD and best and which == self.chaseSelected) then
            best, bestD = which, d
        end
    end
    return best
end

function Setup:chaseMousepressed(x, y, wx, button)
    if button == 1 and pointInRect(x, y, Setup.CHASE_PANEL) then
        if pointInRect(x, y, Setup.CHASE_BTN_TOGGLE) then
            self:toggleChase()
        elseif not self.chaseConfig then
            return
        elseif pointInRect(x, y, Setup.CHASE_BTN_ADD_SECTION) then
            self:addChaseSection()
        else
            local sel = self:getSelectedSection() and self.chaseSelected
            local first, last = listPage(sel, #self.chaseConfig.sections, Setup.CHASE_LIST_ROWS)
            for i = first, last do
                local r = chaseListRect(i - first + 1)
                if pointInRect(x, y, r) then
                    self.chaseSelected = i
                    self.chaseFieldIndex = #Setup.CHASE_FIELDS + 2
                    if x >= r.x + r.w - 26 then
                        self:deleteChaseSelection()
                    end
                    return
                end
            end
            for i = 1, #Setup.CHASE_FIELDS + #Setup.CHASE_SECTION_FIELDS do
                if self:chaseField(i) and pointInRect(x, y, chaseFieldRect(i)) then
                    self.chaseFieldIndex = i
                    local minus, plus = chaseFieldButtonRects(i)
                    if pointInRect(x, y, minus) then
                        self:adjustChaseField(-1)
                    elseif pointInRect(x, y, plus) then
                        self:adjustChaseField(1)
                    end
                    return
                end
            end
        end
    elseif y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
        self.chaseSelected = self:chaseHitTest(wx)
        if button == 2 then
            self:deleteChaseSelection()
        elseif self.chaseSelected then
            self.chaseFieldIndex = (self.chaseSelected == "demon") and 1 or #Setup.CHASE_FIELDS + 2
            self.chaseDrag = true
        end
    end
end

function Setup:updateChaseDrag(wx)
    if self.chaseSelected == "demon" then
        self.chaseConfig.startX = clamp(roundTo(wx), 0, (self:getWorldSize()))
    elseif self:getSelectedSection() then
        self:setSectionColumn(self:getSelectedSection(), math.floor(wx / Tilemap.TILE_SIZE + 0.5) + 1)
    end
end

function Setup:mousepressed(x, y, button, tilemap, platforms)
    if self.savePrompt then
        return nil
    end

    if button == 3 then
        self.panDrag = { startX = x, startY = y, camX = self.camX, camY = self.camY }
        return nil
    end

    local wx, wy = x + self.camX, y + self.camY

    if (button == 1 or button == 2) and y >= Setup.WORLD_BOTTOM and y < 704 then
        return nil
    end

    if button == 1 then
        if pointInRect(x, y, Setup.BTN_ACTORS) then
            self:setTool("actors")
            return nil
        elseif pointInRect(x, y, Setup.BTN_TILES) then
            self:setTool("tiles")
            return nil
        elseif pointInRect(x, y, Setup.BTN_PLATFORMS) then
            self:setTool("platforms")
            return nil
        elseif pointInRect(x, y, Setup.BTN_START) then
            self.dragging = false
            self.platformDrag = nil
            self.hazardDrag = nil
            self.decorDrag = nil
            self.tilePainting = nil
            return "start"
        elseif pointInRect(x, y, Setup.BTN_DEFAULT) then
            self:resetDefaults()
            return nil
        elseif pointInRect(x, y, Setup.BTN_CLEAR) then
            self:clearEnemies()
            return nil
        elseif pointInRect(x, y, Setup.BTN_SAVE) then
            self:openSavePrompt()
            return nil
        elseif pointInRect(x, y, Setup.BTN_HAZARDS) then
            self:setTool("hazards")
            return nil
        elseif pointInRect(x, y, Setup.BTN_DECOR) then
            self:setTool("decor")
            return nil
        elseif pointInRect(x, y, Setup.BTN_GOAL) then
            self:setTool("goal")
            return nil
        elseif pointInRect(x, y, Setup.BTN_CHASE) then
            self:setTool("chase")
            return nil
        elseif pointInRect(x, y, Setup.BTN_BOSS) then
            self:setTool("boss")
            return nil
        elseif pointInRect(x, y, Setup.BTN_ADD_COLS) then
            self:extendCols(Setup.GROW_STEP)
            return nil
        elseif pointInRect(x, y, Setup.BTN_ADD_ROWS) then
            self:extendRows(Setup.GROW_STEP)
            return nil
        end
    end

    if self.tool == "goal" then
        if button == 1 then
            if pointInRect(x, y, Setup.GOAL_BTN_TOGGLE) then
                self.objective.enabled = not self.objective.enabled
            elseif pointInRect(x, y, Setup.GOAL_BTN_CARRIER) then
                self:cycleCarrier(1)
            elseif y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
                local tx, ty = tilemap:worldToTile(wx, wy)
                self:setDoghouseTile(tx, ty)
                self.goalDrag = true
            end
        elseif button == 2 then
            if y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
                self:resetDoghouseToPlayer()
            end
        end
        return nil
    end

    if self.tool == "chase" then
        self:chaseMousepressed(x, y, wx, button)
        return nil
    elseif self.tool == "boss" then
        self:bossMousepressed(x, y, wx, wy, button)
        return nil
    end

    if self.tool == "tiles" then
        if button == 1 and pointInRect(x, y, Setup.TILE_PANEL) then
            for i = 1, #Tilemap.TILE_ORDER do
                if pointInRect(x, y, tilePaletteRect(i)) then
                    self.tileIndex = i
                    return nil
                end
            end
            return nil
        end
        if (button == 1 or button == 2) and y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            local tx, ty = tilemap:worldToTile(wx, wy)
            local tid = (button == 2) and 0 or self:currentTileId()
            self:setTile(tx, ty, tid)
            self.tilePainting = (button == 2) and "erase" or "paint"
        end
        return nil
    elseif self.tool == "platforms" then
        if button == 1 then
            if pointInRect(x, y, Setup.PLATFORM_BTN_ADD_GLIDE) then
                self:addPlatform("glide")
                return nil
            elseif pointInRect(x, y, Setup.PLATFORM_BTN_ADD_SWING) then
                self:addPlatform("swing")
                return nil
            elseif pointInRect(x, y, Setup.PLATFORM_BTN_ADD_CRUMBLE) then
                self:addPlatform("crumble")
                return nil
            elseif pointInRect(x, y, Setup.PLATFORM_BTN_DELETE) then
                self:deleteSelectedPlatform()
                return nil
            elseif pointInRect(x, y, Setup.PLATFORM_PANEL) then
                local first, last = listPage(self.platformSelected, #self.platformConfigs, 5)
                for i = first, last do
                    if pointInRect(x, y, platformListRect(i - first + 1)) then
                        self.platformSelected = i
                        self.platformFieldIndex = 1
                        return nil
                    end
                end
                local cfg = self:getSelectedPlatform()
                if cfg then
                    local fields = Setup.PLATFORM_FIELDS[cfg.kind]
                    for i = 1, #fields do
                        local minus, plus = platformFieldButtonRects(i)
                        if pointInRect(x, y, minus) then
                            self.platformFieldIndex = i
                            self:adjustPlatformField(-1)
                            return nil
                        elseif pointInRect(x, y, plus) then
                            self.platformFieldIndex = i
                            self:adjustPlatformField(1)
                            return nil
                        elseif pointInRect(x, y, platformFieldRect(i)) then
                            self.platformFieldIndex = i
                            return nil
                        end
                    end
                end
                return nil
            end

            local hit, part = self:platformHitTest(wx, wy, platforms)
            if hit then
                self.platformSelected = hit
                self.platformDrag = {
                    part = part,
                    startX = wx,
                    startY = wy,
                    orig = copyTable(self.platformConfigs[hit]),
                }
            else
                self.platformSelected = nil
                self.platformDrag = nil
            end
        end
        return nil
    elseif self.tool == "hazards" then
        if button == 1 then
            if pointInRect(x, y, Setup.HAZARD_BTN_ADD_BOUNCE) then
                self:addHazard("bounce")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_SPIKE) then
                self:addHazard("spike")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_WATER) then
                self:addHazard("water")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_DELETE) then
                self:deleteSelectedHazard()
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_GATE) then
                self:addHazard("gate")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_LEVER) then
                self:addHazard("lever")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_PLATE) then
                self:addHazard("plate")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_ECHO) then
                self:addHazard("echo_sensor")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_TARGET) then
                self:addHazard("attack_switch")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_NET) then
                self:addHazard("net")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_LAVA) then
                self:addHazard("lava")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_FIREBALL) then
                self:addHazard("fireball")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_BTN_ADD_SHIFTER) then
                self:addHazard("shifter")
                return nil
            elseif pointInRect(x, y, Setup.HAZARD_PANEL) then
                local first, last = listPage(self.hazardSelected, #self.hazardConfigs, 6)
                for i = first, last do
                    local r = hazardListRect(i - first + 1)
                    if pointInRect(x, y, r) then
                        local delR = { x = r.x + r.w - 26, y = r.y, w = 22, h = r.h }
                        if pointInRect(x, y, delR) then
                            self.hazardSelected = i
                            self:deleteSelectedHazard()
                        else
                            self.hazardSelected = i
                            self.hazardFieldIndex = 1
                        end
                        return nil
                    end
                end
                local cfg = self:getSelectedHazard()
                if cfg then
                    local fields = Setup.HAZARD_FIELDS[cfg.kind]
                    for i = 1, #fields do
                        local minus, plus = hazardFieldButtonRects(i)
                        if pointInRect(x, y, minus) then
                            self.hazardFieldIndex = i
                            self:adjustHazardField(-1)
                            return nil
                        elseif pointInRect(x, y, plus) then
                            self.hazardFieldIndex = i
                            self:adjustHazardField(1)
                            return nil
                        elseif pointInRect(x, y, hazardFieldRect(i)) then
                            self.hazardFieldIndex = i
                            return nil
                        end
                    end
                end
                return nil
            end

            local hit, part = self:hazardHitTest(wx, wy)
            if hit then
                self.hazardSelected = hit
                self.hazardFieldIndex = 1
                local cfg = self:getSelectedHazard()
                local orig = {
                    x = cfg.x, y = cfg.y, w = cfg.w, h = cfg.h,
                    angle = cfg.angle, strength = cfg.strength,
                    damage = cfg.damage, buoyancy = cfg.buoyancy, triggerX = cfg.triggerX,
                }
                if cfg.points then
                    orig.points = {}
                    for pi, p in ipairs(cfg.points) do
                        orig.points[pi] = { x = p.x, y = p.y }
                    end
                end
                self.hazardDrag = { part = part, startX = wx, startY = wy, orig = orig }
            else
                self.hazardSelected = nil
                self.hazardDrag = nil
            end
            return nil
        elseif button == 2 then
            local hit = self:hazardHitTest(wx, wy)
            if hit then
                self.hazardSelected = hit
                self:deleteSelectedHazard()
            end
            return nil
        end
        return nil
    elseif self.tool == "decor" then
        if button == 1 then
            if pointInRect(x, y, Setup.DECOR_BTN_ADD_HILL) then
                self:addDecor("hill")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_ADD_TREE) then
                self:addDecor("tree")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_ADD_STAR) then
                self:addDecor("star")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_DELETE) then
                self:deleteSelectedDecor()
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_LAYER_BG) then
                self:setDecorLayer("background")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_LAYER_MG) then
                self:setDecorLayer("midground")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_BTN_LAYER_FG) then
                self:setDecorLayer("foreground")
                return nil
            elseif pointInRect(x, y, Setup.DECOR_PANEL) then
                local shown = math.min(#self.decorConfigs, 8)
                for i = 1, shown do
                    local r = decorListRect(i)
                    if pointInRect(x, y, r) then
                        local delR = { x = r.x + r.w - 26, y = r.y, w = 22, h = r.h }
                        if pointInRect(x, y, delR) then
                            self.decorSelected = i
                            self:deleteSelectedDecor()
                        else
                            self.decorSelected = i
                            local d = self.decorConfigs[i]
                            self.decorBrushKind = d.kind
                            self.decorLayer = d.layer
                        end
                        return nil
                    end
                end
                return nil
            end

            local hit = self:decorHitTest(wx, wy)
            if hit then
                self.decorSelected = hit
                local d = self.decorConfigs[hit]
                self.decorBrushKind = d.kind
                self.decorLayer = d.layer
                self.decorDrag = {
                    startX = wx,
                    startY = wy,
                    orig = { x = d.x, y = d.y },
                }
            elseif y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
                local worldW, worldH = self:getWorldSize()
                local cfg = {
                    kind = self.decorBrushKind,
                    layer = self.decorLayer,
                    x = wx, y = wy, scale = 1, flip = false,
                }
                local norm = Decor.normalizeConfig(cfg, worldW, worldH)
                if norm then
                    self.decorConfigs[#self.decorConfigs + 1] = norm
                    self.decorSelected = #self.decorConfigs
                    self.decorDrag = {
                        startX = wx,
                        startY = wy,
                        orig = { x = norm.x, y = norm.y },
                    }
                    self:markLevelDirty()
                end
            else
                self.decorSelected = nil
                self.decorDrag = nil
            end
            return nil
        elseif button == 2 then
            local hit = self:decorHitTest(wx, wy)
            if hit then
                self.decorSelected = hit
                self:deleteSelectedDecor()
            end
            return nil
        end
        return nil
    end

    if button == 1 then
        if self:getSelectedSpawn() and pointInRect(x, y, self:getStatPanelRect()) then
            for i = 1, #self:getFields() do
                local minus, plus = statButtonRects(i)
                if pointInRect(x, y, minus) then
                    self.statIndex = i
                    self:adjustStat(-1)
                    return nil
                elseif pointInRect(x, y, plus) then
                    self.statIndex = i
                    self:adjustStat(1)
                    return nil
                elseif pointInRect(x, y, statRowRect(i)) then
                    self.statIndex = i
                    return nil
                end
            end
            return nil
        elseif y >= 704 then
            local slotW = 1280 / #Archetypes.LIST
            local idx = math.floor(x / slotW) + 1
            if idx >= 1 and idx <= #Archetypes.LIST then
                self:applyArchetypeIndex(idx)
            end
            return nil
        end

        if self.tool == "actors" and y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            local corner = self:patrolHandleAt(wx, wy, tilemap)
            if corner then
                self.patrolDrag = { corner = corner }
                self.dragging = false
                return nil
            end
        end

        local hit = self:findSpawnAtPoint(wx, wy, tilemap)
        if hit then
            self.selected = hit
            self.dragging = true
            self.patrolDrag = nil
            if type(hit) == "number" then
                self.brushIndex = Archetypes.get(self.enemySpawns[hit].archetype).index
            end
        else
            local tx, ty = tilemap:worldToTile(wx, wy)
            local def = Archetypes.get(self.brushIndex)
            if Setup.canPlaceAt(def.id, tx, ty, tilemap) then
                self.enemySpawns[#self.enemySpawns + 1] = {
                    archetype = def.id,
                    tx = tx,
                    ty = ty,
                    stats = defaultStats(def),
                    patrol = normalizePatrol(nil, tx, ty),
                }
                self.selected = #self.enemySpawns
                self.dragging = true
                self.patrolDrag = nil
            else
                self.selected = nil
                self.patrolDrag = nil
            end
        end
    elseif button == 2 then
        self.patrolDrag = nil
        local hit = self:findSpawnAtPoint(wx, wy, tilemap)
        if type(hit) == "number" then
            table.remove(self.enemySpawns, hit)
            if self.selected == hit then
                self.selected = nil
            elseif type(self.selected) == "number" and self.selected > hit then
                self.selected = self.selected - 1
            end
            self.dragging = false
        else
            self.selected = nil
        end
    end
    return nil
end

function Setup:mousemoved(x, y, tilemap, platforms)
    if self.panDrag then
        self.camX = self.panDrag.camX - (x - self.panDrag.startX)
        self.camY = self.panDrag.camY - (y - self.panDrag.startY)
        self:clampCamera()
        return
    end
    local wx, wy = x + self.camX, y + self.camY

    if self.tool == "tiles" then
        if self.tilePainting and y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            local tx, ty = tilemap:worldToTile(wx, wy)
            local tid = (self.tilePainting == "erase") and 0 or self:currentTileId()
            self:setTile(tx, ty, tid)
        end
        return
    elseif self.tool == "platforms" then
        if self.platformDrag then
            self:updatePlatformDrag(wx, wy)
        end
        return
    elseif self.tool == "hazards" then
        if self.hazardDrag then
            self:updateHazardDrag(wx, wy)
        end
        return
    elseif self.tool == "decor" then
        if self.decorDrag then
            self:updateDecorDrag(wx, wy)
        end
        return
    elseif self.tool == "goal" then
        if self.goalDrag and y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            local tx, ty = tilemap:worldToTile(wx, wy)
            self:setDoghouseTile(tx, ty)
        end
        return
    elseif self.tool == "chase" then
        if self.chaseDrag and self.chaseConfig then
            self:updateChaseDrag(wx)
        end
        return
    elseif self.tool == "boss" then
        if self.bossDrag then
            self:updateBossDrag(wx, wy, tilemap)
        end
        return
    end

    if self.patrolDrag then
        if y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            self:updatePatrolDrag(wx, wy, tilemap)
        end
        return
    end

    if not self.dragging or not self.selected or y >= Setup.WORLD_BOTTOM or y < Setup.WORLD_TOP then
        return
    end
    local tx, ty = tilemap:worldToTile(wx, wy)
    local archId
    if self.selected == "player" then
        archId = self.playerSpawn.archetype
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        archId = self.enemySpawns[self.selected].archetype
    else
        return
    end
    if not Setup.canPlaceAt(archId, tx, ty, tilemap) then
        return
    end

    local occupant = self:findSpawnAtTile(tx, ty)
    if occupant ~= nil and occupant ~= self.selected then
        return
    end

    if self.selected == "player" then
        local oldTx, oldTy = self.playerSpawn.tx, self.playerSpawn.ty
        self.playerSpawn.tx = tx
        self.playerSpawn.ty = ty
        if self.objective and self.objective.doghouse
           and self.objective.doghouse.tx == oldTx and self.objective.doghouse.ty == oldTy then
            self.objective.doghouse.tx = tx
            self.objective.doghouse.ty = ty
        end
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        local sp = self.enemySpawns[self.selected]
        local dtx = tx - sp.tx
        local dty = ty - sp.ty
        sp.tx = tx
        sp.ty = ty
        if sp.patrol and (dtx ~= 0 or dty ~= 0) then
            local p = normalizePatrol(sp.patrol, tx, ty)
            p.tx1 = p.tx1 + dtx
            p.tx2 = p.tx2 + dtx
            p.ty1 = p.ty1 + dty
            p.ty2 = p.ty2 + dty
            sp.patrol = normalizePatrol(p, tx, ty)
        end
    end
end

function Setup:mousereleased(button)
    if button == 1 then
        self.dragging = false
        self.patrolDrag = nil
        self.tilePainting = nil
        self.platformDrag = nil
        self.hazardDrag = nil
        self.decorDrag = nil
        self.goalDrag = nil
        self.chaseDrag = nil
        self.bossDrag = nil
    elseif button == 3 then
        self.panDrag = nil
    end
end

local function drawSpawnMarker(def, x, y, isPlayer, isSelected, labelText, alpha)
    alpha = alpha or 1
    local mv = Archetypes.MOVEMENT[def.movement]
    local atk = Archetypes.ATTACK[def.attack]
    local size = def.size
    local half = size * 0.5
    local r, g, b
    if isPlayer then
        r, g, b = 0.22, 0.84, 0.98
    else
        r, g, b = def.enemyColor[1], def.enemyColor[2], def.enemyColor[3]
    end

    if mv.shape == "circle" then
        love.graphics.setColor(r, g, b, 0.92 * alpha)
        love.graphics.circle("fill", x, y, half)
        love.graphics.setColor(1, 1, 1, 0.9 * alpha)
        love.graphics.circle("line", x, y, half)
        love.graphics.setColor(0.08, 0.10, 0.14, 0.75 * alpha)
        love.graphics.circle("line", x, y, half * 0.55)
    else
        local x0, y0 = x - half, y - half
        love.graphics.setColor(r, g, b, 0.92 * alpha)
        love.graphics.rectangle("fill", x0, y0, size, size, 2, 2)
        love.graphics.setColor(1, 1, 1, 0.9 * alpha)
        love.graphics.rectangle("line", x0, y0, size, size, 2, 2)
        love.graphics.setColor(0.08, 0.10, 0.14, 0.78 * alpha)
        if mv.id == "jump" then
            love.graphics.rectangle("line", x0 + 5, y0 + 5, size - 10, size - 10)
        elseif mv.id == "walk_jump" then
            love.graphics.rectangle("fill", x0 + 6, y0 + 6, size - 12, size - 12)
        end
    end

    -- Attack indicator
    if atk.id == "ranged" then
        love.graphics.setColor(1.0, 0.95, 0.45, alpha)
        love.graphics.circle("fill", x + half + 4, y, 3.5)
    else
        love.graphics.setColor(1.0, 0.42, 0.35, alpha)
        love.graphics.rectangle("fill", x + half + 1, y - 3, 6, 6)
    end

    -- Selection highlight
    if isSelected then
        love.graphics.setColor(1.0, 0.95, 0.35, 1.0)
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", x - half - 6, y - half - 6, size + 12, size + 12, 3, 3)
        love.graphics.setLineWidth(1)
    end

    love.graphics.setColor(1, 1, 1, 0.95 * alpha)
    love.graphics.printf(labelText, x - 60, y - half - 18, 120, "center")
end

local function drawTilePalette(setup)
    local p = Setup.TILE_PANEL
    local accent = { 0.35, 0.82, 0.72, 1.0 }
    UI.panel(p, accent)
    local current = Tilemap.TILES[setup:currentTileId()]
    UI.title(p, ("TILE PALETTE · %s"):format(current and current.name or ""), accent)

    local mx, my = love.mouse.getPosition()
    for i, tid in ipairs(Tilemap.TILE_ORDER) do
        local r = tilePaletteRect(i)
        local def = Tilemap.TILES[tid]
        local active = (i == setup.tileIndex)
        local hovered = mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        if active then
            UI.setColor(UI.COLORS.rowActive)
        elseif hovered then
            UI.setColor({ 0.15, 0.20, 0.27, 1.0 })
        else
            UI.setColor({ 0.10, 0.13, 0.18, 1.0 })
        end
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)
        if active then
            UI.setColor(accent)
        elseif hovered then
            UI.setColor(UI.COLORS.key, 0.85)
        else
            UI.setColor({ 0.28, 0.36, 0.48, 1.0 })
        end
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)
        if active then
            UI.setColor(accent)
            love.graphics.rectangle("fill", r.x, r.y + 4, 2, r.h - 8, 1, 1)
        end

        if tid == 0 then
            love.graphics.setColor(0.08, 0.09, 0.12, 1.0)
            love.graphics.rectangle("fill", r.x + r.w - 24, r.y + 5, 18, 18, 3, 3)
            love.graphics.setColor(0.35, 0.40, 0.50, 1.0)
            love.graphics.rectangle("line", r.x + r.w - 24, r.y + 5, 18, 18, 3, 3)
        else
            local c = def.color
            love.graphics.setColor(c[1], c[2], c[3], 1.0)
            love.graphics.rectangle("fill", r.x + r.w - 24, r.y + 5, 18, 18, 3, 3)
            local bc = def.border
            love.graphics.setColor(bc[1], bc[2], bc[3], 1.0)
            love.graphics.rectangle("line", r.x + r.w - 24, r.y + 5, 18, 18, 3, 3)
        end

        UI.text(r.x + 6, r.y + 6, def.name, active and UI.COLORS.text or UI.COLORS.muted)
        UI.text(r.x + 6, r.y + 26, "[" .. (Tilemap.TILE_TO_CHAR[tid] or "?") .. "]", active and accent or UI.COLORS.dim)
    end

    UI.text(p.x + 14, p.y + 160, "Pick a tile, then paint it on the map.", UI.COLORS.dim)
end

local function drawPlatformPanel(setup, platforms)
    local p = Setup.PLATFORM_PANEL
    local accent = { 0.66, 0.56, 0.95, 1.0 }
    UI.panel(p, accent)
    UI.title(p, ("PLATFORMS · %d"):format(#setup.platformConfigs), accent)

    UI.button(Setup.PLATFORM_BTN_ADD_GLIDE, "+ Glide", { style = "primary" })
    UI.button(Setup.PLATFORM_BTN_ADD_SWING, "+ Swing", { style = "primary" })
    UI.button(Setup.PLATFORM_BTN_ADD_CRUMBLE, "+ Crumble", { style = "primary" })
    UI.button(Setup.PLATFORM_BTN_DELETE, "Delete", { style = "danger" })

    local first, last = listPage(setup.platformSelected, #setup.platformConfigs, 5)
    if #setup.platformConfigs == 0 then
        UI.empty(p.x + 12, p.y + 76, p.w - 24, "No platforms yet.\nAdd one above.")
    end
    local mx, my = love.mouse.getPosition()
    for i = first, last do
        local r = platformListRect(i - first + 1)
        local cfg = setup.platformConfigs[i]
        local active = (i == setup.platformSelected)
        local hovered = not active and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        if active then
            UI.setColor(UI.COLORS.rowActive)
        elseif hovered then
            UI.setColor({ 0.15, 0.18, 0.26, 0.95 })
        else
            UI.setColor(UI.COLORS.row)
        end
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        if active then
            UI.setColor(accent)
            love.graphics.rectangle("fill", r.x, r.y + 3, 2, r.h - 6, 1, 1)
        end
        UI.setColor(active and accent or UI.COLORS.dim, 0.7)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
        local idxLabel = ("#%d"):format(i)
        UI.text(r.x + 8, r.y + 2, idxLabel, active and accent or UI.COLORS.dim)
        local kw = love.graphics.getFont():getWidth(idxLabel)
        UI.text(r.x + 8 + kw + 10, r.y + 2, PLATFORM_LABELS[cfg.kind], active and UI.COLORS.text or UI.COLORS.muted)
    end
    if #setup.platformConfigs > 5 then
        UI.text(p.x + 14, p.y + 168, ("%d-%d of %d · [ ] steps through"):format(first, last, #setup.platformConfigs), UI.COLORS.dim)
    end

    local cfg = setup:getSelectedPlatform()
    if cfg then
        local fields = Setup.PLATFORM_FIELDS[cfg.kind]
        for i, fd in ipairs(fields) do
            local r = platformFieldRect(i)
            local active = (i == setup.platformFieldIndex)
            local minus, plus = platformFieldButtonRects(i)
            local value = cfg[fd.key] or fd.min
            UI.fieldRow(r, fd.label, formatFieldValue(fd, value), active, minus, plus)
        end
    else
        UI.empty(p.x + 12, p.y + 190, p.w - 24, "Select a platform to edit its values.\nUse the buttons above to add one.")
    end
end

function Setup:drawWorld(tilemap, showFullDebug, platforms)
    local ts = tilemap.tileSize

    -- Subtle placement grid during setup
    love.graphics.setColor(1, 1, 1, 0.04)
    for c = 1, tilemap.cols do
        local gx = (c - 1) * ts
        love.graphics.line(gx, ts, gx, tilemap.height - ts)
    end
    for r = 2, tilemap.rows - 1 do
        local gy = (r - 1) * ts
        love.graphics.line(ts, gy, tilemap.width - ts, gy)
    end

    -- Hazard previews in setup mode
    local previewHazards = Hazards.new(self.hazardConfigs)
    previewHazards:draw()
    if self.tool == "hazards" then
        for i, cfg in ipairs(self.hazardConfigs) do
            if i == self.hazardSelected then
                local x0 = cfg.x - cfg.w * 0.5
                local y0 = cfg.y - cfg.h * 0.5
                love.graphics.setColor(1.0, 0.95, 0.35, 1.0)
                love.graphics.rectangle("line", x0 - 3, y0 - 3, cfg.w + 6, cfg.h + 6)
                for _, h in ipairs(Setup.hazardHandles(cfg)) do
                    love.graphics.setColor(1.0, 0.92, 0.45, 0.6)
                    if h.part == "trigger" then
                        love.graphics.line(h.x, 0, h.x, tilemap.height)
                        love.graphics.print("TRIGGER", h.x + 8, h.y - 18)
                    else
                        love.graphics.line(cfg.x, cfg.y, h.x, h.y)
                        if h.part == "dest" then
                            love.graphics.rectangle("line", h.x - cfg.w * 0.5, h.y - cfg.h * 0.5, cfg.w, cfg.h)
                        end
                    end
                    love.graphics.setColor(1.0, 0.92, 0.45, 1.0)
                    love.graphics.circle("fill", h.x, h.y, 6)
                    love.graphics.setColor(0.1, 0.08, 0.04, 1.0)
                    love.graphics.circle("line", h.x, h.y, 6)
                end
                if cfg.kind == "bounce" then
                    local ang = math.rad(cfg.angle or 270)
                    local hx = cfg.x + math.cos(ang) * 32
                    local hy = cfg.y + math.sin(ang) * 32
                    love.graphics.setColor(1.0, 0.92, 0.45, 1.0)
                    love.graphics.circle("fill", hx, hy, 5)
                    love.graphics.setColor(0.1, 0.08, 0.04, 1.0)
                    love.graphics.circle("line", hx, hy, 5)
                end
            end
        end
    end

    -- Decoration previews in setup mode (drawn at world positions)
    local previewDecor = Decor.new(self.decorConfigs)
    previewDecor:drawAll()
    if self.tool == "decor" then
        for i, d in ipairs(self.decorConfigs) do
            if i == self.decorSelected then
                local hw, hh = Decor.bounds(d.kind, d.scale)
                love.graphics.setColor(1.0, 0.95, 0.35, 1.0)
                love.graphics.rectangle("line", d.x - hw - 3, d.y - hh - 3, hw * 2 + 6, hh * 2 + 6)
            end
        end
    end

    local mx, my = love.mouse.getPosition()
    local wx, wy = mx + self.camX, my + self.camY
    if self.tool == "actors" and my >= Setup.WORLD_TOP and my < Setup.WORLD_BOTTOM then
        -- Hover preview ghost on empty open/step tile
        local tx, ty = tilemap:worldToTile(wx, wy)
        local def = Archetypes.get(self.brushIndex)
        if Setup.canPlaceAt(def.id, tx, ty, tilemap) then
            local hovered = self:findSpawnAtTile(tx, ty)
            if not hovered and not self.dragging then
                local gx, gy = Setup.getWorldPos(def.id, tx, ty, tilemap)
                love.graphics.setColor(def.enemyColor[1], def.enemyColor[2], def.enemyColor[3], 0.35)
                if def.movement == "fly" then
                    love.graphics.circle("fill", gx, gy, def.size * 0.5)
                else
                    love.graphics.rectangle("fill", gx - def.size * 0.5, gy - def.size * 0.5, def.size, def.size)
                end
                love.graphics.setColor(1, 1, 1, 0.45)
                love.graphics.rectangle("line", (tx - 1) * ts, (ty - 1) * ts, ts, ts)
            end
        end
    elseif self.tool == "tiles" and my >= Setup.WORLD_TOP and my < Setup.WORLD_BOTTOM then
        local tx, ty = tilemap:worldToTile(wx, wy)
        love.graphics.setColor(0.95, 0.85, 0.35, 0.85)
        love.graphics.rectangle("line", (tx - 1) * ts, (ty - 1) * ts, ts, ts)
    end

    self:drawBossWorld(tilemap)

    -- Chase demon start and speed sections
    if self.chaseConfig then
        local active = (self.tool == "chase")
        love.graphics.setFont(UI.font(10))
        local function marker(which, label, r, g, b, row)
            local x = self:chaseMarkerX(which)
            local selected = active and self.chaseSelected == which
            love.graphics.setColor(r, g, b, selected and 1 or active and 0.75 or 0.25)
            love.graphics.setLineWidth(selected and 3 or 1)
            love.graphics.line(x, 0, x, tilemap.height)
            love.graphics.setLineWidth(1)
            if active then
                love.graphics.print(label, x + 6, self.camY + 72 + row * 14)
            end
        end
        for i, s in ipairs(self.chaseConfig.sections) do
            marker(i, ("%d px/s"):format(s.speed), 1.0, 0.75, 0.3, 1)
        end
        marker("demon", ("DEMON START %d"):format(self.chaseConfig.startX), 1.0, 0.3, 0.3, 0)
        love.graphics.setFont(UI.font(12))
    end

    -- Objective marker: doghouse return zone
    if self.objective and self.objective.doghouse then
        local dh = self.objective.doghouse
        local cx, cy = tilemap:tileToWorldCenter(dh.tx, dh.ty)
        local hw, hh = Objective.DOGHOUSE_HALF_W, Objective.DOGHOUSE_HALF_H
        local active = (self.tool == "goal")
        love.graphics.setColor(0.35, 0.95, 0.55, active and 0.14 or 0.06)
        love.graphics.rectangle("fill", cx - hw, cy - hh, hw * 2, hh * 2, 8, 8)
        love.graphics.setColor(0.35, 0.95, 0.55, active and 0.95 or 0.45)
        love.graphics.setLineWidth(active and 2 or 1)
        love.graphics.rectangle("line", cx - hw, cy - hh, hw * 2, hh * 2, 8, 8)
        love.graphics.setLineWidth(1)
        local hx = cx
        local hy = cy + hh - 22
        love.graphics.rectangle("line", hx - 14, hy - 12, 28, 20, 2, 2)
        love.graphics.polygon("line", hx - 18, hy - 12, hx, hy - 26, hx + 18, hy - 12)
        love.graphics.circle("fill", hx, hy + 2, 5)
        if active then
            love.graphics.setFont(UI.font(10))
            love.graphics.setColor(0.72, 1.0, 0.88, 0.95)
            love.graphics.print("DOGHOUSE", cx - 26, cy - hh - 14)
        end
    end

    local focusEnemy = (type(self.selected) == "number") and self.selected or nil

    -- Draw Player Spawn Marker
    do
        local pDef = Archetypes.get(self.playerSpawn.archetype)
        local px, py = Setup.getWorldPos(pDef.id, self.playerSpawn.tx, self.playerSpawn.ty, tilemap)
        local alpha = focusEnemy and 0.45 or 1
        drawSpawnMarker(pDef, px, py, true, self.selected == "player", "PLAYER", alpha)
    end

    -- Highlight a hovered patrol corner handle
    local hoverCorner
    if self.tool == "actors" and my >= Setup.WORLD_TOP and my < Setup.WORLD_BOTTOM then
        hoverCorner = self:patrolHandleAt(wx, wy, tilemap)
    end

    -- Draw Enemy Spawn Markers
    for i, sp in ipairs(self.enemySpawns) do
        local def = Archetypes.get(sp.archetype)
        local ex, ey = Setup.getWorldPos(def.id, sp.tx, sp.ty, tilemap)
        local tag = sp.boss and ("#%d %s"):format(i, Setup.bossName(sp)) or ("#%d [%s]"):format(i, def.key)
        local alpha = (focusEnemy and i ~= focusEnemy) and 0.45 or 1
        drawSpawnMarker(def, ex, ey, false, self.selected == i, tag, alpha)
        if self.selected == i then
            local p = normalizePatrol(sp.patrol, sp.tx, sp.ty)
            local x1, y1, x2, y2 = Setup.getPatrolWorldRect(p, ts)

            -- Aggro radius
            love.graphics.setColor(1.0, 0.62, 0.22, 0.45)
            love.graphics.setLineWidth(1)
            love.graphics.circle("line", ex, ey, p.aggro)

            -- Patrol box
            love.graphics.setColor(0.30, 0.95, 0.75, 0.95)
            love.graphics.setLineWidth(2)
            love.graphics.rectangle("line", x1, y1, x2 - x1, y2 - y1)
            love.graphics.setLineWidth(1)

            -- Box label
            local tagW = 52
            love.graphics.setColor(0.05, 0.10, 0.10, 0.88)
            love.graphics.rectangle("fill", x1, y1 - 18, tagW, 15, 3, 3)
            love.graphics.setColor(0.30, 0.95, 0.75, 0.95)
            love.graphics.rectangle("line", x1, y1 - 18, tagW, 15, 3, 3)
            love.graphics.setColor(0.72, 1.0, 0.88, 1.0)
            love.graphics.print("PATROL", x1 + 5, y1 - 18)

            -- Corner handles
            local corners = {
                { id = "tl", x = x1, y = y1 },
                { id = "tr", x = x2, y = y1 },
                { id = "bl", x = x1, y = y2 },
                { id = "br", x = x2, y = y2 },
            }
            for _, c in ipairs(corners) do
                local hovered = (hoverCorner == c.id)
                local hs = hovered and 14 or 10
                if hovered then
                    love.graphics.setColor(1.0, 0.95, 0.45, 1.0)
                else
                    love.graphics.setColor(0.30, 0.95, 0.75, 1.0)
                end
                love.graphics.rectangle("fill", c.x - hs * 0.5, c.y - hs * 0.5, hs, hs, 2, 2)
                love.graphics.setColor(0.05, 0.08, 0.10, 1.0)
                love.graphics.rectangle("line", c.x - hs * 0.5, c.y - hs * 0.5, hs, hs, 2, 2)
            end
        end
    end

    -- Bone carrier marker in the editor
    if self.objective and self.objective.enabled and #self.enemySpawns > 0 then
        local carrierIdx = clamp(self.objective.carrierIndex or 1, 1, #self.enemySpawns)
        local sp = self.enemySpawns[carrierIdx]
        if sp then
            local def = Archetypes.get(sp.archetype)
            local cx, cy = Setup.getWorldPos(def.id, sp.tx, sp.ty, tilemap)
            local t = love.timer and love.timer.getTime and love.timer.getTime() or 0
            local bob = math.sin(t * 4) * 2
            love.graphics.setColor(1.0, 0.95, 0.78, 0.95)
            love.graphics.circle("fill", cx, cy - def.size * 0.5 - 20 + bob, 5)
            love.graphics.setColor(1.0, 0.62, 0.9, 0.9)
            love.graphics.setLineWidth(2)
            love.graphics.circle("line", cx, cy, def.size * 0.5 + 7 + bob * 0.5)
            love.graphics.setLineWidth(1)
            if self.tool == "goal" then
                love.graphics.setFont(UI.font(10))
                love.graphics.setColor(1.0, 0.72, 0.95, 0.95)
                love.graphics.print("CARRIER", cx - 24, cy - def.size * 0.5 - 38 + bob)
            end
        end
    end

    -- Platform editing handles
    if self.tool == "platforms" and platforms then
        for i, p in ipairs(platforms.list) do
            local selected = (i == self.platformSelected)
            local x0 = p.x - p.halfW
            local y0 = p.y - p.halfH
            if selected then
                love.graphics.setColor(1.0, 0.85, 0.35, 1.0)
                love.graphics.rectangle("line", x0 - 4, y0 - 4, p.w + 8, p.h + 8)
            else
                love.graphics.setColor(1, 1, 1, 0.35)
                love.graphics.rectangle("line", x0, y0, p.w, p.h)
            end

            if p.kind == "glide" then
                local function handle(hx, hy, active)
                    love.graphics.setColor(active and 1.0 or 0.95, active and 0.6 or 0.75, 0.25, 1.0)
                    love.graphics.rectangle("fill", hx - 4, hy - 4, 8, 8)
                    love.graphics.setColor(0.1, 0.08, 0.04, 1.0)
                    love.graphics.rectangle("line", hx - 4, hy - 4, 8, 8)
                end
                handle(p.x1, p.y1, selected)
                handle(p.x2, p.y2, selected)
            elseif p.kind == "swing" then
                love.graphics.setColor(selected and 1.0 or 0.85, selected and 0.75 or 0.6, 1.0, 1.0)
                love.graphics.circle("fill", p.pivotX, p.pivotY, 6)
                love.graphics.setColor(0.1, 0.06, 0.16, 1.0)
                love.graphics.circle("line", p.pivotX, p.pivotY, 6)
            end

            love.graphics.setColor(1, 1, 1, selected and 0.95 or 0.55)
            love.graphics.print(("#%d"):format(i), x0, y0 - 14)
        end
    end

end

local function drawDecorPanel(setup)
    local p = Setup.DECOR_PANEL
    local accent = { 0.55, 0.85, 0.60, 1.0 }
    UI.panel(p, accent)
    UI.title(p, ("DECORATIONS · %d"):format(#setup.decorConfigs), accent)

    UI.button(Setup.DECOR_BTN_ADD_HILL, "+ Hill", { active = setup.decorBrushKind == "hill", activeFill = { 0.18, 0.34, 0.22, 1.0 }, activeBorder = accent })
    UI.button(Setup.DECOR_BTN_ADD_TREE, "+ Tree", { active = setup.decorBrushKind == "tree", activeFill = { 0.18, 0.34, 0.22, 1.0 }, activeBorder = accent })
    UI.button(Setup.DECOR_BTN_ADD_STAR, "+ Star", { active = setup.decorBrushKind == "star", activeFill = { 0.18, 0.34, 0.22, 1.0 }, activeBorder = accent })
    UI.button(Setup.DECOR_BTN_DELETE, "Delete", { style = "danger" })

    local layerFill = { 0.16, 0.28, 0.42, 1.0 }
    UI.button(Setup.DECOR_BTN_LAYER_BG, "Background", { active = setup.decorLayer == "background", activeFill = layerFill, activeBorder = UI.COLORS.accent })
    UI.button(Setup.DECOR_BTN_LAYER_MG, "Midground", { active = setup.decorLayer == "midground", activeFill = layerFill, activeBorder = UI.COLORS.accent })
    UI.button(Setup.DECOR_BTN_LAYER_FG, "Foreground", { active = setup.decorLayer == "foreground", activeFill = layerFill, activeBorder = UI.COLORS.accent })

    local shown = math.min(#setup.decorConfigs, 8)
    if shown == 0 then
        UI.empty(p.x + 12, p.y + 110, p.w - 24, "No decorations yet.\nPick a kind and layer, then click the map.")
    end
    local mx, my = love.mouse.getPosition()
    for i = 1, shown do
        local r = decorListRect(i)
        local d = setup.decorConfigs[i]
        local active = (i == setup.decorSelected)
        local hovered = not active and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        if active then
            UI.setColor(UI.COLORS.rowActive)
        elseif hovered then
            UI.setColor({ 0.15, 0.18, 0.26, 0.95 })
        else
            UI.setColor(UI.COLORS.row)
        end
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        if active then
            UI.setColor(accent)
            love.graphics.rectangle("fill", r.x, r.y + 2, 2, r.h - 4, 1, 1)
        end
        UI.setColor(active and accent or UI.COLORS.dim, 0.7)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
        local label = ("#%d  %s · %s"):format(i, Decor.KIND_LABELS[d.kind], Decor.LAYER_LABELS[d.layer])
        UI.text(r.x + 8, r.y + 1, label, active and UI.COLORS.text or UI.COLORS.muted)
        UI.button({ x = r.x + r.w - 24, y = r.y + 1, w = 20, h = r.h - 2 }, "X", { style = "danger" })
    end
    if #setup.decorConfigs > shown then
        UI.text(p.x + 14, decorListRect(shown).y + 18, ("+%d more — click one on the map"):format(#setup.decorConfigs - shown), UI.COLORS.dim)
    end
end

local function drawHazardPanel(setup)
    local p = Setup.HAZARD_PANEL
    local accent = { 0.95, 0.62, 0.35, 1.0 }
    UI.panel(p, accent)
    UI.title(p, ("HAZARDS · %d"):format(#setup.hazardConfigs), accent)

    UI.button(Setup.HAZARD_BTN_ADD_BOUNCE, "+ Bounce", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_SPIKE, "+ Spike", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_WATER, "+ Water", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_DELETE, "Delete", { style = "danger" })
    UI.button(Setup.HAZARD_BTN_ADD_GATE, "+ Gate", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_LEVER, "+ Lever", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_PLATE, "+ Plate", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_ECHO, "+ Echo", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_TARGET, "+ Target", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_NET, "+ Net", { style = "primary" })

    UI.button(Setup.HAZARD_BTN_ADD_LAVA, "+ Lava", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_FIREBALL, "+ Fireball", { style = "primary" })
    UI.button(Setup.HAZARD_BTN_ADD_SHIFTER, "+ Shifter", { style = "primary" })

    local first, last = listPage(setup.hazardSelected, #setup.hazardConfigs, 6)
    if #setup.hazardConfigs == 0 then
        UI.empty(p.x + 12, p.y + 122, p.w - 24, "No hazards or devices yet.\nAdd one above (gates need a trigger on a channel).")
    end
    local mx, my = love.mouse.getPosition()
    for i = first, last do
        local r = hazardListRect(i - first + 1)
        local cfg = setup.hazardConfigs[i]
        local active = (i == setup.hazardSelected)
        local hovered = not active and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
        if active then
            UI.setColor(UI.COLORS.rowActive)
        elseif hovered then
            UI.setColor({ 0.15, 0.18, 0.26, 0.95 })
        else
            UI.setColor(UI.COLORS.row)
        end
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        if active then
            UI.setColor(accent)
            love.graphics.rectangle("fill", r.x, r.y + 3, 2, r.h - 6, 1, 1)
        end
        UI.setColor(active and accent or UI.COLORS.dim, 0.7)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
        local chTag = (cfg.channel and cfg.channel ~= "") and (" [" .. cfg.channel .. "]") or ""
        if cfg.kind == "gate" and cfg.invert then
            chTag = chTag .. " INV"
        end
        local label = ("#%d  %s%s  %dx%d"):format(i, hazardLabel(cfg.kind), chTag, math.floor(cfg.w + 0.5), math.floor(cfg.h + 0.5))
        UI.text(r.x + 8, r.y + 2, label, active and UI.COLORS.text or UI.COLORS.muted)
        UI.button({ x = r.x + r.w - 24, y = r.y + 1, w = 20, h = r.h - 2 }, "X", { style = "danger" })
    end

    local cfg = setup:getSelectedHazard()
    if cfg then
        local fields = Setup.HAZARD_FIELDS[cfg.kind]
        for i, fd in ipairs(fields) do
            local r = hazardFieldRect(i)
            local active = (i == setup.hazardFieldIndex)
            local minus, plus = hazardFieldButtonRects(i)
            local value = cfg[fd.key]
            if value == nil then
                value = fd.values and fd.values[1] or fd.min
            end
            local valueStr
            if fd.valueLabels then
                valueStr = fd.valueLabels[value] or tostring(value)
            elseif fd.values then
                valueStr = (value == "") and "None" or tostring(value)
            elseif type(value) == "number" then
                valueStr = formatFieldValue(fd, value)
            else
                valueStr = tostring(value)
            end
            UI.fieldRow(r, fd.label, valueStr, active, minus, plus)
        end
    else
        UI.empty(p.x + 12, p.y + 254, p.w - 24, "Select a hazard or device to edit its values.\nUse the buttons above to add one.")
    end
end

local function drawGoalPanel(setup)
    local p = Setup.GOAL_PANEL
    local obj = setup.objective
    local accent = { 0.35, 0.95, 0.55, 1.0 }
    UI.panel(p, accent)
    UI.header(p, "BONE OBJECTIVE", obj.enabled and "Enabled" or "Disabled", accent)

    UI.button(Setup.GOAL_BTN_TOGGLE, obj.enabled and "E · Enabled" or "E · Disabled", {
        active = obj.enabled,
        activeFill = { 0.12, 0.34, 0.24, 0.96 },
        activeBorder = accent,
        style = obj.enabled and "ghost" or "danger",
    })
    local n = math.max(1, #setup.enemySpawns)
    local carrierIdx = math.min(obj.carrierIndex or 1, n)
    local carrierLabel = (#setup.enemySpawns > 0) and ("Carrier #" .. carrierIdx) or "Carrier · none"
    UI.button(Setup.GOAL_BTN_CARRIER, carrierLabel, { style = "ghost" })

    local y = p.y + 166
    UI.text(p.x + 14, y, "Doghouse tile", UI.COLORS.muted)
    UI.text(p.x + 150, y, ("%d, %d"):format(obj.doghouse.tx, obj.doghouse.ty), UI.COLORS.text)
    y = y + 24
    UI.text(p.x + 14, y, "Bone starts", UI.COLORS.muted)
    local holderDetail = obj.startWithPlayer and "with the player"
        or ((#setup.enemySpawns > 0)
            and ("#%d · %s"):format(carrierIdx, Archetypes.get(setup.enemySpawns[carrierIdx].archetype).name)
            or "add an enemy first")
    UI.text(p.x + 150, y, holderDetail, UI.COLORS.text)
    y = y + 34
    UI.text(p.x + 14, y, "LMB / drag", UI.COLORS.key)
    UI.text(p.x + 120, y, "Move the doghouse zone", UI.COLORS.muted)
    y = y + 20
    UI.text(p.x + 14, y, "RMB", UI.COLORS.key)
    UI.text(p.x + 120, y, "Reset doghouse to player spawn", UI.COLORS.muted)
    y = y + 20
    UI.text(p.x + 14, y, "[ / ]", UI.COLORS.key)
    UI.text(p.x + 120, y, "Cycle bone carrier enemy", UI.COLORS.muted)
    y = y + 20
    UI.text(p.x + 14, y, "B", UI.COLORS.key)
    UI.text(p.x + 120, y, "Toggle player starts with bone", UI.COLORS.muted)
    y = y + 20
    UI.text(p.x + 14, y, "E", UI.COLORS.key)
    UI.text(p.x + 120, y, "Toggle objective on / off", UI.COLORS.muted)
    y = y + 28
    UI.text(p.x + 14, y, "Carrier flees with the bone. Hit it to drop,", UI.COLORS.dim)
    UI.text(p.x + 14, y + 16, "grab the bone, and return it to the doghouse.", UI.COLORS.dim)
end

local function drawChasePanel(setup)
    local p = Setup.CHASE_PANEL
    local cfg = setup.chaseConfig
    local accent = { 1.0, 0.42, 0.36, 1.0 }
    UI.panel(p, accent)
    UI.header(p, "CHASE DEMON", cfg and "Chases the player from the left" or "None in this level", accent)
    UI.button(Setup.CHASE_BTN_TOGGLE, cfg and "E · Remove demon" or "E · + Demon", { style = cfg and "danger" or "primary" })
    if not cfg then
        UI.empty(p.x + 12, p.y + 96, p.w - 24, "Add a demon to turn this into a chase level.\n\nPut the player on the left, the doghouse on the right, and let the player start with the bone (Goal tool, B).")
        return
    end
    UI.button(Setup.CHASE_BTN_ADD_SECTION, "+ Speed section", { style = "primary" })

    local selected = setup:getSelectedSection() and setup.chaseSelected
    UI.section(p.x + 14, p.y + 212, p.w - 28, ("SPEED SECTIONS · %d"):format(#cfg.sections))
    local first, last = listPage(selected, #cfg.sections, Setup.CHASE_LIST_ROWS)
    for i = first, last do
        local r = chaseListRect(i - first + 1)
        local active = (i == selected)
        UI.setColor(active and UI.COLORS.rowActive or UI.COLORS.row)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        UI.setColor(active and accent or UI.COLORS.dim, 0.7)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
        local s = cfg.sections[i]
        UI.text(r.x + 8, r.y + 2, ("#%d  from column %d  %d px/s"):format(i, s.tx, s.speed), active and UI.COLORS.text or UI.COLORS.muted)
        if #cfg.sections > 1 then
            UI.button({ x = r.x + r.w - 24, y = r.y + 1, w = 20, h = r.h - 2 }, "X", { style = "danger" })
        end
    end

    for i = 1, #Setup.CHASE_FIELDS + #Setup.CHASE_SECTION_FIELDS do
        local fd, target = setup:chaseField(i)
        if fd then
            local minus, plus = chaseFieldButtonRects(i)
            UI.fieldRow(chaseFieldRect(i), fd.label, formatFieldValue(fd, target[fd.key]), i == setup.chaseFieldIndex, minus, plus)
        end
    end
    if not selected then
        UI.text(p.x + 14, p.y + 366, "Select a section to edit its column and speed.", UI.COLORS.dim)
    end

    local obj = setup.objective
    local ready = obj.enabled and obj.startWithPlayer
    UI.text(p.x + 14, p.y + 424, "Drag the lines on the map to move them.", UI.COLORS.dim)
    UI.text(p.x + 14, p.y + 444, ready and "The player starts with the bone."
        or "The player does not start with the bone (Goal tool, B).", ready and UI.COLORS.dim or UI.COLORS.key)
end

function Setup:drawUI(tilemap, showFullDebug, platforms)
    love.graphics.setFont(UI.font(12))

    -- Tool bar: editing tools on the left, map-growth controls after a divider
    local tools = {
        { id = "actors", rect = Setup.BTN_ACTORS, label = "[A] Actors" },
        { id = "tiles", rect = Setup.BTN_TILES, label = "[T] Tiles" },
        { id = "platforms", rect = Setup.BTN_PLATFORMS, label = "[P] Platforms" },
        { id = "hazards", rect = Setup.BTN_HAZARDS, label = "[H] Hazards" },
        { id = "decor", rect = Setup.BTN_DECOR, label = "[G] Decor" },
        { id = "goal", rect = Setup.BTN_GOAL, label = "[O] Goal" },
        { id = "chase", rect = Setup.BTN_CHASE, label = "[C] Chase" },
        { id = "boss", rect = Setup.BTN_BOSS, label = "[K] Boss" },
    }
    for _, tool in ipairs(tools) do
        UI.button(tool.rect, tool.label, {
            active = (self.tool == tool.id),
            activeFill = { 0.18, 0.36, 0.52, 0.96 },
            activeBorder = UI.COLORS.accent,
        })
    end
    UI.vline(548, 34, 22, UI.COLORS.dim)
    UI.button(Setup.BTN_ADD_COLS, "+ Cols", { style = "ghost" })
    UI.button(Setup.BTN_ADD_ROWS, "+ Rows", { style = "ghost" })

    -- Top setup status bar
    love.graphics.setColor(0.05, 0.06, 0.09, 0.92)
    love.graphics.rectangle("fill", 8, 4, 868, 24, 4, 4)
    UI.setColor(UI.COLORS.accent, 0.9)
    love.graphics.rectangle("fill", 8, 8, 3, 16, 1, 1)

    local targetLabel
    if self.tool == "tiles" then
        local tid = self:currentTileId()
        local tdef = Tilemap.TILES[tid]
        targetLabel = ("Tile [%s] %s"):format(Tilemap.TILE_TO_CHAR[tid] or "?", tdef and tdef.name or "?")
    elseif self.tool == "platforms" then
        local cfg = self:getSelectedPlatform()
        if cfg then
            targetLabel = ("Platform #%d %s"):format(self.platformSelected, cfg.kind)
        else
            targetLabel = ("Platforms (%d)"):format(#self.platformConfigs)
        end
    elseif self.tool == "decor" then
        local d = self:getSelectedDecor()
        if d then
            targetLabel = ("Decor #%d %s [%s]"):format(
                self.decorSelected,
                Decor.KIND_LABELS[d.kind],
                Decor.LAYER_LABELS[d.layer]
            )
        else
            targetLabel = ("Decorations (%d)"):format(#self.decorConfigs)
        end
    elseif self.tool == "hazards" then
        local cfg = self:getSelectedHazard()
        if cfg then
            targetLabel = ("Hazard #%d %s"):format(self.hazardSelected, hazardLabel(cfg.kind))
        else
            targetLabel = ("Hazards (%d)"):format(#self.hazardConfigs)
        end
    elseif self.tool == "goal" then
        local obj = self.objective
        local carrierIdx = math.min(obj.carrierIndex or 1, math.max(1, #self.enemySpawns))
        targetLabel = ("Objective %s · %s · doghouse %d,%d"):format(
            obj.enabled and "ON" or "OFF",
            obj.startWithPlayer and "player holds bone" or ("carrier #" .. carrierIdx),
            obj.doghouse.tx,
            obj.doghouse.ty
        )
    elseif self.tool == "chase" then
        targetLabel = self.chaseConfig and ("Chase demon · %d sections"):format(#self.chaseConfig.sections) or "No chase demon"
    elseif self.tool == "boss" then
        local sp = self:getBoss()
        targetLabel = sp and Setup.bossName(sp) or "No boss"
    elseif self.selected == "player" then
        targetLabel = "Player · " .. Archetypes.get(self.playerSpawn.archetype).name
    elseif type(self.selected) == "number" and self.enemySpawns[self.selected] then
        local d = Archetypes.get(self.enemySpawns[self.selected].archetype)
        targetLabel = ("Enemy #%d · %s"):format(self.selected, d.name)
    else
        local d = Archetypes.get(self.brushIndex)
        targetLabel = ("Brush · %s"):format(d.name)
    end

    local toolNames = {
        actors = "Actors",
        tiles = "Tiles",
        platforms = "Platforms",
        hazards = "Hazards",
        decor = "Decor",
        goal = "Goal",
        chase = "Chase",
        boss = "Boss",
    }
    local font = love.graphics.getFont()
    local bx = UI.badge(18, 8, "SETUP", UI.COLORS.accent)
    local enemyText = ("%d enemies"):format(#self.enemySpawns)
    UI.text(bx + 10, 9, enemyText, UI.COLORS.muted)
    local sepX = bx + 10 + font:getWidth(enemyText) + 12
    UI.vline(sepX, 9, 14, UI.COLORS.dim)
    local toolText = toolNames[self.tool] or self.tool
    UI.text(sepX + 10, 9, toolText, UI.COLORS.accent)
    local targetX = sepX + 10 + font:getWidth(toolText) + 14
    UI.text(targetX, 9, targetLabel, UI.COLORS.text)

    local navText = "Nav " .. (showFullDebug and "ON" or "OFF")
    local navColor = showFullDebug and UI.COLORS.good or UI.COLORS.dim
    local menuText = "[M] Menu"
    local rightEdge = 8 + 868 - 12
    UI.text(rightEdge - font:getWidth(menuText), 9, menuText, UI.COLORS.key)
    UI.text(rightEdge - font:getWidth(menuText) - 16 - font:getWidth(navText), 9, navText, navColor)

    UI.button(Setup.BTN_CLEAR, "[X] Clear", { style = "danger" })
    UI.button(Setup.BTN_DEFAULT, "[D] Default", { style = "ghost" })
    UI.button(Setup.BTN_SAVE, "[S] Save", { style = "ghost" })
    UI.button(Setup.BTN_START, "[Enter] START", { style = "primary" })

    -- Tool-specific inspector panel
    if self.tool == "actors" then
        local sel = self:getSelectedSpawn()
        local rect = self:getStatPanelRect()
        local accent = { 0.44, 0.78, 1.0, 1.0 }
        UI.panel(rect, accent)
        if sel then
            local subtitle
            if self.selected == "player" then
                subtitle = "Player · " .. Archetypes.get(self.playerSpawn.archetype).name
            else
                local def = Archetypes.get(sel.archetype)
                subtitle = ("Enemy #%d · %s"):format(self.selected, def.name)
            end
            UI.header(rect, "ACTOR INSPECTOR", subtitle, accent)

            UI.section(rect.x + 14, rect.y + 58, rect.w - 28, "COMBAT STATS")
            local fields = self:getFields()
            local patrolLabelDrawn = false
            for i, sd in ipairs(fields) do
                if sd.store == "patrol" and not patrolLabelDrawn then
                    UI.section(rect.x + 14, rect.y + 198, rect.w - 28, "PATROL AREA")
                    patrolLabelDrawn = true
                end
                local r = statRowRect(i)
                local active = (i == self.statIndex)
                local minus, plus = statButtonRects(i)
                local value = fieldValue(sel, sd)
                UI.fieldRow(r, sd.label, formatFieldValue(sd, value), active, minus, plus)
            end
            if self.selected == "player" then
                UI.text(rect.x + 14, rect.y + 184, "Combat stats for the player.", UI.COLORS.dim)
            else
                UI.text(rect.x + 14, rect.y + 382, "Drag the green corners on the map to resize.", UI.COLORS.dim)
            end
        else
            UI.header(rect, "ACTOR INSPECTOR", "No selection", accent)
            UI.empty(rect.x + 24, rect.y + 70, rect.w - 48, "Click the player or an enemy on the map to edit its stats and patrol area.\n\nClick an empty tile to place the selected archetype.")
        end
    elseif self.tool == "tiles" then
        drawTilePalette(self)
    elseif self.tool == "platforms" then
        drawPlatformPanel(self, platforms)
    elseif self.tool == "hazards" then
        drawHazardPanel(self)
    elseif self.tool == "decor" then
        drawDecorPanel(self)
    elseif self.tool == "goal" then
        drawGoalPanel(self)
    elseif self.tool == "chase" then
        drawChasePanel(self)
    elseif self.tool == "boss" then
        self:drawBossPanel()
    end

    -- Contextual control hints strip (above the bottom archetype bar)
    local helpY = Setup.HELP_Y
    love.graphics.setColor(0.05, 0.06, 0.09, 0.90)
    love.graphics.rectangle("fill", 8, helpY, 1264, 18, 3, 3)
    local helpHints
    if self.tool == "actors" then
        helpHints = {
            { "LMB", "Select / drag spawn" },
            { "RMB", "Remove" },
            { "[ ]", "Field" },
            { "-/=", "Adjust" },
        }
    elseif self.tool == "tiles" then
        helpHints = {
            { "LMB", "Paint" },
            { "RMB", "Erase" },
            { "[ ]", "Cycle tile" },
        }
    elseif self.tool == "platforms" then
        helpHints = {
            { "LMB", "Drag / select" },
            { "[ ]", "Platform" },
            { "-/=", "Field" },
            { "Del", "Remove" },
        }
    elseif self.tool == "hazards" then
        helpHints = {
            { "LMB", "Drag / aim" },
            { "RMB", "Remove" },
            { "[ ]", "Hazard" },
            { "-/=", "Field" },
        }
    elseif self.tool == "goal" then
        helpHints = {
            { "LMB", "Move doghouse" },
            { "RMB", "Reset to spawn" },
            { "[ ]", "Carrier" },
            { "E", "On / Off" },
        }
    elseif self.tool == "chase" then
        helpHints = {
            { "LMB", "Drag line" },
            { "RMB", "Remove" },
            { "[ ]", "Section" },
            { "-/=", "Field" },
            { "E", "Add / remove demon" },
        }
    elseif self.tool == "boss" then
        helpHints = {
            { "1-4", "Boss" },
            { "LMB", "Drag" },
            { "RMB", "Remove boss / hole" },
            { "[ ]", "Hole" },
            { "-/=", "Field" },
        }
    else
        helpHints = {
            { "LMB", "Place / drag" },
            { "RMB", "Remove" },
            { "1/2/3", "Layer" },
            { "[ ]", "Select" },
        }
    end
    UI.hints(18, helpY + 1, helpHints, 16)

    local globalHints = {
        { "Enter", "Play" },
        { "S", "Save" },
        { "M", "Menu" },
        { "Arrows", "Pan" },
    }
    local globalW = UI.hintsWidth(globalHints, 16)
    UI.hints(1272 - 14 - globalW, helpY + 1, globalHints, 16)

    -- Save-name prompt / status toast
    if self.savePrompt then
        local bw, bh = 440, 120
        local rect = { x = (1280 - bw) * 0.5, y = (720 - bh) * 0.5, w = bw, h = bh }
        UI.panel(rect, UI.COLORS.accent)
        UI.title(rect, "SAVE LEVEL", UI.COLORS.accent)
        UI.text(rect.x + 18, rect.y + 40, "Level name", UI.COLORS.muted)
        love.graphics.setColor(0.05, 0.07, 0.10, 1.0)
        love.graphics.rectangle("fill", rect.x + 18, rect.y + 58, rect.w - 36, 28, 4, 4)
        love.graphics.setColor(0.35, 0.60, 0.85, 1.0)
        love.graphics.rectangle("line", rect.x + 18, rect.y + 58, rect.w - 36, 28, 4, 4)
        UI.text(rect.x + 28, rect.y + 65, self.saveName .. "_", UI.COLORS.key)
        UI.hints(rect.x + 18, rect.y + 96, { { "Enter", "Save" }, { "Esc", "Cancel" } }, 20)
    elseif self.saveFlash > 0 and self.saveMessage then
        local ok = not self.saveMessage:find("failed")
        local accent = ok and UI.COLORS.good or UI.COLORS.danger
        local font = love.graphics.getFont()
        local tw = math.max(260, font:getWidth(self.saveMessage) + 48)
        local rect = { x = (1280 - tw) * 0.5, y = 40, w = tw, h = 30 }
        UI.panel(rect, accent)
        UI.text(rect.x + 24, rect.y + 8, self.saveMessage, accent)
    end

    -- Bottom archetype bar (brush / selected enemy archetype)
    if self.tool == "actors" then
        local activeIdx = self:getActiveArchetypeIndex()
        local slotW = 1280 / #Archetypes.LIST
        local mx, my = love.mouse.getPosition()
        local amber = { 1.0, 0.78, 0.40, 1.0 }
        local font = love.graphics.getFont()
        for i, def in ipairs(Archetypes.LIST) do
            local x = (i - 1) * slotW
            local selected = (i == activeIdx)
            local hovered = my >= 704 and mx >= x and mx < x + slotW
            if selected then
                UI.setColor({ 0.30, 0.22, 0.12, 1.0 })
            elseif hovered then
                UI.setColor({ 0.15, 0.18, 0.24, 1.0 })
            else
                UI.setColor({ 0.10, 0.12, 0.16, 1.0 })
            end
            love.graphics.rectangle("fill", x + 1, 705, slotW - 2, 14, 2, 2)
            if selected then
                UI.setColor(amber)
                love.graphics.rectangle("fill", x + 4, 705, slotW - 8, 2, 1, 1)
            end
            UI.setColor(selected and amber or UI.COLORS.dim, selected and 1.0 or 0.4)
            love.graphics.rectangle("line", x + 1, 705, slotW - 2, 14, 2, 2)
            local keyText = "[" .. def.key .. "]"
            love.graphics.setColor(selected and { 1.0, 0.84, 0.50, 1.0 } or UI.COLORS.dim)
            love.graphics.print(keyText, x + 6, 705)
            local kw = font:getWidth(keyText)
            love.graphics.setColor(selected and UI.COLORS.text or UI.COLORS.muted)
            love.graphics.print(def.name, x + 6 + kw + 4, 705)
        end
    end
end

function Setup:draw(tilemap, showFullDebug, platforms)
    self:drawWorld(tilemap, showFullDebug, platforms)
    self:drawUI(tilemap, showFullDebug, platforms)
end

require("src.boss_editor")(Setup)

return Setup
