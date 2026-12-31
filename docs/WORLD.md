# World (v2): baked organic city

`python3 tools/world/bake.py` makes `world/` : `world.json` (graph, places, props), `height.bin`, `map.png`, `geo.bin` (meshes).
Runtime API: `scripts/world/city_layout.gd` (class CityLayout). Read it first. It replaces the old grid completely.

- 1 unit = 1 m. x east, z south. Sea level y = 0. Land 2..60 m high. City about x -900..150, suburbs x 330..980, river between.
- Road graph: nodes + curved edges. `edge.point(s, off)`; off > 0 = left of a -> b. Traffic drives on the left: a car that goes a -> b uses off = +lane, b -> a uses off = -lane.
- Pavement is at road height + 0.1, from `half` to `half + pave`. Lanes (cls "lane") have no pavement.
- Everything has slope: always use heights from the edge or `CityLayout.height()`.
- Bridges: edges with `bridge = true`. Their surface is above the water and not in `height()`.
- Railway: curved viaduct, deck top y = rail_y, platforms and train floor y = platform_y. Tracks at ±1.95 m from the line. Side +1 = right of the line direction (cross: (-dir.z, dir.x)), side -1 = left.
- Places have a yaw. Use `CityLayout.place_xf(k)`; local +Z is the street front.
- Placement yaw for props and landmarks: local +Z = front (faces the road or the customer), unless noted.

## Files
| Owner | Files |
|---|---|
| Supervisor | tools/world/, world/, city_layout.gd, city_builder.gd, sky.gd |
| Textures | tools/make_textures.py, textures/, mats.gd, shaders of surfaces |
| Props | scripts/world/props.gd |
| Landmarks | scripts/world/landmarks.gd, scripts/world/venues.gd, scripts/world/railway.gd |
| Game | scripts/game/, scripts/ui/map_view.gd, tests/auto.gd |

## Materials
`Mats.setup()` then `Mats.m(name)`. Names: road, asphalt, paving, setts, concrete, dirt, sand, gravel, terrain, facade, shop, brick_red, brick_yellow, brick_dark, stone, render, corrugated, wood, roof_tile, roof_slate, roof_flat, concrete_wall, bark, hedge, leaves, pine, palm, water.
Members: Mats.flat (vertex colour), Mats.metal, Mats.glass, Mats.glow, Mats.glow_hot. Vertex colour = tint. The textured materials are being made now; code against `Mats.m(name)`.
