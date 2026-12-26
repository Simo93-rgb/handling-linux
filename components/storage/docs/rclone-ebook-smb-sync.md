# Sync rclone SMB di EPUB e PDF (Bazzite)

Soluzione user-space in Bash per **Bazzite (Fedora Atomic)** che copia la
struttura ad albero di una libreria manga/ebook locale verso uno share SMB
configurato in `rclone`, trasferendo solo file `.epub` e `.pdf` con precedenza
automatica agli `.epub`.

> **Solo Bazzite/Bash**: questi artefatti usano Bash 5+, `flock` e unità
> `systemd --user`. Non assumono `pacman` né varianti CachyOS/Fish.

## Perché un timer `systemd` invece di inotify / `systemd.path`

- `systemd.path` non è ricorsivo: non rileva nuovi file creati nelle
  sottocartelle delle singole serie.
- Un watcher inotify ricorsivo dovrebbe monitorare migliaia di immagini grezze
  dei capitoli e potrebbe generare tempeste di eventi durante i download.
- Per download occasionali, un timer leggero (`OnBootSec=5min`,
  `OnUnitActiveSec=6h`, `RandomizedDelaySec=5min`, `Persistent=true`) affiancato
  dal comando manuale `sync-ebooks-smb` evita carico inutile e garantisce il
  recupero automatico se la macchina o il disco erano spenti.

## Caratteristiche dello script

Lo script [`../scripts/bazzite/sync-ebooks-smb.sh`](../scripts/bazzite/sync-ebooks-smb.sh):

- risolve `SYNC_SOURCE_DIR` con `realpath -e`, quindi funziona sia con il
  percorso del mount sia con un symlink (es. una cartella `Downloads` collegata
  a un disco esterno);
- esclude directory/file nascosti (`.*`), download parziali (`*.part`) e file
  temporanei (`.__tmp_*`), abbinando `.epub` e `.pdf` in modo case-insensitive;
- applica la precedenza EPUB su PDF configurabile tramite `SYNC_PRECEDENCE`:
  - `folder` (default): se una cartella contiene almeno un `.epub`, esclude
    tutti i `.pdf` di quella cartella;
  - `stem`: esclude un `.pdf` solo se nella stessa cartella esiste un `.epub`
    con lo stesso nome base (case-insensitive);
- passa la lista ordinata a `rclone` tramite `--files-from-raw`, così spazi,
  apostrofi, parentesi tonde e parentesi quadre (`[Cap. 1-8]`) non vengono mai
  interpretati come pattern glob;
- usa `--modify-window 2s` e `--create-empty-src-dirs=false` (compatibilità
  timestamp SMB e niente cartelle vuote di soli capitoli immagine);
- controlla la raggiungibilità della radice del remote prima del trasferimento
  (`rclone lsd <remote>: --contimeout 5s --timeout 10s --retries 1`), così il
  primo avvio riesce anche se la sottocartella di destinazione non esiste ancora;
- esce con stato `0` se il disco sorgente non è montato, se lo share SMB non è
  raggiungibile o se un'altra istanza detiene il lock `flock`.

## File del componente

- Script: [`../scripts/bazzite/sync-ebooks-smb.sh`](../scripts/bazzite/sync-ebooks-smb.sh)
- Configurazione esempio: [`../config/ebook-smb-sync.env.example`](../config/ebook-smb-sync.env.example)
- Service user systemd: [`../systemd/bazzite/ebook-smb-sync.service`](../systemd/bazzite/ebook-smb-sync.service)
- Timer user systemd: [`../systemd/bazzite/ebook-smb-sync.timer`](../systemd/bazzite/ebook-smb-sync.timer)
- Test locale: [`../tests/test_sync_ebooks_smb.sh`](../tests/test_sync_ebooks_smb.sh)

## 1. Configurazione credenziali SMB in `rclone`

Non salvare password in file `.env` o in Git. Crea una volta sola il remote
SMB con `rclone`:

```bash
rclone config create <nome-remote> smb \
  host=<host-smb.local> \
  user=<utente-smb> \
  pass="$(rclone obscure '<password-smb>')"
```

In alternativa, per non lasciare la password nella cronologia della shell,
avvia il wizard interattivo:

```bash
rclone config
```

Scegli `n` (new remote), nome `<nome-remote>`, tipo `smb`, poi inserisci
`host`, `user` e la password quando richiesta.

Per aggiornare solo utente e password su un remote esistente (funziona anche se
`<nome-remote>` contiene spazi, purché racchiuso tra virgolette sia nei comandi
`rclone` sia in `ebook-smb-sync.env`):

```bash
rclone config update "<nome-remote>" user="<utente-smb>" --ask-password
```

