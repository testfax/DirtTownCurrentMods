0.7.0 for Dirt Town 8bc760ee0dcf

Changes in this build
Both elbows, the tee, cross and half pipe now check each 25 cm patch
of backfill separately. Dirt at the sides alone no longer enables
concrete support across the whole section. A nearby digging tool
withdraws shallow support as you uncover the pipe.

Keep your INI. Test a fresh fitting on clean ground with dirt only.
Check the bucket after scraping the uncovered joint. The mod leaves
existing concrete in the save alone, including old deposits that
cannot be traced to a fitting.

Look for "exposed support rows withdrawn" in Mods\DirtTownPipeCoupling.log.

Climbing and disconnecting
The 45 degree elbow and the two straight sockets of the tee have
thicker collision walls and a narrower seam. Test by walking and
jumping against a joint from both sides on a copy of the site.
This build does not move the character or reset a stuck player.

Alt+J checks both collars at 4, 22 and 40 cm from the seam. For
a level large pipe, leave no more than about 37 cm of soil above
the pipe bottom at the sides. Clear the top and shoulders too.
This rule is built in. The protective cover setting controls damage.

Digging out a pipe
A buried section protects the entire piece, even when the bucket
touches a bare end. Clear the cover and both banks to expose it.
Protection is checked separately for each pipe and fitting.
The host uses the existing minimum_protective_cover_mm setting.

Disconnecting after damage
A destroyed fitting releases its own joints automatically. A loose half
moves away from the former connection when it breaks off.

Alt+J applies to the two pieces named on the card. After a cut, look
for Disconnected on that pair. When the last fitting unlocks, it can
slide clear by disconnect_gap_mm (100 mm by default) if there is room.
If it cannot slide, the joint still releases. Other joints stay coupled.

On a test site, connect a tee, a 45 degree elbow and a 90 degree elbow.
Break the 90, then walk into a loose half without a vehicle nearby.
Disconnect the 45 from the tee and reconnect it. If something goes wrong,
keep Mods\DirtTownPipeCoupling.log and the game dump from the same run.

Backfill and broken fittings
The game can use concrete as an internal support under buried pipes.
The mod checks the banks along each section and limits support to
individual cells with cover or supported grains.
Test on a copy of the site. Bury the middle of a fresh tee, leave its
ends exposed, then dig it out. Check the open ends and the recovered dirt.

Physics log
Mods\DirtTownPipeCoupling.log starts fresh each launch. It records joint,
backfill, damage and debris events. It records body creation and release.
Keep this file before restarting if reporting a bug.
Mods\modloader.log still shows startup and errors. It also receives physics
messages if the dedicated file cannot be written.

Disconnecting in sequence
When you remove a creek pipe, grounded fittings still joined to one another
keep their existing ground locks. Lifting, losing support or removing the
last link ends this extra protection. You can reconnect a seated creek pipe
to the remaining run from either selection with Alt+J.

Reconnecting assemblies
Disconnect only the joint you want to open. The remaining fittings keep
their original roll and request new physical constraints when released.
A stationary reconnect checks support on both connected runs. Only the
last disconnected pair can reuse existing lateral settlement, limited to
final_offset_mm plus settle_movement_mm. Moving either piece cancels it.
If both directions fail, check DirtTownPipeCoupling.log for "Reconnect blocked".
A grounded tee, elbow or cross farther down a run can stay attached when
you reconnect an already seated joint. Real movement still requires clearance
and a movable assembly. Use the same version on the host and guests.
Press Alt+J again to reconnect a clear joint. Ends already seated within
the host tolerances can reconnect in place when one side is grounded.
Small overlaps and small gaps are measured the same way. Larger offsets
within reach still need room to align. Alt+L swaps the moving side.

