# Machari Broadcast

## Productions multi-opérateurs

Ouvrir **Productions → Gérer les productions** pour organiser la régie en réseau local. Le mode autonome reste actif par défaut. Consulter le [guide des postes, des invitations et de l’enregistrement ISO](docs/Multi-Operator.md).

## Régie Mac · macOS 14 et versions ultérieures

1. Dans **Studio → Mac**, clique sur **Configurer les PTZ** pour définir les caméras et leur vidéo (RTSP, NDI ou Canon). Une adresse de contrôle PTZ seule ne fournit pas nécessairement d'image. Vérifie le flux principal et le sous-flux RTSP.
2. **Ajouter une source** ajoute les images et vidéos. Un clic prépare la source à gauche (vert). **Espace** coupe vers cette source, **Entrée** lance la transition sélectionnée. Le programme à droite est rouge. **Noir** garde la musique et les incrustations indépendantes.
3. **Sortie** ouvre la fenêtre programme sans commandes. Utilise un bureau macOS étendu, déplace cette fenêtre vers le projecteur et passe-la en plein écran avec le bouton vert. La fermeture de cette fenêtre ne coupe pas le son.
4. Le sélecteur **ATEM** donne accès à la régie matérielle existante. Il ne transfère pas la sortie Mac au mélangeur et ne coupe pas le programme Mac. Pour récupérer ce programme sur le mélangeur, raccorder une sortie vidéo du Mac à une entrée du mélangeur.

### Sources et habillages

Le curseur règle la taille des vignettes. Déplace-les par glisser-déposer. Le menu de chaque vignette permet de la renommer et de la dupliquer en partageant le flux d’origine. Un fichier vidéo peut aussi être copié avec un lecteur indépendant. La loupe agrandit temporairement la source. Fais glisser la barre sous les moniteurs pour changer la hauteur de la bibliothèque.

Dans **Habillages**, choisis le canal, puis **Aperçu** pour vérifier le visuel à gauche. Clique sur la durée pour choisir le mode manuel ou automatique. **Diffuser** devient **Retirer**. Le compte à rebours, le bouton +10 s et la relance restent côté régie. Une étoile marque les favoris.

### YouTube Live intégré

