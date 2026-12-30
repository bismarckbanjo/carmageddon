# City rebuild — 2026-12-29

The playable square grows from 252 × 252 m to 372 × 372 m (2.18× area), with 25 interior blocks and 36 junctions. Northern residential streets, a central commercial district, a hospital garden, and southwestern industrial blocks replace the old building layout. The original city assets remain on disk for rollback.

## Source preparation

`midnight_getaway/tools/city_assets.json` selects 12 buildings and six road props from the supplied `~/models/city-building` and `~/models/roads` folders. Original files are never rewritten. This is a curated selection, not a claim to have repaired every model in those folders.

- Building target: approximately 16,000 triangles, one 2048px color atlas. Road props: approximately 1,800 triangles, 512px atlas.
- Apply transforms, weld coincident UV seam vertices, remove degenerate geometry, seal small accidental closed boundary loops, recalculate normals, simplify, and bake original colors onto fresh UVs when substantially reducing geometry.
- Large intentional openings are retained. The deli required voxel reskinning after its first simplification visibly crumpled the roof and walls. The second export was inspected again.
- Four oblique views per selected model are saved under `previews/`. These inspect all exterior sides; they are not a claim that every mesh is manifold. Sidecars retain boundary/nonmanifold counts rather than concealing them.
- `*.glb.json` sidecars record source paths, source/output SHA-256, actual triangle counts, texture limits, dimensions and output sizes.
- Four supplied texture packs provide asphalt, worn industrial pavement, brick sidewalks, and grass. Only color maps are extracted, resized from 4096px to 1024px. Displacement is intentionally omitted from the flat driving surface.

The generated road slabs were not admitted: flat continuous road meshes with the supplied asphalt avoid introducing uneven tile edges into the driving surface. Signs, signals, cones and barriers use the supplied road models.

## Runtime

Uniform plot fitting preserves building proportions and grounds buildings on the curb. Gas stations, open garages and tall street signs use per-model collision pieces, including elevated roofs; other buildings retain simple solid boxes. Road props sit outside traffic lanes. See [collision polish](collisions.md) for clearance, shared-system changes and remaining limits. Original vehicles, character models, saves, scoring and vehicle handling are retained.

Traffic routing, car/crowd bounds, repair positions, police roadblock sites and getaway selection use the enlarged street grid. Pedestrian sidewalks are rebuilt from the new blocks. Population scales with the expanded network: 94 pedestrians across 45 sidewalk loops and 55 vehicles across 60 road segments (previously 44/21 and 22/24), preserving encounter density without changing scores or wanted-level thresholds. Repeated street meshes are batched by material/shape within spatial cells, distant buildings are culled, and existing Godot automatic model LODs remain enabled. The real lamp count is bounded rather than multiplied with the new blocks.

## Rebuild and verify

From the repository root, with the local source folders available:

```sh
python3 midnight_getaway/tools/rebuild_city_assets.py
python3 midnight_getaway/tools/prepare_city_surfaces.py
godot --headless --path midnight_getaway --editor --import
python3 midnight_getaway/tools/configure_city_imports.py
godot --headless --path midnight_getaway --editor --import
python3 midnight_getaway/tools/verify_city_assets.py
godot --headless --path midnight_getaway --script res://tests/city_test.gd
./run_tests.sh
```

Render any prepared model before using a changed export:

```sh
blender -b -t 4 -P midnight_getaway/tools/preview_city_asset.py -- midnight_getaway/assets/city_expansion/deli.glb docs/city-rebuild/previews/deli
python3 midnight_getaway/tools/city_contact_sheets.py
```

`city_review.gd` renders the integrated city without loading the game manager, audio, or save file. Its overview disables distance culling for a complete layout view; street views use the runtime culling limits. The first four captures use brighter review lighting for detecting geometry issues; the two `night-` captures copy the actual game lighting from the main scene.

New generated GLBs and review images are gitignored and are **not backed up by git**. Rebuild scripts, selection manifest, source receipts and this report remain trackable. No dependencies were installed; the tools use the existing Blender, Godot and Pillow installations.

## Verification

Final check results and asset totals are recorded in `verification.md` after the build finishes. Manual player approval is separate from automated checks and the rendered inspection.
