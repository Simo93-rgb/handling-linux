# Audio

Configurazioni audio user-space per la workstation (PipeWire/WirePlumber ed
EasyEffects).

- Profili EasyEffects: [`config/easyeffects/`](config/easyeffects/) — file JSON
  da importare nell'applicazione EasyEffects.
- Autoloading output EasyEffects (CX31993):
  [`config/easyeffects/autoload/output/`](config/easyeffects/autoload/output/)
  — mappa `Edifier R1280T` → `Edifier R1280T Warm Voice` e `Loxjie P20` →
  `Moondrop Aria 2`.
- Guida routing dual dongle CX31993 e EasyEffects:
  [`docs/easyeffects-cx31993-routing.md`](docs/easyeffects-cx31993-routing.md)
  — verificata su Bazzite KDE (EasyEffects `8.4.0` Flatpak).
- Regola WirePlumber Fifine AM8 (`USB3142:a010`):
  [`config/wireplumber/51-fifine-am8-volume.conf`](config/wireplumber/51-fifine-am8-volume.conf)
- Guida e diagnosi volume Fifine AM8:
  [`docs/fifine-am8-volume.md`](docs/fifine-am8-volume.md) — verificata su
  Bazzite KDE (WirePlumber `0.5.18`), applicabile in user-space anche su
  CachyOS con PipeWire/WirePlumber `0.5+`.