1. Ouvre **Préparer un direct → Comptes de diffusion → Se connecter avec Google**. Sélectionne ton compte dans le navigateur et autorise la chaîne. Le retour dans Machari Broadcast est automatique. Répète pour les autres chaînes. La déconnexion locale efface les identifiants de la chaîne du Trousseau. Pour révoquer entièrement l’accès, utilise les paramètres du compte Google.
2. Si la configuration initiale apparaît, cette version ne dispose pas encore du client de l’application. Le responsable de Machari doit activer [YouTube Data API v3](https://console.cloud.google.com/apis/library/youtube.googleapis.com), configurer le consentement et les utilisateurs de test, puis créer un [client de bureau](https://console.cloud.google.com/auth/clients). Saisis une fois son identifiant et son secret dans la section de configuration locale. Ils restent dans le Trousseau sur ce Mac. Saisis ton mot de passe Google uniquement chez Google.
3. Pour un essai, sélectionne **Privé**, renseigne le titre et l’audience, puis vérifie la chaîne et le profil d’encodage. Enregistre ces réglages dans **Modèles**. Le modèle garde le chemin local de la miniature. Utilise **{date}** pour insérer la date dans le titre.
4. **Créer et obtenir le lien** réserve la vidéo sans envoyer le programme. **Démarrer le direct YouTube** crée la vidéo si nécessaire et envoie le programme immédiatement, même pour une date programmée. Attends **YouTube · En direct**. Vérifie le son et l’image avec le compte autorisé. Le QR code ne contourne pas la confidentialité.
5. Arrête et confirme, puis attends **Terminé**. Vérifie le replay dans **Historique des directs**. Refais un essai pour vérifier que le lien change. Après une coupure, reprends la préparation existante. Si l’arrêt reste incertain, réessaie l’arrêt puis vérifie YouTube Studio avant de fermer.

Une seule préparation active est prise en charge. La fermeture d’une préparation laisse l’événement sur YouTube. Les réglages de chat, commentaires et restriction d’âge restent dans Studio. Le tableau de bord relève la santé du signal toutes les 30 secondes en direct, sous réserve du quota API. Les statistiques locales concernent l’encodeur.

#### Distribution avec connexion Google intégrée

Pour éviter la configuration locale sur chaque Mac, fournir les variables d’environnement MACHARI_GOOGLE_CLIENT_ID et MACHARI_GOOGLE_CLIENT_SECRET à ./build.sh à chaque compilation distribuée. En leur absence, le script réutilise automatiquement le client local de `~/Library/Application Support/Machari Broadcast/GoogleDesktop.plist` si ce fichier existe. L’application générée contient alors ce client, même pour une compilation locale. Utiliser exclusivement un client OAuth de bureau dédié. Les ressources d’une application distribuée sont lisibles par ses utilisateurs. Ne jamais intégrer de secret de client web, de jeton personnel ou de clé de diffusion. Prévoir la validation Google avant diffusion publique selon les autorisations demandées. [Guide OAuth pour les applications de bureau](https://developers.google.com/identity/protocols/oauth2/native-app).

### Sorties Mac en mode manuel

Clique sur l’antenne à gauche de **Démarrer le direct**. Choisis le profil et enregistre la clé dans le Trousseau. Garde les clés hors du champ URL. Configure le dossier et la qualité de REC séparément. La sortie programme utilise un rendu interne de la composition et le son Master. Le débit affiché est celui des données encodées. L’indicateur LIVE confirme l’envoi, la visibilité et le chat se vérifient dans YouTube Studio. Vérifie la fonction de démarrage automatique de ton événement avant de tester. La coupure du réseau déclenche des tentatives de reconnexion.

Le script build.sh compile le processus machari-encoder avec les bibliothèques FFmpeg de Homebrew. Leur présence reste nécessaire sur le Mac de diffusion. Pour tester hors ligne, lance python3 Tools/check-output.py avec le chemin du binaire en argument. Le test utilise uniquement un récepteur RTMP local et des fichiers temporaires.

Les périphériques physiques passent par AVFoundation. Autorise la caméra, le micro et les captures d’écran sous macOS suivant tes besoins. Une présentation est capturée par sa fenêtre. Les entrées réseau RTMP et SRT utilisent FFmpeg à 720p. Les entrées réseau ne prennent pas en charge les identifiants intégrés aux URL. Au chargement, reconnecte les sources dans leur menu. Teste les cartes, l’audio et la charge au format prévu avant la diffusion.

### Préparer une diffusion

- **Transition** règle la durée de 0,1 à 10 s et la courbe. Pour accélérer un effet, réduis sa durée. Les touches de départ sont 1 (fondu), 2 (balayage) et 3 (poussée). On peut affecter une lettre ou un chiffre à un effet. Le bouton de test n'agit que sur la prévisualisation. La T-Bar se valide à droite et s'annule à gauche. Cut et Stinger sont automatiques. Utiliser un Stinger vidéo local compatible AVFoundation, sans son. Le point de coupe est relatif à la progression de l'effet.
- **Scènes → Nouvelle scène** propose neuf dispositions. Choisis chaque plan dans la liste puis sa source à droite. Glisse le calque ou sa poignée cyan. La liste est ordonnée du premier plan vers le fond. Le cadre pointillé réserve 5 % de marge. Les tailles et positions sont des fractions du canevas 16:9. Enregistrer prépare la scène en vert. **Textes en direct** met à jour immédiatement les textes existants de la scène en cours.
- **Détourage** fonctionne dans un calque source. Utilise la transparence d'un PNG, une clé couleur ou un seuil de luminance. Vision recherche un sujet sur une image fixe et les personnes dans les images vidéo. Si Vision ne peut pas produire de masque, l'image originale reste visible. Vérifie le résultat avant de diffuser. Les pages HTML locales doivent être autonomes. Les pages distantes utilisent HTTPS.
- **Habillages** permet de dupliquer un modèle par intervenant et de changer son texte, son logo, ses couleurs et son animation. **Affecter** prépare le canal choisi. **Diffuser** l'affiche immédiatement. Clique sur O1 à O4 pour afficher ou retirer chaque incrustation. Un clic droit ouvre les réglages du canal. Le canal 4 recouvre les trois autres. Une durée de 0 maintient le bandeau jusqu'au retrait.

### Audio

- **Mixeur → +** ajoute une entrée audio macOS, une caméra ou une URL. Dans **Réglages** de la piste, sélectionne le canal et clique sur **Connecter**. Le système peut demander la permission d'utiliser un microphone. Pour deux micros XLR sur une interface, crée deux pistes mono avec les canaux 1 et 2. La stéréo lit le canal choisi et le suivant. Les nouvelles entrées micro sont muettes par défaut. Utilise d'abord un casque pour éviter le Larsen.
- Pour les caméras, le son utilise une connexion audio séparée. FFmpeg doit être installé dans /opt/homebrew/bin ou /usr/local/bin. Utiliser un flux direct RTSP ou HTTP(S) avec audio décodable, sans identifiants ni paramètres d'URL. Ne retire pas l'authentification d'une caméra pour ce logiciel. Les flux NDI et l'aperçu Canon ne fournissent pas de piste audio native au mixeur. Une caméra peut être associée à une autre URL audio via ses réglages de piste.
- **M** coupe la piste, **S** isole les pistes sélectionnées sur le programme, **♫** les envoie au casque indépendamment de M et S. Choisis une sortie casque distincte de la sortie principale. AFV ouvre le son des caméras visibles au programme ou en incrustation. Les micros restent indépendants. Pendant un fondu automatique le routage audio change au début, à la T-Bar il change à la validation.
- Les crêtes en dBFS sont mesurées après traitement de piste, avant Mute et Solo. Cliquer sur CLIP réarme le témoin. Le délai s'applique en millisecondes à 48 kHz. Un gate à −80 dB et un seuil de compression à 0 désactivent ces traitements. Le limiteur reste actif. Les pistes audio des vidéos suivent la lecture. La musique possède son propre transport.
- Les commandes de lecture et les niveaux s'appliquent au Mac. Le mixeur matériel de l'ATEM reste indépendant.

### Sauvegarde et formats

Le menu dossier exporte la configuration JSON et restaure un projet quand le programme est au noir. L'import remplace les caméras, les sources et les réglages de la régie Mac. Les médias, logos et fichiers HTML sont référencés par chemin et doivent rester accessibles. Les identifiants de caméra restent dans le trousseau du Mac. La sauvegarde automatique studio-v1.json est conservée à côté de config.json. Les entrées réseau et micro doivent être reconnectées après chargement. Aucune scène ne passe automatiquement à l'antenne.

Le profil règle le canevas de la fenêtre programme (720p, 1080p ou 2160p) et la cadence cible des vues RTSP directes sans détourage (25, 30, 50 ou 60 i/s). La résolution et la fréquence du signal HDMI dépendent des réglages d'écran macOS. Le logiciel n'effectue pas de conversion matérielle de norme. Les images RTSP soumises au détourage empruntent la voie d'analyse, à environ 15 i/s au maximum. Le compteur RTSP indique les images affichées et sautées par la vue la plus active sur le dernier intervalle. Le CPU est exprimé par cœur, le GPU à l'échelle du système si macOS fournit cette mesure. Un tiret indique une mesure indisponible.

### Vérification locale

- `swift test` nécessite XCTest. Sur un Mac équipé uniquement des Command Line Tools, utiliser également les contrôles ci-dessous.
- `swiftc -O Sources/CueVideo/MixDSP.swift Tools/check-mix.swift -o /tmp/mbmix && /tmp/mbmix` vérifie les traitements audio sur des échantillons déterministes.
- `swift build && CUEVIDEO_STUDIO_CHECK=1 .build/debug/CueVideo` lance les contrôles intégrés sans charger les appareils de production. Ajouter `CUEVIDEO_STING=/chemin/clip.mp4` pour le Stinger. Un fichier audio de test à faible niveau peut être servi en local avec `CUEVIDEO_AUDIO_LOCAL=http://127.0.0.1:19428/tone.wav`.
- `swiftc Sources/CueVideo/MixDSP.swift Sources/CueVideo/MixIO.swift Tools/check-media.swift -o /tmp/mbmedia` puis `/tmp/mbmedia /chemin/test.wav` vérifie la capture PCM du lecteur avec un signal de crête comprise entre 0,001 et 0,5.

## Architecture

- `Sources/CueATEM`: the shared engine. `ATEM.swift` speaks the ATEM network
  protocol (UDP 9910) with two-way state; `PTZ.swift` drives Canon cameras over
  Canon's HTTP control and VISCA cameras (VISCA over IP UDP 52381, or VISCA over
  TCP 5678); `CameraLogin.swift` keeps the cameras' admin login in the Keychain.
- `Sources/NDIBridge`: copied from Churchfront Screens; loads the NDI runtime at run time.
- `Sources/CueVideo`: the app.
  - One window with two views, switched in the top bar or the View menu:
    - **Operator** (⌘1, where it always opens), for the booth volunteer: Next and
      Live monitors, the source row, then exposure, saved shots, the joystick and
      Fade / Cut / Black / key buttons. Camera controls always act on the camera on Next.
    - **Engineer** (⌘2), for whoever sets the system up, with a page each for Stage
      scan (⇧⌘S), Routing (⇧⌘R), the Full switcher (⇧⌘K: keys, DSKs, styles, T-bar,
      macros, aux), Setup (⌘,: switcher, source row, key buttons, cameras and their
      shots, the camera admin login) and Status (a log of every command sent). A strip
      across the top shows what's Live and Next. Space, Return, the number keys and
      the arrows do nothing here.
  - Menu bar: **View** (Operator, Engineer), **Switcher** (Cut, Fade, Fade to Black,
    key buttons), **Camera** (Track ⌘T, Stop All Tracking ⌘., Follow by Name, Focus
    ⇧⌘F) and **Engineer** (its pages). Switcher and Camera only act from the Operator view.
- `Sources/CueVideoMCP`: the MCP server Claude uses (see below).

Build: `./build.sh` (or `./build.sh debug`) makes `Machari Broadcast.app`. Inside it, the
executable is still `CueVideo` and the bundle ID is still `com.churchfront.cuevideo`, and
the Swift package, targets and folders keep their CueVideo names, so existing setups,
permissions and scripts keep working.

## Setup file

Everything set up in the app is saved as plain JSON in
`~/Library/Application Support/CueVideo/config.json`: the switcher address, the
M/E volunteers run, the source row, key buttons, cameras and each camera's saved
shots. The app picks up edits to the file within a second, so a person or Claude
can set Machari Broadcast up by editing it. The camera admin login is never in this file.

## Claude (MCP)

`Machari Broadcast.app/Contents/MacOS/cuevideo-mcp` is an MCP server with a tool for every
action in the app (status, Next/Live/Cut/Fade/Black, keys, record and stream,
camera moves, exposure, shots and presets, the full switcher, setup). It passes
calls to the running app over 127.0.0.1:9911, using the key in
`~/Library/Application Support/CueVideo/control-token`. Calling a tool opens
Machari Broadcast if it isn't running; listing the tools (which every Claude session does
when it starts) does not. `.mcp.json` registers it for Claude Code sessions in this folder.

