# Abnahme der CCcam-Quellen

Die 16 Dateien des nativen Live-Manifests unter `/home/chris/oscam-live-quellen.Nkvg32RH` bestanden die erneute SHA256-Prüfung.

| Quelle | Auswertung des nativen Erstlaufs |
|---|---|
| Streamboard | HTTP 301. Der anschließende Erfolg des GitHub-Fallbacks wurde zuvor fälschlich als direkter Streamboard-Erfolg gewertet. Die bisherige Git-Option verbot bereits die initiale Umleitung. Für Git-Abrufe gilt nun `http.followRedirects=initial`. |
| Speedy-Fallback | Der Abruf über den GitHub-Mirror war erfolgreich. Der mitgelieferte Standardpatch wurde nachträglich mit `check --patch` gegen den gesicherten Checkout geprüft. |
| oscam-mirror | Der öffentliche EMU-Patch `de001d84a707957d76a5cd4eff432ef3392302a4` ergab auf OSCam `ce8f25bbe374bdec027a716546fdb95b9bfc8ec3` EMU 802 auf r12049. Der zuvor als PASS gewertete Abruf enthielt noch keine CCcam-Patchprüfung. |
| Speedy EMU 802 und 803 | Die beiden echten Branches wurden bezogen und die vollständige CCcam-Integration mit der korrigierten Fassung erneut erkannt. |

Der neue EMU-Erweiterungspatch akzeptiert die geprüfte Basis `0d276831c10598bc01b60de8b85d272504105821` und erzeugt `0f10b4e012ea33de40f6ac00b6e6646ed4c66d6c`. Er enthält Änderungen an 18 Dateien und keine vollständigen EMU-Quellen. SoftCam.Key behält Menü-ID 30, CCcam.cfg erhält ID 31. Vorhandenes EMU-Reader-Verhalten und die Reader-Speicherung der Basis bleiben erhalten. Standard, AIO und SSL wurden erfolgreich mit GNU Make gebaut. Git Apply und GNU patch mit Fuzz 0 ergaben denselben Ziel-Tree. Reverse und Updater-Rollback stellten die Basis bytegenau wieder her.

Der korrigierte native WSL-Live-Nachtest ist abgeschlossen. Alle fünf Prüfungen meldeten PASS mit Exitcode 0. Die 16 Dateien des nativen Manifests wurden bytegleich nach `Live-Nachweise/` übernommen und dort erneut per SHA256 verifiziert. Die beiden Patches und beide Skripte wurden bytegleich mit den für den nativen Lauf entpackten Dateien verglichen.

Streamboard und Speedy-Fallback ergaben denselben r12073-Commit `a58b3800edc342b9982127b678c325cbde5b0d2f` und Git-Tree `9d8bf10adac16ec5abec95ffa7f8d03eef31b4f1`. Der Standardpatch bestand die Kompatibilitätsprüfung gegen beide Checkouts. Der aus dem öffentlichen EMU-Patch gebildete r12049-802-Tree stimmt mit der verifizierten Basis des neuen CCcam-Patches überein. Beide Speedy-Branches meldeten die vollständige CCcam-Integration.

Der frühere DNS-bedingte Sandbox-Nachlauf ist separat in `SANDBOX-NACHLAUF.log` dokumentiert.
