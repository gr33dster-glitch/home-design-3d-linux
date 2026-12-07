#!/bin/bash
# Home Design 3D Linux Setup Script
# Run once: bash setup-hd3d-linux.sh [--with-translation] [--legacy-gpu]
# Creates wrapper, patches QML files (UI performance + new-project and
# import-plan entitlement gates). Translation is optional (--with-translation flag).
# GPU backend is DXVK (Vulkan) by default. Use --legacy-gpu only for old GPUs
# without Vulkan 1.3 support (e.g. Intel HD 6000), which need WineD3D (OpenGL).
# At the end, shows the exact Steam Launch Option to copy.

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err() { echo -e "${RED}[ERROR]${NC} $*"; }
info() { echo -e "${BLUE}[INFO]${NC} $*"; }

# ─── Parse args ───
WITH_TRANSLATION=false
LEGACY_GPU=false
for arg in "$@"; do
    case $arg in
        --with-translation|-t) WITH_TRANSLATION=true ;;
        --legacy-gpu) LEGACY_GPU=true ;;
        --help|-h)
            echo "Usage: bash setup-hd3d-linux.sh [--with-translation] [--legacy-gpu]"
            echo "  --with-translation, -t   Apply PT-BR translation (optional)"
            echo "  --legacy-gpu             Use WineD3D instead of DXVK (only for old GPUs"
            echo "                           without Vulkan 1.3 support, e.g. Intel HD 6000)"
            exit 0
            ;;
        *) err "Unknown option: $arg"; exit 1 ;;
    esac
done

# ─── Paths ───
GAME_DIR="$HOME/.local/share/Steam/steamapps/common/Home Design 3D"
RES_DIR="$GAME_DIR/Resources"
QML_DIR="$RES_DIR/qml"
DB_DIR="$RES_DIR/Database"
LOC_DIR="$RES_DIR/Localization"

WORK_DIR="$HOME/HomeDesign3D-Linux"
WRAPPER="$WORK_DIR/hd3d-engine-launch.sh"
APPLY_PT="$WORK_DIR/apply-pt.sh"
QML_BACKUP="$WORK_DIR/qml-backup"

info "Home Design 3D Linux Setup"
echo "================================"
echo "Game dir: $GAME_DIR"
echo "Work dir: $WORK_DIR"
echo "Translation: $([ "$WITH_TRANSLATION" = true ] && echo "YES" || echo "NO (use --with-translation to enable)")"
echo "GPU backend: $([ "$LEGACY_GPU" = true ] && echo "WineD3D (legacy, --legacy-gpu)" || echo "DXVK (default)")"
echo ""

# ─── Checks ───
if [[ ! -d "$GAME_DIR" ]]; then
    err "Game not found at: $GAME_DIR"
    err "Install Home Design 3D via Steam first (app 420000)."
    exit 1
fi

if [[ ! -f "$GAME_DIR/HomeDesign3D.exe" ]]; then
    err "HomeDesign3D.exe not found. Game structure may differ."
    exit 1
fi

# ─── Create work dir ───
mkdir -p "$WORK_DIR"
mkdir -p "$QML_BACKUP"
log "Work directory: $WORK_DIR"

# ─── 1. Launch Wrapper ───
# Default: DXVK (Vulkan). It is much faster than WineD3D (OpenGL) on AMD,
# NVIDIA, newer Intel GPUs and Steam Deck. WineD3D is only enabled when
# --legacy-gpu was passed, for old GPUs without Vulkan 1.3 support
# (e.g. Intel HD 6000).
cat > "$WRAPPER" <<'EOF'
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
EOF
if [[ "$LEGACY_GPU" = true ]]; then
    sed -i 's/^# export PROTON_USE_WINED3D=1/export PROTON_USE_WINED3D=1/' "$WRAPPER"
    log "Wrapper created: $WRAPPER (WineD3D enabled for legacy GPU)"
else
    log "Wrapper created: $WRAPPER (DXVK by default)"
fi
chmod +x "$WRAPPER"