Backfill
The fixed layer under backfill now uses the stock Creek Pipe radius.
This keeps the support inside the ribs. Open ends retain their clearance.
The update does not rewrite previously saved terrain.
The game receives terrain cutouts for the tee, cross, both elbows and half pipe.
The original soil, save format and water routing are unchanged.
The game can still record a fixed layer inside a buried pipe to carry backfill.
An open fitting alone does not create a new water outlet.
Test on a copy of the site. Bury a fresh tee with two connected ends.
Check the open mouth while dumping, then after settling and after excavation.
Check modloader.log for "Native fitting cutouts ready" at startup and
DirtTownPipeCoupling.log for "Backfill: rendering" when a seated fitting is drawn.
Clear both sides of the selected joint before disconnecting with Alt+J.
Dirt on a distant section of the pipe does not lock a clear joint.
The exposed section of an elbow now checks its own banks before closing
the terrain underneath backfill. Dirt Town still uses a fixed layer for
buried pipe volume. The mod does not convert poured dirt to concrete.
Test the 45 degree joint on a copy of your site. Dig out both collars
before disconnecting. Check the open ends and the ground after lifting.
Look for "Pipe interior terrain guard ready" and "0.7.0 ACTIVE".
Look for "Creek Pipe backfill guard ready" on startup and check
DirtTownPipeCoupling.log for "preserved laid fitting" during use.
Test on a fresh site before using a copy of a save. Previously sunken pieces are not repositioned.

Half-Length Creek Pipe
5.335 m straight section with the full 1.6 m bore. Weighs 700 kg.
Buy in Forward Station > Shop > Materials for $1,000 by default.
In the editor select HALF CREEK PIPE. Use Reverse pipe to swap ends.
The host or solo player can edit price_half in mod_configs/DirtTownPipeCouplings.ini.
Install this build on all PCs before joining. Check modloader.log for
"MP42 FITTINGS READY. All five items registered once."

DirtTownPipeCouplings 0.7.0 MP42 for Dirt Town

Rock claw and backfill
Check modloader.log for "Bidirectional contact checks active."
Track and bucket hits can arrive from either side of the contact.
The host counts mirrored reports once. "Impact body" identifies the
source and the following wear line reports exposed load and damage.
A "Crushed fitting" line confirms removal from the machine list.

The jaws can hold a pipe or fitting without the squeeze crushing it.
Pressing a piece against the ground or another object can still break it.
The host counts the push resisted by that surface. Other machine hits and
wheel or track loads still count. The claw does not gain lifting capacity.

Chain attachment points
Coupling hides the end hooks on both sides of the joint. Each free end
and the center lifts stay available. When a joint releases, the surviving
ends return automatically wherever the game permits a chain. Look for
"MP42 coupled end hooks ready" in modloader.log.

Creek pipe backfill
On 8bc760ee0dcf the game processes each section of the elbows, tee,
cross and half pipe in its creek pipe terrain pass. The grain collision
shapes follow each run. A laid creek pipe supports its attached fittings
while backfilling. Resting fittings use the game's static creek pipe
lock and recover their original collision layer when released.
Connecting a lift chain or gripping with the rock claw
releases this shared support. Dirt cover is checked on each piece.
Removing a piece releases its terrain limits
and leaves the dirt in place. A destroyed fitting releases its joints
and sheds debris, including when placed by the map editor.
Use the complete package on every PC. Check modloader.log for
"MP42 Creek Pipe impact checks ready". The host checks the recorded
machine impulse against existing loads once per piece per tick. Both
pipe sizes and all five custom pieces use the same Creek Pipe wear function.

The host samples settled terrain along the half pipe, bends and branches. A fitting
at rest can lock into the soil. Dig out the surrounding soil to release
it. The same protective cover setting still controls crush protection.
Loose grains alone do not count as solid cover. If fill from an older
save is asleep, disturb it before testing with a fresh load.
Look for "MP42 fitting soil checks ready" in modloader.log.

Use the complete folder on the host and guests. Look in modloader.log for
"MP42 rock claw load filter active" and "bundled pipes root". A separate
profile copy of pipes can override the updated fitting files.

Machine damage and prices
The host checks the live machine list for fittings while you drive.
You do not need to select a fitting or attach it to another pipe first.
Look for "MP42 live fitting scan and machine crush enabled" in the log.
Fitting contact, exposed load and damage appear in DirtTownPipeCoupling.log.

Use this same ZIP on the host and every guest. Earlier packages with
this version number have a different multiplayer settings message.
On 8bc760ee0dcf check modloader.log for 46 active game calls.

Both stock pipes, the half-length straight, the elbows, the tee and the
cross take damage from direct machine contact and wheel or track
pressure. The host calculates damage separately for each piece.
For a free piece with default settings, a steady 80 kN load breaks a
fresh piece in about 1.5 seconds. At 160 kN or more it takes about
half a second. Damage recovers when the load drops to 40 kN or less.

