-- Editor tool for boss levels: adds the one boss a level can have, edits its
-- arena on the map, and checks (or builds) the parts its fight depends on.
-- Mixed into Setup by src/setup.lua.
local Archetypes = require("src.archetypes")
local Boss = require("src.boss")
local Tilemap = require("src.tilemap")
local UI = require("src.ui")

local TS = Tilemap.TILE_SIZE
local ACCENT = { 0.95, 0.45, 0.85, 1.0 }

-- What each fight needs. `trigger` drops the lair net; dx/dy place it from the
-- lair's centre and the floor. Values follow the built-in boss levels.
local KINDS = {
    charger  = { archetype = "walk_melee", damage = 30, trigger = { kind = "lever", dx = -238, dy = 18, pulse = 4 } },
    leaper   = { archetype = "walk_melee", damage = 28, trigger = { kind = "attack_switch", dx = -160, dy = 124, pulse = 4 } },
    burrower = { archetype = "walk_melee", damage = 28, trigger = { kind = "echo_sensor", dx = -176, dy = 74, pulse = 4 } },
    swooper  = { archetype = "fly_melee",  damage = 28, trigger = { kind = "plate", dx = -208, dy = 6, pulse = 3 }, netH = 160, air = 8 },
}
local ORDER = { "charger", "leaper", "burrower", "swooper" }
local TRIGGER_NAMES = { lever = "Lever", attack_switch = "Bell to shoot", echo_sensor = "Echo bell", plate = "Plate" }
-- Burrower lids: a different trigger each round.
local LIDS = { { kind = "lever", dy = 18 }, { kind = "echo_sensor", dy = 74 }, { kind = "attack_switch", dy = 184 } }
local CHANNELS = { "A", "B", "C", "D" }
local MIN_AREA = 4 -- columns

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

local function inside(x, y, r)
    return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function centre(tx)
    return (tx - 0.5) * TS
end

local function inArea(x, a)
    return x > (a.tx1 - 1) * TS and x < a.tx2 * TS
end

