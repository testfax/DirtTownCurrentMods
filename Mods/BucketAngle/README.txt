BUCKET ANGLE 1.3.2  |  DIRT TOWN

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
Windows x64, Dirt Town 0.2.0, Steam build 27290801 (5c25db8fe242).
Requires Dirt Town Mod Loader 2.4.0 or later supporting that build.
https://github.com/veilednet/DirtTownModLoader/releases

1. Close Dirt Town completely. The gauge is fitted when the model loads.
2. Put BucketAngle.zip into the mods folder beside dirttown.exe. Replace
   the previous zip. If you installed an extracted copy, move the old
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

Offline tests used the Windows DLL, the game's controls menu and F1 list
builder, simulated devices and a test cab. They covered keyboard, gamepad,
joystick, clearing and reassigning a binding, stationary returns, payload
conversion and manual overrides. The rendered panel and live gameplay have
not been verified in a running game.

SOURCE
C++ source and standalone tests are in docs\source. The mod uses API 5 of
the Dirt Town Mod Loader SDK. To build with Zig 0.17.1, extract the mods
folder into a development folder with the loader SDK. Run this command
from mods\BucketAngle\docs\source

zig cc -target x86_64-windows-gnu -std=c++17 -shared -O2 -s -fms-extensions -fno-rtti -I../../../mod_loader/sdk BucketAngle.cpp -o BucketAngle.dll

For the standalone tests on a 64-bit development machine, compile tests.cpp
as a separate C++17 executable with assertions enabled.
