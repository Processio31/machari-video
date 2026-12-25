# Machari Broadcast · Régie collaborative

## Préparer le Mac principal

Le Mac garde la main sur le programme, les sources et le compte YouTube. Laisser le service fermé pour rester en mode autonome. Le serveur requiert macOS 14+, les outils de ligne de commande Apple avec /usr/bin/python3 (3.9 ou plus récent), OpenSSL avec -addext et FFmpeg pour les opérations vidéo. Le script de compilation embarque la page et les scripts. Il ne faut aucun serveur Internet pour les commandes, les images ou la voix.

1. Cliquer sur **Production** à droite de **Studio**, ou ouvrir **Productions → Gérer les productions**. Nommer la production, préciser la date et le lieu. Choisir un dossier parent avec assez d’espace. Un sous-dossier unique est réservé. Rester sur 127.0.0.1 pour un essai sur un Mac ou sélectionner l’adresse privée de l’interface Ethernet de production.
2. Préparer les caméras, scènes, micros, médias et la qualité d’enregistrement dans la régie. Pour un projet existant, restaurer explicitement la configuration au noir avant la session. Choisir **Sauvegarder la configuration** pour mémoriser le projet courant dans le dossier. Les médias, graphismes externes, profils locaux et identifiants du Trousseau restent sur le Mac. Une sauvegarde de projet conserve les chemins des fichiers. Les réglages de la régie et la liste des productions sont aussi mémorisés localement. Un projet partagé ne transporte pas les identifiants YouTube.
3. Dans **Technique**, tester l’écriture du projet et l’encodeur. Ce test enregistre la configuration courante. Régler la qualité Program dans la fenêtre de diffusion. Faire un essai réel du stockage et de la charge avec tous les encodages prévus.
4. Cliquer sur **Ouvrir sur le réseau**. Autoriser les connexions entrantes sur le réseau local de production pour TCP 8765. Ne pas exposer ce port sur Internet. Préférer un réseau Ethernet isolé, sans Wi-Fi public, notamment pendant une fête.
5. Dans **Opérateurs**, cocher les rôles et créer une invitation par poste. Le code est aléatoire, valable cinq minutes et utilisable une seule fois. Le QR contient uniquement l’adresse. Le lien privé contient le code dans son fragment et doit être envoyé confidentiellement. Ouvrir l’adresse exacte fournie par le Mac. Un navigateur récent fonctionne sur macOS ou Windows.
6. Le certificat HTTPS est local et auto-signé. Vérifier son empreinte SHA-256 depuis la régie avant de lui accorder la confiance pour cette adresse. Le bouton du certificat ouvre son emplacement. Ne transmettre que le certificat public .crt. Garder la clé .key sur le Mac. En cas de renouvellement ou de changement d’adresse, refaire la vérification. Certains navigateurs exigent une confiance explicite du système pour le micro.
7. Choisir un nom de poste distinct. Les droits se cumulent. Un profil personnalisé regroupe les rôles cochés avant ouverture. L’administrateur contrôle invitations, attributions, verrouillage et déconnexion. Les paramètres sensibles, l’ajout de matériels et la configuration du relais restent sur le Mac principal. Un verrou réserve le groupe de commandes à un opérateur distant. Le Mac conserve le contrôle local.
8. Faire glisser les titres et les séparateurs de la partie inférieure. Les moniteurs et les commandes centrales disponibles pour le rôle restent en place. Un double-clic sur un moniteur l’agrandit en plein écran. Les préférences sont locales au navigateur, à l’origine HTTPS, au nom de production et au nom du poste. Décocher **Moniteurs** pour suspendre la réception des images. Le Mac règle la cadence cible entre 1 et 5 i/s à 384 × 216. Le retard des aperçus ne permet pas une coupe précise à l’image.

La communication utilise des requêtes HTTPS avec attente de mise à jour et retour de l’état complet. Les commandes sensibles vérifient les droits et les verrous sur le serveur. Les sélections, prises, calques et faders comparent l’état précédent. Une commande concurrente peut être refusée. Vérifier le retour avant de réessayer. Les commandes ne sont pas rejouées après une erreur réseau. Une coupure du navigateur n’arrête pas Program ni YouTube. Une session inactive apparaît hors ligne après huit secondes et expire après une heure. Un redémarrage du serveur nécessite de nouvelles invitations. **Quitter ce poste** révoque la session.

