--RSS Formula Hybrid X 2026
--Physics script v5.3 - v3 base + 7th gear superclip matching 8th gradual feel

if car.index ~= 0 then
    return nil
end

ac.debug("0.RSS Formula Hybrid X 2026", "Physics script")

local SIM         = ac.getSim()
local CarPhysics  = ac.accessCarPhysics()

-- Engine state
local rpmmult     = 0
local starter     = true
local IGN         = false
local Engine      = false
local IGMode      = 0
local IGTimer     = 0
local ECUTimer    = 0
local antistole   = false
local PitLimiter  = false
local TimerStart  = 100
local startmode   = true
local setrpm      = math.max(3800, car.rpm)
local lastEngine  = Engine
local lastIG      = IGN
local MessageTimer = 0
local Timer_Pit   = 0
local starterMotor = 0

-- Control bindings
local extP         = "__EXT_CAR_"
local Ignitionkey  = ac.ControlButton(extP .. "IGNITION", 0x49)
local StarterKey   = ac.ControlButton(extP .. "STARTER",  0x53)
local BMIG_Up      = ac.ControlButton(extP .. "BRAKE_MIGRATION_UP")
local BMIG_Down    = ac.ControlButton(extP .. "BRAKE_MIGRATION_DN")
local RAMP_Up      = ac.ControlButton(extP .. "BRAKE_MIGRATION_RAMP_UP")
local RAMP_Down    = ac.ControlButton(extP .. "BRAKE_MIGRATION_RAMP_DN")
local DiffEntry_UP = ac.ControlButton(extP .. "DiffEntry_UP")
local DiffEntry_DN = ac.ControlButton(extP .. "DiffEntry_DN")
local DiffMid_UP   = ac.ControlButton(extP .. "DiffMid_UP")
local DiffMid_DN   = ac.ControlButton(extP .. "DiffMid_DN")
local DiffExit_UP  = ac.ControlButton(extP .. "DiffExit_UP")
local DiffExit_DN  = ac.ControlButton(extP .. "DiffExit_DN")
local DiffAdjMode  = ac.ControlButton(extP .. "DiffAdjustMode")

-- Brake migration
local base         = 0
local pedal        = 0
local total        = 0
local BMIG         = 0
local ramp         = ac.getScriptSetupValue("BMIG_RAMP").value
local bmigsetting  = ac.getScriptSetupValue("BRAKE_MIGRATION").value
local lastBMIG     = bmigsetting
local lastRAMP     = ramp

-- Differential
local DiffEntry      = ac.getScriptSetupValue("DIFF_ENTRY").value
local DiffMid        = ac.getScriptSetupValue("DIFF_MID").value
local DiffExit       = ac.getScriptSetupValue("DIFF_EXIT").value
local DiffCoast      = DiffEntry
local DiffPower      = DiffMid
local DiffExitSpeed  = ac.getScriptSetupValue("DIFF_HISPD_SWITCH").value
local DiffAdjustMode = 0
local DiffAdjustText = "Entry"
local lastDiffEntry  = DiffEntry
local lastDiffMid    = DiffMid
local lastDiffExit   = DiffExit
local lastDiffAdjM   = DiffAdjustMode

-- Shared memory
local ECUKey = ac.getCarID(car.index) .. "_ecu"
ECU = ac.connect({
    ac.StructItem.key(ECUKey .. "_" .. car.index),
    HedeSystemMessage      = ac.StructItem.int32(),
    AutoClutch             = ac.StructItem.int32(),
    DisableIgnitionSequence = ac.StructItem.int32()
}, false, ac.SharedNamespace.Shared)

IGKey = ac.getCarID(car.index) .. "_Ignition"
Ignition = ac.connect({
    ac.StructItem.key(IGKey .. "_" .. car.index),
    Mode = ac.StructItem.int32()
}, false, ac.SharedNamespace.Shared)

FHSystemKey = "Formula_Hybrid_System"
FHSystem = ac.connect({
    ac.StructItem.key(FHSystemKey .. "_" .. car.index),
    BrakeMigration    = ac.StructItem.float(),
    BrakeMigrationRamp = ac.StructItem.float(),
    DiffEntry         = ac.StructItem.int32(),
    DiffMid           = ac.StructItem.int32(),
    DiffExit          = ac.StructItem.int32(),
    DiffExitSpeed     = ac.StructItem.int32(),
    FuelTarget        = ac.StructItem.float(),
    StartMode         = ac.StructItem.boolean(),
    AntiStall         = ac.StructItem.boolean()
}, false, ac.SharedNamespace.Shared)

