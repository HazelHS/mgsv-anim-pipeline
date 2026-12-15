# MGSV: The Phantom Pain: Player Animations to GLB

This pipeline exports **all of Snake's gameplay animations** from your own copy of *Metal Gear Solid V: The Phantom Pain* as **animation-only `.glb` files**: Snake's skeleton plus motion, with **root motion**, and no meshes or textures. It processes about **3,300 clips** from 132 animation archives in roughly 20–30 minutes, unattended.

It's made for **modding**: retargeting, studying, or reusing Snake's motion in your own projects.

> **This project contains no Konami game data and no FoxBrowser code.**
> It's a set of scripts plus a small original program (FoxBatch). Everything it works on is read **at run time** from **your own legally owned copy** of the game and **your own copy** of FoxBrowser. Nothing from either is stored in this repository or its releases, and the game install is only ever read, never modified.

## Provenance: what's here and what isn't

| | In this repo / release? |
|---|---|
| Game files (models, skeletons, rigs, animations, textures, sounds…) | **No.** Extracted from your install while the pipeline runs, into your output folder only. |
| Exported animations (`.glb`), intermediate `.fbx` | **No.** Produced on your machine. |
| FoxBrowser (`FoxBrowser.exe`, its DLLs, its `dict` name dictionaries) | **No.** You download FoxBrowser yourself. Its libraries are unpacked from *your* `FoxBrowser.exe` into a temporary folder at run time and deleted afterwards. |
| Decompiled or copied code from FoxBrowser or the game | **No.** |
| Pipeline scripts (`.bat`, PowerShell, Blender Python) | Yes, original. |
| FoxBatch source (`tools/foxbatch_src`) | Yes, original. It *calls* FoxBrowser's public classes (the same ones FoxBrowser's own export uses) and adds its own root-motion and held-pose fixes. |
| FoxBatch prebuilt binary (release zip only) | Yes: compiled from that source, with no FoxBrowser code inside. `FoxBatch.exe` is the standard .NET app launcher. |

**How it was made, for transparency:** this isn't a "clean room" reimplementation in the strict legal sense. FoxBatch links against FoxBrowser's libraries instead of reimplementing the Fox Engine formats, and FoxBrowser's binaries were inspected (decompiled) to learn which of its classes to call. No FoxBrowser code was copied into this project.

**Not affiliated with or endorsed by Konami or Kojima Productions.** *Metal Gear Solid* and *The Phantom Pain* are trademarks of Konami Digital Entertainment. The animations you export are Konami's copyrighted assets. Use them for personal and modding purposes in line with the game's terms and your local law, and **don't redistribute the exported files**.

## FoxBrowser is required (and isn't part of this project)

This pipeline **needs FoxBrowser's binaries to work**. It uses FoxBrowser's command line and libraries to read the game's archives and to solve the animation rig. Download FoxBrowser yourself from its official page:

**https://www.nexusmods.com/metalgearsolidvtpp/mods/2531**

- **FoxBrowser and its author aren't associated with this project** and don't endorse it. Report problems with this pipeline here, not to FoxBrowser's author.
- **FoxBrowser isn't included or redistributed here, in any form.** Its page doesn't allow uploading it to other sites, so get it only from the link above.
- **This project doesn't modify, convert or fork FoxBrowser.** Your copy is used as-is: its libraries are read from your `FoxBrowser.exe` into a temporary folder for the duration of the run, and that folder is deleted afterwards.
- FoxBrowser's own distribution permissions are on its Nexus page. They require permission from its author before modifying its files, using its assets, or creating forks or alternative versions of it, and they don't allow using its assets in paid mods. Respect them in anything you build with this pipeline.

---

## Quick start

1. Check the requirements below.
2. Download **`MGSV_AnimPipeline.zip`** from this repository's **Releases** page and unzip it anywhere. The zip includes the prebuilt FoxBatch; a plain clone of the repository doesn't (see "Rebuilding FoxBatch").
3. Double-click **`Run_MGSV_Anim_Pipeline.bat`** and answer the questions (press Enter to accept a `[default]`):
   1. **Output folder**: where the finished animations go.
   2. **Game folder**: your `MGS_TPP` install (e.g. `...\steamapps\common\MGS_TPP`). This is found automatically through Steam if possible.
   3. **FoxBrowser folder**: the folder containing `FoxBrowser.exe` and its `dict` folder.
   4. **Blender**: `blender.exe`. The newest install in `C:\Program Files\Blender Foundation` is suggested.
4. Confirm, and leave it running. Progress is shown in the window.

Your answers are saved in `settings.txt` and offered as defaults next time.

## Requirements

