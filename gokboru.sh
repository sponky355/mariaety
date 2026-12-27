#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
#  Gokboru / Moriarty - Instalador + Web Workspace (Linux/Render)
#
#  Modos:
#    ./gokboru.sh                # auto (instala si hace falta, arranca)
#    ./gokboru.sh --no-browser   # auto, sin abrir navegador
#    ./gokboru.sh --install      # solo instalar
#    ./gokboru.sh --run          # solo arrancar (falla si no hay entorno)
#    ./gokboru.sh --force        # forzar reinstalacion
#    ./gokboru.sh --break-system # permitir --break-system-packages
#
#  Log: ./moriarty-start.log
# ============================================================

cd "$(dirname "$0")"
PROJECT_DIR="$(pwd)"
VENV_DIR="$PROJECT_DIR/.venv"
VENV_PY="$VENV_DIR/bin/python"
LOG_FILE="$PROJECT_DIR/moriarty-start.log"
ARGS_ORIG=("$@")

MODO="auto"
FORZAR=0
NO_BROWSER=0
BREAK_SYSTEM=0

for arg in "$@"; do
    case "$arg" in
        --install)      MODO="install" ;;
        --run)          MODO="run" ;;
        --force)        FORZAR=1 ;;
        --no-browser)   NO_BROWSER=1 ;;
        --break-system) BREAK_SYSTEM=1 ;;
        -h|--help)
            sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "[ERROR] Argumento desconocido: $arg" >&2
            exit 2
            ;;
    esac
done

: > "$LOG_FILE"
log()  { echo "$*" | tee -a "$LOG_FILE"; }
info() { log "[INFO]  $*"; }
ok()   { log "[OK]    $*"; }
warn() { log "[AVISO] $*"; }
err()  { log "[ERROR] $*" >&2; }

on_error() {
    local rc=$?
    local line=${1:-?}
    local cmd=${2:-?}
    {
        echo ""
        echo "===== FALLO EN gokboru.sh ====="
        echo "línea:      $line"
        echo "comando:    $cmd"
        echo "exit code:  $rc"
        echo "pwd:        $(pwd)"
        echo "args:       ${ARGS_ORIG[*]:-}"
        echo "VENV_PY:    $VENV_PY (existe: $([ -x "$VENV_PY" ] && echo sí || echo no))"
        echo "python3:    $(command -v python3 || echo 'no encontrado')"
        echo "pip:        $(command -v pip || echo 'no encontrado')"
        echo "bash:       $BASH_VERSION"
        echo "--- últimas líneas de $LOG_FILE ---"
        tail -n 40 "$LOG_FILE" 2>/dev/null || true
        echo "===== FIN DEL FALLO ====="
    } | tee -a "$LOG_FILE" >&2
}
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

log "============================================================"
log "  GOKBORU / MORIARTY - INSTALADOR + WEB WORKSPACE (Linux)"
log "  Fecha: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
log "  Dir:   $PROJECT_DIR"
log "  Args:  ${ARGS_ORIG[*]:-}"
log "============================================================"

# ---------- Utilidades ----------
detectar_python() {
    local cand
    for cand in python3.11 python3.12 python3.13 python3.10 python3; do
        if command -v "$cand" >/dev/null 2>&1; then
            if "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3,11) else 1)' 2>/dev/null; then
                echo "$cand"
                return 0
            fi
        fi
    done
    return 1
}

venv_compatible() {
    [ -x "$VENV_PY" ] || return 1
    "$VENV_PY" -c 'import sys; sys.exit(0 if sys.version_info >= (3,11) else 1)' 2>/dev/null || return 1
    "$VENV_PY" -c 'import moriarty' 2>/dev/null || return 1
    return 0
}

python_importa_moriarty() {
    local py="$1"
    "$py" -c "import moriarty" >/dev/null 2>&1
}

borrar_venv() {
    if [ -d "$VENV_DIR" ]; then
        warn "Borrando entorno incompatible: $VENV_DIR"
        rm -rf "$VENV_DIR"
        ok "Entorno anterior eliminado."
    fi
}

health_ok() {
    local py="$1"
    "$py" - <<'PY' 2>/dev/null
import sys, urllib.request, json
try:
    with urllib.request.urlopen("http://127.0.0.1:8765/api/health", timeout=2) as r:
        d = json.loads(r.read().decode())
        sys.exit(0 if d.get("status") == "ok" else 1)
except Exception:
    sys.exit(1)
PY
}

pip_install() {
    local py="$1"; shift
    local args=("$@")

    # 1) Intento normal (venv o entorno no gestionado)
    if "$py" -m pip install "${args[@]}" >>"$LOG_FILE" 2>&1; then
        return 0
    fi

    # 2) Si PEP 668, reintentar con --break-system-packages
    if grep -q "externally-managed-environment" "$LOG_FILE" 2>/dev/null; then
        if [ "$BREAK_SYSTEM" -eq 1 ]; then
            warn "PEP 668 detectado. Reintentando con --break-system-packages..."
            if "$py" -m pip install --break-system-packages "${args[@]}" >>"$LOG_FILE" 2>&1; then
                return 0
            fi
        else
            warn "PEP 668 detectado pero --break-system no fue habilitado."
            warn "Si quieres forzar: ./gokboru.sh --break-system"
        fi
    fi

    return 1
}

