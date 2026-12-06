# Home Design 3D on Linux (Steam app 420000)

## 🚀 Quick Install (Recommended)

```bash
git clone https://github.com/gr33dster-glitch/home-design-3d-linux.git
cd home-design-3d-linux
bash setup-hd3d-linux.sh [--with-translation]
```

The script does everything automatically:
- Translation is **optional** (run with `--with-translation` flag or run `apply-pt.sh` later)
- All messages in English
- Auto-detects QtWebEngine Cookies database for Apple login
- Cria wrapper em `~/HomeDesign3D-Linux/hd3d-engine-launch.sh`
- Applies PT-BR translation (optional)
- Patches QMLs (cache, async thumbnails, faster animations)
- Mostra no final a **linha exata para colar nas Launch Options da Steam**


![Home Design 3D](https://cdn.cloudflare.steamstatic.com/steam/apps/420000/header.jpg)

**[Steam Store Page](https://store.steampowered.com/app/420000/Home_Design_3D/)** | Tested on **CachyOS (Arch-based) Linux** with **Intel HD 6000**, Mesa 26.3.1, Vulkan 1.3.363, Wayland/KWin, Proton Experimental

---

## ✅ What Works

| Feature | Status |
|---------|--------|
| Game launch | ✅ Native Qt engine via Proton |
| Apple/Steam login | ✅ Persistent via SF3SESSID cookie injection |
| New project creation | ✅ Fixed (entitlement gate bypassed) |
| UI menus (hamburger, projects) | ✅ ~9ms open, ~320ms animation |
| Objects / Architecture / Textures browsers | ✅ Category cache + async thumbnails |
| Category switching (cold) | ~0.6–0.9s (C++ DB limit, not fixable in QML) |
| Category switching (warm) | ✅ Instant (12-category LRU cache) |
| **PT-BR translation** | ✅ Full UI + objects + categories + tags |
| Texture import (camera/file) | ✅ Native |
| 3D model import | ❌ Not supported (dev-only XLSX metadata import) |

---

## 🚀 Quick Start

### 1. Steam Launch Options (apenas variáveis — **não funciona sozinha**)

> ⚠️ **Aviso**: Esta opção só define variáveis de ambiente. Ela **não** troca o executável WPF pelo Qt nativo. Use apenas se já estiver usando o wrapper abaixo.
Right-click Home Design 3D → Properties → General → Launch Options:

```bash
PROTON_USE_WINED3D=1 %command%
```

> **Why:** Intel HD 6000 lacks Vulkan 1.3 features DXVK needs; `wined3d` runs on OpenGL.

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
# Intel HD 6000 lacks Vulkan 1.3 features DXVK needs; wined3d runs on OpenGL.
export PROTON_USE_WINED3D=1
export QTWEBENGINE_REMOTE_DEBUGGING=9222
# Qt Quick's threaded render loop stretches UI animations on this Wine/wined3d
# setup (clicks are handled fast, but menu transitions take seconds). The basic
# loop drives animations from the GUI event loop instead.
export QSG_RENDER_LOOP=basic
# Keep the engine's stdout/stderr (QML console.log, warnings) in a log file
exec "${args[@]}" > /tmp/hd3d-game.log 2>&1
```

Then in Steam → Properties → General → **Launch Options**, put:
```
/full/path/to/hd3d-engine-launch.sh %command%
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
| `ObjectsBrowser.qml`, `MaterialsBrowser.qml`, `JoineriesBrowser.qml`, `OpeningsBrowser.qml` | **Per-category model cache** (key = revision + category). Clears on `objDB.objectsChanged` / `materialsChanged`. LRU size = **12 categories**. |
| `BrowserDelegate.qml` | Thumbnail `asynchronous: true` |
| `BrowserForm.qml` | GridView `cacheBuffer: cellHeight * 2` |

> **Cache behavior:** First visit to a category = ~0.6–0.9s (C++ `objDB.getObjectsFromCategory` rebuilds 584 items). Revisit = instant. Cache survives category switches; cleared only when DB revision changes.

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
| QtWebEngine (Chromium 69) too old for modern Apple login | Use Chrome → extract `SF3SESSID` → inject into Qt cookie DB (see below) |

---

## 🔐 Apple Login (Cookie Injection)

The embedded QtWebEngine (Chromium 69) can't handle modern Apple ID flow.

1. In Chrome: login to Apple at `https://api.homedesign3d.app/webview/login`
2. Open DevTools → Application → Cookies → copy `SF3SESSID` value
3. Inject into Wine prefix cookie DB:
   ```bash
   PFX="$HOME/.local/share/Steam/steamapps/compatdata/420000/pfx"
   sqlite3 "$PFX/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Cookies" \
     "INSERT OR REPLACE INTO cookies (host_key, name, value, path, expires_utc, is_secure, is_httponly) VALUES ('api.homedesign3d.app', 'SF3SESSID', '<YOUR_COOKIE>', '/', 9999999999, 1, 1);"
   ```
4. Restart game — login persists as your Apple ID.

---

## 📁 Repository Structure

```
home-design-3d-linux/
├── hd3d-engine-launch.sh          # Steam launch wrapper
├── apply-pt.sh                     # PT-BR translation script
├── localization/
│   ├── localization.csv.orig-en    # Pristine backups
│   ├── categories.csv.orig-en
│   ├── objects.csv.orig-en
│   └── tags.csv.orig-en
└── qml-linux-fixes/                # Modified QML files (copy to game Resources/qml/)
    ├── BrowserDelegate.qml
    ├── BrowserForm.qml
    ├── HomeDesignSkins.qml
    ├── JoineriesBrowser.qml
    ├── Main.qml
    ├── MaterialsBrowser.qml
    ├── MyProjectsMenu.qml
    ├── ObjectsBrowser.qml
    └── OpeningsBrowser.qml
```

---

## 🙏 Credits

- Reverse-engineered and tested on **CachyOS Linux** (Arch-based)
- Game: **Home Design 3D** by Anuman Interactive (abandoned Windows title)
- Steam App ID: **420000**

---

## 📄 License

This repository contains configuration fixes and scripts for personal use. The game assets belong to Anuman Interactive. No game binaries or copyrighted assets are distributed here.