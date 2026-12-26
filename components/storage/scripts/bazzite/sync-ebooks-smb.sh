#!/usr/bin/env bash
set -euo pipefail

# Sincronizza solo file EPUB e PDF verso un remote rclone (es. SMB),
# preservando la struttura delle cartelle e dando precedenza agli EPUB.
# Piattaforma: Bazzite (Fedora Atomic) / Bash 5+.

DEFAULT_ENV_FILE="${SYNC_ENV_FILE:-$HOME/.config/rclone-sync/ebook-smb-sync.env}"
EXPLICIT_ENV_FILE=""
DRY_RUN=0
LIST_ONLY=0

usage() {
    cat <<'EOF'
Uso: sync-ebooks-smb [opzioni]

Opzioni:
  --dry-run            Esegue rclone in modalità simulazione senza trasferire file
  --list-only          Stampa i percorsi relativi selezionati (EPUB/PDF) ed esce
  --config <env_file>  Carica le variabili dal file .env indicato
  -h, --help           Mostra questa guida

Variabili d'ambiente principali (o via file .env):
  SYNC_SOURCE_DIR      Directory sorgente locale (supporta symlink; obbligatoria)
  SYNC_REMOTE_TARGET   Destinazione rclone nel formato <remote>:<percorso>
  SYNC_MODE            copy (default) oppure sync (con --delete-excluded)
  SYNC_PRECEDENCE      folder (default) oppure stem
  RCLONE_TRANSFERS     Numero di trasferimenti paralleli (default: 4)
  SYNC_LOCK_FILE       Percorso del lock file flock
  SYNC_ENV_FILE        Percorso alternativo del file .env predefinito
EOF
}

log() {
    printf '[sync-ebooks-smb] %s\n' "$*" >&2
}

die() {
    log "ERRORE: $*"
    exit 1
}

