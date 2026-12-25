# MinerU CLI su Bazzite

Guida operativa per installare ed eseguire la CLI **MinerU** (e il relativo `mineru-kit`) in user-space su **Bazzite / Fedora Atomic** (es. immagine `bazzite-dx-nvidia`), gestendo correttamente le dipendenze Python e la VRAM su GPU NVIDIA.

Torna al [README del componente](../README.md) · Vedi [profilo Bazzite](../../platforms/bazzite.md).

---

## 1. Introduzione

MinerU è uno strumento avanzato per il parsing di PDF e documenti complessi. Su Bazzite, l'obiettivo è esporre i comandi `mineru` e `mineru-kit` globalmente da qualsiasi directory, mantenendo un'installazione "editable" in user-space tramite `uv`. Questo approccio evita modifiche al filesystem immutabile `/usr` e garantisce isolamento delle dipendenze.

---

## 2. Perché non usare il Python di sistema

Su Bazzite (Fedora Atomic), il Python di sistema è gestito dal sistema operativo e potrebbe avere versioni non compatibili (es. `3.15` quando MinerU 4.5.x richiede `>=3.11,<3.15`). 

**Regola d'oro:** Non installare mai pacchetti Python globalmente. Usa sempre `uv` per gestire un ambiente virtuale dedicato in `$HOME`, garantendo che la versione di Python sia esattamente quella richiesta (consigliata `3.12`).

---

## 3. Creazione o ripristino del `.venv` (Editable con extra `full`)

Se il repository viene spostato o la versione di Python cambia, la `.venv` può corrompersi (shebang obsoleti o binari mancanti). In questi casi, elimina la cartella `.venv` e rigenerala.

Esegui i seguenti comandi dalla root del repository MinerU:

```bash
# Imposta la variabile del repository (opzionale se già nella directory)
export MINERU_REPO="${MINERU_REPO:-$HOME/GitHub/MinerU}"

# Rimuovi l'ambiente precedente se presente
rm -rf .venv

# Installa la versione corretta di Python tramite uv
uv python install 3.12

# Crea il nuovo ambiente virtuale
uv venv .venv --python 3.12

# Installa MinerU in modalità editable con le dipendenze complete
uv pip install --python .venv/bin/python -e ".[full]"
```

*Nota: L'extra `full` include PyTorch (`torch>=2.7.0`) e `vllm>=0.35.0,<0.36.0` per Linux con GPU NVIDIA (richiede >= 8 GB VRAM). A partire da MinerU **4.5.0**, la WebUI è stata separata nell'extra opzionale `webui` (`mineru-webui==4.5.3`): per installarla insieme al motore completo usa `-e ".[all]"` (equivalente a `.[full,webui]`). In alternativa, l'installazione base `.` utilizza solo ONNX + llama.cpp.*

---

## 4. Esposizione globale in `$HOME/.local/bin`

Per utilizzare i comandi ovunque senza attivare manualmente l'ambiente virtuale, crea dei wrapper Bash in `$HOME/.local/bin/` (senza toccare `/usr`).

> **Nota su Bazzite + `mineru[full]` (`vLLM` / `flashinfer`):** Bazzite non espone `/usr/local/cuda`, `nvcc`, `ninja` né `g++` (`cc1plus`) di sistema. Per evitare qualsiasi errore di compilazione JIT e layering `rpm-ostree`, i wrapper aggiungono `.venv/bin` e `cu13/bin` al `PATH`, impostano `CUDA_HOME` e disabilitano il sampler JIT di FlashInfer (`VLLM_USE_FLASHINFER_SAMPLER=0`, usando il fallback PyTorch CUDA nativo) solo per il processo MinerU.