## Poste Habillage

La prévisualisation verte montre la préparation. Le direct rouge montre ce qui passe à l’antenne. Utiliser les canaux O1 à O4 pour choisir la destination du prochain habillage. Le voyant rouge indique un canal occupé. La bande sous les outils donne le contenu du canal choisi et le temps restant.

1. Rechercher un habillage du Mac ou choisir **Nouveau modèle**. Les miniatures sont calculées progressivement sur le Mac. Les favoris sont partagés.
2. Cliquer sur **Modifier**. Les textes, le logo, les couleurs, la police, la géométrie, les animations, la durée et le délai sont réglables selon le type de calque. Pour un nouveau logo, importer l’image sur le Mac puis la choisir dans la liste. Une durée de zéro correspond au mode manuel.
3. **Aperçu** envoie le brouillon en prévisualisation. **Masquer** le retire. **Enregistrer** met à jour la bibliothèque du Mac. **Recharger** abandonne les changements locaux. Un autre poste ayant modifié le même modèle doit recharger sa copie en cas de conflit. Les brouillons non enregistrés sont perdus en rechargeant la page.
4. **Diffuser** envoie le modèle ou le brouillon sur le canal choisi. **Retirer** enlève l’élément à l’antenne. Enregistrer des modifications ne remplace jamais automatiquement la version en cours. Retirer puis rediffuser pour la remplacer sur le même canal. La suppression d’un modèle actif est bloquée.
5. Les onglets **Équipe**, **Intercom** et **Production** donnent accès aux messages, à la voix et aux statistiques. Les commandes de transition et le mixeur nécessitent leurs rôles respectifs.

## Postes et son

- Le réalisateur prépare une source ou une scène, choisit une transition et rappelle les présélections PTZ. Les flèches et le zoom envoient des impulsions de 220 ms. Vérifier le sens et les limites mécaniques hors antenne. Une composition peut être créée en Preview depuis les sources disponibles. L’édition détaillée des calques reste locale.
- Préparer la vidéo YouTube et obtenir son lien sur le Mac avant de déléguer le démarrage. Contrôler sa visibilité. Le démarrage de l’envoi vidéo et la confirmation de mise en direct sont deux états distincts.
- L’habillage utilise les modèles et les quatre emplacements configurés sur le Mac. Sélectionner le modèle, renseigner les textes, vérifier l’aperçu puis diffuser sur un canal. Une durée nulle garde l’élément jusqu’au retrait.
- Le son règle les pistes configurées. Le bouton Solo agit sur le mixage diffusé. Cue agit sur l’écoute locale. Activer l’écoute équipe puis l’écoute Master pour une copie mono 16 kHz. Les mesures de niveau sont issues du traitement audio. Le retard inclut la collecte audio, le transport et la sortie navigateur. Le temps aller-retour du réseau ne mesure pas à lui seul cette latence.
- Pour parler, autoriser le microphone et maintenir le bouton. Relâcher pour fermer la capture. Utiliser un casque et un micro distincts de ceux repris par les micros de scène. L’intercom transporte des blocs vocaux entre navigateurs, sans connexion au mixeur ni enregistrement des conversations. Les messages écrits figurent dans les journaux. L’observateur n’a pas accès à la voix ni à l’envoi de messages.
- Dans **Technique**, sélectionner les pistes WAV. Brut correspond à l’entrée du DSP à 48 kHz. Le brut Master est la somme avant le traitement final. Après traitement inclut le DSP et le fader, avant l’activation ou non de la piste dans la somme. Le Master traité correspond au signal envoyé. Le Mac écrit des WAV stéréo 16 ou 24 bits. Prévoir des prises courtes pour éviter les limites de taille des WAV. Pour les longues prises, le poste séparé peut utiliser RF64.

## Enregistreur autonome macOS ou Windows

Copier **recorder.py** et **recorder.example.json** de Tools/Production sur l’autre ordinateur. Installer Python 3.9+, ffmpeg et ffprobe accessibles dans le PATH. Copier l’exemple en **poste.json** hors du dépôt. Remplacer les adresses d’exemple, le dossier et les noms. Ne jamais partager le fichier contenant les adresses privées ou les identifiants des sources. Les entrées sont autorisées localement par cette liste. Le navigateur choisit les pistes sans recevoir les URL.