With the default setting, 300 mm of cover above the crown anywhere
on that piece protects the whole piece. Fill on both sides at the
same point also protects it when each side reaches 300 mm above
the pipe bottom. A single trench wall alone does not count. Setting
minimum_protective_cover_mm to 0 disables cover protection.
Once exposed, normal damage applies. Water, chain tension, connected
mass and the weight of fill do not add damage.

Stock pipes keep their normal break behavior. The five custom pieces
shed small chips as damage passes one third and two thirds.
When a fitting breaks, its own joints release and two large sections
and eight fragments fall away. The DLL includes 190 debris meshes.

The game can clear old debris batches. Broken pieces cannot
be reconnected or lifted by the original pipe attachment points.
Install this same build on the host and guests. The host sends break
events to current guests. Each PC simulates the debris locally.
Look for "MP42 fitting fracture meshes ready" in modloader.log.

With Dirt Town closed, edit mod_configs\DirtTownPipeCouplings.ini.
Mod Loader adds these settings automatically and preserves existing values.

crush_free_kn = 40
crush_locked_kn = 40    (fallback only)
crush_reference_ms = 1500
crush_min_ms = 500
crush_max_ms = 3000
minimum_protective_cover_mm = 300

price_elbow_90 = 500
price_elbow_45 = 500
price_tee = 500
price_cross = 500
price_half = 1000

The host sets fitting prices in whole dollars from 1 to 65535.
Stock pipe prices are unchanged.

Main menu content check
Includes the earlier itemIndex compatibility fix. Test in solo first.
At the main menu, the mod checks the five item IDs. If any are missing,
it requests one native content refresh using your game mod settings.
It never copies the pack to AppData. No second install is needed.

In modloader.log look for MP42 FITTINGS READY. If the pack was missing,
you should also see MP42 menu rescan requested and menu fittings after=31.
A value of 31 means the game found all five custom pieces.
Check Forward Station > Shop > Materials for the half pipe, elbows, tee and cross,
each listed once at its configured price. If any are missing or you get a launch error,
keep modloader.log and dirttown.log from the same session before restarting.

Beta for Dirt Town Mod Loader 4.0 or newer.

One-folder installation
Close Dirt Town. In Steam, browse Dirt Town's local files. Open Mods
beside dirttown.exe. Replace the old DirtTownPipeCouplings folder
with the folder from the ZIP. You should see this file directly inside the mod folder.

Mods\DirtTownPipeCouplings\DirtTownPipeCouplings.dll

Keep content\pipes inside this folder. There is no AppData installation step.
Replace the previous folder completely so the old content pack is gone.
Coupling settings
Dirt Town Mod Loader creates mod_configs\DirtTownPipeCouplings.ini from
the settings in mod.toml. Close the game before editing that INI. Restart
to load your changes. Each numeric entry gives the unit, default and valid
range. Invalid entries use their default. The loader adds new entries
to the existing INI when you start Dirt Town.

The host supplies the coupling limits for everyone in a multiplayer game.
Guests use the host's limits in memory. Everyone keeps their own shortcuts.
Install this same 0.7.0 on every machine. Older packages with the
same version number cannot read this build's multiplayer updates.
All values in the instructions below are defaults.

Chain lifting
The host keeps free, connected pipes mobile while a machine chain holds
the assembly. After movement settles, the host can realign small amounts
of drift across the whole run, including fittings. The correction stays
within the configured movement and rotation limits and checks clearance.
If a piece is locked, an end breaks, or the correction would move a piece
too far, the mod leaves that joint for manual inspection. Alt+K remains
available for manual alignment when the joint can be moved safely.

Connecting and disconnecting
Only the side that moves needs to be Free. The other side can stay locked
in dirt. A grounded or locked pipe can hold a completely airborne piece.
Press Alt+J to snap the ends together. Clear the joint and press it again to disconnect.
Alt+K aligns and couples. Alt+P previews a fitting without moving it.
Snapping covers all three straight pipes, both elbows, tees, crosses
and connected assemblies. Match a male end to a socket of the same size.
Green marks the moving side. White marks the side that stays in place.
The host checks the selected ends and verifies the fit before confirming
Connected. If the move fails, the mod attempts to restore the original
positions. In multiplayer, replace the mod on the host and all clients.
Two locked pieces cannot move. Free one of them before trying again.

The starting angle for straight pipes defaults to 15 degrees. The mod
checks the proposed position before moving the pipe. It samples the
underside against terrain and checks nearby pipes, chains and claw jaws.
The default tolerance for terrain overlap at the destination is 100 mm.
Keep the path clear of vehicles and props. The checks do not cover every
object or trace the entire path.