```bash
for cmd in mineru mineru-kit mineru-webui; do
  cat > "$HOME/.local/bin/$cmd" <<EOF
#!/usr/bin/env bash
set -euo pipefail
VENV="\$HOME/GitHub/MinerU/.venv"
CU13="\$VENV/lib/python3.12/site-packages/nvidia/cu13"
export PATH="\$VENV/bin:\$PATH"
if [[ -d "\$CU13/bin" ]]; then
  export CUDA_HOME="\${CUDA_HOME:-\$CU13}"
  export PATH="\$CU13/bin:\$PATH"
fi
export VLLM_USE_FLASHINFER_SAMPLER="\${VLLM_USE_FLASHINFER_SAMPLER:-0}"
exec "\$VENV/bin/$cmd" "\$@"
EOF
  chmod +x "$HOME/.local/bin/$cmd"
done
```

*Assicurati che `$HOME/.local/bin` sia presente nel tuo `$PATH` (standard su Bazzite).*

---

## 5. Coesistenza VRAM con Unsloth Studio

Su una workstation con **RTX 4090 (24 GB)**, `mineru[full]` (che utilizza vLLM/PyTorch) e **Unsloth Studio** competono per la memoria video.

Per evitare errori di *Out of Memory* (OOM) durante il parsing di documenti pesanti:
1. Scarica i modelli di Unsloth Studio con `unsloth-ctl free-gpu` o arresta Studio con `unsloth-ctl stop`.
2. In alternativa, se Studio deve restare attivo, utilizza il tier `flash` o il server gestito `basic` di MinerU per ridurre il footprint VRAM.

Riferimenti utili:
- Gestione Unsloth: [unsloth-bazzite.md](unsloth-bazzite.md)
- Cache Modelli: [../../storage/docs/huggingface-cache-storage.md](../../storage/docs/huggingface-cache-storage.md)

---

## 6. Comandi di utilizzo

Una volta creati i wrapper in `$HOME/.local/bin`, puoi lanciare `mineru` e `mineru-kit` da qualsiasi directory.

### Parsing diretto e batch (`mineru-kit`, senza server)

Ideale per convertire rapidamente un singolo file o un'intera cartella. Di default elabora **tutte** le pagine del PDF; `-o` / `--output` è obbligatorio:

```bash
# Converti un PDF in Markdown (tutte le pagine)
mineru-kit parse documento.pdf -o documento.md --tier standard

# Converti solo alcune pagine (es. 1-5 e 8, oppure ultime 3 con r3-r1)
mineru-kit parse documento.pdf -o estratto.md -p 1-5,8 --tier standard

# Parsing veloce / leggero o OCR forzato
mineru-kit parse documento.pdf -o bozza.md --tier flash
mineru-kit parse scansione.pdf -o scansione.md --ocr-mode ocr --tier standard

# Altri formati di output: middle_json oppure zip (Markdown + asset)
mineru-kit parse documento.pdf -o output.zip -f zip --tier standard

# Avvia l'interfaccia web locale (Gradio)
mineru-kit webui
```

### Download e verifica modelli locali (bundle 4.5)

MinerU **4.5.x** usa un nuovo bundle di modelli piccoli (`MinerU-4.5_models_torch` ~412 MB oppure `MinerU-4.5_models_onnx` ~433 MB, con PP-DocLayoutV4 e PP-FormulaNet Plus-M Lite), lasciando intatte eventuali cartelle `MinerU-4_models_torch` della serie 4.4. Il modello VLM `MinerU2.5-Pro-2605-1.2B` viene riutilizzato per `standard` e `advanced`.

```bash
# Mostra configurazione effettiva (backend, engine VLM, stato repo)
mineru-kit models show

# Scarica il set di modelli per il tier basic (~412 MB) o standard (usato anche da advanced)
mineru-kit models download --tier basic --source huggingface
mineru-kit models download --tier standard --source huggingface
mineru-kit models verify --tier standard
```

### Libreria locale e lettura progressiva (`mineru` + server Doclib)

Usa il servizio locale in background (utile per indicizzare, cercare e rileggere documenti lunghi). Di default `mineru parse` legge le **prime 10 pagine** del PDF:

