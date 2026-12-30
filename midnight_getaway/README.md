# Midnight Getaway v2 (Godot 4)

A ready-to-open **Godot 4.x** 3D getaway chase project featuring your rigged convertible, rigged patrol car, an expanded 25-block city built from 12 optimized building types, six street props, supplied ground textures, and a city bus, and **14 kinds of destructible pedestrian** with Carmageddon-style shatter physics and combo scoring.

## Quick Start
1. Open **Godot 4.8**, click **Import**, and select `midnight_getaway/project.godot`.
2. Let Godot import the assets once, then press **Play (F5)**.

## Controls
| | Keyboard | Controller |
| --- | --- | --- |
| On foot: walk | WASD / Arrow keys | Left stick or D-pad |
| On foot: run | Shift | RB / R1 |
| Get in / out of a car | E | B / Circle |
| Drive & steer | WASD / Arrow keys | Triggers, and left stick or D-pad |
| Drift. The back end swings out; let go to straighten up | Space | A / Cross |
| Nitro boost (hold while accelerating) | Shift | X / Square or RB / R1 |
| Look behind | Hold Q | LB / L1 |
| Look around | Drag the mouse | Right stick |
| Switch camera (`CHASE` / `CLOSE` / `LOW`) | C | Y / Triangle |
| Pause | Esc or P | Start / Options |
| Restart | Hold R | In the pause menu |
| Sound on / off | M | In the pause menu |

The pause menu (`scripts/pause_menu.gd`) also has a volume slider and quit. The game pauses by itself if its window loses focus or the controller disconnects. Triggers and stick are analog, and the controller rumbles on crashes.

