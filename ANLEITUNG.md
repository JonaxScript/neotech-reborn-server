# Anleitung: NeoTech Reborn Server auf Unraid

- Repository: <https://github.com/JonaxScript/neotech-reborn-server>
- Docker-Image: `ghcr.io/jonaxscript/neotech-reborn-server:latest` (wird von
  der Unraid-Vorlage genutzt)
- Kopie auf Docker Hub: `jonaxio/neotech-reborn-server:latest`

## Schnellstart: in Unraid installieren, ohne Community Apps

Das geht sofort, auch solange die App noch nicht im Apps-Tab freigeschaltet ist.
Du legst das Template als eigene Vorlage auf den Unraid-USB-Stick. Es bleibt
auch nach einem Neustart erhalten.

1. In Unraid oben rechts das **Terminal** (`>_`) öffnen und einfügen:

   ```bash
   wget -O /boot/config/plugins/dockerMan/templates-user/my-NeoTech-Reborn.xml \
     https://raw.githubusercontent.com/JonaxScript/neotech-reborn-server/main/templates/neotech-reborn.xml
   ```

   **Nur bei der ersten Installation ausführen.** Sobald du den Container
   angelegt hast, speichert Unraid deine Einstellungen in genau dieser Datei.
   Ein erneuter Download würde sie auf die Standardwerte zurücksetzen (siehe
   „Logo der Vorlage aktualisieren“ weiter unten).

2. Tab **Docker** → unten **Container hinzufügen** → oben bei **Vorlage** unter
   den Benutzervorlagen **NeoTech-Reborn** auswählen.
