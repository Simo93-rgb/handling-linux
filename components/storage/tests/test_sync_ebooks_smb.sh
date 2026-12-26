#!/usr/bin/env bash
set -euo pipefail

# Test unitario locale (senza rete) per sync-ebooks-smb.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYNC_SCRIPT="$SCRIPT_DIR/../scripts/bazzite/sync-ebooks-smb.sh"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

SOURCE_DIR="$TMP_ROOT/library"
SYMLINK_DIR="$TMP_ROOT/downloads-link"

mkdir -p \
    "$SOURCE_DIR/SeriesA/Chapter 1" \
    "$SOURCE_DIR/SeriesB" \
    "$SOURCE_DIR/SeriesC" \
    "$SOURCE_DIR/.covers"

touch \
    "$SOURCE_DIR/SeriesA/Vol 01.epub" \
    "$SOURCE_DIR/SeriesA/Vol 01.pdf" \
    "$SOURCE_DIR/SeriesA/Vol 02.pdf" \
    "$SOURCE_DIR/SeriesA/Vol 03.epub.part" \
    "$SOURCE_DIR/SeriesA/.__tmp_Vol 04.epub" \
    "$SOURCE_DIR/SeriesA/Chapter 1/01.jpg" \
    "$SOURCE_DIR/SeriesB/OnlyPdf.PDF" \
    "$SOURCE_DIR/SeriesC/Solo [Cap. 1-8].epub" \
    "$SOURCE_DIR/SeriesC/Journey's End.pdf" \
    "$SOURCE_DIR/.covers/series.jpg" \
    "$SOURCE_DIR/.covers/hidden.epub"

ln -s "$SOURCE_DIR" "$SYMLINK_DIR"

assert_output() {
    local label="$1"
    local expected="$2"
    local actual="$3"

    if [[ "$actual" != "$expected" ]]; then
        printf 'FAIL: %s\n--- Atteso ---\n%s\n--- Ottenuto ---\n%s\n' "$label" "$expected" "$actual" >&2
        exit 1
    fi
    printf 'PASS: %s\n' "$label"
}

EXPECTED_FOLDER="$(cat <<'EOF'
SeriesA/Vol 01.epub
SeriesB/OnlyPdf.PDF
SeriesC/Solo [Cap. 1-8].epub
EOF
)"

EXPECTED_STEM="$(cat <<'EOF'
SeriesA/Vol 01.epub
SeriesA/Vol 02.pdf
SeriesB/OnlyPdf.PDF
SeriesC/Journey's End.pdf
SeriesC/Solo [Cap. 1-8].epub
EOF
)"

ACTUAL_FOLDER="$(
    SYNC_SOURCE_DIR="$SOURCE_DIR" \
    SYNC_PRECEDENCE="folder" \
    bash "$SYNC_SCRIPT" --list-only 2>/dev/null
)"
assert_output "precedenza folder su directory reale" "$EXPECTED_FOLDER" "$ACTUAL_FOLDER"

ACTUAL_FOLDER_LINK="$(
    SYNC_SOURCE_DIR="$SYMLINK_DIR" \
    SYNC_PRECEDENCE="folder" \
    bash "$SYNC_SCRIPT" --list-only 2>/dev/null
)"
assert_output "precedenza folder su symlink" "$EXPECTED_FOLDER" "$ACTUAL_FOLDER_LINK"

ACTUAL_STEM="$(
    SYNC_SOURCE_DIR="$SOURCE_DIR" \
    SYNC_PRECEDENCE="stem" \
    bash "$SYNC_SCRIPT" --list-only 2>/dev/null
)"
assert_output "precedenza stem su directory reale" "$EXPECTED_STEM" "$ACTUAL_STEM"

MISSING_OUT="$(
    SYNC_SOURCE_DIR="$TMP_ROOT/non-existent-mount" \
    bash "$SYNC_SCRIPT" --list-only 2>/dev/null
)"
assert_output "sorgente assente esce con 0 e output vuoto" "" "$MISSING_OUT"

printf 'Tutti i test sync-ebooks-smb superati.\n'
