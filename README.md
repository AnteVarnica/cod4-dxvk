# Call of Duty 4: Modern Warfare — Linux Remaster (DXVK + 4x HD Textures + ReShade)

Visual overhaul and Linux optimization setup for **Call of Duty 4: Modern Warfare (2007)** running via **Bottles / Wine** with **DXVK**, custom **4x AI-upscaled textures (2048px cap)**, and a tuned **ReShade** preset.

## Showcase

| Crew Expendable | The Bog |
| :---: | :---: |
| ![Crew Expendable](screenshots/crew_expendable.png) | ![The Bog](screenshots/the_bog.png) |

| Blackout | Shock and Awe |
| :---: | :---: |
| ![Blackout](screenshots/blackout.png) | ![Shock and Awe](screenshots/shock_and_awe.png) |

## What's Included

* **4x AI-Upscaled Diffuse Textures (`v1.0-hd-pack`):** Packaged in `iw_14.iwd`–`iw_17.iwd` under [GitHub Releases](https://github.com/AnteVarnica/cod4-dxvk/releases/tag/v1.0-hd-pack). Capped at 2048px to prevent engine crashes, with alpha-channel decals and grime filtered out to eliminate black-line artifacts.
* **DXVK Configuration (`reshade-config/dxvk.conf`):** Forces 16x Anisotropic Filtering and DirectX 9 to Vulkan translation.
* **ReShade Preset (`reshade-config/ReShadePreset.ini`):** Tuned with **CAS** (sharpening), **SMAA**, **MXAO** (contact shadows without temporal ghosting), and contrast/tonemapping adjustments.

## Installation (Linux / Bottles)

1. **HD Texture Pack:**
   * Download `iw_14.iwd`–`iw_17.iwd` from [Releases (`v1.0-hd-pack`)](https://github.com/AnteVarnica/cod4-dxvk/releases/tag/v1.0-hd-pack).
   * Place them into `<CoD4_Directory>/main/`.
   * In-game, set **Texture Resolution** to **Extra** so the engine loads full 2048px mipmaps.

2. **Bottles / Wine Setup:**
   * Enable **DXVK** in your Bottle.
   * Install the `d3dcompiler_47` dependency.
   * Under **DLL Overrides**, add `d3d9` set to **Native, then Builtin**.

3. **ReShade & Configs:**
   * Run the ReShade installer (32-bit / DirectX 9) targeting `iw3sp.exe` and install standard effects + **iMMERSE** (or **qUINT**).
   * Remove `reshade-shaders/Shaders/iMMERSE/MartysMods_FILMGRAIN.fx` if it triggers a DX9 preprocessor error.
   * Copy `reshade-config/dxvk.conf` and `reshade-config/ReShadePreset.ini` into your main CoD4 directory.
   * Launch the game, press **Home**, select `ReShadePreset.ini`, and enable **Performance Mode**.
