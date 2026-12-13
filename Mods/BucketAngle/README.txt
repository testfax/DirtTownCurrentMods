BUCKET ANGLE 2.0.1  |  DIRT TOWN

Open Controls, choose Loader from the dropdown and scroll to Switches.
Select Bucket Auto Level below Respawn to assign a key, gamepad or joystick
button. The default is Left Alt + L.

In the wheel loader, expand the shortcut panel with F1. Bucket Auto Level
appears below Bucket with the binding for the active input device. Changing
the binding in Controls updates the panel. An unbound device has no row.

Press once with the engine running to return the attached tool to 0 degrees,
even with the arm stopped. AUTO lights up on the dial. The switch works
with any attached tool. Once level, it corrects only while you raise or
lower the arm. Press again to turn it off. Leaving the loader turns it off.

Manual curl or dump cancels the initial return immediately. Auto leveling
can still assist the next lift or lower. The initial return stops if the
attachment changes or goes four seconds without measurable progress.
An empty coupler shows MOUNT and its angle. No correction is sent without
an attachment.

OVERHEAD INSTRUMENTS
Look up and right. The 110 mm angle dial and the smaller digital payload
gauge share a single roof bracket, up to 405 mm right of the wheel.
The dial centre sits 141 mm below the roof. The longer stem puts both
gauges 30 mm lower than in version 1.3.0 to clear the cab trim.

The upper display reads the game's loader payload in metric tonnes (t),
rounded to 0.01 t (10 kg). It excludes the attachment's own mass and
works with auto level off. An empty bucket reads 0.00 t. Dashes indicate
no attachment, invalid data or a load beyond the 99.99 t display range.
The display can only show what the game counts as loader payload.
Loose objects on forks may not contribute to this value.

At zero the needle points straight left along the green reference.
Curling up moves the needle above the line toward +46 degrees. Dumping
moves it below the line toward -55 degrees. The needle and the signed
readout stop at those limits. The limits affect only the display.
The angle digits turn green within half a degree of level.

INSTALL OR UPDATE
Windows x64. Install Dirt Town Mod Loader 4.0.0 or a later version
that supports your game build. The loader must recognize the game
before it can load native mods.
https://github.com/veilednet/DirtTownModLoader/releases

1. Close Dirt Town completely. The gauge is fitted when the model loads.
2. Put BucketAngle.zip into the mods folder beside dirttown.exe. Replace
   the previous zip and leave the new one intact. Move any existing
   mods\BucketAngle folder out of mods so it cannot take priority.
3. Start Dirt Town, enter the wheel loader and look up and right.

The Windows DLL is inside the zip. The loader is separate. To uninstall,
close the game and remove the zip. The mod leaves game files on disk intact.

CONTROLS
The in-game binding replaces the previous INI shortcut. If you customized
the shortcut in version 1.1, assign it in the Loader controls. Clearing the
in-game binding disables that input. The INI setting is used only if the mod
cannot register its switch. Open the Controls screen and check the entry
"Controls menu read Bucket Auto Level" in mods\modloader.log if needed.
The Bucket Auto Level hooks line shows F1=1 when the panel hook is active.

AFTER A GAME UPDATE
Version 2.0.1 locates game functions and vehicle fields once at startup.
It keeps the results in memory for that session. A new game ID alone
does not disable Gauges. A changed game layout can still need an update.

Look for "BucketAngle" and "Startup discovery" in mods\modloader.log.
The line shows the game ID, elapsed time in milliseconds and which
checks passed. A 1 means the matching layout was found. Check the next
lines for the hooks that were installed.

Version 2.0.1 fixes Cab=0 when Mod Loader 4.0.0 handles file overrides.
Look for Cab=1, then reader=Mod Loader (or reader=game without overrides)
and "Cab hooks ready". When the model loads, look for "Mounted overhead
instrument". "First 3D cab instrument submitted" confirms the mod sent
the instrument to the game for drawing.

- If the loader skips the game build, check for a loader update.
- If the payload field cannot be verified, the display shows dashes.
- Unrecognized tools use the generic TOOL label.
- If native controls are unavailable, use the loader shortcut (Alt+L
  by default). A missing F1 entry alone does not disable the shortcut.
- If the hydraulics check fails, auto level stays off. If the cab
  check fails, the original mesh is left alone. The two features
  can run separately when the shared vehicle layout is understood.
- If the shared layout is ambiguous, the mod installs no hooks.

COMPATIBILITY
The mod adds a rigid visual part to the rear cab's mesh in memory. It fits
the bracket to the front-right roof, using the cab volume
if the roof triangles cannot be located. The plate has no collision body.
The instrument needs a compatible wheel loader cab and is visible only in
the camera's line of sight. There is no separate HUD overlay.

The controller uses the tool's forward axis. A custom attachment with an
offset working edge can have a different physical zero. Hydraulic limits,
contact and fast movement can prevent the attachment from reaching zero.
The game's hold, float and coupling routines take priority. In multiplayer
the mod checks that your game simulates the loader before enabling control.

Offline verification covered Dirt Town 0.2.0 Steam builds 27290801 and
27345207. All ten hook targets matched on both. Cab checks passed with
the stock reader and a simulated loader override. Tests covered simulated
controls, cab mounting, payload, manual override and automatic return.
Live gameplay and multiplayer have not been verified.

SOURCE
Find the C++ sources in docs\source. For the build script and offline
compatibility checks, use the full source from the GitHub release.
https://github.com/testfax/Dirt-Town-Gauges/releases/tag/v2.0.1