| What | Notes |
|---|---|
| Windows 10/11 (64-bit) | PowerShell 5.1 (built in) |
| **MGSV: The Phantom Pain** (Steam, PC) | A normal install; nothing is modified. Data is only read. |
| **FoxBrowser** | **Required.** MGSV asset browser by a third-party author: https://www.nexusmods.com/metalgearsolidvtpp/mods/2531. Not part of or associated with this project. Tested with the 2026-08-07 build. The pipeline uses its archive reader and animation code. |
| **Blender 4.2 or newer** | Tested with 4.5. Used headless (no window opens). |
| **.NET 10 runtime (x64)** | Needed to run FoxBatch. Get it at https://dotnet.microsoft.com/download/dotnet/10.0 (".NET Runtime"). |
| Microsoft Visual C++ Redistributable (x64) | Usually already installed. Needed by one of FoxBrowser's libraries. |
| Disk space | About **6 GB** free on the output drive while running, about **0.7 GB** when finished |

## What you get

```
<output folder>\
  player2_resident\0000_<clip name>.glb   one GLB per clip, one folder per animation archive
  player2_cqc\...
  pl_rcvr_ar00\...
  ...
  manifest.csv                           every clip: archive, index, name, frame count, fps, root travel, ...
  logs\                                  FoxBatch and Blender logs
```

**What each GLB contains**
- Snake's full skeleton: an `Armature` node, a `[Root]` bone and 153 `SKL_*` bones. It's identical in every file, so the clips are interchangeable.
- Exactly **one animation**, named after the clip (e.g. `snapnon_q_wk_jmp_wk_250_l`).
- No meshes, materials or images. Typical size is about 180 KB.