**Connecting Claude on a church's Mac:** Setup > AI assistant > **Connect Claude** adds a
`machari-video` entry to the Claude desktop app's `claude_desktop_config.json` (everything
else in that file is kept, and a copy of it is saved first). After Claude restarts, asking it
to "help me set up Machari Broadcast" works: `find_devices` finds the ATEM (UDP 9910 hello to
the local /24), Canon cameras (their HTTP page) and anything on Bonjour (NDI sources,
Blackmagic devices, web pages), and `update_config` saves what the person confirms.
ChatGPT's desktop app can't use local MCP servers, so this is Claude only for now.
Camera tools refuse a camera that's on Live unless the call says `allow_live: true`.

## Safeguards

- **A camera is never left moving.** If Next is cut to Live while the joystick or an arrow key is held, the camera that was moving is stopped. Quitting Machari Broadcast stops every camera it is moving, tracking included. Arrow keys let go when another window or app comes to the front. A stop that is waiting for a Canon camera is kept and re-sent if the request before it fails.
- **Keys only work in the main window.** Space, Return, the number keys and the arrows do nothing in Setup, Video Routing, the Full Switcher, or while a dialog or popover is open.
- **The setup file is protected.** Every setup that loads or saves cleanly is copied to `config.last-good.json`. If `config.json` has a mistake when Machari Broadcast opens, it runs on that copy and says so on the main screen. Before Machari Broadcast saves over a file it couldn't read, it keeps that file as `config.unreadable-<date>.json`.
- **Claude's tools don't guess.** `set_recording` and `set_streaming` need a clear `on: true` or `on: false`. A part of a name is accepted only when it fits exactly one source, screen or routing button.