return function(Setup)
    local P = { x = 876, y = 64, w = 392, h = 540 }
    Setup.BOSS_PANEL = P
    Setup.BOSS_BTN_KIND = {}
    for i, id in ipairs(ORDER) do
        Setup.BOSS_BTN_KIND[id] = { x = P.x + 10 + (i - 1) * 94, y = P.y + 54, w = 90, h = 24 }
    end
    Setup.BOSS_BTN_REMOVE = { x = P.x + 10, y = P.y + 84, w = 184, h = 24 }
    Setup.BOSS_BTN_FIX = { x = P.x + 198, y = P.y + 84, w = 184, h = 24 }
    Setup.BOSS_BTN_ADD_HOLE = { x = P.x + 10, y = P.y + 472, w = 184, h = 24 }

    local function fieldRect(i)
        return { x = P.x + 10, y = P.y + 250 + (i - 1) * 24, w = P.w - 20, h = 22 }
    end
    local function fieldButtons(i)
        local r = fieldRect(i)
        return { x = r.x + r.w - 104, y = r.y, w = 22, h = r.h }, { x = r.x + r.w - 44, y = r.y, w = 22, h = r.h }
    end
    Setup.bossFieldButtons = fieldButtons -- used by tests

    -- The boss spawn and its index, or nil.
    function Setup:getBoss()
        for i, sp in ipairs(self.enemySpawns) do
            if sp.boss then
                return sp, i
            end
        end
    end

    local function solidAt(self, tx, ty)
        local row = self.tileLayout[ty]
        return row == nil or row:sub(tx, tx) == "#"
    end

    -- Lowest open row in a column that has ground under it.
    function Setup:floorRow(tx)
        local _, rows = Tilemap.dimensions(self.tileLayout)
        for ty = rows - 1, 2, -1 do
            if not solidAt(self, tx, ty) then
                return ty
            end
        end
        return rows - 1
    end

    local function floorY(self, tx)
        return self:floorRow(tx) * TS
    end

    -- Column nearest tx where something boss-sized fits on the floor.
    local function roomyColumn(self, tx, a)
        for d = 0, a.tx2 - a.tx1 do
            for _, c in ipairs({ tx + d, tx - d }) do
                if c > a.tx1 and c < a.tx2 then
                    local ty, clear = self:floorRow(c), true
                    for x = c - 1, c + 1 do
                        for y = ty - 1, ty do
                            clear = clear and not solidAt(self, x, y)
                        end
                    end
                    if clear then return c end
                end
            end
        end
        return tx
    end

    -- Three areas with room for stumps between them, right of a safe home zone.
    local function defaultArena(self)
        local cols = Tilemap.dimensions(self.tileLayout)
        local first, last = clamp(math.floor(cols * 0.15), 4, 15), cols - 1
        local w = math.max(MIN_AREA, math.floor((last - first + 1 - 4) / 3))
        local areas = {}
        for i = 1, 3 do
            local tx1 = first + (i - 1) * (w + 2)
            areas[i] = { tx1 = tx1, tx2 = (i == 3) and last or tx1 + w - 1 }
        end
        return areas, last - 3
    end

    -- Adds a boss, or turns the current one into another kind in the same arena.
    function Setup:setBoss(id)
        local kind = KINDS[id]
        local sp, index = self:getBoss()
        if not sp then
            sp = self.bossRemoved
            if not sp then
                local areas, lair = defaultArena(self)
                sp = { boss = { id = id, areas = areas, lair = lair }, guard = true, anchored = false, ignoresBone = false }
                sp.tx = roomyColumn(self, math.floor((areas[1].tx1 + areas[1].tx2) / 2), areas[1])
            end
            index = #self.enemySpawns + 1
            self.enemySpawns[index] = sp
        elseif sp.boss.id == id then
            return
        end
        sp.boss.id = id
        sp.archetype = kind.archetype
        sp.stats = { maxHp = 900, moveSpeed = 110, damage = kind.damage, cooldown = 0.8 }
        sp.ty = math.max(2, self:floorRow(sp.tx) - (kind.air or 0))
        self.objective.enabled = true
        self.objective.startWithPlayer = false
        self.objective.carrierIndex = index
        self.bossRemoved = nil
        self.bossPart = nil
        self.bossFieldIndex = 1
    end

    -- Takes the boss out but leaves arena devices alone. Adding one again brings
    -- its arena back.
    function Setup:removeBoss()
        local sp, index = self:getBoss()
        if not sp then return end
        table.remove(self.enemySpawns, index)
        self.bossRemoved = sp
        local obj = self.objective
        if obj.carrierIndex == index then
            obj.carrierIndex = 1
        elseif obj.carrierIndex > index then
            obj.carrierIndex = obj.carrierIndex - 1
        end
        self.selected, self.bossPart, self.bossDrag = nil, nil, nil
    end

    -----------------------------------------------------------------------
    -- Arena checks. Each returns true when the part is there; `build` adds it.

    local function lairNet(self, boss)
        for _, h in ipairs(self.hazardConfigs) do
            if h.kind == "net" and h.channel and h.channel ~= "" and math.abs(h.x - centre(boss.lair)) < h.w * 0.5 then
                return h
            end
        end
    end

    local function findDevice(self, kinds, channel, area)
        for _, h in ipairs(self.hazardConfigs) do
            if kinds[h.kind] and (not channel or h.channel == channel) and (not area or inArea(h.x, area)) then
                return h
            end
        end
    end

    local function freeChannel(self, order)
        local used = {}
        for _, h in ipairs(self.hazardConfigs) do
            used[h.channel or ""] = true
        end
        for _, c in ipairs(order) do
            if not used[c] then return c end
        end
        return order[1]
    end

    local function addDevice(self, cfg)
        self.hazardConfigs[#self.hazardConfigs + 1] = cfg
        self:markLevelDirty()
    end

    -- Column a share of the way through an area, keeping clear of the lair.
    local function areaColumn(boss, i, share)
        local a = boss.areas[i]
        local tx2 = a.tx2
        if i == #boss.areas and boss.lair > a.tx1 + 14 then
            tx2 = math.min(tx2, boss.lair - 8)
        end
        return math.floor(a.tx1 + (tx2 - a.tx1) * share + 0.5)
    end

    local ANY_TRIGGER = { lever = true, attack_switch = true, echo_sensor = true, plate = true }

    -- Stump columns on both sides of an area; the map's own edge counts as a wall.
    local function stumpColumns(self, a)
        local cols = Tilemap.dimensions(self.tileLayout)
        local out = {}
        if a.tx1 > 2 then out[#out + 1] = { edge = a.tx1 - 1, other = a.tx1 - 2, floor = a.tx1 } end
        if a.tx2 < cols - 1 then out[#out + 1] = { edge = a.tx2 + 1, other = a.tx2 + 2, floor = a.tx2 } end
        return out
    end

    local CHECKS = {
        bone = {
            label = function() return "The boss holds the bone" end,
            ok = function(self, _, index)
                local obj = self.objective
                return obj.enabled and not obj.startWithPlayer and obj.carrierIndex == index
            end,
            build = function(self, _, index)
                self.objective.enabled, self.objective.startWithPlayer, self.objective.carrierIndex = true, false, index
            end,
        },
        walls = {
            label = function() return "Walls or stumps at both ends of each round" end,
            ok = function(self, boss)
                for _, a in ipairs(boss.areas) do
                    for _, s in ipairs(stumpColumns(self, a)) do
                        if not solidAt(self, s.edge, self:floorRow(s.floor)) then return false end
                    end
                end
                return true
            end,
            build = function(self, boss)
                local cols = Tilemap.dimensions(self.tileLayout)
                local function free(tx, ty)
                    if tx < 2 or tx > cols - 1 or self:findSpawnAtTile(tx, ty) then return false end
                    for _, a in ipairs(boss.areas) do -- never inside another round's ground
                        if tx >= a.tx1 and tx <= a.tx2 then return false end
                    end
                    return true
                end
                for _, a in ipairs(boss.areas) do
                    for _, s in ipairs(stumpColumns(self, a)) do
                        local ty = self:floorRow(s.floor)
                        if not solidAt(self, s.edge, ty) then
                            for _, tx in ipairs({ s.edge, s.other }) do
                                for y = ty - 1, ty do
                                    if free(tx, y) then self:setTile(tx, y, 1) end
                                end
                            end
                        end
                    end
                end
            end,
        },
        net = {
            label = function() return "A net over the lair" end,
            ok = function(self, boss) return lairNet(self, boss) ~= nil end,
            build = function(self, boss)
                local h = KINDS[boss.id].netH or 96
                addDevice(self, { kind = "net", x = centre(boss.lair), y = floorY(self, boss.lair) - h * 0.5,
                    w = 224, h = h, channel = freeChannel(self, { "D", "C", "B", "A" }) })
            end,
        },
        trigger = {
            label = function(boss) return TRIGGER_NAMES[KINDS[boss.id].trigger.kind] .. " that drops the net" end,
            ok = function(self, boss)
                local net = lairNet(self, boss)
                return net ~= nil and findDevice(self, { [KINDS[boss.id].trigger.kind] = true }, net.channel) ~= nil
            end,
            build = function(self, boss)
                local t, net = KINDS[boss.id].trigger, lairNet(self, boss)
                local a = boss.areas[#boss.areas]
                local x = math.max(centre(boss.lair) + t.dx, centre(a.tx1 + 1))
                addDevice(self, { kind = t.kind, x = x, y = floorY(self, math.floor(x / TS) + 1) - t.dy,
                    channel = net.channel, pulse = t.pulse,
                    w = t.kind == "plate" and 64 or 28, h = t.kind == "plate" and 12 or (t.kind == "lever" and 36 or 28) })
            end,
        },
        springs = {
            label = function() return "Springs in every round" end,
            ok = function(self, boss)
                for _, a in ipairs(boss.areas) do
                    if not findDevice(self, { bounce = true }, nil, a) then return false end
                end
                return true
            end,
            build = function(self, boss)
                for i, a in ipairs(boss.areas) do
                    if not findDevice(self, { bounce = true }, nil, a) then
                        -- Round 2's springs stay off until its bell is shot.
                        local channel = (i == 2) and freeChannel(self, CHANNELS) or ""
                        for _, share in ipairs(a.tx2 - a.tx1 >= 14 and { 1 / 3, 2 / 3 } or { 0.5 }) do
                            local tx = areaColumn(boss, i, share)
                            addDevice(self, { kind = "bounce", x = centre(tx), y = floorY(self, tx) - 8, w = 96, h = 16,
                                angle = 270, strength = 760, channel = channel })
                        end
                        if channel ~= "" then
                            local tx = areaColumn(boss, i, 0.5)
                            addDevice(self, { kind = "attack_switch", x = centre(tx), y = floorY(self, tx) - 144,
                                w = 28, h = 28, channel = channel, pulse = 1.6 })
                        end
                    end
                end
            end,
        },
        holes = {
            label = function() return "Holes in every round, each with a lid trigger" end,
            ok = function(self, boss)
                for _, a in ipairs(boss.areas) do
                    local any = false
                    for _, h in ipairs(boss.holes or {}) do
                        if inArea(centre(h.tx), a) then
                            any = true
                            if not findDevice(self, ANY_TRIGGER, h.channel, a) then return false end
                        end
                    end
                    if not any then return false end
                end
                return true
            end,
            build = function(self, boss)
                boss.holes = boss.holes or {}
                local net = lairNet(self, boss)
                -- Channels nothing else reacts to come first, or a lid would open a gate.
                local lids, busy = {}, {}
                for _, c in ipairs(CHANNELS) do
                    if not net or c ~= net.channel then
                        local taken = findDevice(self, { gate = true, net = true, bounce = true, spike = true }, c)
                        local list = taken and busy or lids
                        list[#list + 1] = c
                    end
                end
                for _, c in ipairs(busy) do lids[#lids + 1] = c end
                for i, a in ipairs(boss.areas) do
                    local own = {}
                    for _, h in ipairs(boss.holes) do
                        if inArea(centre(h.tx), a) then own[#own + 1] = h end
                    end
                    if #own == 0 then
                        for n, share in ipairs({ 0.25, 0.8 }) do
                            own[n] = { tx = areaColumn(boss, i, share), channel = lids[n] }
                            boss.holes[#boss.holes + 1] = own[n]
                        end
                    end
                    for _, h in ipairs(own) do
                        if not findDevice(self, ANY_TRIGGER, h.channel, a) then
                            local lid = LIDS[math.min(i, #LIDS)]
                            local x = centre(h.tx)
                            if lid.kind == "lever" then -- beside the hole, on the inner side
                                x = x + ((h.tx < (a.tx1 + a.tx2) / 2) and 72 or -72)
                            end
                            addDevice(self, { kind = lid.kind, x = x, y = floorY(self, h.tx) - lid.dy,
                                w = 28, h = lid.kind == "lever" and 36 or 28, channel = h.channel, pulse = 1.1 })
                        end
                    end
                end
            end,
        },
        hedgehogs = {
            label = function() return "A sturdy hedgehog in every round" end,
            ok = function(self, boss)
                for _, a in ipairs(boss.areas) do
                    local any = false
                    for _, sp in ipairs(self.enemySpawns) do
                        any = any or (not sp.boss and inArea(centre(sp.tx), a))
                    end
                    if not any then return false end
                end
                return true
            end,
            build = function(self, boss)
                for i, a in ipairs(boss.areas) do
                    local any = false
                    for _, sp in ipairs(self.enemySpawns) do
                        any = any or (not sp.boss and inArea(centre(sp.tx), a))
                    end
                    if not any then
                        local tx = roomyColumn(self, areaColumn(boss, i, 0.4), a)
                        local ty = self:floorRow(tx)
                        self.enemySpawns[#self.enemySpawns + 1] = {
                            archetype = "walk_melee", tx = tx, ty = ty, guard = true, anchored = false, ignoresBone = true,
                            stats = { maxHp = 900, moveSpeed = 110, damage = 2, cooldown = 2.4 },
                            patrol = { tx1 = a.tx1 + 1, ty1 = ty, tx2 = a.tx2 - 1, ty2 = ty, aggro = 520, aggroCooldown = 8 },
                        }
                    end
                end
            end,
        },
        toys = {
            label = function() return "Squeak toys to throw" end,
            ok = function(self) return self.lureConfig ~= nil and self.lureConfig.enabled and self.lureConfig.uses > 0 end,
            build = function(self)
                self.lureConfig = { enabled = true, uses = 3, cooldown = 0.8, lifetime = 4, range = 620, noticeRadius = 620, flightSpeed = 1200 }
            end,
        },
    }
    local CHECKLISTS = {
        charger = { "bone", "walls", "net", "trigger", "toys" },
        leaper = { "bone", "walls", "net", "trigger", "springs", "toys" },
        burrower = { "bone", "walls", "net", "trigger", "holes", "toys" },
        swooper = { "bone", "walls", "net", "trigger", "hedgehogs", "toys" },
    }

    -- { { id, label, ok }, ... } for the current boss.
    function Setup:bossChecks()
        local sp, index = self:getBoss()
        local out = {}
        for i, id in ipairs(sp and CHECKLISTS[sp.boss.id] or {}) do
            local check = CHECKS[id]
            out[i] = { id = id, label = check.label(sp.boss), ok = check.ok(self, sp.boss, index) and true or false }
        end
        return out
    end

    function Setup:buildBossParts()
        local sp, index = self:getBoss()
        for _, id in ipairs(sp and CHECKLISTS[sp.boss.id] or {}) do
            if not CHECKS[id].ok(self, sp.boss, index) then
                CHECKS[id].build(self, sp.boss, index)
            end
        end
    end

    -----------------------------------------------------------------------
    -- Editing. bossPart is what is selected on the map:
    -- { kind = "boss" | "lair" | "edge" (area, side) | "hole" (index) }

    -- Field rows: columns of every round, the lair, then the selected hole.
    function Setup:bossFields()
        local sp = self:getBoss()
        if not sp then return {} end
        local cols = Tilemap.dimensions(self.tileLayout)
        local out = {}
        for i, a in ipairs(sp.boss.areas) do
            out[#out + 1] = { label = ("Round %d from column"):format(i), target = a, key = "tx1", min = 2, max = a.tx2 - MIN_AREA + 1 }
            out[#out + 1] = { label = ("Round %d to column"):format(i), target = a, key = "tx2", min = a.tx1 + MIN_AREA - 1, max = cols - 1 }
        end
        out[#out + 1] = { label = "Lair column", target = sp.boss, key = "lair", min = 2, max = cols - 1 }
        local hole = self:getSelectedHole()
        if hole then
            out[#out + 1] = { label = "Hole column", target = hole, key = "tx", min = 2, max = cols - 1 }
            out[#out + 1] = { label = "Hole lid channel", target = hole, key = "channel" }
        end
        return out
    end

    function Setup:getSelectedHole()
        local sp, part = self:getBoss(), self.bossPart
        return sp and sp.boss.id == "burrower" and part and part.kind == "hole" and (sp.boss.holes or {})[part.index] or nil
    end

    function Setup:adjustBossField(dir)
        local fd = self:bossFields()[self.bossFieldIndex or 1]
        if not fd then return end
        if fd.key == "channel" then
            local at = 1
            for i, c in ipairs(CHANNELS) do
                if c == fd.target.channel then at = i end
            end
            fd.target.channel = CHANNELS[(at - 1 + dir) % #CHANNELS + 1]
        else
            fd.target[fd.key] = clamp(fd.target[fd.key] + dir, fd.min, math.max(fd.min, fd.max))
        end
    end

    function Setup:addBossHole()
        local sp = self:getBoss()
        if not sp or sp.boss.id ~= "burrower" then return end
        sp.boss.holes = sp.boss.holes or {}
        local holes = sp.boss.holes
        holes[#holes + 1] = { tx = math.floor(self:newPiecePos() / TS) + 1, channel = "A" }
        self:selectBossPart({ kind = "hole", index = #holes })
    end

    -- Selecting something on the map also picks its field row.
    function Setup:selectBossPart(part)
        self.bossPart = part
        local sp = self:getBoss()
        if not part or not sp then return end
        local n = #sp.boss.areas * 2
        if part.kind == "edge" then
            self.bossFieldIndex = (part.area - 1) * 2 + (part.side == "tx1" and 1 or 2)
        elseif part.kind == "lair" then
            self.bossFieldIndex = n + 1
        elseif part.kind == "hole" then
            self.bossFieldIndex = n + 2
        end
    end

    function Setup:deleteBossPart()
        local sp, part = self:getBoss(), self.bossPart
        if not sp or not part then return end
        if part.kind == "boss" then
            self:removeBoss()
        elseif self:getSelectedHole() then
            table.remove(sp.boss.holes, part.index)
            self.bossPart = nil
            self.bossFieldIndex = 1
        end
        self.bossDrag = nil
    end

    function Setup:cycleBossHole(dir)
        local sp = self:getBoss()
        local n = sp and sp.boss.id == "burrower" and #(sp.boss.holes or {}) or 0
        if n == 0 then return end
        local cur = self:getSelectedHole() and self.bossPart.index or (dir > 0 and 0 or 1)
        self:selectBossPart({ kind = "hole", index = (cur - 1 + dir) % n + 1 })
    end

    -- Where the boss will stand: its feet on the spawn tile's floor.
    local function bossBox(sp)
        local size = Boss.DEFS[sp.boss.id].size
        return { x = centre(sp.tx) - size * 0.5, y = sp.ty * TS - size, w = size, h = size }
    end

    local function edgeX(a, side)
        return side == "tx1" and (a.tx1 - 1) * TS or a.tx2 * TS
    end

    function Setup:bossHitTest(wx, wy)
        local sp = self:getBoss()
        if not sp then return nil end
        if inside(wx, wy, bossBox(sp)) then
            return { kind = "boss" }
        end
        if sp.boss.id == "burrower" then
            for i, h in ipairs(sp.boss.holes or {}) do
                if math.abs(wx - centre(h.tx)) <= 20 and math.abs(wy - floorY(self, h.tx)) <= 16 then
                    return { kind = "hole", index = i }
                end
            end
        end
        local best, bestD = nil, 8
        for i, a in ipairs(sp.boss.areas) do
            for _, side in ipairs({ "tx1", "tx2" }) do
                local d = math.abs(wx - edgeX(a, side))
                if d < bestD then
                    best, bestD = { kind = "edge", area = i, side = side }, d
                end
            end
        end
        if math.abs(wx - centre(sp.boss.lair)) < bestD then
            best = { kind = "lair" }
        end
        return best
    end

    function Setup:updateBossDrag(wx, wy, tilemap)
        local sp, part = self:getBoss(), self.bossPart
        if not sp or not part then return end
        local cols = Tilemap.dimensions(self.tileLayout)
        local tx = clamp(math.floor(wx / TS) + 1, 2, cols - 1)
        if part.kind == "boss" then
            local ty = math.floor(wy / TS) + 1
            if Setup.canPlaceAt(sp.archetype, tx, ty, tilemap) then
                sp.tx, sp.ty = tx, ty
            end
        elseif part.kind == "lair" then
            sp.boss.lair = tx
        elseif part.kind == "hole" then
            sp.boss.holes[part.index].tx = tx
        else
            local a = sp.boss.areas[part.area]
            local line = math.floor(wx / TS + 0.5) -- nearest tile boundary
            if part.side == "tx1" then
                a.tx1 = clamp(line + 1, 2, a.tx2 - MIN_AREA + 1)
            else
                a.tx2 = clamp(line, a.tx1 + MIN_AREA - 1, cols - 1)
            end
        end
    end

    function Setup:bossMousepressed(x, y, wx, wy, button)
        if button == 1 and inside(x, y, P) then
            for id, r in pairs(Setup.BOSS_BTN_KIND) do
                if inside(x, y, r) then
                    self:setBoss(id)
                    return
                end
            end
            if not self:getBoss() then
                return
            elseif inside(x, y, Setup.BOSS_BTN_REMOVE) then
                self:removeBoss()
            elseif inside(x, y, Setup.BOSS_BTN_FIX) then
                self:buildBossParts()
            elseif inside(x, y, Setup.BOSS_BTN_ADD_HOLE) then
                self:addBossHole()
            else
                for i = 1, #self:bossFields() do
                    if inside(x, y, fieldRect(i)) then
                        self.bossFieldIndex = i
                        local minus, plus = fieldButtons(i)
                        if inside(x, y, minus) then
                            self:adjustBossField(-1)
                        elseif inside(x, y, plus) then
                            self:adjustBossField(1)
                        end
                        return
                    end
                end
            end
        elseif y >= Setup.WORLD_TOP and y < Setup.WORLD_BOTTOM then
            self:selectBossPart(self:bossHitTest(wx, wy))
            if button == 2 then
                self:deleteBossPart()
            else
                self.bossDrag = self.bossPart ~= nil
            end
        end
    end

    function Setup:bossKeypressed(key)
        if key == "[" then
            self:cycleBossHole(-1)
        elseif key == "]" then
            self:cycleBossHole(1)
        elseif key == "-" or key == "_" then
            self:adjustBossField(-1)
        elseif key == "=" or key == "+" then
            self:adjustBossField(1)
        elseif key == "delete" or key == "backspace" then
            self:deleteBossPart()
        elseif key == "escape" then
            self.bossPart, self.bossDrag = nil, nil
        elseif tonumber(key) and ORDER[tonumber(key)] then
            self:setBoss(ORDER[tonumber(key)])
        end
    end

    -----------------------------------------------------------------------
    -- Drawing

    function Setup:drawBossWorld(tilemap)
        local sp = self:getBoss()
        if not sp then return end
        local active = self.tool == "boss"
        local part = active and self.bossPart or {}
        local g = love.graphics
        local r = bossBox(sp)
        g.setColor(ACCENT[1], ACCENT[2], ACCENT[3], active and 0.35 or 0.15)
        g.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)
        g.setColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
        g.setLineWidth(part.kind == "boss" and 3 or 1)
        g.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)
        g.setLineWidth(1)
        if not active then return end

        g.setFont(UI.font(10))
        for i, a in ipairs(sp.boss.areas) do
            local x1, x2 = edgeX(a, "tx1"), edgeX(a, "tx2")
            g.setColor(0.45, 0.75, 1.0, i % 2 == 0 and 0.10 or 0.06)
            g.rectangle("fill", x1, 0, x2 - x1, tilemap.height)
            for _, side in ipairs({ "tx1", "tx2" }) do
                local selected = part.kind == "edge" and part.area == i and part.side == side
                g.setColor(0.45, 0.75, 1.0, selected and 1 or 0.7)
                g.setLineWidth(selected and 3 or 1)
                g.line(edgeX(a, side), 0, edgeX(a, side), tilemap.height)
            end
            g.setLineWidth(1)
            g.setColor(0.7, 0.88, 1.0, 1)
            g.print(("ROUND %d"):format(i), x1 + 6, self.camY + 72)
        end
        local lx = centre(sp.boss.lair)
        g.setColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
        g.setLineWidth(part.kind == "lair" and 3 or 1)
        g.line(lx, 0, lx, tilemap.height)
        g.setLineWidth(1)
        g.print("LAIR", lx + 6, self.camY + 88)
        if sp.boss.id == "burrower" then
            for i, h in ipairs(sp.boss.holes or {}) do
                local x, y = centre(h.tx), floorY(self, h.tx)
                g.setColor(0.10, 0.07, 0.05, 0.9)
                g.ellipse("fill", x, y, 20, 8)
                g.setColor(1.0, 0.85, 0.45, 1)
                g.setLineWidth(part.kind == "hole" and part.index == i and 3 or 1)
                g.ellipse("line", x, y, 20, 8)
                g.setLineWidth(1)
                g.print(h.channel, x - 4, y + 10)
            end
        end
        g.setFont(UI.font(12))
    end

    function Setup:drawBossPanel()
        local sp = self:getBoss()
        UI.panel(P, ACCENT)
        UI.header(P, "BOSS", sp and Boss.DEFS[sp.boss.id].name or "None in this level · one per level", ACCENT)
        for i, id in ipairs(ORDER) do
            UI.button(Setup.BOSS_BTN_KIND[id], ("%d %s"):format(i, Boss.DEFS[id].name:gsub("^The ", "")), {
                active = sp and sp.boss.id == id, activeBorder = ACCENT, style = not sp and "primary" or nil,
            })
        end
        if not sp then
            UI.empty(P.x + 12, P.y + 100, P.w - 24, "Pick a boss to add it to this level.\n\nIt fights three rounds, each in its own stretch of ground, then limps to its lair to be netted. A long, flat level works best: use + Cols for more room.")
            return
        end
        UI.button(Setup.BOSS_BTN_REMOVE, "Remove boss", { style = "danger" })

        local missing = 0
        for i, c in ipairs(self:bossChecks()) do
            if not c.ok then missing = missing + 1 end
            local y = P.y + 118 + (i - 1) * 18
            UI.text(P.x + 14, y, c.ok and "OK" or "MISSING", c.ok and UI.COLORS.good or UI.COLORS.danger)
            UI.text(P.x + 84, y, c.label, c.ok and UI.COLORS.muted or UI.COLORS.text)
        end
        UI.button(Setup.BOSS_BTN_FIX, missing > 0 and ("Build missing parts (%d)"):format(missing) or "Arena complete",
            { style = missing > 0 and "primary" or "ghost" })

        UI.section(P.x + 14, P.y + 232, P.w - 28, "ARENA")
        for i, fd in ipairs(self:bossFields()) do
            local minus, plus = fieldButtons(i)
            UI.fieldRow(fieldRect(i), fd.label, tostring(fd.target[fd.key]), i == (self.bossFieldIndex or 1), minus, plus)
        end
        if sp.boss.id == "burrower" then
            UI.button(Setup.BOSS_BTN_ADD_HOLE, "+ Hole", { style = "primary" })
        end
        UI.text(P.x + 14, P.y + 510, "Drag the boss, round edges, lair or holes on the map.", UI.COLORS.dim)
    end

    function Setup.bossName(sp)
        return sp.boss and Boss.DEFS[sp.boss.id].name
    end
end
