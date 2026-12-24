# MCHOSE (mouse e MagDock)

Integrazione lato host per `mchose-linux` su **Bazzite / Fedora Atomic**:
regole `udev` per l'accesso `hidraw` senza `root`, symlink user-space in
`$HOME/.local/bin`, desktop entry con icona scalabile e timer `systemd --user`
per sincronizzare il LED del MagDock con la batteria del mouse.

> **Nota piattaforma:** questa configurazione è definita e verificata solo per
> **Bazzite / Fedora Atomic**. Non è prevista variante CachyOS/Arch.

## Artefatti

- Regola udev: [`config/70-mchose.rules`](config/70-mchose.rules)
- Unità systemd user (Bazzite):
  - [`systemd/bazzite/mchose-battery-led.service`](systemd/bazzite/mchose-battery-led.service)
  - [`systemd/bazzite/mchose-battery-led.timer`](systemd/bazzite/mchose-battery-led.timer)

## Prerequisiti

Compilare `mchose` e `mchose-gui` all'interno di un container Distrobox (es.
`ubuntu-box`) per non installare toolchain Rust sull'host Bazzite:

```bash
distrobox enter ubuntu-box -- cargo build --release --features gui \
  --manifest-path "$MCHOSE_REPO/Cargo.toml"
```

Dove `$MCHOSE_REPO` è la directory locale del clone di `mchose-linux`.

## Installazione su Bazzite

### 1. Binari, launcher e icona in user-space

```bash
mkdir -p "$HOME/.local/bin" \
  "$HOME/.local/share/applications" \
  "$HOME/.local/share/icons/hicolor/scalable/apps"

ln -sf "$MCHOSE_REPO/target/release/mchose" "$HOME/.local/bin/mchose"
ln -sf "$MCHOSE_REPO/target/release/mchose-gui" "$HOME/.local/bin/mchose-gui"
cp "$MCHOSE_REPO/mchose.desktop" "$HOME/.local/share/applications/mchose.desktop"
cp "$MCHOSE_REPO/assets/brand/icon.svg" "$HOME/.local/share/icons/hicolor/scalable/apps/mchose.svg"

update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
gtk-update-icon-cache -f "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
```

### 2. Regole udev

Copiare [`config/70-mchose.rules`](config/70-mchose.rules) in
`/etc/udev/rules.d/70-mchose.rules` se non è già presente (copre entrambi i
vendor ID `5253` e `3837`, incluso collegamento cablato USB-C):

```bash
sudo cp config/70-mchose.rules /etc/udev/rules.d/70-mchose.rules
sudo udevadm control --reload
sudo udevadm trigger
```

### 3. Timer systemd user per LED batteria MagDock

Il timer esegue `mchose light battery` come servizio `oneshot` ogni 2 minuti,
senza mantenere un demone residente. Il comando evita scritture USB se colore e
modalità del LED non sono cambiati.

```bash
mkdir -p "$HOME/.config/systemd/user"
cp systemd/bazzite/mchose-battery-led.service "$HOME/.config/systemd/user/"
cp systemd/bazzite/mchose-battery-led.timer "$HOME/.config/systemd/user/"

systemctl --user daemon-reload
systemctl --user enable --now mchose-battery-led.timer
```

## Verifica

```bash
mchose info
mchose light
systemctl --user list-timers mchose-battery-led.timer --no-pager
journalctl --user -u mchose-battery-led.service -n 10 --no-pager
```
