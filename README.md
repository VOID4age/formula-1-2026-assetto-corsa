# assetto-corsa-scripts

Physics and systems Lua scripts for Assetto Corsa car mods,
written using the Content Manager Custom Shaders Patch (CSP) API.

## Scripts

### `script.lua` — RSS Formula Hybrid X 2026 Physics Script (v5.3)

A comprehensive physics script for the RSS Formula Hybrid X 2026
mod, implementing systems that replicate real F1 hybrid car behaviour.

**Superclip speed-limiting system**

Implements gear-specific top speed governors for 7th and 8th gear,
triggered by ERS deploy state and battery level.

- **8th gear** (285 km/h limit): activates on sudden KERS input
  drop (>0.30 delta) or battery below 0.5 kJ threshold. Applies
  a brake nudge (max 0.07) and forces -0.88 harvest input. No
  gas cut — aero drag and harvest do the work gradually.
- **7th gear** (261 km/h limit): gates on no-deploy mode
  (kersInput < 0.08). Same gradual approach as 8th with slightly
  higher brake authority (0.10) to offset additional engine pull
  in the lower gear.
- Speed application uses **cubic hermite smoothstep interpolation**
  (`t² × (3 - 2t)`) for smooth, progressive force ramp rather
  than abrupt intervention.

**Differential control**

Dynamic differential map switching based on G-force vectors from
the physics engine. Reads longitudinal G-force (`gForces.z`) to
detect cornering phase and switches between three driver-adjustable
maps (Entry, Mid, Exit/High-speed) accordingly. Supports two
button-layout modes depending on controller configuration.

**Brake migration**

Dynamic brake bias adjustment mapped to pedal input through a
configurable ramp threshold. Adjustable via controller buttons
at 0.5% increments. Applied through `controllerInputs[0]`.

**Engine control**

Full ignition sequence simulation with timer-gated states:
ignition key → ignition armed → starter motor RPM ramp → engine
live. Includes pit lane RPM management and auto-start logic for
race sessions. Detects and disables anti-stall once the clutch
is released.

**Shared memory**

Uses `ac.connect()` to expose system state via named shared memory
structs, allowing other scripts (display, dashboard, external tools)
to read and write ECU state, ignition mode, diff settings, brake
migration values, and fuel target without coupling.

## Technical notes

- Written for the CSP Lua scripting API (no external dependencies)
- Player-only execution gated on `car.index ~= 0`
- All physics writes go through `ac.accessCarPhysics()` — direct
  manipulation of brake, clutch, gas, RPM, and controller inputs
- Shared memory namespaced per car index to support multiplayer
  without state collision
- Debug output via `ac.debug()` for in-session telemetry inspection

## Environment

- **Simulator:** Assetto Corsa with Content Manager + CSP
- **Target mod:** RSS Formula Hybrid X 2026
- **Language:** Lua 5.3 (CSP runtime) 
