# CCcam-Erweiterungen und Updater für OSCam r12073

## Speedy005/Oscam-emu

Die geprüften öffentlichen Branches enthalten die CCcam-Erweiterungen bereits vollständig:

| Branch | Commit | Git-Tree |
|---|---|---|
| emu-802 | 22ccbf7d8b9f1a5c576d1940d0baeb74a4445bac | eb8af165f0e7fefd6791b863b32f5aa3b7a5be81 |
| emu-803 | 916db3e586fd3ead3f9995602aca60abbffffea9 | 902cf2a1a1cbf18a3de77f399bc304a03d01206b |

Beide Stände enthalten CCcam.cfg-Import und WebIF-Editor, alle sechs globalen ECM-Logging-Felder, ECM/CW-Aufzeichnung, den ECMBIN-Reader und sein WebIF-Icon. Die geprüften Makefile-Builds für Standard, AIO und SSL sind erfolgreich. TVCAS und der Conax-Aufruf sind in den beiden echten Quellständen vorhanden. Das Paket enthält den Standardpatch, Updater, das separate WebIF-Icon und den Preimage-Pack für den bekannten historischen Standardpatch. Für die genannten EMU-Branches wird kein zusätzlicher CCcam-Patch benötigt.

Die Prüfung eines EMU-Checkouts erfolgt direkt anhand seines Commits:

```bash
sha256sum -c SHA256SUMS
bash oscam-cccamd-emu803-patch-updater.sh check --git /pfad/zum/emu-repo --ref HEAD
```

Der Updater vergleicht die geprüften CCcam-Integrationsdateien anhand ihrer Git-Blobs und Dateimodi. Bei vollständiger Übereinstimmung meldet er die bereits integrierten Erweiterungen. Auch beim Anwenden oder Neuerstellen eines vorhandenen Patchs bleibt die Ausgabe dann unverändert. Fehlen einzelne Bestandteile, listet der Updater die fehlenden Merkmale auf und bricht ab. Ein Quellstand mit vorhandenen Merkmalen, dessen Integrationsdateien von den geprüften Ständen abweichen, wird separat gemeldet und bleibt unverändert.

## Reines OSCam r12073

Für den unveränderten Streamboard-Commit a58b3800edc342b9982127b678c325cbde5b0d2f ist oscam-cccam.patch enthalten. Seine SHA256 stimmt mit dem zuvor abgenommenen Standardpatch überein.

```bash
repo=/pfad/zum/standard-oscam-repo
ref=a58b3800edc342b9982127b678c325cbde5b0d2f
out="$PWD/oscam-cccam-test"
bash oscam-cccamd-emu803-patch-updater.sh check --git "$repo" --ref "$ref" --patch oscam-cccam.patch
bash oscam-cccamd-emu803-patch-updater.sh apply --git "$repo" --ref "$ref" --patch oscam-cccam.patch --output "$out" --build all
bash oscam-cccamd-emu803-patch-updater.sh rollback --output "$out"
```

Bei einer späteren Neuerstellung müssen verifizierter Ausgangs-Commit oder Ausgangs-Tree in der Zielhistorie vorhanden sein. Ein EMU-Patch für einen anderen kompatiblen Quellstand benötigt die exakte EMU-Version und den Ausgangs-Tree. Konflikte führen zu einem Abbruch ohne Ersetzen der vorhandenen Patchdatei.

## Quellen automatisch beziehen