# ---------- FASE 1: Detectar estado ----------
NECESITA_INSTALAR=0

# Prioridad 1: venv compatible ya existente
if [ -d "$VENV_DIR" ] && venv_compatible; then
    if [ "$FORZAR" -eq 1 ]; then
        info "Modo --force: se reinstalara el entorno."
        NECESITA_INSTALAR=1
    else
        info "Entorno .venv compatible detectado. Saltando instalacion."
    fi
else
    # Prioridad 2: moriarty ya importable en python global (Build Command lo instalo)
    PY_GLOBAL="$(detectar_python || true)"
    if [ -n "$PY_GLOBAL" ] && python_importa_moriarty "$PY_GLOBAL"; then
        if [ "$FORZAR" -eq 1 ]; then
            info "Modo --force: se reinstalara en Python global."
            NECESITA_INSTALAR=1
        else
            info "moriarty ya es importable en $PY_GLOBAL (instalado en build). Saltando instalacion."
        fi
    else
        NECESITA_INSTALAR=1
    fi
fi

# Si es --run puro y no hay nada compatible, fallar
if [ "$MODO" = "run" ] && [ "$NECESITA_INSTALAR" -eq 1 ]; then
    err "No hay entorno compatible y se pidio --run."
    exit 1
fi

# ---------- FASE 2: Instalar (solo si hace falta) ----------
if [ "$NECESITA_INSTALAR" -eq 1 ]; then
    log ""
    log "============================================================"
    log "  INSTALANDO ENTORNO"
    log "============================================================"

    PY_GLOBAL="${PY_GLOBAL:-$(detectar_python || true)}"
    if [ -z "$PY_GLOBAL" ]; then
        err "No se encontro Python 3.11+ en el sistema."
        exit 1
    fi
    info "Python detectado: $PY_GLOBAL ($("$PY_GLOBAL" --version 2>&1))"

    # Intentar crear venv si no hay uno compatible
    if ! venv_compatible; then
        if [ -d "$VENV_DIR" ]; then
            borrar_venv
        fi
        log "[1/6] Creando entorno virtual..."
        if "$PY_GLOBAL" -m venv "$VENV_DIR" >>"$LOG_FILE" 2>&1; then
            ok "Entorno virtual creado en: $VENV_DIR"
        else
            warn "No se pudo crear el venv (ensurepip ausente)."
            warn "Se intentara instalar en el Python global con --break-system-packages."
            VENV_DIR=""
        fi
    fi

    # Elegir Python de instalacion
    if [ -n "${VENV_DIR:-}" ] && [ -x "$VENV_PY" ]; then
        PY_INSTALL="$VENV_PY"
        # shellcheck disable=SC1091
        . "$VENV_DIR/bin/activate"
        ok "Entorno virtual activo: $PY_INSTALL"
    else
        PY_INSTALL="$PY_GLOBAL"
        info "Usando Python global: $PY_INSTALL"
    fi

    log ""
    log "[2/6] Instalando dependencias (pyproject.toml)..."
    if [ ! -f "pyproject.toml" ]; then
        err "No existe pyproject.toml en $PROJECT_DIR."
        exit 1
    fi

    "$PY_INSTALL" -m pip install --upgrade pip setuptools wheel >>"$LOG_FILE" 2>&1 || true

    if pip_install "$PY_INSTALL" -e .; then
        ok "Dependencias instaladas correctamente."
    else
        warn "Fallo la instalacion completa. Reintentando sin zxing-cpp / Pillow..."
        if pip_install "$PY_INSTALL" phonenumbers pypdf dnspython playwright telethon textual; then
            ok "Dependencias instaladas (sin zxing-cpp / Pillow)."
        else
            err "No se pudieron instalar las dependencias."
            err "Revisa $LOG_FILE"
            exit 1
        fi
    fi

    log ""
    log "[3/6] Instalando Chromium para Playwright..."
    if "$PY_INSTALL" -m playwright install chromium >>"$LOG_FILE" 2>&1; then
        ok "Chromium instalado."
    else
        warn "No se pudo instalar Chromium automaticamente."
    fi

    log ""
    log "[4/6] Verificando modulos criticos..."
    if "$PY_INSTALL" -c "import moriarty" >>"$LOG_FILE" 2>&1; then
        ok "moriarty OK"
    else
        err "El paquete moriarty no se puede importar."
        exit 1
    fi
    "$PY_INSTALL" -c "import playwright" 2>/dev/null && ok "playwright OK" || warn "playwright no instalado."
    "$PY_INSTALL" -c "import telethon"   2>/dev/null && ok "telethon OK"   || warn "telethon no instalado."
    "$PY_INSTALL" -c "import textual"    2>/dev/null && ok "textual OK"    || warn "textual no instalado."

    log ""
    if [ ! -f "moriarty-local.sh" ]; then
        log "[5/6] Creando lanzador moriarty-local.sh..."
        if [ -x "$VENV_PY" ]; then
            cat > moriarty-local.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
