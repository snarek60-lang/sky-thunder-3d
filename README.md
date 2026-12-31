# Sky Thunder 3D (Godot 4.3 • Mobile / Vulkan)

Native 3D air combat game built for Android (**iQOO Z10 / Snapdragon 7s Gen 3 / Adreno 810 / 120 Hz AMOLED**) with real PBR textures, 2K sunset HDRI sky, and textured fighter jet GLB models.

## Features
- **Real PBR & GLB Assets** (zero primitive Box/Sphere/Cylinder placeholders for jets, islands, or clouds):
  - Player jet: F-22 Raptor (`assets/models/player_jet.glb`)
  - Enemy squadron: Su-57 Felon (`assets/models/enemy_jet.glb`)
  - Sky: Poly Haven 2K `belfast_sunset_puresky_2k.hdr` (`assets/hdri/sky_sunset.hdr`)
  - Ocean: dual-scrolling normal map shader (`shaders/ocean.gdshader`) with Fresnel sky reflection, dual-lobe sunset glitter path, and seamless horizon fog
  - Islands: procedural `ArrayMesh` heightfield terrain with Poly Haven `aerial_rocks_02` PBR albedo/normal/roughness maps
  - Clouds: `MultiMeshInstance3D` soft fBM alpha puff layer (`assets/textures/cloud_puff.png`)
- **Flight & Combat**:
  - Arcade-sim physics (roll, pitch, coordinated yaw, Instructor auto-level, stall floor, afterburner boost)
  - Dynamic FOV chase camera with inertia & recoil/afterburner shake
  - Elongated HDR ribbon cannon tracers (`scripts/fx_weapons.gd`)
  - `GPUParticles3D` with soft alpha sprite (`assets/textures/soft_particle.png`) for afterburners, contrails, damage smoke, hit sparks, and explosions
  - Multi-touch War Thunder-style HUD (`scripts/hud_controls.gd`): virtual stick, vertical throttle slider, FIRE/AB buttons, target brackets, lead prediction reticle, hit marker, FPS counter
- **Performance Target**: Godot 4.3 Mobile/Vulkan, ACES tonemapping, MSAA 2x, ETC2/ASTC compression, 120 FPS cap, `arm64-v8a`.

## Build APK
Push this folder to a GitHub repository and run the **Build Android APK (Godot 4.3 Mobile/Vulkan)** workflow (`.github/workflows/build_android.yml`). Download `sky_thunder_3d.apk` from the workflow artifacts.

See [`ATTRIBUTION.md`](ATTRIBUTION.md) for asset sources and licenses.
