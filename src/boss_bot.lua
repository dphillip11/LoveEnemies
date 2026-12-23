-- Input-driven autoplayer for boss levels. Same surface as the main Bot
-- (update, log, lastMissionKind, lastFocus, device); Autoplayer.new picks it.
local BossBot = {}
BossBot.__index = BossBot

local WALL_GAP = 100  -- where to wait for a charge, measured from the wall behind
local JUMP_LEAD = 0.30 -- jump when a charge is this many seconds away
local BARK_RANGE = 300

-- opts.lead / opts.dawdle make the player clumsier (used by tests).
function BossBot.new(sim, boss, opts)
    opts = opts or {}
    return setmetatable({
        sim = sim, boss = boss, log = {}, lastMissionKind = "boss",
        lead = opts.lead or JUMP_LEAD,
        dawdle = opts.dawdle or 0, -- seconds wasted before fetching the bone
    }, BossBot)
end

function BossBot:note(text)
    if self.lastNote ~= text then
        self.lastNote = text
        self.log[#self.log + 1] = string.format("%.2fs %s", self.sim.elapsed or 0, text)
    end
end

-- Run to x, hopping any stump in the way.
function BossBot:runTo(intent, x)
    local p = self.sim.player
    if math.abs(x - p.x) < 8 then
        return true
    end
    local dir = x > p.x and 1 or -1
    intent.moveX = dir
    if (dir > 0 and p.onWallRight) or (dir < 0 and p.onWallLeft) then
        intent.jumpHeld = true
        intent.jumpPressed = p.onGround
    elseif p.vy < 0 then
        intent.jumpHeld = true
    end
    for _, o in ipairs(self.sim.enemies) do
        local gap = (o.x - p.x) * dir
        if o ~= self.boss.enemy and o.alive and gap > 0 and gap < 75 and (x - o.x) * dir > 0
           and math.abs(o.y - p.y) < 40 then
            intent.jumpPressed, intent.jumpHeld = p.onGround, true -- over a helper
        end
    end
    local spring = p.onGround and self:find("bounce", nil, p.x + dir * 60)
    if spring and self.sim.hazards:getChannelActive(spring) and (spring.x - p.x) * dir > 0
       and math.abs(spring.x - p.x) < 95 and (x - spring.x) * dir > 0 then
        intent.jumpPressed, intent.jumpHeld = true, true
    end
    return false
end

-- Hop over a charge that is about to arrive. Returns true while dodging.
function BossBot:dodge(intent)
    local p, e, b = self.sim.player, self.boss.enemy, self.boss
    if b.highPass and (b.state == "CHARGE" or b.state == "DIVE") then
        intent.jumpPressed, intent.jumpHeld = false, false -- stay down under a high pass
        return true
    elseif b.state ~= "CHARGE" then
        return false
    end
    local gap = (p.x - e.x) * b.dir - (p.halfW + e.halfW)
    if gap < -(p.halfW + e.halfW) * 2 then
        return false
    end
    local closing = math.max(120, math.abs(e.vx) - p.vx * b.dir)
    if gap / closing > self.lead then
        return false
    end
    intent.moveX = -b.dir -- cross over it, away from the crash
    intent.jumpHeld = true
    intent.jumpPressed = p.onGround or (b.id == "swooper" and p.vy > 0) -- air jump if caught falling
    return true
end

-- Catch up with a boss that has retreated. Returns true while doing so.
function BossBot:follow(intent)
    local p, a = self.sim.player, self.boss:area()
    if p.x < a.x1 then
        self:note("follow into round " .. self.boss.round)
        self:runTo(intent, a.x1 + WALL_GAP)
        return true
    end
    return false
end

-- Tap: hold one frame, release the next.
function BossBot:tapBark(intent)
    self.barkTap = not self.barkTap
    intent.barkHeld = self.barkTap
end

function BossBot:find(kind, channel, nearX)
    local best
    for _, h in ipairs(self.sim.hazards.list) do
        if h.kind == kind and (not channel or h.channel == channel)
           and (not best or math.abs(h.x - nearX) < math.abs(best.x - nearX)) then
            best = h
        end
    end
    return best
end

function BossBot:shootAt(intent, x, y)
    intent.aimX, intent.aimY = x, y
    intent.attackPressed = true
end

-- Per boss: fight(self, intent) plays the rounds, net(self, intent) springs the
-- trap once it is worn out, dodge(self, intent) runs on top while carrying.
local PLANS = {}

-- The Charger's attacks each need their own movement. Returns true if handled.
local function dodgeCharger(self, intent)
    local p, e, b = self.sim.player, self.boss.enemy, self.boss
    local a = b:area()
    if b.move == "gore" and (b.state == "WINDUP" or b.state == "STALK") then
        if b.state == "WINDUP" then
            -- Out of reach if there is room behind us, otherwise past it.
            local room = b.dir > 0 and a.x2 - e.x or e.x - a.x1
            self:runTo(intent, e.x + b.dir * (room > 260 and 230 or -90))
        end
        return true
    elseif b.state == "POUNCE" then
        if math.abs(p.x - b.targetX) < 95 then
            -- Away from the marker, preferring to run underneath it.
            intent.moveX = p.x + b.dir * 5 < b.targetX and -1 or (e.x < p.x and -1 or 1)
            if self.sim.objective.holder == p then
                intent.moveX = p.x > b.targetX and 1 or -1
            end
        end
        intent.jumpPressed, intent.jumpHeld = false, false
        return true
    elseif b.move == "pounce" and b.state == "WINDUP" then
        return true
    end
    return self:dodge(intent)
end

PLANS.charger = {
    fight = function(self, intent)
        local p, e, b = self.sim.player, self.boss.enemy, self.boss
        local a = b:area()
        -- Wait with a wall close behind, on whichever side of the boss we are.
        local spot = p.x < e.x and a.x1 + WALL_GAP or a.x2 - WALL_GAP
        if b.state ~= "CHARGE" and b.state ~= "DIZZY" then
            self:runTo(intent, spot)
        end
        if b.state == "CHARGE" and b:canBrake() and math.abs(p.x - e.x) < BARK_RANGE then
            self:tapBark(intent)
        end
        dodgeCharger(self, intent)
    end,
    net = function(self, intent)
        local e = self.boss.enemy
        local lever, net = self:netParts("lever")
        if not lever then return end
        local there = self:runTo(intent, lever.x)
        if there and math.abs(e.x - net.x) < net.w * 0.5 and not self.sim.hazards.channelOn[lever.channel] then
            self:note("pull the net")
            intent.interact = true
        end
    end,
    dodge = dodgeCharger,
}

-- Runs from x towards whichever side has more room, and sticks with that side.
function BossBot:flee(intent, x, dist)
    local p, a = self.sim.player, self.boss:area()
    if not self.fleeDir or self.sim.elapsed - (self.fleeAt or 0) > 0.5 then
        self.fleeDir = (p.x - a.x1 > a.x2 - p.x) and -1 or 1
    end
    self.fleeAt = self.sim.elapsed
    if math.abs(p.x - x) < dist then
        self:runTo(intent, p.x + self.fleeDir * 100)
    end
end

-- Jumps the tongue just before it lashes. Returns true while it is winding up.
local function dodgeTongue(self, intent)
    local p, b = self.sim.player, self.boss
    if b.move ~= "tongue" or b.state ~= "WINDUP" then
        return false
    end
    if b.windupTime - b.timer < 0.22 then
        intent.jumpPressed, intent.jumpHeld = p.onGround, true
    end
    return true
end

PLANS.leaper = {
    fight = function(self, intent)
        local p, e, b = self.sim.player, self.boss.enemy, self.boss
        local spring = self.spring
        if dodgeTongue(self, intent) then
            return
        elseif b.state == "LEAP" and b.move == "high" and b.falling and not b.shoved then
            self:flee(intent, b.targetX, 170)
        elseif b.state == "LEAP" and b.move == "skip" and not b.shoved then
            self:flee(intent, b.targetX, 9999)
            intent.barkHeld = b.round == 3 and b.timer < 0.15
        elseif b.state == "LEAP" and spring then
            local side = p.x < spring.x and -1 or 1
            if b.round == 3 and not b.shoved then
                -- Bark from beyond its landing spot, early enough to reach it.
                self:runTo(intent, b.targetX + (b.targetX < spring.x and -85 or 85))
                intent.barkHeld = b.timer < 0.4
            else
                self:runTo(intent, spring.x + side * 270)
            end
            if b.round == 2 and b.timer > 0.25 then
                local bell = self:find("attack_switch", spring.channel, p.x)
                if bell then self:shootAt(intent, bell.x, bell.y) end
            end
            -- Still too close as it lands: hop the ground shock.
            if b.falling and b.groundY - e.y < 90 and math.abs(p.x - b.targetX) < 170 then
                intent.jumpPressed, intent.jumpHeld = p.onGround, true
            end
        elseif b.state ~= "DIZZY" and b.state ~= "FLUNG" and b.state ~= "BRAKE" then
            spring = self:find("bounce", nil, p.x)
            self.spring = spring
            if not spring then return end
            local wait = spring.x + (p.x < spring.x and -1 or 1) * (b.round == 3 and 100 or 66)
            intent.barkHeld = b.round == 3 and b.state == "WINDUP"
            if math.abs(p.x - e.x) < 110 then
                local mid = (b:area().x1 + b:area().x2) * 0.5
                self:runTo(intent, e.x + (e.x > mid and -150 or 150)) -- not under it at takeoff
            elseif math.abs(wait - e.x) > 110 then
                self:runTo(intent, wait)
            elseif b.round == 3 then
                self:runTo(intent, e.x + (p.x < e.x and -130 or 130)) -- it sits by the spring: stay close
            end
        end
    end,
    net = function(self, intent)
        local e = self.boss.enemy
        local bell, net = self:netParts("attack_switch")
        if not bell then return end
        local there = self:runTo(intent, bell.x - 60)
        if there and math.abs(e.x - net.x) < net.w * 0.5 - 20 then
            self:shootAt(intent, bell.x, bell.y)
        end
    end,
    -- Keep running; double back only if its landing spot is just ahead.
    dodge = function(self, intent)
        local p, b = self.sim.player, self.boss
        if dodgeTongue(self, intent) then
            return
        elseif b.state == "LEAP" then
            local ahead = (p.x - b.targetX)
            if ahead > 0 and ahead < 230 then
                intent.moveX = 1
            end
        end
    end,
}

PLANS.burrower = {
    fight = function(self, intent)
        local sim, p, b = self.sim, self.sim.player, self.boss
        if b.move == "ambush" then
            -- No lid for this one: keep near the middle, then get clear.
            local a = b:area()
            local mid = (a.x1 + a.x2) * 0.5
            if b.state == "WINDUP" or b.state == "BRAKE" then
                self:flee(intent, b.targetX, 170)
            elseif math.abs(p.x - mid) > 60 then
                self:runTo(intent, mid)
            end
            return
        end
        local hole = b.hole or b:pickHole(p.x)
        if not hole or b.state == "DIZZY" then
            return
        end
        local left = b.windupTime and b.windupTime - b.timer or 9
        local real = b.state == "WINDUP" and (b.feints or 0) == 0
        if b.round == 1 then
            local lever = self:find("lever", hole.channel, hole.x)
            if lever and self:runTo(intent, lever.x) and real and not b:lidShut(hole) and left < 0.8 then
                intent.interact = true
            end
        elseif b.round == 2 then
            self:runTo(intent, hole.x + (p.x < hole.x and -120 or 120))
            if real and left < 0.8 and math.abs(p.x - hole.x) < 150 and not b:lidShut(hole) then
                self:tapBark(intent)
            end
        else
            self:runTo(intent, hole.x + (p.x < hole.x and -150 or 150))
            if real and left < 0.95 and not b:lidShut(hole) then
                self:shootAt(intent, hole.x, 360)
            end
        end
    end,
    net = function(self, intent)
        local e = self.boss.enemy
        local bell, net = self:netParts("echo_sensor")
        if not bell then return end
        local there = self:runTo(intent, bell.x - 60)
        if there and math.abs(e.x - net.x) < net.w * 0.5 - 20 then
            self:tapBark(intent)
        end
    end,
    -- It aims where we would be: stop short, then hop past it.
    dodge = function(self, intent)
        local p, b = self.sim.player, self.boss
        if b.state == "WINDUP" and math.abs(p.x - b.targetX) < 135 then
            intent.moveX = p.x > b.targetX and 1 or -1
            intent.jumpPressed = false
        end
    end,
}

PLANS.swooper = {
    fight = function(self, intent)
        local p, b, sim = self.sim.player, self.boss, self.sim
        local a = b:area()
        local hog
        for _, o in ipairs(b:helpers(sim.enemies)) do
            if o.x > a.x1 and o.x < a.x2 then
                hog = o
            end
        end
        if not hog then
            return self:dodge(intent)
        elseif b.state == "PROWL" or b.state == "BRAKE" then
            -- Round 1: stay beside the hedgehog. Later: keep it just out of the lane.
            local gap = b.round == 1 and 110 or 330
            local dx = p.x - hog.x
            local side = dx < 0 and -1 or 1
            if hog.x + side * gap < a.x1 + 60 or hog.x + side * gap > a.x2 - 60 then
                side = -side
            end
            local crossing = side * dx < 0
            self:runTo(intent, hog.x + side * gap)
            if crossing and math.abs(dx) < 70 then
                intent.jumpPressed, intent.jumpHeld = p.onGround, true
            end
        elseif b.move == "drop" and (b.state == "WINDUP" or b.state == "DROP") then
            if b.windupTime - b.timer < 0.45 and math.abs(p.x - b.dropX) < 90 then
                self:runTo(intent, b.dropX + (b.dropX > (a.x1 + a.x2) * 0.5 and -130 or 130))
            end
        elseif b.state == "VOLLEY" or (b.move == "feathers" and b.state == "WINDUP" and b.windupTime - b.timer < 0.2) then
            self:flee(intent, p.x, 1)
        elseif b.state == "WINDUP" and b.round > 1 and b.move == "swoop" then
            -- The lane is fixed now: bring the hedgehog into it.
            if math.abs(p.x - hog.x) > 170 then
                self:runTo(intent, hog.x)
            end
        end
        self:dodge(intent)
    end,
    net = function(self, intent)
        local e = self.boss.enemy
        local plate, net = self:netParts("plate")
        if not plate then return end
        self:runTo(intent, math.abs(e.x - net.x) < net.w * 0.5 and plate.x or plate.x - 70)
    end,
    dodge = BossBot.dodge,
}

function BossBot:decide(dt)
    local sim = self.sim
    local p, b, obj = sim.player, self.boss, sim.objective
    local e = b.enemy
    local intent = { moveX = 0, moveY = 0, aimX = e.x, aimY = e.y }
    intent.attackPressed = b.state == "DIZZY"
    self.lastFocus = e

    local plan = PLANS[b.id]
    if obj.holder == p then
        self:note("run home")
        self:runTo(intent, obj.doghouse.x)
        plan.dodge(self, intent)
    elseif obj.state == "loose" and obj.bone then
        self:note("grab the bone")
        self.dawdle = self.dawdle - dt
        if self.dawdle <= 0 then
            self:runTo(intent, obj.bone.x)
        end
        plan.dodge(self, intent)
    elseif b.state == "WORN" then
        self:note("spring the net")
        plan.net(self, intent)
    elseif not self:follow(intent) then
        plan.fight(self, intent)
    elseif b.id == "charger" then
        self:dodge(intent)
    end
    return intent
end

-- Shockwaves and shots: jump whatever is about to arrive. Runs after every plan.
function BossBot:hopThreats(intent)
    local p, b = self.sim.player, self.boss
    local function soon(x, vx)
        local gap = p.x - x
        local closing = vx - p.vx
        return gap * closing > 0 and math.abs(gap) / math.abs(closing) < 0.16
    end
    -- Falling rocks: into the nearest gap, then stay put.
    local near
    for _, rock in ipairs(b.rocks) do
        if not near or math.abs(rock.x - p.x) < math.abs(near.x - p.x) then
            near = rock
        end
    end
    if near then
        local dx = p.x - near.x
        intent.moveX = math.abs(dx) < 40 and (dx < 0 and -1 or 1) or 0
        intent.jumpPressed, intent.jumpHeld = false, false
        return
    end
    for _, w in ipairs(b.waves) do
        if not w.hit and soon(w.x + w.dir * 20, w.dir * b.def.wave.speed) then
            intent.jumpPressed, intent.jumpHeld = p.onGround or p.vy > 150, true
        end
    end
    for _, s in ipairs(self.sim.combat.projectiles) do
        if s.team == "enemy" and s.alive and math.abs(s.y - p.y) < 50 and soon(s.x, s.vx) then
            intent.jumpPressed, intent.jumpHeld = p.onGround, true
        end
    end
end

-- The lair net and the device of this kind that drops it, or nil when an
-- unfinished level lacks either.
function BossBot:netParts(kind)
    local x = self.boss.enemy.x
    local net = self:find("net", nil, x)
    local device = net and self:find(kind, net.channel, x)
    if device then
        return device, net
    end
end

function BossBot:update(dt)
    local intent = self:decide(dt)
    self:hopThreats(intent)
    return intent
end

return BossBot