load_env_file() {
    local env_file="$1"
    local line key value

    while IFS= read -r line || [[ -n "$line" ]]; do
        # Ignora righe vuote e commenti
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue

        # Rimuove eventuale prefisso "export "
        line="${line#export }"

        if [[ "$line" != *=* ]]; then
            continue
        fi

        key="${line%%=*}"
        value="${line#*=}"

        # Rimuove spazi attorno alla chiave
        key="${key#"${key%%[![:space:]]*}"}"
        key="${key%"${key##*[![:space:]]}"}"

        if [[ ! "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
            continue
        fi

        # Non sovrascrive variabili già esportate dall'ambiente chiamante
        if [[ -n "${!key+x}" ]]; then
            continue
        fi

        # Rimuove eventuali apici esterni corrispondenti
        if [[ ${#value} -ge 2 ]]; then
            if [[ "${value:0:1}" == '"' && "${value: -1}" == '"' ]]; then
                value="${value:1:-1}"
            elif [[ "${value:0:1}" == "'" && "${value: -1}" == "'" ]]; then
                value="${value:1:-1}"
            fi
        fi

        printf -v "$key" '%s' "$value"
    done < "$env_file"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run)
                DRY_RUN=1
                shift
                ;;
            --list-only)
                LIST_ONLY=1
                shift
                ;;
            --config)
                [[ $# -ge 2 ]] || die "L'opzione --config richiede un percorso file."
                EXPLICIT_ENV_FILE="$2"
                shift 2
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "Opzione non riconosciuta: $1 (usa --help)."
                ;;
        esac
    done
}

build_file_list() {
    local source_dir="$1"
    local precedence="$2"
    local out_file="$3"

    local rel dir base base_lc ext stem_lc
    local -A epub_dirs=()
    local -A epub_stems=()
    local -a epubs=()
    local -a pdfs=()

    while IFS= read -r -d '' rel; do
        rel="${rel#./}"
        base="${rel##*/}"
        base_lc="${base,,}"

        # Doppia guardia su file temporanei o incompleti
        if [[ "$base_lc" == *.part || "$base" == .__tmp_* ]]; then
            continue
        fi

        if [[ "$rel" == */* ]]; then
            dir="${rel%/*}"
        else
            dir="."
        fi

        ext="${base_lc##*.}"
        stem_lc="${base_lc%.*}"

        case "$ext" in
            epub)
                epubs+=("$rel")
                epub_dirs["$dir"]=1
                epub_stems["$dir/$stem_lc"]=1
                ;;
            pdf)
                pdfs+=("$rel")
                ;;
        esac
    done < <(
        cd "$source_dir" &&
            find . -mindepth 1 -name '.*' -prune -o -type f \( -iname '*.epub' -o -iname '*.pdf' \) -print0
    )

    {
        for rel in "${epubs[@]}"; do
            printf '%s\n' "$rel"
        done

        for rel in "${pdfs[@]}"; do
            if [[ "$rel" == */* ]]; then
                dir="${rel%/*}"
            else
                dir="."
            fi

            base="${rel##*/}"
            base_lc="${base,,}"
            stem_lc="${base_lc%.*}"

            if [[ "$precedence" == "folder" ]]; then
                if [[ -z "${epub_dirs[$dir]+x}" ]]; then
                    printf '%s\n' "$rel"
                fi
            else
                if [[ -z "${epub_stems[$dir/$stem_lc]+x}" ]]; then
                    printf '%s\n' "$rel"
                fi
            fi
        done
    } | LC_ALL=C sort > "$out_file"
}

main() {
    parse_args "$@"

    if [[ -n "$EXPLICIT_ENV_FILE" ]]; then
        [[ -f "$EXPLICIT_ENV_FILE" ]] || die "File di configurazione non trovato: $EXPLICIT_ENV_FILE"
        load_env_file "$EXPLICIT_ENV_FILE"
    elif [[ -f "$DEFAULT_ENV_FILE" ]]; then
        load_env_file "$DEFAULT_ENV_FILE"
    fi

    local source_raw="${SYNC_SOURCE_DIR:-}"
    local remote_target="${SYNC_REMOTE_TARGET:-}"
    local sync_mode="${SYNC_MODE:-copy}"
    local precedence="${SYNC_PRECEDENCE:-folder}"
    local transfers="${RCLONE_TRANSFERS:-4}"
    local lock_file="${SYNC_LOCK_FILE:-${XDG_RUNTIME_DIR:-/tmp}/ebook-smb-sync.lock}"

    [[ -n "$source_raw" ]] || die "SYNC_SOURCE_DIR non impostata."

    case "$sync_mode" in
        copy|sync) ;;
        *) die "SYNC_MODE non valido: '$sync_mode' (usa 'copy' o 'sync')." ;;
    esac

    case "$precedence" in
        folder|stem) ;;
        *) die "SYNC_PRECEDENCE non valido: '$precedence' (usa 'folder' o 'stem')." ;;
    esac

    if [[ ! "$transfers" =~ ^[1-9][0-9]*$ ]]; then
        die "RCLONE_TRANSFERS deve essere un intero positivo: '$transfers'."
    fi

    local source_dir
    if ! source_dir="$(realpath -e "$source_raw" 2>/dev/null)" || [[ ! -d "$source_dir" ]]; then
        log "Directory sorgente non disponibile (disco non montato?): $source_raw. Uscita senza errori."
        exit 0
    fi

    if [[ "$LIST_ONLY" -eq 0 ]]; then
        [[ -n "$remote_target" ]] || die "SYNC_REMOTE_TARGET non impostata."
        [[ "$remote_target" == *:* ]] || die "SYNC_REMOTE_TARGET deve avere il formato <remote>:<percorso>: '$remote_target'."

        exec 9>"$lock_file"
        if ! flock -n 9; then
            log "Un'altra istanza di sync-ebooks-smb è già in esecuzione. Uscita."
            exit 0
        fi
    fi

    local list_file
    list_file="$(mktemp)"
    trap 'rm -f "${list_file:-}"' EXIT

    build_file_list "$source_dir" "$precedence" "$list_file"

    local file_count
    file_count="$(wc -l < "$list_file")"
    file_count="${file_count//[[:space:]]/}"

    if [[ "$LIST_ONLY" -eq 1 ]]; then
        cat "$list_file"
        log "File selezionati: $file_count (precedenza: $precedence, sorgente: $source_dir)"
        exit 0
    fi

    if [[ "$file_count" -eq 0 ]]; then
        log "Nessun file EPUB o PDF trovato in $source_dir. Uscita."
        exit 0
    fi

    command -v rclone >/dev/null 2>&1 || die "rclone non è installato o non è nel PATH."

    local remote_prefix="${remote_target%%:*}"
    local remote_name="${remote_prefix}:"
    if [[ -z "$remote_prefix" ]]; then
        die "Nome remote vuoto in SYNC_REMOTE_TARGET: '$remote_target'."
    fi

    if ! rclone listremotes | grep -Fxq "$remote_name"; then
        die "Remote rclone '$remote_name' non configurato. Esegui 'rclone config' per crearlo."
    fi

    if ! rclone lsd "$remote_name" --contimeout 5s --timeout 10s --retries 1 >/dev/null 2>&1; then
        log "Remote '$remote_name' non raggiungibile al momento. Uscita senza errori."
        exit 0
    fi

    local -a cmd=(rclone)
    if [[ "$sync_mode" == "sync" ]]; then
        cmd+=(sync --delete-excluded)
    else
        cmd+=(copy)
    fi

    cmd+=(
        "$source_dir"
        "$remote_target"
        --files-from-raw "$list_file"
        --transfers "$transfers"
        --stats-one-line
        --stats=30s
        --create-empty-src-dirs=false
        --modify-window 2s
    )

    if [[ "$DRY_RUN" -eq 1 ]]; then
        cmd+=(--dry-run)
        log "Esecuzione in modalità dry-run ($file_count file selezionati, precedenza: $precedence)."
    else
        log "Avvio $sync_mode di $file_count file verso '$remote_target' (precedenza: $precedence)."
    fi

    "${cmd[@]}"
    log "Operazione completata."
}

main "$@"