# ─── 2. PT-BR Translation Script (created but not run unless requested) ───
cat > "$APPLY_PT" <<'EOF'
#!/bin/bash
# Applies PT-BR translation by copying 'pt' column to 'en' column in game CSVs.
# Run after every Steam update / file verification.
set -euo pipefail

GAME_DIR="$HOME/.local/share/Steam/steamapps/common/Home Design 3D"
RES_DIR="$GAME_DIR/Resources"
BACKUP_DIR="$HOME/HomeDesign3D-Linux"

python3 - "$RES_DIR" "$BACKUP_DIR" <<'PY'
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
EOF
chmod +x "$APPLY_PT"
log "Translation script created: $APPLY_PT (run manually or with --with-translation)"

# ─── 3. Backup original QML files ───
info "Backing up original QML files..."
for f in ObjectsBrowser.qml MaterialsBrowser.qml JoineriesBrowser.qml OpeningsBrowser.qml \
         BrowserDelegate.qml BrowserForm.qml HomeDesignSkins.qml MyProjectsMenu.qml Main.qml \
         ShareMenu.qml; do
    if [[ -f "$QML_DIR/$f" && ! -f "$QML_BACKUP/$f" ]]; then
        cp "$QML_DIR/$f" "$QML_BACKUP/$f"
    fi
done
log "QML backup saved to: $QML_BACKUP"

# ─── 4. Apply QML Patches ───
info "Applying QML performance patches..."

# HomeDesignSkins.qml: guiAnimDuration 150
sed -i 's/guiAnimDuration: 250/guiAnimDuration: 150/' "$QML_DIR/HomeDesignSkins.qml"
log "HomeDesignSkins.qml: guiAnimDuration 150"

# MyProjectsMenu.qml: remove redundant sorting line
sed -i '/projectManager\.sorting = projectManager\.sorting/d' "$QML_DIR/MyProjectsMenu.qml"
log "MyProjectsMenu.qml: removed redundant sorting"

# Main.qml: "New project" uses a Steam placement gate that fails under Wine,
# so the click dies before the project is created. Entitled users (saveFeature
# unlocked) must skip it, while unentitled accounts keep the normal paywall.
if ! python3 - "$QML_DIR/Main.qml" <<'PY'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
patched = 'store.unlockedFeatures.indexOf(store.saveFeature) === -1 && !store.triggerPlacement("new_project_limit")'
if patched in text:
    print("Main.qml: new-project gate already patched")
    sys.exit(0)

old = '''                if (store.usePlacements && !store.triggerPlacement("new_project_limit"))
                    return;'''
new = '''                // Linux/Wine: the SMFlows placement host is unavailable, so
                // triggerPlacement() fails and silently blocks creation. Skip the
                // gate when the save feature is already unlocked (entitled user).
                if (store.usePlacements && store.unlockedFeatures.indexOf(store.saveFeature) === -1 && !store.triggerPlacement("new_project_limit"))
                    return;'''
if old not in text:
    print("Main.qml: new-project gate block not found", file=sys.stderr)
    sys.exit(1)
path.write_text(text.replace(old, new, 1), encoding="utf-8")
print("Main.qml: new-project gate patched")
PY
then
    warn "Main.qml: new-project gate patch not applied (block layout changed?)"
else
    log "Main.qml: new-project entitlement gate bypassed"
fi

# ShareMenu.qml: the "Import floor plan" click uses a Steam placement gate.
# Under Wine that gate can return false even when the account owns the
# import/export pack, so the button looks dead (no file picker, no message).
# Honour the local entitlement first and keep the paywall otherwise.
if ! python3 - "$QML_DIR/ShareMenu.qml" <<'PY'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
if "Store.ExportImport" in text:
    print("ShareMenu.qml: import gate already patched")
    sys.exit(0)

old = '''                    if (store.usePlacements) {
                        if (placement.length > 0 && !store.triggerPlacement(placement))
                            return;
                    } else if (application.smflowsIsPlacementActive("import_blueprint")) {'''
