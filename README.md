# ⚡ OSCam CCcam Patches

![OSCam CCcam Patches](cccamd-patch.png)

**CCcam Integration • Smart Patch Updates • Source Verification**

![OSCam](https://img.shields.io/badge/OSCam-Supported-00c853)
![EMU](https://img.shields.io/badge/EMU-802%20%7C%20803-00bfff)
![SHA256](https://img.shields.io/badge/SHA256-Verified-brightgreen)
![Platform](https://img.shields.io/badge/Platform-Linux%20%7C%20WSL-orange)

[🇩🇪 Deutsch](#-deutsch) | [🇬🇧 English](#-english)

---

## 🇩🇪 Deutsch

### 🚀 Über dieses Projekt

Diese Patch-Sammlung bietet CCcam-Erweiterungen für OSCam und OSCam-EMU sowie Werkzeuge zur automatisierten Patch-Aktualisierung und Quellenprüfung.

### 🔥 Funktionen

- CCcam.cfg-Import und WebIF-Integration
- Erweiterte ECM-Protokollierung
- ECM-/CW-Aufzeichnung und ECMBIN-Unterstützung
- Automatische Patch-Aktualisierung
- Prüfung von Quellrevisionen und Kompatibilität
- SHA256-Integritätsprüfung
- Schutz vor doppelter Patch-Anwendung

### 📦 Enthaltene Dateien

| Datei | Beschreibung |
|---|---|
| `oscam-cccam.patch` | Standard OSCam |
| `oscam-cccam-emu-r12049-802.patch` | OSCam-EMU r12049-802 |
| `oscam-cccamd-emu803-patch-updater.sh` | Automatischer Patch-Updater |
| `live-quellen-abnahme.sh` | Live-Quellenprüfung |
| `SHA256SUMS` | Integritätsprüfung |

### 🛡️ Kompatibilität

| Quelle | Status |
|---|---|
| Standard OSCam r12073 | Getestet |
| OSCam-EMU r12049-802 | Getestet |
| speedy005 OSCam-EMU 802 | Bereits integriert |
| speedy005 OSCam-EMU 803 | Bereits integriert |

Bereits integrierte CCcam-Erweiterungen benötigen keinen zusätzlichen Patch.

Vor jeder Anwendung die Quellrevision und Patch-Kompatibilität prüfen.

---

## 🇬🇧 English

### 🚀 About This Project

A collection of CCcam integration patches for OSCam and OSCam-EMU, including automated patch updates and source verification tools.

### 🔥 Features

- CCcam.cfg import and WebIF integration
- Extended ECM logging
- ECM/CW recording and ECMBIN support
- Automated patch updates
- Source revision and compatibility checks
- SHA256 integrity verification
- Protection against duplicate patch application

### 📦 Included Files

| File | Description |
|---|---|
| `oscam-cccam.patch` | Standard OSCam |
| `oscam-cccam-emu-r12049-802.patch` | OSCam-EMU r12049-802 |
| `oscam-cccamd-emu803-patch-updater.sh` | Automated patch updater |
| `live-quellen-abnahme.sh` | Live source verification |
| `SHA256SUMS` | Integrity verification |

### 🛡️ Compatibility

| Source | Status |
|---|---|
| Standard OSCam r12073 | Tested |
| OSCam-EMU r12049-802 | Tested |
| speedy005 OSCam-EMU 802 | Already integrated |
| speedy005 OSCam-EMU 803 | Already integrated |

No additional patch is required when the CCcam extensions are already integrated.

Always verify the source revision and patch compatibility before applying a patch.

---

## 💻 Integrity Check

```bash
sha256sum -c SHA256SUMS
```

## ❤️ Credits & Respect

Special thanks to all original OSCam, OSCam-EMU and CCcam patch developers.

All original authorship, copyright and license notices must be respected and preserved.

This repository focuses on patch maintenance, compatibility and verification.

---

**⚡ Maintained by speedy005**

⭐ If you find this project useful, feel free to leave a star!
