local repoRoot = love.filesystem.getSource() .. "/.."
package.path = repoRoot .. "/?.lua;" .. package.path

local Archetypes = require("src.archetypes")
local Tilemap = require("src.tilemap")
local Collision = require("src.collision")
local NavGraph = require("src.navgraph")
local Platforms = require("src.platforms")
local Hazards = require("src.hazards")
local Actor = require("src.actor")
local AI = require("src.ai")
local Combat = require("src.combat")
local Objective = require("src.objective")
local Bark = require("src.bark")
local Setup = require("src.setup")
local Levels = require("src.levels")
local Sim = require("src.sim")
local Playtest = require("tests.playtest")

local tests = {}
local function test(name, fn)
    tests[#tests + 1] = { name = name, fn = fn }
end

local function expect(cond, msg)
    if not cond then
        error(msg or "assertion failed", 2)
    end
end

local function dist(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function makeWorld(opts)
    opts = opts or {}
    local setup = Setup.new()
    if opts.setupData then
        setup:fromData(opts.setupData)
    end
    if opts.doghouse then
        setup.objective.doghouse.tx = opts.doghouse.tx
        setup.objective.doghouse.ty = opts.doghouse.ty
    end
    local tilemap = Tilemap.new({ layout = setup.tileLayout })
    local platforms = Platforms.new(setup.platformConfigs)
    local hazards = Hazards.new(setup.hazardConfigs)
    hazards:syncSolids(tilemap)
    local navgraph = NavGraph.new(tilemap, platforms)
    local combat = Combat.new()

    local pSpawn = setup.playerSpawn
    local pDef = Archetypes.get(pSpawn.archetype)
    local px, py = Setup.getWorldPos(pDef.id, pSpawn.tx, pSpawn.ty, tilemap)
    local player = Actor.new(pDef, px, py, "player", pSpawn.stats)
    Collision.clampToTilemap(player, tilemap)

    local enemies = {}
    if not opts.noEnemies then
        local limit = opts.enemyLimit or #setup.enemySpawns
        for i = 1, limit do
            local sp = setup.enemySpawns[i]
            if sp then
                local def = Archetypes.get(sp.archetype)
                local ex, ey = Setup.getWorldPos(def.id, sp.tx, sp.ty, tilemap)
                local e = Actor.new(def, ex, ey, "enemy", sp.stats)
                Collision.clampToTilemap(e, tilemap)
                e.ai = AI.new(e, navgraph, nil)
                enemies[#enemies + 1] = e
            end
        end
    end
    local actors = { player }
    for _, e in ipairs(enemies) do
        actors[#actors + 1] = e
    end

    local objective = Objective.new({
        enabled = opts.enabled ~= false,
        carrierIndex = opts.carrierIndex or 1,
        startWithPlayer = opts.startWithPlayer or (setup.objective and setup.objective.startWithPlayer),
        doghouse = opts.doghouse or setup.objective.doghouse,
    })
    objective:bind(player, enemies, tilemap, platforms, navgraph)

    return {
        setup = setup,
        tilemap = tilemap,
        platforms = platforms,
        hazards = hazards,
        navgraph = navgraph,
        combat = combat,
        player = player,
        enemies = enemies,
        actors = actors,
        objective = objective,
    }
end

local function stepWorld(w, dt, seconds, opts)
    opts = opts or {}
    local steps = math.floor((seconds or 0) / dt + 0.5)
    for _ = 1, steps do
        if opts.updatePlayer and w.player.alive then
            w.player:update(dt, { moveX = 0, moveY = 0 }, w.tilemap, w.combat, w.platforms)
        end
        for _, enemy in ipairs(w.enemies) do
            if enemy.alive and enemy.ai then
                local intent = enemy.ai:update(dt, w.player, w.enemies, w.tilemap, w.combat, w.objective)
                enemy:update(dt, intent, w.tilemap, w.combat, w.platforms)
            end
        end
        if opts.hazards then
            opts.hazards:applyContacts(w.actors, w.combat)
        end
        w.combat:update(dt, w.tilemap, w.actors)
        w.objective:update(dt, w.actors, w.tilemap, w.platforms, opts.hazards)
    end
end

local function stepObjective(w, dt, seconds, hazards)
    local steps = math.floor((seconds or 0) / dt + 0.5)
    for _ = 1, steps do
        w.objective:update(dt, w.actors, w.tilemap, w.platforms, hazards)
    end
end

test("setup objective defaults to enabled at player spawn and round-trips", function()
    local setup = Setup.new()
    expect(setup.objective ~= nil, "setup.objective missing")
    expect(setup.objective.enabled == true, "objective should default enabled")
    expect(setup.objective.carrierIndex == 1, "default carrier should be enemy 1")
    expect(setup.objective.doghouse.tx == setup.playerSpawn.tx, "doghouse tx should default to player spawn")
    expect(setup.objective.doghouse.ty == setup.playerSpawn.ty, "doghouse ty should default to player spawn")

    local data = setup:toData()
    expect(type(data.objective) == "table", "toData should serialize objective")
    expect(data.objective.enabled == true, "serialized objective should be enabled")
    expect(data.objective.doghouse.tx == setup.playerSpawn.tx, "serialized doghouse mismatch")

    data.objective.enabled = false
    data.objective.carrierIndex = 2
    local s2 = Setup.new()
    s2:fromData(data)
    expect(s2.objective.enabled == false, "disabled objective should round-trip")
    expect(s2.objective.carrierIndex == 2, "carrierIndex should round-trip")

    local legacy = setup:toData()
    legacy.objective = nil
    legacy.playerSpawn.tx = 14
    legacy.playerSpawn.ty = 18
    local s3 = Setup.new()
    s3:fromData(legacy)
    expect(s3.objective.enabled == true, "legacy saves should default objective enabled")
    expect(s3.objective.doghouse.tx == 14 and s3.objective.doghouse.ty == 18,
        "legacy saves should derive doghouse from player spawn")
end)

test("goal editor helpers move doghouse and cycle carrier", function()
    local setup = Setup.new()
    setup:setTool("goal")
    expect(setup.tool == "goal", "goal tool should activate")
    setup:setDoghouseTile(10, 17)
    expect(setup.objective.doghouse.tx == 10 and setup.objective.doghouse.ty == 17,
        "doghouse tile should move")
    setup:setDoghouseTile(-50, 9999)
    local cols, rows = Tilemap.dimensions(setup.tileLayout)
    expect(setup.objective.doghouse.tx == 1 and setup.objective.doghouse.ty == rows,
        "doghouse tile should clamp to map bounds")
    setup:cycleCarrier(1)
    expect(setup.objective.carrierIndex == 2, "carrier should advance")
    setup:cycleCarrier(-1)
    setup:cycleCarrier(-1)
    expect(setup.objective.carrierIndex == #setup.enemySpawns,
        "carrier should wrap backwards")
    setup:resetDoghouseToPlayer()
    expect(setup.objective.doghouse.tx == setup.playerSpawn.tx
        and setup.objective.doghouse.ty == setup.playerSpawn.ty,
        "doghouse should reset to player spawn")
    setup.objective.enabled = false
    local data = setup:toData()
    expect(data.objective.enabled == false, "toggle should persist")

    setup:setTool("goal")
    setup:keypressed("b")
    expect(setup.objective.startWithPlayer == true, "B should make the player start with the bone")
    local data2 = setup:toData()
    expect(data2.objective.startWithPlayer == true, "player-held start should serialize")
    local s4 = Setup.new()
    s4:fromData(data2)
    expect(s4.objective.startWithPlayer == true, "player-held start should round-trip")
end)

test("start-with-player objective attaches the bone to the player and still delivers", function()
    local w = makeWorld({ enemyLimit = 1, startWithPlayer = true })
    expect(w.objective.state == "carried", "objective should start carried")
    expect(w.objective.holder == w.player, "player should start with the bone")
    expect(w.player.hasBone == true, "player.hasBone should be set")
    expect(w.player.speedMul == Objective.CARRY_SPEED_MUL, "player should be slowed while carrying")
    expect(w.enemies[1].ai.state ~= "KEEP_AWAY", "enemy should not be the carrier")

    w.player.x = w.objective.doghouse.x
    w.player.y = w.objective.doghouse.y
    w.objective:update(1 / 60, w.actors, w.tilemap, w.platforms, nil)
    expect(w.objective.state == "delivered", "bringing the starting bone to the doghouse should win")
end)

test("bind attaches bone to carrier and carrier flees away", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    expect(w.objective.state == "carried", "objective should start carried")
    expect(w.objective.holder == carrier, "carrier should hold bone")
    expect(carrier.hasBone == true, "carrier.hasBone should be true")
    expect(carrier.ai.state == "KEEP_AWAY", "carrier should enter KEEP_AWAY")
    expect(carrier.ai.carrier == true, "carrier flag should be set")

    local startDist = dist(carrier.x, carrier.y, w.player.x, w.player.y)
    stepWorld(w, 1 / 60, 1.5, { updatePlayer = true })

    expect(carrier.ai.state == "KEEP_AWAY", "carrier should remain in KEEP_AWAY")
    expect(carrier.ai.goalNode ~= nil, "carrier should pick a keep-away goal")
    expect(w.objective.state == "carried" and w.objective.holder == carrier,
        "carrier should keep the bone while fleeing")
    expect(w.objective.foresightPath ~= nil and #w.objective.foresightPath >= 1,
        "foresight path should be cached")

    local endDist = dist(carrier.x, carrier.y, w.player.x, w.player.y)
    expect(endDist >= startDist - 24, "carrier should not run toward the player")

    local goalDist = dist(carrier.ai.goalNode.x, carrier.ai.goalNode.y, w.player.x, w.player.y)
    expect(goalDist >= startDist * 0.9, "keep-away goal should not be closer to the player")
end)

test("damage drops the bone; pickup delay then player pickup slows player", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    Combat.applyDamage(carrier, 5, 1, 0, 40)
    expect(carrier.alive, "carrier should survive non-lethal hit")
    expect(w.objective.state == "loose", "damage should knock bone loose")
    expect(w.objective.holder == nil, "holder should be cleared")
    expect(not carrier.hasBone, "carrier.hasBone should be cleared")
    expect(carrier.ai.state ~= "KEEP_AWAY", "carrier should leave KEEP_AWAY without bone")
    expect(carrier.ai.carrier == false, "carrier flag should be cleared")
    expect(w.objective.bone ~= nil, "loose bone body should exist")

    carrier.ai = nil
    carrier.x = 40
    carrier.y = 40

    w.player.x = w.objective.bone.x
    w.player.y = w.objective.bone.y
    stepObjective(w, 1 / 60, 0.2)
    expect(w.objective.state == "loose", "pickup delay should prevent instant pickup")

    for _ = 1, 90 do
        if w.objective.bone then
            w.player.x = w.objective.bone.x
            w.player.y = w.objective.bone.y
        end
        stepObjective(w, 1 / 60, 1 / 60)
        if w.objective.state == "carried" then
            break
        end
    end
    expect(w.objective.state == "carried", "player should pick up loose bone after delay")
    expect(w.objective.holder == w.player, "player should hold the bone")
    expect(w.player.hasBone == true, "player.hasBone should be set")
    expect(w.player.speedMul == Objective.CARRY_SPEED_MUL, "player should be slowed while carrying")
    expect(w.objective:getStatus() == "YOU", "status should report YOU")
end)

test("player drops bone on damage; enemy can steal after regrab delay", function()
    local w = makeWorld({ enemyLimit = 2 })
    local carrier = w.enemies[1]
    local thief = w.enemies[2]

    w.objective:attachHolder(w.player)
    expect(w.player.hasBone and w.player.speedMul == Objective.CARRY_SPEED_MUL, "player should carry bone")
    expect(not carrier.hasBone and carrier.ai.state ~= "KEEP_AWAY", "old carrier should be released")

    Combat.applyDamage(w.player, 1, 1, 0, 10)
    expect(w.objective.state == "loose", "player damage should drop the bone")
    expect(w.player.speedMul == nil, "slow should clear when player drops bone")
    expect(not w.player.hasBone, "player.hasBone should clear on drop")

    carrier.ai = nil
    carrier.x = 40
    carrier.y = 40
    w.player.x = 40
    w.player.y = 40

    thief.x = w.objective.bone.x
    thief.y = w.objective.bone.y
    stepObjective(w, 1 / 60, 0.3)
    expect(w.objective.state == "loose", "enemy should not grab during pickup delay")

    for _ = 1, 90 do
        if w.objective.bone then
            thief.x = w.objective.bone.x
            thief.y = w.objective.bone.y
        end
        stepObjective(w, 1 / 60, 1 / 60)
        if w.objective.state == "carried" then
            break
        end
    end
    expect(w.objective.state == "carried", "enemy should grab loose bone after delay")
    expect(w.objective.holder == thief, "thief should hold the bone")
    expect(thief.ai.state == "KEEP_AWAY" and thief.ai.carrier == true, "new carrier should flee")
    expect(w.objective:getStatus() == "CARRIER", "status should report CARRIER")
end)

test("dropper cannot instantly regrab; carrier does after regrab delay", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    Combat.applyDamage(carrier, 5, 1, 0, 20)
    expect(w.objective.state == "loose", "bone should drop")

    w.player.x = 40
    w.player.y = 40
    for _ = 1, 100 do
        if w.objective.bone then
            carrier.x = w.objective.bone.x
            carrier.y = w.objective.bone.y
        end
        stepObjective(w, 1 / 60, 1 / 60)
        if w.objective.state == "carried" then
            break
        end
    end
    expect(w.objective.holder == carrier, "original carrier should regrab after enemy delay")
    expect(carrier.ai.state == "KEEP_AWAY", "regrabbing carrier should flee again")
end)

test("nearby enemy switches to STEAL and grabs a loose bone", function()
    local w = makeWorld({ enemyLimit = 3 })
    local carrier = w.enemies[1]
    local farEnemy = w.enemies[2]
    local thief = w.enemies[3]

    Combat.applyDamage(carrier, 5, 1, 0, 20)
    expect(w.objective.state == "loose", "bone should drop from carrier")
    carrier.ai = nil
    carrier.x, carrier.y = 40, 40
    w.player.x, w.player.y = 40, 40

    local bone = w.objective.bone
    thief.x = bone.x - 120
    thief.y = bone.y
    Collision.clampToTilemap(thief, w.tilemap)

    local sawThiefSteal = false
    local sawFarSteal = false
    for _ = 1, 240 do
        for _, enemy in ipairs(w.enemies) do
            if enemy.alive and enemy.ai then
                local intent = enemy.ai:update(1 / 60, w.player, w.enemies, w.tilemap, w.combat, w.objective)
                if enemy == thief and enemy.ai.state == "STEAL" then
                    sawThiefSteal = true
                elseif enemy == farEnemy and enemy.ai.state == "STEAL" then
                    sawFarSteal = true
                end
                enemy:update(1 / 60, intent, w.tilemap, w.combat, w.platforms)
            end
        end
        w.combat:update(1 / 60, w.tilemap, w.actors)
        w.objective:update(1 / 60, w.actors, w.tilemap, w.platforms, nil)
        if w.objective.holder == thief then
            break
        end
    end

    expect(sawThiefSteal, "nearby enemy should enter STEAL for a loose bone")
    expect(not sawFarSteal, "distant enemy should ignore a loose bone out of range")
    expect(w.objective.state == "carried" and w.objective.holder == thief,
        "nearby enemy should reach and grab the loose bone")
    expect(thief.ai.state == "KEEP_AWAY", "thief should flee after grabbing the bone")
    expect(w.objective:getStatus() == "CARRIER", "status should return to CARRIER")
end)

test("delivering at doghouse wins; disabled and empty levels stay legacy", function()
    local w = makeWorld({ enemyLimit = 1 })
    w.objective:attachHolder(w.player)
    expect(w.enemies[1].ai.state ~= "KEEP_AWAY", "enemy should stop fleeing when player has bone")
    w.player.x = w.objective.doghouse.x
    w.player.y = w.objective.doghouse.y
    w.objective:update(1 / 60, w.actors, w.tilemap, w.platforms, nil)
    expect(w.objective.state == "delivered", "player at doghouse should deliver")
    expect(w.objective:isWon() == true, "isWon should be true")
    expect(w.player.speedMul == nil, "slow should clear after delivery")
    expect(w.objective:getStatus() == "DELIVERED", "status should report DELIVERED")

    local w2 = makeWorld({ enabled = false })
    expect(w2.objective.state == "disabled", "disabled objective should stay disabled")
    expect(w2.objective:isWon() == false, "disabled objective should not win")

    local w3 = makeWorld({ noEnemies = true })
    expect(w3.objective.state == "disabled", "empty level should fall back to legacy")
end)

test("hazard damage knocks the bone loose", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    local spikes = Hazards.new({
        { kind = "spike", x = carrier.x, y = carrier.y, w = 64, h = 32, damage = 5 },
    })
    spikes:applyContacts(w.actors, w.combat)
    expect(w.objective.state == "loose", "spike contact should drop the bone")
    expect(not carrier.hasBone, "carrier flag should clear after spike hit")
end)

test("loose bone recovers when it falls out of bounds or sits in water", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    carrier.ai = nil
    Combat.applyDamage(carrier, 5, 1, 0, 0)
    expect(w.objective.state == "loose", "bone should be loose")
    carrier.x = 40
    carrier.y = 40
    w.player.x = 40
    w.player.y = 40

    local spawnX, spawnY = w.objective.spawnPos.x, w.objective.spawnPos.y
    w.objective:setLoose(120, w.tilemap.height + 300, 0, 0)
    w.objective:update(1 / 60, w.actors, w.tilemap, w.platforms, nil)
    expect(w.objective.state == "loose", "respawned bone should be loose")
    expect(dist(w.objective.bone.x, w.objective.bone.y, spawnX, spawnY) < 96,
        "out-of-bounds bone should respawn near its spawn point")

    local water = Hazards.new({
        { kind = "water", x = 600, y = 480, w = 120, h = 400 },
    })
    w.objective:setLoose(600, 500, 0, 0)
    expect(water:isPointInWater(600, 500), "helper should detect water")
    stepObjective(w, 1 / 60, 3.0, water)
    expect(dist(w.objective.bone.x, w.objective.bone.y, spawnX, spawnY) < 96,
        "water-submerged bone should respawn near its spawn point")
end)

test("water surface animates on splash and settles over time", function()
    local w = makeWorld({ enemyLimit = 1 })
    local water = Hazards.new({
        { kind = "water", x = 600, y = 480, w = 160, h = 200 },
    })
    local surface = water.list[1]
    local sample = surface.samples[11]
    local before = sample.y
    w.player.x, w.player.y = 600, 470
    water:applyWater(w.actors)
    expect(math.abs(sample.vy) > 0.01 or sample.y ~= before,
        "entering water should disturb the surface")
    local sawMotion = false
    for _ = 1, 20 do
        water:update(1 / 60)
        if math.abs(sample.y - before) > 0.05 then
            sawMotion = true
        end
    end
    expect(sawMotion, "water surface should move when updated")
    for _ = 1, 600 do
        water:update(1 / 60)
    end
    expect(math.abs(sample.y - before) < 0.5,
        "water surface should settle back toward rest")
end)

test("keep-away nav goal rewards distance from the player and avoids the doghouse", function()
    local w = makeWorld()
    local carrier = w.enemies[1]
    local node, path = w.navgraph:findBestKeepAwayNode(carrier, w.player, nil, w.objective.doghouse)
    expect(node ~= nil and path ~= nil and #path >= 1, "keep-away search should return a goal")
    local dSelf = dist(carrier.x, carrier.y, w.player.x, w.player.y)
    local dNode = dist(node.x, node.y, w.player.x, w.player.y)
    expect(dNode >= dSelf * 0.9, "goal should not be closer to the player than the carrier")
    local dDog = dist(node.x, node.y, w.objective.doghouse.x, w.objective.doghouse.y)
    expect(dDog > 80, "goal should stay away from the doghouse")
end)

test("built-in example levels are valid and simulation-safe", function()
    local entries = Levels.builtinEntries()
    expect(type(entries) == "table" and #entries >= 5, "expected several built-in levels")
    local seenIds = {}
    for _, entry in ipairs(entries) do
        expect(type(entry.id) == "string" and not seenIds[entry.id], "built-in ids must be unique")
        seenIds[entry.id] = true
        local raw = entry.data
        expect(Tilemap.validateLayout(raw.tileLayout), entry.id .. ": tile layout must be valid")
        expect(type(raw.playerSpawn) == "table", entry.id .. ": missing player spawn")
        expect(type(raw.objective) == "table" and raw.objective.enabled == true,
            entry.id .. ": objective should be enabled")
        expect(raw.objective.startWithPlayer or (raw.objective.carrierIndex >= 1 and raw.objective.carrierIndex <= #raw.enemySpawns),
            entry.id .. ": carrier index must reference an enemy")

        local setup = Setup.new()
        setup:fromData(raw)
        expect(#setup.tileLayout == #raw.tileLayout, entry.id .. ": layout should not fall back")
        expect(setup.playerSpawn.archetype == raw.playerSpawn.archetype, entry.id .. ": player spawn should load")
        expect(setup.playerSpawn.stats.maxHp >= 200, entry.id .. ": built-in player should have boosted health")
        expect(#setup.enemySpawns == #raw.enemySpawns, entry.id .. ": all enemy spawns should be valid")
        for _, sp in ipairs(setup.enemySpawns) do
            if not sp.guard then
                expect(sp.stats.maxHp <= 90, entry.id .. ": built-in enemies should be tuned squishier")
            else
                expect(sp.stats.maxHp >= 400, entry.id .. ": sturdy guards should have high health")
            end
            expect(sp.stats.cooldown >= 0.6, entry.id .. ": built-in enemies should have slower attack cooldowns")
        end
        expect(#setup.platformConfigs == #(raw.platforms or {}), entry.id .. ": platforms should load")
        expect(#setup.hazardConfigs == #(raw.hazards or {}), entry.id .. ": hazards/devices should load")
        expect(#setup.decorConfigs == #(raw.decor or {}), entry.id .. ": decor should load")

        local tilemap = Tilemap.new({ layout = setup.tileLayout })
        local cols, rows = Tilemap.dimensions(setup.tileLayout)
        local function inBounds(tx, ty)
            return tx >= 1 and tx <= cols and ty >= 1 and ty <= rows
        end
        local dh = setup.objective.doghouse
        expect(inBounds(dh.tx, dh.ty), entry.id .. ": doghouse out of bounds")
        expect(not tilemap:isFullSolidTile(dh.tx, dh.ty), entry.id .. ": doghouse should not be inside solid")

        local function checkSpawn(sp, label)
            local def = Archetypes.get(sp.archetype)
            expect(def ~= nil, entry.id .. ": unknown archetype " .. tostring(sp.archetype))
            expect(inBounds(sp.tx, sp.ty), entry.id .. ": " .. label .. " out of bounds")
            expect(not tilemap:isFullSolidTile(sp.tx, sp.ty), entry.id .. ": " .. label .. " inside solid tile")
            if def.movement ~= "fly" then
                local below = tilemap:getTileDef(sp.tx, sp.ty + 1)
                local here = tilemap:getTileDef(sp.tx, sp.ty)
                expect((below and below.solid) or (here and here.solid),
                    entry.id .. ": " .. label .. " should stand on a surface")
            end
        end
        checkSpawn(setup.playerSpawn, "player spawn")
        for i, sp in ipairs(setup.enemySpawns) do
            checkSpawn(sp, "enemy #" .. i)
        end

        -- Build world and simulate briefly to catch runtime errors on these layouts.
        local w = makeWorld({ setupData = raw })
        for _ = 1, 30 do
            if w.player.alive then
                w.player:update(1 / 60, { moveX = 0, moveY = 0 }, w.tilemap, w.combat, w.platforms)
            end
            for _, enemy in ipairs(w.enemies) do
                if enemy.alive then
                    local intent = enemy.ai:update(1 / 60, w.player, w.enemies,
                        w.tilemap, w.combat, w.objective, nil)
                    enemy:update(1 / 60, intent, w.tilemap, w.combat, w.platforms)
                end
            end
            Collision.resolveActorOverlaps(w.actors, w.tilemap)
            w.hazards:applyContacts(w.actors, w.combat)
            w.hazards:update(1 / 60)
            w.combat:update(1 / 60, w.tilemap, w.actors)
            w.objective:update(1 / 60, w.actors, w.tilemap, w.platforms, w.hazards)
        end
        expect(raw.chase or w.enemies[1] ~= nil, entry.id .. ": world should spawn enemies")
    end
end)

test("setup round-trips new hazard devices and channel fields", function()
    local setup = Setup.new()
    setup:addHazard("gate")
    setup:addHazard("lever")
    setup:addHazard("plate")
    setup:addHazard("echo_sensor")
    setup:addHazard("attack_switch")
    setup:addHazard("net")
    setup.hazardConfigs[#setup.hazardConfigs].channel = "D"
    setup:addHazard("bounce")
    local bounce = setup.hazardConfigs[#setup.hazardConfigs]
    bounce.channel = "B"
    bounce.redirectAngle = 15
    setup:addHazard("spike")
    setup.hazardConfigs[#setup.hazardConfigs].channel = "C"

    local data = setup:toData()
    local s2 = Setup.new()
    s2:fromData(data)
    expect(#s2.hazardConfigs == #setup.hazardConfigs, "device count should round-trip")
    local kinds = {}
    for _, cfg in ipairs(s2.hazardConfigs) do
        kinds[cfg.kind] = (kinds[cfg.kind] or 0) + 1
    end
    expect(kinds.gate == 1 and kinds.lever == 1 and kinds.plate == 1
        and kinds.echo_sensor == 1 and kinds.attack_switch == 1
        and kinds.net == 1 and kinds.bounce == 1 and kinds.spike == 1,
        "all device kinds should round-trip")
    local b2, sp2
    for _, cfg in ipairs(s2.hazardConfigs) do
        if cfg.kind == "bounce" then b2 = cfg elseif cfg.kind == "spike" then sp2 = cfg end
    end
    expect(b2.channel == "B" and b2.redirectAngle == 15, "bounce channel/redirect should persist")
    expect(sp2.channel == "C", "spike channel should persist")

    local gateCfg = { kind = "gate", x = 100, y = 100, w = 32, h = 96, channel = "A", invert = true }
    local leverCfg = { kind = "lever", x = 50, y = 400, w = 28, h = 36, channel = "A", pulse = 2.5 }
    local s3 = Setup.new()
    s3:fromData({
        hazards = { gateCfg, leverCfg },
        tileLayout = { "####", "#..#", "#..#", "####" },
    })
    expect(s3.hazardConfigs[1].invert == true, "inverted gate should load")
    expect(s3.hazardConfigs[2].pulse == 2.5, "pulse trigger should load")
    local rt = s3:toData()
    expect(rt.hazards[1].invert == true and rt.hazards[2].pulse == 2.5,
        "inverted gate and pulse should round-trip")

    local s4 = Setup.new()
    s4:fromData({
        enemySpawns = {
            { archetype = "walk_ranged", tx = 8, ty = 2,
              patrol = { tx1 = 7, ty1 = 2, tx2 = 9, ty2 = 2, aggro = 140, aggroCooldown = 2, requiresLOS = true } },
        },
        tileLayout = { "####", "#..#", "#..#", "####" },
    })
    local sp = s4:toData()
    expect(sp.enemySpawns[1].patrol.requiresLOS == true, "patrol requiresLOS should round-trip")
end)

test("levers and pressure plates drive channels; gates open and sync solids", function()
    local w = makeWorld({ enemyLimit = 1 })
    local gateX, gateY = 240, 300
    local hazards = Hazards.new({
        { kind = "gate", x = gateX, y = gateY, w = 64, h = 96, channel = "A" },
        { kind = "lever", x = 100, y = 300, w = 28, h = 36, channel = "A" },
        { kind = "plate", x = 500, y = 300, w = 64, h = 12, channel = "B" },
    })
    hazards:syncSolids(w.tilemap)
    expect(hazards.channelOn.A == false, "channel A starts off")
    expect(Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8), "closed gate should be solid")

    local actor = { alive = true, x = 100, y = 300, halfW = 8, halfH = 8 }
    local lever = hazards:interact(actor)
    expect(lever ~= nil, "interact should find nearby lever")
    expect(hazards.channelOn.A == true, "lever should toggle channel A on")
    expect(hazards:consumeGeometryChanged() == true, "gate opening should flag geometry change")
    hazards:syncSolids(w.tilemap)
    expect(not Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8), "open gate should stop blocking")

    hazards:interact(actor)
    expect(hazards.channelOn.A == false, "lever should toggle channel A off")
    hazards:consumeGeometryChanged()
    hazards:syncSolids(w.tilemap)
    expect(Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8), "closed again should block")

    local dummy = { alive = true, x = 500, y = 300, halfW = 8, halfH = 8 }
    hazards:applyContacts({ dummy }, nil)
    expect(hazards.channelOn.B == true, "actor on plate should turn channel B on")
    dummy.x = 700
    hazards:applyContacts({ dummy }, nil)
    expect(hazards.channelOn.B == false, "plate should turn channel B off when released")
end)

test("inverted gates start open, close when their channel activates, and reopen when off", function()
    local w = makeWorld({ enemyLimit = 1 })
    local gateX, gateY = 300, 360
    local hazards = Hazards.new({
        { kind = "gate", x = gateX, y = gateY, w = 64, h = 32, channel = "A", invert = true },
        { kind = "lever", x = 120, y = 360, w = 28, h = 36, channel = "A" },
    })
    hazards:syncSolids(w.tilemap)
    expect(Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8) == false,
        "inverted gate should start open / non-solid")

    local actor = { alive = true, x = 120, y = 360, halfW = 8, halfH = 8 }
    hazards:interact(actor)
    expect(hazards.channelOn.A == true, "lever should activate channel A")
    hazards:syncSolids(w.tilemap)
    expect(Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8),
        "inverted gate should become solid when channel A is active")
    hazards:interact(actor)
    hazards:syncSolids(w.tilemap)
    expect(Collision.overlapsSolid(w.tilemap, gateX, gateY, 8, 8) == false,
        "inverted gate should reopen when channel A turns off")
end)

test("pulse levers hold a channel for a timed window; pulse plates linger after release", function()
    local w = makeWorld({ enemyLimit = 1 })
    local hazards = Hazards.new({
        { kind = "gate", x = 300, y = 360, w = 64, h = 32, channel = "A" },
        { kind = "lever", x = 120, y = 360, w = 28, h = 36, channel = "A", pulse = 1.0 },
        { kind = "gate", x = 600, y = 360, w = 64, h = 32, channel = "B" },
        { kind = "plate", x = 500, y = 360, w = 64, h = 12, channel = "B", pulse = 0.8 },
    })
    hazards:syncSolids(w.tilemap)
    local actor = { alive = true, x = 120, y = 360, halfW = 8, halfH = 8 }
    hazards:interact(actor)
    expect(hazards.channelOn.A == true, "pulse lever should activate its channel")
    expect(hazards.latched.A ~= true, "pulse lever should not latch the channel")
    hazards:update(0.5)
    expect(hazards.channelOn.A == true, "pulse channel should still be on mid-window")
    hazards:update(0.6)
    expect(hazards.channelOn.A == false, "pulse channel should turn off after its window")
    expect(Collision.overlapsSolid(w.tilemap, 300, 360, 8, 8),
        "gate should re-close after the pulse expires")

    actor.x = 500
    hazards:applyContacts({ actor }, nil)
    expect(hazards.channelOn.B == true, "pressed pulse plate should activate its channel")
    actor.x = 900
    hazards:applyContacts({ actor }, nil)
    expect(hazards.channelOn.B == true, "pulse plate should linger briefly after release")
    hazards:update(0.4)
    expect(hazards.channelOn.B == true, "lingering pulse plate should remain on mid-window")
    hazards:update(0.5)
    expect(hazards.channelOn.B == false, "lingering pulse plate should turn off after its window")
end)

test("closed gates keep nav nodes out; opening restores them", function()
    local w = makeWorld({ enemyLimit = 1 })
    local node = nil
    for _, n in ipairs(w.navgraph.nodes) do
        if n.kind == "ground" and n.x > 200 and n.x < w.tilemap.width - 100 then
            node = n
            break
        end
    end
    expect(node ~= nil, "need a ground node for gate test")
    local gate = { kind = "gate", x = node.x, y = node.y, w = 96, h = 96, channel = "A" }
    local hazards = Hazards.new({ gate })
    hazards:syncSolids(w.tilemap)
    local navClosed = NavGraph.new(w.tilemap, w.platforms)
    for _, n in ipairs(navClosed.nodes) do
        expect(not (math.abs(n.x - node.x) < 44 and math.abs(n.y - node.y) < 44),
            "no nav node should sit inside a closed gate")
    end
    hazards:toggleChannel("A")
    hazards:syncSolids(w.tilemap)
    local navOpen = NavGraph.new(w.tilemap, w.platforms)
    local found = false
    for _, n in ipairs(navOpen.nodes) do
        if math.abs(n.x - node.x) < 1 and math.abs(n.y - node.y) < 1 then
            found = true
            break
        end
    end
    expect(found, "opening the gate should restore the covered nav node")
end)

test("channelled spike traps telegraph before damaging, and stay safe while off", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    local spikes = Hazards.new({
        { kind = "spike", x = carrier.x, y = carrier.y, w = 64, h = 32, damage = 5, channel = "A" },
    })
    spikes:applyContacts(w.actors, w.combat)
    expect(w.objective.state == "carried", "spike trap off should not damage")
    spikes:toggleChannel("A")
    spikes:update(0.1)
    spikes:applyContacts(w.actors, w.combat)
    expect(w.objective.state == "carried", "spike trap should telegraph before damaging")
    spikes:update(0.4)
    spikes:applyContacts(w.actors, w.combat)
    expect(w.objective.state == "loose", "armed spike trap should drop the bone")
end)

test("redirectable bounce pad waits for its channel and rotates to the active angle", function()
    local w = makeWorld({ enemyLimit = 1 })
    local carrier = w.enemies[1]
    local pad = Hazards.new({
        { kind = "bounce", x = carrier.x, y = carrier.y, w = 96, h = 16,
          angle = 270, redirectAngle = 0, strength = 600, channel = "A" },
    })
    pad:applyContacts(w.actors, w.combat)
    expect(math.abs(carrier.vx) < 1 and math.abs(carrier.vy) < 1, "inactive pad should not launch")
    pad:toggleChannel("A")
    pad:update(1.0)
    pad:applyContacts(w.actors, w.combat)
    expect(carrier.vx > 550, "active pad should launch along redirect angle")
    expect(math.abs(carrier.vy) < 10, "redirect angle should point horizontally")
end)

test("attack switches toggle channels when hit by a player projectile", function()
    local combat = Combat.new()
    local switch = { kind = "attack_switch", x = 200, y = 200, w = 28, h = 28, channel = "D" }
    local hazards = Hazards.new({ switch })
    hazards:applyAttackContacts(combat)
    expect(hazards.channelOn.D == false, "switch starts off")
    combat.projectiles[1] = {
        alive = true, team = "player", x = 200, y = 200, radius = 4, vx = 0, vy = 0,
    }
    hazards:applyAttackContacts(combat)
    expect(hazards.channelOn.D == true, "player projectile should toggle switch channel")
    expect(combat.projectiles[1].alive == false, "projectile should be consumed by the switch")
    hazards:update(0.5)
    hazards:applyAttackContacts(combat)
    expect(hazards.channelOn.D == true, "switch cooldown should prevent immediate retrigger")
end)

test("bark charge tiers emit echoes, expand threats and dissipate", function()
    local w = makeWorld({ enemyLimit = 1 })
    local enemy = w.enemies[1]
    enemy.x, enemy.y = w.player.x + 60, w.player.y
    enemy.vx, enemy.vy = 0, 0
    local bark = Bark.new()
    local held = true
    local steps = math.floor(1.0 / (1 / 60) + 0.5)
    for _ = 1, steps do
        bark:update(1 / 60, w.player, held, w.actors, nil)
    end
    expect(bark:isCharging(), "holding bark should charge")
    expect(bark:getChargeFraction() > 0.95, "charge should reach full")
    bark:update(1 / 60, w.player, false, w.actors, nil)
    expect(#bark.rings == 3, "full charge should emit three echoes")
    expect(not bark:isCharging() and bark:getCharge() == 0, "release should reset charge")
    bark:update(1 / 60, w.player, false, w.actors, nil)
    local threats = bark:getThreats()
    expect(#threats >= 1 and threats[1].radius > 0, "active echo should expose a threat zone")
    local hitEnemy = false
    local maxPushDelta = 0
    local startHp = enemy.hp
    local lastVx = enemy.vx
    local frames = 0
    -- Echoes should linger as strong threat zones well past one second.
    for _ = 1, 60 do
        bark:update(1 / 60, w.player, false, w.actors, nil)
        if enemy.vx ~= lastVx then
            local delta = math.abs(enemy.vx - lastVx)
            maxPushDelta = math.max(maxPushDelta, delta)
            if delta > 50 then
                hitEnemy = true
            end
        end
        lastVx = enemy.vx
    end
    local lingeringThreats = bark:getThreats()
    expect(#bark.rings == 3, "echoes should still be lingering after one second")
    expect(#lingeringThreats >= 1, "lingering echoes should still expose threat zones")
    expect(lingeringThreats[1].radius >= lingeringThreats[1].maxRadius - 1,
        "lingering echo threat should cover its full radius")
    expect(lingeringThreats[1].strength > 0.4, "lingering echo should remain strong")
    for _ = 1, 540 do
        bark:update(1 / 60, w.player, false, w.actors, nil)
        if enemy.vx ~= lastVx then
            maxPushDelta = math.max(maxPushDelta, math.abs(enemy.vx - lastVx))
            if math.abs(enemy.vx - lastVx) > 50 then
                hitEnemy = true
            end
        end
        lastVx = enemy.vx
        if #bark.rings == 0 then
            break
        end
    end
    expect(hitEnemy, "echo front should push an enemy without damaging it")
    expect(maxPushDelta > 300, "bark echo should shove enemies strongly")
    expect(enemy.hp == startHp, "bark echo should displace, not damage")
    expect(#bark.rings == 0, "echoes should dissipate after their lifetime")
    expect(#bark:getThreats() == 0, "expired echoes should leave no threats")
end)

test("bark echo triggers echo sensors once and interrupts stealers", function()
    local w = makeWorld({ enemyLimit = 2 })
    local enemy = w.enemies[2]
    local sensorX, sensorY = w.player.x + 70, w.player.y
    local hazards = Hazards.new({
        { kind = "echo_sensor", x = sensorX, y = sensorY, w = 28, h = 28, channel = "C" },
    })
    local bark = Bark.new()
    local held = true
    for _ = 1, 60 do
        bark:update(1 / 60, w.player, held, w.actors, hazards)
    end
    bark:update(1 / 60, w.player, false, w.actors, hazards)
    for _ = 1, 90 do
        bark:update(1 / 60, w.player, false, w.actors, hazards)
        hazards:update(1 / 60)
        if #bark.rings == 0 then
            break
        end
    end
    expect(hazards.channelOn.C == true, "charged bark should toggle echo sensor exactly once")

    -- Stealer interruption: put an enemy in STEAL and hit it with a fresh tap.
    enemy.x, enemy.y = w.player.x + 40, w.player.y
    enemy.vx, enemy.vy = 0, 0
    enemy.ai.state = "STEAL"
    local tapBark = Bark.new()
    tapBark:emit(w.player.x, w.player.y, 0)
    for _ = 1, 30 do
        tapBark:update(1 / 60, w.player, false, w.actors, nil)
    end
    expect(enemy.ai.stealCooldown > 0, "echo hit should apply steal cooldown")
    expect(enemy.ai.state ~= "STEAL", "echo hit should interrupt stealer state")
    expect(enemy.ai.state == "EVADE", "non-carrier hit by echo should break into EVADE")
    expect(enemy.ai.echoFleeTimer > 0, "echo hit should trigger a flee reaction timer")
    expect(enemy.attackCooldown >= 0.4, "echo hit should stagger enemy attacks briefly")
    expect(enemy.ai.carrier == false, "non-carrier should not gain carrier flag from echo")
end)

test("sight-based patrol enemies need line of sight beyond their hearing radius", function()
    local layout = {}
    for r = 1, 12 do
        local row = {}
        for c = 1, 20 do
            if r == 1 or r == 12 or c == 1 or c == 20 then
                row[c] = "#"
            elseif c == 10 then
                row[c] = "#"
            else
                row[c] = "."
            end
        end
        layout[r] = table.concat(row)
    end
    local tilemap = Tilemap.new({ layout = layout })
    local def = Archetypes.get("walk_ranged")
    local enemy = Actor.new(def, 220, 341, "enemy")
    local player = Actor.new(Archetypes.get("walk_jump_ranged"), 380, 341, "player")
    local patrol = {
        x1 = 190, y1 = 320, x2 = 230, y2 = 360,
        aggro = 300, aggroCooldown = 5, requiresLOS = true,
    }
    local ai = AI.new(enemy, NavGraph.new(tilemap, Platforms.new({})), patrol)
    enemy.ai = ai
    local combat = Combat.new()
    for _ = 1, 12 do
        ai.decisionTimer = 0
        ai:update(1 / 60, player, { enemy }, tilemap, combat, nil, nil)
    end
    expect(not ai.engaged and ai.state == "PATROL",
        "a wall should block distant sight-based aggro outside the hearing radius")

    player.x = 60
    player.y = 341
    for _ = 1, 12 do
        ai.decisionTimer = 0
        ai:update(1 / 60, player, { enemy }, tilemap, combat, nil, nil)
    end
    expect(ai.engaged and ai.state ~= "PATROL",
        "clear line of sight within aggro range should engage the sentry")
end)

test("keep-away nav scoring bends away from active threat zones", function()
    local w = makeWorld()
    local carrier = w.enemies[1]
    local firstNode = w.navgraph:findBestKeepAwayNode(carrier, w.player, nil, w.objective.doghouse)
    expect(firstNode ~= nil, "baseline keep-away goal should exist")
    local threats = {
        { x = firstNode.x, y = firstNode.y, radius = 240, maxRadius = 240, strength = 1 },
    }
    local secondNode, secondPath = w.navgraph:findBestKeepAwayNode(
        carrier, w.player, nil, w.objective.doghouse, nil, threats)
    expect(secondNode ~= nil and secondPath ~= nil and #secondPath >= 1,
        "threat-aware keep-away goal should exist")
    local dThreat = dist(secondNode.x, secondNode.y, firstNode.x, firstNode.y)
    expect(secondNode.id ~= firstNode.id or dThreat > 80,
        "threat-aware goal should move away from the echo zone")
end)


local function flatLevelData(cols, enemies, hazards, opts)
    opts = opts or {}
    local interior = string.rep(".", cols - 2)
    local layout = { string.rep("#", cols) }
    for _ = 1, 12 do
        layout[#layout + 1] = "#" .. interior .. "#"
    end
    layout[#layout + 1] = string.rep("#", cols)
    return {
        playerSpawn = {
            archetype = "walk_jump_ranged",
            tx = opts.playerTx or 4,
            ty = 13,
            stats = { maxHp = 220, moveSpeed = 270, damage = 22, cooldown = 0.42 },
        },
        enemySpawns = enemies,
        tileLayout = layout,
        platforms = {},
        hazards = hazards or {},
        decor = {},
        objective = {
            enabled = true,
            carrierIndex = opts.carrierIndex or 1,
            startWithPlayer = opts.startWithPlayer == true,
            doghouse = { tx = 2, ty = 13 },
        },
        lure = opts.lure,
    }
end

local function findHazard(sim, kind, channel)
    for _, h in ipairs(sim.hazards.list) do
        if h.kind == kind and (channel == nil or h.channel == channel) then
            return h
        end
    end
    return nil
end

test("setup round-trips lure config, guard and anchored spawn flags", function()
    local data = flatLevelData(30, {
        { archetype = "walk_melee", tx = 12, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 165, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 12, ty1 = 13, tx2 = 12, ty2 = 13, aggro = 100, aggroCooldown = 8 } },
    }, {
        { kind = "net", x = 304, y = 380, w = 80, h = 80, channel = "A" },
    }, {
        carrierIndex = 1,
        lure = { enabled = true, uses = 2, cooldown = 0.7, lifetime = 3.5, range = 460, noticeRadius = 500, flightSpeed = 760 },
    })
    local setup = Setup.new()
    setup:fromData(data)
    expect(setup.enemySpawns[1].guard == true, "guard flag should load")
    expect(setup.enemySpawns[1].anchored == true, "anchored flag should load")
    expect(setup.lureConfig.enabled == true and setup.lureConfig.uses == 2, "lure config should load")
    expect(setup.hazardConfigs[1].kind == "net", "net should load")
    local rt = setup:toData()
    local s2 = Setup.new()
    s2:fromData(rt)
    expect(s2.enemySpawns[1].guard == true and s2.enemySpawns[1].anchored == true,
        "guard and anchored flags should round-trip")
    expect(s2.lureConfig.enabled == true and s2.lureConfig.lifetime == 3.5,
        "lure config should round-trip")
    expect(s2.hazardConfigs[1].kind == "net" and s2.hazardConfigs[1].channel == "A",
        "net should round-trip")
end)

test("lure pulls non-carrier guards into INVESTIGATE and expires; carriers ignore it", function()
    local data = flatLevelData(32, {
        { archetype = "walk_melee", tx = 15, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 190, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 15, ty1 = 13, tx2 = 15, ty2 = 13, aggro = 120, aggroCooldown = 8 } },
        { archetype = "walk_melee", tx = 24, ty = 13,
          stats = { maxHp = 75, moveSpeed = 175, damage = 12, cooldown = 0.7 } },
    }, {}, {
        carrierIndex = 2,
        lure = { enabled = true, uses = 2, cooldown = 0.2, lifetime = 1.0, range = 520, noticeRadius = 700, flightSpeed = 900 },
    })
    local sim = Sim.new(data)
    local guard = sim.enemies[1]
    local carrier = sim.enemies[2]
    local intent = { moveX = 0, moveY = 0, aimX = 360, aimY = 400, lurePressed = true }
    sim:step(1 / 60, intent)
    expect(sim.lure.usesLeft == 1, "throwing should consume one lure use")
    expect(sim.lure.flying or sim.lure.active, "lure should be in flight or active")
    for _ = 1, 45 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(sim.lure.active, "lure should have landed by now")
    expect(guard.ai.state == "INVESTIGATE", "guard should investigate the landed toy")
    expect(guard.ai.investigateLureId == sim.lure.id, "guard should track the active lure")
    expect(carrier.ai.state == "KEEP_AWAY", "the bone carrier should ignore the toy")
    for _ = 1, 90 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(not sim.lure.active, "lure should expire after its lifetime")
    expect(guard.ai.investigateLureId == nil, "guard should stop investigating after expiry")
    expect(guard.ai.state ~= "INVESTIGATE", "guard should resume normal behavior after expiry")
end)

test("catch net holds enemies while active, releases them when off, and drops a carrier's bone", function()
    local data = flatLevelData(30, {
        { archetype = "walk_melee", tx = 12, ty = 13, stats = { maxHp = 75, moveSpeed = 175, damage = 10, cooldown = 0.8 } },
    }, {
        { kind = "net", x = 368, y = 380, w = 100, h = 100, channel = "B" },
    }, { carrierIndex = 1 })
    local sim = Sim.new(data)
    local carrier = sim.enemies[1]
    carrier.x = 368
    carrier.y = 405
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(not carrier.captured, "an inactive net should not capture anyone")
    expect(sim.objective.state == "carried", "carrier should still hold the bone before capture")

    sim.hazards:toggleChannel("B")
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(carrier.captured == true and carrier.capturedNet ~= nil, "active net should capture the carrier")
    expect(sim.objective.state == "loose", "capturing a carrier should knock the bone loose")

    local heldX, heldY = carrier.x, carrier.y
    for _ = 1, 30 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(math.abs(carrier.x - heldX) < 1 and math.abs(carrier.y - heldY) < 1,
        "captured enemy should stay held in place")

    sim.hazards:toggleChannel("B")
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(not carrier.captured and carrier.capturedNet == nil, "turning the channel off should release the enemy")
end)

test("a captured guard keeps a netted pressure plate latched open", function()
    local data = flatLevelData(30, {
        { archetype = "walk_melee", tx = 10, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 165, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 10, ty1 = 13, tx2 = 10, ty2 = 13, aggro = 100, aggroCooldown = 8 } },
        { archetype = "walk_melee", tx = 24, ty = 13, stats = { maxHp = 75, moveSpeed = 175, damage = 12, cooldown = 0.7 } },
    }, {
        { kind = "net", x = 304, y = 380, w = 80, h = 80, channel = "A" },
        { kind = "plate", x = 304, y = 410, w = 64, h = 12, channel = "A" },
        { kind = "gate", x = 720, y = 368, w = 32, h = 96, channel = "A" },
    }, { carrierIndex = 2 })
    local sim = Sim.new(data)
    local guard = sim.enemies[1]
    local plate = findHazard(sim, "plate", "A")
    local gate = findHazard(sim, "gate", "A")
    expect(gate.open == false, "gate should start closed")
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(plate.pressed == true, "anchored guard should start on the plate")
    expect(guard.captured == true, "net and plate on the same channel should capture the guard")
    for _ = 1, 20 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(plate.pressed == true, "captured guard should keep weighing the plate")
    expect(sim.hazards.channelOn.A == true, "held guard should keep channel A active")
    expect(gate.open == true, "gate should stay open while the captured guard is held")
end)

test("sturdy guards resist attack damage and knockback but bark still moves them", function()
    local data = flatLevelData(30, {
        { archetype = "walk_melee", tx = 12, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 165, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 12, ty1 = 13, tx2 = 12, ty2 = 13, aggro = 100, aggroCooldown = 8 } },
    }, {}, { carrierIndex = 1 })
    local sim = Sim.new(data)
    local guard = sim.enemies[1]
    local hp0 = guard.hp
    Combat.applyDamage(guard, 100, 1, 0, 260)
    expect(math.abs((hp0 - guard.hp) - 10) < 0.01, "guard should take only 10% attack damage")
    expect(math.abs(guard.vx - 260 * Combat.GUARD_KNOCKBACK_MUL) < 0.01,
        "guard should receive reduced attack knockback")
    guard.vx, guard.vy = 0, 0
    guard.x, guard.y = sim.player.x + 80, sim.player.y
    local hp1 = guard.hp
    local bark = Bark.new()
    bark:emit(sim.player.x, sim.player.y, 0)
    for _ = 1, 24 do
        bark:update(1 / 60, sim.player, false, sim.actors, sim.hazards)
    end
    expect(guard.hp == hp1, "bark should not damage the guard")
    expect(math.abs(guard.vx) > 200, "bark should push the guard normally")
end)

test("a dropped bone baits an anchored guard into a separately armed net to hold a plate", function()
    local data = flatLevelData(44, {
        { archetype = "walk_melee", tx = 38, ty = 13,
          stats = { maxHp = 75, moveSpeed = 140, damage = 10, cooldown = 0.8 } },
        { archetype = "walk_jump_melee", tx = 25, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 190, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 25, ty1 = 13, tx2 = 25, ty2 = 13, aggro = 120, aggroCooldown = 8 } },
    }, {
        { kind = "net", x = 704, y = 404, w = 96, h = 24, channel = "B" },
        { kind = "plate", x = 704, y = 410, w = 96, h = 12, channel = "A" },
        { kind = "gate", x = 1000, y = 276, w = 32, h = 280, channel = "A" },
    }, { carrierIndex = 1 })
    local sim = Sim.new(data)
    local carrier = sim.enemies[1]
    local guard = sim.enemies[2]
    local plate = findHazard(sim, "plate", "A")
    local gate = findHazard(sim, "gate", "A")
    expect(gate.open == false, "gate should start closed")
    expect(not guard.captured, "guard should start free")

    sim.hazards:toggleChannel("B")
    Combat.applyDamage(carrier, 5, 0, 0, 0)
    -- Place the loose bone across the armed net from the guard, within STEAL range.
    sim.objective:setLoose(630, 400, 0, 0)

    local sawSteal = false
    for _ = 1, 120 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
        if guard.ai.state == "STEAL" then
            sawSteal = true
        end
        if guard.captured then
            break
        end
    end
    expect(sawSteal, "guard should leave its post to steal the dropped bone")
    expect(guard.captured == true, "guard should be caught crossing the armed net")
    expect(guard.y > 390 and guard.y < 416, "guard should be caught on the ground over the plate")
    expect(plate.pressed == true, "captured guard should weigh the plate")
    expect(sim.hazards.channelOn.A == true, "plate channel A should stay active")
    expect(gate.open == true, "gate A should open while the guard is held")
end)

test("an echo sensor can arm a net on another channel as one bark shoves a guard onto its plate", function()
    local data = flatLevelData(44, {
        { archetype = "walk_jump_melee", tx = 17, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 190, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 17, ty1 = 13, tx2 = 17, ty2 = 13, aggro = 120, aggroCooldown = 8 } },
        { archetype = "walk_melee", tx = 38, ty = 13,
          stats = { maxHp = 75, moveSpeed = 150, damage = 12, cooldown = 0.8 } },
    }, {
        { kind = "echo_sensor", x = 486, y = 400, w = 28, h = 28, channel = "B" },
        { kind = "net", x = 608, y = 404, w = 96, h = 24, channel = "B" },
        { kind = "plate", x = 608, y = 410, w = 96, h = 12, channel = "A" },
        { kind = "gate", x = 848, y = 276, w = 32, h = 280, channel = "A" },
    }, { carrierIndex = 2 })
    local sim = Sim.new(data)
    local guard = sim.enemies[1]
    local plate = findHazard(sim, "plate", "A")
    local gate = findHazard(sim, "gate", "A")
    sim.hazards:syncSolids(sim.tilemap)
    expect(sim.hazards.channelOn.B == false, "sensor channel should start off")
    expect(gate.open == false, "gate should start closed")

    -- Stand left of the sensor/guard so the ring reaches the sensor before the guard.
    sim.player.x = 448
    sim.player.y = 405
    for _ = 1, 3 do
        sim:step(1 / 60, { moveX = 0, moveY = 0, barkHeld = true })
    end
    sim:step(1 / 60, { moveX = 0, moveY = 0, barkHeld = false })
    for _ = 1, 90 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
        if guard.captured then
            break
        end
    end
    expect(sim.hazards.latched.B == true, "bark ring should latch the echo sensor channel")
    expect(guard.captured == true, "bark-pushed guard should be caught by the armed net")
    expect(guard.y > 390 and guard.y < 416, "guard should be caught on the ground over the plate")
    expect(plate.pressed == true, "captured guard should weigh the plate")
    expect(sim.hazards.channelOn.A == true, "plate channel A should open the gate")
    expect(gate.open == true, "gate A should open while the guard is held")
end)

test("escape forked yard upper catwalk route is physically traversable", function()
    local raw = Levels.builtinData("escape_forked_yard")
    expect(type(raw) == "table", "escape_forked_yard built-in missing")
    local data = {}
    for k, v in pairs(raw) do
        data[k] = v
    end
    data.enemySpawns = {}
    local sim = Sim.new(data)
    local p = sim.player
    local function climb(tx, ty, label, timeout)
        local t = 0
        while t < timeout do
            local intent = { moveX = 0, moveY = 0 }
            local dx = tx - p.x
            if math.abs(dx) > 8 then
                intent.moveX = (dx > 0) and 1 or -1
            end
            if p.onGround then
                if p.y > ty + 8 then
                    intent.jumpPressed = true
                    intent.jumpHeld = true
                end
            elseif (p.airJumpsLeft or 0) > 0 and p.vy > -40 and p.y > ty + 8 then
                intent.jumpPressed = true
                intent.jumpHeld = true
            elseif p.vy < 0 and p.y > ty then
                intent.jumpHeld = true
            end
            sim:step(1 / 60, intent)
            t = t + 1 / 60
            if p.onGround and math.abs(p.y - ty) < 8 and math.abs(p.x - tx) < 28 then
                return true
            end
        end
        return false
    end
    expect(climb(1232, 469, "climb tier 1", 5), "should reach the first climb platform")
    expect(climb(1072, 373, "climb tier 2", 5), "should reach the second climb platform")
    expect(climb(1040, 277, "catwalk", 5), "should reach the upper catwalk")
    -- Walk left over the catwalk cover blocks, then let the edge drop into the doghouse.
    local t = 0
    while t < 10 and not sim.objective:isWon() do
        local intent = { moveX = -1, moveY = 0 }
        if p.x < 140 and not p.onGround and p.vy > 0 then
            intent.moveX = 0
        elseif p.onGround then
            local probeX = p.x - (p.halfW + 7)
            local blocked = Collision.overlapsSolid(sim.tilemap, probeX, p.y, p.halfW * 0.55, p.halfH * 0.9)
            if blocked then
                intent.jumpPressed = true
                intent.jumpHeld = true
            end
        end
        sim:step(1 / 60, intent)
        t = t + 1 / 60
    end
    expect(sim.objective:isWon() == true, "upper catwalk route should reach the doghouse")
end)

test("doorbell plate cannot be pressed solo or rung with a single direct toss", function()
    local raw = Levels.builtinData("strategy_doorbell")
    expect(type(raw) == "table", "strategy_doorbell built-in missing")
    local plate, gate
    love.math.setRandomSeed(12345)
    local sim = Sim.new(raw)
    for _, h in ipairs(sim.hazards.list) do
        if h.kind == "plate" then plate = h elseif h.kind == "gate" then gate = h end
    end
    expect(plate and gate and plate.channel == gate.channel, "plate and gate should share a channel")
    local p = sim.player
    -- Solo press: stand on the plate, then sprint for the gate.
    local t = 0
    while t < 4 and math.abs(p.x - plate.x) > 6 do
        sim:step(1 / 60, { moveX = (plate.x > p.x) and 1 or -1, moveY = 0 })
        t = t + 1 / 60
    end
    expect(sim.hazards.channelOn[plate.channel] == true, "standing on the plate should ring it")
    local reached = false
    t = 0
    while t < 4 do
        sim:step(1 / 60, { moveX = 1, moveY = 0 })
        t = t + 1 / 60
        if p.x > gate.x + gate.w then
            reached = true
            break
        end
    end
    expect(not reached, "the pulse window must be too short to run from the plate through the gate")

    -- Single toss straight onto the plate: the posted guard is out of notice.
    love.math.setRandomSeed(12345)
    sim = Sim.new(raw)
    local guard
    for _, e in ipairs(sim.enemies) do
        if e.guard then guard = e end
    end
    expect(guard and guard.ai.anchored, "doorbell ringer should be an anchored sturdy guard")
    sim:step(1 / 60, { moveX = 0, moveY = 0, lurePressed = true, aimX = plate.x, aimY = plate.y - 4 })
    local gx = guard.x
    for _ = 1, 150 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(sim.lure.usesLeft == sim.lure.config.uses - 1, "the toss should consume one toy")
    expect(math.abs(guard.x - gx) < 8, "the guard should ignore a toy beyond its notice radius")
    expect(sim.hazards.channelOn[plate.channel] ~= true, "a direct toss should not ring the plate")
end)

test("netted enemies cannot pick up a loose bone", function()
    local data = flatLevelData(30, {
        { archetype = "walk_melee", tx = 24, ty = 13, stats = { maxHp = 60, moveSpeed = 150, damage = 8, cooldown = 1 } },
        { archetype = "walk_melee", tx = 12, ty = 13, guard = true,
          stats = { maxHp = 900, moveSpeed = 150, damage = 8, cooldown = 1 } },
    }, {
        { kind = "net", x = 368, y = 380, w = 96, h = 80, channel = "B" },
    }, { carrierIndex = 1 })
    local sim = Sim.new(data)
    local guard = sim.enemies[2]
    guard.x, guard.y = 368, 404
    sim.hazards:toggleChannel("B")
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(guard.captured == true, "guard should be held by the armed net")
    Combat.applyDamage(sim.enemies[1], 5, 0, 0, 0)
    sim.objective:setLoose(guard.x, guard.y, 0, 0)
    for _ = 1, 120 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    expect(sim.objective.holder ~= guard, "a captured guard must not grab the bone")
end)

test("night watch: arming first nets watchmen off the plate; bait-then-arm holds the door", function()
    local raw = Levels.builtinData("strategy_night_watch")
    expect(type(raw) == "table", "strategy_night_watch built-in missing")
    local function setup()
        love.math.setRandomSeed(12345)
        local sim = Sim.new(raw)
        local plate, gate
        for _, h in ipairs(sim.hazards.list) do
            if h.kind == "plate" and h.channel == "A" and h.x > 900 then plate = h end
            if h.kind == "gate" then gate = h end
        end
        -- Start just inside the vault door, by the net lever.
        sim.player.x, sim.player.y = 1000, 469
        return sim, plate, gate
    end
    local function watchmen(sim)
        local list = {}
        for _, e in ipairs(sim.enemies) do
            if e.guard and not e.ai.anchored then list[#list + 1] = e end
        end
        return list
    end
    -- Patrols wander: wait until a watchman is close enough to notice a toy
    -- on the plate before tossing it.
    local function tossWhenNoticed(sim, plate)
        local notice = sim.lure.config.noticeRadius * 0.85
        for _ = 1, 600 do
            for _, e in ipairs(watchmen(sim)) do
                if math.abs(e.x - plate.x) <= notice then
                    sim:step(1 / 60, { moveX = 0, moveY = 0, lurePressed = true, aimX = plate.x, aimY = plate.y - 4 })
                    return true
                end
            end
            sim:step(1 / 60, { moveX = 0, moveY = 0 })
        end
        return false
    end

    -- Wrong order: arm the net, then bait the plate.
    local sim, plate, gate = setup()
    sim:step(1 / 60, { moveX = 0, moveY = 0, interact = true })
    expect(sim.hazards.channelOn.B == true, "lever should arm net B")
    expect(tossWhenNoticed(sim, plate), "a watchman should patrol within notice of the plate")
    for _ = 1, 240 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    local caught = 0
    for _, e in ipairs(watchmen(sim)) do
        if e.captured then caught = caught + 1 end
    end
    expect(caught >= 1, "an armed net should catch watchmen walking to the toy")
    expect(sim.hazards.channelOn.A ~= true and not gate.open,
        "watchmen netted at the rim must not hold the vault door open")

    -- Right order: bait the plate with the net off, arm once one stands on it.
    sim, plate, gate = setup()
    expect(tossWhenNoticed(sim, plate), "a watchman should patrol within notice of the plate")
    local armed = false
    for _ = 1, 300 do
        local intent = { moveX = 0, moveY = 0 }
        if not armed and plate.pressed then
            intent.interact = true
            armed = true
        end
        sim:step(1 / 60, intent)
    end
    expect(armed and sim.hazards.channelOn.B == true, "net should be armed after a watchman reaches the plate")
    expect(sim.hazards.channelOn.A == true and gate.open, "a watchman netted on the plate holds the door open")
end)

test("catapult heist: only an armed spring launches the guard into the caged cup", function()
    local raw = Levels.builtinData("strategy_catapult_heist")
    expect(type(raw) == "table", "strategy_catapult_heist built-in missing")
    local function setup()
        love.math.setRandomSeed(12345)
        local sim = Sim.new(raw)
        local plate, gate, guard
        for _, h in ipairs(sim.hazards.list) do
            if h.kind == "plate" then plate = h elseif h.kind == "gate" then gate = h end
        end
        for _, e in ipairs(sim.enemies) do
            if e.ai.anchored then guard = e end
        end
        sim.player.x = 700
        return sim, plate, gate, guard
    end
    local function tossAndWait(sim, plate)
        sim:step(1 / 60, { moveX = 0, moveY = 0, lurePressed = true, aimX = plate.x, aimY = plate.y - 14 })
        for _ = 1, 300 do
            sim:step(1 / 60, { moveX = 0, moveY = 0 })
        end
    end

    -- Spring unarmed: the guard walks toward the toy but cannot reach the cup.
    local sim, plate, gate, guard = setup()
    tossAndWait(sim, plate)
    expect(guard.y > 500, "without the spring the guard should stay on the ground")
    expect(not guard.captured and not gate.open, "the vault door should stay shut")

    -- Spring armed: the same toss catapults the guard into the cup cage.
    sim, plate, gate, guard = setup()
    sim.hazards:toggleChannel("B")
    tossAndWait(sim, plate)
    expect(guard.captured == true, "the catapulted guard should be caught by the cup net")
    expect(plate.pressed == true and gate.open == true, "the caged guard should hold the vault door open")
end)

test("showcase: a watchman netted mid-jump over the player does not wedge it", function()
    -- Seed 4 nets a watchman in mid-air right above the bot as it carries the
    -- bone through the doorway net; circle-normal pushes from netted bodies
    -- above and below once pinned the player there for good.
    local result = Playtest.run(Levels.builtinData("showcase_backyard_heist"), { maxTime = 120, seed = 4 })
    expect(result.won, "the seed-4 showcase run should not get wedged among netted bodies")
end)

test("a loose bone buried under a netted body is squeezed out", function()
    love.math.setRandomSeed(7)
    local sim = Sim.new(Levels.builtinData("showcase_backyard_heist"))
    local obj = sim.objective
    local net
    for _, h in ipairs(sim.hazards.list) do
        if h.kind == "net" and h.channel == "D" then net = h end
    end
    local gunner = sim.enemies[4]
    gunner.x, gunner.y, gunner.vx, gunner.vy = net.x, net.y + net.h * 0.5 - gunner.halfH - 1, 0, 0
    sim.hazards:toggleChannel("D")
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(gunner.captured == true, "the gunner should be netted")
    if obj.holder then
        obj:detachHolder(obj.holder)
    end
    obj:setLoose(gunner.x, gunner.y, 0, 0)
    for _ = 1, 20 do
        sim:step(1 / 60, { moveX = 0, moveY = 0 })
    end
    local b = obj.bone
    expect(obj.state == "loose" and b, "the bone should still be loose")
    expect(not Collision.aabbOverlap(b.x, b.y, b.halfW, b.halfH, gunner.x, gunner.y, gunner.halfW, gunner.halfH),
        "the bone should be squeezed out from under the netted body")
    expect(math.abs(b.x - gunner.x) < 120, "the bone should land right beside the netted body")
end)

-- Structural fingerprint of a nav graph: nodes, static and live edges in order.
local function navFingerprint(g)
    local parts = {}
    for _, n in ipairs(g.nodes) do
        parts[#parts + 1] = string.format("%d:%s:%.2f,%.2f", n.id, n.kind, n.x, n.y)
    end
    for id = 1, #g.nodes do
        for _, e in ipairs(g.adj[id] or {}) do
            parts[#parts + 1] = string.format("%d>%d:%s:%.4f", e.from, e.to, e.type, e.cost)
        end
        for _, e in ipairs(g.dynamicAdj[id] or {}) do
            parts[#parts + 1] = string.format("d%d>%d:%s:%.4f", e.from, e.to, e.type, e.cost)
        end
    end
    return table.concat(parts, "\n")
end

local function netPlateGateData()
    return flatLevelData(30, {
        { archetype = "walk_melee", tx = 10, ty = 13, guard = true, anchored = true,
          stats = { maxHp = 900, moveSpeed = 165, damage = 10, cooldown = 0.8 },
          patrol = { tx1 = 10, ty1 = 13, tx2 = 10, ty2 = 13, aggro = 100, aggroCooldown = 8 } },
        { archetype = "walk_melee", tx = 24, ty = 13, stats = { maxHp = 75, moveSpeed = 175, damage = 12, cooldown = 0.7 } },
    }, {
        { kind = "net", x = 304, y = 380, w = 80, h = 80, channel = "A" },
        { kind = "plate", x = 304, y = 410, w = 64, h = 12, channel = "A" },
        { kind = "gate", x = 720, y = 368, w = 32, h = 96, channel = "A" },
        -- Lever on B drives only a second net: no gate, so no nav change.
        { kind = "lever", x = 112, y = 400, w = 24, h = 32, channel = "B" },
        { kind = "net", x = 560, y = 380, w = 80, h = 80, channel = "B" },
    }, { carrierIndex = 2 })
end

test("netting a guard onto a gate plate swaps in a pre-baked nav graph (no frame-time rebake)", function()
    -- Without pre-baking, the capture opens the gate and forces a full
    -- synchronous NavGraph bake in that frame (the net-capture hitch).
    love.math.setRandomSeed(3)
    local cold = Sim.new(netPlateGateData())
    cold:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(cold.enemies[1].captured == true, "guard should be netted on the plate")
    expect(findHazard(cold, "gate", "A").open == true, "captured guard should open gate A")
    expect(cold.navCache.stats.bakes == 2, "without pre-bake the gate flip costs a second full bake")

    love.math.setRandomSeed(3)
    local sim = Sim.new(netPlateGateData(), { navPrebakeBudget = 0.002 })
    expect(sim.navCache:pendingJobs() == 0, "level-start pre-bake should finish on a small level")
    local before = sim.navgraph
    sim:step(1 / 60, { moveX = 0, moveY = 0 })
    expect(sim.enemies[1].captured == true, "guard should be netted on the plate")
    expect(findHazard(sim, "gate", "A").open == true, "captured guard should open gate A")
    expect(sim.navgraph ~= before, "opening the gate should switch nav graphs")
    expect(sim.navCache.stats.bakes == 1, "gate flip should be served from the pre-baked cache, got "
        .. sim.navCache.stats.bakes .. " synchronous bakes")
    expect(navFingerprint(sim.navgraph) == navFingerprint(NavGraph.new(sim.tilemap, sim.platforms)),
        "cached graph must match a fresh bake of the open-gate layout")
end)

test("levers on channels that drive no gate do not rebuild the nav graph", function()
    love.math.setRandomSeed(3)
    local data = netPlateGateData()
    data.enemySpawns[1].tx = 14 -- off the plate: gate A stays shut
    data.enemySpawns[1].patrol = { tx1 = 14, ty1 = 13, tx2 = 14, ty2 = 13, aggro = 60, aggroCooldown = 8 }
    local sim = Sim.new(data)
    local graph = sim.navgraph
    local rebuilds = 0
    local orig = sim.rebuildNavgraph
    sim.rebuildNavgraph = function(s) rebuilds = rebuilds + 1; return orig(s) end
    sim:step(1 / 60, { moveX = 0, moveY = 0, interact = true })
    expect(sim.hazards.latched.B == true, "lever B should latch")
    expect(rebuilds == 0, "a lever that moves no gate should not rebuild the nav graph")
    expect(sim.navgraph == graph, "nav graph should be untouched")
    expect(findHazard(sim, "gate", "A").open == false, "gate A should still be shut")
end)

test("nav cache returns graphs identical to a fresh bake for every one-flip gate layout", function()
    local checked = 0
    for _, entry in ipairs(Levels.builtinEntries()) do
        love.math.setRandomSeed(1)
        local sim = Sim.new(entry.data)
        local chans = sim.hazards:gateChannels()
        if #chans > 0 then
            sim.navCache:prebake(sim.hazards, 10) -- finish every neighbour layout
            local base = sim.navgraph
            local baseFp = navFingerprint(base)
            for _, ch in ipairs(chans) do
                sim.hazards:toggleChannel(ch)
                sim.hazards:syncSolids(sim.tilemap)
                local g = sim.navCache:get()
                expect(navFingerprint(g) == navFingerprint(NavGraph.new(sim.tilemap, sim.platforms)),
                    entry.id .. ": cached graph for channel " .. ch .. " differs from a fresh bake")
                sim.hazards:toggleChannel(ch)
                sim.hazards:syncSolids(sim.tilemap)
                local back = sim.navCache:get()
                expect(back == base, entry.id .. ": flipping " .. ch .. " back should reuse the cached graph")
                expect(navFingerprint(back) == baseFp, entry.id .. ": reused graph changed")
                checked = checked + 1
            end
            expect(sim.navCache.stats.bakes == 1, entry.id .. ": pre-baked flips should not bake synchronously")
        end
    end
    expect(checked >= 10, "expected several built-in levels with gates")
end)

test("nav queries match brute-force reference (nearest node, Dijkstra)", function()
    -- Reference implementations: the original exhaustive versions.
    local function refNearest(g, x, y, mv, preferGround)
        local best, bestScore = nil, math.huge
        for _, node in ipairs(g.nodes) do
            if g:isNodeValidForMovement(node, mv)
               and ((not preferGround) or node.kind == "ground" or node.kind == "platform") then
                local score = dist(x, y, node.x, node.y)
                if not Collision.hasLineOfSight(g.tilemap, x, y, node.x, node.y) then
                    score = score + 220
                end
                if node.kind == "wall" then
                    score = score + 24
                end
                if score < bestScore then
                    bestScore, best = score, node
                end
            end
        end
        if not best and preferGround then
            return refNearest(g, x, y, mv, false)
        end
        return best
    end
    local function refDijkstra(g, s, mv)
        local d, prev, seen = {}, {}, {}
        for i = 1, #g.nodes do d[i] = math.huge end
        d[s] = 0
        for _ = 1, #g.nodes do
            local u, bd = nil, math.huge
            for i = 1, #g.nodes do
                if not seen[i] and d[i] < bd then bd, u = d[i], i end
            end
            if not u then break end
            seen[u] = true
            for _, e in ipairs(g:neighbors(u)) do
                if NavGraph.canTraverseEdge(e.type, mv) and d[u] + e.cost < d[e.to] then
                    d[e.to] = d[u] + e.cost
                    prev[e.to] = e
                end
            end
        end
        return d, prev
    end
    local rng = love.math.newRandomGenerator(11)
    for _, id in ipairs({ "showcase_backyard_heist", "zoo_traversal", "traversal_canopy" }) do
        local sim = Sim.new(Levels.builtinData(id))
        local g = sim.navgraph
        local W, H = sim.tilemap.cols * sim.tilemap.tileSize, sim.tilemap.rows * sim.tilemap.tileSize
        for _ = 1, 40 do
            local x, y = rng:random() * W, rng:random() * H
            for _, mv in ipairs({ "walk", "walk_jump", "fly" }) do
                for _, pg in ipairs({ false, true }) do
                    expect(g:findNearestNode(x, y, mv, pg) == refNearest(g, x, y, mv, pg),
                        string.format("%s nearest node mismatch at %.0f,%.0f %s", id, x, y, mv))
                end
                local s = g:findNearestNode(x, y, mv, false)
                local da, pa = g:computeDistancesFrom(s.id, mv)
                local db, pb = refDijkstra(g, s.id, mv)
                for i = 1, #g.nodes do
                    expect(da[i] == db[i] and pa[i] == pb[i],
                        string.format("%s Dijkstra mismatch from %d at node %d", id, s.id, i))
                end
            end
        end
    end
end)

-- Boss level helpers: the real level and Sim, with the player pinned in place
-- so each rule can be checked without a full fight.
local function bossSim(id, seed)
    love.math.setRandomSeed(seed or 7)
    local sim = Sim.new(Levels.builtinData(id or "boss_charger"))
    return sim, sim.enemies[1].boss, sim.enemies[1]
end

local function bossStep(sim, seconds, opts)
    opts = opts or {}
    for _ = 1, math.floor(seconds * 60 + 0.5) do
        if opts.pinX then
            sim.player.x, sim.player.y = opts.pinX, opts.pinY or 533
            sim.player.vx, sim.player.vy = 0, 0
            sim.player.hp = sim.player.maxHp
        end
        sim:step(1 / 60, opts.intent and opts.intent(sim) or nil)
        if opts.stop and opts.stop(sim) then
            return true
        end
    end
    return false
end

local function bossRound(boss, round, x)
    boss.round = round
    boss.puff = boss:maxPuff()
    boss.enemy.x = x
    boss.tunnelX = boss.tunnelX and x
    boss.bagKey, boss.move, boss.chain = nil, nil, nil -- open with the signature attack
    boss:setState("PROWL")
end

local function isState(name)
    return function(sim)
        return sim.enemies[1].boss.state == name
    end
end

test("boss: a wall crash costs puff, an open-field miss does not, and the dizzy bonus counts once", function()
    local sim, boss = bossSim()
    -- Garden is x 448..1152. Standing mid-field leaves room to run past.
    bossRound(boss, 1, 640)
    expect(bossStep(sim, 6, { pinX = 860, pinY = 300, stop = isState("PROWL") }), "setup: should prowl")
    boss:beginWindup(800, 0.6)
    bossStep(sim, 4, { pinX = 800, pinY = 440, stop = isState("BRAKE") })
    expect(boss.state == "BRAKE" and boss.puff == boss:maxPuff(), "an open-field miss should cost nothing: " .. boss:describe())

    bossRound(boss, 1, 800)
    expect(bossStep(sim, 6, { pinX = 540, stop = isState("DIZZY") }), "charging a player by a stump should crash")
    expect(boss.puff == boss:maxPuff() - 1, "a crash should cost one puff")
    boss:provoke()
    boss:provoke()
    boss:reactToEcho()
    expect(boss.puff == boss:maxPuff() - 2, "the dizzy bonus should cost exactly one more puff")
end)

test("boss: every charge follows its full wind-up", function()
    local sim, boss = bossSim()
    local windup, charges, prev = 0, 0, boss.state
    for round = 1, 3 do
        local a = boss.areas[round]
        bossRound(boss, round, (a.x1 + a.x2) * 0.5)
        for _ = 1, 60 * 12 do
            bossStep(sim, 1 / 60, { pinX = a.x1 + 90 })
            if boss.state == "WINDUP" then
                windup = windup + 1 / 60
            elseif boss.state == "CHARGE" and prev == "WINDUP" then
                charges = charges + 1
                expect(windup >= 0.58, string.format("round %d charged after only %.2fs", round, windup))
            end
            if boss.state ~= "WINDUP" then
                windup = 0
            end
            prev = boss.state
            boss.puff = boss:maxPuff()
        end
    end
    expect(charges >= 6, "expected several charges, saw " .. charges)
end)

test("boss: shooting alone never shakes the bone loose or defeats it", function()
    local sim, boss, e = bossSim()
    for _ = 1, 400 do
        Combat.applyDamage(e, 22, 1, 0, 130)
        bossStep(sim, 1 / 60, { pinX = 200 })
    end
    expect(e.alive and sim.objective.holder == e, "the boss should still hold the bone")
    expect(boss.round == 1 and boss.puff == boss:maxPuff(), "shots outside a dizzy spell should not tire it")
end)

test("boss: from round 2 it brakes before walls, but a bark or the toy makes it crash", function()
    -- Orchard is x 1216..2048.
    local sim, boss = bossSim()
    bossRound(boss, 2, 1500)
    expect(bossStep(sim, 6, { pinX = 1290, stop = isState("BRAKE") }), "it should brake before the stump")
    expect(boss.puff == boss:maxPuff() and boss.crashes == 0, "braking should not cost puff")

    sim, boss = bossSim()
    bossRound(boss, 2, 1500)
    local held = false
    local crashed = bossStep(sim, 6, { pinX = 1290, stop = isState("DIZZY"), intent = function()
        held = boss.state == "CHARGE" and not boss.spooked and not held
        return { barkHeld = held }
    end })
    expect(crashed and boss.puff == boss:maxPuff() - 1, "a bark mid-charge should make it crash")

    sim, boss = bossSim()
    bossRound(boss, 2, 1700)
    local thrown = false
    crashed = bossStep(sim, 6, { pinX = 1560, stop = isState("DIZZY"), intent = function()
        local throw = not thrown
        thrown = true
        return { lurePressed = throw, aimX = 1260, aimY = 533 }
    end })
    expect(crashed and boss.puff == boss:maxPuff() - 1, "the toy by a stump should make it crash")
end)

test("boss: standing it against a wall without a run-up is not a free crash", function()
    local sim, boss = bossSim()
    bossRound(boss, 1, 480)
    boss:beginWindup(400, 0.6)
    bossStep(sim, 2, { pinX = 432, pinY = 458, stop = isState("BRAKE") })
    expect(boss.state == "BRAKE" and boss.puff == boss:maxPuff(), "a point-blank bump should be harmless: " .. boss:describe())
end)

test("boss: the net only holds it when worn out, lets go on time, and can be retried", function()
    local sim, boss, e = bossSim()
    bossRound(boss, 3, 3088)
    sim.hazards:setChannelPulse("A", 1)
    bossStep(sim, 0.5, { pinX = 2850 })
    expect(not e.captured, "a healthy boss should rip through the net")

    -- Miss the window entirely: it recovers with one puff.
    boss.puff, boss.restTime = 0, 0
    boss:setState("WORN")
    expect(bossStep(sim, 12, { pinX = 2700, stop = isState("RETREAT") }), "an un-netted boss should recover")
    expect(boss.puff == 1 and sim.objective.holder == e, "it should recover with one puff and the bone")

    e.x = 3088
    boss.puff, boss.restTime = 0, 0
    boss:setState("WORN")
    bossStep(sim, 0.1, { pinX = 2700 })
    sim.hazards:setChannelPulse("A", 4)
    bossStep(sim, 0.1, { pinX = 2700 })
    expect(e.captured and boss.state == "NETTED", "a worn-out boss should be netted")
    expect(sim.objective.state == "loose", "a netted boss should drop the bone")
    bossStep(sim, 3.5, { pinX = 2700 })
    expect(e.captured, "the net should hold for its full time")
    sim.objective.bone.x = 2900 -- otherwise it lies within reach and is snatched at once
    bossStep(sim, 0.7, { pinX = 2700 })
    expect(not e.captured and boss.enraged, "the net should let go and leave it furious")

    -- It grabs the bone back: one puff left, back to the last area.
    expect(bossStep(sim, 10, { pinX = 2700, pinY = 300, stop = function()
        return sim.objective.holder == e
    end }), "a furious boss should fetch a loose bone")
    expect(not boss.enraged and boss.round == 3 and boss.puff == 1, "retaking the bone should resume the last round")
end)

test("boss: never leaves its arena, launches or stalls over a long fight", function()
    local sim, boss, e = bossSim()
    -- A bark-happy player who wanders over every area and stump.
    local still, lastX = 0, e.x
    for i = 1, 60 * 240 do
        local x = 700 + 1150 * (1 - math.cos(i / 900))
        bossStep(sim, 1 / 60, { pinX = x, pinY = (i % 400 < 200) and 533 or 430, intent = function()
            return { barkHeld = i % 50 < 20, attackPressed = true, aimX = e.x, aimY = e.y }
        end })
        expect(e.alive and e.y > 340 and e.y < 530 and e.x > 40 and e.x < 3200,
            string.format("boss left the arena at (%.0f,%.0f) %s", e.x, e.y, boss:describe()))
        still = math.abs(e.x - lastX) < 1 and boss:playerInReach(sim.player) and still + 1 or 0
        lastX = e.x
        expect(still < 60 * 45, "boss stalled: " .. boss:describe())
    end
    expect(boss.crashes > 0, "even an aimless player should see it crash")
end)

-- Leaper: springs at 688/912 (round 1), 1520/1744 (round 2, bell), 2400/2720.
test("bark: a ring still hits something rushing towards you", function()
    for speed = 100, 900, 50 do
        local bark = Bark.new()
        local actor = { id = 1, alive = true, team = "enemy", x = 170, y = 0, vx = 0, vy = 0 }
        bark:emit(0, 0, 0)
        for _ = 1, 30 do
            actor.x = math.max(20, actor.x - speed / 60)
            bark:update(1 / 60, { alive = true, x = 0, y = 0 }, false, { actor })
        end
        expect(actor.barkHitFlash, "missed at speed " .. speed)
    end
end)

test("boss leaper: only a landing on an armed spring tires it", function()
    local sim, boss = bossSim("boss_leaper")
    bossRound(boss, 1, 1000)
    expect(bossStep(sim, 8, { pinX = 800, pinY = 440, stop = isState("BRAKE") }), "it should leap and land")
    expect(boss.puff == boss:maxPuff() and boss.crashes == 0, "bare ground should cost it nothing: " .. boss:describe())

    bossRound(boss, 1, 1000)
    expect(bossStep(sim, 8, { pinX = 688, pinY = 440, stop = isState("DIZZY") }), "a spring should fling it")
    expect(boss.puff == boss:maxPuff() - 1, "being flung should cost one puff")

    bossRound(boss, 2, 1300)
    expect(bossStep(sim, 8, { pinX = 1520, pinY = 440, stop = isState("BRAKE") }), "springs should be off in round 2")
    expect(boss.puff == boss:maxPuff(), "a dead spring should cost nothing")
    bossRound(boss, 2, 1300)
    expect(bossStep(sim, 8, { pinX = 1520, pinY = 440, stop = isState("DIZZY"), intent = function()
        if boss.state == "LEAP" and boss.timer < 0.05 then
            sim.hazards:setChannelPulse("A", 1.6) -- what shooting the bell does
        end
    end }), "arming the spring mid-leap should catch it")
end)

test("boss leaper: in round 3 it lands short of springs, but a bark or the toy fixes that", function()
    local sim, boss = bossSim("boss_leaper")
    bossRound(boss, 3, 2650)
    expect(not bossStep(sim, 8, { pinX = 2400, pinY = 440, stop = isState("DIZZY") }), "it should avoid armed springs")
    expect(boss.puff == boss:maxPuff(), "avoiding should cost nothing")

    sim, boss = bossSim("boss_leaper")
    bossRound(boss, 3, 2650)
    expect(bossStep(sim, 8, { pinX = 2300, stop = isState("DIZZY"), intent = function()
        return { barkHeld = boss.state == "WINDUP" or (boss.state == "LEAP" and boss.timer < 0.4) }
    end }), "a bark mid-leap should drop it on the spring")

    -- A quick tap works from either side of the spring, at any point in the rise.
    for _, x in ipairs({ 2270, 2300, 2500, 2530 }) do
        for _, at in ipairs({ 0.1, 0.3, 0.5 }) do
            sim, boss = bossSim("boss_leaper")
            bossRound(boss, 3, 2700)
            expect(bossStep(sim, 8, { pinX = x, stop = isState("DIZZY"), intent = function()
                return { barkHeld = boss.state == "LEAP" and boss.timer >= at and boss.timer < at + 0.03 }
            end }), string.format("a tap %.1fs into the leap from x=%d should work", at, x))
        end
    end

    sim, boss = bossSim("boss_leaper")
    bossRound(boss, 3, 2650)
    local thrown = false
    expect(bossStep(sim, 8, { pinX = 2200, stop = isState("DIZZY"), intent = function()
        local throw = not thrown
        thrown = true
        return { lurePressed = throw, aimX = 2400, aimY = 533 }
    end }), "the toy on a spring should tempt it onto it")
end)

-- Burrower: holes at tx 20/32, 45/58, 71/79/87.
test("boss burrower: shutting the lid after it commits tires it, shutting early does not", function()
    local sim, boss, e = bossSim("boss_burrower")
    bossRound(boss, 1, 800)
    Combat.applyDamage(e, 22, 1, 0, 0)
    expect(e.burrowed and boss.puff == boss:maxPuff(), "it should start underground")
    expect(bossStep(sim, 8, { pinX = 624, pinY = 440, stop = isState("BRAKE") }), "an open hole should let it out")
    expect(boss.puff == boss:maxPuff() and not e.burrowed, "erupting should cost nothing")

    bossRound(boss, 1, 800)
    expect(bossStep(sim, 8, { pinX = 640, pinY = 440, stop = isState("WINDUP") }), "it should rumble")
    local hole = boss.hole
    sim.hazards:setChannelPulse(hole.channel, 1.1)
    bossStep(sim, 2, { pinX = 640, pinY = 440, stop = isState("DIZZY") })
    expect(boss.state == "DIZZY" and boss.puff == boss:maxPuff() - 1, "a shut lid should bonk it: " .. boss:describe())

    bossRound(boss, 1, 800)
    sim.hazards:setChannelPulse(hole.channel, 4)
    expect(bossStep(sim, 8, { pinX = 640, pinY = 440, stop = isState("WINDUP") }), "it should rumble again")
    expect(boss.hole ~= hole, "a lid shut beforehand should send it to another hole")
end)

test("boss burrower: it feints once in round 2 and strikes twice in round 3", function()
    local function rumbles(round, x)
        local sim, boss = bossSim("boss_burrower")
        bossRound(boss, round, x)
        local holes, prev = {}, boss.state
        bossStep(sim, 8, { pinX = x, pinY = 440, stop = function()
            if boss.state == "WINDUP" and prev ~= "WINDUP" then
                holes[#holes + 1] = boss.hole
                expect(boss.windupTime >= 0.6, "every rumble needs a fair warning")
            end
            local ended = prev == "BRAKE" and boss.state == "PROWL" and not boss.second
            prev = boss.state
            return ended
        end })
        return holes, boss
    end
    local feint = rumbles(2, 1500)
    expect(#feint == 2 and feint[1] ~= feint[2], "round 2 should rumble at one hole, then use another")
    local double = rumbles(3, 2500)
    expect(#double == 2 and double[1] ~= double[2], "round 3 should erupt from two different holes")
end)

test("boss burrower: it cannot be hit while underground", function()
    local sim, boss, e = bossSim("boss_burrower")
    bossRound(boss, 1, 800)
    local hits = 0
    e.onDamaged = function() hits = hits + 1 end
    sim.player.x, sim.player.y = e.x - 60, e.y
    bossStep(sim, 0.6, { pinX = e.x - 60, pinY = e.y, intent = function()
        return { attackPressed = true, aimX = e.x, aimY = e.y }
    end })
    expect(e.burrowed and hits == 0, "shots should pass over it")
end)

-- Swooper: one hedgehog per area, enemies[2..4].
test("boss swooper: it only crashes when a creature is in its lane", function()
    local sim, boss = bossSim("boss_swooper")
    local hog = sim.enemies[2]
    local function hold(x)
        return function()
            hog.x, hog.vx = x, 0
        end
    end
    bossRound(boss, 1, 1000)
    expect(bossStep(sim, 10, { pinX = 700, intent = hold(1130), stop = isState("BRAKE") }), "an empty lane is a miss")
    expect(boss.puff == boss:maxPuff(), "a miss should cost nothing")
    bossRound(boss, 1, 1000)
    expect(bossStep(sim, 10, { pinX = 700, intent = hold(760), stop = isState("DIZZY") }), "a hedgehog should knock it down")
    expect(boss.puff == boss:maxPuff() - 1, "a tangle should cost one puff")
end)

test("boss swooper: jumping as it marks its lane does not lift the lane off the ground", function()
    local sim, boss = bossSim("boss_swooper")
    bossRound(boss, 1, 1000)
    expect(bossStep(sim, 10, { pinX = 700, pinY = 440, stop = isState("WINDUP") }), "it should mark a lane")
    expect(math.abs(boss.laneY + sim.enemies[1].halfH - 544) < 2, "the lane should skim the floor")
end)

test("boss swooper: from round 2 it looks first, so the creature must arrive late", function()
    local sim, boss = bossSim("boss_swooper")
    local hog = sim.enemies[3]
    bossRound(boss, 2, 1800)
    expect(not bossStep(sim, 10, { pinX = 1600, intent = function()
        hog.x = 1660
    end, stop = function()
        return boss.state == "DIVE" and boss.move == "swoop"
    end }), "it should not commit a swoop to a blocked lane")
    expect(bossStep(sim, 10, { pinX = 1600, stop = isState("DIZZY"), intent = function()
        local committed = boss.state == "WINDUP" or boss.state == "DIVE" or boss.state == "CHARGE"
        hog.x = committed and 1660 or 2020
    end }), "a creature that arrives after the lane is marked should knock it down")
end)

test("boss swooper: hedgehogs ignore the bone and cannot be shot out of the fight", function()
    local sim, boss = bossSim("boss_swooper")
    local hog = sim.enemies[2]
    sim.objective:_onDamaged(sim.enemies[1])
    expect(sim.objective.state == "carried", "the boss should keep its grip")
    for _ = 1, 200 do
        Combat.applyDamage(hog, 22, 1, 0, 0)
        boss:helpers(sim.enemies)
    end
    expect(hog.alive and hog.ignoresBone, "hedgehogs should survive and leave the bone alone")
    expect(sim.enemies[2].team == "enemy", "hedgehogs should stay enemies")
end)

test("boss: every kind can be netted once worn out, breaks free and recovers with the bone", function()
    local trigger = { boss_charger = "A", boss_leaper = "D", boss_burrower = "D", boss_swooper = "A" }
    for id, channel in pairs(trigger) do
        local sim, boss, e = bossSim(id)
        bossRound(boss, 3, 3088)
        sim.hazards:setChannelPulse(channel, 0.5)
        bossStep(sim, 0.3, { pinX = 2600 })
        expect(not e.captured, id .. ": a healthy boss should rip through the net")
        bossStep(sim, 0.5, { pinX = 2600 })

        if e.burrowed then
            boss:surface(3088)
        end
        e.x, e.y = 3088, boss.floorY and boss.floorY - 90 or e.y
        boss.puff, boss.restTime = 0, 0
        boss:setState("WORN")
        bossStep(sim, 0.2, { pinX = 2600 })
        sim.hazards:setChannelPulse(channel, 3)
        bossStep(sim, 0.2, { pinX = 2600 })
        expect(e.captured and sim.objective.state == "loose", id .. ": the net should hold it and free the bone")
        sim.objective.bone.x = 2800
        bossStep(sim, 3.2, { pinX = 2400, pinY = 200 })
        expect(not e.captured and boss.enraged, id .. ": it should break free, furious")
        expect(bossStep(sim, 20, { pinX = 2400, pinY = 200, stop = function()
            return sim.objective.holder == e
        end }), id .. ": it should fetch the loose bone")
        expect(boss.puff == 1 and boss.round == 3 and not boss.enraged, id .. ": one puff left, last round")
        expect(bossStep(sim, 12, { pinX = 2500, stop = function()
            return boss.state == "WINDUP" or boss.state == "BRAKE" -- the Swooper may look and think better of it
        end }), id .. ": the fight should resume")
    end
end)

test("boss: the new kinds never leave the arena or stall over a long fight", function()
    for _, id in ipairs({ "boss_leaper", "boss_burrower", "boss_swooper" }) do
        local sim, boss, e = bossSim(id)
        local still, last = 0, nil
        for i = 1, 60 * 150 do
            local x = 700 + 1150 * (1 - math.cos(i / 900))
            bossStep(sim, 1 / 60, { pinX = x, pinY = (i % 400 < 200) and 533 or 430, intent = function()
                return { barkHeld = i % 50 < 20, attackPressed = true, aimX = e.x, aimY = e.y }
            end })
            expect(e.alive and e.y > 0 and e.y < 545 and e.x > 40 and e.x < 3200,
                string.format("%s left the arena at (%.0f,%.0f) %s", id, e.x, e.y, boss:describe()))
            still = boss.state == last and boss:playerInReach(sim.player) and still + 1 or 0
            last = boss.state
            expect(still < 60 * 60, id .. " stalled: " .. boss:describe())
        end
    end
end)

local BOSS_IDS = { "boss_charger", "boss_leaper", "boss_burrower", "boss_swooper" }

test("boss: each round opens with its signature, soon shows every attack, and never drops the signature", function()
    for _, id in ipairs(BOSS_IDS) do
        local _, boss = bossSim(id)
        for round, r in ipairs(boss.def.rounds) do
            boss.round, boss.bagKey, boss.move = round, nil, nil
            local seen, sinceSignature = {}, 0
            for i = 1, 200 do
                local move, opener = boss:drawMove()
                boss.move = move
                expect((i == 1) == opener, id .. ": only the first is the opener")
                if i == 1 then
                    expect(move == r.moves[1], id .. ": a round should open with its signature")
                elseif i == 2 then
                    expect(move ~= r.moves[1], id .. ": something special should come second")
                end
                if i <= #r.moves then
                    seen[move] = true
                end
                sinceSignature = move == r.moves[1] and 0 or sinceSignature + 1
                expect(sinceSignature <= 4, id .. ": the way to tire it must keep coming round")
            end
            for _, move in ipairs(r.moves) do
                expect(seen[move], string.format("%s round %d never showed %s", id, round, move))
            end
        end
    end
end)

test("boss: fights speed up within and between rounds, but every wind-up stays readable", function()
    for _, id in ipairs(BOSS_IDS) do
        local _, boss = bossSim(id)
        local last = math.huge
        for round, r in ipairs(boss.def.rounds) do
            boss.round, boss.puff = round, r.puff
            local fresh = boss:pace(r.prowlTime)
            boss.puff = 1
            local tired = boss:pace(r.prowlTime)
            expect(tired < fresh and fresh < last, id .. ": pauses should shrink as the stage goes on")
            last = fresh
            expect(boss:windup(r.windup) >= 0.6 and boss:windup(r.secondWindup or 0.6) >= 0.6, id .. ": wind-up too short")
        end
        boss.enraged, boss.chaseTime = true, 0
        local first = boss:pace(1)
        boss.chaseTime = 60
        expect(boss:pace(1) < first and boss:windup(boss.def.enraged.windup) >= 0.6, id .. ": the chase should heat up")
    end
end)

-- Makes the next attack a given one.
local function forceMove(boss, move)
    boss.bagKey = boss.round
    boss.bag = { move }
end

test("boss: shockwaves hit a player on the ground once and miss one in the air", function()
    for _, case in ipairs({ { "boss_charger", 1, "stomp", 700, 860 }, { "boss_leaper", 2, "high", 1500, 1640 },
        { "boss_burrower", 2, "quake", 1600, 1650 } }) do
        local id, round, move, bossX, x = case[1], case[2], case[3], case[4], case[5]
        for _, y in ipairs({ 533, 470 }) do
            local sim, boss = bossSim(id)
            bossRound(boss, round, bossX)
            forceMove(boss, move)
            local waves = false
            bossStep(sim, 8, { pinX = x, pinY = y, stop = function()
                waves = waves or #boss.waves > 0
                return waves
            end })
            expect(waves, id .. ": " .. move .. " should send out shockwaves")
            local before = sim.player.hp
            sim.player.x, sim.player.y = boss.waves[2].x + 60, y
            local wave = boss.waves[2]
            for _ = 1, 40 do
                boss:updateWaves(1 / 60, sim.player, sim.tilemap)
            end
            expect((wave.hit == true) == (y == 533), string.format("%s: wave against a player at y=%d", id, y))
            local lost = before - sim.player.hp
            expect(lost == (y == 533 and boss.def.wave.damage or 0), id .. ": a wave should hurt once, lost " .. lost)
        end
    end
end)

test("boss charger: a lunge stops short, then the real charge follows with a full wind-up", function()
    local sim, boss, e = bossSim()
    bossRound(boss, 2, 1700)
    forceMove(boss, "lunge")
    expect(bossStep(sim, 8, { pinX = 1400, stop = isState("BRAKE") }), "it should lunge")
    expect(math.abs(e.x - boss.chargeStartX) < 160 and boss.crashes == 0, "the false start should stop short")
    expect(bossStep(sim, 2, { pinX = 1400, stop = isState("WINDUP") }) and boss.move == "charge", "the real one should follow")
    expect(boss.windupTime >= 0.6, "with a fair warning")
end)

test("boss charger: every attack needs its own dodge and timing", function()
    -- The player starts 200px away and moves freely. `act` gets the time since
    -- the tell began and returns an intent. Returns when they were hit, or nil.
    local function hitAt(move, act)
        local sim, boss, e = bossSim()
        local p = sim.player
        bossRound(boss, 2, 1530)
        p.x, p.y = 1730, 533
        forceMove(boss, move)
        boss.wait = 0
        local began
        for _ = 1, 60 * 7 do
            if boss.state == "WINDUP" or boss.state == "STALK" then
                began = began or sim.elapsed
            end
            local since = began and sim.elapsed - began or -1
            sim:step(1 / 60, act(since, p, e))
            if p.hp < p.maxHp then
                return sim.elapsed - began
            elseif began and (boss.state == "PROWL" or boss.state == "DIZZY") then
                return nil
            end
        end
    end
    local function jumps(...)
        local times = { ... }
        return function(t)
            for _, at in ipairs(times) do
                if t >= at and t < at + 0.35 then
                    return { jumpHeld = true, jumpPressed = t < at + 0.02 }
                end
            end
            return {}
        end
    end
    local function run(dir, from)
        return function(t)
            return { moveX = t >= from and dir or 0 }
        end
    end

    local still = {}
    for _, move in ipairs({ "charge", "lunge", "stomp", "gore", "pounce" }) do
        still[move] = hitAt(move, jumps())
        expect(still[move], move .. " should punish standing still")
    end
    expect(still.lunge - still.charge > 0.6, "a lunge should land well after a charge would")

    -- When does one jump work, if ever?
    local works = {}
    for i = 0, 24 do
        for move in pairs(still) do
            works[move] = works[move] or {}
            if not hitAt(move, jumps(i * 0.1)) then
                table.insert(works[move], i * 0.1)
            end
        end
    end
    expect(#works.charge > 0 and #works.lunge > 0, "charges should be jumpable")
    expect(works.lunge[1] > works.charge[#works.charge], "jumping a lunge like a charge should be too early")
    for _, move in ipairs({ "stomp", "gore", "pounce" }) do
        expect(#works[move] == 0, "one jump should not beat a " .. move)
    end

    expect(not hitAt("stomp", jumps(still.stomp - 0.15, still.stomp + 0.8)), "jumping on the beat should beat a stomp")
    expect(not hitAt("gore", run(1, 0.6)), "backing off should beat a swipe")
    expect(not hitAt("gore", run(-1, 0.4)), "slipping behind should beat a swipe")
    expect(not hitAt("pounce", run(-1, 0.6)), "running underneath should beat a pounce")
    expect(hitAt("charge", run(-1, 0.6)), "but running at a charge should not")
end)

test("boss: the other kinds' attacks each need their own dodge and timing too", function()
    -- Plays one attack against a free-moving player. `act` gets the time since the
    -- tell began and returns an intent. Returns when they were hit, or nil.
    local START = {
        boss_leaper = { boss = 1290, leap = 1490, skip = 1490, high = 1490, tongue = 1490 },
        boss_burrower = { boss = 1600, hole = 1430, ambush = 1260, quake = 1640, rocks = 1640 },
        boss_swooper = { boss = 1000, swoop = 760, drop = 760, feathers = 760, loop = 760 },
    }
    local function hitAt(id, move, act)
        local sim, boss, e = bossSim(id)
        local p = sim.player
        for i = 2, #sim.enemies do
            sim.enemies[i].alive = false
        end
        bossRound(boss, id == "boss_swooper" and 1 or 2, START[id].boss)
        p.x, p.y = START[id][move], 533
        boss.wait = 0.3
        local began, quiet = nil, 0
        for _ = 1, 60 * 9 do
            forceMove(boss, move)
            boss.chain, boss.feints, boss.specials = 0, 0, 0
            if boss.state == "WINDUP" then
                began = began or sim.elapsed
            end
            sim:step(1 / 60, act(began and sim.elapsed - began or -1))
            if p.hp < p.maxHp then
                return sim.elapsed
            elseif began and boss.state == "PROWL" and #boss.rocks == 0 then
                boss.wait = 99
                quiet = quiet + 1
                if quiet > 75 then
                    return nil -- long enough for waves and feathers to pass
                end
            end
        end
        expect(began, id .. ": never saw a " .. move)
    end
    local function jump(at)
        return function(t)
            return { jumpHeld = t >= at and t < at + 0.35, jumpPressed = t >= at and t < at + 0.02 }
        end
    end
    local function run(from, seconds)
        return function(t)
            return { moveX = t >= from and t < from + (seconds or 99) and 1 or 0 }
        end
    end
    -- Clear the landing spot, then jump the shockwaves.
    local function dashThenJump(from)
        local dash, hop = run(from, 0.6), jump(from + 0.62)
        return function(t)
            local intent = hop(t)
            intent.moveX = dash(t).moveX
            return intent
        end
    end
    local STEP, DASH = 0.18, 0.6
    local cases = {
        -- { boss, attack, what beats it, what beats another attack but not this one }
        { "boss_leaper", "leap", run(0.7, DASH), jump(0.45) },
        { "boss_leaper", "skip", run(0.2), run(0.7, DASH) },
        { "boss_leaper", "high", dashThenJump(1.1), run(0.7, DASH) },
        { "boss_leaper", "tongue", jump(0.45), run(0) },
        { "boss_burrower", "hole", run(0.2, DASH), jump(0.8) },
        { "boss_burrower", "ambush", run(0.2), run(0.2, DASH) },
        { "boss_burrower", "quake", jump(0.8), run(0.2) },
        { "boss_burrower", "rocks", run(1.2, STEP), jump(0.8) },
        { "boss_swooper", "swoop", jump(1.5), run(0.6, STEP) },
        { "boss_swooper", "drop", run(0.6, STEP), jump(1.5) },
        { "boss_swooper", "feathers", run(1.0), run(0.6, STEP) },
        { "boss_swooper", "loop", jump(3.1), jump(1.5) },
    }
    for _, c in ipairs(cases) do
        local id, move, right, wrong = c[1], c[2], c[3], c[4]
        local name = id .. " " .. move
        expect(hitAt(id, move, run(99)), name .. " should punish standing still")
        expect(not hitAt(id, move, right), name .. " should lose to its own dodge")
        expect(hitAt(id, move, wrong), name .. " should beat another attack's dodge")
    end
end)

test("boss leaper: a stump blocks its tongue", function()
    local function lashed(px, bx)
        local sim, boss = bossSim("boss_leaper")
        bossRound(boss, 1, bx)
        sim.player.x, sim.player.y = px, 533
        boss.tilemap, boss.dir = sim.tilemap, -1
        boss:lash(sim.player)
        return sim.player.hp < sim.player.maxHp
    end
    -- The first stump covers x 384 to 448.
    expect(lashed(500, 640), "the tongue should reach along open ground")
    expect(not lashed(340, 640), "but not through a stump")
end)

test("boss: a hint stays up until its attack is over", function()
    local sim, boss = bossSim("boss_swooper")
    boss.move = "feathers"
    boss:setState("VOLLEY")
    expect(boss:hint() == boss.MOVE_HINTS.feathers, "feathers in the air still need their hint")
    boss:setState("PROWL")
    expect(boss:hint() == boss:roundHint(), "then the round's own hint returns")
    sim, boss = bossSim("boss_burrower")
    boss.move = "rocks"
    boss:setState("BRAKE")
    boss.rocks = { { x = 0, t = 0 } }
    expect(boss:hint() == boss.MOVE_HINTS.rocks, "so do falling rocks")
end)

test("boss leaper: a spring still catches every kind of leap", function()
    for _, move in ipairs({ "leap", "skip", "high" }) do
        local sim, boss = bossSim("boss_leaper")
        bossRound(boss, 1, 820)
        forceMove(boss, move)
        expect(bossStep(sim, 8, { pinX = 688, pinY = 440, stop = isState("DIZZY") }), "a spring should catch a " .. move)
    end
end)

test("boss burrower: a shut lid stops a quake and a rockfall as well", function()
    for _, move in ipairs({ "quake", "rocks" }) do
        local sim, boss = bossSim("boss_burrower")
        bossRound(boss, 3, 2300)
        forceMove(boss, move)
        expect(bossStep(sim, 8, { pinX = 2300, stop = isState("WINDUP") }), "it should rumble")
        sim.hazards:setChannelPulse(boss.hole.channel, 1.5)
        expect(bossStep(sim, 2, { pinX = 2300, stop = isState("DIZZY") }), "the lid should stop a " .. move)
        expect(#boss.waves == 0 and #boss.rocks == 0, "and nothing should come out")
    end
end)

test("boss burrower: an ambush comes up under the player and ignores lids", function()
    local sim, boss, e = bossSim("boss_burrower")
    bossRound(boss, 1, 1000)
    forceMove(boss, "ambush")
    expect(bossStep(sim, 8, { pinX = 624, stop = isState("WINDUP") }), "it should rumble under the player")
    expect(math.abs(boss.targetX - 624) < 8, "right underneath")
    sim.hazards:setChannelPulse("A", 3)
    expect(bossStep(sim, 2, { pinX = 624, stop = isState("BRAKE") }), "a lid should not stop it")
    expect(boss.crashes == 0 and not e.burrowed, "and it should be out in the open")
end)

test("boss swooper: a drop fixes its spot in time to step aside, and a hedgehog under it knocks it out", function()
    for _, hogX in ipairs({ 1000, 640 }) do
        local sim, boss = bossSim("boss_swooper")
        local hog = sim.enemies[2]
        bossRound(boss, 1, 800)
        forceMove(boss, "drop")
        local hold = function() hog.x = hogX end
        expect(bossStep(sim, 8, { pinX = 640, intent = hold, stop = isState("WINDUP") }), "it should line up a drop")
        bossStep(sim, 2, { pinX = 640, intent = hold, stop = function()
            return boss.windupTime - boss.timer < 0.44
        end })
        local spot = boss.dropX
        local hp = sim.player.maxHp
        bossStep(sim, 2, { pinX = 760, intent = function()
            hold()
            hp = math.min(hp, sim.player.hp)
        end, stop = function()
            return boss.state == "BRAKE" or boss.state == "DIZZY"
        end })
        expect(boss.dropX == spot and math.abs(spot - 640) < 8, "the spot should be fixed once marked")
        expect(boss.state == (hogX == 640 and "DIZZY" or "BRAKE"), "hedgehog at " .. hogX .. ": " .. boss:describe())
        expect(hp > sim.player.maxHp - 20, "stepping aside should be enough")
    end
end)

test("boss: an imperfect player can still win", function()
    -- Late jumps and slow bone pickup; only hedgehogs use the random seed.
    local BossBot = require("src.boss_bot")
    for _, v in ipairs({
        { "boss_charger", { lead = 0.22 } }, { "boss_charger", { lead = 0.38 } },
        { "boss_charger", { dawdle = 1.5 } }, { "boss_charger", { lead = 0.24, dawdle = 1.0 } },
        { "boss_leaper", { dawdle = 1.0 } }, { "boss_burrower", { dawdle = 1.0 } },
        { "boss_swooper", {}, 1 }, { "boss_swooper", {}, 4 }, { "boss_swooper", { lead = 0.25, dawdle = 1.0 }, 2 },
    }) do
        local sim = bossSim(v[1], v[3])
        local bot = BossBot.new(sim, sim.enemies[1].boss, v[2])
        while sim.elapsed < 150 and sim.player.alive and not sim.objective:isWon() do
            sim:step(1 / 60, bot:update(1 / 60))
        end
        print(string.format("  BOSS %s lead=%.2f dawdle=%.1f won=%s t=%.1fs hp=%d", v[1], v[2].lead or 0.30, v[2].dawdle or 0,
            tostring(sim.objective:isWon()), sim.elapsed, sim.player.hp))
        expect(sim.objective:isWon(), v[1] .. " variant should win")
    end
end)

test("boss: spawn settings survive a save and load", function()
    local setup = Setup.new()
    setup:fromData(Levels.builtinData("boss_charger"))
    local again = Setup.new()
    again:fromData(setup:toData())
    local b = again.enemySpawns[1].boss
    expect(b and b.id == "charger" and #b.areas == 3 and b.lair == 97, "boss settings should round-trip")
    expect(b.areas[2].tx1 == 39 and b.areas[2].tx2 == 64, "boss areas should round-trip")
    setup:fromData(Levels.builtinData("boss_burrower"))
    again:fromData(setup:toData())
    b = again.enemySpawns[1].boss
    expect(#b.holes == 7 and b.holes[7].tx == 87 and b.holes[7].channel == "C", "holes should round-trip")
    setup:fromData(Levels.builtinData("boss_swooper"))
    again:fromData(setup:toData())
    expect(again.enemySpawns[2].ignoresBone and not again.enemySpawns[1].ignoresBone, "helpers should round-trip")
    setup:fromData(Levels.builtinData("strategy_heel"))
    expect(setup.enemySpawns[1].boss == nil, "ordinary enemies should not become bosses")
end)

---------------------------------------------------------------------------
-- Chase levels

local function chaseSim()
    love.math.setRandomSeed(1)
    return Sim.new(Levels.builtinData("escape_hellhound"))
end

-- Autoplay with interference: opts.fumbleX burns the player there once,
-- opts.pauseX makes it freeze for opts.pause seconds.
local function chaseRun(opts)
    local sim = chaseSim()
    local bot = Playtest.newBot(sim)
    local paused, burnt = 0, false
    while sim.elapsed < 60 and sim.player.alive and not sim.objective:isWon() do
        local intent = bot:update(1 / 60)
        if opts.pauseX and sim.player.x >= opts.pauseX and paused < opts.pause then
            paused = paused + 1 / 60
            intent = {}
        end
        if opts.fumbleX and not burnt and sim.player.x >= opts.fumbleX then
            burnt = true
            Combat.applyDamage(sim.player, 15, 0, -1, 0)
            expect(sim.objective.state == "loose", "a burn should fumble the bone")
        end
        sim:step(1 / 60, intent)
    end
    return sim
end

-- A small flat room for trying one hazard or platform at a time.
local function flatRoom(hazards, platforms, chase)
    local rows = { string.rep("#", 40) }
    for i = 2, 14 do rows[i] = "#" .. string.rep(".", 38) .. "#" end
    rows[15], rows[16] = string.rep("#", 40), string.rep("#", 40)
    return Sim.new({
        playerSpawn = { archetype = "walk_jump_ranged", tx = 10, ty = 14 },
        enemySpawns = {}, tileLayout = rows, platforms = platforms or {}, hazards = hazards or {}, decor = {},
        objective = { enabled = true, startWithPlayer = true, doghouse = { tx = 38, ty = 14 } },
        chase = chase,
    })
end

test("chase: the demon catches an idle player and only then ends the run", function()
    local sim = chaseSim()
    for _ = 1, 60 do sim:step(1 / 60, {}) end
    expect(sim.player.alive and sim.chase.speed == 0, "the demon should wait at the start")
    for _ = 1, 60 * 8 do sim:step(1 / 60, {}) end
    expect(not sim.player.alive and sim.chase.caught == "player", "an idle player should be caught")
    expect(not sim.objective:isWon(), "being caught is not a win")
end)

test("chase: a loose bone the demon reaches ends the run", function()
    local sim = chaseSim()
    sim.objective:dropFrom(sim.player)
    for _ = 1, 60 do sim:step(1 / 60, {}) end
    sim.player.x = 1500
    sim.objective.pickupTimer = 60
    for _ = 1, 60 * 8 do
        if sim.chase.caught then break end
        sim:step(1 / 60, {})
    end
    expect(sim.chase.caught == "bone" and not sim.player.alive, "losing the bone should lose the run")
end)

test("chase: a bone fumbled anywhere lands ahead on safe ground", function()
    local sim = chaseSim()
    local ts = Tilemap.TILE_SIZE
    for tx = 8, 225 do
        local x = (tx - 0.5) * ts
        local spot = sim.chase:landingSpot(x)
        expect(spot.x >= x + 3 * ts and spot.x < x + 26 * ts, "should land ahead, not far away: from column " .. tx)
        expect(not sim.hazards:isHotOrMoving(spot.x, spot.y, 7, 6), "should land clear of hazards: from column " .. tx)
        expect(Collision.overlapsSolid(sim.tilemap, spot.x, spot.y + 2, 7, 7)
            and not Collision.overlapsSolid(sim.tilemap, spot.x, spot.y - 1, 7, 7), "should rest on the ground: from column " .. tx)
    end
    sim.objective:dropFrom(sim.player)
    local f = sim.objective.flight
    local tx, ty = f.x, f.y
    for _ = 1, 60 do sim:step(1 / 60, {}) end
    local b = sim.objective.bone
    expect(b and math.abs(b.x - tx) < 1 and math.abs(b.y - ty) < 2, "the bone should settle on its landing spot")
end)

test("chase: a crumbling platform falls once stood on, and reset restores it", function()
    local sim = flatRoom({}, { { kind = "crumble", x = 304, y = 300, w = 64, h = 12 } })
    local p, plat = sim.player, sim.platforms.list[1]
    for _ = 1, 60 do sim:step(1 / 60, {}) end
    expect(plat.y == 300, "it should hold until someone stands on it")
    p.x, p.y, p.vy = 304, 280, 0
    for _ = 1, 15 do sim:step(1 / 60, {}) end
    expect(p.standingPlatform == plat and plat.y == 300, "it should shake before it falls")
    for _ = 1, 60 do sim:step(1 / 60, {}) end
    expect(plat.y > 500, "it should have fallen")
    sim.platforms:reset()
    expect(plat.y == 300 and not plat.ridden, "reset should restore it")
end)

test("chase: a rising shifter lifts its rider and a falling one never crushes", function()
    -- Rises out of the floor under the player.
    local sim = flatRoom({ { kind = "shifter", x = 304, y = 480, w = 96, h = 64, dx = 0, dy = -64, time = 0.5, triggerX = 0 } })
    for _ = 1, 90 do
        sim:step(1 / 60, {})
        expect(math.abs(sim.player.x - 304) < 1, "the rider should not be shoved off")
    end
    expect(math.abs(sim.player.y + sim.player.halfH - 384) < 3, "the rider should end on top")
    -- Comes down on the player's head and waits there.
    sim = flatRoom({ { kind = "shifter", x = 304, y = 300, w = 96, h = 64, dx = 0, dy = 116, time = 0.5, triggerX = 0 } })
    local h = sim.hazards.list[1]
    for _ = 1, 120 do sim:step(1 / 60, {}) end
    expect(sim.player.alive and h.progress < 1, "it should stop above the player")
    expect(h.y + h.h * 0.5 <= sim.player.y - sim.player.halfH + 0.01, "it should not overlap the player")
    for _ = 1, 60 do sim:step(1 / 60, { moveX = 1 }) end
    expect(h.progress == 1, "it should finish once the player leaves")
end)

test("chase: lava burns and throws the player out", function()
    local sim = flatRoom({ { kind = "lava", x = 304, y = 440, w = 128, h = 16 } })
    local p, hp = sim.player, sim.player.hp
    sim:step(1 / 60, {})
    expect(p.hp == hp - 15 and p.vy < -400 and p.airJumpsLeft == 1, "lava should burn, launch and restore the air jump")
end)

test("chase: the slow ferry carries a rider safely over the lava", function()
    local sim = chaseSim()
    sim.chase.delay = 1000
    local ferry
    for _, p in ipairs(sim.platforms.list) do
        if p.kind == "glide" then ferry = p end
    end
    sim:step(1 / 60, {})
    sim.player.x, sim.player.y, sim.player.vy = ferry.x, ferry.y - 20, 0
    local hp = sim.player.hp
    for _ = 1, 60 * 6 do sim:step(1 / 60, {}) end
    expect(sim.player.standingPlatform == ferry and sim.player.hp == hp, "a full crossing should not burn")
end)

test("chase: the demon eats the map behind it, but a new run starts whole", function()
    local sim = chaseSim()
    for _ = 1, 60 * 6 do sim:step(1 / 60, { moveX = 1 }) end
    expect(sim.tilemap:getTileId(3, 17) == 0, "ground behind the demon should be gone")
    expect(sim.setup.tileLayout[17]:sub(3, 3) == "#", "the level itself must not change")
    expect(chaseSim().tilemap:getTileId(3, 17) == 1, "a restart should bring the ground back")
end)

test("chase: settings and new level pieces round-trip", function()
    local a, b = Setup.new(), Setup.new()
    a:fromData(Levels.builtinData("escape_hellhound"))
    b:fromData(a:toData())
    expect(b.chaseConfig.gap == 340 and #b.chaseConfig.sections == 5 and b.chaseConfig.sections[5].tx == 194, "chase settings")
    expect(#b.hazardConfigs == #a.hazardConfigs and #b.platformConfigs == #a.platformConfigs, "piece counts")
    for _, pair in ipairs({ { a.hazardConfigs, b.hazardConfigs }, { a.platformConfigs, b.platformConfigs },
        { a.hazardConfigs, Hazards.new(a.hazardConfigs):toConfigs() },
        { a.platformConfigs, Platforms.new(a.platformConfigs):toConfigs() } }) do
        for i, cfg in ipairs(pair[1]) do
            for k, v in pairs(cfg) do
                expect(pair[2][i][k] == v, ("%s #%d lost %s"):format(cfg.kind, i, k))
            end
        end
    end
    a:fromData(Levels.builtinData("escape_lockdown"))
    expect(a.chaseConfig == nil and Sim.new(Levels.builtinData("escape_lockdown")).chase == nil, "other levels have no demon")
end)

-- An editor on a wide level, with helpers that go through the real mouse input.
local function chaseEditor(tool)
    local Tilemap = require("src.tilemap")
    local setup = Setup.new()
    setup:fromData(Levels.builtinData("escape_hellhound"))
    setup:setTool(tool)
    setup.camX = 3200
    local map = Tilemap.new(setup.tileLayout)
    local ed = { setup = setup }
    function ed.click(rect, button)
        setup:mousepressed(rect.x + rect.w / 2, rect.y + rect.h / 2, button or 1, map)
        setup:mousereleased(button or 1)
    end
    function ed.drag(x1, y1, x2, y2) -- world coordinates
        setup:mousepressed(x1 - setup.camX, y1 - setup.camY, 1, map)
        setup:mousemoved(x2 - setup.camX, y2 - setup.camY, map)
        setup:mousereleased(1)
    end
    return ed
end

test("chase: the editor adds, edits and deletes lava, fireballs, shifters and crumbling platforms", function()
    local ed = chaseEditor("hazards")
    local setup = ed.setup
    local function onScreen(cfg)
        return cfg.x > setup.camX and cfg.x < setup.camX + Setup.HAZARD_PANEL.x
    end
    local before = #setup.hazardConfigs
    for _, kind in ipairs({ "lava", "fireball", "shifter" }) do
        ed.click(Setup["HAZARD_BTN_ADD_" .. kind:upper()])
        local cfg = setup:getSelectedHazard()
        expect(#setup.hazardConfigs == before + 1 and cfg.kind == kind, kind .. " is added and selected")
        expect(onScreen(cfg), kind .. " appears in view")
        local norm = Hazards.normalizeConfig(cfg)
        for i, fd in ipairs(Setup.HAZARD_FIELDS[kind]) do
            expect(norm[fd.key] == cfg[fd.key], kind .. " starts with a valid " .. fd.key)
            local old = cfg[fd.key]
            setup.hazardFieldIndex = i
            setup:keypressed("=")
            expect(cfg[fd.key] ~= old, kind .. " field can be edited: " .. fd.key)
        end
        local saved = Setup.new()
        saved:fromData(setup:toData())
        for _, fd in ipairs(Setup.HAZARD_FIELDS[kind]) do
            expect(math.abs(saved.hazardConfigs[before + 1][fd.key] - cfg[fd.key]) < 1e-6, kind .. " saves " .. fd.key)
        end
        setup:keypressed("delete")
        expect(#setup.hazardConfigs == before, kind .. " is deleted")
    end

    setup:setTool("platforms")
    before = #setup.platformConfigs
    ed.click(Setup.PLATFORM_BTN_ADD_CRUMBLE)
    local cfg = setup:getSelectedPlatform()
    expect(#setup.platformConfigs == before + 1 and cfg.kind == "crumble" and onScreen(cfg), "crumble is added in view")
    local w = cfg.w
    setup:keypressed("=")
    expect(cfg.w == w + 4, "crumble width can be edited")
    local saved = Setup.new()
    saved:fromData(setup:toData())
    expect(saved.platformConfigs[before + 1].kind == "crumble" and saved.platformConfigs[before + 1].w == w + 4, "crumble saves")
    ed.click(Setup.PLATFORM_BTN_DELETE)
    expect(#setup.platformConfigs == before, "crumble is deleted")
end)

test("chase: shifter and fireball handles can be dragged on the map", function()
    local ed = chaseEditor("hazards")
    local setup = ed.setup
    setup.hazardConfigs = {}
    setup:addHazard("shifter")
    local s = setup:getSelectedHazard()
    ed.drag(s.x + s.dx, s.y + s.dy, s.x + 80, s.y + 40)
    expect(s.dx == 80 and s.dy == 40, "destination handle")
    ed.drag(s.triggerX, s.y, s.x - 300, s.y)
    expect(s.triggerX == s.x - 300, "trigger handle")
    ed.drag(s.x, s.y, s.x + 64, s.y)
    expect(s.triggerX == s.x - 300 and s.dx == 80, "moving the block takes its trigger along")
    setup.hazardConfigs = {}
    setup:addHazard("fireball")
    local f = setup:getSelectedHazard()
    ed.drag(f.x, f.y - f.rise, f.x, f.y - 100)
    expect(f.rise == 100, "fireball height handle")
end)

test("chase: the editor adds, edits and removes the demon and its speed sections", function()
    local ed = chaseEditor("chase")
    local setup = ed.setup
    ed.click(Setup.CHASE_BTN_TOGGLE)
    expect(setup.chaseConfig == nil and setup:toData().chase == nil, "demon removed")
    ed.click(Setup.CHASE_BTN_TOGGLE)
    expect(setup.chaseConfig.gap == 340 and #setup.chaseConfig.sections == 5, "adding it back restores its settings")

    setup:fromData(Levels.builtinData("escape_lockdown"))
    setup:setTool("chase")
    setup.camX = 0
    ed.click(Setup.CHASE_BTN_TOGGLE)
    local cfg = setup.chaseConfig
    expect(cfg and #cfg.sections == 1, "a new demon has one section")
    for i, fd in ipairs(Setup.CHASE_FIELDS) do
        local old = cfg[fd.key]
        setup.chaseFieldIndex = i
        setup:keypressed("=")
        expect(cfg[fd.key] > old, "demon field can be edited: " .. fd.key)
    end
    setup.chaseFieldIndex = 4
    for _ = 1, 100 do setup:keypressed("=") end
    expect(cfg.maxSpeed >= cfg.minSpeed, "speed limits never cross")

    ed.click(Setup.CHASE_BTN_ADD_SECTION)
    local section = setup:getSelectedSection()
    expect(#cfg.sections == 2 and section == cfg.sections[2], "section added and selected")
    setup:keypressed("=")
    expect(section.speed == 210, "section speed can be edited")
    ed.drag((section.tx - 1) * 32, 300, 9 * 32, 300)
    expect(section.tx == 10, "section dragged to column 10")
    ed.drag(6, 300, 40, 300)
    expect(cfg.startX == 40, "demon start dragged")

    local saved = Setup.new()
    saved:fromData(setup:toData())
    expect(saved.chaseConfig.startX == 40 and saved.chaseConfig.sections[2].tx == 10
        and saved.chaseConfig.sections[2].speed == 210, "demon saves")
    expect(Sim.new(setup:toData()).chase, "the edited level has a demon")

    ed.click({ x = 9 * 32, y = 300, w = 0, h = 0 }, 2)
    expect(#cfg.sections == 1, "right-click removes a section")
    setup.chaseSelected = 1
    setup:keypressed("delete")
    expect(#cfg.sections == 1, "the last section stays")
end)

-- An empty flat level, `cols` wide, open in the editor's boss tool.
local function bossEditor(cols)
    local layout = {}
    for r = 1, 18 do
        layout[r] = (r == 1 or r == 18) and ("#"):rep(cols) or "#" .. ("."):rep(cols - 2) .. "#"
    end
    local data = Levels.builtinData("boss_charger")
    local setup = Setup.new()
    setup:fromData({
        playerSpawn = data.playerSpawn, enemySpawns = {}, tileLayout = layout, platforms = {}, hazards = {}, decor = {},
        objective = { enabled = false, doghouse = data.objective.doghouse },
    })
    setup:setTool("boss")
    local map = require("src.tilemap").new(setup.tileLayout)
    local ed = { setup = setup }
    function ed.click(rect, button)
        setup:mousepressed(rect.x + rect.w / 2, rect.y + rect.h / 2, button or 1, map)
        setup:mousereleased(button or 1)
    end
    function ed.drag(x1, y1, x2, y2)
        setup:mousepressed(x1 - setup.camX, y1 - setup.camY, 1, map)
        setup:mousemoved(x2 - setup.camX, y2 - setup.camY, map)
        setup:mousereleased(1)
    end
    return ed
end
local BOSS_IDS = { "charger", "leaper", "burrower", "swooper" }

test("boss editor: the built-in boss levels pass their own checklist", function()
    for _, id in ipairs(BOSS_IDS) do
        local setup = Setup.new()
        setup:fromData(Levels.builtinData("boss_" .. id))
        expect(#setup:bossChecks() >= 5, id .. " has a checklist")
        for _, c in ipairs(setup:bossChecks()) do
            expect(c.ok, id .. " is missing: " .. c.label)
        end
    end
end)

test("boss editor: each boss added to an empty level and completed there can be beaten", function()
    for _, id in ipairs(BOSS_IDS) do
        local ed = bossEditor(101)
        ed.click(Setup.BOSS_BTN_KIND[id])
        ed.click(Setup.BOSS_BTN_FIX)
        for _, c in ipairs(ed.setup:bossChecks()) do
            expect(c.ok, id .. " still missing: " .. c.label)
        end
        local saved = Setup.new()
        saved:fromData(ed.setup:toData())
        local r = Playtest.run(saved:toData(), { maxTime = 200 })
        print(("  BUILT %-9s won=%s t=%.1fs hp=%d/%d"):format(id, tostring(r.won), r.time, r.hp, r.maxHp))
        expect(r.won, id .. " should be beatable")
    end
end)

test("boss editor: an unfinished arena does not crash the game or the autoplayer", function()
    for _, id in ipairs(BOSS_IDS) do
        for _, cols in ipairs({ 24, 101 }) do
            local ed = bossEditor(cols)
            ed.click(Setup.BOSS_BTN_KIND[id])
            for round = 1, 4 do -- 4 = worn out and limping to a lair without a net
                love.math.setRandomSeed(1)
                local sim = Sim.new(ed.setup:toData())
                local boss = sim.enemies[1].boss
                expect(boss and sim.objective.holder == sim.enemies[1], id .. " holds the bone")
                boss.round = math.min(round, 3)
                boss.puff = boss:maxPuff()
                if round == 4 then
                    boss.restTime = 0
                    boss:setState("WORN")
                end
                local bot = require("src.autoplayer").new(sim)
                for _ = 1, 60 * 12 do
                    sim:step(1 / 60, bot:update(1 / 60))
                end
            end
        end
    end
end)

test("boss editor: hole lids avoid channels that a gate already uses", function()
    local ed = bossEditor(101)
    ed.setup:addHazard("gate") -- channel A
    ed.click(Setup.BOSS_BTN_KIND.burrower)
    ed.click(Setup.BOSS_BTN_FIX)
    for _, h in ipairs(ed.setup:getBoss().boss.holes) do
        expect(h.channel ~= "A" and h.channel ~= "D", "lid shares a channel: " .. h.channel)
    end
end)

test("boss editor: switching, editing, dragging and removing", function()
    local ed = bossEditor(101)
    local setup = ed.setup
    setup:setTool("hazards")
    setup:addHazard("lever")
    setup:setTool("boss")
    ed.click(Setup.BOSS_BTN_KIND.charger)
    ed.click(Setup.BOSS_BTN_KIND.swooper)
    local sp = setup:getBoss()
    expect(#setup.enemySpawns == 1 and sp.boss.id == "swooper" and sp.archetype == "fly_melee", "one boss per level, switched in place")
    setup.selected = 1
    setup:applyArchetypeIndex(1)
    expect(sp.archetype == "fly_melee", "the actor bar cannot change a boss's body")
    ed.click(Setup.BOSS_BTN_KIND.burrower)

    local area = sp.boss.areas[1]
    local from = area.tx1
    local _, plus = Setup.bossFieldButtons(1)
    ed.click(plus)
    expect(area.tx1 == from + 1, "round edge edited with a button")
    ed.drag((area.tx1 - 1) * 32, 100, 9 * 32, 100)
    expect(area.tx1 == 10, "round edge dragged")
    ed.drag(sp.boss.lair * 32 - 16, 100, 90 * 32 - 16, 100)
    expect(sp.boss.lair == 90, "lair dragged")
    setup.camX = 320
    ed.drag(sp.tx * 32 - 16, sp.ty * 32 - 10, 13 * 32 - 16, 17 * 32 - 10)
    expect(sp.tx == 13 and sp.ty == 17, "boss dragged")

    setup.camX = 0
    ed.click(Setup.BOSS_BTN_ADD_HOLE)
    local hole = setup:getSelectedHole()
    expect(hole and hole.channel == "A", "hole added and selected")
    setup.bossFieldIndex = #setup:bossFields()
    setup:keypressed("=")
    expect(hole.channel == "B", "hole channel edited")
    local saved = Setup.new()
    saved:fromData(setup:toData())
    local b = saved:getBoss().boss
    expect(b.areas[1].tx1 == 10 and b.lair == 90 and b.holes[1].channel == "B", "arena saves")
    ed.click({ x = hole.tx * 32 - 16, y = 17 * 32, w = 0, h = 0 }, 2)
    expect(#sp.boss.holes == 0, "right-click removes a hole")

    ed.click(Setup.BOSS_BTN_REMOVE)
    expect(not setup:getBoss() and #setup.hazardConfigs == 1, "boss removed, devices kept")
    ed.click(Setup.BOSS_BTN_KIND.leaper)
    expect(setup:getBoss().boss.lair == 90, "adding a boss again keeps the arena")
end)

-- A quiet Stampede with one creature of our choosing standing at x.
local function stampedeWith(index, x, y)
    love.math.setRandomSeed(1)
    local sim = Sim.new(Levels.builtinData("escape_stampede"))
    for i, e in ipairs(sim.enemies) do
        if i ~= index then e.alive = false end
    end
    local e = sim.enemies[index]
    e.x, e.y = x, y or 500
    return sim, e
end

test("chase: the demon destroys any creature it touches, sturdy or netted", function()
    love.math.setRandomSeed(1)
    local sim = Sim.new(Levels.builtinData("escape_stampede"))
    local guards = 0
    sim.player.x = 3000
    for i, e in ipairs(sim.enemies) do
        if e.guard then guards = guards + 1 end
        e.x = 1000 + i * 4
        e.captured = i % 2 == 0
    end
    expect(guards >= 3, "the level should have sturdy guards")
    sim.chase.x, sim.chase.delay = 1100, 0
    sim.chase:update(1 / 60)
    for _, e in ipairs(sim.enemies) do
        expect(not e.alive, "nothing should survive")
    end
    expect(sim.chase.devoured == #sim.enemies and sim.player.alive, "all eaten, player untouched")
end)

test("chase: a thief the demon eats spits the bone out ahead of the player", function()
    local sim, thief = stampedeWith(1, 700)
    sim.player.x = 900
    sim.objective:attachHolder(thief)
    sim.chase.x, sim.chase.delay = 695, 0
    sim:step(1 / 60, {})
    expect(not thief.alive and not sim.chase.caught, "eating the thief must not end the run")
    expect(sim.objective.state == "loose" and sim.objective.flight.x > sim.player.x + 60, "the bone should land ahead of the player")
    for _ = 1, 50 do sim:step(1 / 60, {}) end
    expect(sim.player.alive and sim.objective.bone, "a bone in the air is out of the demon's reach")
end)

test("chase: creatures steal a loose bone, and hitting the thief shakes it out", function()
    local sim, thief = stampedeWith(1, 400)
    sim.chase.delay = 1000
    sim.objective:dropFrom(sim.player)
    thief.x = sim.objective.flight.x + 30
    for _ = 1, 60 * 4 do
        if sim.objective.holder == thief then break end
        sim:step(1 / 60, {})
    end
    expect(sim.objective.holder == thief, "a creature by the bone should take it")
    Combat.applyDamage(thief, 5, 1, 0, 0)
    expect(sim.objective.state == "loose" and sim.objective.flight, "a hit should fumble it ahead")
end)

test("chase: a bone just picked up cannot be knocked straight out again", function()
    local sim = chaseSim()
    Combat.applyDamage(sim.player, 5, 0, -1, 0)
    expect(sim.objective.state == "loose", "the starting bone has no grip period")
    sim.objective:attachHolder(sim.player)
    Combat.applyDamage(sim.player, 5, 0, -1, 0)
    expect(sim.objective.holder == sim.player, "a fresh grip should hold")
    for _ = 1, 66 do sim:step(1 / 60, {}) end
    Combat.applyDamage(sim.player, 5, 0, -1, 0)
    expect(sim.objective.state == "loose", "the grip should wear off")
end)

test("chase: Stampede is winnable whatever the creatures do", function()
    for _, seed in ipairs({ 777, 50021, 210011 }) do
        local r = Playtest.run(Levels.builtinData("escape_stampede"), { maxTime = 60, seed = seed })
        expect(r.won, "seed " .. seed .. ": " .. table.concat(r.events, "; "))
        expect(r.sim.chase.devoured >= 3, "the demon should eat its share")
    end
end)

test("chase: one fumble in any act is recoverable, freezing is not", function()
    for _, tx in ipairs({ 40, 80, 120, 160, 200 }) do
        expect(chaseRun({ fumbleX = tx * 32 }).objective:isWon(), "should recover from a fumble at column " .. tx)
    end
    for _, tx in ipairs({ 45, 140 }) do
        expect(chaseRun({ pauseX = tx * 32, pause = 3 }).chase.caught, "a 3s freeze should be fatal at column " .. tx)
    end
end)

test("built-in levels are winnable by an automated playthrough", function()
    local entries = Levels.builtinEntries()
    expect(#entries >= 6, "expected all built-in levels")
    local expectedLatched = {
        zoo_features = { "A" },       -- lever opens the first gate
        puzzle_bone_vault = { "A", "B" }, -- lever + bark echo sensor open both vault gates
        puzzle_lockstep = { "A", "B" }, -- ratchet levers swap inverted/normal gates
        puzzle_echo_relay = { "A", "B", "D" }, -- dual bark resonance + attack switch
        escape_lockdown = { "A", "B", "C", "D" }, -- shutter levers seal pursuers behind
        strategy_off_the_post = { "B" }, -- lever arms the holding net
        strategy_fetch_and_run = { "A" }, -- lever opens the gate and arms the escape net
        strategy_bone_bait = { "B" }, -- lever arms the two-channel catch net
        strategy_echo_snare = { "B" }, -- bark ring latches the echo sensor that arms the net
        traversal_spring_circuit = { "A", "B", "C" }, -- all three spring levers must be latched
        strategy_night_watch = { "B" }, -- vault lever arms the watchmen's net
        strategy_catapult_heist = { "B" }, -- lever arms the catapult spring
        showcase_backyard_heist = { "A", "C", "D" }, -- bark bell, shot bell arms the springs, getaway net lever
    }
    local expectedActive = {
        strategy_bait_and_weight = { "A" },
        strategy_heel = { "A" },
        strategy_off_the_post = { "A", "B" },
        strategy_fetch_and_run = { "A" },
        strategy_bone_bait = { "A" }, -- captured guard weighs plate A
        strategy_echo_snare = { "A" }, -- captured guard weighs plate A
        strategy_doorbell = { "A" }, -- relay-lured guard rings pulse plate A from afar
        strategy_night_watch = { "A" }, -- doorbell in; a watchman netted on the inner plate holds it open
        strategy_catapult_heist = { "A" }, -- catapulted guard trapped on the cup plate
        boss_charger = { "A" }, -- timed lever arms the lair net
        boss_leaper = { "A", "D" }, -- round 2 springs, lair net
        boss_burrower = { "A", "B", "D" }, -- lids, lair net
        boss_swooper = { "A" }, -- plate under the lair net
        showcase_backyard_heist = { "B" }, -- the yard dog caged on the cup plate holds the vault door
    }
    local expectedCaptures = {
        strategy_bait_and_weight = 1,
        strategy_heel = 1,
        strategy_off_the_post = 1,
        strategy_fetch_and_run = 2,
        strategy_bone_bait = 1,
        strategy_echo_snare = 1,
        strategy_night_watch = 2, -- both sturdy watchmen netted
        strategy_catapult_heist = 2, -- the cup cage holds the ringer and a catapulted pursuer/thief
        boss_charger = 1, -- the worn-out boss, netted in its lair
        boss_leaper = 1,
        boss_burrower = 1,
        boss_swooper = 1,
        showcase_backyard_heist = 3, -- the yard dog in the cage plus both watchmen in the doorway net
    }
    -- Minimum squeak-toy throws: decoys and remote plate presses.
    local expectedLureUses = {
        escape_forked_yard = 1, -- decoy throw to peel the ground guard away
        strategy_doorbell = 4, -- two-hop lure relay onto the plate to get in, and again to get out
        strategy_night_watch = 3, -- relay in, then bait the netted plate before arming (4 toys: no relay out)
        strategy_catapult_heist = 2, -- catapult the ringer into the cage, then the vault pursuer
        showcase_backyard_heist = 2, -- catapult the yard dog, then net the bone-room watchmen
    }
    local failures = {}
    for _, entry in ipairs(entries) do
        local result = Playtest.run(entry.data, { maxTime = entry.data.autoplayTimeLimit or 60, seed = 12345 })
        local status = result.won and "WON" or (result.defeated and "DEFEATED" or "STUCK")
        local latched = {}
        for _, ch in ipairs({ "A", "B", "C", "D" }) do
            if result.latched and result.latched[ch] then
                latched[#latched + 1] = ch
            end
        end
        local drops = 0
        for _, ev in ipairs(result.events) do
            if ev:find("-> loose", 1, true) then
                drops = drops + 1
            end
        end
        print(string.format("  PLAY %-26s %s t=%5.1fs hp=%3d/%d enemiesLeft=%d latched=[%s] drops=%d captures=%d",
            entry.id, status, result.time, math.ceil(result.hp), result.maxHp,
            result.enemiesAlive, table.concat(latched, ","), drops, result.captures or 0))
        if not result.won then
            failures[#failures + 1] = string.format("%s (%s t=%.1fs events=[%s])",
                entry.id, status, result.time, table.concat(result.events, "; "))
        else
            if result.hp < result.maxHp * 0.20 then
                failures[#failures + 1] = string.format("%s won with too little health (%d/%d)",
                    entry.id, math.ceil(result.hp), result.maxHp)
            end
            local required = expectedLatched[entry.id]
            if required then
                for _, ch in ipairs(required) do
                    if not (result.latched and result.latched[ch]) then
                        failures[#failures + 1] = string.format("%s did not latch required channel %s",
                            entry.id, ch)
                    end
                end
            end
            local requiredActive = expectedActive[entry.id]
            if requiredActive then
                for _, ch in ipairs(requiredActive) do
                    if not (result.activeChannels and result.activeChannels[ch]) then
                        failures[#failures + 1] = string.format("%s did not activate required channel %s",
                            entry.id, ch)
                    end
                end
            end
            local minCaptures = expectedCaptures[entry.id]
            if minCaptures and (result.captures or 0) < minCaptures then
                failures[#failures + 1] = string.format("%s captured %d enemies, expected at least %d",
                    entry.id, result.captures or 0, minCaptures)
            end
            local minLure = expectedLureUses[entry.id]
            if minLure then
                local lure = result.sim and result.sim.lure
                local used = lure and (lure.config.uses - lure.usesLeft) or 0
                if used < minLure then
                    failures[#failures + 1] = string.format("%s used the lure %d times, expected at least %d",
                        entry.id, used, minLure)
                end
            end
        end
    end
    expect(#failures == 0, "playthrough failures: " .. table.concat(failures, " | "))
end)

-- `love tests` runs everything; `love tests <text>` only tests whose name
-- contains the text, `love tests --skip <text>` all the others.
function love.load(arg)
    local skip = arg[1] == "--skip"
    local text = skip and arg[2] or arg[1]
    local passed, failed = 0, 0
    for _, t in ipairs(tests) do
        local selected = not text or (t.name:find(text, 1, true) ~= nil) ~= skip
        local ok, err = true, nil
        if selected then
            ok, err = xpcall(t.fn, debug.traceback)
        end
        if not selected then
            -- filtered out
        elseif ok then
            passed = passed + 1
            print("PASS " .. t.name)
        else
            failed = failed + 1
            print("FAIL " .. t.name .. "\n  " .. tostring(err))
        end
    end
    print(("Tests: %d passed, %d failed"):format(passed, failed))
    love.event.quit(failed > 0 and 1 or 0)
end
