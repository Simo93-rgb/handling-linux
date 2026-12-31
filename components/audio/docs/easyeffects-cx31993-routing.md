# EasyEffects: routing dual dongle CX31993 e preset autoloading

Quando sono collegati due dongle USB-C/jack basati su **CX31993** (uno per
**Edifier R1280T** e uno per l'amplificatore cuffie **Loxjie P20**), può
sembrare che Linux li confonda perché entrambi espongono la stringa prodotto
`CX31993 384Khz HIFI AUDIO` e `SerialNumber=0`.

In realtà **PipeWire/WirePlumber li distingue senza ambiguità** tramite
produttore e `VID:PID`:

| Uscita | Produttore | `VID:PID` | Nodo PipeWire (`pro-audio`) | Preset EasyEffects |
| --- | --- | --- | --- | --- |
| **Edifier R1280T** | `Synaptics, Inc.` | `06cb:1595` | `alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0` | `Edifier R1280T Warm Voice` |
| **Loxjie P20** | `TTGK Technology Co.,Ltd` | `3302:3365` | `alsa_output.usb-TTGK_Technology_Co._Ltd_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0` | `Moondrop Aria 2` |

## Causa del mancato passaggio di audio al Loxjie

In **EasyEffects 8.4.0** (Flatpak `com.github.wwmm.easyeffects`), il file
`$HOME/.var/app/com.github.wwmm.easyeffects/config/easyeffects/db/easyeffectsrc`
aveva `outputDevice` fissato manualmente su un singolo sink invece di seguire
il sink predefinito di sistema:

```ini
[StreamOutputs]
outputDevice=alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0
```

Con `autostartOnLogin=true`, all'avvio del PC EasyEffects instradava
`easyeffects_sink` sempre sugli **Edifier R1280T** anche quando il sink
predefinito di KDE/PipeWire era il **Loxjie P20**.

## Fix applicato

1. Impostato in `easyeffectsrc` (con EasyEffects chiuso) dentro
   `[StreamOutputs]`:
   - rimossa la riga `outputDevice=...`;
   - aggiunto `useDefaultOutputDevice=true`.
2. Mantenuti i file di autoloading per dispositivo in
   `$HOME/.var/app/com.github.wwmm.easyeffects/data/easyeffects/autoload/output/`:
   - [`alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0:.json`](../config/easyeffects/autoload/output/alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0:.json)
     → `Edifier R1280T Warm Voice`
   - [`alsa_output.usb-TTGK_Technology_Co._Ltd_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0:.json`](../config/easyeffects/autoload/output/alsa_output.usb-TTGK_Technology_Co._Ltd_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0:.json)
     → `Moondrop Aria 2`
3. Riavviato il servizio:
   ```bash
   systemd-run --user --collect --quiet flatpak run com.github.wwmm.easyeffects --service-mode --hide-window
   ```

> Non impostare mai `easyeffects_sink` come sink predefinito di sistema: il
> predefinito in KDE/PipeWire deve restare sempre il dispositivo fisico
> (`Loxjie P20` o `Edifier R1280T`).

## Installazione delle regole di autoloading

```bash
TARGET="$HOME/.var/app/com.github.wwmm.easyeffects/data/easyeffects/autoload/output"
mkdir -p "$TARGET"
cp components/audio/config/easyeffects/autoload/output/*.json "$TARGET/"
```

## Verifica

Cambiando sink predefinito con `pactl set-default-sink <nodo>`, EasyEffects
riaggancia automaticamente `ee_soe_output_level` al dongle attivo e carica il
preset corrispondente:

```bash
pactl set-default-sink alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0
pw-link -l | grep -E 'ee_soe_output_level:output|playback_AUX'

pactl set-default-sink alsa_output.usb-TTGK_Technology_Co._Ltd_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0
pw-link -l | grep -E 'ee_soe_output_level:output|playback_AUX'
```

## Volume basso su Edifier in profilo `pro-audio` (mixer ALSA bloccato)

In profilo **`pro-audio`**, PipeWire controlla il volume in software e **non
modifica il mixer hardware ALSA** (nei `Flag` del sink non compaiono
`HW_VOLUME_CTRL` né `HW_MUTE_CTRL`).

Se il dongle **Synaptics (`06cb:1595`, Edifier R1280T)** era stato usato in
precedenza con `analog-stereo` a volume ridotto, il registro hardware ALSA
`PCM Playback Volume` può restare bloccato sotto `0.00 dB` (verificato:
`101/148` = **`-23,50 dB`**) anche quando lo slider di KDE/PipeWire segna
`100%`. Questo spiega perché staccando e riattaccando il dongle si recupera
volume (il chip può reinizializzarsi a `148/148` = `0.00 dB`).

### Ripristino sicuro (senza picchi improvvisi)

Abbassa **prima** il volume software del sink e porta **poi** il mixer
hardware ALSA a `100%` (`0.00 dB`):

```bash
EDIFIER="alsa_output.usb-Synaptics_CX31993_384Khz_HIFI_AUDIO-00.pro-output-0"
CARD="$(awk '/Synaptics CX31993/{print prev_idx; exit} {if ($1 ~ /^[0-9]+$/) prev_idx=$1}' /proc/asound/cards)"

pactl set-sink-volume "$EDIFIER" 40%
amixer -c "$CARD" sset PCM 100%
amixer -c "$CARD" sget PCM
```

Verifica attesa: `Playback 148 [100%] [0.00dB] [on]`. *(Sul dongle **TTGK**
del Loxjie P20 il controllo hardware `Speaker Volume` deve analogamente
restare a `148/148 [100%] [0.00dB] [on]`.)*

### Margine anti-clipping nel preset EasyEffects

Nel preset `Edifier R1280T Warm Voice.json` sia `input-gain` sia
`output-gain` sono a `0.0 dB`, ma l'equalizzatore ha picchi positivi fino a
`+2.82 dB` (49 Hz) e `+2.60 dB` (2168 Hz). Se si usa il volume software vicino
al `100%`, è consigliabile impostare `input-gain` intorno a **`-3.0 dB`** in
EasyEffects invece di lasciare un taglio nascosto di `-23,50 dB` in ALSA.

## Nota sulle versioni piattaforma

Verificato su **Bazzite KDE** con EasyEffects `8.4.0` Flatpak. I percorsi
`$HOME/.var/app/com.github.wwmm.easyeffects/...` riguardano l'installazione
Flatpak; su CachyOS/Arch con pacchetto nativo i file risiedono nelle
corrispondenti directory XDG (`$HOME/.config/easyeffects/` e
`$HOME/.local/share/easyeffects/`).
