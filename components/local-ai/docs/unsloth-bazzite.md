# Unsloth Studio e Local AI su Bazzite

Guida operativa per eseguire **Unsloth Studio** in user-space su **Bazzite / Fedora Atomic** (es. immagine `bazzite-dx-nvidia`), gestire la VRAM di una **RTX 4090 (24 GB)** tra inferenza locale e gaming, e collegare globalmente il backend agli agenti di sviluppo come **Google Antigravity**.

Torna al [README del componente](../README.md) · Vedi [profilo Bazzite](../../platforms/bazzite.md).

---

## 1. Installazione user-space (senza `rpm-ostree`)

Su Bazzite il filesystem `/usr` è immutabile: Unsloth Studio va installato interamente nella home utente:

- Ambiente virtuale gestito da `uv`: `$HOME/.unsloth/studio/unsloth_studio`
- Eseguibile CLI: `$HOME/.local/bin/unsloth`
- Nessun layering `rpm-ostree` necessario (sfrutta direttamente i driver NVIDIA dell'immagine `bazzite-dx-nvidia`).

---

## 2. Raccordo con la cache Hugging Face

Per evitare di saturare la partizione di sistema con pesi LLM, Vision, Image o Video (decine di GB), Unsloth Studio riutilizza automaticamente le variabili `HF_HOME` e `HF_HUB_CACHE` definite via `systemd --user` `environment.d`.

Consulta la guida dedicata del componente storage:
[`../../storage/docs/huggingface-cache-storage.md`](../../storage/docs/huggingface-cache-storage.md).

---

## 3. Gestione on-demand della VRAM (AI vs Gaming)

Su una workstation gaming/dev con RTX 4090 conviene avviare Unsloth Studio **solo quando serve** e svuotare la VRAM prima di lanciare un gioco.

È fornito lo script Bash portabile [`unsloth-ctl.sh`](../scripts/bazzite/unsloth-ctl.sh), installabile in `$HOME/.local/bin/unsloth-ctl`:

```bash
install -m 0755 components/local-ai/scripts/bazzite/unsloth-ctl.sh "$HOME/.local/bin/unsloth-ctl"
```

### Comandi principali

```bash
unsloth-ctl start       # Avvia Studio in background con UNSLOTH_STUDIO_ENABLE_MCP=1
unsloth-ctl status      # Verifica stato server, modello in VRAM e nvidia-smi
unsloth-ctl free-gpu    # Scarica LLM, image e video dalla VRAM senza chiudere Studio
unsloth-ctl stop        # Scarica i modelli e arresta pulitamente Studio
unsloth-ctl logs        # Ultime 60 righe di ~/.cache/unsloth-worker/studio.log
```

### Variabili supportate

| Variabile | Default | Scopo |
| --- | --- | --- |
| `UNSLOTH_STUDIO_PORT` | `8888` | Porta di ascolto HTTP di Unsloth Studio. |
| `UNSLOTH_STUDIO_URL` | `http://127.0.0.1:8888` | URL completo (utile per endpoint remoti o Strata standalone). |
| `UNSLOTH_API_KEY` | *(vuoto)* | Bearer token opzionale; se assente su loopback viene usato il JWT locale verificato. |
| `UNSLOTH_BIN` | `$HOME/.local/bin/unsloth` | Percorso dell'eseguibile `unsloth`. |
| `UNSLOTH_STUDIO_HOME` | `$HOME/.unsloth/studio` | Directory di installazione e PID file di Studio. |

---

## 4. Server MCP nativo e integrazione globale con Antigravity

Avviando Studio con `UNSLOTH_STUDIO_ENABLE_MCP=1` (come fa automaticamente `unsloth-ctl start`), vengono esposti sia:

- le API OpenAI-compatibili (`/v1/chat/completions`, `/v1/models`) per coding/Vision;
- l'endpoint MCP Streamable HTTP (`/mcp/`) per gestione slot GPU, generazione immagini e video.

Il server MCP file-aware e il plugin globale di Antigravity vivono in un repository separato (`$HOME/GitHub/MCP/`) e vengono caricati automaticamente in ogni progetto tramite `$HOME/.gemini/config/plugins.json`:

```json
{
  "entries": [
    {
      "path": "$HOME/GitHub/MCP/plugin"
    }
  ]
}
```

> Nota: nei file JSON sostituisci `$HOME` con il percorso assoluto della tua home utente.

Questo mantiene **0 MB di VRAM occupata** quando Studio è spento e consente di scalare da modelli locali veloci (es. Gemma 12B GGUF) fino a modelli di fascia superiore (es. **Qwen + Strata ~120B**) mantenendo lo stesso workflow di delega e peer review.

---

## 5. Verifica rapida

```bash
bash -n components/local-ai/scripts/bazzite/unsloth-ctl.sh
unsloth-ctl status
```
