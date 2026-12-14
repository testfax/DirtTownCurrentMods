DIRT TOWN GAUGES 2.1.9  |  DIRT PHYSICS  |  BUCKET ANGLE

PARKED WHEELS AND TRACKS
Dirt Physics is on by default in single player and on the multiplayer host.
It works independently of Bucket Auto Level and does not need a driver or
the parking brake. Guests leave ground changes to the host.

Park for 15 ticks (0.25 seconds at 60 Hz). On a machine with two
recognized roller rows, the mod records the ground beneath the machine,
including between the tracks and near the ends. When you pull away,
the mod follows the tracks until you clear the original parking area.
Dirt can settle behind you as each cell clears. A stop partway through
starts a new parking area after 15 stationary ticks.

The mod only limits new buildup. It cannot remove a mound that has already
settled. Existing terrain still supports the vehicle and the blade still
contacts dirt. Extra-long attachments can extend past the estimated area.
Other tracked machines and tires keep the previous parking protection.

PARKED EXCAVATOR
Version 2.1.9 checks light, steady dirt pressure in the attached bucket
of an unoccupied excavator. Once the game puts every linked body to
sleep, the mod can skip a repeated small push from the grains. A driver
returning, movement, an awake body or a substantial load change lets
the normal reaction through. The mod never forces the machine to sleep.

Leave some dirt in the bucket, get out on the mound, and watch for 20
seconds or longer. Re-enter and check digging and unloading. In the log,
"Dirt Physics excavator rest ready" confirms installation. Look for
"Dirt Physics steady excavator bucket load" and then
"Dirt Physics skipped a sleeping excavator bucket push" to confirm the
filter took effect. If the game layout changes and cannot be verified,
the optional reaction check stays off.

PILE APPEARANCE
Version 2.1.8 curves the side slopes around the back of the dozer.
When the axles on both tracks agree on its direction, the rear slope
starts 50 cm beyond the last roller. The extra clearance at the blade
stays in place. If the direction is unclear, the slope starts beyond
the longer clearance at both ends. Other tracked machines retain the
2.1.6 profile. Leave pile blend and bank settling on for the dozer taper.
Grains can remain loose where solid ground would lift the dozer.
This update preserves existing terrain and does not wake sleeping grains.

Damping from 2.1.5 remains active. The mod watches the
bank beside the cab and behind the dozer for two rises and falls of about 4 cm or more in the
same spot within 180 ticks. It briefly limits refilling there, then opens
the limit gradually. The adjustment lasts at most one second at 60 Hz.
It ends when the machine pulls away. The mod watches ground height. Loose
grains over the machine may remain loose while it is parked. Driving away
lets those grains settle where the game finds room.

TESTING
Use fresh ground. Park for a second and dump behind the dozer.
Check for a seam across the back and around both corners.
Move the bucket clear. Watch the pile for several seconds while parked,
then pull forward. Look for lifting as the treads start moving and check
that dirt can settle behind the machine. Test reverse on another patch.

In mods\modloader.log, look for "Dirt Physics dozer bank taper active"
after parking. A positive rear cell count confirms that the shorter
rear clearance is active. If identification fails, the mod uses the standard
tracked profile. Test on a fresh pile. Existing ground is preserved.

"Dirt Physics bank settling opened" indicates
that a full exterior cell gained room. "Dirt Physics bank fill observed"
indicates that the surface rose above the original limit in such a cell.

Look for "Dirt Physics underbody protection ready"
and then "Dirt Physics drive-off protection active". These are logged once
per session. "Dirt Physics compact pile blend active" confirms that the
exterior slope was prepared. "Dirt Physics pile damping ready" means
monitoring has started. "Dirt Physics pile damping at tick" reports the
location of repeated changes, low and peak heights and the number of cells
with additional limits. Reports are spaced at least 300 ticks apart.

The options default to on in mod_configs\BucketAngle.ini. Restart the
game after changing any setting.

excavator rest = off Keep stock bucket reactions when sleeping.
bank settling = off  Restore the 2.1.5 exterior limits.
pile damping = off   Remove limits on repeated rises and falls.
pile blend = off     Remove the transition, bank settling and damping.
loose dirt = off     Let the game process every loose grain.
dirt physics = off   Turn off all soil changes and keep the gauges.

BUCKET AUTO LEVEL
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
2. For the ExtractToMods ZIP, extract its BucketAngle folder into the
   mods folder beside dirttown.exe. Replace both BucketAngle.dll and
   mod.toml. Move any older BucketAngle ZIPs out of mods.
   For the full BucketAngle.zip from build.py, place that ZIP intact in
   mods instead and remove any extracted copy first. Extracted folders
   have priority.
3. Start Dirt Town, enter the wheel loader and look up and right.

The loader is separate. To uninstall, close the game and remove the
BucketAngle folder or ZIP that you installed.

CONTROLS
The in-game binding replaces the previous INI shortcut. If you customized
the shortcut in version 1.1, assign it in the Loader controls. Clearing the
in-game binding disables that input. The INI setting is used only if the mod
cannot register its switch. Open the Controls screen and check the entry
"Controls menu read Bucket Auto Level" in mods\modloader.log if needed.
The Bucket Auto Level hooks line shows F1=1 when the panel hook is active.

AFTER A GAME UPDATE
Version 2.1.9 locates game functions and vehicle fields once at startup.
It keeps the results in memory for that session. A new game ID alone
does not disable Gauges. A changed game layout can still need an update.

Look for "BucketAngle" and "Startup discovery" in mods\modloader.log.
The line shows the game ID, elapsed time in milliseconds and which
checks passed. A 1 means the matching layout was found. Check the next
lines for the hooks that were installed.

The 2.0.1 fix for Cab=0 is included when Mod Loader 4.0.0 handles file overrides.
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
- If the shared loader layout is ambiguous, the cab and auto level stay off.
- Dirt Physics checks the pressure and deposit routines separately from
  the loader layout. If either check fails, soil handling stays stock.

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

Offline checks targeted Dirt Town 0.2.0 public build 27366926. Tests
used recorded terrain samples and simulated height changes, travel,
deposits, re-parking and loss of contact. Live gameplay, other soil mods
and multiplayer still need in-game verification.

SOURCE
The matching 2.1.9 source archive includes the C++ sources, build.py
and build instructions. The full ZIP also includes docs\source.
