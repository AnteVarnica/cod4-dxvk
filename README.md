# Call of Duty 4 — Custom DXVK Remaster (Drag & Drop)

Custom `d3d9.dll` (DXVK) for *Call of Duty 4: Modern Warfare* with Vulkan PostFX (CAS, SSAO, SSR, bloom, ACES tonemapping, vibrance) and 4x sRGB `.dds` texture override support.

## Quick Install (Windows — Drag & Drop)

1. Download `cod4-dxvk-remaster-win32.zip` from the [Releases](https://github.com/AnteVarnica/cod4-dxvk/releases) page.
2. Extract all files directly into your *Call of Duty 4* folder (next to `iw3sp.exe` and `iw3mp.exe`).
3. *(Optional)* Place `<hash>.dds` 4x textures inside `cod4_override/`.
4. Launch the game — press **F9** to toggle PostFX on/off, **F10** for depth view.

## Env Vars

- `COD4_TEX_OVERRIDE=0` — disable texture overrides.
- `COD4_TEX_DUMP=1` (or create an empty `cod4_dump.enable` file next to the `.exe`) — dump textures to `cod4_dump/`.

## Build from Source (32-bit MinGW)

1. `meson setup build.w32 --cross-file build-win32.txt --buildtype release --prefix "$PWD/dist"`
2. `ninja -C build.w32 install`
