# Prepared assets

All 18 models received a four-sided rendered inspection. The deli was rejected on its first pass and accepted for integration only after a reskin/rebake and second inspection. Other supplied models were not used or changed.

| Model | Original triangles | Final triangles | GLB MiB | Preparation |
|---|---:|---:|---:|---|
| auto_shop | 1,896,646 | 15,999 | 2.10 | Weld / simplify |
| barrier | 85,146 | 1,800 | 0.16 | Weld / simplify |
| brick_apartments | 570,884 | 16,000 | 1.64 | Weld / simplify |
| brownstone | 1,293,606 | 15,999 | 1.72 | Weld / simplify |
| cafe | 28,488 | 15,995 | 1.88 | Weld / simplify |
| cone | 110,716 | 1,800 | 0.11 | Weld / simplify |
| corner | 26,918 | 15,968 | 2.00 | Weld / simplify |
| deli | 1,869,234 | 14,994 | 1.62 | Voxel reskin + rebake |
| gas | 439,162 | 15,998 | 1.51 | Weld / simplify |
| hospital | 2,343,842 | 16,000 | 1.75 | Weld / simplify |
| liquor | 2,820,960 | 15,999 | 2.04 | Weld / simplify |
| pizzeria | 1,578,548 | 16,000 | 1.56 | Weld / simplify |
| signal | 314,106 | 1,798 | 0.16 | Weld / simplify |
| speed | 107,596 | 1,800 | 0.12 | Weld / simplify |
| stop | 162,300 | 1,800 | 0.14 | Weld / simplify |
| street_sign | 359,724 | 1,800 | 0.15 | Weld / simplify |
| tower | 2,533,802 | 16,000 | 1.97 | Weld / simplify |
| warehouse | 3,204,870 | 16,000 | 2.12 | Weld / simplify |

Total unique source geometry: **19,746,548 → 201,750 triangles** (98.98% reduction). Selected files: **1,011,270,452 → 23,860,256 bytes** (97.64% reduction). These are unique asset totals, not total triangles across all city instances.

Original source SHA-256 values were rechecked against every receipt. Final buffers contain finite vertex positions and in-range triangle indices. All selected models meet their 16K/1.8K budgets. All 22 new texture imports use mipmaps and GPU compression. Text on the road signs is retained from the supplied artwork, including the mirrored lettering on the speed sign rear.
