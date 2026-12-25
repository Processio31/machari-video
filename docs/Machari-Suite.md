# Machari Suite · Guide de régie

## Préparer une projection

1. Ouvrir **Machari Live Text.app** pour une projection autonome, ou **Affichage → Machari Live Text** dans **Machari Broadcast.app** pour travailler sur le Program. Le menu macOS **Affichage → Espaces de travail** regroupe les dispositions. Faire glisser les barres de titre dans la partie basse pour organiser les panneaux.
2. Ouvrir **Projection**, choisir **Salle**, le thème, puis l’écran. **Projeter** ouvre une fenêtre sans commandes sur l’écran choisi. L’écran reste noir tant qu’aucun texte n’est diffusé. **Échap** ferme les projections lorsque l’application a le focus. Faire un essai en salle avant l’arrivée du public.
3. Dans Broadcast, choisir **Program** pour personnaliser l’incrustation. Par défaut, la salle reçoit le plein écran et le Program reçoit un bandeau. Les sorties YouTube et enregistrement Program utilisent la même image composée. Le réglage **Partagé** couvre la moitié droite du Program et laisse la partie gauche de la vidéo visible. La vidéo reste à son cadrage d’origine.
4. Le mode **Personnalisé** permet de déplacer la zone et d’en tirer le coin inférieur droit. Le format règle le cadrage de projection dans la résolution de l’écran. Le profil Program conserve la résolution du moteur vidéo. La sortie Retour peut aussi suivre le compte à rebours de la séquence active.
5. Les thèmes sont partagés. Dupliquer un thème avant de créer une variante indépendante. Les fonds vidéo acceptent les fichiers locaux MOV, M4V et MP4 que sait lire AVFoundation. Le lecteur de fond est muet. Sélectionner une caméra dans Broadcast et utiliser une incrustation pour conserver l’image vidéo sous le texte.

## Suivre une récitation ou un chant

- Dans **Qour’an**, chercher une référence telle que `2:282` ou choisir la sourate, puis régler **De** et **À**. Utiliser **Mémoriser** pour constituer la liste de passages. La recherche par texte compare la chaîne originale. Les signes peuvent être nécessaires.
- Dans **Chants** ou **Textes libres**, choisir **Nouveau**, coller le texte autorisé ou importer un TXT UTF-8 ou RTF. Les lignes vides séparent les couplets. Le refrain se définit par le numéro de sa première ligne.
- La sélection et l’aperçu restent en préparation. **Diffuser** prend un instantané. **Actualiser** publie les modifications. **Retirer** supprime le calque. **Noir** couvre les sorties actives, y compris le Program si celui-ci est activé.
- Après diffusion, activer **Suivi direct** pour avancer en public. Donner le focus au clavier Live Text avant d’utiliser les flèches. Le mode Groupe avance du nombre de lignes ou d’ayat choisi. La navigation s’arrête à la fin du passage. Les raccourcis se règlent dans Paramètres.
- Pour OBS ou vMix sur le même ordinateur, ouvrir **Connecteurs → Ouvrir la sortie web**, copier le lien et l’utiliser comme source navigateur. La sortie sert du PNG avec alpha sur la boucle locale. Le lien change à chaque démarrage. Sa cadence de rafraîchissement est réduite. Les transitions rapides ne seront pas aussi fluides que la sortie native.

## Préparer et piloter le conducteur

1. Ouvrir **Affichage → Machari Rundown**. Créer ou dupliquer un événement, puis renseigner l’horaire, l’équipe et la salle. Le conducteur fonctionne aussi dans la rubrique Événements de Live Text. Les deux applications ont des sauvegardes distinctes.
2. Utiliser **Événement → Importer un programme**. Pour Excel, fournir un XLSX et placer le conducteur sur la première feuille. Pour Google Sheets, télécharger le tableau en XLSX ou CSV UTF-8. Une ligne correspond à une séquence. Associer les colonnes, vérifier la première ligne et corriger les champs avant validation. Exemple fourni dans [Modele-conducteur.xlsx](Modele-conducteur.xlsx).
3. Pour les PDF et les images, la lecture est locale via PDFKit et Vision. Préférer une ligne par séquence, heure sur 24 h et durée entière en minutes. L’OCR ne reconstitue pas systématiquement les colonnes ni les niveaux d’un tableau complexe. Les erreurs d’horaires bloquent l’ajout. Les séquences sans heure fixe se créent aussi à la main.
4. Sélectionner une ligne puis **Fiche**. Associer plusieurs ressources par référence. L’étoile et le statut permanent valent pour la bibliothèque. Vérifier les vues Sources, Scènes et Habillages. Le filtre **Toutes** permet de retrouver une ressource hors séquence. La sélection seule ne publie rien.
5. Le signe **+** de la fiche ajoute une action. Régler la phase, le délai incrémental et l’ordre. Le chargement de sources et d’habillages intervient en préparation. Les actions de passage à l’antenne et les rappels PTZ nécessitent une confirmation locale. Les postes distants pilotent le conducteur sans exécuter ces macros sur le Mac. Les ressources audio servent de consignes. Aucune macro ne modifie directement le Master ou l’état de YouTube.
6. **Démarrer**, **Pause**, **Reprendre** et **Terminer** suivent les temps réels. Vérifier les postes non prêts avant de forcer le démarrage. **Suivante** avance la sélection. Un seul élément peut être actif par événement. **Événement → Contrôle technique** indique les anomalies identifiables et les vérifications manuelles. Les horaires fixes ne glissent pas avec les retards.
7. Le menu d’export propose le conducteur technique, un programme public, les ressources et les consignes par poste. Choisir l’extension XLSX, CSV ou PDF. Pour les conducteurs longs, privilégier XLSX. Le PDF utilise une page continue. Les colonnes personnalisées sont conservées dans le projet JSON.