new = '''                    if (store.usePlacements) {
                        // Linux/Wine: Steam's placement backend can answer false even
                        // when the account already owns the import/export pack, which
                        // silently kills this click. Honour the local entitlement first
                        // and only ask the placement backend when the pack is missing.
                        var unlocked = store.unlockedFeatures ? store.unlockedFeatures : "";
                        var importUnlocked = unlocked.indexOf("Store.ExportImport") !== -1
                                          || unlocked.indexOf("Store.EntireContentAccess") !== -1;
                        if (placement.length > 0 && !importUnlocked) {
                            if (!store.triggerPlacement(placement))
                                return;
                        }
                    } else if (application.smflowsIsPlacementActive("import_blueprint")) {'''
if old not in text:
    print("ShareMenu.qml: import gate block not found", file=sys.stderr)
    sys.exit(1)
path.write_text(text.replace(old, new, 1), encoding="utf-8")
print("ShareMenu.qml: import gate patched")
PY
then
    warn "ShareMenu.qml: import gate patch not applied (block layout changed?)"
else
    log "ShareMenu.qml: import plan entitlement gate bypassed"
fi

# BrowserDelegate.qml: async thumbnails
sed -i 's/asynchronous: false/asynchronous: true/' "$QML_DIR/BrowserDelegate.qml"
log "BrowserDelegate.qml: async thumbnails"

# BrowserForm.qml: cacheBuffer
sed -i 's/cacheBuffer:.*/cacheBuffer: cellHeight * 2/' "$QML_DIR/BrowserForm.qml"
log "BrowserForm.qml: cacheBuffer 2x"

# Category cache for all 4 browsers
for browser in ObjectsBrowser.qml MaterialsBrowser.qml JoineriesBrowser.qml OpeningsBrowser.qml; do
    if ! grep -q '_resultsCache' "$QML_DIR/$browser"; then
        sed -i '/^import/a\
\
property var _resultsCache: ({"rev": undefined, "items": ({})})\
\
function getCachedResults() {\
    var rev = (objDB && objDB.revision) ? objDB.revision : 0\
    var key = rev + "|" + (currentCategory ? currentCategory.categoryId : "all")\
    var cache = _resultsCache\
    if (cache.rev !== rev) {\
        cache.rev = rev\
        cache.items = {}\
    }\
    if (cache.items[key] !== undefined) {\
        return cache.items[key]\
    }\
    var model = buildResults()\
    if (Object.keys(cache.items).length >= 12) {\
        var firstKey = Object.keys(cache.items)[0]\
        delete cache.items[firstKey]\
    }\
    cache.items[key] = model\
    return model\
}' "$QML_DIR/$browser"
        log "$browser: LRU cache (12 categories) added"
    else
        log "$browser: cache already exists"
    fi
    sed -i 's/resultsModel: buildResults()/resultsModel: getCachedResults()/' "$QML_DIR/$browser"
    sed -i 's/model: buildResults()/model: getCachedResults()/' "$QML_DIR/$browser"
    # Clear cache on DB change
    sed -i '/onObjDBChanged:/a\        _resultsCache.items = {}' "$QML_DIR/$browser" 2>/dev/null || true
done

# ─── 5. Optional: Run PT-BR translation ───
if [[ "$WITH_TRANSLATION" = true ]]; then
    info "Applying PT-BR translation..."
    bash "$APPLY_PT"
else
    info "Skipping translation (use --with-translation or run: bash $APPLY_PT)"
fi

# ─── 7. Final output ───
echo ""
echo "=================================="
echo -e "${GREEN}SETUP COMPLETE${NC}"
echo "=================================="
echo ""
echo -e "${BLUE}COPY THIS LINE TO STEAM:${NC}"
echo ""
echo -e "${YELLOW}Right-click Home Design 3D -> Properties -> General -> Launch Options:${NC}"
echo ""
echo -e "${GREEN}$WRAPPER %command%${NC}"
echo ""
echo -e "${BLUE}Files created in:${NC} $WORK_DIR"
echo "   hd3d-engine-launch.sh   (wrapper - put in Steam Launch Options)"
echo "   apply-pt.sh             (translation - run after Steam updates)"
echo "   qml-backup/             (original QML files for restore)"
echo ""
echo -e "${BLUE}After Steam update / verify files:${NC}"
echo "   bash $APPLY_PT"
echo ""
echo -e "${GREEN}Enjoy!${NC}"