================================================================================
  PAVER 6908 V1.6 - Tracked Asphalt Paver for Dirt Town
  Version: 1.6  |  Author: Samuel Deveault
================================================================================

OVERVIEW
--------
PAVER 6908 V1.6 is a heavy commercial tracked asphalt paver for Dirt Town 0.2.0.
It lays smooth, clean, 40% pre-compacted hot asphalt mats that can then be
finished to 100% solid road with the Compactor roller.

WHAT'S NEW IN V1.6
------------------
- Fixed Multiplayer Guest Paving Relay (Hotfix for V1.5):
  - Replaced `not machine.occupied()` check (which was always false whenever any
    guest sat in the paver!) with Dirt Town's native `machine.is_copy()` check
    so the host's relay runs reliably whenever a remote guest drives the paver.
  - Guests can now signal `pave_sync` to the host even if the guest does not
    have Mod Loader installed (as long as the host runs Mod Loader 2.4+).

WHAT'S NEW IN V1.5
------------------
- Fixed "Auto Height / Grade Hold" Turning Off After a Few Seconds:
  - Removed conflicting TOML `ask` binding on `ram_lift` so Grade Hold has sole
    control of screed elevation while engaged.
  - Added explicit `hold` toggle binding (`/` / Pad A / Right Stick Btn 7) and
    `releases = "hold"` on `[[grade_hold]]`, plus increased `offset_max` to 3.0 m.
  - Rebound Gamepad Screed Raise/Lower from `RS Y` to `LB + RS Y` so extending
    the left screed (`-RS X`) or right-stick drift never cancels Grade Hold.
  - Raised manual lift override deadzone to 0.35 with a 0.18 s sustain filter.
- Fixed Multiplayer Guest Paving Pile Bug:
  - Guest paving now primes position on activation and only lays asphalt while
    actively driving forward (never dumps a pile while stationary when pressing K).
  - Host relay derives screed coordinates strictly from root `frame` + screed
    angle (immune to remote child-body replication jitter), clamps target height
    against live terrain height, and debounces brief network blips (0.5 s).
- Fixed "DLL Error" / Fallback Support:
  - Added automatic fallback using Dirt Town Mod Loader's built-in `terrain` API
    if `paver_6908_bridge.dll` is blocked or inactive on a different game build.
  - Clear installation prompt if Dirt Town Mod Loader 2.4+ is missing, and
    clarified that `[L]` refills the virtual hot-mix hopper (dump trucks add
    visual material).
- Bumped official Format 2 mod version to 150 (save-safe IDs preserved).

PREVIOUS (V1.4)
---------------
- Fixed Large Custom Map Paving (Cedar Creek & 4096x4096 maps): Moved terrain
  strip deposition out of Luau's 20 ms per-step watchdog into an async ML_TICK
  queue in paver_6908_bridge.dll so paving never stops after the first strip on
  large custom maps.
- Improved Hard-Base Paving: Paving over rock, concrete, or shallow bedrock
  now lays a clean asphalt mat on top instead of skipping cells.
- Major 3D Visual Overhaul (Blender 5.3 + Baked Vertex AO, ~19.6k tris):
  - Auto-smoothed normals + 32-ray baked Ambient Occlusion (zero FPS cost).
  - Real twin-flight helical auger, toothed 12-tooth rear sprockets, optimized
    beveled poly-pad track shoes, and clean convex hopper apron.
  - Identical high-detail operator consoles with LCD displays, chrome toggle
    switches, and sculpted ergonomic pistol-grip joysticks.
  - Rounded suspension bucket seats with steel recliner brackets and armrests.
  - Legend HD screed details: NEMA electric heat cabinet, dual electric
    vibrators, central crown turnbuckle, side remote control boxes, sonic auger
    sensors, and visible chrome telescopic guide tubes when extended.
  - Hood & exterior details: cyclone diesel air pre-cleaner, front LED work
    lights, washdown hose reel, 3D "PAVER 6908" side lettering, DOT reflective
    conspicuity tape, and rear tail/turn lamps.

KEY FEATURES
------------
- Variable Paving Width (2.44 m to 4.58 m): Independent hydraulic left and
  right screed extensions let you match narrow driveways or wide highways.
- 2-Axis World-Horizon Self-Leveling Screed: Automatically keeps the screed
  level front-to-back and side-to-side over uneven terrain, with optional
  manual cross-slope tilt (+/-12 deg).
- Grade Hold Ready: Locks the screed sole directly to your grade sticks plus
  your chosen asphalt mat thickness (4 cm to 30 cm, default 10 cm).
- True 3D Slope Matching: Follows both cross-slope tilt and longitudinal road
  grade so uphill and downhill paving passes meet seamlessly at the exact same
  elevation.
- Clean Asphalt Finish: Automatically firms the sub-base, sweeps loose dirt
  and gravel debris out of the paving path, and clears grass/vegetation under
  the new mat.
- Low-Ground-Pressure Tracks: Smooth rubber-pad tracks designed to roll over
  gravel shoulders and freshly graded sub-bases without churning rocks onto
  paved surfaces.
- Dual Hopper Refill Options: Fill the 40 m3 front hopper from a dump truck,
  or press [L] for an instant $1 refill.
- Animated Operator & Full Audio: Seated driver with live dual-joystick hand
  IK, unobstructed 1st-person camera, diesel engine loops, hydraulic pump
  whine/relief, and track audio.
- Screener Hot-Mix Support: Also enables converting dirt, sand, gravel,
  moraine, clay, topsoil, or roadmix into hot asphalt through the Screener.


