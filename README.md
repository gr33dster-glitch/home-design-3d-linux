# Home Design 3D on Linux (Steam app 420000)

## 🚀 Quick Install (Recommended)

```bash
git clone https://github.com/gr33dster-glitch/home-design-3d-linux.git
cd home-design-3d-linux
bash setup-hd3d-linux.sh [--with-translation] [--legacy-gpu]
```

The script does everything automatically:
- Translation is **optional** (run with `--with-translation` flag or run `apply-pt.sh` later)
- GPU backend is **DXVK (Vulkan) by default** — faster on AMD, NVIDIA, newer Intel and Steam Deck. Use `--legacy-gpu` only for old GPUs without Vulkan 1.3 support (e.g. Intel HD 6000), which need WineD3D (OpenGL)
- All messages in English
- Cria wrapper em `~/HomeDesign3D-Linux/hd3d-engine-launch.sh`
- Applies PT-BR translation (optional)
- Patches QMLs (cache, async thumbnails, faster animations, import-plan gate)
- Shows the exact line to paste into Steam Launch Options at the end*


![Home Design 3D](https://cdn.cloudflare.steamstatic.com/steam/apps/420000/header.jpg)

**[Steam Store Page](https://store.steampowered.com/app/420000/Home_Design_3D/)** | Tested on **CachyOS (Arch-based) Linux** with **Intel HD 6000**, Mesa 26.3.1, Vulkan 1.3.363, Wayland/KWin, Proton Experimental

---

## ✅ What Works

| Feature | Status |
|---------|--------|
| Game launch | ✅ Native Qt engine via Proton |
| New project creation | ✅ Fixed (entitlement gate bypassed) |
| Import floor plan (JPG/PNG) | ✅ Fixed (file picker opens; entitlement gate bypassed) |
| UI menus (hamburger, projects) | ✅ ~9ms open, ~320ms animation |
| Objects / Architecture / Textures browsers | ✅ Category cache + async thumbnails |
| Category switching (cold) | ~0.6–0.9s (C++ DB limit, not fixable in QML) |
| Category switching (warm) | ✅ Instant (12-category LRU cache) |
| **PT-BR translation** | ✅ Full UI + objects + categories + tags |
| Texture import (camera/file) | ✅ Native |
| 3D model import | ❌ Not supported (dev-only XLSX metadata import) |

---

## 🚀 Quick Start

### 1. Steam Launch Options (environment variables only — **does not work alone**)

> ⚠️ **Warning**: This option only sets environment variables. It does **not** swap the WPF executable for the native Qt engine. Use only if you are already using the wrapper below.
Right-click Home Design 3D -> Properties -> General -> Launch Options:

By default, use no extra variable — DXVK (Vulkan) is used, which is faster on AMD, NVIDIA, newer Intel and Steam Deck.

Only for old GPUs without Vulkan 1.3 support (e.g. Intel HD 6000), use:

```bash
PROTON_USE_WINED3D=1 %command%
```

> **Why:** Intel HD 6000 lacks Vulkan 1.3 features DXVK needs; `wined3d` runs on OpenGL. On modern GPUs, forcing WineD3D loses FPS — leave it off.

### 2. Create the Launch Wrapper
Save as `hd3d-engine-launch.sh` and make executable (`chmod +x`):

```bash
#!/bin/bash
# Steam launch wrapper for Home Design 3D (app 420000).
# Swaps the WPF host (SMFlows.HD3DHost.exe) for the native Qt engine.
args=("$@")
found=0
for i in "${!args[@]}"; do
    if [[ "${args[$i]}" == *"SMFlows.HD3DHost.exe"* ]]; then
        args[$i]="${args[$i]//SMFlows.HD3DHost.exe/HomeDesign3D.exe}"
        found=1
    fi
done
if [[ $found -eq 0 ]]; then
    echo "hd3d-launch: host exe not found in: $*" >&2
fi
# Default: DXVK (Vulkan) — faster on AMD, NVIDIA, newer Intel and Steam Deck.
# Only enable WineD3D below for old GPUs without Vulkan 1.3 support
# (e.g. Intel HD 6000): uncomment the next line, or re-run setup
# with --legacy-gpu. WineD3D runs on OpenGL and is slower on modern GPUs.
# export PROTON_USE_WINED3D=1
export QTWEBENGINE_REMOTE_DEBUGGING=9222
# Qt Quick's threaded render loop stretches UI animations on this Wine
# setup (clicks are handled fast, but menu transitions take seconds). The basic
# loop drives animations from the GUI event loop instead.
export QSG_RENDER_LOOP=basic
# Keep the engine's stdout/stderr (QML console.log, warnings) in a log file
exec "${args[@]}" > /tmp/hd3d-game.log 2>&1
```

Then in Steam -> Properties -> General -> **Launch Options**, put:
```
/full/path/to/home-design-3d-linux/hd3d-engine-launch.sh %command%
```

---

## ⚡ UI Performance Fixes (QML)

All modified files go in:
```
$HOME/.local/share/Steam/steamapps/common/Home Design 3D/Resources/qml/
```

### Key Changes

| File | Fix |
|------|-----|
| `HomeDesignSkins.qml` | `guiAnimDuration: 150` (was 250) — faster animations |
| `MyProjectsMenu.qml` | Removed redundant `projectManager.sorting = projectManager.sorting` — menu opens in **9ms** (was ~580ms) |
| `Main.qml` | Bypass SMFlows placement gate when `store.unlockedFeatures` contains `saveFeature` |
| `ShareMenu.qml` | Skip the import-plan placement gate when `store.unlockedFeatures` contains `Store.ExportImport` or `Store.EntireContentAccess` — fixes the dead "Import floor plan" click under Wine |
| `ObjectsBrowser.qml`, `MaterialsBrowser.qml`, `JoineriesBrowser.qml`, `OpeningsBrowser.qml` | **Per-category model cache** (key = revision + category). Clears on `objDB.objectsChanged` / `materialsChanged`. LRU size = **12 categories**. |
| `BrowserDelegate.qml` | Thumbnail `asynchronous: true` |
| `BrowserForm.qml` | GridView `cacheBuffer: cellHeight * 2` |

> **Cache behavior:** First visit to a category = ~0.6–0.9s (C++ `objDB.getObjectsFromCategory` rebuilds 584 items). Revisit = instant. Cache survives category switches; cleared only when DB revision changes.

---

## 🖼️ Import Floor Plan (JPG/PNG)

The "Import floor plan" button used to do nothing: `ShareMenu.qml` called
`store.triggerPlacement("import_blueprint_click")`, which can return `false`
under Wine/Proton even when the account already owns `Store.ExportImport`.
The handler returned before opening the picker, with no error message.

The setup script patches `ShareMenu.qml` to honour the local entitlement first:

```qml
var unlocked = store.unlockedFeatures ? store.unlockedFeatures : "";
var importUnlocked = unlocked.indexOf("Store.ExportImport") !== -1
                  || unlocked.indexOf("Store.EntireContentAccess") !== -1;
if (placement.length > 0 && !importUnlocked) {
    if (!store.triggerPlacement(placement))
        return;
}
```

Accounts that do not own the pack still go through the normal paywall.

After the patch, **Import floor plan → Select image** opens the game's own Qt
`Select Image` dialog (it uses `QtQuick.Dialogs`, so no extra DLLs or native
Linux dialog are needed). The chosen image is stored as an `imported_plan`
object inside the `.hd3d` project and can be scaled, moved or deleted in 2D
view.

> If a Steam update replaces `ShareMenu.qml`, re-run `setup-hd3d-linux.sh` to
> apply the patch again.

---

## 🌍 PT-BR Translation

The game ships a complete `pt` column in all CSVs but Steam reports `brazilian`, which the app doesn't recognize → falls back to English.

### Apply Translation (run after every Steam update / file verification)

Save as `apply-pt.sh` and run:

```bash
#!/bin/bash
# Makes Home Design 3D display Portuguese (the game's own "pt" column).
# Run after every Steam update / file verification (both restore the CSVs).
set -euo pipefail

GAME="$HOME/.local/share/Steam/steamapps/common/Home Design 3D"
RES="$GAME/Resources"
BACKUP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

python3 - "$RES" "$BACKUP" <<'PY'
import csv, io, os, shutil, sys

res, backup = sys.argv[1], sys.argv[2]
targets = [
    (f"{res}/Localization/localization.csv", f"{backup}/localization.csv.orig-en"),
    (f"{res}/Database/categories.csv",       f"{backup}/categories.csv.orig-en"),
    (f"{res}/Database/objects.csv",          f"{backup}/objects.csv.orig-en"),
    (f"{res}/Database/tags.csv",             f"{backup}/tags.csv.orig-en"),
]

for path, orig in targets:
    if not os.path.exists(path):
        print(f"MISSING {path}")
        continue
    if not os.path.exists(path + ".orig-en") and os.path.exists(orig):
        shutil.copy2(orig, path + ".orig-en")

    source = path + ".orig-en" if os.path.exists(path + ".orig-en") else path
    rows = list(csv.reader(io.StringIO(open(source, encoding="utf-8").read()),
                           delimiter=";", quotechar='"'))
    hdr = rows[0]
    if "pt" not in hdr or "en" not in hdr:
        print(f"SKIP {path} (no en/pt columns)")
        continue
    n, ie, ip = len(hdr), hdr.index("en"), hdr.index("pt")
    out, swapped = [hdr], 0
    for r in rows[1:]:
        r = r + [""] * (n - len(r))
        if r[ip].strip():
            r[ie] = r[ip]
            swapped += 1
        out.append(r)
    buf = io.StringIO()
    csv.writer(buf, delimiter=";", quotechar='"', lineterminator="\n").writerows(out)
    open(path, "w", encoding="utf-8", newline="").write(buf.getvalue())
    print(f"OK {os.path.basename(path)}: {swapped} strings PT")

print("\nDone. Restart Home Design 3D to apply.")
PY
```

### What Gets Translated
| File | Strings Swapped |
|------|-----------------|
| `localization.csv` | 1,617 UI strings |
| `categories.csv` | 118 category names |
| `objects.csv` | 4,091 object names |
| `tags.csv` | 104 tag names |

> ~50 UI strings and ~350 objects lack PT in the original CSV — they stay in English.

### One-Time Setup (pristine backups)
```bash
mkdir -p $HOME/hd3d-backup/localization
cd $HOME/.local/share/Steam/steamapps/common/Home\ Design\ 3D/Resources
cp Localization/localization.csv $HOME/hd3d-backup/localization/localization.csv.orig-en
cp Database/categories.csv $HOME/hd3d-backup/localization/categories.csv.orig-en
cp Database/objects.csv $HOME/hd3d-backup/localization/objects.csv.orig-en
cp Database/tags.csv $HOME/hd3d-backup/localization/tags.csv.orig-en
```

Then put `apply-pt.sh` in that folder and run it after updates.

---

## 🐛 Known Issues / Limitations

| Issue | Workaround |
|-------|------------|
| First category load ~0.6–0.9s | Unavoidable — C++ rebuilds 584-item model from CSV |
| No 3D model import for users | Dev module only imports XLSX metadata, not meshes |
| Steam updates overwrite QML + CSVs | Re-apply QML fixes + run `apply-pt.sh` |

---



---

## 📁 Repository Structure

```
home-design-3d-linux/
├── setup-hd3d-linux.sh            # Automated setup + QML patches
├── hd3d-engine-launch.sh          # Steam launch wrapper
└── README.md
```

`setup-hd3d-linux.sh` patches these files in the game's `Resources/qml/`
directory (pristine copies are saved to `~/HomeDesign3D-Linux/qml-backup/`
before the first change):

- `HomeDesignSkins.qml`
- `MyProjectsMenu.qml`
- `Main.qml`
- `ShareMenu.qml`
- `ObjectsBrowser.qml`
- `MaterialsBrowser.qml`
- `JoineriesBrowser.qml`
- `OpeningsBrowser.qml`
- `BrowserDelegate.qml`
- `BrowserForm.qml`

The optional `apply-pt.sh` translation script is generated in
`~/HomeDesign3D-Linux/`.

## 🙏 Credits

- Tested on **CachyOS Linux** (Arch-based)
- Game: **Home Design 3D** by Anuman Interactive (abandoned Windows title)
- Steam App ID: **420000**

---

## 📄 License

This repository contains configuration fixes and scripts for personal use. The game assets belong to Anuman Interactive. No game binaries or copyrighted assets are distributed here.