exec .venv/bin/python -m moriarty "$@"
EOF
        else
            cat > moriarty-local.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
exec python3 -m moriarty "$@"
EOF
        fi
        chmod +x moriarty-local.sh
        ok "Lanzador creado: $PROJECT_DIR/moriarty-local.sh"
    else
        log "[5/6] Lanzador moriarty-local.sh ya existe."
    fi

    log ""
    log "[6/6] Instalacion completa."
fi

if [ "$MODO" = "install" ]; then
    log ""
    log "============================================================"
    log "  ENTORNO LISTO"
    log "============================================================"
    exit 0
fi

# ---------- FASE 3: Arrancar ----------
log ""
log "============================================================"
log "  INICIANDO WEB WORKSPACE"
log "============================================================"

# Elegir Python de ejecucion: venv si existe y es compatible, si no global
if [ -x "$VENV_PY" ] && venv_compatible; then
    PY_RUN="$VENV_PY"
elif [ -n "${PY_GLOBAL:-}" ] && python_importa_moriarty "$PY_GLOBAL"; then
    PY_RUN="$PY_GLOBAL"
else
    PY_RUN="$(detectar_python || true)"
fi

if [ -z "${PY_RUN:-}" ]; then
    err "No se encontro un Python con moriarty importable."
    exit 1
fi

if ! python_importa_moriarty "$PY_RUN"; then
    err "El paquete moriarty no es importable en $PY_RUN."
    exit 1
fi

if health_ok "$PY_RUN"; then
    ok "Servicio ya responde en http://127.0.0.1:8765/ (no se relanza)."
    if [ "$NO_BROWSER" -eq 1 ]; then
        exit 0
    fi
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v xdg-open >/dev/null 2>&1; then
        xdg-open "http://127.0.0.1:8765/" >/dev/null 2>&1 || true
    fi
    exit 0
fi

if command -v lsof >/dev/null 2>&1; then
    PIDS="$(lsof -ti tcp:8765 2>/dev/null || true)"
    if [ -n "$PIDS" ]; then
        warn "Puerto 8765 ocupado por PIDs: $PIDS. Matando..."
        for p in $PIDS; do kill -TERM "$p" 2>/dev/null || true; done
        sleep 2
        for p in $PIDS; do kill -KILL "$p" 2>/dev/null || true; done
    fi
fi

log "[1/3] Levantando servidor web en http://127.0.0.1:8765/ ..."
"$PY_RUN" -m moriarty.web_workspace_entry --no-browser >>"$LOG_FILE" 2>&1 &
SERVER_PID=$!

log "[2/3] Esperando a que el servidor este listo (PID $SERVER_PID)..."
READY=0
for i in $(seq 1 30); do
    if health_ok "$PY_RUN"; then
        READY=1
        break
    fi
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
        err "El proceso del servidor murio durante el arranque (PID $SERVER_PID)."
        tail -n 40 "$LOG_FILE" >&2 || true
        exit 1
    fi
    sleep 1
done

if [ "$READY" -ne 1 ]; then
    err "El servidor no respondio en 30 segundos."
    tail -n 40 "$LOG_FILE" >&2 || true
    kill "$SERVER_PID" 2>/dev/null || true
    exit 1
fi
ok "Servidor listo (PID $SERVER_PID)."

log "[3/3] Verificando configuracion inicial..."
if "$PY_RUN" - <<'PY' >/dev/null 2>&1
import urllib.request
urllib.request.urlopen("http://127.0.0.1:8765/api/config", timeout=5)
PY
then
    ok "Configuracion ya lista."
else
    "$PY_RUN" - <<'PY' >/dev/null 2>&1 || true
import urllib.request, json
req = urllib.request.Request(
    "http://127.0.0.1:8765/api/config",
    data=json.dumps({"setup_complete": True}).encode(),
    method="POST",
    headers={"Content-Type": "application/json"},
)
urllib.request.urlopen(req, timeout=5)
PY
    ok "setup_complete marcado como true."
fi

if [ "$NO_BROWSER" -eq 1 ]; then
    log ""
    ok "--no-browser: servicio en segundo plano, sin abrir navegador."
    exit 0
fi

log ""
log "============================================================"
log "  SERVIDOR WEB EN EJECUCION"
log "============================================================"
log "  URL: http://127.0.0.1:8765/"
log "  Para detenerlo: Ctrl+C o kill $SERVER_PID"

if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v xdg-open >/dev/null 2>&1; then
    xdg-open "http://127.0.0.1:8765/" >/dev/null 2>&1 || true
fi

wait "$SERVER_PID"