## Destructible Pedestrians (`assets/pedestrians/`)
`hero.glb` is the player on foot (25,000 triangles, 2048 px texture). The other 14 are the crowd, listed in `PED_PATHS` in `scripts/pedestrian_manager.gd`: 12 made with [Meshy](https://www.meshy.ai) (8,000 triangles, 1024 px) and two older, simpler ones, `ped_hyper_real` and `ped_walker`. All are 1.78 m tall in a T-pose, facing +Z.

To add someone, run a rigged Meshy character through `tools/prepare_person.py`, then add it to `PED_PATHS`:

```bash
blender -b -P tools/prepare_person.py -- character.glb assets/pedestrians/ped_name.glb
```

Pick models whose arms start clear of the body; hands touching the hips tear.

At load, `scripts/ped_rig.gd` merges each model into one mesh, builds a 21-bone skeleton with smooth weights, and re-cuts the 6 debris pieces along the joints. `scripts/ped_animator.gd` animates that skeleton procedurally: a walk-to-run gait with foot IK, plus the tumble.

- **Light bump (`< 13 m/s`):** Launches the pedestrian tumbling across the road.
- **High-speed impact (`>= 13 m/s`):** Shatters the pedestrian into 6 independent tumbling `RigidBody3D` body parts with spin, ground bounce, burst particles, ground decal, brief arcade hitstop + camera shake, and combo scoring (`COMBO x2`, `x3`, …). Both the **player car** and **chasing patrol car** can trigger hits.
- Detached debris parts are capped (`84`) and auto-despawned after 9 seconds to keep framerate silky smooth.

## Included Vehicles & City Assets
- `assets/vehicles/` — Full-resolution 2K rigged `convertible_rigged.glb` and `patrol_rigged.glb` with steering/spin wheel pivots, headlights, brake lights, and flashing red/blue police lightbar.
- `assets/city_expansion/` — 12 prepared building models and six road props; `assets/surfaces/` holds the supplied ground textures at 1K. The 372m-wide city has 25 interior blocks and 36 junctions. `scripts/city_builder.gd` contains the block, perimeter and skyline placement tables. Buildings use uniform scaling; gas stations and open garages use height-aware collision profiles. See [collision polish](../docs/city-rebuild/collisions.md) for clearance checks and limits. `assets/city/` retains the original assets and the city bus. Preparation, inspection evidence, local asset storage and rebuild commands are in [the city rebuild report](../docs/city-rebuild/README.md).

### Stealing a car

- A run starts on foot with no wanted level and no police. Nothing happens until you steal something, and the clock starts with the theft.
- The convertible is parked nearby. You can also step in front of a moving car: the driver stops, and is pulled out when you get in. Buses can't be stolen.
- The theft is reported after 20 seconds, or 3 seconds after you run someone over. Then the first patrol car heads for where you were at that moment, at wanted level 1.
- Each vehicle drives its own way: speed, pickup, brakes, steering, body roll, drifting, toughness and engine note are all in `CARS` in `scripts/stolen_ride.gd`. Sports cars are the fastest but break easily, hatchbacks turn tightest, SUVs and taxis run wide in fast corners, and the bus is slow, huge and nearly unbreakable.
- Weight (`mass`) decides who gives way in a crash, how much a roadblock slows you and how much each police ram adds to the bust meter. SUVs and buses also spin patrol cars out (`SPIN_OUT` in `scripts/police_manager.gd`). Heavy vehicles only shrug the police off while they keep moving.
- Get into a bus at the front. Its wall clearance uses its full width, length and height; car-to-car contacts retain the existing circles (`fit` in `scripts/car_controller.gd`).
- Only the convertible sheds parts; the others just dent.
- `scripts/on_foot.gd` moves and animates the player. The starting places and reach are constants in `scripts/car_theft.gd`, which handles stealing cars, getting out and the cars left behind. The report timings are in `scripts/game_manager.gd`.

### Switching cars

- Slow right down and get out. The car stays where you left it, damage and all, and you can get back in. Up to four are kept; after that the oldest one out of the way is removed.
- The chase carries on while you are on foot. A patrol car pulls up beside you, and standing near one gets you busted in a few seconds.
- **Clean swap:** get into a different car while no police can see you and the wanted level drops by one. At level 1 they lose you completely, and the new theft gets its own 20 seconds before it is reported.
- Going back to a car the police have already chased earns nothing.
- The speed limit for getting out and the arrest speed are constants in `scripts/game_manager.gd`, and the number of cars kept is in `scripts/car_theft.gd`; `lose_trail()` in `scripts/police_manager.gd` lowers the level.

### Wanted levels

`scripts/police_manager.gd` raises the wanted level as points are earned in view of the police, and drops it when they lose the player. The tuning values are constants at the top of the file.

| Level | Points while seen | Patrol cars | Roadblocks at once |
| --- | --- | --- | --- |
| 1 | 0 | 1 | 0 |
| 2 | 1,500 | 2 | 0 |
| 3 | 4,000 | 3 | 1 |
| 4 | 8,000 | 4 | 2 |
| 5 | 14,000 | 5 | 2 |

- Backup cars and roadblocks appear out of sight. A backup car that waits more than 4 seconds for a hidden spot may enter in view.
- Roadblocks (`scripts/roadblock.gd`): the barricades can be smashed for +200 at the cost of some speed; the parked patrol cars are solid.

### Escaping

- Patrol cars need line of sight (60 m ahead, 20 m behind). When they lose it, they search around the last known position and slow for sharp turns, so quick changes of direction shake them off. With a building in the way they go round by the junctions, and they pull up beside a player who has stopped.
- Staying hidden for 5.5 to 7.5 seconds drops the wanted level by one. At level 1, a witness gives the player away after 12 seconds.
- Reaching level 3 opens a getaway point at the edge of town, shown by an arrow and a beam of light (`scripts/getaway_point.gd`). Reaching it unseen ends the run as an escape, with 50% added to the score.
- The minimap at the bottom right covers 90 m around you, with up as the way you're heading (`scripts/minimap.gd`). Red arrows are police and red bars are roadblocks. While you're out of sight, amber areas show what the police can see. The green dot is the getaway, blue is the nearest repair once the car needs one, and the white square is the last car you left.
- Driving earns only 20% of the usual points while out of sight.

### Car damage

- Hard crashes, police rams and smashing barricades wear down the car's health (`scripts/car_damage.gd`). At zero the run ends as WRECKED.
- Below 60 health the hood smokes, the car loses power, top speed and grip, and the steering wanders. Below 25 it also catches fire.
- Two blue repair crosses are out on the roads at a time (`scripts/repair_pickups.gd`). Each restores 35 health, and a new one appears elsewhere 14 seconds later. An arrow by the speedometer points to the nearest when the car is below 60 health.

### Visible damage
- Crashes dent the bodywork and scrape the paint where the car was hit (`scripts/dents.gd`, `assets/shaders/car_body.gdshader`). Police and traffic cars dent too.
- On your car (`scripts/body_damage.gd`), hard hits break the nearest headlight or taillight, which stops shining. Bumpers hang and spark along the road before they fall off, and mirrors and hubcaps fly off.
- The windshield cracks below 75 health and shatters at 30. The hood scorches when the engine is close to catching fire.
- A repair undoes part of all this, and full health makes the car look like new. It is only for show: handling still depends on health alone, though broken headlights leave the road darker.

### Nitro

`scripts/nitro.gd` holds the meter and its tuning values. A full tank lasts about three seconds and raises top speed by a third. Runs start with 35 of 100. It refills from:

- drifting around corners (14 per second)
- near misses with traffic (10)
- near misses with the police (20)
- hitting pedestrians (6, rising to 18 with a combo)
- smashing barricades (15)

### Traffic
- 50 cars and 5 buses drive the avenues (`scripts/traffic.gd`, `scripts/traffic_car.gd`). They keep right, take turns at junctions, stop for people and roadblocks, and turn round if the road is shut.
- Drivers pull over and honk when you bear down on them.
- Passing a car at speed with about a metre to spare is a near miss: 60 points and some nitro.
- A tap just stops a car. A harder hit throws it, and it can take other cars and pedestrians with it. Your car loses health and speed too, and buses are much heavier. Wrecks are cleared once they're out of sight.
- Police steer around traffic but also crash into it.
- Car models are from the [Cars Pack](https://quaternius.com/packs/cars.html) by Quaternius (CC0).

### Drifting

On the handbrake the nose turns first and the car's direction of travel follows, up to about 40 degrees behind. `DRIFT_GRIP` in `scripts/car_controller.gd` sets how far the back end swings out, and `CATCH_GRIP` how fast it straightens. Ordinary cornering doesn't slide.

### Tire marks and smoke

`scripts/tire_marks.gd` lays rubber behind any car that skids: the player when drifting, and the player or police when braking hard. Marks fade after about 25 seconds. The player's rear tires also smoke in a drift. How hard a car is skidding (`skid` in `scripts/car_controller.gd`) drives the marks, the smoke and the squeal together.

### Sound

- `scripts/game_audio.gd` plays the recordings in `assets/audio/`. The engine blends three recordings as the revs rise through the gears, and every police car carries its own siren, so you can hear where they are.
- `scripts/game_music.gd` plays one looping song, muffled and quiet until the police are called. It gets clearer and louder with each wanted level, sinks when the level drops, and cuts to a rumble when you're busted or wrecked. The pause menu has its own music slider. `MOODS` at the top sets the sound of each level.
- The music is [Space City](https://opengameart.org/content/space-city) by MintoDog.
- All the recordings are public domain (CC0). Sources are listed in `assets/audio/CREDITS.md`.

### Sidewalks, camera and saving

- `scripts/ped_nav.gd` — sidewalk corners linked around each block and over the crosswalks, plus the walls and lamp posts pedestrians steer around. Built from the city at startup, so new blocks or buildings are picked up automatically.
- The chase camera slides in towards the car when a building, bus or perimeter wall is in the way (`_place` in `scripts/chase_camera.gd`). `scripts/look_control.gd` handles looking behind and around.
- `scripts/shader_warmup.gd` draws everything once behind the loading screen, so new materials don't freeze the game mid-chase. Anything created only during a run should be added to `PedestrianManager.sample_effects()` or passed in the same way.
- `scripts/game_manager.gd` runs the game and keeps score. `scripts/hud.gd` writes everything on the screen.
- `scripts/save_file.gd` reads and writes the save. The best score is saved to `user://save.cfg` when a run ends, restarts or the game closes. The sound and volume settings are kept there too.

## Model Repair (`tools/`)
Every building and bus model, and the two older pedestrians, have already been repaired; don't run these on them again. New people go through `prepare_person.py` instead (see Destructible Pedestrians). To add a building, run the full-size Meshy model through `prepare_building.py`, then give it a plot in one of the tables at the top of `scripts/city_builder.gd`:

```bash
blender -b -P tools/prepare_building.py -- building.glb assets/city/name.glb
```

It cuts the model to 20,000 triangles and paints a new texture from the original, so windows and bricks stay straight. Look at the result: if it comes out crumpled, add `--reskin`, which wraps the model in one closed skin first. After Godot imports it, set the texture's compress mode to VRAM Compressed and turn mipmaps on, like the others.

The two older tools repair a building that was already cut down badly:
- `close_mesh_cracks.py` closes the gaps along texture seams.
- `add_building_core.py` then adds a dark inner core to box-shaped buildings that are missing facade panels, so the sky doesn't show through.
