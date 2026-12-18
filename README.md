# Navigatore su Apple Maps

App di navigazione basata su Apple Maps (MapKit). Progetto autonomo.

`index.html` è la pagina per provare l'inquadratura della guida prima di scrivere l'app: distanza della camera, tilt, field of view e posizione della freccia, anche nei formati CarPlay.

La pagina usa OpenStreetMap con MapLibre, quindi l'aspetto non è quello di Apple Maps. In MapKit il field of view non è impostabile (circa 30°, misura non ufficiale) e il tilt massimo va letto su iPhone e CarPlay.

## App di prova nativa

In `ios/` c'è `ProvaMapKit`, che usa le vere mappe di Apple. Richiede iOS o iPadOS 17 e Xcode 15 o successivo.

1. Apri `ios/ProvaMapKit.xcodeproj`.
2. In Signing & Capabilities scegli il tuo Team.
3. Scegli iPhone, iPad oppure "My Mac (Designed for iPad)" e premi Run.

"Misura tilt massimo e field of view" legge i limiti reali di MapKit. Il codice non è ancora stato compilato con Xcode.