-- ============================================================
-- SUPER CLIPPING v5.3
--
-- 8th gear → IDENTICAL to v3 (unchanged)
--   Trigger:  kers deploy drop OR battery flat
--   Cancel:   speed <= 285 OR kersNow > 0.5
--   Force:    0.07 brake ramp + harvest -0.88
--   Feel:     slow, gradual bleed over several seconds
--
-- 7th gear → no-deploy only, same gradual feel as 8th
--   Gate:     kersNow < 0.08 (ctrl_ers_0 / ers0 active)
--   Trigger:  speed > 261 while gate is open
--   Cancel:   speed <= 263 OR driver switches to deploy
--
--   To match 8th's gradual feel exactly:
--   NO gas cut — that's what was making it abrupt.
--   8th never cuts gas, it just nudges the brake slightly
--   and forces harvest, letting aero drag + harvest do the
--   work slowly. 7th gets the same treatment with a brake
--   max of 0.10 (just slightly above 8th's 0.07 to offset
--   the extra engine pull in 7th — same slow bleed, just
--   enough authority to eventually hold 261).
-- ============================================================

local CLIP_SPEED_8    = 285.0
local CLIP_SPEED_7    = 261.0
local CLIP_BRAKE_MAX  = 0.07    -- 8th only, v3 unchanged
local CLIP_RAMP_KMH   = 15.0
local CLIP_BATT_EMPTY = 0.5
local CLIP_KERS_DROP  = 0.30
local CLIP_NODEPLOY   = 0.08    -- kersInput threshold for no-deploy (ers0)

-- 7th: no gas cut, brake just slightly above 8th's 0.07
-- If the car still won't settle at 261, raise by 0.01 at a time
local CLIP7_BRAKE_MAX = 0.10

local prevKersInput   = 0.0
local clipping        = false

function script.superclip()
    local gear = car.gear
    if gear ~= 7 and gear ~= 8 then
        clipping = false
        prevKersInput = car.kersInput
        return
    end

    if CarPhysics.brake > 0.05 then
        clipping = false
        prevKersInput = car.kersInput
        return
    end

    local speed    = CarPhysics.speedKmh
    local target   = (gear == 8) and CLIP_SPEED_8 or CLIP_SPEED_7
    local kersNow  = car.kersInput
    local dropped  = (prevKersInput - kersNow) > CLIP_KERS_DROP
    local battFlat = car.kersCurrentKJ < CLIP_BATT_EMPTY

    if gear == 8 then
        -- ── 8TH GEAR: v3 original, untouched ──────────────────────────
        if dropped or battFlat then
            clipping = true
        end
        if speed <= target or kersNow > 0.5 then
            clipping = false
        end
    else
        -- ── 7TH GEAR: no-deploy gate ───────────────────────────────────
        local noDeploy = kersNow < CLIP_NODEPLOY

        if noDeploy and speed > target then
            clipping = true
        end
        if not noDeploy or speed <= target + 2 then
            clipping = false
        end
    end

    prevKersInput = kersNow

    if not clipping then return end

    local excess = speed - target
    if excess <= 0 then return end

    local t      = math.min(1.0, excess / CLIP_RAMP_KMH)
    local factor = t * t * (3.0 - 2.0 * t)

    if gear == 8 then
        -- v3 original: brake nudge + harvest, no gas cut
        CarPhysics.brake = math.min(1.0, CarPhysics.brake + factor * CLIP_BRAKE_MAX)
    else
        -- 7th: same as 8th — brake nudge + harvest, NO gas cut
        -- Harvest + aero drag does the work gradually, just like 8th
        CarPhysics.brake = math.min(1.0, CarPhysics.brake + factor * CLIP7_BRAKE_MAX)
    end

    -- Forced strong harvest — same as v3, both gears
    CarPhysics.kersInput = math.max(CarPhysics.kersInput, -0.88)

    ac.debug("SUPERCLIP", string.format(
        "Gear:%d  Target:%.0f  Speed:%.0f  Excess:%.1f  Factor:%.2f  kers:%.2f  Batt:%.1f",
        gear, target, speed, excess, factor, kersNow, car.kersCurrentKJ))
end

