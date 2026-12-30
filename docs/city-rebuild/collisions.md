# Collision polish — 2026-12-29

## Scope and evidence

The existing uncommitted city rebuild was retained. No models, textures, placements, population, vehicle forces/steering settings, scoring rules or save formats were edited. No commit or push. Original sources and prepared asset hashes pass the asset verifier.

Inspected the existing four-view sheets for gas, auto shop, warehouse and street props, then horizontal triangle cross-sections of the prepared GLBs. Native Godot 4.8 OpenGL Compatibility captures on Apple M5 confirm two actual garage bays with existing workshop space, an open gas forecourt, and closed warehouse doors. No new interior geometry was made. The garage's coarse baked workshop geometry is unchanged.

Concrete mismatches addressed:

- Gas station's full-model box enclosed the shop, canopy, price sign and all empty forecourt space.
- Garage's full-model box closed both visibly open bays.
- Sign/traffic-light heads produced wide, ground-to-head barriers around narrow poles.
- Ordinary vehicles used one 1.55m-radius wall circle: too wide at the doors, too short at the bumpers, and identical across different car sizes.
- Camera's post-collision upward lift could enter a newly accessible roof.
- Pedestrian obstacles and police steering probes flattened elevated roofs to ground level.
- Small props had a minimum 0.5m footprint and 1m height; lamps had pedestrian avoidance but no vehicle collision.

## Implementation

`city_collision_profiles.gd` defines normalized source-space boxes for gas, auto_shop, stop, speed, signal and street_sign. A single transform applies the existing placement, uniform scale and cardinal rotation. Walls, closed doors, garage piers, rear workshop equipment, pumps/islands, canopy columns and price sign remain solid. Roof/lintel boxes keep their elevation. Each resulting box supplies both the custom movement/visibility data and an identical native StaticBody3D box.

`CityBuilder._building_envelopes` is placement-only: automatic bollards still use their original envelopes, so opening a bay does not spawn a new row of bollards across it. Visible bollard rows remain vehicle barriers. Existing curbs/floor slabs remain traversable arcade surfaces; vehicles retain their original flat driving height. Cones and barriers use actual model bounds without minimum-size inflation. Lamp poles receive narrow 0.38m boxes.

`city_collision.gd` resolves oriented footprints with 20cm rounded bumper corners. Width and length are retained; the small rounded corners reduce edge snagging. A broad-phase scan limits detailed tests to nearby live boxes, including dynamically deployed/removed roadblocks and abandoned vehicles. Vehicle translation and corner rotation are substepped at up to 20cm travel. Traffic wreck motion uses the same clearance rules. Wall restitution/friction, perimeter restitution, car-to-car circles, engine/brake/steering constants and damage/scoring rules remain unchanged.

Vehicle height comes from the existing traffic model dimensions when stolen. Roof clearance conservatively includes the 0.24m curb height because the controller drives on a flat plane. PedNav ignores overhead shapes above pedestrian height; police routes and feelers ignore roofs above their car. Police sight rays retain full 3D boxes. Camera collision retains those roofs and checks its close-up lift a second time. Loose body panels now test their actual height rather than the bottom of every obstacle.

## Clearance checks

The test loads the real traffic models. Width × length × height in metres:

| Vehicle | Size |
|---|---|
| Convertible | 2.00 × 5.10 × 1.60 |
| Hatchback | 1.88 × 3.81 × 1.32 |
| Sedan | 2.08 × 4.85 × 1.35 |
| Sports | 2.08 × 4.56 × 1.33 |
| Taxi | 2.08 × 4.85 × 1.51 |
| SUV | 2.43 × 4.84 × 1.76 |
| Bus | 3.15 × 9.83 × 3.40 |

All six car types enter and reverse out of both bays at all seven garages. The bus enters the eight bays in four larger perimeter garages. The three smaller block garages do not have enough clear depth behind their entrances for the bus: existing rear equipment stops it. The bus is also blocked by the three low gas canopies; larger stations admit it. Cars can cross the forecourt lane between the shop and pumps. No claim that a bus can make every turn inside a forecourt.

`collision_test.gd` covers these sweeps using actual controller collision resolution, a throttle-driven curb/bay approach, closed doors/piers/pumps/shop walls, fast thin-post impacts, rotated corners, exact-centre overlap, a close parallel wall pass, lamp/sign clearance, pedestrian avoidance, police route/feeler/sight clearance, camera roof clearance, traffic wrecks and native physics raycasts. The original smoke test and city assertions are unchanged. The smoke suite currently passes **50/51**: its 200-second bot reaches wanted level 1 rather than the required level 2. Diagnostic runs showed wall trapping and escaping patrols after the trajectory changed with full-length collision. Temporary reverse/reacquisition changes to the test driver also did not reliably reach level 2 and were removed. Patrol routing and sight checks pass, but this does not establish unchanged chase balance. This remains an unresolved full-game validation failure, not a green smoke run. No gameplay score/heat/health rules were changed.

## Reproduce

From the repository root:

```sh
godot --headless --path midnight_getaway --script res://tests/collision_test.gd
godot --headless --path midnight_getaway --script res://tests/city_test.gd
./run_tests.sh
python3 midnight_getaway/tools/verify_city_assets.py
```

Standalone native diagnostic views (no GameManager, audio or save access):

```sh
godot --path midnight_getaway --script res://tests/collision_review.gd
```

Seven inspected images: `collision-garage-entrance.png`, `collision-garage-inside.png`, `collision-gas-forecourt.png`, `collision-gas-clearance.png`, `collision-garage-chase.png`, `collision-gas-chase.png`, `collision-bus-garage.png`. These are local/gitignored like the existing city reviews. The two chase views use the actual ChaseCamera; the bus view uses the actual stealable bus model. Static captures supplement movement checks; they do not constitute Michael's manual playtest or a full-game frame-rate benchmark.

## Remaining boundaries and manual review

Other buildings, including the closed warehouse, retain their existing simple solid bounds. This pass does not promise exact collision for every decorative recess, loading apron or roof fixture. Garage rear equipment and gas pump islands intentionally use a few conservative boxes rather than thousands of mesh triangles. Streets/bollards/curb visuals and source geometry are unchanged.

Michael's manual playtest is pending. Launch **Michael-OS → Games → Carmageddon → Play**. The western service block between avenues X=-150/-90 and Z=-30/+30 has a garage on its north face and a gas station on its south face. Try both bays, backing out, the lane past the pumps, and looking around under the roof. For a bus, use a larger perimeter garage; review corner swing and camera comfort rather than expecting it to fit every opening. Verification results are recorded in `verification.md`.