Non modificare a mano il campo `pass` in `rclone.conf` con una password in
chiaro: `rclone` richiede la stringa offuscata da `rclone obscure`.

## 2. Installazione user-space su Bazzite

```bash
mkdir -p "$HOME/.local/bin" "$HOME/.config/rclone-sync" "$HOME/.config/systemd/user"

install -m 0755 components/storage/scripts/bazzite/sync-ebooks-smb.sh \
  "$HOME/.local/bin/sync-ebooks-smb"

install -m 0600 components/storage/config/ebook-smb-sync.env.example \
  "$HOME/.config/rclone-sync/ebook-smb-sync.env"

install -m 0644 components/storage/systemd/bazzite/ebook-smb-sync.service \
  components/storage/systemd/bazzite/ebook-smb-sync.timer \
  "$HOME/.config/systemd/user/"
```

Modifica poi `$HOME/.config/rclone-sync/ebook-smb-sync.env` con il percorso
sorgente reale e il nome del remote configurato in `rclone`.

## 3. Abilitazione del timer e verifiche

```bash
systemctl --user daemon-reload
systemctl --user enable --now ebook-smb-sync.timer
systemctl --user list-timers ebook-smb-sync.timer
```

Verifica prima la selezione senza toccare la rete:

```bash
"$HOME/.local/bin/sync-ebooks-smb" --list-only
```

Poi prova una simulazione verso il server SMB e, se l'output è corretto, avvia
il primo trasferimento reale:

```bash
"$HOME/.local/bin/sync-ebooks-smb" --dry-run
"$HOME/.local/bin/sync-ebooks-smb"
```

Per controllare i log del timer:

```bash
journalctl --user -u ebook-smb-sync.service -n 50 --no-pager
```

## Note su `SYNC_MODE`

- `copy` (default): copia i nuovi file selezionati e aggiorna quelli modificati
  senza mai cancellare nulla sul server SMB.
- `sync`: usa `rclone sync --delete-excluded` per rimuovere dallo share anche
  eventuali `.pdf` superati da un `.epub` o file eliminati localmente. Da usare
  solo dopo una verifica con `--dry-run`.

## Troubleshooting Windows 10/11 (Account Microsoft + Windows Hello / Dolphin)

Quando il server Windows usa un **Account Microsoft** con accesso tramite
**Windows Hello (PIN/biometria)**, la cache dell'hash NTLM locale può risultare
assente o non aggiornata. Di conseguenza `rclone` fallisce subito con:

```text
couldn't connect SMB: response error: The attempted logon is invalid.
```

e KDE Dolphin mostra richieste credenziali intermittenti anche se la password è
salvata.

### Fix definitivo: utente locale Windows dedicato a SMB

Crea su Windows un utente locale indipendente dall'Account Microsoft e senza
scadenza password, da **PowerShell come Amministratore**:

```powershell
net user <utente-smb> "<password-sicura>" /add /passwordchg:no
Set-LocalUser -Name "<utente-smb>" -PasswordNeverExpires $true
```

Assegna poi a `<utente-smb>` i permessi di **Lettura/Modifica** sulla cartella
condivisa (sia in *Proprietà → Condivisione → Autorizzazioni* sia in
*Sicurezza*), infine aggiorna il remote:

```bash
rclone config update "<nome-remote>" user="<utente-smb>" --ask-password
rclone lsd "<nome-remote>:"
```

### Aggiornare le credenziali in KDE Dolphin / KWallet

1. Apri **KWalletManager** (`kdewallet`) ed elimina la vecchia voce SMB per
   `<host-smb.local>` (sotto *Passwords* o *Maps* / `kio-smb`).
2. Aggiorna eventuali scorciatoie nella barra laterale di Dolphin a
   `smb://<utente-smb>@<host-smb.local>/<share>`.
3. Se una sessione vecchia resta in cache, chiudi Dolphin, esegui
   `pkill -f kio_smb` da terminale e riconnettiti (`Ctrl+L`) salvando la nuova
   password.

## Backup cifrato locale della password SMB (opzionale, fuori da Git)

Per conservare una copia privata della password SMB **solo in locale** (oppure
in un password manager come KeePassXC/KWallet), puoi cifrarla con OpenSSL:

```bash
# Cifratura
printf '%s' '<password-smb>' | openssl enc -aes-256-cbc -a -salt -pbkdf2

# Decifratura
printf '%s\n' '<stringa-cifrata>' | openssl enc -d -aes-256-cbc -a -salt -pbkdf2
```

> **Sicurezza**: non committare mai la stringa cifrata né alcun indizio sulla
> passphrase in un repository Git (pubblico o privato). Conserva eventuali
> backup solo in file locali con permessi `chmod 600` fuori dai repo e usa una
> passphrase distinta da quella delle chiavi SSH.