3. Felder ausfüllen:

   | Feld | Was eintragen |
   |---|---|
   | Server Port | Port für die Spieler, Standard `25565`. Ist der belegt, z. B. `25566`. |
   | Server Data | Ordner für Welt, Mods und Configs, z. B. `/mnt/user/appdata/neotech-reborn`. Für einen neuen Server ein leerer Ordner. |
   | EULA | auf `true` stellen. Damit akzeptierst du die [Minecraft-EULA](https://aka.ms/MinecraftEULA). |
   | JVM Options (RAM) | `-Xms10G -Xmx10G` = 10 GB RAM für Java. Der Unraid-Server braucht noch etwas mehr frei. |
   | MOTD | Text in der Serverliste. Leer lassen = MOTD des Modpacks. |
   | Max Players | maximale Anzahl Spieler gleichzeitig |
   | OPs (Operators) | Minecraft-Namen mit Admin-Rechten, durch Komma getrennt: `Name1,Name2` |
   | CurseForge API Key | optional, für automatische Updates (siehe unten) |

   Oben rechts unter **Erweiterte Ansicht** gibt es noch Pack Version, Server
   Pack File ID, PUID/PGID (99/100) und UMASK. Die Standardwerte passen.
4. **Übernehmen** klicken. Unraid lädt das Image und startet den Container.

**Ohne Terminal** geht es auch: **Container hinzufügen** ohne Vorlage, Name
`NeoTech-Reborn`, Repository `ghcr.io/jonaxscript/neotech-reborn-server:latest`,
Extra Parameter `--stop-timeout=120`. Dann über „Weiteren Pfad, Port, Variable
hinzufügen“ einen Port (Container-Port `25565`), einen Pfad (Container-Pfad
`/data`) und die Variablen `EULA`, `JVM_OPTS`, `MOTD`, `MAX_PLAYERS`, `OPS`
und optional `CF_API_KEY` anlegen.

Wenn die App später im Apps-Tab erscheint, musst du nichts ändern. Der
Container läuft weiter, Image-Updates zeigt Unraid wie gewohnt an.

## Erster Start

- Container-Symbol → **Logs**. Beim ersten Start lädt der Container etwa 1,7 GB
  herunter und lädt danach rund 600 Mods. Das dauert einige Minuten.
- Fertig ist er bei der Zeile `Done (...)! For help, type "help"`.
- Verbinden im Spiel: `IP-deines-Unraid:25565` (bzw. dein Port).
- Für Spieler aus dem Internet am Router den Port (TCP) auf die Unraid-IP
  weiterleiten.

## Braucht der Container einen CurseForge API-Key?

Nein, nicht zwingend:

- **Ohne Key** lädt der Container das Server-Pack, dessen Datei-ID im Image
  hinterlegt ist (aktuell **NeoTech Reborn Server 1.6.6.0**). Der öffentliche
  Download-Link von CurseForge funktioniert ohne Key.
- **Mit Key** sucht der Container bei jedem Start selbst die neueste Version mit
  Server-Pack und aktualisiert automatisch. Die Liste der Versionen gibt es nur
  über die offizielle CurseForge-API, und die verlangt einen Key.

Der Key gehört **nicht** in die Dateien und nicht zu GitHub. Du trägst ihn nur
in Unraid im Feld „CurseForge API Key“ ein, das Feld ist maskiert. Einen
kostenlosen Key bekommst du unter <https://console.curseforge.com>.

Hinweis: Der Modpack-Autor lädt das Server-Pack oft erst ein paar Tage nach dem
Client-Pack hoch. Am 19.12.2026 war 1.6.7.0 die neueste Client-Version, das
neueste Server-Pack aber 1.6.6.0. Deine Spieler brauchen im CurseForge-Launcher
dieselbe Version wie der Server.

## Befehle an den Server senden

Container-Symbol → **Console**, dann zum Beispiel:

```bash
mc-cmd say Hallo zusammen
mc-cmd whitelist add Spielername
mc-cmd op Spielername
```

Die Antwort des Servers steht im **Log**, nicht in der Konsole.

## Updates, Backups, neue Welt

- **Mit API-Key:** Container neu starten. Gibt es ein neueres Server-Pack, wird
  es installiert. Mit `Pack Version` = z. B. `1.6.6.0` bleibt die Version fest.
- **Ohne API-Key:** Entweder auf ein neueres Image warten (Unraid zeigt dann
  „Update verfügbar“), oder in `Server Pack File ID` die Datei-ID eines neueren
  Server-Packs eintragen. Die ID findest du auf CurseForge auf der Seite der
  Pack-Version unter „Additional Files“: Die Zahl am Ende des Download-Links
  des Server-Packs.
- Bei einem Update werden Mods, Libraries und `config/` durch die Dateien des
  Packs ersetzt. Unverändert bleiben `server.properties`, `ops.json`,
  `whitelist.json`, die Ban-Listen und die Welt. Eigene zusätzliche Mods
  bleiben ebenfalls.
- **Vor Updates ein Backup machen**, z. B. mit dem Plugin „Appdata Backup“ oder
  durch Kopieren des Server-Data-Ordners bei gestopptem Container. Einige
  Pack-Updates empfehlen eine neue Welt.
- **Neue Welt:** Container stoppen, im Server-Data-Ordner den Ordner `world`
  löschen, Container starten. Die Datapacks des Modpacks werden automatisch
  wieder eingesetzt.

## Logo der Vorlage aktualisieren

Unraid holt das Logo aus der Vorlage auf dem USB-Stick, nicht aus dem Image.
Ändert sich das Logo auf GitHub, bleibt bei einem schon angelegten Container das
alte. So tauschst du nur die Logo-Zeile aus, deine Einstellungen bleiben (im
Unraid-Terminal):

```bash
sed -i 's#<Icon>.*</Icon>#<Icon>https://raw.githubusercontent.com/JonaxScript/neotech-reborn-server/main/images/neotech-reborn-icon.png</Icon>#' /boot/config/plugins/dockerMan/templates-user/my-NeoTech-Reborn.xml
rm -f /var/lib/docker/unraid/images/NeoTech-Reborn-icon.png /usr/local/emhttp/state/plugins/dynamix.docker.manager/images/NeoTech-Reborn-icon.png
```

Danach den Docker-Tab mit Strg+F5 neu laden. Die Änderung bleibt dauerhaft,
auch nach Neustarts und Image-Updates.

## In Community Applications (Apps-Tab) einreichen

Hochladen musst du nichts: Community Applications liest alles direkt aus dem
öffentlichen GitHub-Repository. Dort liegt schon alles, was das
Einreichungsportal verlangt:

| Vorgabe | Im Repo |
|---|---|
| Öffentliches Repository | <https://github.com/JonaxScript/neotech-reborn-server> |
| OSI-Lizenz im Hauptordner | `LICENSE` (MIT) |
| Profil mit Text | `ca_profile.xml` |
| Eine XML-Datei pro App | `templates/neotech-reborn.xml` |
| Image in einer öffentlichen Registry | `ghcr.io/jonaxscript/neotech-reborn-server:latest` |

So reichst du ein:

1. Den Container vorher einmal in Unraid laufen lassen (Schnellstart oben) und
   prüfen, dass Spieler sich verbinden können.
2. <https://ca.unraid.net/submit> öffnen und **mit deinem Unraid-Konto
   anmelden**.
3. Eine neue Einreichung starten (die Seite ist englisch, Adresse
   `ca.unraid.net/submit/new`) und als Repository eintragen:
   `https://github.com/JonaxScript/neotech-reborn-server`
4. **Validate** klicken: prüft die XML-Dateien.
5. **Scan** klicken: prüft das Repository (Lizenz, Profil, Image, Icon).
6. Meldet einer der beiden Schritte Fehler: Datei hier im Ordner anpassen,
   committen und pushen, dann Validate und Scan erneut ausführen.
7. Die Übersicht prüfen und die Einreichung **bestätigen**.
8. Unraid prüft die App, das kann ein paar Tage dauern. Danach erscheint sie
   im Apps-Tab unter „NeoTech“. Bis dahin läuft dein Server einfach über die
   Benutzervorlage aus dem Schnellstart weiter.

Optional, aber gern gesehen: Im Unraid-Forum einen Support-Thread für die App
anlegen und dessen Link in `ca_profile.xml` als
`<Forum>https://forums.unraid.net/topic/...</Forum>` sowie im Template unter
`<Support>` eintragen. Bis dahin zeigt `<Support>` auf die GitHub-Issues.
Fragen zur Einreichung beantwortet das Community-Apps-Board im Unraid-Forum.

Änderungen am Template später einfach auf GitHub pushen. Community Applications
liest sie von dort automatisch neu ein, eine neue Einreichung ist nicht nötig.

## Für dich als Maintainer

| Datei | Zweck |
|---|---|
| `Dockerfile` | Baut das Image (Java 21, keine Modpack-Dateien darin) |
| `scripts/entrypoint.sh` | Startskript: lädt das Server-Pack, setzt die Variablen, startet den Server |
| `scripts/pack-defaults.sh` | Projekt-ID und eingebaute Server-Pack-Version (für Betrieb ohne API-Key) |
| `scripts/mc-cmd` | Schickt Befehle an die Server-Konsole |
| `templates/neotech-reborn.xml` | Unraid-Template mit allen Variablen |
| `ca_profile.xml`, `LICENSE` | Pflichtdateien für Community Applications |
| `images/neotech-reborn-icon.png` | Offizielles Modpack-Logo für Vorlage und Profil. Community Apps zeigt nur Bilder von freigegebenen Servern wie GitHub an. |
| `.github/workflows/docker-publish.yml` | GitHub baut das Image bei jedem Push auf `main` und stellt es auf ghcr.io bereit |

Wenn ein neues Server-Pack erscheint, in `scripts/pack-defaults.sh` die Werte
`DEFAULT_SERVER_PACK_FILE_ID` und `DEFAULT_SERVER_PACK_LABEL` anpassen und
pushen. GitHub baut dann ein neues Image, und alle Nutzer ohne API-Key bekommen
die neue Version beim nächsten Image-Update. Zusätzlich baut GitHub das Image
einmal im Monat neu, damit Sicherheitsupdates von Java und Ubuntu ankommen.

**Docker Hub automatisch mitaktualisieren:** Der Build lädt das Image zusätzlich
zu Docker Hub hoch, sobald bei GitHub das Secret `DOCKERHUB_TOKEN` hinterlegt
ist (die Variable `DOCKERHUB_USERNAME` = `jonaxio` ist schon gesetzt). Token
erstellen: hub.docker.com → Profilbild → Account settings → Personal access
tokens → Generate new token, Berechtigung **Read & Write**. Eintragen unter
<https://github.com/JonaxScript/neotech-reborn-server/settings/secrets/actions>
→ New repository secret, Name `DOCKERHUB_TOKEN`. Ohne das Secret bleibt die
Kopie auf Docker Hub auf dem Stand des letzten Uploads.

Das Paket auf ghcr.io muss **öffentlich** sein, sonst kann Unraid das Image
nicht laden: GitHub → Profil → **Packages** → `neotech-reborn-server` →
**Package settings** → **Change visibility** → **Public**.

## Fehlerbehebung

| Meldung / Problem | Lösung |
|---|---|
| Unraid: Image kann nicht geladen werden („denied“, „unauthorized“) | Das Paket auf ghcr.io ist noch privat, siehe „Für dich als Maintainer“. |
| `You have to accept the Minecraft EULA` | Variable EULA auf `true` stellen. |
| Container stoppt mit Exit-Code 137 | Zu wenig RAM. `-Xmx` verkleinern oder RAM freimachen. Das Pack setzt `-XX:+AlwaysPreTouch`, Java belegt den `-Xms`-Wert also sofort. |
| `Could not download the server pack` | Internetverbindung von Unraid prüfen; ggf. später neu starten. |
| `The CurseForge API could not be used` | API-Key prüfen (ohne Leerzeichen kopiert?). Der Server startet dann mit der installierten Version weiter. |
| Spieler kommen nicht auf den Server | Gleiche Pack-Version im Launcher? Port-Freigabe am Router? Ist der Port in Unraid richtig zugeordnet? |
| Welt nach Stopp nicht gespeichert | Der Container hat 120 Sekunden zum Speichern (`--stop-timeout=120` unter „Extra Parameter“). Bei großen Welten erhöhen. |
