# Call of Duty 4 — Custom DXVK (4x DDS Overrides + PostFX)

Custom DXVK (`d3d9.dll`) build for *Call of Duty 4: Modern Warfare* with:
- 4x `.dds` texture overrides (`cod4_override/<hash>.dds`) filtered to sRGB diffuse textures.
- Vulkan post-processing (`cod4_postfx.glsl`: CAS, SSAO, SSR, bloom, ACES, vibrance), toggleable with **F9** and depth view on **F10**.

## Build (32-bit MinGW)

1. `meson setup build.w32 --cross-file build-win32.txt --buildtype release --prefix "$PWD/dist"`
2. `ninja -C build.w32 install`
3. Copy `dist/bin/d3d9.dll` next to `iw3sp.exe` (or `iw3mp.exe`).

## Texture Overrides & Env Vars

- Place `<hash>.dds` files inside `cod4_override/` next to the game `.exe`.
- `COD4_TEX_OVERRIDE=0` — disable texture overrides.
- `COD4_TEX_DUMP=1` (or `cod4_dump.enable` next to the `.exe`) — dump textures to `cod4_dump/`.
