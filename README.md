# Holmstead

**Et sekskantet øy-spill om å bygge, bytte og bosette – for Android, iPhone og Mac.**

Holmstead er et brettspill for 2–6 spillere: legg ut hus og veier, høst råvarer når terningene treffer, bytt med de andre og bygg deg fram til seier. Det kan spilles på én telefon som sendes rundt, over Bluetooth uten internett, eller online – også i flere spill samtidig.

Appen er skrevet i Flutter (Dart) med en liten server på Cloudflare Workers, og oppdaterer seg selv fra GitHub-releaser.

---

## Innhold

- [Funksjoner](#funksjoner)
- [Teknisk oversikt](#teknisk-oversikt)
- [Slik henger det sammen](#slik-henger-det-sammen)
- [Bygg, test og automatiske oppdateringer](#bygg-test-og-automatiske-oppdateringer)
- [Utviklet sammen med KI](#utviklet-sammen-med-ki)
- [Prosjektstruktur](#prosjektstruktur)
- [Kjør selv](#kjør-selv)

---

## Funksjoner

### Spillet
- **Hele grunnspillet** med utviklingskort, røver, havner, Storveien og Mektigste hær.
- **Utvidelser og varianter:** sjøfarere med skip og øyer, større kart, Strongholds (byforbedringer, riddere og barbarer), Duel for to spillere, og scenarier som Gold Rivers, Camel Trails, Coastal Raids og Into the Fog.
- **Kartlager** for å tegne egne brett.
- **Datamotstandere** som kan fylle opp bordet.
- **Rekkefølge etter startkast:** høyest starter, så nest høyest, og snu-rekkefølge for de to første husene.

### Spill sammen
- **Én telefon** som sendes rundt bordet.
- **Bluetooth (BLE)** uten nett, også i flymodus.
- **Online** via server: ingen trenger å ha appen åpen – du får varsel når det er din tur, og kan være med i **flere spill samtidig** med en knapp som lyser når et annet spill venter på deg.
- **Venner** med vennekode eller **QR-kode**, se hvem som er pålogget og bli med med ett trykk.
- **Chat med GIF-er** og emojier som flyr over brettet – trykk på en for å svare.

### Spillopplevelse
- **Fleksibelt oppsett:** dra paneler til hvilken som helst kant eller legg dem bort, tilpasset alt fra Galaxy Z Flip sin ytre skjerm til Z Fold og Mac.
- **Trykk på brettet for å bygge** – mulige plasser lyser opp, ett trykk bygger.
- **Animasjoner:** levende ruter (trær som svaier, sauer som vandrer, røyk fra teglverk), vær (tåke, regn, storm, snø), vikingskip og myke overganger mellom spill.
- **Skins (Holmstead Plus):** detaljerte ruter, et malt «Classic board», husstiler fra gårdstun til futuristisk, temaer og bildeeffekter.

---

## Teknisk oversikt

| Del | Teknologi |
|---|---|
| App | Flutter / Dart (Android, iOS, macOS) |
| Spillmotor | Ren Dart, deterministisk – samme frø og trekk gir samme spill på alle enheter |
| Grafikk | `CustomPainter`, bilder malt én gang og gjenbrukt, egne shadere for havet |
| Nærspill | Bluetooth Low Energy med eget meldingsformat |
| Server | Cloudflare Workers + Durable Objects (spillbord, spillere, rangering) |
| Varsler | Firebase Cloud Messaging (Android), systemvarsler på Mac |
| Kjøp | `in_app_purchase` for Holmstead Plus |
| CI/CD | GitHub Actions: tester, Android-, Mac- og iPhone-bygg, releaser |

**Omfang:** ca. 33 000 linjer Dart, 36 testfiler og en server på rundt 1 500 linjer JavaScript.

### Viktige valg

- **Deterministisk motor i stedet for server-logikk.** Serveren kjenner ikke reglene. Hver enhet kjører samme motor fra samme frø; serveren tar bare imot trekk i rekkefølge og deler dem ut. Det holder serveren liten og billig, og gjør at Bluetooth og online deler samme kode.
- **Versjonert protokoll.** Endringer som påvirker spillet øker protokollnummeret, slik at gamle og nye apper aldri havner i samme spill med ulike regler. Lagrede spill fra eldre versjoner kan fortsatt spilles ferdig.
- **Ytelse på telefon.** Detaljerte ruter tegnes til bilder én gang og gjenbrukes, så brettet går jevnt også med animasjoner.

---

## Slik henger det sammen

```mermaid
flowchart LR
  subgraph Enheter
    A[Android-app]
    I[iPhone-app]
    M[Mac-app]
  end
  subgraph Cloudflare
    W[Worker]
    T[(Spillbord<br/>Durable Object)]
    P[(Spillere og venner<br/>Durable Object)]
  end
  F[Firebase<br/>push-varsler]
  G[GIPHY]
  R[GitHub Releases]

  A & I & M <-- WebSocket: trekk og chat --> T
  A & I & M -- venner, invitasjoner --> P
  W --> T & P
  P -- "din tur" / invitasjon --> F --> A
  W -- GIF-søk --> G
  A & M -- sjekker nyere versjon --> R
  A <-. Bluetooth .-> I
```

---

## Bygg, test og automatiske oppdateringer

```mermaid
flowchart LR
  C[Push til main] --> T[Tester]
  C --> B[Bygg APK]
  T -- grønt --> P[Publiser release<br/>build-N]
  B --> P
  P --> U[Appen ser nyere<br/>byggenummer]
  U --> D[Laster ned og<br/>tilbyr oppdatering]
```

- **Hver push til `main`** kjører testene og bygger Android-appen parallelt. Releasen publiseres bare når testene er grønne.
- **Mac-appen** bygges hver natt når noe er endret, og **iPhone-appen** bygges på forespørsel.
- **Automatiske oppdateringer:** siden appen ikke ligger i en appbutikk, gjør den jobben selv. Den sjekker de offentlige releasene på GitHub, sammenligner byggenummeret med sitt eget, og laster ned den nye versjonen. På Android trykker man «Installer» én gang; på Mac bytter appen seg selv ut og starter på nytt.

---

## Utviklet sammen med KI

Holmstead er bygget i tett samarbeid med Claude (Anthropic), som har tilgang til GitHub-repoet og en utviklingsmaskin. Arbeidsflyten er:

1. Jeg beskriver hva jeg vil ha – ofte med et skjermbilde fra telefonen.
2. For visuelle endringer lager KI-en først eksempler å velge mellom.
3. KI-en skriver koden, kjører testene, bygger appen og publiserer en ny versjon.
4. Appen oppdaterer seg selv på telefonen og Mac-en, og jeg tester og gir tilbakemelding.

Min rolle er produkteier og designer: jeg bestemmer hva som skal bygges, prioriterer, tester på ekte enheter og godkjenner endringene.

---

## Prosjektstruktur

```
lib/
  engine/      Spillmotoren: regler, brett, utvidelser, datamotstandere
  net/         Online, Bluetooth, venner, lagring, varsler, oppdateringer
  ui/          Skjermer, brett-tegning, animasjoner, skins, oppsett
  store/       Holmstead Plus
map-service/   Serveren (Cloudflare Worker)
test/          Tester for motor, nettverk, oppsett og grensesnitt
.github/       Bygg og releaser (Android, Mac, iPhone, skjermbilder)
```

---

## Kjør selv

```bash
flutter pub get
flutter run            # på en tilkoblet telefon eller emulator
flutter test           # alle testene
```

Serveren ligger i `map-service/` og deployes med `npx wrangler deploy`.
