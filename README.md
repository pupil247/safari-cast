# SafariCast

Une extension Safari (avec sa petite app macOS) qui envoie **la vidéo de la page courante** vers un **Chromecast**.

Pourquoi c'est nécessaire : le kit officiel de Google pour caster depuis une page web (Google Cast Web Sender SDK) ne fonctionne que dans Chrome et les navigateurs basés sur Chromium. Safari ne sait donc pas caster par lui-même. SafariCast contourne ça :

1. l'**extension Safari** trouve le lien de la vidéo dans la page (balise `<video>`, manifeste HLS `.m3u8`, DASH `.mpd`, fichier MP4, ou une vidéo YouTube);
2. elle l'envoie à l'**app SafariCast** (messagerie native de Safari);
3. l'app trouve les Chromecast sur le réseau local (Bonjour `_googlecast._tcp`) et parle directement le protocole Cast v2 : elle lance le lecteur multimédia par défaut du Chromecast et lui demande de lire le lien. **C'est le Chromecast qui télécharge la vidéo**, pas le Mac.

La v1 fait du « média seulement » : pas de miroir d'onglet.

## Installation (sans Xcode)

Il faut macOS 13 (Ventura) ou plus récent et Safari 17 ou plus récent.

### 1. Télécharger l'app

- **Version publiée** : page [Releases](https://github.com/pupil247/safari-cast/releases), fichier `SafariCast.app.zip`.
- **Dernier build** : onglet [Actions](https://github.com/pupil247/safari-cast/actions/workflows/build.yml) > le dernier build vert > section *Artifacts* > `SafariCast.app.zip` (il faut être connecté à GitHub). Les artefacts sont supprimés après 90 jours.

### 2. L'installer

1. Double-cliquez sur le zip pour obtenir `SafariCast.app`.
2. Glissez `SafariCast.app` dans le dossier **Applications**.
3. L'app n'est pas signée par un développeur Apple (signature « ad hoc »), donc Gatekeeper la bloque au premier lancement. Deux façons de passer :
   - **Le plus simple (Terminal)** :
     ```sh
     xattr -dr com.apple.quarantine /Applications/SafariCast.app
     ```
   - **Sans Terminal** : clic droit (ou Contrôle-clic) sur l'app > **Ouvrir** > **Ouvrir**. Sur macOS 15 (Sequoia) et plus récent, ce raccourci ne suffit plus : essayez d'ouvrir l'app une fois, puis allez dans **Réglages Système > Confidentialité et sécurité**, descendez jusqu'au message sur SafariCast et cliquez sur **Ouvrir quand même**.
4. **Ouvrez SafariCast une fois.** C'est ce qui enregistre l'extension auprès de Safari. La fenêtre de l'app indique si l'extension est activée et propose un bouton « Rechercher des Chromecast » pour tester le réseau.
5. Si macOS demande l'accès au **réseau local**, cliquez sur **Autoriser** (sinon l'app ne peut pas voir les Chromecast). Pour vérifier plus tard : Réglages Système > Confidentialité et sécurité > Réseau local.

### 3. Activer l'extension dans Safari

**Ouvrez d'abord l'app SafariCast au moins une fois** (étape 4 ci-dessus). Sinon Safari ne verra pas l'extension.

Comme l'extension n'est pas signée par Apple, Safari 17 et plus récent la cache par défaut. Les réglages sont dans les **Réglages de Safari**, pas dans le menu Développement :

1. Safari > **Réglages…** > onglet **Avancés** > cochez **« Afficher les fonctionnalités pour les développeurs web »**. Ça fait apparaître l'onglet **Développeur** dans les réglages (et le menu Développement dans la barre des menus).
2. Safari > **Réglages…** > onglet **Développeur** > cochez **« Autoriser les extensions non signées »**. Safari demande votre mot de passe.
   - ⚠️ **Ce réglage se réinitialise chaque fois que vous quittez Safari** (fermer les fenêtres ne suffit pas : c'est quand Safari se ferme complètement, par exemple avec Safari > Quitter Safari). Il faut le recocher au prochain lancement, sinon l'extension disparaît de la liste. Avec une app non signée, on ne peut pas contourner cette règle d'Apple ; voir [Faut-il recocher le réglage à chaque fois ?](#faut-il-recocher-le-réglage-à-chaque-fois-).
3. Safari > **Réglages…** > onglet **Extensions** > cochez **SafariCast**.
4. Toujours dans cet onglet, cliquez sur **Modifier les sites web…** et autorisez SafariCast sur **Tous les sites web** (ou au moins les sites où vous regardez des vidéos). Sinon, Safari vous demandera la permission site par site.
5. Le bouton SafariCast (icône Cast) apparaît dans la barre d'outils. S'il n'y est pas : Présentation > Personnaliser la barre d'outils.

*Safari 16 ou plus ancien uniquement :* après avoir affiché le menu Développement (même case dans l'onglet Avancés, anciennement « Afficher le menu Développement dans la barre des menus »), le réglage est **Développement > Autoriser les extensions non signées**, pas dans un onglet des réglages.

### Si l'extension n'apparaît toujours pas

1. Vérifiez que `SafariCast.app` est bien dans **Applications**, et que vous l'avez ouverte au moins une fois après l'installation (la fenêtre de l'app indique si Safari a chargé l'extension).
2. Si vous utilisez des **profils** Safari : Safari > **Réglages…** > onglet **Profils** > choisissez le profil > onglet **Extensions**, puis activez SafariCast pour ce profil. Les extensions du profil par défaut se gèrent dans l'onglet Extensions principal.
3. Dans Terminal, vérifiez que macOS a enregistré l'extension :
   ```sh
   pluginkit -mAvvv -p com.apple.Safari.web-extension
   ```
   Cherchez `com.pupil247.SafariCast.Extension` (ou SafariCast) dans la liste. S'il n'y est pas, rouvrez l'app SafariCast, attendez quelques secondes, puis relancez la commande. S'il y est mais que Safari ne l'affiche pas, c'est presque toujours que « Autoriser les extensions non signées » n'est pas coché, ou qu'il s'est réinitialisé après un redémarrage de Safari.

### Faut-il recocher le réglage à chaque fois ?

Oui, tant que l'app n'est pas signée et notarisée par un compte Apple Developer. Safari remet « Autoriser les extensions non signées » à off dès que vous **quittez** Safari. Ce n'est pas un oubli de SafariCast, c'est une règle d'Apple pour les extensions qui ne viennent pas de l'App Store.

Deux façons d'atténuer ça :

- Ne pas quitter Safari : le laisser dans le Dock, même sans fenêtre ouverte, conserve le réglage jusqu'à la fermeture complète.
- Plus tard : signer et notariser l'app avec un compte [Apple Developer](https://developer.apple.com/programs/) (99 US$/an). Depuis **Safari 18.4**, une extension signée Developer ID et notarisée n'a plus besoin de cette case. Ce n'est pas le cas de la v1 actuelle (signature ad hoc).

## Utilisation

1. Ouvrez une page avec une vidéo et **lancez la lecture** quelques secondes (beaucoup de sites ne chargent le vrai lien qu'au démarrage du lecteur).
2. Cliquez sur le bouton **SafariCast** dans la barre d'outils.
3. Choisissez votre Chromecast dans la liste (bouton ↻ pour relancer la recherche). S'il n'est pas trouvé, ouvrez *Adresse IP manuelle* et entrez son adresse IP (visible dans l'app Google Home).
4. Choisissez la vidéo détectée (la première est en général la bonne), ou collez un lien dans *Coller un lien*.
5. Cliquez sur **Diffuser**. Ensuite : ▶︎ lecture, ❚❚ pause, ■ arrêt (ferme le lecteur sur la télé).

Vous pouvez fermer la fenêtre de SafariCast et même Safari : la lecture continue sur le Chromecast. Les boutons lecture/pause/arrêt se reconnectent à ce qui joue.

## Vérification rapide

1. Ouvrez l'app SafariCast > **Rechercher des Chromecast** : votre Chromecast doit apparaître (sinon, problème de réseau local ou de permission).
2. Dans Safari, ouvrez cette vidéo de test publique (MP4 direct) :
   `https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4`
3. Cliquez sur SafariCast > choisissez le Chromecast > **Diffuser**. Big Buck Bunny doit démarrer sur la télé, et ❚❚ / ▶︎ / ■ doivent fonctionner.
4. Test HLS : `https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8` (collez-le dans *Coller un lien*).

## Limites connues

- **Pas de DRM** : Netflix, Disney+, Crave, Prime Video, Apple TV+, etc. ne fonctionneront pas. Leur vidéo est chiffrée et liée au navigateur ; seul le Chromecast avec l'app officielle du service peut la lire.
- **Pas de miroir d'onglet** : SafariCast envoie un lien, pas l'image de l'onglet. Pas de diffusion de l'écran, des jeux web, des visioconférences, etc.
- **Liens `blob:`** : beaucoup de lecteurs modernes (Media Source Extensions) affichent un lien `blob:` qui n'existe qu'à l'intérieur de l'onglet. SafariCast ignore ces liens et cherche plutôt le manifeste HLS/DASH chargé par la page (dans les ressources réseau de la page). Ça marche souvent, pas toujours.
- **Liens protégés** : certains sites exigent des cookies, un en-tête `Referer` ou un jeton qui expire vite. Le Chromecast télécharge la vidéo lui-même, sans les cookies de Safari : ces liens peuvent échouer (`LOAD_FAILED`).
- **Formats** : le lecteur par défaut du Chromecast lit MP4/H.264, WebM, HLS, DASH et la plupart des formats audio courants. Le type est deviné d'après l'extension du lien ; certains flux HLS exotiques peuvent ne pas jouer.
- **YouTube (expérimental)** : SafariCast détecte l'identifiant de la vidéo (youtube.com/watch, youtu.be, /shorts/, /embed/, /live/) et lance l'app YouTube du Chromecast, puis lui envoie la vidéo via l'API « lounge » de YouTube. Cette API n'est **pas documentée** et peut changer sans préavis : si ça échoue, l'app YouTube s'ouvre sur la télé sans lancer la vidéo. Pas de liste de lecture ni de compte YouTube.
- **Extension non signée** : il faut recocher « Autoriser les extensions non signées » (Safari > Réglages > onglet Développeur, pas le menu Développement) après chaque **fermeture** de Safari. On ne peut pas désactiver cette règle sans une signature Developer ID notarisée (Safari 18.4+) ou une distribution sur l'App Store.
- **Réseau** : le Mac et le Chromecast doivent être sur le même réseau local, sans isolation des clients (certains réseaux d'invités ou d'entreprise bloquent la découverte).
- Aucun test n'a encore été fait sur un vrai Chromecast avec ce build (voir la PR).

## Développement

Structure :

| Dossier | Contenu |
| --- | --- |
| `CastKit/` | Package Swift : encodage protobuf du `CastMessage`, découpage des trames (longueur sur 4 octets big-endian), messages JSON des espaces de noms `connection` / `heartbeat` / `receiver` / `media`, analyse des liens (YouTube, type MIME), découverte Bonjour et client Cast v2 (Network.framework, TLS sur le port 8009 en acceptant le certificat auto-signé du Chromecast). |
| `SafariCastExtension/` | L'extension (appex) : `SafariWebExtensionHandler.swift` reçoit les messages natifs ; `Resources/` contient l'extension web (Manifest v3, popup, `detect.js`). |
| `SafariCast/` | L'app hôte (SwiftUI) : état de l'extension, bouton vers les réglages de Safari, test de découverte. |
| `project.yml` | Spécification [XcodeGen](https://github.com/yonaskolb/XcodeGen) : le projet Xcode n'est pas versionné, il est généré. |
| `extension-tests/` | Tests Node de la détection des vidéos. |
| `.github/workflows/build.yml` | CI : tests, build Release non signé, signature ad hoc, zip, artefact et Release sur les tags `v*`. |

Commandes :

```sh
# Tests du protocole (macOS ou Linux)
swift test --package-path CastKit

# Tests de la détection des vidéos
node --test extension-tests/*.test.js

# Générer et compiler l'app (macOS + Xcode)
brew install xcodegen
xcodegen generate
xcodebuild -project SafariCast.xcodeproj -scheme SafariCast -configuration Release \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
```

Les éléments réseau (`CastChannel`, `CastDiscovery`, `CastController`) ne compilent que sur les plateformes Apple (`#if canImport(Network)`); le reste est testé aussi sous Linux.

Publier une version : `git tag v0.1.2 && git push origin v0.1.2` → la CI crée la Release avec `SafariCast.app.zip`.

Messages natifs (extension → app), pour le débogage :

```json
{ "action": "discover", "timeout": 3 }
{ "action": "cast", "device": "<id>", "url": "https://…/video.m3u8", "title": "…" }
{ "action": "cast", "device": "<id>", "youtubeId": "dQw4w9WgXcQ" }
{ "action": "control", "device": "<id>", "command": "play" | "pause" | "stop" }
{ "action": "status", "device": "<id>" }
```

Journaux de l'extension : app Console, filtre `com.pupil247.SafariCast.Extension`.

## Licence

MIT