`swift test` runs the camera code against pretend cameras on this Mac and checks the stops go out.

## Camera speed, exposure and color matching

- **Manual speed:** a tortoise-to-hare dial under the joystick (0.25× to 2×) sets how fast the joystick, zoom and arrow keys move every camera (config `ptzSpeed`).
- **Tracking speed:** auto tracking works in real angles. It reads each camera's angle of view and position about four times a second. It drives the camera at the person's own speed plus a correction toward the framing mark, and speeds up sharply near the frame edge. It also learns how fast the camera really turns for the speed it was asked for, so zoomed-in shots, or camera modes that slow panning at tele, still keep up.
- **White balance:** a row under gain, shutter and iris. Cooler and warmer step the color temperature, and the middle picks auto, daylight, tungsten, 3200, 4300 or 5600 K, or matches another camera. Exposure shots save white balance too.
- **For Claude:**
  - `set_exposure` takes `white_balance`.
  - `match_exposure` copies gain, shutter, iris and white balance from one camera to the others, snapped to each model's values.
  - `camera_snapshots` returns a picture from each camera with color measurements (average RGB, red÷green and blue÷green cast, brightness, clipping), so cameras can be compared and matched.

## Video routing

**Engineer → Routing** (⇧⌘R) shows how pictures reach the screens:

