# Big Night Out

3D multiplayer game for 1-8 players. You leave a club, pub or house party at 02:00. Get home before sunrise.
Godot 4.6.3, GDScript. All models, sounds and the map are procedural.

- Build the single Windows exe: `tools/build.sh` (output: `build/BigNightOut.exe`)
- Test: `tests/run.sh solo` and `tests/run.sh net`
- Module contract: `docs/ARCHITECTURE.md`
- Steam: app id 480 (Valve's public test id) in `scripts/net/steam_service.gd`. Replace it with the real app id before release.
- Rebuild the Steam binding: `native/build.sh`
- World: `python3 tools/world/geometry.py` bakes `world/` (needs numpy, scipy, shapely, mapbox_earcut, Pillow)
- Textures: `python3 tools/make_textures.py`. Eight base photos in `tools/textures_src/` are from Poly Haven (polyhaven.com, CC0): asphalt_02, cobblestone_floor_04, brick_wall_001, sandstone_blocks_05, roof_09, grey_roof_tiles_02, bark_brown_02, rock_face_03