## Travailler à plusieurs

Sur le Mac principal, ouvrir **Production**, choisir l’adresse Ethernet et démarrer le service. Inviter chaque poste avec ses rôles. Depuis **Connecteurs**, découvrir la régie Bonjour ou saisir son IPv4 privée. L’ouverture du poste distant se fait dans le navigateur. Vérifier l’empreinte du certificat sur la régie, utiliser l’invitation temporaire et garder l’onglet ouvert. Voir aussi [Multi-Operator](Multi-Operator.md).

- **Live Text** prépare un passage ou charge un contenu mémorisé sur la régie, règle les thèmes, navigue, diffuse et retire. Les textes complets des bibliothèques restent sur le Mac. Le réglage de secours est dans Paramètres. Le défaut conserve la dernière image.
- **Régisseur général** sélectionne les séquences, annonce la suite à l’équipe, consulte les niveaux de préparation et pilote les états. Chaque technicien peut déclarer son propre niveau. La sélection se synchronise, sans obligation de changer d’onglet.
- Les rôles, verrous, révisions et commandes sont vérifiés sur le serveur et le moteur. Les conversations, consignes et validations n’entrent pas dans l’image publique. Pour reprendre la main, retirer l’invitation active via la déconnexion du poste ou verrouiller la commande concernée, puis utiliser le panneau local.

## Sauvegarder et transférer

L’application conserve automatiquement les bibliothèques et les événements dans Application Support. La restauration ne remet pas automatiquement un texte à l’antenne. Dans Paramètres, **Exporter la suite** et **Restaurer la suite** échangent ces données par JSON, avec des chemins de fichiers. La restauration remplace les données de la suite. Conserver une copie avant import.

Pour emporter aussi les médias, ouvrir le menu dossier de Broadcast, puis **Copier avec les médias**. Transférer le dossier entier et ouvrir **Machari.json** depuis **Importer au noir** sur la machine de destination. Les clips, logos, fonds graphiques, masques, stingers et le fichier musical associé sont copiés par chemin unique. La copie laisse les originaux intacts. Les matériels, identifiants, clés et services réseau dépendent du poste de destination. Seuls les projets de confiance doivent être importés.

## Provenance du corpus

Le texte provient du [Tanzil Project](https://tanzil.net/), édition **Uthmani 1.1**, format texte numéroté, téléchargé depuis la [distribution officielle](https://tanzil.net/download/). Options activées pour les signes de pause, de prosternation, de rub el hizb, alef et tatweel. Le fichier intégral est redistribué sans transformation. Il conserve son bloc de copyright et les conditions du projet [Tanzil](https://tanzil.net/docs/Text_License). Attribution Creative Commons 3.0 et exigence explicite de reproduction à l’identique. Les références et numéros sont rendus séparément. Aucune basmalah n’est ajoutée, supprimée ou renumérotée.

- [Texte original](../Sources/MachariSuite/Assets/uthmani.txt) · SHA-256 `7f30c647331a61100ebf24a80507dc0fcdd9f2df97f1312b5b2dfcb982a7f326`
- [Métadonnées Tanzil](https://tanzil.net/docs/Quran_Metadata) · [XML 1.0](../Sources/MachariSuite/Assets/quran-data.xml) · SHA-256 `8867c1d88191472adec9db694b3cd9f135b1a2ef580574d32cf888dcb22c5c7a`
- [Amiri Quran](https://github.com/aliftype/amiri) · [SIL Open Font License 1.1](../Sources/MachariSuite/Assets/OFL.txt). Enregistrement limité au processus.

Le chargement vérifie ces empreintes, les numéros et les 6 236 entrées réparties sur 114 sourates. Ces contrôles préservent les fichiers téléchargés. Faire relire les passages prévus en conditions de projection, notamment les signes superposés et les groupes longs. Une relecture humaine exhaustive du rendu reste à faire.

## Architecture et limites de validation

La cible SwiftPM MachariSuite fournit le modèle, les contrôles, le rendu et les sorties. LiveTextApp est l’exécutable autonome. CueVideo réutilise la même cible via les panneaux ancrables. Le Program associe le texte au rendu SwiftUI et à la composition Metal. Une texture stable est réutilisée jusqu’au prochain changement. Les sorties ISO restent indépendantes. Le transport des commandes utilise le service HTTPS Multi-Operator local. Les postes web ne reçoivent pas les secrets du compte de diffusion.

La compilation `./build.sh` produit les deux applications macOS 14+. Python 3 des outils Apple est utilisé pour les tableaux et le service collaboratif. Le mode autonome ne dépend pas de Broadcast. Les sorties natives Windows et NDI pour Live Text, la synchronisation directe de Google Sheets, les préréglages audio automatisés et la connexion de deux moteurs natifs via un protocole dédié restent hors de cette version. Les API d’écran ne modifient pas les modes physiques de la dalle.

Contrôles reproductibles depuis la racine du dépôt, sur un poste de test hors production :

```sh
swift build
MACHARI_SUITE_CHECK=1 .build/debug/MachariLiveText
CUEVIDEO_STUDIO_CHECK=1 .build/debug/CueVideo
MACHARI_SOAK=180 CUEVIDEO_STUDIO_CHECK=1 .build/debug/CueVideo
python3 -B Tools/Production/check.py
node Tools/Production/browser-check.mjs
```

Le dernier scénario utilise Chrome et huit sessions locales. Le test d’endurance calcule une image de Program 720p avec texte à intervalles cibles de 40 ms et réactive le calque toutes les 125 images. Il ne couvre ni l’upload YouTube, ni une captation multicaméra physique en continu. Tester le réseau Ethernet, les écrans, les fichiers de la production et le niveau sonore avant une exploitation publique.
