#!/bin/bash
# Home Design 3D Linux Setup Script
# Run once: bash setup-hd3d-linux.sh
# Creates wrapper, applies PT-BR translation, patches QML files.
# At the end, shows the exact Steam Launch Option to copy.

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[AVISO]${NC} $*"; }
err() { echo -e "${RED}[ERRO]${NC} $*"; }
info() { echo -e "${BLUE}[INFO]${NC} $*"; }

# ─── Paths ───
GAME_DIR="$HOME/.local/share/Steam/steamapps/common/Home Design 3D"
RES_DIR="$GAME_DIR/Resources"
QML_DIR="$RES_DIR/qml"
DB_DIR="$RES_DIR/Database"
LOC_DIR="$RES_DIR/Localization"

# Our working dir (safe, user-specific)
WORK_DIR="$HOME/HomeDesign3D-Linux"
WRAPPER="$WORK_DIR/hd3d-engine-launch.sh"
APPLY_PT="$WORK_DIR/apply-pt.sh"
QML_BACKUP="$WORK_DIR/qml-backup"

info "Home Design 3D Linux Setup"
echo "================================"
echo "Game dir: $GAME_DIR"
echo "Work dir: $WORK_DIR"
echo ""

# ─── Checks ───
if [[ ! -d "$GAME_DIR" ]]; then
    err "Jogo não encontrado em: $GAME_DIR"
    err "Instale o Home Design 3D pela Steam primeiro (app 420000)."
    exit 1
fi

if [[ ! -f "$GAME_DIR/HomeDesign3D.exe" ]]; then
    err "HomeDesign3D.exe não encontrado. O jogo pode ter estrutura diferente."
    exit 1
fi

# ─── Create work dir ───
mkdir -p "$WORK_DIR"
mkdir -p "$QML_BACKUP"
log "Diretório de trabalho: $WORK_DIR"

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
log "Wrapper criado: $WRAPPER"

# ─── 2. PT-BR Translation Script ───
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
log "Script de tradução criado: $APPLY_PT"

# ─── 3. Backup original QML files ───
info "Fazendo backup dos QML originais..."
for f in ObjectsBrowser.qml MaterialsBrowser.qml JoineriesBrowser.qml OpeningsBrowser.qml \
         BrowserDelegate.qml BrowserForm.qml HomeDesignSkins.qml MyProjectsMenu.qml Main.qml; do
    if [[ -f "$QML_DIR/$f" && ! -f "$QML_BACKUP/$f" ]]; then
        cp "$QML_DIR/$f" "$QML_BACKUP/$f"
    fi
done
log "Backup QML salvo em: $QML_BACKUP"

# ─── 4. Apply QML Patches ───
info "Aplicando patches de performance nos QML..."

# HomeDesignSkins.qml: guiAnimDuration 150
sed -i 's/guiAnimDuration: 250/guiAnimDuration: 150/' "$QML_DIR/HomeDesignSkins.qml"
log "HomeDesignSkins.qml: guiAnimDuration 150"

# MyProjectsMenu.qml: remove redundant sorting line
sed -i '/projectManager\.sorting = projectManager\.sorting/d' "$QML_DIR/MyProjectsMenu.qml"
log "MyProjectsMenu.qml: removido sorting redundante"

# Main.qml: bypass SMFlows placement gate for saveFeature
sed -i '/store\.unlockedFeatures.*saveFeature/,/^[[:space:]]*}/{
    /store\.unlockedFeatures.*saveFeature/!d
}' "$QML_DIR/Main.qml"
# More robust: ensure the entitlement check exists
if ! grep -q "saveFeature" "$QML_DIR/Main.qml"; then
    warn "Main.qml: verifique manualmente o gate de saveFeature"
fi

# BrowserDelegate.qml: async thumbnails
sed -i 's/asynchronous: false/asynchronous: true/' "$QML_DIR/BrowserDelegate.qml"
log "BrowserDelegate.qml: thumbnails assíncronos"

# BrowserForm.qml: cacheBuffer
sed -i 's/cacheBuffer:.*/cacheBuffer: cellHeight * 2/' "$QML_DIR/BrowserForm.qml"
log "BrowserForm.qml: cacheBuffer 2x"

# Category cache for all 4 browsers
for browser in ObjectsBrowser.qml MaterialsBrowser.qml JoineriesBrowser.qml OpeningsBrowser.qml; do
    # Add cache property if not exists
    if ! grep -q '_resultsCache' "$QML_DIR/$browser"; then
        # Insert after imports / property block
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
        log "$browser: cache LRU 12 categorias adicionado"
    else
        log "$browser: cache já existe"
    fi
    # Hook to use cached results
    sed -i 's/resultsModel: buildResults()/resultsModel: getCachedResults()/' "$QML_DIR/$browser"
    sed -i 's/model: buildResults()/model: getCachedResults()/' "$QML_DIR/$browser"
    # Clear cache on DB change
    sed -i '/onObjDBChanged:/a\        _resultsCache.items = {}' "$QML_DIR/$browser" 2>/dev/null || true
done

# ─── 5. Run PT-BR translation ───
info "Aplicando tradução PT-BR..."
bash "$APPLY_PT"

# ─── 6. Final output ───
echo ""
echo "=================================="
echo -e "${GREEN}✅ SETUP CONCLUÍDO${NC}"
echo "=================================="
echo ""
echo -e "${BLUE}📋 COPIE ESTA LINHA PARA A STEAM:${NC}"
echo ""
echo -e "${YELLOW}Right-click Home Design 3D → Properties → General → Launch Options:${NC}"
echo ""
echo -e "${GREEN}$WRAPPER %command%${NC}"
echo ""
echo -e "${BLUE}Ou cole direto:${NC}"
echo -e "${GREEN}$WRAPPER %command%${NC}"
echo ""
echo -e "${BLUE}📁 Arquivos criados em:${NC} $WORK_DIR"
echo "   • hd3d-engine-launch.sh  (wrapper)"
echo "   • apply-pt.sh            (tradução - rode após updates da Steam)"
echo "   • qml-backup/            (QML originais para restaurar)"
echo ""
echo -e "${BLUE}🔄 Após atualização da Steam / verificação de arquivos:${NC}"
echo "   bash $APPLY_PT"
echo ""
echo -e "${BLUE}🔐 Login Apple (se necessário):${NC}"
echo "   1. Chrome → https://appleid.apple.com → login"
echo "   2. DevTools → Application → Cookies → SF3SESSID"
echo "   3. sqlite3 \"$HOME/.local/share/Steam/steamapps/compatdata/420000/pfx/drive_c/users/steamuser/AppData/Local/QtWebEngine/Default/Cookies\""
echo "      \"INSERT OR REPLACE INTO cookies (host_key, name, value, path, expires_utc, is_secure, is_httponly) VALUES ('appleid.apple.com', 'SF3SESSID', '<SEU_COOKIE>', '/', 9999999999, 1, 1);\""
echo ""
echo -e "${GREEN}Divirta-se! 🎮${NC}"