**Conventions**
- glTF standard: **Y-up, metres**. Timing is **59.94 fps** (the game's rate).
- **Root motion is on the `[Root]` bone**, relative to the first frame: every clip starts at the origin facing glTF +Z. In engines, choose `[Root]` as the root-motion bone (e.g. Unreal "Enable Root Motion", or Unity's root node setting). For in-place clips, ignore or delete `[Root]`'s animation; the body pose doesn't depend on it.
- Bind/rest pose = Snake's default skeleton (`sna0_main0_def`). Any Snake outfit model uses the same skeleton.

**Which archives are what**
- `player2_*`: Snake's own movement and actions (`player2_resident` alone is about 1,285 clips: walking, running, crouching, crawling, cover, combat, damage…; plus CQC, horse, vehicles, ladders, pipes, cardboard box, carry, helicopter, online…).
- `pl_rcvr_*`, `pl_stock_*`, `pl_ubrrl_*`, `pl_eqp_*`, `pl_mission_*`: weapon handling (reloads etc.), bionic arms, shield, mission-specific moves. These are often **upper-body layers** that the game blends on top of locomotion, so bones a layer doesn't animate (often the legs) stay at the rest pose.
- `pl_brrl_*`, `pl_mgzn_*`, `pl_ubrrl_gp*`: **single-frame grip poses** for weapon attachments, exported as a 2-frame held pose. In `manifest.csv` these have `frames` = 1, if you want to filter them out.
- **Facial animation archives are skipped** on purpose.

## How it works

```
your game ──FoxBrowser CLI──► Snake's skeleton (.fmdl), help bones (.frdv), human rig (.frig), 132 animation archives (.mtar)
                                   │
                                   ▼
                FoxBatch (uses FoxBrowser's own libraries): for every clip
                  solve the rig, IK and help bones exactly like FoxBrowser's "Rip for Blender" export
                  → skeleton-only FBX + root-motion data
                                   │
                                   ▼
                Blender, several workers in parallel: FBX → animation-only GLB, root motion keyed on [Root]
```

Step by step (`tools\pipeline.ps1`):
1. **Checks** the game, FoxBrowser, Blender and the .NET runtime.
2. **Unpacks FoxBrowser's libraries** from your `FoxBrowser.exe` (a .NET single-file app) into a work folder, and copies its `dict` (name dictionary) folder.
3. **Extracts from your game** with FoxBrowser's command line (`search` / `extract`):
   - `sna0_main0_def.fmdl`: Snake's skeleton (default fatigues).
   - `sna0_main0_def.frdv`: "help bone" rules (twist and corrective bones).
   - `human_finger.frig`: despite its name, the **full human body rig** (18 rig units, 53 bones). Game animations drive these rig units, not bones directly.
   - Every `.mtar` under `Assets/tpp/motion/mtar/player2/` except facial ones. Duplicates are resolved by preferring the patched copy in `0/00.dat`.
4. **FoxBatch** (`tools\foxbatch`, source in `tools\foxbatch_src`) bakes each clip onto the skeleton using FoxBrowser's own animation code, so the result matches FoxBrowser's GUI export exactly. On top of that it fixes two problems in FoxBrowser's export:
   - **Root motion:** FoxBrowser exports clips in place and drops the root trajectory. FoxBatch reads the clip's root track and saves it beside each FBX.
   - **Held poses:** FoxBrowser's FBX writer skips bones whose value never changes, and those fall back to the rest pose. That affected most clips (e.g. fingers held curled) and every single-frame pose. FoxBatch makes sure every bone is keyed at its real value.
5. **Blender** (`tools\blender\batch_fbx_to_anim_glb.py`) imports each FBX, removes the mesh, keeps the axis correction, keys the root motion onto `[Root]`, names the animation after the clip and exports a GLB. It runs up to 6 workers in parallel.
6. **Finishes:** copies `manifest.csv`, moves the logs, and deletes the work folder (`<output>\_pipeline_work`) if everything succeeded.

**Re-running resumes:** clips that are already finished are skipped. If something fails, the work folder is kept and the next run continues from where it stopped.

## Running it by hand / options

```
powershell -ExecutionPolicy Bypass -File tools\pipeline.ps1 -GameDir "<MGS_TPP>" -OutDir "<output>" `
    -FoxBrowserDir "<FoxBrowser folder>" -BlenderExe "<blender.exe>" [-Workers 4] [-Only player2_jump] [-KeepIntermediate]
```
- `-Workers N`: number of parallel Blender processes (default: half your CPU threads, at most 6).
- `-Only <text>`: only process archives whose name contains `<text>` (handy for a quick test: `-Only player2_jump` takes about 4 minutes).
- `-KeepIntermediate`: keep the work folder (FBXs etc.) afterwards.

## Checking results (optional)

`tools\qa` holds two helper scripts:
- `render_skeleton.py` renders a clip as stick figures at several frames (blue = start, orange = end), which is useful for spotting broken poses and seeing root motion:
  `blender.exe -b --factory-startup -noaudio --python tools\qa\render_skeleton.py -- <clip.glb> <out.png> 5`
- `glb_inspect.py` (plain Python 3) prints node positions from a GLB: `python tools\qa\glb_inspect.py <clip.glb> SKL_000_WAIST SKL_004_HEAD`

## Troubleshooting

| Problem | Fix |
|---|---|
| ".NET 10 runtime not found" | Install the .NET Runtime 10 (x64), see Requirements. |
| "chunk0.dat not found" | Give the `MGS_TPP` folder (the one containing `master`). |
| A FoxBrowser window opens | Shouldn't happen. If it does, close it; it means FoxBrowser received an unexpected argument (please check `_pipeline_work\fox_*.err.txt`). |
| "...missing after unpacking" / FoxBatch crashes at start | Your FoxBrowser build differs from the tested one. Rebuild FoxBatch against it (see below). Also install the VC++ Redistributable. |
| Some clips failed in Blender | See `logs\blender_worker_*.log`. Run the `.bat` again; it retries only the missing clips. |
| Very slow | Lower `-Workers` if the PC is memory-limited, or raise it on a big CPU. Most of the time is spent in the Blender step. |

## Rebuilding FoxBatch (only if needed)

FoxBatch is a small C# console app (`tools\foxbatch_src\Program.cs`) that calls FoxBrowser's libraries. To rebuild it, for example for a newer FoxBrowser version, you need a .NET SDK that can target `net10.0`:
1. Run the pipeline once with `-KeepIntermediate -Only player2_jump`. The unpacked FoxBrowser libraries are then in `<output>\_pipeline_work\foxbatch`.
2. `dotnet build -c Release -p:FoxLibs="<output>\_pipeline_work\foxbatch"` in `tools\foxbatch_src`.
3. Copy `bin\Release\net10.0\FoxBatch.dll`, `.exe`, `.runtimeconfig.json` and `.deps.json` into `tools\foxbatch`.

FoxBatch can also be run on its own: `FoxBatch --model <fmdl> --frig <frig> --frdv <frdv> --mtar <mtar> --out <dir> [--no-mesh] [--skip-existing] [--from N --to M] [--only <name>] [--probe] [--dumptracks <i>]`.

## Package contents

```
Run_MGSV_Anim_Pipeline.bat        start here
README.md                         this file
LICENSE                           MIT License (this project's own code only)
tools\pipeline.ps1                the pipeline (steps 1–6)
tools\detect.ps1                  finds defaults for the questions
tools\foxbatch\                   prebuilt FoxBatch, release zip only (FoxBrowser's libraries are added at run time)
tools\foxbatch_src\               FoxBatch source + project file
tools\blender\batch_fbx_to_anim_glb.py   FBX → GLB conversion (Blender)
tools\qa\                         optional checking scripts
```

## Notes

- The exported animations are Konami's assets, extracted from your own copy of the game. Use them for personal and modding purposes only, and don't redistribute them.
- FoxBrowser is a third-party tool by its own author. This project doesn't include it; it uses your copy at run time.
- Ground Zeroes is not handled (TPP only).
- **License:** the scripts and FoxBatch source in this project are released under the **MIT License** (see `LICENSE`), the usual choice for tools like this. The license covers only this project's own code. It grants no rights to the game's data, to the animations you export, or to FoxBrowser.
- If you contribute, never commit game files, exported animations, FoxBrowser files, or `settings.txt` (it holds your local paths). `.gitignore` blocks these.
