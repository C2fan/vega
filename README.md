# Vega – dein Sprachassistent fürs iPhone

Du brauchst: iPhone mit iOS 26 oder neuer, Windows-PC, USB-Kabel, Apple-ID, GitHub-Konto.
Für freie Gespräche außerdem ein iPhone 15 Pro oder neuer mit eingeschaltetem Apple Intelligence.
Ohne das funktionieren alle festen Befehle (Wetter, Termine, Erinnerungen, Timer, Zuhause).

## 1. App in der Cloud bauen

1. Auf github.com ein neues **privates** Repository anlegen.
2. ZIP entpacken. Auf der Repository-Seite **uploading an existing file** anklicken und den *Inhalt* des Ordners hineinziehen, auch den Ordner `.github`.
3. **Commit changes** anklicken.
4. Oben auf **Actions** gehen und warten, bis „App bauen“ grün ist.
5. Den Lauf öffnen und unten **Vega-App** herunterladen. Darin liegt `Vega.ipa`.

Ist der Lauf rot, steht auf seiner Übersichtsseite der Fehlertext. Schick ihn an Claude.

## 2a. Installieren mit bezahltem Apple-Entwicklerkonto (TestFlight)

Einmalig unter Settings > Secrets and variables > Actions anlegen: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`.
Danach für jede neue Version: Actions > „An TestFlight senden“ > Run workflow. Die Bundle-ID ist `de.c2fan.vega`.

## 2b. Installieren ohne bezahltes Konto (Sideloadly)

1. Sideloadly von sideloadly.io laden. Es braucht iTunes und iCloud von Apples Website, nicht aus dem Microsoft Store.
2. iPhone per USB anschließen und „Vertrauen“ antippen.
3. `Vega.ipa` in Sideloadly ziehen, Apple-ID eingeben, Start. Am besten eine zweite Apple-ID nur dafür nehmen.
4. iPhone: Einstellungen > Datenschutz & Sicherheit > Entwicklermodus einschalten, neu starten.
5. iPhone: Einstellungen > Allgemein > VPN & Geräteverwaltung, deiner Apple-ID vertrauen.

Mit kostenloser Apple-ID läuft die App 7 Tage. Danach mit Sideloadly erneut installieren, deine Einstellungen bleiben erhalten.

## 3. Das kannst du sagen

- „Guten Morgen“ oder „Briefing“
- „Wie wird das Wetter morgen in Essen?“
- „Was steht am Montag an?“
- „Termin Werkstatt am Montag um 10 Uhr“
- „Erinnere mich in 20 Minuten an die Wäsche“
- „Timer 10 Minuten“
- „Schalte das Licht im Wohnzimmer an“, „Dimme die Stehlampe auf 40 Prozent“
- „Aktiviere die Szene Filmabend“
- „Starte den Kurzbefehl Bus“
- Alles andere beantwortet die KI.

**Freihändig starten:** „Hey Siri, starte Vega“ oder den Kurzbefehl „Zuhören“ auf die Aktionstaste legen.
Dauerhaft im Hintergrund auf ein eigenes Weckwort hören erlaubt iOS keiner App.

## Smart Home

Im Bereich **Zuhause** Apple Home verbinden. Manche Installationsprogramme entfernen die HomeKit-Freigabe.
Dann in der App Kurzbefehle zum Beispiel „Licht aus“ anlegen und den Namen in Vega eintragen. Der Satz „Licht aus“ startet ihn.

## Daten

Die KI läuft auf dem iPhone. Fürs Wetter gehen ein Ortsname oder dein gerundeter Standort an Open-Meteo.
Deutsche Spracherkennung läuft auf dem iPhone, sofern das Gerät sie lokal unterstützt, sonst über Apple.

## Selbst weiterbauen

- `Core/CommandParser.swift` – feste Befehle ergänzen
- `App/Brain.swift` – Persönlichkeit und Werkzeuge der KI
- `Views/Theme.swift` – Farben
