#!/bin/bash
# Home Design 3D Linux Setup Script
# Run once: bash setup-hd3d-linux.sh [--with-translation]
# Creates wrapper, patches QML files. Translation is optional (--with-translation flag).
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
for arg in "$@"; do
    case $arg in
        --with-translation|-t) WITH_TRANSLATION=true ;;
        --help|-h)
            echo "Usage: bash setup-hd3d-linux.sh [--with-translation]"
            echo "  --with-translation, -t   Apply PT-BR translation (optional)"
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
# Intel HD 6000 lacks Vulkan 1.3 features DXVK needs; wined3d runs on OpenGL.
export PROTON_USE_WINED3D=1
export QTWEBENGINE_REMOTE_DEBUGGING=9222
# Qt Quick's threaded render loop stretches UI animations on this Wine/wined3d
# setup (clicks are handled fast, but menu transitions take seconds). The basic
# loop drives animations from the GUI event loop instead.
export QSG_RENDER_LOOP=basic
# Keep the engine's stdout/stderr (QML console.log, warnings) in a log file
exec "${args[@]}" > /tmp/hd3d-game.log 2>&1
EOF
chmod +x "$WRAPPER"
log "Wrapper created: $WRAPPER"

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
         BrowserDelegate.qml BrowserForm.qml HomeDesignSkins.qml MyProjectsMenu.qml Main.qml; do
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

# Main.qml: bypass SMFlows placement gate for saveFeature (best effort)
if ! grep -q "saveFeature" "$QML_DIR/Main.qml"; then
    warn "Main.qml: saveFeature gate not found - verify manually if new project fails"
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

# ─── 6. Find QtWebEngine Cookies database for Apple login ───
PFX_DIR="$HOME/.local/share/Steam/steamapps/compatdata/420000/pfx"
COOKIES_DB=""
for candidate in \
    "$PFX_DIR/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Cookies" \
    "$PFX_DIR/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Network/Cookies" \
    "$PFX_DIR/drive_c/users/steamuser/AppData/Roaming/QtWebEngine/Default/Cookies"; do
    if [[ -f "$candidate" ]]; then
        COOKIES_DB="$candidate"
        break
    fi
done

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
echo -e "${BLUE}Apple ID Login (cookie injection):${NC}"
if [[ -n "$COOKIES_DB" ]]; then
    echo "   Cookies database found at:"
    echo "   $COOKIES_DB"
    echo ""
    echo "   1. In Chrome: login at https://api.homedesign3d.app/webview/login"
    echo "   2. DevTools -> Application -> Cookies -> copy SF3SESSID value"
    echo "   3. Run this command (replace <YOUR_COOKIE>):"
    echo ""
    echo "   sqlite3 \"$COOKIES_DB\" \\"
    echo "     \"INSERT OR REPLACE INTO cookies (host_key, name, value, path, expires_utc, is_secure, is_httponly) VALUES ('api.homedesign3d.app', 'SF3SESSID', '<YOUR_COOKIE>', '/', 9999999999, 1, 1);\""
else
    echo "   Cookies database NOT FOUND automatically."
    echo "   Typical locations to check:"
    echo "   $PFX_DIR/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Cookies"
    echo "   $PFX_DIR/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Network/Cookies"
    echo "   $PFX_DIR/drive_c/users/steamuser/AppData/Roaming/QtWebEngine/Default/Cookies"
    echo ""
    echo "   Once you find it, run:"
    echo "   sqlite3 \"<PATH_TO_COOKIES_DB>\" \\"
    echo "     \"INSERT OR REPLACE INTO cookies (host_key, name, value, path, expires_utc, is_secure, is_httponly) VALUES ('api.homedesign3d.app', 'SF3SESSID', '<YOUR_COOKIE>', '/', 9999999999, 1, 1);\""
fi
echo ""
echo -e "${GREEN}Enjoy!${NC}"