The in-game content pack is version 10. Keep it enabled on maps that
use these parts. Test on a copy of your save.

How the pack loads
MP42 passes the bundled content folder to Dirt Town's local pack reader.
If the active profile already has mods\pipes\mod.toml, that copy takes
priority. Pack discovery leaves profile files untouched. To test the
bundled files alone, close the game and move the previous workaround
folder outside the profile's mods folder.

In modloader.log, the MP42 machineType and itemIndex values mean
1 for the primary match, 2 for a verified alternate and 0 for missing.
The content registration line reports installed hooks. A later
"bundled pipes root" or "profile pipes/mod.toml present" line shows
which path reached the reader. Check dirttown.log for "loaded 'pipes' 10"
to confirm that the game accepted the pack.

When another mod has already hooked the pipe renderer, MP42 can verify
the layout using a second game call. The mod keeps the existing hook.
The log will say "MP42 shared pipe renderer verified through second
native call" when this fallback succeeds.

If Materials only shows the two stock pipes
Check the in-game Mods page for Dirt Town Pipe Couplings - Creek Pipe
Fittings (pipes, version 10). Enable it if needed. Check that the extracted
folder contains content\pipes\mod.toml. Avoid a second copy of the same
pack in another mods folder. Restart the game and open Forward Station
> Shop > Materials. The shop should show seven pipe items in total.

If any are missing, check modloader.log for "Materials models=31 registry=31
stock=3" and dirttown.log for rejected items. Include both logs and your
active mod list when reporting a problem.

Large Creek Pipe fittings
The elbows, tee and cross default to $500 each. The half pipe defaults to $1,000.
Find the same pieces in the map editor under Spawn > Loose. Use yaw
to rotate a marker. Use Roll Z at 180 degrees to flip the standard bend.

                       Female             Male           Chain targets
Half-Length Creek Pipe 1                  1                    6
90 degree elbow        1                  1                    6
45 degree elbow        1                  1                    6
Tee                    2 side sockets     1 stem               7
Cross                  2 opposite         2 opposite           8

All have a 1.60 m bore. Aim a chain above any opening or at one of four
body targets. These work like the stock hidden lifting points. Branches
have the two lateral points just beyond the center intersection so the
adjoining tube does not cover them. The shop raises the centerline to
at least 0.978 m above the ground at the drop point.

Map editor
Select a loose pipe or fitting. Height Y is a vertical offset in meters.
Zero rests on the ground. Drag to raise or lower the pipe, or Ctrl-click
and type a value between -10 and +10. Match height appears when a
vertical mismatch blocks a compatible pair. It adjusts the selected
part to the other end at the proposed snap position. Check [ready]
to complete the snap. The host still checks actual fit and terrain
support after spawning. Raised pieces may fall and buried pieces may shift.

When two wide sockets or two plain ends face each other, select a loose
straight pipe and click Reverse pipe. It swaps ends in place.
Yaw turns the marker on the map. Roll Z tips a fitting about its own Z
axis. Use 180 to flip a bend. Moving or rotating a part releases all its joints.
Both sides of each joint update together. Other branches stay coupled.
This also applies to Height Y, Roll Z, Reverse pipe and group moves.
Returning the part to its old position leaves it loose until you check
the appropriate Coupled box again. Stock pipes use the game's original
preview height plus your Height Y offset.

Select the loose part and bring its male end within 2 m of a socket,
or bring its socket to a male end. Both openings turn white when the
editor can snap them together. Check the Coupled box labeled [ready].
The selected part snaps in X, Z and yaw. Roll Z stays as you set it.
For two straight pipes, line them up to within 15 degrees first.
Red marks a blocked pair. Check the selection panel for the reason.
If a part has other joints, select its loose neighbor to do the moving.
When you select a Cross, numbers 1 to 4 float above the matching ends.
The numbers follow the Cross when it turns. Check the matching number
once to lock both ends of that joint. Select either piece to see the
checked end labeled [locked]. The unused ends stay available.
Clear either checkbox to release both ends without moving anything.
An aligned joint with a missing check can be completed from either side.

Map and game saves
Use Save in the map editor. Each new joint has the same ID stored on its
two ports in the map. Height and roll are stored with the placement.
Starting a game from that map loads the paired ports. Older map marks
without IDs still rely on alignment. To update those joints, uncheck
and reconnect them in the editor, then save the map.

