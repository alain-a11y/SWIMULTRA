# SwimUltra — prototype natif watchOS 0.1

Première implémentation SwiftUI de la maquette `SwimUltra.html` fournie. App autonome pour Apple Watch, cible minimale watchOS 11, optimisée dans le code pour le format Ultra. Aucune dépendance externe, aucun compte utilisateur et aucun serveur applicatif.

**État de livraison : sources et projet Xcode préparés, contrôlés statiquement, mais pas compilés avec le SDK Apple ni testés sur une montre dans cet environnement. Ce projet est une base de développement, pas une version App Store validée.**

## Ouvrir sur ton Mac

1. Décompresse l’archive et ouvre **SwimUltra.xcodeproj**. Le fichier `Package.swift` sert aux tests du moteur, pas à lancer l’application.
2. Dans Xcode, sélectionne la cible **SwimUltra → Signing & Capabilities**. Choisis ton équipe Apple Developer et remplace `com.example.SwimUltra` par ton identifiant unique.
3. Vérifie les capacités **HealthKit**, **Background Modes / Workout processing** et **Shallow Depth and Pressure**. Les entitlements et descriptions d’usage sont déjà dans `Configuration/` ; le profil de signature de ton équipe doit aussi les autoriser. Le mode `underwater-depth` est déclaré dans le plist pour le capteur.
4. Sélectionne ta montre comme destination, puis lance avec **⌘R**. Utilise une version de Xcode qui prend en charge la version watchOS installée sur la montre. La cible minimale du code ne signifie pas qu’un ancien Xcode pourra déployer sur un watchOS plus récent.
5. Au premier lancement, ouvre **Réglages → Autorisations Santé** et autorise l’enregistrement des entraînements ainsi que les mesures souhaitées en lecture.
6. Sur la montre : **Réglages → Bouton Action → Exercice → App → SwimUltra**, puis choisis Bassin 25 m, Bassin 50 m ou Eau libre comme premier appui.

Si la signature refuse la capacité de profondeur, corrige le profil dans ton compte Apple Developer. Pour tester temporairement le reste de l’app, désactive le capteur dans l’app et retire uniquement l’entitlement de profondeur de la cible de test. N’annonce pas la température comme disponible dans cette configuration.

## Ce qui est codé

- Interface indigo, jaune fluorescent et cyan ; accents et fond configurables.
- Bassin 25/50 m et eau libre, décompte avant départ depuis l’écran, départ direct via Action.
- Séance HealthKit, distance, mouvements, fréquence cardiaque, moyenne/max et énergie actives reçues du système.
- Quatre pages de mesures, puis commandes Pause, Drill et Fin accessibles à la couronne.
- Programmes modifiables avec plusieurs blocs, échauffement et retour au calme. Repos fixe ou départ à intervalle, transitions et haptiques.
- Répétitions terminées explicitement par Action. Pas de fausse détection automatique fondée sur un chronomètre.
- Drills avec distance saisie, total local corrigé et exclusion des drills de l’allure.
- Température d’immersion et incertitude via Core Motion ; « — » sans mesure courante.
- Tracé GPS en eau libre, esquisse locale du parcours, enregistrement de la route dans Santé si autorisé.
- Résumé, ressenti, historique local, volume 7/30/365 jours et graphique des 7 derniers jours.
- Sauvegarde intermédiaire et branche de récupération de séance HealthKit après interruption.
- Rappel de durée personnel, sans formule de durée « sûre » selon la température.

## Commandes physiques corrigées

| Geste | Comportement implémenté |
|---|---|
| Premier appui Action | Démarre le mode configuré dans watchOS |
| Action sur les pages de mesures | Termine le segment ou la répétition ; pendant le repos, départ anticipé |
| Action + bouton latéral | Pause / reprise, via les intents Apple |
| Rotation de la couronne | Choisit une page ou une commande |
| Couronne jusqu’à Drill, puis Action | Commence un drill libre ou termine le drill en cours |
| Couronne pendant la saisie drill | Modifie la distance ; Action valide |
| Couronne jusqu’à Fin, puis Action | Ouvre une confirmation ; couronne pour choisir, Action pour valider |
| Maintien de la couronne | Commande système de désactivation du verrouillage eau |

Le bouton latéral seul, la pression sur la couronne et l’appui long sur Action ne sont pas réaffectés par l’app. L’appui long Action n’est donc pas utilisé pour le drill, contrairement à la maquette. Le geste double tap n’est pas implémenté dans cette version.

## Mesures et calculs

La distance et les mouvements proviennent de HealthKit. La distance du segment est la différence entre deux cumuls reçus. Elle peut donc être décalée si HealthKit publie des données après le marquage d’une répétition. Le temps de la répétition correspond au marquage manuel ; l’allure du segment reste une estimation. Le nombre de longueurs est déduit de la distance et de la longueur du bassin, pas d’un détecteur de virages développé ici.

La durée de séance exclut les pauses utilisateur et inclut les récupérations programmées. Le moteur utilise le temps écoulé HealthKit ; une pause ne consomme pas le repos. Un départ 1:40 avec une répétition de 1:23 donne 17 secondes de repos. Une répétition de 1:52 donne zéro repos. Il n’y a pas de repos automatique à la fin d’un bloc ; ajoute un bloc adapté si nécessaire.

Les distances saisies de drills remplacent leur distance mesurée **dans le total SwimUltra**. Elles ne sont pas ajoutées comme nouveaux échantillons HealthKit, ce qui évite un double comptage. Santé conserve le cumul mesuré par le système. La correction est aussi conservée dans les métadonnées de l’entraînement. Les limites liées à la latence des mesures aux frontières des drills doivent être évaluées au bassin.

