local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.08_azazel"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
end

local function setupEnv(playerOpts, skipRelic, playerType)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local WingsOfGehenna = require("scripts.items.normal.08_azazel")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    WingsOfGehenna.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = {}
    if playerOpts ~= nil then
        for k, v in pairs(playerOpts) do
            if k == "pos" then
                opts.position = Vector(v[1], v[2])
            else
                opts[k] = v
            end
        end
    end
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_AZAZEL, opts)
    local relic = Registry.GetByKey("azazel")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for azazel")
    if not skipRelic then
        player:AddCollectible(relic.itemId, 0, true)
    end

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
        Wings = WingsOfGehenna,
        player = player,
        relic = relic,
    }
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function getChainBeams()
    local out = {}
    local lasers = Isaac.FindByType(EntityType.ENTITY_LASER)
    for _, l in ipairs(lasers) do
        if l:GetData().ApexGehennaChain == true then
            out[#out + 1] = l
        end
    end
    return out
end

local function captureRenderText(fn)
    local origRenderText = Isaac.RenderText
    local calls = {}
    Isaac.RenderText = function(text, x, y, r, g, b, a)
        calls[#calls + 1] = { text = text, x = x, y = y, r = r, g = g, b = b, a = a }
    end
    fn()
    Isaac.RenderText = origRenderText
    return calls
end

return {
    test_brimstone_firing_activates_dash_speed_and_burning_aura = function()
        local env = setupEnv({ pos = { 200, 200 }, moveSpeed = 1.0, damage = 5.0 })
        local p = env.player
        p.Velocity = Vector(3, 0)

        local speedEvals = 0
        env.mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
            if player == p and flag == CacheFlag.CACHE_SPEED then
                speedEvals = speedEvals + 1
            end
        end)

        -- Projectiles: one within 85, one beyond 85, one friendly within 85
        local nearProj = T.SpawnProjectile(Vector(285, 200), Vector(-2, 0), nil) -- exact dist 85
        local farProj = T.SpawnProjectile(Vector(286, 200), Vector(-2, 0), nil)  -- dist 86
        local friendlyProj = T.SpawnProjectile(Vector(220, 200), Vector(0, 0), nil)
        friendlyProj:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        -- Enemies: one within 75, one beyond 75, one friendly within 75
        local nearFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(275, 200), 100) -- exact dist 75
        local farFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(276, 200), 100)  -- dist 76
        local friendlyNpc = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(225, 200), 100)
        friendlyNpc:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        -- Fire Brimstone laser
        local beam = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 15 })
        T.TriggerBrimstone(beam)

        assert(speedEvals == 1, "Beam start must refresh CACHE_SPEED once, got " .. tostring(speedEvals))
        assert(approxEqual(p.MoveSpeed, 1.35), "Expected +0.35 dash speed bonus (1.35), got " .. tostring(p.MoveSpeed))
        assert(p.Velocity.X > 3.0, "Beam start must apply forward velocity dash burst along movement vector")

        assert(nearProj:Exists() == false, "Hostile projectile within radius 85 must be deleted")
        assert(farProj:Exists() == true, "Distant projectile (>85) must be spared")
        assert(friendlyProj:Exists() == true, "Friendly projectile must be spared")

        assert(nearFoe._statusEffects ~= nil and nearFoe._statusEffects.burn ~= nil,
            "Hostile enemy within radius 75 must be burned")
        assert(farFoe._statusEffects == nil or farFoe._statusEffects.burn == nil,
            "Distant enemy (>75) must not be burned")
        assert(friendlyNpc._statusEffects == nil or friendlyNpc._statusEffects.burn == nil,
            "Friendly NPC must not be burned")

        -- Steady firing frames must NOT re-refresh CACHE_SPEED or re-apply dash burst
        local velAfterStart = p.Velocity.X
        T.AdvanceFrames(1)
        p.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(speedEvals == 1, "Steady firing frame must NOT spam CACHE_SPEED, got " .. tostring(speedEvals))
        assert(approxEqual(p.Velocity.X, velAfterStart), "Dash burst must trigger only on beam start")

        -- Release beam: CACHE_SPEED refreshes once and clears +0.35 speed bonus immediately
        beam:Remove()
        T.AdvanceFrames(1)
        p.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(speedEvals == 2, "Beam release must refresh CACHE_SPEED once, got " .. tostring(speedEvals))
        assert(approxEqual(p.MoveSpeed, 1.0), "Speed boost must clear immediately on release, got " .. tostring(p.MoveSpeed))

        -- Steady idle frame must NOT spam CACHE_SPEED
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(speedEvals == 2, "Steady idle frame must NOT spam CACHE_SPEED")
    end,

    test_all_five_brimstone_variants_scan_and_non_brimstone_ignored = function()
        local variantNames = {
            "THICK_RED",
            "THIN_RED",
            "GIANT_RED",
            "THICKER_RED",
            "BRIM_TECH",
            "THICKER_BRIM_TECH",
            "GIANT_BRIM_TECH",
        }
        for _, vName in ipairs(variantNames) do
            local env = setupEnv({ moveSpeed = 1.0 })
            local variant = LaserVariant[vName]
            local p = env.player
            local laser = T.SpawnLaser(variant, p.Position, 0, p, { timeout = 10 })
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
            assert(approxEqual(p.MoveSpeed, 1.35),
                "Expected Brimstone variant " .. vName .. " to activate dash speed boost")
            laser:Remove()
            p.MoveSpeed = 1.0
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
            assert(approxEqual(p.MoveSpeed, 1.0),
                "Expected speed boost cleared after variant " .. vName .. " ended")
        end

        -- Non-Brimstone variants (ELECTRIC, SHOOP) ignored for dash speed AND Infernal Marks
        local env = setupEnv({ moveSpeed = 1.0 })
        local p = env.player
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 220), 200)
        local elec = T.SpawnLaser(LaserVariant.ELECTRIC, p.Position, 0, p, { timeout = 10 })
        local shoop = T.SpawnLaser(LaserVariant.SHOOP, p.Position, 0, p, { timeout = 10 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.MoveSpeed, 1.0), "Non-Brimstone laser variant must not activate dash speed")

        T.TriggerLaserCollision(elec, foe)
        T.TriggerLaserCollision(shoop, foe)
        foe:TakeDamage(5, DamageFlag.DAMAGE_LASER, { Entity = elec }, 0)
        foe:TakeDamage(5, DamageFlag.DAMAGE_LASER, { Entity = shoop }, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, foe.Type, foe, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, { Entity = elec })
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, foe.Type, foe, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, { Entity = shoop })
        assert(env.Wings.GetMarkedCount() == 0, "Non-Brimstone lasers must NEVER stamp Infernal Marks")
    end,

    test_brimstone_hits_stamp_infernal_marks_expire_and_render = function()
        local env = setupEnv({ pos = { 200, 200 } })
        local p = env.player
        local Wings = env.Wings

        local foe1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 220), 200)
        local foe2 = T.AddEnemy(EntityType.ENTITY_CLOTTY, 0, Vector(420, 260), 200)
        local friendly = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 220), 200)
        friendly:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        local laser = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 15 })

        -- Collision marks foe1, ignores friendly
        T.TriggerLaserCollision(laser, foe1)
        T.TriggerLaserCollision(laser, friendly)
        assert(Wings.GetMarkedCount() == 1, "Expected 1 mark after laser collision, got " .. tostring(Wings.GetMarkedCount()))

        -- DAMAGE_LASER marks foe2 (when not inside chain detonation)
        foe2:TakeDamage(5, DamageFlag.DAMAGE_LASER, { Entity = laser }, 0)
        assert(Wings.GetMarkedCount() == 2, "Expected 2 marks after DAMAGE_LASER hit, got " .. tostring(Wings.GetMarkedCount()))

        -- Render check: skips RENDER_WATER_REFLECT and applies scroll offset
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_NPC_RENDER, foe1.Type, foe1, Vector(0, 0))
        end) == 0, "Ember rune marker must skip RENDER_WATER_REFLECT")

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.SetRenderScrollOffset(Vector(20, 15))
        local calls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_NPC_RENDER, foe1.Type, foe1, Vector(4, 2))
        end)
        assert(#calls >= 1, "Expected ember rune marker rendered above marked enemy")
        assert(math.abs(calls[1].x - (340 + 4 - 20)) < 30, "Render X must apply renderOffset and subtract scroll offset")
        assert(calls[1].y < (220 + 2 - 15), "Render Y must sit above marked enemy position")

        -- Death prunes marked count
        foe1:Kill()
        assert(Wings.GetMarkedCount() == 1, "Dead enemy must be pruned from marked count")

        -- Expiration after 300 frames
        T.AdvanceFrames(300)
        assert(Wings.GetMarkedCount() == 1, "Mark must still be live at exact +300 frame boundary")
        T.AdvanceFrames(1)
        assert(Wings.GetMarkedCount() == 0, "Mark must expire after 300 frames")
    end,

    test_release_detonates_once_spawns_cardinal_chain_beams_and_prevents_loops = function()
        local env = setupEnv({ pos = { 160, 200 }, damage = 6.0, moveSpeed = 1.0 })
        local p = env.player
        local Wings = env.Wings

        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 200)
        local e2 = T.AddEnemy(EntityType.ENTITY_CLOTTY, 0, Vector(460, 320), 200)
        local e3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 320), 200) -- unmarked

        local bulletNearE1 = T.SpawnProjectile(Vector(370, 200), Vector(0, 0), nil) -- exact dist 70
        local bulletFarE1 = T.SpawnProjectile(Vector(375, 200), Vector(0, 0), nil)  -- dist 75
        local bulletNearE2 = T.SpawnProjectile(Vector(460, 260), Vector(0, 0), nil) -- dist 60

        -- Simulate ShootAngle firing MC_POST_FIRE_BRIMSTONE synchronously inside detonation
        local origShootAngle = EntityLaser.ShootAngle
        EntityLaser.ShootAngle = function(variant, pos, angle, timeout, posOffset, spawner)
            local l = origShootAngle(variant, pos, angle, timeout, posOffset, spawner)
            T.TriggerBrimstone(l)
            return l
        end

        local mainBeam = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 12 })
        T.TriggerBrimstone(mainBeam)
        T.TriggerLaserCollision(mainBeam, e1)
        e2:TakeDamage(4, DamageFlag.DAMAGE_LASER, { Entity = mainBeam }, 0)
        assert(Wings.GetMarkedCount() == 2)

        local hpE1Before = e1.HitPoints
        local hpE2Before = e2.HitPoints
        local detonateHits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == e1 or ent == e2 then
                detonateHits = detonateHits + 1
            end
        end)

        -- Release beam -> synchronized detonation
        mainBeam.Timeout = 0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        EntityLaser.ShootAngle = origShootAngle

        -- Marks must be cleared immediately
        assert(Wings.GetMarkedCount() == 0, "All marks must be cleared before/upon detonation")
        -- Exactly 2 marked enemies * 4 cardinal beams = 8 chain beams
        local chains = getChainBeams()
        assert(#chains == 8, "Expected 8 cardinal chain Brimstone beams (2 * 4), got " .. tostring(#chains))

        local anglesByPos = {}
        for _, c in ipairs(chains) do
            assert(c.Variant == LaserVariant.THICK_RED, "Chain beam must use LaserVariant.THICK_RED")
            assert(c.Timeout == 12, "Chain beam timeout must be 12, got " .. tostring(c.Timeout))
            assert(c.DisableFollowParent == true, "Chain beam must set DisableFollowParent = true")
            assert(c.ParentOffset ~= nil and c.ParentOffset.X == 0 and c.ParentOffset.Y == 0,
                "Chain beam must reset ParentOffset to Vector.Zero")
            assert(approxEqual(c.CollisionDamage, p.Damage * 1.15),
                "Chain beam CollisionDamage must be player.Damage * 1.15, got " .. tostring(c.CollisionDamage))
            assert(c:GetData().ApexGehennaChain == true, "Chain beam must carry ApexGehennaChain = true")
            local key = string.format("%d,%d", math.floor(c.Position.X), math.floor(c.Position.Y))
            anglesByPos[key] = anglesByPos[key] or {}
            anglesByPos[key][c.Angle] = true
        end
        for _, expectedPos in ipairs({ "300,200", "460,320" }) do
            local set = anglesByPos[expectedPos]
            assert(set ~= nil, "Missing chain beams at " .. expectedPos)
            for _, ang in ipairs({ 0, 90, 180, 270 }) do
                assert(set[ang] == true, "Missing cardinal angle " .. tostring(ang) .. " at " .. expectedPos)
            end
        end

        -- Core blast damage: player.Damage * 1.5 = 9.0, exactly once per marked enemy
        assert(detonateHits == 2, "Expected exact 2 core blast hits, got " .. tostring(detonateHits))
        assert(approxEqual(e1.HitPoints, hpE1Before - p.Damage * 1.5), "e1 blast damage mismatch")
        assert(approxEqual(e2.HitPoints, hpE2Before - p.Damage * 1.5), "e2 blast damage mismatch")
        assert(e3.HitPoints == 200, "Unmarked enemy must not take core blast damage")

        -- Bullets cleared within radius 70 around detonated enemies, distant spared
        assert(bulletNearE1:Exists() == false, "Projectile within 70 of e1 must be cleared")
        assert(bulletFarE1:Exists() == true, "Projectile beyond 70 of e1 must be spared")
        assert(bulletNearE2:Exists() == false, "Projectile within 70 of e2 must be cleared")

        -- Review Focus #1: chain beams hitting enemies or being scanned MUST NOT re-mark, re-arm dash, or re-detonate!
        local sampleChain = chains[1]
        T.TriggerBrimstone(sampleChain)
        T.TriggerLaserCollision(sampleChain, e3)
        e3:TakeDamage(5, DamageFlag.DAMAGE_LASER, { Entity = sampleChain }, 0)
        assert(Wings.GetMarkedCount() == 0, "Chain beams must NEVER re-mark enemies")

        -- Real-engine REPENTOGON / Repentance regression (frames 1..12 post-detonation while 4 chain beams remain live):
        -- (1) source.Entity = player, extraSource = { Entity = chain } -> must NOT re-mark
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, e3.Type, e3, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, { Entity = sampleChain })
        assert(Wings.GetMarkedCount() == 0, "Player-attributed DAMAGE_LASER with extraSource={Entity=chain} must NOT re-mark")

        -- (2) source.Entity = player, extraSource = chain (direct entity) -> must NOT re-mark
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, e3.Type, e3, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, sampleChain)
        assert(Wings.GetMarkedCount() == 0, "Player-attributed DAMAGE_LASER with extraSource=chain must NOT re-mark")

        -- (3) source.Entity = player, extraSource = nil while chain beams are live and no non-chain Brimstone is active -> must NOT re-mark
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, e3.Type, e3, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, nil)
        assert(Wings.GetMarkedCount() == 0, "Player-attributed DAMAGE_LASER with extraSource=nil after release must NOT re-mark")

        p.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.MoveSpeed, 1.0), "Chain beams must NEVER re-trigger firing speed boost")
        assert(#getChainBeams() == 8, "Chain beams must NEVER trigger secondary detonations")

        -- (4) Contrast: while a non-chain player Brimstone beam IS active, source={Entity=player} DAMAGE_LASER DOES mark
        local newBeam = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 10 })
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, e3.Type, e3, 5, DamageFlag.DAMAGE_LASER, { Entity = p }, 0, nil)
        assert(Wings.GetMarkedCount() == 1, "Player-attributed DAMAGE_LASER during active non-chain Brimstone must mark enemy")
        newBeam:Remove()
    end,

    test_release_detonation_cooldown_15_frames = function()
        local env = setupEnv({ damage = 4.0 })
        local p = env.player
        local Wings = env.Wings

        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 280), 200)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 200)

        -- Empty-room release does NOT consume cooldown
        local emptyBeam = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 5 })
        T.TriggerBrimstone(emptyBeam)
        emptyBeam:Remove()
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#getChainBeams() == 0)

        -- Frame 0: mark e1 and release -> detonates (sets cooldown until frame 15)
        local b1 = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 5 })
        T.TriggerBrimstone(b1)
        T.TriggerLaserCollision(b1, e1)
        b1:Remove()
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#getChainBeams() == 4, "First release must detonate e1 immediately")

        -- Frame 14 (elapsed 14 < 15): mark e2 and release -> suppressed by cooldown, mark stays intact
        T.AdvanceFrames(14)
        local b2 = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 5 })
        T.TriggerBrimstone(b2)
        T.TriggerLaserCollision(b2, e2)
        b2:Remove()
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#getChainBeams() == 4, "Release inside 15-frame cooldown must NOT detonate")
        assert(Wings.GetMarkedCount() == 1, "Suppressed release must preserve mark for later detonation")

        -- Frame 15 (elapsed 15 >= 15): fire and release -> detonates e2
        T.AdvanceFrames(1)
        local b3 = T.SpawnLaser(LaserVariant.THICK_RED, p.Position, 0, p, { timeout = 5 })
        T.TriggerBrimstone(b3)
        b3:Remove()
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#getChainBeams() == 8, "Release at exact 15-frame boundary must detonate e2")
        assert(Wings.GetMarkedCount() == 0)
    end,

    test_non_holder_enemy_laser_room_reset_idempotent_init_and_error_recovery = function()
        local env = setupEnv({ pos = { 200, 200 }, moveSpeed = 1.0, damage = 4.0 })
        local holder = env.player
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_AZAZEL, { position = Vector(400, 200), moveSpeed = 1.0 })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 200), 200)
        local projNearNonHolder = T.SpawnProjectile(Vector(420, 200), Vector(0, 0), nil)

        -- Non-holder Azazel firing Brimstone is completely unaffected
        local nhBeam = T.SpawnLaser(LaserVariant.THICK_RED, nonHolder.Position, 0, nonHolder, { timeout = 10 })
        T.TriggerBrimstone(nhBeam)
        T.TriggerLaserCollision(nhBeam, foe)
        foe:TakeDamage(5, DamageFlag.DAMAGE_LASER, { Entity = nhBeam }, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, nonHolder)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, holder)
        assert(approxEqual(nonHolder.MoveSpeed, 1.0), "Non-holder Azazel must not get dash speed")
        assert(approxEqual(holder.MoveSpeed, 1.0), "Holder must not trigger from non-holder's beam")
        assert(projNearNonHolder:Exists() == true, "Non-holder must not burn bullets")
        assert(env.Wings.GetMarkedCount() == 0, "Non-holder laser must not stamp marks")

        -- Enemy-owned Brimstone laser is completely ignored
        local enemyBeam = T.SpawnLaser(LaserVariant.THICK_RED, foe.Position, 180, foe, { timeout = 10 })
        T.TriggerBrimstone(enemyBeam)
        T.TriggerLaserCollision(enemyBeam, foe)
        assert(env.Wings.GetMarkedCount() == 0, "Enemy laser must not stamp marks")

        -- Double Init idempotency
        env.Wings.Init(env.mod, env.ctx)
        env.Wings.Init(env.mod, env.ctx)

        local hBeam = T.SpawnLaser(LaserVariant.THICK_RED, holder.Position, 0, holder, { timeout = 10 })
        T.TriggerBrimstone(hBeam)
        T.TriggerLaserCollision(hBeam, foe)
        assert(approxEqual(holder.MoveSpeed, 1.35))
        assert(env.Wings.GetMarkedCount() == 1)

        -- Room change resets marks AND clears lingering speed boost
        hBeam:Remove()
        holder.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(env.Wings.GetMarkedCount() == 0, "MC_POST_NEW_ROOM must clear marks")
        assert(approxEqual(holder.MoveSpeed, 1.0), "MC_POST_NEW_ROOM must clear lingering firing speed boost")

        -- MC_POST_NEW_ROOM -> MC_POST_GAME_STARTED(true) preserves active room marks/state
        local startupFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 200), 200)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local startupBeam = T.SpawnLaser(LaserVariant.THICK_RED, holder.Position, 0, holder, { timeout = 10 })
        T.TriggerLaserCollision(startupBeam, startupFoe)
        assert(env.Wings.GetMarkedCount() == 1)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(env.Wings.GetMarkedCount() == 1, "MC_POST_GAME_STARTED(true) must not wipe startup room marks")
        startupBeam:Remove()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        assert(env.Wings.GetMarkedCount() == 0, "Fresh MC_POST_GAME_STARTED(false) must clear marks")

        -- Losing relic mid-beam clears speed boost immediately
        local dropBeam = T.SpawnLaser(LaserVariant.THICK_RED, holder.Position, 0, holder, { timeout = 10 })
        T.TriggerBrimstone(dropBeam)
        assert(approxEqual(holder.MoveSpeed, 1.35))
        holder:RemoveCollectible(env.relic.itemId)
        holder.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, holder)
        assert(approxEqual(holder.MoveSpeed, 1.0), "Removing relic mid-beam must clear speed boost")

        -- Error recovery: simulated throw in TakeDamage during detonation must reset inDetonation
        holder:AddCollectible(env.relic.itemId, 0, true)
        local boomFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 200), 200)
        local origTakeDmg = boomFoe.TakeDamage
        local threw = false
        boomFoe.TakeDamage = function(self, ...)
            if not threw then
                threw = true
                error("simulated detonation damage error")
            end
            return origTakeDmg(self, ...)
        end
        T.TriggerLaserCollision(dropBeam, boomFoe)
        T.TriggerBrimstone(dropBeam)
        dropBeam:Remove()
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, holder)
        assert(threw == true, "Expected detonation TakeDamage to hit simulated error")

        -- Subsequent marking must still work (proving inDetonation was reset)
        T.AdvanceFrames(20)
        local afterFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(310, 200), 200)
        local beamAfter = T.SpawnLaser(LaserVariant.THICK_RED, holder.Position, 0, holder, { timeout = 5 })
        T.TriggerLaserCollision(beamAfter, afterFoe)
        assert(env.Wings.GetMarkedCount() == 1, "inDetonation must reset after pcall error so new marks work")
    end,
}