The host saves the two machine names and exact ports for each joint
inside the normal .save file. That file takes priority over the map,
including when you disconnected every joint. No separate coupling
folder or text file is read or written. Keep backups of older saves
that relied on text files. All players should use this build.
Saving without the mod can remove the embedded data.
Changing a map does not rewrite a game already in progress.

On-foot coupling card
One card names the two ends at the joint and shows the current roll,
available actions and support issues. Alt+L updates the same card in place.
F1 is optional. Alt+P shows a blocked piece in red. Check the name
on the card to see which piece needs support.

Grounded and suspended pipes
One grounded or dirt-locked piece can hold the joint. Place the white
ring on that piece and move the green end to it. The moving piece can
be completely airborne. A center chain or claw is optional in this case.

Ground support means one sampled point on the underside comes within
100 mm of the terrain. Free ends may overhang. Walls alone do not count.
A locked piece can stay fixed through repeated connections and releases.
Only the moving piece needs to be Free.

If neither piece has ground support or a dirt lock, support each one
with a secured center chain or the two jaws of an attached rock claw.
Each additional member of a moving assembly needs its own support.
A suspended joint does not count as terrain for the next joint.

Multiple chains on a pipe are fine. Keep both openings clear at the
current and proposed positions. A chain at the far end or on another
branch is fine if its links stay clear. For support, secure the center
eye to a different body. The four body eyes on a fitting qualify.
End eyes, loose tails and hand-held chains do not supply support.

Lifting connected pipes
Secure both ends of the chain. You can hook a center eye, an end eye
or a fitting. The host checks every piece connected through intact
joints. A pipe resting on the surface can move with the assembly even
if only its neighbor is hooked. A pipe locked in dirt still anchors it.

Each piece keeps its normal mass. Dirt Town handles machine force,
reach, leverage, balance, ground contact and chain tension. For a long
load, try a lift closer to the center of mass. Disconnect with Alt+J
before lifting just one piece.

If a pipe breaks at a coupled end, the host removes that joint.
The other end can remain attached if it is intact. Detached pieces
can still bump each other or move if another chain pulls them.

Rock claw
Grip the barrel and keep both jaws clear of the joint. The person
coupling stands on foot at the wide socket. Hold the pipe still until
the host accepts the connection. A released pipe may settle or fall.

Grip detection uses the current jaw collision boxes and pipe shape.
It estimates contact geometrically and does not measure clamp force.
The two contact directions must be at least 120 degrees apart around
the pipe. The two nearest points along its centerline must be within
1.50 m of each other in 3D. The nearest surface of each jaw box must
be at least 82% of the modeled radius from the centerline and less than
4 cm beyond that radius. These tolerances account for the corrugations.
A nearby open claw or a single jaw cannot supply support. Keep jaws
out of the 8 cm zone on each side of the opening plane, across the bore
and rim. The mod checks both current mouths and the proposed joint.
This is not a sweep of the entire movement path. Give the pipe room.
If the grip opens before the host accepts the request, another support
method is required. A held piece can settle or fall after release.

Quick alignment checklist
- On foot within 4 m horizontally and 4 m vertically of the socket.
- Two different pieces, intact available male and female ends within
  2 m in 3D. With a fitting the bore difference must be under 1 mm.
- Keep the moving piece Free. A locked piece must stay fixed.
- Two stock straight pipes start within 15 degrees in 3D, relative to
  each other. Custom pieces use the fitting alignment rules.
- No chain, link or claw obstructing either mouth. Use the support rules above.
- Final alignment within 0.5 degrees, axial gap at most 10 mm, lateral
  offset at most 10 mm. The last two limits are independent.
- Multiplayer host repeats the checks. Preview drift for a fitting or
  assembly is limited to 50 mm of position and 1 degree per checked
  axis. The actual joint still has to meet the tighter final limits.

The log line "MP42 rock claw geometry=1" means the game layout was
recognized. It does not indicate that the claw is currently gripping.

How to seat a fitting
1. Bring a matching male end within 2 m of the female socket. Walk to
   the socket. A loose fitting can approach from any direction.
2. Press Alt+P to see the proposed position in cyan. Gold marks the other
   openings. Press Alt+P again to hide the preview. Neither pipe moves.
   Tap Alt+U or Alt+I to rotate one degree about the selected connection.
   Hold to keep turning. F1 lists the current rotation shortcuts.