-- ============================================================
-- SYSTEM MESSAGE
-- ============================================================
function script.systemmessage(dt)
    if MessageTimer < 20 then
        MessageTimer = MessageTimer + dt
    end

    if antistole then
        ac.setSystemMessage("Antistall active", "Push clutch to deactivate")
    end

    if bmigsetting ~= lastBMIG then
        ac.setSystemMessage("Brake Migration", string.format("%.1f", bmigsetting * 100) .. "%")
    end

    if ramp ~= lastRAMP then
        ac.setSystemMessage("Brake Migration Ramp", string.format("%.0f", ramp * 100) .. "%")
    end

    if MessageTimer > 10 then
        if not IGN then
            ac.setSystemMessage("Press the ignition button to turn on the ignition",
                "Ignition button can be bound via RSS Settings App")
        elseif not Engine then
            ac.setSystemMessage("Press the starter button to start the engine",
                "Starter button can be bound via RSS Settings App")
        end
    end

    if lastEngine ~= Engine then
        MessageTimer = 0
        ac.setSystemMessage("Engine", Engine and "Starting" or "Shutdown")
    end

    if lastIG ~= IGN then
        MessageTimer = 0
        ac.setSystemMessage("Ignition", IGN and "ON" or "OFF")
    end

    if lastDiffEntry ~= DiffEntry then
        ac.setSystemMessage("Differential Entry", DiffEntry .. "/12")
    end
    if lastDiffMid ~= DiffMid then
        ac.setSystemMessage("Differential Middle", DiffMid .. "/12")
    end
    if lastDiffExit ~= DiffExit then
        ac.setSystemMessage("Differential Exit", DiffExit .. "/12")
    end
    if lastDiffAdjM ~= DiffAdjustMode then
        ac.setSystemMessage("Differential Adjust Mode", DiffAdjustText)
    end

    lastBMIG      = bmigsetting
    lastRAMP      = ramp
    lastEngine    = Engine
    lastIG        = IGN
    lastDiffEntry = DiffEntry
    lastDiffMid   = DiffMid
    lastDiffExit  = DiffExit
    lastDiffAdjM  = DiffAdjustMode
end

-- ============================================================
-- BRAKE MIGRATION
-- ============================================================
function script.BrakeMigration()
    pedal = CarPhysics.brake

    if BMIG_Up:pressed()    then bmigsetting = math.min(bmigsetting + 0.005,  0.05) end
    if BMIG_Down:pressed()  then bmigsetting = math.max(bmigsetting - 0.005, -0.05) end
    if RAMP_Up:pressed()    then ramp = math.min(ramp + 0.05, 1) end
    if RAMP_Down:pressed()  then ramp = math.max(ramp - 0.05, 0) end

    base  = car.brakeBias
    total = base + (pedal - ramp) / (1 - ramp) * bmigsetting

    if pedal > ramp then
        BMIG = math.max(0, math.min(1, total))
    else
        BMIG = math.max(0, math.min(1, base))
    end

    CarPhysics.controllerInputs[0] = BMIG
end

-- ============================================================
-- ENGINE CONTROL
-- ============================================================
function script.enginecontrol(dt)
    if ECU.DisableIgnitionSequence == 1
    or (SIM.raceSessionType == ac.SessionType.Race and SIM.raceFlagType == ac.FlagType.None and SIM.sessionTime > 5) then
        IGN    = true
        Engine = true
    else
        if Ignitionkey:pressed() then IGN = not IGN end

        if not IGN then
            Engine = false
            IGMode = 0
            IGTimer = 0
        else
            if IGTimer < 6 then IGTimer = IGTimer + dt end
            IGMode = 1
            if IGTimer > 2 and StarterKey:pressed() then
                Engine = not Engine
            end
        end
    end

    if Engine then
        IGMode  = 2
        rpmmult = 1
        if ECUTimer < 5 then ECUTimer = ECUTimer + dt end

        if ECUTimer < 1.2 then
            CarPhysics.clutch = 0
            starterMotor = starterMotor > 500 and 501 or starterMotor + 50
            ac.setEngineRPM(starterMotor)
        elseif starter then
            ac.setEngineStalling(false)
            starterMotor = starterMotor + 80
            ac.setEngineRPM(starterMotor)
            CarPhysics.clutch = 0
            if CarPhysics.rpm > 3800 then
                starter      = false
                starterMotor = 0
            end
        end

        script.BrakeMigration()
        script.differentialcontrol()
    else
        rpmmult          = math.max(rpmmult - dt * 4, 0)
        CarPhysics.rpm   = 3500 * rpmmult
        CarPhysics.clutch = 0
        CarPhysics.gas   = 0
        ECUTimer         = 0
        ac.setEngineStalling(true)
        antistole        = false
        starter          = true
    end

    if CarPhysics.areControlsLocked and car.isInPit
    and car.gear == 1 and not SIM.isInMainMenu
    and SIM.raceFlagType ~= ac.FlagType.Stop then
        Timer_Pit = Timer_Pit + dt
        if Timer_Pit > 2.5 then
            setrpm = math.min(setrpm + 45, 9800)
            ac.setEngineRPM(setrpm)
        end
    else
        Timer_Pit = 0
        setrpm    = math.max(3800, car.rpm)
    end

    if CarPhysics.clutch < 0.05 or car.gear == 0 then
        antistole = false
    end