- Chaque entrée reçoit un nom unique et un champ input. Utiliser si possible l’URL originale RTSP principale de chaque caméra. Le poste ISO ouvre une connexion supplémentaire par entrée, y compris si la caméra est hors antenne. Vérifier les capacités des caméras. Pour un périphérique local, utiliser device égal à avfoundation sur Mac ou dshow sur Windows, avec l’adresse reconnue par FFmpeg.
- codec vaut copy pour recopier le flux vidéo sans recompression. Omettre height, fps et kbps dans ce cas. copyAudio à true recopie aussi l’audio si le conteneur le permet. Sinon l’audio est converti en AAC avec resynchronisation. Préférer mkv pour les prises longues. mp4 produit des fragments.
- Pour convertir, choisir libx264, h264_videotoolbox, h264_nvenc, h264_qsv, h264_amf ou les variantes hevc_videotoolbox, hevc_nvenc, hevc_qsv, hevc_amf. Renseigner par exemple height 1080, fps 25, kbps 12000. Le décodage optionnel decode accepte auto, videotoolbox, cuda, qsv ou d3d11va. La disponibilité dépend des pilotes et du binaire FFmpeg. Vérifier chaque profil avant usage. Aucun basculement automatique vers un autre encodeur si la carte refuse le profil.
- audio est une liste. [] coupe le son. ["original"] reprend la première piste disponible. ["Micro"] utilise l’entrée nommée Micro. ["original","Micro"] crée deux pistes. Chaque référence externe est ouverte séparément. Pour enregistrer une source audio en WAV, choisir format wav, bits 16, 24 ou 32 et rate 48000. enabled à false masque une source de la sélection tout en la laissant utilisable comme piste associée. Un Master externe peut être associé s’il est disponible comme entrée réseau ou physique indépendante.
- Pour vérifier les entrées, lancer le test de six secondes ci-dessous avec les entrées en écoute réseau désactivées. Les fichiers de ce test sont temporaires. Vérifier ensuite une prise conservée et le son dans le logiciel de montage.

```sh
python3 recorder.py poste.json --check
python3 recorder.py poste.json --local
```

Sous Windows remplacer python3 par py -3. En mode local, Ctrl+C termine et ferme la prise. Pour un pilotage depuis la régie, renseigner url et fingerprint avec le lien HTTPS et l’empreinte affichée dans Productions. Lancer la commande suivante et saisir une invitation distincte de rôle Enregistrement. Un seul enregistreur réseau est piloté par session.

```sh
python3 recorder.py poste.json
```

Utiliser une autre invitation pour l’opérateur du navigateur. Sélectionner les entrées et cliquer **Lancer ISO**. Une perte de transport conserve les processus FFmpeg en cours et déclenche de nouvelles tentatives de contact. L’arrêt local Ctrl+C reste possible. Une session révoquée ou expirée impose une nouvelle connexion. Arrêter les ISO avant la fermeture du serveur.

## Program et synchronisation

Le bouton Program du navigateur enregistre sur le Mac principal. Pour enregistrer également le programme complet sur le poste ISO, activer l’entrée Program de l’exemple, renseigner l’adresse IPv4 réelle du poste dans input puis la sélectionner pour la prise. Limiter le port TCP 19350 au Mac de régie dans le pare-feu. Dans les 45 secondes suivant le début de l’écoute, cliquer sur **Technique → Envoyer au poste ISO** sur le Mac. Le relais utilise RTMP en clair, uniquement sur un réseau de confiance isolé. Il nécessite un encodage supplémentaire sur le Mac. Il n’envoie ni jetons Google ni voix d’intercom. Le début de réception du relais peut être plus tardif que les ISO. Arrêter le relais et terminer les ISO. Pour éviter cet encodage supplémentaire, utiliser une carte raccordée à la sortie programme ou enregistrer Program localement.

Chaque prise du poste ISO a son propre dossier. Le rapport Journaux/sync.json indique le départ demandé UTC, l’écart estimé avec le serveur à partir de la requête la plus rapide, les lancements de processus, les premières mesures de progression, le temps média, les pertes et duplications signalées par FFmpeg, les interruptions et les métadonnées de timecode présentes dans les fichiers. Le départ ISO est planifié deux secondes à l’avance. Les rapports du Mac sont séparés. Les horodatages des processus ne correspondent pas forcément à la première exposition des capteurs. Synchroniser les horloges des machines sur une même référence et enregistrer un clap visible et audible. Vérifier les écarts en début et fin de prise dans le logiciel de montage. La copie directe ne corrige pas la dérive entre caméras. L’outil ne fournit ni genlock ni synchronisation garantie à l’image près.

