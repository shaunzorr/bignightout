# Big Night Out

3D multiplayer game for 1-8 players. You leave a club, pub or house party at 02:00. Get home before sunrise.
Godot 4.6.3, GDScript. All models, sounds and the map are procedural.

- Build the single Windows exe: `tools/build.sh` (output: `build/BigNightOut.exe`)
- Test: `tests/run.sh solo` and `tests/run.sh net`
- Module contract: `docs/ARCHITECTURE.md`
- Steam: app id 480 (Valve's public test id) in `scripts/net/steam_service.gd`. Replace it with the real app id before release.
- Rebuild the Steam binding: `native/build.sh`