3. Check the red piece against the support rules above. You can walk
   away and return to the same angle during this session. The preview
   closes when you leave the pair. Alt+P shows it again.
4. Press Alt+K to align and couple the green end to the white end.
   Alt+J also couples a supported pair and can release an existing joint.
   Both actions respect the selected roll even when the preview is hidden.
   The host checks support again before moving the selected piece.
   With one loose piece, only that piece moves.

The preview and rings draw behind game menus and dialogs.
The mod checks 25 sections per straight or bend and nine sections per
arm on a tee or cross. Samples can miss narrow bumps and
other objects. Keep the travel path clear.

Water paths
Coupled ends stay sealed. A complete route between two laid creek pipes
gets a full opening in both directions, including through multiple fittings.
Each end has one water partner. On a tee with three connections the two
side arms carry water. A cross with four connections has two independent
through paths. The game does not simulate mixing or splitting here.

Settings stay in mod_configs/DirtTownPipeCouplings.ini.
Use Dirt Town Mod Loader 4.0 or newer with support for your game build.
This package does not replace version.dll or change the game's files.

Controls > On Foot
Alt+J   Couple or uncouple the selected pair.
Alt+P   Show or hide a fitting preview without moving the pair.
Alt+K   Align and couple pipes or fittings.
Alt+L   Switch which pipe moves during alignment.
Alt+U   Rotate the visible fitting preview by -1 degree.
Alt+I   Rotate the visible fitting preview by +1 degree.

A locked pipe can stay fixed when joining or disconnecting at a clear joint.
Free the piece you want to move. Two straight pipes must start within 15 degrees of one another in 3D, including on
slopes. The initial angle limit does not apply to fittings. To reposition a single
piece independently, uncouple it first.

For a final fit the bend must be at most 0.5 degrees, the axial gap at
most 10 mm and the sideways offset at most 10 mm. Alt+J and Alt+K both snap new
connections into alignment. Give the selected pipe room to move.

Joining two connected sections on foot
When both ends already have other joints, Alt+K moves the green side
as a single assembly. The white side stays put. Alt+L switches sides.
Alt+P previews the selected section. Check the entire path for obstacles.
When both moves are possible, the smaller assembly is selected first.
The host checks every moving piece for support, dirt, chains and jaw clearance.
If a full tilt would put a distant pipe into the ground, a smaller pitch
correction can be used within the same 0.5 degree final limit.
The bottom right of the notice shows the moving assembly's weight.
Once joined, it shows the total weight of all connected pipes and
fittings in kg. Branches count once. Coupling adds no extra weight.

After coupling
Green Connected means the joint is locked. The host corrects drift on
movable pieces. A lift, a missing water reading or a change in flow
will not disconnect it. Use Alt+J to disconnect the selected joint.
Damaging an end or destroying a piece releases the affected connections.

Uncoupling aims for 10 cm between the end centers. A larger gap stays
unchanged. The host backs one pipe away along its axis without rotating
it. The free side can move if the other side is attached elsewhere.
If neither side can be moved safely, the link comes off in place.
Allow space at the far end. Terrain and nearby objects can affect
where a pipe settles.

Walk up to the wide female socket. Place a plain male end within 2 m
of that socket. Stand within 4 m of the socket
horizontally and within 4 m vertically. When you approach a loose pair
that includes a fitting, the mod checks both possible moves if both
pieces are free. If only one works, it selects that move automatically.
If both fitting moves work, the male side is preferred. The selected
roll is remembered for that pair and side during the session.
The green ring marks the moving end. The white ring marks the fixed end.
Alt+L switches sides. The card names the selected piece and end.
A manual choice stays selected while you remain at that joint.
If that move lacks support, both rings turn red and Alt+J and Alt+K
are unavailable. Swap back or adjust the terrain using the preview.
The rings can overlap when a joint is closed.
For a very small, clipped or edge-on opening, a circular marker replaces
the rim. Press F1 to expand the bottom-right help panel. The available
actions use your current bindings. An aligned, coupled pair only shows
Uncouple Pipes.
Only a socket and a plain end can join, including with Straighten.
A broken end or an end already joined elsewhere cannot accept a new
coupling. The card shows what will happen.

Swap changes the highlighted side immediately and names it on the card.
Pressing Swap twice restores the previous choice. Straighten moves the
chosen pipe. If the joint is already aligned and coupled, Straighten
and Swap explain why there is nothing left to move. Use a center eye for lifting.
Straightening moves the pipe
in one step. It does not check the full travel path. Use clear ground.