Pour obtenir un MP4 depuis un MKV compatible, conserver l’original et indiquer un nouveau fichier de destination.

```sh
ffmpeg -n -i camera.mkv -map 0:v -map '0:a?' -c copy camera-montage.mp4
```

## Validation

Les tests s’exécutent depuis la racine du dépôt. Le navigateur de test est un Chrome isolé avec un profil temporaire. Le test exige Node.js avec WebSocket natif et Google Chrome sur Mac. Le test Python fabrique des sources locales et vérifie aussi le contenu décodé des fichiers ISO. Il réserve temporairement le port de boucle locale 19350.

```sh
swift build
CUEVIDEO_STUDIO_CHECK=1 .build/debug/CueVideo
node Tools/Production/browser-check.mjs
python3 -B Tools/Production/check.py
```

Le débit HTTPS affiché mesure les octets de réponse du service, hors protocoles et flux vidéo directs. La charge CPU est celle de Machari, 100 % par cœur. Le GPU indique l’utilisation système lorsqu’elle est fournie par macOS. Les sauts d’images et la progression FFmpeg ne mesurent pas la perte de paquets sur le réseau. Les tests sur le même Mac ne qualifient ni les matériels Windows ni les performances du réseau d’événement.

## Organiser son espace de travail

Sur le Mac principal, ouvrir **Studio → Mac**, puis le menu **Affichage** dans la barre des menus de macOS. Choisir **Espaces de travail → Régie complète** pour démarrer, ou **Habillage** pour disposer des quatre canaux et de la bibliothèque. **Double écran** détache le mixeur sur le Mac. Les moniteurs et les transitions restent fixes dans la régie. Pour une sortie publique sans commandes, utiliser **Sortie** dans Transitions.

- Maintenir le clic gauche sur le nom ou la partie libre de la barre de titre. Viser un bord de panneau pour le partager, ou le bord extérieur de la zone basse pour l’occuper sur toute sa largeur ou sa hauteur. Relâcher quand la zone translucide convient. Déposer au centre pour regrouper les modules en onglets. Tirer les séparateurs pour changer les dimensions.
- Double-cliquer sur un titre pour agrandir puis restaurer. Utiliser **Affichage → Panneaux** pour masquer, réafficher ou verrouiller un panneau.
- Glisser hors de la fenêtre Studio pour détacher le panneau et continuer vers l’écran choisi sans relâcher. Pour le réancrer, ramener la barre de titre de la fenêtre au-dessus de la zone basse et relâcher sur l’aperçu. Utiliser **Affichage → Panneaux** pour activer **Toujours devant**, le plein écran ou le réancrage. La fermeture réancre le panneau, dans son groupe précédent si un onglet voisin est toujours disponible. Pour arrêter une prise ou un direct, utiliser sa commande dédiée.
- Utiliser le bouton d’orientation du mixeur pour empiler les pistes. Choisir **Affichage → Enregistrer l’espace de travail** pour conserver une configuration nommée. Réutiliser un nom remplace sa configuration. Le dernier agencement est conservé automatiquement. Le verrouillage individuel bloque le déplacement du panneau, le verrouillage général bloque aussi les séparateurs.

Sur le poste web, le menu **Affichage** est en haut à droite. Les panneaux disponibles dépendent des droits accordés par le serveur. La disposition et les espaces nommés sont conservés dans le navigateur pour cette adresse, cette production, ce nom d’opérateur et ces rôles. Utiliser un nom distinct par opérateur. Les fenêtres partagent la connexion de l’onglet principal. Le garder ouvert. Glisser un titre hors de la page et relâcher pour ouvrir une fenêtre. Pour revenir, saisir la barre interne portant le nom du panneau. Autoriser les fenêtres contextuelles pour ce site si nécessaire. Après rechargement, cliquer sur **Rouvrir la fenêtre** pour chaque panneau concerné. Le navigateur décide de la position finale et peut ouvrir un onglet. Le maintien au premier plan est réservé à l’application Mac.
