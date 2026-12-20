#!/usr/bin/env bash
set -euo pipefail

PORT="${UNSLOTH_STUDIO_PORT:-8888}"
BASE_URL="${UNSLOTH_STUDIO_URL:-http://127.0.0.1:${PORT}}"
BASE_URL="${BASE_URL%/}"
UNSLOTH_BIN="${UNSLOTH_BIN:-$HOME/.local/bin/unsloth}"
UNSLOTH_PYTHON="${UNSLOTH_PYTHON:-$HOME/.unsloth/studio/unsloth_studio/bin/python}"
UNSLOTH_STUDIO_HOME="${UNSLOTH_STUDIO_HOME:-$HOME/.unsloth/studio}"
LOG_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/unsloth-worker"
LOG_FILE="${LOG_DIR}/studio.log"
API_KEY_FILE="${UNSLOTH_API_KEY_FILE:-$HOME/.config/unsloth-worker/api_key}"

is_studio_healthy() {
    curl -fsS --connect-timeout 1 --max-time 3 "${BASE_URL}/api/health" 2>/dev/null \
        | grep -q "Unsloth UI Backend"
}

get_auth_token() {
    if [[ -n "${UNSLOTH_API_KEY:-}" ]]; then
        printf '%s' "$UNSLOTH_API_KEY"
        return 0
    fi
    if [[ -f "$API_KEY_FILE" ]]; then
        tr -d '\r\n' < "$API_KEY_FILE"
        return 0
    fi
    if [[ -x "$UNSLOTH_PYTHON" ]]; then
        "$UNSLOTH_PYTHON" -c '
import sys
from unsloth_cli._inference import verify_studio_identity, _studio_token
base = sys.argv[1]
if verify_studio_identity(base):
    sys.stdout.write(_studio_token() or "")
' "$BASE_URL" 2>/dev/null || true
    fi
}

print_gpu_status() {
    if command -v nvidia-smi >/dev/null 2>&1; then
        echo "--- GPU / VRAM ---"
        nvidia-smi --query-gpu=name,memory.used,memory.total,utilization.gpu --format=csv,noheader
    fi
}

cmd_start() {
    if is_studio_healthy; then
        echo "OK: Unsloth Studio e gia attivo su ${BASE_URL}"
        exit 0
    fi

    if [[ ! -x "$UNSLOTH_BIN" ]]; then
        echo "ERRORE: eseguibile Unsloth non trovato: ${UNSLOTH_BIN}" >&2
        exit 1
    fi

    mkdir -p "$LOG_DIR"
    echo "Avvio Unsloth Studio su ${BASE_URL} (UNSLOTH_STUDIO_ENABLE_MCP=1)..."
    UNSLOTH_STUDIO_ENABLE_MCP=1 nohup "$UNSLOTH_BIN" studio -p "$PORT" >>"$LOG_FILE" 2>&1 </dev/null &
    disown || true

    local i
    for i in $(seq 1 60); do
        if is_studio_healthy; then
            echo "OK: Unsloth Studio pronto su ${BASE_URL} (log: ${LOG_FILE})"
            print_gpu_status
            exit 0
        fi
        sleep 0.5
    done

    echo "ERRORE: timeout in attesa di ${BASE_URL}/api/health. Controlla ${LOG_FILE}" >&2
    exit 1
}

cmd_status() {
    if is_studio_healthy; then
        echo "OK: Unsloth Studio ONLINE su ${BASE_URL}"
        local token
        token="$(get_auth_token)"
        if [[ -n "$token" ]]; then
            echo "--- Modelli caricati (LLM) ---"
            local status_json
            status_json="$(curl -fsS --max-time 5 -H "Authorization: Bearer ${token}" \
                "${BASE_URL}/api/inference/status" 2>/dev/null || echo '')"
            if [[ -n "$status_json" ]]; then
                python3 - "$status_json" <<'PYEOF'
import json, sys
try:
    d = json.loads(sys.argv[1])
    keys = (
        "active_model",
        "loaded",
        "gguf_variant",
        "context_length",
        "is_vision",
        "supports_tools",
        "supports_reasoning",
    )
    print(json.dumps({k: d.get(k) for k in keys}, indent=2, ensure_ascii=False))
except Exception:
    print(sys.argv[1])
PYEOF
            else
                echo "(status LLM non disponibile)"
            fi
        fi
    else
        echo "OFFLINE: Unsloth Studio non risponde su ${BASE_URL}"
    fi
    print_gpu_status
}