end

-- ============================================================
-- DIFFERENTIAL
-- ============================================================
function script.differentialadjust1()
    if DiffAdjMode:pressed() then
        DiffAdjustMode = (DiffAdjustMode + 1) % 3
        if     DiffAdjustMode == 0 then DiffAdjustText = "Entry"
        elseif DiffAdjustMode == 1 then DiffAdjustText = "Mid"
        else                            DiffAdjustText = "Exit/Hispd"
        end
    end

    if DiffEntry_UP:pressed() then
        if     DiffAdjustMode == 0 then DiffEntry = math.min(DiffEntry + 1, 12)
        elseif DiffAdjustMode == 1 then DiffMid   = math.min(DiffMid   + 1, 12)
        else                            DiffExit  = math.min(DiffExit  + 1, 12)
        end
    end
    if DiffEntry_DN:pressed() then
        if     DiffAdjustMode == 0 then DiffEntry = math.max(DiffEntry - 1, 1)
        elseif DiffAdjustMode == 1 then DiffMid   = math.max(DiffMid   - 1, 1)
        else                            DiffExit  = math.max(DiffExit  - 1, 1)
        end
    end
end

function script.differentialadjust2()
    if DiffEntry_UP:pressed() then DiffEntry = math.min(DiffEntry + 1, 12) end
    if DiffEntry_DN:pressed() then DiffEntry = math.max(DiffEntry - 1,  1) end
    if DiffMid_UP:pressed()   then DiffMid   = math.min(DiffMid   + 1, 12) end
    if DiffMid_DN:pressed()   then DiffMid   = math.max(DiffMid   - 1,  1) end
    if DiffExit_UP:pressed()  then DiffExit  = math.min(DiffExit  + 1, 12) end
    if DiffExit_DN:pressed()  then DiffExit  = math.max(DiffExit  - 1,  1) end
end

function script.differentialcontrol()
    if DiffAdjMode:configured() then
        script.differentialadjust1()
    else
        script.differentialadjust2()
    end

    if (CarPhysics.gForces.z > 0.5)
    or (CarPhysics.speedKmh > DiffExitSpeed)
    or (CarPhysics.speedKmh < 1) then
        DiffPower = DiffExit
        DiffCoast = DiffMid
    elseif CarPhysics.gForces.z > -0.5 then
        DiffCoast = DiffMid
        DiffPower = DiffMid
    else
        DiffCoast = DiffEntry
    end

    CarPhysics.controllerInputs[1] = DiffCoast
    CarPhysics.controllerInputs[2] = DiffPower
end

-- ============================================================
-- MAIN UPDATE
-- ============================================================
function script.update(dt)
    if SIM.isInMainMenu then
        DiffEntry    = ac.getScriptSetupValue("DIFF_ENTRY").value
        DiffMid      = ac.getScriptSetupValue("DIFF_MID").value
        DiffExit     = ac.getScriptSetupValue("DIFF_EXIT").value
        bmigsetting  = ac.getScriptSetupValue("BRAKE_MIGRATION").value
        DiffExitSpeed = ac.getScriptSetupValue("DIFF_HISPD_SWITCH").value
        ramp         = ac.getScriptSetupValue("BMIG_RAMP").value
        FHSystem.FuelTarget = ac.getScriptSetupValue("FUEL_TARGET").value
    end

    PitLimiter = car.manualPitsSpeedLimiterEnabled or car.isInPitlane

    if (CarPhysics.speedKmh < 1 and CarPhysics.clutch < 0.05)
    or (PitLimiter and CarPhysics.speedKmh < 10) then
        startmode = true
        TimerStart = 0
    end

    if TimerStart < 20 and CarPhysics.speedKmh < 20 then
        TimerStart = TimerStart + dt
    else
        startmode = false
    end

    if IGMode < 2 or ECUTimer < 3.1 then
        startmode = false
    end

    Ignition.Mode             = IGMode
    FHSystem.AntiStall        = antistole
    FHSystem.StartMode        = startmode
    FHSystem.BrakeMigration   = bmigsetting
    FHSystem.BrakeMigrationRamp = ramp
    FHSystem.DiffEntry        = DiffEntry
    FHSystem.DiffMid          = DiffMid
    FHSystem.DiffExit         = DiffExit
    FHSystem.DiffExitSpeed    = DiffExitSpeed

    script.enginecontrol(dt)
    script.superclip()

    if ECU.HedeSystemMessage ~= 1 and not ac.getSim().isReplayActive then
        script.systemmessage(dt)
    end
end