REQUIREMENTS
------------
1. Dirt Town 0.2.0 (public branch, Format 2 official mod support).
2. Dirt Town Mod Loader 2.3 or newer (version.dll placed next to dirttown.exe):
   https://github.com/veilednet/DirtTownModLoader


INSTALLATION (SINGLE ZIP - NO MANUAL APPDATA COPY NEEDED)
----------------------------------------------------------
Make sure Dirt Town Mod Loader 2.3+ (version.dll) is installed first.

Option A - Drop the ZIP (Recommended):
  1. Copy PAVER_6908_V1.5.zip directly into:
     <Your Steam Library>\steamapps\common\Dirt Town\mods\
     (Do NOT copy it into %APPDATA%\Dirt Town\...\mods\ alone -- Mod Loader
     must load the ZIP from the Steam game's mods\ folder so the asphalt
     paving bridge DLL and Mod Loader APIs are active!)
  2. Start Dirt Town. Mod Loader automatically installs the PAVER 6908 V1.5
     official machine, activates the asphalt paving bridge, and applies the
     hot-asphalt material tuning.

Option B - Manual Extract:
  1. Extract the "mods" folder from PAVER_6908_V1.5.zip directly into your
     Dirt Town game folder so you have:
     <Dirt Town>\mods\paver_6908_v1\mod.toml
     <Dirt Town>\mods\paver_6908_v1_asphalt\mod.toml
  2. Start Dirt Town.

To spawn or buy the paver in-game:
  - Open the Forward Station / store catalog (or Mods list) and order
    "PAVER 6908 V1.5".

To disable or uninstall:
  - Rename PAVER_6908_V1.5.zip to _PAVER_6908_V1.5.zip (or delete it from mods\).


CONTROLS
--------
Action                        Keyboard          Gamepad          Dual Sticks
----------------------------  ----------------  ---------------  ------------------------
Drive Forward / Reverse       W / S             RT / LT          -Left Y
Steer Left / Right            A / D             LS X             Left X
Brake                         Space             D-Pad Left       Left Button 2
Screed Raise / Lower          Up / Down         LB + RS Y        Right Y
Screed Cross-Slope Tilt       Left / Right      -                Right X
Left Screed Extension         Q / E             -RS X            Right Hat Left / Right
Right Screed Extension        X / Z             D-Pad Down / Up  Right Hat Up / Down
Asphalt Paving ON / OFF       K                 Y                Right Button 2
Refill Hopper ($1)            L                 X                Right Button 3
Asphalt Thickness (+2 cm)     PageUp / U        -                -
Asphalt Thickness (-2 cm)     PageDown / Del    -                -
Grade Hold                    /                 A                Right Button 7


HOW TO PAVE A ROAD (QUICK START)
--------------------------------
1. Prepare your roadbed and place Grade Sticks along the route (optional;
   manual paving without grade sticks also works).
2. Enter PAVER 6908 V1.3 and press [L] to fill the hopper (40 m3 for $1), or
   back a dump truck up to the front hopper to load it physically.
3. Adjust your paving width using [Q]/[E] (left extension) and [X]/[Z] (right
   extension) anywhere from 2.44 m to 4.58 m.
4. Set your desired asphalt thickness with [PageUp]/[PageDown] (4 cm to 30 cm;
   10 cm default).
5. Engage Grade Hold (or lower the screed manually with [Down]). The screed
   automatically levels itself and tracks (Grade + Asphalt Thickness).
   - Need a banked turn or crowned road? Tap [Left]/[Right] to set a custom
     cross-slope angle; the asphalt follows the tilted screed plane.
6. Press [K] to switch Asphalt Paving ON and drive smoothly forward with [W].
   (Note: Paving automatically pauses whenever the screed is raised high for
   transport over bumps or ramps.)
7. Once paved, run the Compactor roller over the fresh 40% pre-compacted mat
   to compact it to 100% finished road!


TROUBLESHOOTING
---------------
- "Requires Dirt Town Mod Loader 2.4+ (install version.dll)":
  You must install Dirt Town Mod Loader 2.3+ / 2.4+ (version.dll placed next to
  dirttown.exe) and place PAVER_6908_V1.5.zip inside <Dirt Town>\mods\ (NOT
  directly inside AppData\Roaming\Dirt Town\...\mods\).
- Note on [L] Hopper Refill: Pressing [L] instantly refills the virtual 40 m3
  hot-mix hopper for $1 (the physical front hopper only fills visually when
  loaded by a dump truck).
- Check <Dirt Town>\mods\modloader.log for lines starting with
  "paver_6908_bridge:" to confirm the bridge loaded cleanly.
- If upgrading from an older version, remove the old PAVER_6908_*.zip from
  <Dirt Town>\mods\ and replace it with PAVER_6908_V1.5.zip (your existing
  saved paver is preserved!).
- Multiplayer: Both host and guests must have PAVER 6908 V1.5 installed; the
  host must have Dirt Town Mod Loader 2.3+ / 2.4+ active so guest paving syncs
  authoritatively to all players. Drive forward after pressing [K] to lay mat.

CHANGELOG
---------
v1.3:
  - Added multiplayer guest paving support via host-authoritative synced relay
    so non-host players can lay asphalt that replicates to all players.
v1.2:
  - Fixed render.luau joystick animation error (now uses render-safe speed APIs).
  - Hardened automatic material-palette detection across all maps (prevents
    false-positive table matches on maps with different material indices).
v1.1:
  - Full Dirt Town Mod Loader 2.4.0 support via native ML_TICK event subscription
    (while keeping automatic fallback for Mod Loader 2.3.x).
================================================================================