```bash
# Gestione server locale
mineru server start
mineru server status --json
mineru server stop

# Parsing di un file (usa -p all per l'intero PDF, -o per salvare su file)
mineru parse documento.pdf --tier standard
mineru parse documento.pdf -p 1-10 --json
mineru parse documento.pdf -p all -o documento.md --tier standard

# Forzare il ri-parsing ignorando la cache
mineru parse documento.pdf --force --tier standard

# Cerca e rileggi nella libreria locale
mineru scan ./cartella-documenti
mineru search "termine cercato" --json
mineru find "nome-file"
```

*Tier disponibili: `flash` (velocissimo, parsing nativo con fallback PP-DocLayoutV4 sulle pagine a bassa confidenza), `basic` (leggero, OCR/layout/tabelle UNet+LynxTSR, ottimo compromesso per libri digitali con `--ocr-mode txt --disable-image-analysis`), `standard` (consigliato per documenti complessi), `advanced` (qualità massima, più lento, riusa i modelli `standard`). Per la privacy, il parsing resta locale salvo opzione esplicita `--remote`.*

> **Skill operativa globale**: per workflow avanzati (ispezione TOC/text layer su libri lunghi tramite `scripts/pdf_toc.py`, scelta tier/OCR, pulizia di immagini base64 inline e coordinamento VRAM con Unsloth Studio) vedi `$HOME/.gemini/config/skills/mineru/SKILL.md`.

---

## 7. Risoluzione problemi noti su Bazzite

| Sintomo / Errore | Causa | Soluzione (già inclusa nei wrapper) |
|---|---|---|
| `Unsupported model tier 'advanced'` in `models download` | Non esiste un set di modelli separato per `advanced` | Scaricare `--tier standard`: `advanced` riusa gli stessi modelli con più compute in inferenza |
| `MinerU-4.5_models_torch: missing key paths` | Upgrade da 4.4 → 4.5.x: il nuovo bundle small models non è ancora stato scaricato | Eseguire `mineru-kit models download --tier basic --source huggingface` (o `--tier standard`) |
| `Install the WebUI with 'pip install "mineru[webui]==4.5.3"'` | In MinerU 4.5 la WebUI è un extra opzionale separato da `full` | Installare con `uv pip install --python .venv/bin/python -e ".[all]"` |
| `Could not find nvcc and default cuda_home='/usr/local/cuda' doesn't exist` | Bazzite non ha CUDA toolkit di sistema in `/usr/local/cuda` | Esportare `CUDA_HOME="$VENV/lib/python3.12/site-packages/nvidia/cu13"` e aggiungere `$CU13/bin` al `PATH` |
| `FileNotFoundError: [Errno 2] No such file or directory: 'ninja'` | `ninja` è nel `.venv/bin`, ma il venv non è attivato globalmente | Aggiungere `$VENV/bin` al `PATH` nel wrapper |
| `gcc: fatal error: cannot execute 'cc1plus'` | Manca `g++` sull'host Bazzite: `flashinfer` non può compilare in JIT il sampler C++/CUDA | Esportare `VLLM_USE_FLASHINFER_SAMPLER=0` per usare il fallback PyTorch CUDA integrato (senza `rpm-ostree`) |

---

## 8. Aggiornamento e verifica rapida

Dopo aver eseguito un `git pull` sul repository MinerU:

```bash
# Ferma eventuali server attivi
mineru server stop

# Aggiorna le dipendenze nell'ambiente virtuale (usa ".[all]" se vuoi anche la WebUI)
uv pip install --python .venv/bin/python -e ".[full]"

# Verifica che i bundle modelli siano allineati alla release (4.5.x richiede MinerU-4.5_models_*)
mineru-kit models verify --tier standard
```

**Verifica rapida (da una directory qualsiasi):**
```bash
cd "$HOME"
command -v mineru mineru-kit
mineru version --json
mineru --help
```

> Verificato su **MinerU `4.5.3`** (`docvortex 0.9.3`, `torch 2.14.0`, `transformers 5.25.1`, `vllm 0.35.0`, `nvidia-cuda-nvcc 13.0.88`).