Les mesures manquantes restent absentes. La dernière FC n’est plus présentée comme courante après 20 secondes sans échantillon. Une température n’est présentée comme courante que lorsque l’immersion est signalée et qu’elle date de moins de 120 secondes ; sinon la dernière valeur est explicitement étiquetée comme ancienne. Ce seuil est un choix d’affichage, pas une précision garantie du capteur. Il faut tester la disponibilité lors d’une nage en surface.

Le rappel de durée est désactivé par défaut. Lorsqu’il est activé avec une durée non nulle, il compte le temps depuis le départ, pauses comprises. Il ne mesure pas le temps réel d’immersion, ne détecte pas l’hypothermie et ne constitue pas un seuil de sécurité.

## À développer pour couvrir toute la maquette

Le détail est dans [FONCTIONS.md](docs/FONCTIONS.md). Restent notamment : identification fiable de la nage par longueur, SWOLF exact, zones FC/allure personnalisées et temps dans les zones, CSS 400/200, records par nage/distance/bassin, analyse de régularité et de dérive, écrans entièrement personnalisables, companion iPhone, synchronisation de programmes et complication hebdomadaire.

## Vérification

Sur le Mac, dans le dossier du projet :

```bash
bash Scripts/verify-on-mac.sh
```

Ce script exécute les **8 tests Swift du moteur**, puis compile la cible pour le simulateur watchOS sans signature. Pour lancer les tests seuls : `swift test`.

Les tests couvrent les départs à intervalle, les répétitions trop lentes, le repos fixe, les transitions de blocs, la correction drill, le gel du chronomètre pendant une pause, la sérialisation de l’état et les valeurs non finies à l’affichage. **Ils sont fournis mais n’ont pas été exécutés ici, car Swift et Xcode sont absents.**

Contrôles réalisés ici : analyse syntaxique des sources Swift par un parseur, décodage des plists et du manifeste de confidentialité, résolution des références du projet Xcode, lecture des signatures API Apple utilisées et intégrité de l’archive. Une analyse syntaxique ne remplace pas une compilation ni un contrôle de disponibilité des API par le SDK.

La recette sur appareil est dans [RECETTE.md](docs/RECETTE.md). Elle couvre les risques qui ne peuvent pas être tranchés sans watchOS : autorisations, démarrage, eau, boutons, arrière-plan, pertes de signal, fin de séance, récupération et enregistrement Santé.

## Stockage

Les programmes, résumés et points GPS restent dans le dossier Application Support de l’app sur la montre, en JSON écrit atomiquement avec protection des fichiers. Les réglages utilisent UserDefaults. L’application ne contient ni serveur ni outil d’analyse d’usage. La synchronisation de Santé est gérée par les réglages Apple de l’utilisateur. L’historique propre à SwimUltra n’est pas synchronisé et disparaît à la désinstallation ; cette version n’intègre pas encore d’export ou de sauvegarde iPhone.

## Sources vérifiées le 26 septembre 2026

- [Apple — Action button et App Intents](https://developer.apple.com/documentation/appintents/actionbuttonarticle)
- [Apple — PauseWorkoutIntent](https://developer.apple.com/documentation/appintents/pauseworkoutintent)
- [Apple — Acquisition des données d’immersion](https://developer.apple.com/documentation/coremotion/accessing-submersion-data)
- [Apple — CMWaterSubmersionManager](https://developer.apple.com/documentation/coremotion/cmwatersubmersionmanager)
- [Apple — Activer le verrouillage eau](https://developer.apple.com/documentation/watchkit/wkinterfacedevice/enablewaterlock())
- [Apple — Construire une application d’entraînement](https://developer.apple.com/documentation/healthkit/build-a-workout-app-for-apple-watch)
- [Apple — Récupérer une séance active](https://developer.apple.com/documentation/healthkit/hkhealthstore/recoveractiveworkoutsession(completion:))
- [Apple — Créer une route d’entraînement](https://developer.apple.com/documentation/healthkit/creating-a-workout-route)
- [Apple — Motifs d’accès aux API, dont UserDefaults](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)
- [Massey et Tipton — Pourquoi la règle d’une minute par degré n’est pas fiable](https://outdoorswimmer.com/featured/one-minute-per-degree-myth/)
- [University of Portsmouth — Référence de la publication de Massey et Tipton](https://researchportal.port.ac.uk/en/publications/myth-busting-should-you-stay-in-cold-water-for-one-minute-per-deg/)

La maquette originale est conservée dans `Reference/SwimUltra.html`.

## Complication « Km de la semaine » et accueil en pages (v0.2)

- Cible `SwimUltraWidget` (WidgetKit) : familles circulaire, coin, rectangulaire et inline.
- L'app publie le cumul lundi → dimanche dans l'App Group `group.com.example.SwimUltra` (`WeeklyStats.swift`) après chaque sauvegarde et à chaque retour au premier plan ; la timeline du widget se remet à zéro seule le lundi à 00:00.
- Un appui sur la complication ouvre `swimultra://weekly` → écran **Semaine** (total, séances, bouton **Démarrer** dans le mode par défaut des réglages).
- Avant de compiler sur montre réelle : renseigner `DEVELOPMENT_TEAM` sur les deux cibles et laisser Xcode créer l'App Group (capacité *App Groups*, même identifiant dans les deux `.entitlements`). Si tu changes le bundle id, change aussi l'identifiant du groupe dans les deux `.entitlements` et dans `WeeklyStats.appGroup`.