cmd_free_gpu() {
    if ! is_studio_healthy; then
        echo "Unsloth Studio non e attivo: nessuna sessione da scaricare."
        print_gpu_status
        exit 0
    fi

    local token
    token="$(get_auth_token)"
    if [[ -z "$token" ]]; then
        echo "ERRORE: impossibile ottenere token di autenticazione per Unsloth Studio." >&2
        exit 1
    fi

    echo "Scaricamento modelli dalla VRAM..."
    local status_json
    status_json="$(curl -fsS --max-time 10 -H "Authorization: Bearer ${token}" \
        "${BASE_URL}/api/inference/status" 2>/dev/null || echo '{}')"

    python3 - "$status_json" "$BASE_URL" "$token" <<'PYEOF'
import json
import sys
import urllib.request

status = json.loads(sys.argv[1] or "{}")
base_url = sys.argv[2]
token = sys.argv[3]
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}

targets = []
for item in status.get("loaded") or []:
    if isinstance(item, str) and item not in targets:
        targets.append(item)
ident = status.get("model_identifier")
if isinstance(ident, str) and ident and ident not in targets:
    targets.append(ident)

for target in targets:
    req = urllib.request.Request(
        f"{base_url}/api/inference/unload",
        data=json.dumps({"model_path": target}).encode(),
        headers=headers,
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            resp.read()
        print(f"Scaricato LLM: {target}")
    except Exception as exc:
        print(f"Avviso unload LLM {target}: {exc}")

for path, label in (
    ("/api/inference/images/unload", "image"),
    ("/api/inference/video/unload", "video"),
):
    req = urllib.request.Request(f"{base_url}{path}", headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            resp.read()
        print(f"Verificato unload slot: {label}")
    except Exception:
        pass
PYEOF

    print_gpu_status
}

cmd_stop() {
    if is_studio_healthy; then
        cmd_free_gpu || true
    fi

    local stopped=0
    local pidfile pid cmdline
    shopt -s nullglob
    for pidfile in "${UNSLOTH_STUDIO_HOME}"/studio-*.pid; do
        pid="$(head -n 1 "$pidfile" 2>/dev/null | tr -dc '0-9')"
        if [[ -n "$pid" && -d "/proc/${pid}" ]]; then
            cmdline="$(tr '\0' ' ' < "/proc/${pid}/cmdline" 2>/dev/null || true)"
            if [[ "$cmdline" == *unsloth* || "$cmdline" == *studio* ]]; then
                echo "Invio SIGTERM a Unsloth Studio (PID ${pid})..."
                kill -TERM "$pid" 2>/dev/null || true
                stopped=1
            fi
        fi
    done
    shopt -u nullglob

    if [[ "$stopped" -eq 0 ]]; then
        echo "Nessun PID Unsloth Studio attivo trovato in ${UNSLOTH_STUDIO_HOME}."
    else
        sleep 2
    fi
    print_gpu_status
}

cmd_logs() {
    if [[ -f "$LOG_FILE" ]]; then
        tail -n 60 "$LOG_FILE"
    else
        echo "Nessun log trovato in ${LOG_FILE}"
    fi
}

cmd_help() {
    cat <<EOF
Uso: unsloth-ctl <comando>

Comandi:
  start      Avvia Unsloth Studio in background con UNSLOTH_STUDIO_ENABLE_MCP=1
  status     Mostra stato di Unsloth Studio, modello attivo e VRAM GPU
  free-gpu   Scarica i modelli dalla VRAM (es. prima del gaming) senza chiudere Studio
  unload     Alias di free-gpu
  stop       Scarica i modelli e arresta pulitamente Unsloth Studio
  logs       Mostra le ultime 60 righe di ${LOG_FILE}
  help       Mostra questo messaggio
EOF
}

case "${1:-help}" in
    start) cmd_start ;;
    status) cmd_status ;;
    free-gpu|unload) cmd_free_gpu ;;
    stop) cmd_stop ;;
    logs) cmd_logs ;;
    help|-h|--help) cmd_help ;;
    *)
        echo "Comando sconosciuto: $1" >&2
        cmd_help >&2
        exit 1
        ;;
esac