- **Mixes:** what each M/E is for (M/E 1 the live stream, M/E 2 the side screens), what's on it, and quick buttons to switch the mix the volunteer doesn't run.
- **Screens and outputs:** every aux output, as picture → aux → the screen it feeds and how it's wired. Pick a new picture from the menu and it changes right away. Linked auxes (such as a pair of lobby TVs) switch together. Outputs that feed encoders, recorders or the patch bay can be hidden from volunteers.
- **Volunteer routing buttons:** route the screens the way you want, then save that as a button. The buttons sit in the bottom right of the main window, work like macros (one press can change several screens), and light up while the screens match them. Below them, a short summary says what each volunteer-facing screen is showing.

In the config file, this is `mixNames`, `screens` and `routes`. Claude can use `get_routing`, `route_screen` and `run_route_button`. `route_screen` refuses hidden outputs, such as the stream encoder, unless the call says `allow_hidden: true`.

## Graphics and lower thirds previews (NDI)

Tiles and the Next and Live monitors can show any NDI source, typically a presentation screen with an NDI output added. In Setup, under Volunteer source row, pick the NDI picture for a non-camera source such as Graphics. Under Key buttons, pick an NDI source with alpha (such as lower thirds sent with alpha). It is laid over the Next and Live pictures when the key is on them: on Live when it's on air, and on Next when it will be on air after the next Cut or Fade (a tied DSK or a key selected in the next transition).

Previews use NDI's low-bandwidth preview stream, so they cost little network or processor time. They need the NDI runtime on this Mac (NDI Tools). In the config file, it's the `ndi` field on a source or key, with the exact name from Setup or Claude's `list_ndi_sources`. The preview shows what the NDI source is sending, not the switcher's actual output.

## Camera pictures over RTSP

Each camera's picture can come over RTSP (Setup, Cameras, Picture), which works with PTZOptics, OBSBOT and most IP cameras with no NDI license. Machari Broadcast speaks RTSP itself (`Sources/CueVideo/RTSPFeed.swift`): it asks for the video over the RTSP connection (TCP), reassembles H.264 or H.265 from RTP, and decodes each picture on the Mac's hardware decoder the moment it arrives. There is no buffering and no third-party library. Tiles, tracking and snapshots use the sub stream. The Next and Live monitors use the main stream. A dropped stream shows Offline with the reason and reconnects on its own (2 s, backing off to 10). In the config file, a camera takes `"video": "rtsp"` and, optionally, `rtspMain`, `rtspSub` (default `rtsp://host:554/1` and `/2`), `rtspTiles` and `rtspMonitors`. `CUEVIDEO_RTSPTEST=url,url` checks streams headlessly and only watches video.

## Auto tracking

