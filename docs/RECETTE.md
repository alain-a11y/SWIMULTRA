# Recette Mac et Apple Watch Ultra

À exécuter avant de considérer l’app utilisable pour une séance réelle. Les cases sont volontairement ouvertes : ces tests n’ont pas été réalisés ici.

## Compilation

- [ ] Ouvrir le `.xcodeproj` dans un Xcode compatible avec la montre.
- [ ] Exécuter `bash Scripts/verify-on-mac.sh` : les huit tests passent et la cible watchOS compile.
- [ ] Valider la signature HealthKit et Shallow Depth and Pressure sur l’équipe choisie.
- [ ] Lancer sur une Ultra et vérifier absence de texte tronqué à la taille standard et avec un texte agrandi.

## Autorisations et données absentes

- [ ] Premier lancement : l’app demande Santé ; un refus d’enregistrement empêche le départ avec un message.
- [ ] Refus lecture FC : afficher « — », sans FC inventée ni zéro interprété comme mesure.
- [ ] Refus GPS : démarrer la séance, afficher le statut non autorisé, enregistrer sans route.
- [ ] Température désactivée ou entitlement absent : la séance continue et le capteur affiche un statut explicite.
- [ ] Aucun appel réseau propre à SwimUltra.

## Commandes et séances

- [ ] Depuis l’interface : compte 3,2,1 puis démarre ; Annuler annule réellement.
- [ ] Action depuis le cadran démarre le mode choisi, après les autorisations initiales.
- [ ] En séance : Action crée un segment ; aucun nouveau départ concurrent.
- [ ] Action + latéral met en pause/reprend sans terminer.
- [ ] Avec Water Lock : rotation de la couronne change les pages et sélectionne les commandes.
- [ ] Fin exige deux validations et permet de revenir sans perdre la séance.
- [ ] Verrouiller/déverrouiller la montre ne fait pas perdre l’entraînement.

## Séries et drills

- [ ] Échauffement, série principale et retour au calme s’enchaînent dans l’ordre.
- [ ] 100 m en 1:23 / départ 1:40 : 17 secondes de repos.
- [ ] Répétition plus lente que l’intervalle : nouveau départ sans compteur négatif.
- [ ] Repos fixe 20 s : 20 s indépendamment de la durée nagée.
- [ ] Pause au milieu du repos : pas de consommation du repos pendant la pause.
- [ ] Fin de programme : aucun neuvième départ pour un 8×100.
- [ ] Drill : le total est corrigé, pas doublé ; son allure est absente.
- [ ] Confirmation immédiate de drill juste après l’action de pause : reprise correcte.
- [ ] Réception tardive de distance : comparer cumul global, segments et drills à un comptage externe.

## Eau, GPS, arrière-plan

- [ ] Immersion détectée : température et incertitude ; hors immersion : valeur non présentée comme actuelle.
- [ ] Nage en surface : mesurer les interruptions de disponibilité du capteur.
- [ ] En bassin : absence de collecte GPS propre à l’app.
- [ ] En eau libre : points GPS autorisés, filtrage et route HealthKit ; tester perte/reprise du signal.
- [ ] Écran baissé et app en arrière-plan : chronométrage continu et ponctualité des haptiques.
- [ ] Rappel de durée : reste désactivé à zéro et compte les pauses quand une durée est définie.
- [ ] Mesurer consommation batterie et performances lors d’une longue séance.

## Fin et récupération

- [ ] La séance apparaît une seule fois dans l’historique, Santé et Forme.
- [ ] La distance finale inclut les dernières mesures livrées avant la fin de collecte.
- [ ] Une erreur Santé conserve le résumé local et est visible ; aucune fausse confirmation.
- [ ] Une erreur locale laisse le résumé et permet une nouvelle tentative.
- [ ] Interruption système pendant la nage ou le repos : tester `handleActiveWorkoutRecovery` et la reprise du bon bloc.
- [ ] Interruption pendant la finalisation : vérifier le checkpoint et l’état d’enregistrement dans Santé.
- [ ] Le ressenti persiste après relance.

Les minuteurs/haptiques, l’affichage de température et la récupération doivent être évalués sur une vraie montre. Le simulateur ne valide ni les capteurs d’immersion ni les gestes physiques.
