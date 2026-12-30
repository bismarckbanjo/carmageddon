# Verification — 2026-12-29

The first sections record the original city rebuild. Latest collision-polish results are at the end; its full-game smoke run is **50/51**, not fully green.

- **51/51 existing gameplay checks passed**, with original assertions unchanged. The 200-second bot run ended four runs, reached wanted level 2 and 36 m/s, and remained within the city.
- **12/12 city checks passed**: 25 interior blocks, 372m boundary, all 19 templates (18 new models + original bus), 45 sidewalk loops, clear vehicle-width lanes sampled every metre in both directions, outer traffic routing, boundary handling, outer repair locations, and all 180 sidewalk corners connected.
- **18/18 asset checks passed**: valid GLB payloads, finite positions, valid triangle indices, budgets, final hashes, and unchanged source hashes. **22/22 texture imports** have mipmaps and GPU compression.
- **Visual inspection:** all 72 final model views (four per asset), plus integrated overview, residential, downtown and industrial views; actual night lighting inspected in both night captures. Deli first pass rejected and rebuilt before final inspection. See [asset totals](assets.md).
- Godot **4.8 stable**, Blender **5.3.1**, native OpenGL Compatibility on **Apple M5**. No new tools installed.

## Integrated rendering counters

These are static-city rendering counters, including visible geometry/shadow work; they are **not a full-game frame-rate benchmark**. The overview turns distance culling off for layout inspection.

```text
CAPTURE overview draws=375.0 primitives=2439553.0
CAPTURE residential draws=321.0 primitives=1786694.0
CAPTURE downtown draws=310.0 primitives=1938555.0
CAPTURE industrial draws=253.0 primitives=1449929.0
CAPTURE night-downtown draws=282.0 primitives=1800865.0
CAPTURE night-residential draws=366.0 primitives=2124585.0
```

## Gameplay output

```text
pass  tapping R on the menu starts a run
pass  tapping R during a run does nothing
pass  holding R restarts
pass  Esc pauses
pass  holding R while paused restarts
pass  the parked car can be stolen
pass  E gets in
pass  W drives
pass  E gets out
pass  a stopped police car knocks nobody down
pass  a moving police car does
pass  police hits aren't the player's
pass  the player's hits count
pass  the game's camera is back after loading
pass  holding Q on foot looks behind
pass  letting go looks ahead again
pass  dragging right on foot turns right
pass  the view follows the car
pass  holding Q in the car looks behind
pass  dragging right in the car turns right
pass  the view drifts back
pass  the minimap is up during a run
pass  up on the map is ahead
pass  right on the map is right
pass  far things sit on the rim
pass  looking behind doesn't turn the map
pass  the amber areas match what police really see
pass  amber areas show while hidden
pass  the music is quiet before the police are called
pass  it opens up with the first patrol car
pass  it follows the wanted level
pass  higher levels sound clearer
pass  the music slider works while paused
pass  the music setting is saved
pass  it leaves the main volume alone
pass  a run can end BUSTED!
pass  the music cuts to a rumble
pass  a run can end WRECKED!
pass  the music cuts to a rumble
pass  escaping ends the run with a bonus
pass  a new best is saved
pass  tapping R on the results starts again
bot: 4 runs ended, wanted level 2, top speed 36 m/s
pass  the bot's car stays in the city
pass  the bot gets up to speed
pass  the police turn up and get serious
pass  runs end
pass  the bus can be left and got back into
pass  every kind of vehicle can be stolen
pass  the sports car is the fastest and the bus the slowest
pass  the bus loses least in a crash and the hatchback most
pass  the convertible is itself again after a bus
ALL PASSED  51 of 51 checks
```

## City output

```text
pass  25 populated blocks
pass  372m playable width
pass  all 19 model templates loaded
pass  45 connected pedestrian block walks
pass  all traffic lanes clear for vehicle width
pass  traffic can route into northeast expansion
pass  traffic stays within expanded grid
pass  repairs reach new outer avenues
pass  pedestrian navigation includes expansion
pass  all 180 sidewalk corners reachable
pass  vehicle boundary follows expanded city
pass  crowd boundary follows expanded city
CITY CHECKS PASSED
```

## Asset output

```text
pass  brownstone 15999 triangles; 1807924 bytes
pass  brick_apartments 16000 triangles; 1714464 bytes
pass  deli 14994 triangles; 1696088 bytes
pass  cafe 15995 triangles; 1972820 bytes
pass  corner 15968 triangles; 2093448 bytes
pass  gas 15998 triangles; 1579664 bytes
pass  warehouse 16000 triangles; 2223552 bytes
pass  pizzeria 16000 triangles; 1632380 bytes
pass  tower 16000 triangles; 2069552 bytes
pass  hospital 16000 triangles; 1834152 bytes
pass  auto_shop 15999 triangles; 2199844 bytes
pass  liquor 15999 triangles; 2142208 bytes
pass  stop 1800 triangles; 143860 bytes
pass  speed 1800 triangles; 127916 bytes
pass  signal 1798 triangles; 172672 bytes
pass  cone 1800 triangles; 117224 bytes
pass  barrier 1800 triangles; 171528 bytes
pass  street_sign 1800 triangles; 160960 bytes
pass  22 texture imports use mipmaps and GPU compression
TOTAL 19746548 -> 201750 triangles; 1011270452 -> 23860256 bytes
ALL ASSET CHECKS PASSED
```

## Remaining review boundary

Michael's manual drive/playtest is still pending. The original solid-box limitation for gas forecourts and open garages is superseded by the collision-polish report below. Other buildings retain simple solid bounds. The source speed sign retains mirrored lettering on its rear. Residual boundary/nonmanifold edges are recorded in individual receipts; the four-view exterior checks do not certify watertight topology. New model binaries and review images are local/gitignored; originals remain in the supplied folders.


## Collision polish verification

- **44/44 targeted collision checks passed** with Godot 4.8: all seven vehicle types, every garage/gas placement, bidirectional bay clearance, insufficient bus clearance, solid doors/piers/pumps/shop, forecourt crossing, a throttle-driven curb approach, fast thin-post impacts, rounded/rotated corners, lamp/sign heights, pedestrian/police/traffic/camera integration, and native physics rays.
- **12/12 city checks passed again**, including clear lanes and 180 connected sidewalk corners.
- **18/18 asset checks and 22/22 texture import checks passed again**; originals and prepared models retain their recorded hashes.
- **Seven native rendered captures inspected**, including the actual chase camera inside the garage and the actual bus in a larger garage. Render command and images: [collision report](collisions.md).
- **50/51 gameplay smoke checks passed — one unresolved failure:** `the police turn up and get serious`. With the final collision implementation and the original unmodified test driver, the bot ended three runs, reached wanted level 1 and 36 m/s. It did not reach the asserted wanted level 2. All other checks passed. The original smoke test is byte-identical to its pre-session version; temporary driver experiments were removed. No gameplay score/heat/health rules were changed.
- Raw output: [collision checks](collision-checks.txt), [city checks](collision-city-checks.txt), [original-driver gameplay checks](collision-gameplay-checks.txt).
- The headless full-game diagnostic also emitted dummy-renderer material-null and shutdown resource warnings. Native inspection and the standalone collision suite did not report these warnings; their underlying cause was not established in this pass.

Michael's manual playtest remains pending. These checks are automated movement/raycast checks plus native rendered inspection, not manual approval or a full-game FPS measurement. See [remaining collision approximations and the review route](collisions.md#remaining-boundaries-and-manual-review).