| Auswahl | Quelle | Verhalten |
|---|---|---|
| `standard` | [Streamboard](https://git.streamboard.tv/common/oscam) | Standardbranch. Bei einem Verbindungsfehler wechselt der Abruf automatisch zum [GitHub-Mirror](https://github.com/speedy005/oscam). |
| `emu-patch` | [oscam-mirror/oscam-emu-patch](https://github.com/oscam-mirror/oscam-emu-patch) | Bezieht den Patch aus `master`, sucht die OSCam-Basis und prüft Git-Dateimodi sowie vollständige Vorabbilder vor dem Anwenden. |
| `emu-802` | [speedy005/Oscam-emu](https://github.com/speedy005/Oscam-emu/tree/emu-802) | Bezieht den vollständigen Branch `emu-802` und verifiziert die erkannte EMU-Version. |
| `emu-803` | [speedy005/Oscam-emu](https://github.com/speedy005/Oscam-emu/tree/emu-803) | Bezieht den vollständigen Branch `emu-803` und verifiziert die erkannte EMU-Version. |

Unter WSL und Linux, aus dem entpackten Paketordner:

```bash
updater="$PWD/oscam-cccamd-emu803-patch-updater.sh"
work=$(mktemp -d)
bash "$updater" source --source standard --output "$work/standard"
bash "$updater" source --source emu-patch --output "$work/emu-patch"
bash "$updater" source --source emu-802 --output "$work/emu-802"
bash "$updater" source --source emu-803 --output "$work/emu-803"
```

Der geprüfte Checkout liegt jeweils unter `source/`. `quellstand.tsv` enthält URL, Referenz, Branch-HEAD, Basis- und Ergebniscommit, OSCam-Revision, EMU-Version und Ergebnis-Tree. Für `emu-patch` sind zusätzlich Patch-Commit, Patch-Tree und SHA256 dokumentiert. `cccam-status.log` enthält die Diagnose. Der Abruf selbst bleibt bei einer Teilintegration lesend gegenüber der Quelle. `check`, `apply` und `regenerate` stoppen weiterhin, wenn die vorhandene CCcam-Integration unvollständig oder abweichend ist.

Mit `--revision r12073` kann eine historische Revision aus dem veröffentlichten Branch gewählt werden. `--commit` verlangt den vollständigen Hash eines erreichbaren Git-Commits. Beide zusammen fixieren die erwartete Basis. Beim EMU-Patch kann zusätzlich `--patch-commit` für dessen Repository gesetzt werden. Der Updater prüft, dass sich die beworbene Branch-Referenz während des Abrufs nicht ändert. Eine abweichende Revision oder ein falscher Commit löst keinen Mirror-Fallback aus. Ist Streamboard unerreichbar, gilt die jeweils angegebene Commit- oder Revisionsvorgabe auch für den Mirror. Für einen reproduzierbaren Fallback beide Werte angeben.

Bei `emu-patch` nutzt der Updater die Revisionsangabe aus dem `globals.h`-Kontext des veröffentlichten Patches, sofern vorhanden. Andernfalls gilt der aktuelle Standard-HEAD oder die explizite Vorgabe. Bei abweichenden Vorabbildern bricht der Abruf ohne fertige Ausgabe ab. Für die öffentliche oscam-mirror-Basis r12049-802 liegt `oscam-cccam-emu-r12049-802.patch` bei. Der Patch akzeptiert exakt den Git-Tree `0d276831c10598bc01b60de8b85d272504105821`. Die für diese Basis verifizierten EMU- und CCcam-WebIF-Menüpunkte bleiben getrennt. Andere EMU-Basen benötigen einen hierzu passenden und separat geprüften CCcam-Patch.

## Vollständiger Live-Nachtest unter WSL

```bash
sha256sum --strict -c SHA256SUMS
bash live-quellen-abnahme.sh
```

Der Streamboard-Test verwendet `--require-primary`. Ein Fallback wird nur im getrennten Fallback-Test als Erfolg gewertet. Beide Standard-Checkouts werden mit `check --patch` geprüft. Der oscam-mirror-Test verlangt r12049-802 und prüft den neuen Patch gegen den bezogenen Tree. Die beiden Speedy-Branches müssen ihre jeweilige EMU-Version und die bereits vollständige Integration melden. Das Skript bewahrt alle Einzelprotokolle und liefert Exitcode 1, wenn eine Prüfung fehlschlägt.

Die finale native Live-Abnahme ist bestanden. Rohlogs, Quellstände, Zusammenfassung und das ursprüngliche SHA256-Manifest liegen in `Live-Nachweise/`. Details stehen in `PRUEFPROTOKOLL.md`.
