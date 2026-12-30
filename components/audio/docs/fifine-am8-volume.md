# Fifine AM8: uscita audio a zero sotto il 54% (WirePlumber 0.5)

Su Linux con PipeWire e WirePlumber `0.5+` (verificato su **Bazzite KDE**,
PipeWire `1.6.12`, WirePlumber `0.5.18`), l'uscita cuffie del microfono USB
**Fifine AM8** (`MV-SILICON`, `USB3142:a010`) può andare completamente a zero
anche con il volume di sistema al `50%` e con la manopola fisica sul microfono
al massimo.

## Causa

Il firmware USB del dispositivo dichiara ad ALSA un intervallo in decibel
anomalo sul controllo `Speaker Playback Volume`:

```text
numid=7,iface=MIXER,name='Speaker Playback Volume'
  ; type=INTEGER,access=rw---R--,values=2,min=0,max=32,step=0
  : values=10,10
  | dBminmax-min=0.00dB,max=16.00dB
```

Anziché esporre una curva di attenuazione negativa fino a `0.00 dB`, il chip
espone `0.00 dB .. +16.00 dB`. Di conseguenza PipeWire calcola:

- `Volume base`: `54%` (`-16,00 dB` rispetto al massimo hardware = registro
  `0` / `0.00 dB`, cioè silenzio);
- sotto il `54%` (ad esempio al `50%`) il registro hardware viene portato a
  `0,0`, azzerando lo stream prima dello stadio analogico controllato dalla
  manopola fisica.

## Soluzione (user-space)

La regola WirePlumber [`51-fifine-am8-volume.conf`](../config/wireplumber/51-fifine-am8-volume.conf)
forza il mixer software (`api.alsa.soft-mixer`) e ignora la scala dB errata
(`api.alsa.ignore-dB`) solo sulla scheda USB del Fifine AM8:

```json
monitor.alsa.rules = [
  {
    matches = [
      {
        device.name = "alsa_card.usb-MV-SILICON_fifine_Microphone_20190808-00"
      }
    ]
    actions = {
      update-props = {
        "api.alsa.soft-mixer" = true
        "api.alsa.ignore-dB"  = true
      }
    }
  }
]
```

> Nota: se la tua unità espone un seriale o `device.name` diverso, verifica il
> valore effettivo con `wpctl status` e `wpctl inspect <id-dispositivo>`.

## Installazione

Copia il file nella directory user-space di WirePlumber e riavvia il servizio:

```bash
mkdir -p "$HOME/.config/wireplumber/wireplumber.conf.d"
cp components/audio/config/wireplumber/51-fifine-am8-volume.conf \
  "$HOME/.config/wireplumber/wireplumber.conf.d/"
systemctl --user restart wireplumber
```

Su sistemi con PipeWire/WirePlumber `0.5+` la procedura è valida sia su
**Bazzite** sia su **CachyOS** (è interamente user-space e non richiede
`rpm-ostree` né modifiche a `/etc`).

## Verifica

Dopo il riavvio di WirePlumber (attendi qualche secondo per l'enumerazione
ALSA), controlla il sink con `pactl list sinks` e `amixer`:

- `Volume base` deve risultare `65536 / 100% / 0,00 dB`;
- tra i `Flag` del sink non devono più comparire `HW_VOLUME_CTRL` né
  `HW_MUTE_CTRL`;
- il controllo hardware ALSA `Speaker` resta a `32 [100%] [16.00dB] [on]` anche
  abbassando il volume di sistema al `50%`:

```bash
SINK="alsa_output.usb-MV-SILICON_fifine_Microphone_20190808-00.analog-stereo"
pactl set-sink-volume "$SINK" 50%
pactl get-sink-volume "$SINK"
amixer -c <card> sget Speaker
```

Prima del fix: al `65%` ALSA era già sceso a `10 [31%] [5.00dB]`, mentre al
`50%` andava a `0` (muto). Dopo il fix: al `50%` PipeWire applica `-18,06 dB`
in software e il mixer hardware rimane fisso a `32 [100%]`.

## Rollback

```bash
rm -f "$HOME/.config/wireplumber/wireplumber.conf.d/51-fifine-am8-volume.conf"
systemctl --user restart wireplumber
```