Rebind or clear each action in the game's controls. The loader also reads the
default shortcuts while those keys remain assigned. If the native controls
are unavailable, the mod uses mod_configs\DirtTownPipeCouplings.ini. If you previously customized the INI, set those shortcuts
again under On Foot. Some unusual bindings have generic HUD labels.

Multiplayer
The host runs coupling physics and saves the links. Guests send requests.
The host reports each joint by both pipe IDs and end numbers. A guest
uses that result for the joint status even when its local copy of a pipe
is still moving into place. For an idle, connected pipe or fitting, the
guest checks successive positions from the host and corrects small gaps
in its local copy. Disconnecting ends that correction. Chains, motion
and stale updates suspend it. Reconnecting clears an old release warning.
The host checks the sender's on-foot position, pipe ends and current
couplings. If someone changes a joint first, check the card and retry.
Joining guests receive a fresh list of links. The moving-pipe choice is
personal. Preview and rotation stay local. Both coupling commands send
the proposed pose to the host for a fresh terrain check. For fittings and
assemblies the host allows up to 50 mm of preview drift and 1 degree per
axis. The host aligns the actual joint to its own socket and checks the
final fit with the same limits used in single player. Install MP42 on
every machine to keep the shop and placement rules consistent.

First live check
Try a backed-up save and two loose pipes on clear ground. With the host
away from the pipes, check both rings on the guest and compare F1 with
Controls > On Foot. Have the guest join them, remove the joint, swap the
moving pipe and straighten. Lift the pair and check both views. Rejoin
and check the joint card. While both pipes are laid, compare the
"Settled joint" entry in DirtTownPipeCoupling.log with the matching pair in
dirttown.log. An opening_ppm value of 1000000 is a full opening.
The game may omit repeated messages for unchanged connections.
Verify the guest can remove the joint. Save and reload on the host
to check persistence. Test a changed shortcut after restarting.
Verify the gap after detaching. Cover one piece and attach a loose piece
to it. Detach and reattach it several times. The covered piece should stay put.

Compatibility and startup
The mod checks startup hooks, then verifies fittings at the main menu. A Windows
dialog with an OK button reports a failed load. Contact the mod author
on Discord or Nexus Mods and include Mods\modloader.log. Dismissing the
dialog leaves the mod disabled for the session. Close the game before
replacing the folder. A loader that skips the DLL entirely cannot show
this dialog.

The mod scans the running game for functions, call sites and layout
fields. It also checks relationships between callers and callees.
The loader receives game-relative addresses discovered at startup.
When another mod already uses a call, the loader verifies the original
game function and supplies the previous handler. Look for "MP42 shared
calls verified by Mod Loader" followed by "MP42 ACTIVE". A count of zero
is normal when no other mods use the same calls.
This build was checked offline against public build 25c710534b58.
The tests used a simulated loader. Live gameplay remains unverified.
Changes to function arguments or object layouts can require an update.

Look for "MP42 ACTIVE" after the initial feature checks. A later
"MP42 DISABLED" overrides it if the menu check, On Foot registration or the Materials
catalog fails. The mod stops handling calls. Objects or controls already
registered by the game may remain visible until restart. An independently
installed profile pack is outside the DLL's control.

Expected log entries for a successful launch include the following.

Elbow discovery=1 shop=1 editor=1
Editor roll and joints=1 scan=1
Editor coupling rings=1 scan=1
Elbow editor model=1 spawn height=1 discovery=1/1
Elbow water matcher=1
MP42 chain path=1
MP42 center lift=1 host pose follow=1
MP42 network=1 On Foot controls=1 F1=1 ring=1 water=1
Registered On Foot / Pipe Couplings, rows ...
Controls menu On Foot ready=1, rows ...   (after opening Controls)

Look for "On foot confirmed" when walking, "Socket selected" near an
eligible pair, "Drew" for the outlines and "F1 added" for the panel.
"Walking input" shows the first sampled assignments. "Pipe keys" reports
each action press, input source, moving side and alignment state. The values 1, 2 and 4 correspond
to couple, straighten and swap.
If you see only pipe_couplings v0.3.1, check your install path.
Keep the log entries and the game build ID for troubleshooting.

Removal
Close the game and remove mods\DirtTownPipeCouplings. Keep a backup of the main
save before playing without this mod.
