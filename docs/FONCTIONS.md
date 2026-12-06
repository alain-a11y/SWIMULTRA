# Couverture de la maquette

« Codé » décrit la présence de l’implémentation. Cela ne signifie pas « validé sur montre » : aucune compilation Apple ni recette matérielle n’a été possible dans cet environnement.

| Fonction de SwimUltra.html | Livraison native 0.1 | Limite ou prochaine étape |
|---|---|---|
| 25 m / 50 m / eau libre | Codé | Recette HealthKit sur Ultra |
| Indigo / jaune / cyan | Codé | Vérifier lisibilité et tailles sur écran réel ; SF natif remplace Barlow |
| Décompte | Codé, 3 s depuis l’interface | Action démarre directement |
| Water Lock | Appel natif codé | Recette matérielle indispensable |
| Bouton Action | StartWorkoutIntent + action contextuelle | Configuration manuelle dans les réglages système |
| Pause/reprise | PauseWorkoutIntent et ResumeWorkoutIntent | Combinaison Action + latéral |
| Action long pour drill | Remplacé | Choix à la couronne, puis Action |
| Couronne pour changer de page | Rotation codée | Pression et maintien restent système |
| Double tap | À faire | Définir une action primaire compatible et tester |
| Distance / durée / FC / calories | Acquisition HealthKit codée | Pas de valeur fictive en l’absence de mesure |
| Distance/temps de segment | Codé | Marquage manuel ; distance sujette à latence |
| Détection nage / repos (0.3) | Codé : longueurs HealthKit `.lap` en bassin, progression de distance en eau libre (repos après 45 s sans progression) | Allure /100 m sur le temps de nage réel ; latence des longueurs à mesurer sur montre |
| Exercices exo / total (0.3) | Codé : Action = fin d’exercice en libre ; page « Exo suivant » saute la fin d’un bloc du programme | Totaux exo, nage, repos, allure exo / moyenne |
| Séries répétées | Codé | Fin de rép. explicite, jamais simulée à 85 s |
| Repos fixe / départ à intervalle | Codé | Pas de repos après le dernier élément d’un bloc |
| Haptiques 10/3/2/1 s et départ | Codé | Vérifier ponctualité en arrière-plan et perception dans l’eau |
| Warmup / cooldown / blocs drill | Codé | Programmes locaux modifiables |
| Distance drill saisie | Codé ; drill possible à tout moment, y compris pendant un programme (0.3) | Correction locale visible ; Santé conserve son cumul |
| Nage détectée | Codé (0.3) : style par longueur, style dominant par segment | Valider la remontée du style sur montre |
| SWOLF / cycles par minute | À faire | Ne pas dériver un faux SWOLF d’un simple cumul |
| FC moyenne / maximale | Codé | Statistiques HealthKit de la séance |
| Zones FC / CSS / allure | À faire | Réglages individuels, historique des échantillons et tests |
| Température de l’eau | Capteur d’immersion codé | Nécessite capacité/profile ; pas de température ambiante |
| Température minimale | Codé | Minimum des mesures reçues, avec incertitude du capteur |
| Navigation GPS / cap | Route et vitesse GPS codées | Pas de guidage ni cap de boussole dans cette version |
| Règle « 1 min/°C » | Supprimée | Rappel personnel sans promesse de sécurité |
| Réchauffement / contacts urgence | Non implémenté | Aucun protocole médical ni mécanisme SOS automatique |
| Résumé et ressenti | Codé | Sauvegarde locale et retour des erreurs Santé |
| Historique | Codé | Séances SwimUltra de cette montre seulement |
| Volume semaine/mois/saison | 7/30/365 jours glissants | Pas de calendrier de saison personnalisé |
| Records par nage et distance | À faire | La séance la plus longue affichée n’est pas un record par distance |
| CV, dérive FC/fréquence/SWOLF | À faire | Nécessite données segmentées fiables |
| Écrans/champs personnalisables | Partiel | Accent et fond ; pages fixes |
| Reprise après interruption | Branche HealthKit + checkpoint codée | Tester interruption, absence de checkpoint et arrêt forcé |
| Companion iPhone / widgets | À faire | Pas de synchronisation ni complication dans 0.1 |

## Ordre de développement proposé

1. Compiler et corriger contre le SDK correspondant à la montre ; valider HealthKit, Action, verrouillage et capteur.
2. Tester une séance courte de référence au bassin avec chronométrage et distance connus. Quantifier les délais de remontée des distances aux frontières de répétitions et drills.
3. Ajouter l’analyse par longueur, nage et SWOLF uniquement après avoir validé les échantillons disponibles.
4. Construire la configuration et l’analyse étendue sur iPhone, puis les complications et synchronisations.
