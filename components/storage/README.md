# Storage, cache e sync

Configurazione della cache Hugging Face su storage dedicato e sincronizzazione
`rclone` verso share SMB di soli file `.epub` e `.pdf` (con precedenza agli
`.epub`).

## Cache Hugging Face (CachyOS e Bazzite)

- Guida: [`docs/huggingface-cache-storage.md`](docs/huggingface-cache-storage.md)
- Environment: [`config/environment.d/10-huggingface.conf`](config/environment.d/10-huggingface.conf)
- CachyOS/Fish: [`scripts/cachyos/`](scripts/cachyos/)
- Bazzite/Bash: [`scripts/bazzite/`](scripts/bazzite/)
- Test: [`tests/`](tests/)

## Sync rclone SMB di EPUB e PDF (solo Bazzite/Bash)

> Questi artefatti sono **solo per Bazzite (Fedora Atomic) / Bash 5+** e usano
> unità `systemd --user` senza varianti Arch/Fish.

- Guida: [`docs/rclone-ebook-smb-sync.md`](docs/rclone-ebook-smb-sync.md)
- Script: [`scripts/bazzite/sync-ebooks-smb.sh`](scripts/bazzite/sync-ebooks-smb.sh)
- Configurazione esempio: [`config/ebook-smb-sync.env.example`](config/ebook-smb-sync.env.example)
- Service user systemd: [`systemd/bazzite/ebook-smb-sync.service`](systemd/bazzite/ebook-smb-sync.service)
- Timer user systemd: [`systemd/bazzite/ebook-smb-sync.timer`](systemd/bazzite/ebook-smb-sync.timer)
- Test locale: [`tests/test_sync_ebooks_smb.sh`](tests/test_sync_ebooks_smb.sh)