**Track** (under the joystick) makes the Canon camera on Next follow the person nearest the middle of its shot. Click a person on the Next picture to follow them instead. Machari Broadcast finds people and their body landmarks (eyes, shoulders, hips, ankles) in the camera's preview picture with Apple's Vision framework. It works out whether the shot is **shoulders up**, **waist up** or **full length**, and frames it the way a broadcast operator would:

- Eyes near the upper third line, with headroom to suit the shot size.
- Frame edges between joints: mid-chest, just below the waist, or a little room under the feet.
- Lead room on the side the person faces or walks toward.
- A dead zone, so the camera doesn't chase small moves, with eased starts and stops.
- Slow zooms that hold the shot size as the person comes nearer or moves away.

The Close / Waist / Full buttons under Track reframe the shot. Zooming by hand keeps tracking going and holds the new size. Moving the joystick, recalling a shot or preset, or clicking the badge on a monitor stops tracking. The person being followed is outlined on every picture of that camera, and tracking carries on when the camera goes Live.

The preview runs slightly behind real time, so tracking suits someone walking the stage, not running. Follow speed (0.5 to 2), tilt on/off and zoom-to-hold-size are in Setup and the config file (`trackSpeed`, `trackTilt`, `trackZoom`). The framing numbers live in `ShotSize` in `Tracker.swift`. Claude can use `start_tracking`, `set_tracking_shot` and `stop_tracking`.

### Telling people apart

Tracking keeps to one person by what they look like (clothes, build and colouring, worked out on this Mac with Apple's Vision framework), as well as by where they were. When two people cross it stays with the one it was following. After losing sight it waits for that person and does not pick up whoever is nearest; the badge says "Lost them, looking" until they're back, and clicking a person on the picture follows them instead. It is not face recognition and stores nothing between runs. People dressed alike are harder to tell apart: then it carries on by position while they're in sight.

## Stage scan

**Engineer → Stage scan** (⇧⌘S), for before a service with everyone in place (rehearsal or soundcheck):

1. Each Canon camera that isn't on Live, tracking or held by another controller goes to a wide shot, and comes back afterwards. The wide shot is that camera's shot named **Stage** or **Wide** if it has one (worth making: frame the stage as tightly as covers everyone, so people are bigger in the picture). Otherwise it's where the camera points now, zoomed all the way out.
2. Machari Broadcast finds the people in each wide shot and works out the shot that frames each one from that camera (waist up by default), from the camera's own angles and angle of view.
3. It shows a small picture of each person per camera. A letter marks its guess at the same person on another camera. Type a name or role under one and the others with that letter fill in; fix any it got wrong.
4. **Save shots and names** adds a shot per labelled person to each camera's row in the shot grid (replacing the last scan's; shots made by hand are kept, and marked `"auto": true` in the config file), and remembers each person's look. Under Track, **Follow by name** then follows that person wherever they are in the shot. Names last until Machari Broadcast quits.

The shots are for where people stood during the scan. Claude can use `scan_stage`, `label_stage_scan` and `start_tracking` with `person`.

## Canon cameras take one controller at a time

Only one session controls a Canon camera at a time. If another controller (another
copy of Machari Broadcast, a Companion Canon connection, an RC-IP100) keeps
claiming the same cameras, the two trade control and the joystick seems broken.
Machari Broadcast shows "waiting for control" when this happens; close the other one.

## Testing without hardware

`python3 Tools/fake_atem.py 9910 --cams` starts a pretend ATEM and three pretend
VISCA cameras, then
`CUEVIDEO_HOST=127.0.0.1 CUEVIDEO_FAKECAMS=127.0.0.1 CUEVIDEO_SELFTEST=1 CUEVIDEO_SNAPSHOT=<folder> "./Machari Broadcast.app/Contents/MacOS/CueVideo"`
runs every command, prints the state after each, and writes screenshots. Self-tests
never write to the setup file. Never run the self-test against a switcher that is
live on a service.

Keys: 1 to 0 put that source-row tile on Next, Shift plus a number cuts it to Live,
Space cuts, Return fades, arrows move the camera on Next.

## License

Apache License 2.0 (see `LICENSE` and `NOTICE`). The bundled Figtree font is under the SIL Open Font License 1.1 (`Resources/OFL.txt`). The Churchfront name and logo are trademarks of Churchfront LLC and aren't covered by the license. Test with your own gear before using it in a service; it's provided as is.
