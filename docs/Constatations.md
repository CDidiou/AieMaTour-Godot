# Audit technique — AieMaTour-Godot (chantier V4.0)

**Date de l'audit initial :** 23 décembre 2026  
**Dernière mise à jour :** 24 décembre 2026  
**Dépôt audité :** https://github.com/CDidiou/AieMaTour-Godot  
**Branche :** `main`  
**Référence serveur :** dépôt `CDidiou/aiematour`, tag `v3.0`  
**Nature de l'audit :** revue statique, validation Godot 4.8 headless, test réseau solo réussi contre Python V3.0 et ajout de tests de reconnexion/resynchronisation et d'états de fin de partie en cours d'exécution CI. Aucun test Android n'a encore été réalisé.

## 1. Synthèse exécutive

Le dépôt Godot contient davantage qu'une simple preuve de connexion : il comporte déjà un premier parcours solo, un client WebSocket, un mécanisme de reprise, un écran de partie, un rendu du terrain, le décodage de snapshots, une interpolation de soldats et l'envoi d'actions de pose.

Il reste toutefois un **prototype de début V4.0**, et non un portage fonctionnel du client Pygame. Le duel n'est pas implémenté dans l'interface actuelle, les réactions et plusieurs événements ne sont pas traités. Une première exécution automatisée confirme désormais que Godot 4.8 importe le projet et lance la scène principale en mode headless ; cela ne valide pas encore le parcours de jeu ni les échanges avec le serveur.

### Verdict par domaine

| Domaine | État constaté dans le code | Validation |
|---|---|---|
| Projet Godot importable | `project.godot` présent ; import headless réussi sous Godot 4.8 ; référence d’icône à contrôler séparément | Validé par CI (import) |
| Menu principal | Partiel : entrée solo active, duel/cartes/réglages désactivés | Non exécuté |
| Connexion WebSocket | Implémentée | Testée en CI contre Python V3.0 (solo) |
| Handshake VP1.0 / authentification | Implémentés ; authentification validée contre Python V3.0 | Validé sur scénario CI solo |
| Parcours salon solo | Création, prêt, partie, action, fin et rejeu exercés | Validé sur scénario CI solo |
| Connexion à un serveur duel | Transport générique possible, parcours duel absent | Non implémenté côté interface |
| Début de partie / snapshots | Début et snapshots reçus, soldat posé vérifié dans snapshot | Validé sur scénario CI solo |
| Terrain / tours / soldats / projectiles | Rendu présent | Non testé |
| Interpolation | Interpolation des positions des soldats présente | Non testée |
| Action de pose | Pose de Ninja acceptée et visible dans snapshot | Validé sur scénario CI solo |
| Réactions | Non traitées par le client de jeu | À faire |
| Reconnexion | Coupure WebSocket volontaire, reprise du jeton et resync testées | Validé sur CI solo #6 ; snapshot post-reprise reçu |
| Android | Adaptations mobiles dans le projet ; aucun `export_presets.cfg` dans le dépôt | Non testé ; pas de preset d'export ni d'essai appareil |
| Tests automatisés Godot | Intégration réseau, reconnexion/resync et états UI de fin de partie | Premier parcours réseau validé ; extension en cours CI #6 |
| CI Godot | Workflow headless actif ; import et lancement de la scène principale réussis | Validé sur un run GitHub Actions |

**Conclusion :** le parcours réseau solo de base, la reprise après coupure et le traitement client des trois issues de partie sont validés en CI. G2 reste partiellement validée tant que les fins de partie issues d'une simulation réelle, les erreurs réseau, les essais interactifs et Android ne sont pas confirmés.

## 2. Périmètre et méthode

Le dépôt `AieMaTour-Godot` observé sur `main` contient 83 entrées versionnées :
- `README.md` ;
- deux scènes (`Main.tscn`, `Lobby.tscn`) ;
- six scripts GDScript (`main.gd`, `lobby.gd`, `network/api_client.gd`, `game/assets.gd`, `game/board.gd`, `game/game_view.gd`) ;
- les contrats JSON et leurs exemples ;
- les images du terrain, des six personnages et de la tour.

Le tag Python `v3.0` existe. Il pointe sur le commit `320b024ee5283d2f67840cd8ec970963b97608bf` et porte le message « Client pur : solo et duel rejoignent un serveur indépendant. Menu en écrans Pygame-ce. ». Cet audit traite donc V3.0 comme le socle serveur/client de référence pour V4.0.

Méthode : les fichiers ont été lus depuis GitHub ; le projet a ensuite été importé avec Godot 4.8 headless et un scénario réseau automatisé a été exécuté contre le serveur Python au tag `v3.0`. Les constats de code non couverts par ce scénario restent des observations statiques, et non des comportements tous validés.

## 3. Constatations détaillées

### 3.1 Configuration du projet Godot — premier jalon désormais présent

Le dépôt contient maintenant un fichier `project.godot` (commit observé : `7d457615a3361566e291fa089601a0a21ce0d8fa`). Le blocage documentaire précédent — absence du fichier de projet — est donc levé.

La configuration lue contient notamment :
- `config_version=5` ;
- nom du projet : `AieMaTour-Godot` ;
- scène principale : `uid://sqh42mciy1rd` ;
- caractéristiques déclarées : Godot `4.8` et `Mobile` ;
- viewport de base : 480 × 800 ;
- étirement `canvas_items` avec aspect `expand` ;
- méthode de rendu `mobile`.

La scène `scenes/Main.tscn` porte bien l'UID `uid://sqh42mciy1rd`. Son script est référencé sous `res://scripts/main.gd`, et ce chemin existe dans le dépôt. Le parcours du bouton « Jouer (solo) » pointe vers `res://scenes/lobby/Lobby.tscn`, qui existe également. Les chemins principaux déclarés dans le projet et les scènes sont donc cohérents à la lecture des fichiers.

**Point à corriger :** `project.godot` référence `res://icon.svg` comme icône de projet, mais aucun fichier `icon.svg` n'apparaît dans l'arborescence versionnée observée. Ajouter cette ressource ou retirer/corriger la référence. Ce point ne permet pas, à lui seul, de conclure que le lancement du jeu est bloqué ; il peut en revanche produire une ressource manquante dans l'éditeur.

La configuration mentionne également le moteur physique Jolt et le pilote Windows D3D12. Ces paramètres n'ont pas été validés sur les plateformes cibles. Le projet est un jeu 2D ; il faudra vérifier que ces choix sont nécessaires et compatibles avec les environnements de développement et d'export retenus.

**Ce que cette modification permet de conclure :**
- le dépôt possède désormais le fichier de configuration requis par Godot ;
- une scène principale est déclarée et son UID correspond à `Main.tscn` ;
- les chemins statiques du menu vers le script et la scène Lobby existent.

**Validation désormais obtenue :** le workflow GitHub Actions a importé le projet avec Godot 4.8 et lancé la scène principale en mode headless sans échec.

**Ce que cette validation ne permet pas encore de conclure :**
- que tous les chemins et ressources non bloquants sont exempts d'avertissements ;
- que le parcours solo fonctionne à l'exécution ;
- que la connexion WebSocket, les snapshots et les actions fonctionnent avec le serveur Python ;
- que le client fonctionne sur Android ou sur appareil physique.

**Actions restantes :**
1. Vérifier la référence à `res://icon.svg` et ajouter la ressource ou corriger la configuration si nécessaire.
2. Tester interactivement le menu et le bouton « Jouer (solo) » dans l'éditeur Godot.
3. Conserver le workflow headless comme contrôle de non-régression et compléter ultérieurement par des tests automatisés GDScript.

### 3.2 Menu et navigation

`scenes/Main.tscn` et `scripts/main.gd` fournissent un menu principal. Le bouton « Jouer (solo) » ouvre `Lobby.tscn`. Le bouton Duel, Cartes et Réglages sont désactivés dans la scène.

`Lobby.tscn` propose un formulaire pseudo/adresse/port/difficulté et un bouton de connexion. Il s'agit actuellement d'un parcours solo : après authentification, `lobby.gd` envoie systématiquement `creer_salon` avec `mode: solo`.

**État :** menu prototype présent ; le choix du mode duel n'existe pas encore dans l'interface et aucune navigation de salons duel n'est réalisée.

**Action :** conserver le parcours solo actuel pour stabiliser G2 ; ne pas activer le bouton Duel avant d'avoir conçu et testé création/liste/jonction d'un salon.

### 3.3 Transport WebSocket et handshake

`ApiClient` est isolé dans `scripts/network/api_client.gd`. Il :
- ouvre une connexion avec `WebSocketPeer` ;
- envoie `hello` une fois la socket ouverte ;
- attend `welcome` ;
- envoie `connexion` ;
- traite `connecte` ;
- expose des signaux pour l'authentification, les erreurs, les messages et la reprise.

La séparation transport / interface est saine pour le prototype : `ApiClient` ne porte pas les règles métier.

#### Écart de contrat confirmé : `version_contrat`

Le client fait ceci dans `_handle_welcome()` :

```gdscript
if int(payload.get("version_contrat", -1)) != _get_local_contract_version():
    contract_warning = "ATTENTION : versions de contrat différentes"
```

Or, dans le code Python du tag `v3.0`, `WelcomePayload` contient `version_serveur`, `version_acceptee` et `triche_autorisee`, mais **pas `version_contrat`**. Le serveur `websocket_server.py` envoie précisément ces champs, sans `version_contrat`.

Conséquence : avec le serveur V3.0 de référence, `payload.get("version_contrat", -1)` vaut `-1`, alors que `constantes.json` local annonce `1`. Le client affiche donc à tort un avertissement de différence de contrat à chaque connexion.

Le fichier d'exemple Godot `contracts/examples/serveur/welcome.json` ajoute lui aussi `version_contrat: 1`, champ qui n'appartient pas au modèle strict Python V3.0. Cet exemple ne correspond donc pas au message réellement émis par le serveur de référence.

**Action recommandée :** puisque V4.0 doit réutiliser le protocole V3.0 inchangé, retirer le contrôle `version_contrat` du handshake et aligner `welcome.json` sur le vrai `WelcomePayload`. Si une version distincte du contrat doit être négociée plus tard, ce sera une évolution de protocole explicite, pas un champ supposé côté client.

#### Robustesse du décodage

`_handle_message()` vérifie que le JSON racine est un dictionnaire, mais ne valide pas explicitement :
- `version_protocole` ;
- la présence et le type de `payload` ;
- la cohérence du type de message ;
- l'ordre/les doublons de `seq`.

Le serveur Python valide strictement les messages entrants, mais le client devrait au minimum rejeter proprement les messages serveur mal formés plutôt que risquer une erreur de typage sur `payload: Dictionary`.

**Action :** ajouter une validation d'enveloppe côté client, avec erreurs contrôlées et tests sur messages invalides.

### 3.4 Codes de fermeture et reprise

Le client contient déjà une logique de reprise :
- fenêtre de 60 secondes ;
- tentative toutes les 2 secondes ;
- reconnexion avec `jeton_reprise` ;
- signal `connection_resumed` ;
- demande de `resync_request` depuis `lobby.gd` lorsque la partie est connue.

C'est une fonctionnalité **implémentée dans le code**, mais non démontrée par un essai d'exécution dans cet audit.

Un écart précis existe dans la gestion des codes de fermeture :
- le serveur V3.0 ferme en `1002` pour message invalide ou version de protocole incompatible ;
- il ferme en `1008` pour jeton de reprise invalide ;
- il utilise `4001` lorsqu'une connexion est remplacée par une reprise de session.

Le client traite `1008` et `4001` comme définitifs, mais ne traite pas `1002` comme définitif. Si un jeton existe, un `1002` tombe donc dans le chemin de reprise et peut déclencher des tentatives inutiles jusqu'à expiration des 60 secondes.

Par ailleurs, `constantes.json` documente `1002` et `1008`, mais pas le code privé `4001` pourtant utilisé par le serveur et reconnu par le client.

**Actions :**
1. Traiter `1002`, `1008` et `4001` conformément au serveur.
2. Ajouter `4001` à la documentation locale du contrat de transport, ou centraliser ces codes dans une source commune documentée.
3. Tester perte réseau, reprise réussie, jeton expiré, version incompatible et connexion remplacée.

### 3.5 Parcours solo et salons

`lobby.gd` implémente déjà une séquence solo :
1. validation du pseudo, de l'adresse et du port ;
2. connexion ;
3. authentification ;
4. création d'un salon solo ;
5. réception de `salon` ;
6. envoi de `pret` ;
7. réception de `debut_partie` ;
8. retour au salon et possibilité de rejouer.

Les préférences sont enregistrées dans `user://client.cfg`. Le port par défaut est 8766 sur desktop et 8765 sur mobile ; sur mobile, l'adresse n'est pas préremplie.

Le serveur V3.0 accepte bien la capacité par défaut de deux places. Le client omet `capacite_max`, ce qui utilise la valeur par défaut 2. En revanche, l'exemple `creer_salon_solo.json` du dépôt Godot indique `capacite_max: 1`, alors que le serveur V3.0 refuse toute valeur différente de 2 (`capacite_non_supportee`). L'exemple est donc incorrect pour le serveur actuel, même si le code du client, lui, omet ce champ et n'est pas concerné.

**Actions :**
- corriger l'exemple `creer_salon_solo.json` (ou documenter qu'il ne représente pas un message accepté par V3.0) ;
- tester le cycle solo complet, y compris rejouer et quitter ;
- ensuite seulement, développer les opérations de salon duel.

#### Défaut de résultat en cas d'égalité

Dans `_on_finished()`, `_partie_id` est vidé uniquement dans le bloc `if not egalite`. En cas d'égalité, l'identifiant reste renseigné. Lorsque le message `salon` suivant arrive, `_on_salon()` détecte alors une ancienne partie et remplace le résultat affiché par « Partie terminée ».

**Action :** vider `_partie_id` quelle que soit l'issue de la partie, puis tester victoire, défaite et égalité avec retour au salon et rejeu.

### 3.6 Réception de partie et snapshots

`lobby.gd` traite `debut_partie`, `snapshot`, `action_result`, `partie_finished`, `refus` et `salon`.

`game_view.gd` :
- initialise le terrain avec le camp et la portée des tours ;
- construit les cartes de personnages à partir du catalogue reçu ;
- met à jour l'énergie à chaque snapshot ;
- affiche les refus d'action.

`board.gd` :
- lit la géométrie depuis `constantes.json` ;
- reçoit et tamponne les snapshots ;
- conserve jusqu'à 32 snapshots ;
- réinitialise le tampon si le tick recule ou si l'écart dépasse 4 ticks ;
- reconstruit le rendu des tours, soldats et tirs depuis l'état reçu.

**État :** première chaîne de traitement de l'état de jeu présente ; aucun essai réel ou test de reconstruction isolée n'a été exécuté dans cet audit.

Points à vérifier :
- snapshot reçu au milieu d'une partie, sans `debut_partie` antérieur ;
- resynchronisation après reprise ;
- snapshot retardé, doublon de tick, saut de ticks et état de fin ;
- comportement lorsque des soldats apparaissent/disparaissent entre deux snapshots.

### 3.7 Terrain, camps et interpolation

Le terrain est dessiné dans un repère logique 432 × 576. Les dimensions, zones de pose et rivière sont lues depuis `constantes.json`.

Le camp B est retourné de 180° par `_turn()`. La transformation est involutive et est appliquée à l'affichage comme au clic. La zone de pose dessinée reste en bas de l'écran pour le joueur local.

L'interpolation est déjà amorcée :
- retard cible de 2 ticks ;
- correction de dérive ;
- pas d'extrapolation ;
- interpolation linéaire de la position des soldats entre deux snapshots.

Les tours ne sont pas interpolées. Les tirs sont dessinés comme segments départ-arrivée, sans animation temporelle. Les apparitions/disparitions d'entités sont instantanées.

**État :** rendu et interpolation partielle implémentés ; pas de validation visuelle des deux camps, des limites, du redimensionnement ou de la fluidité.

### 3.8 Actions et événements

La sélection d'un personnage, la vérification locale de la zone de pose et l'envoi de `action` sont présents. L'identifiant `action_id` est généré localement. Les refus serveur sont affichés.

Le résultat `accepted` est ignoré ; seul `rejected` est affiché. Il n'y a pas de suivi visuel d'action en attente ou de confirmation d'application.

Le traitement des réactions est absent :
- aucun cas `game_event` dans `lobby.gd` ;
- aucune commande `reaction` depuis l'interface ;
- aucune ressource emoji dans le dépôt Godot ;
- aucune présentation du pseudo et de la réaction reçue.

**Actions :**
1. valider l'action de pose sur serveur réel ;
2. distinguer commande envoyée, acceptée/refusée et état effectivement visible dans le snapshot ;
3. implémenter `game_event` et les réactions dans une tâche séparée ;
4. vérifier abandon, fin de partie et rejouer.

### 3.9 Ressources graphiques

Présentes dans le dépôt Godot :
- terrain ;
- six images de personnages ;
- image de tour ;
- fichiers `.import` associés ;
- `constantes.json` ;
- `ressources.json`.

`assets.gd` charge les six personnages par leur nom de protocole, la tour et le terrain. Les noms du catalogue correspondent aux images présentes.

Absents du dépôt Godot observé :
- images de réactions ;
- polices ;
- sons et musiques ;
- thèmes séparés.

Ces absences ne bloquent pas le prototype de connexion et de rendu de base, mais elles devront être arbitrées dans le véritable portage fonctionnel G4 : reprendre, remplacer ou ne pas porter chaque ressource.

### 3.10 Android et multiplateforme

Le code adapte la disposition portrait/paysage dans `game_view.gd` et propose des valeurs de connexion par défaut différentes sur mobile. Le terrain utilise un `Control` redimensionnable.

En revanche :
- la configuration `project.godot` est désormais versionnée, mais aucun preset d'export Android n'est présent ;
- aucun preset d'export Android n'est présent ;
- aucune gestion tactile explicite (`InputEventScreenTouch`) n'apparaît dans `board.gd` ;
- aucun test Android n'est fourni ;
- le comportement en arrière-plan et la reprise réseau mobile ne sont pas validés.

**État :** quelques dispositions préparatoires ; aucune validation Android.

### 3.11 Tests et intégration continue

Le dépôt contient maintenant `tests/integration/solo_server.gd`, exécuté par `.github/workflows/godot-solo-integration.yml`. Le premier run a réussi : il démarre le serveur Python V3.0, connecte le client Godot, authentifie le joueur, crée un salon, démarre une partie, reçoit les snapshots, fait accepter une pose de Ninja, vérifie sa présence dans un snapshot, abandonne la partie, reçoit `partie_finished`, revient au salon et démarre une seconde partie avec un nouvel identifiant.

Ce test valide un parcours réseau solo automatisé, mais il n'exerce pas l'interface graphique réelle, une partie menée jusqu'à une victoire/défaite normale, la reconnexion après coupure réseau, le duel, ni Android.

**Action :** ajouter des tests GDScript unitaires et des tests ciblés de contrat/décodage, puis étendre l'intégration aux erreurs et à la reprise réseau.

## 4. Écarts documentaires

Le README Godot présente encore le projet comme « le portage du client historique développé avec Python et Pygame ». Cette formulation est prématurée au regard du code actuel et du cadrage V4.0 confirmé : le dépôt est un prototype technique en début de V4.0.

Le README annonce aussi un dossier `autoload/` qui n'existe pas dans le dépôt public observé.

Le dépôt Python au tag `v3.0` contient bien le tag de version, mais le `docs/development/status.md` inclus dans ce tag décrit encore V3 comme « en cours ». La roadmap de ce même état présente V4 comme une intention ultérieure. Le tag constitue la référence de livraison retenue par le porteur ; les documents de suivi n'ont simplement pas été entièrement actualisés pour refléter la clôture et l'ouverture du chantier V4.0.

**Action documentaire :**
- README Godot : remplacer « portage du client historique » par « prototype technique du futur client Godot V4.0 » ;
- préciser G2 comme phase actuelle ;
- distinguer fonctionnalités présentes et fonctionnalités testées ;
- mettre à jour le statut/roadmap Python pour indiquer V3.0 close par le tag `v3.0` et V4.0 ouvert, sans modifier le contenu historique du tag.

## 5. Priorités de correction et de validation

### P0 — rendre le dépôt exploitable

1. Corriger la référence à `res://icon.svg` (ajouter le fichier ou retirer la référence).
2. Ouvrir un clone propre dans Godot 4.8, importer les ressources et lancer `Main.tscn`.
3. Ajouter une vérification headless Godot en CI.
4. Corriger la documentation du README sur l'état de prototype et l'arborescence.

### P1 — fiabiliser le contrat et le réseau

4. Retirer ou redéfinir proprement `version_contrat` : le serveur V3.0 ne l'envoie pas.
5. Corriger `welcome.json` pour correspondre au schéma strict V3.0.
6. Corriger la gestion du code de fermeture `1002` et documenter `4001`.
7. Valider les enveloppes JSON côté client et gérer les erreurs sans plantage.
8. Corriger l'exemple solo qui annonce `capacite_max: 1`.

### P2 — compléter la validation G2 en solo

9. **Acquis en CI :** démarrer le serveur Python V3.0 et connecter le client Godot.
10. **Acquis en CI :** authentification, création de salon, `pret`, `debut_partie`, snapshots, pose acceptée et vérification de l'unité dans l'état serveur.
11. **Acquis en CI :** abandon, `partie_finished`, retour au salon et rejeu avec un nouvel identifiant de partie.
12. Corriger le résultat en cas d'égalité.
13. Tester reconnexion, resynchronisation, erreurs de protocole et fins de partie normales.
14. Ajouter des assertions sur les champs et états reçus, et conserver les logs comme artefact en cas d'échec.

### P3 — étendre le prototype vers G3

14. Valider les deux camps et les transformations.
15. Valider interpolation et redimensionnement.
16. Traiter les réactions et événements de jeu.
17. Construire le parcours duel : créer/lister/rejoindre un salon et jouer à deux clients.

### P4 — préparer G4/G5

18. Inventorier les écrans et fonctionnalités Pygame à reprendre.
19. Définir le périmètre fonctionnel du client V4.0.
20. Ajouter les contrôles tactiles, les exports Android et les essais sur appareils physiques.

## 6. Statut révisé des phases

| Phase | Statut après audit |
|---|---|
| G0 — socle V3.0 et cadrage V4.0 | Acquis selon le cadrage du porteur |
| G1 — contrats et spécifications | Partiellement matérialisée ; écarts de contrat à corriger |
| G2 — prototype technique Godot | En cours ; plusieurs briques réseau et solo présentes |
| G3 — prototype de jeu jouable | Amorçé par le rendu/snapshot/action, mais pas validé |
| G4 — véritable portage fonctionnel Pygame → Godot | Pas commencé comme phase structurée |
| G5 — adaptation Android | Préparation limitée, non validée |
| G6 — packaging et bascule | Non commencé |

## 7. Fichiers audités et liens

### Dépôt Godot
- [Arborescence `main`](https://github.com/CDidiou/AieMaTour-Godot/tree/main)
- [README](https://github.com/CDidiou/AieMaTour-Godot/blob/main/README.md)
- [Main.tscn](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scenes/Main.tscn)
- [Lobby.tscn](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scenes/lobby/Lobby.tscn)
- [main.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/main.gd)
- [lobby.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/lobby.gd)
- [api_client.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/network/api_client.gd)
- [assets.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/game/assets.gd)
- [board.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/game/board.gd)
- [game_view.gd](https://github.com/CDidiou/AieMaTour-Godot/blob/main/scripts/game/game_view.gd)
- [constantes.json](https://github.com/CDidiou/AieMaTour-Godot/blob/main/contracts/constantes.json)
- [ressources.json](https://github.com/CDidiou/AieMaTour-Godot/blob/main/contracts/ressources.json)
- [exemples de messages](https://github.com/CDidiou/AieMaTour-Godot/tree/main/contracts/examples)

### Serveur Python de référence
- [Tag V3.0](https://github.com/CDidiou/aiematour/tree/v3.0)
- [Modèles VP1.0](https://github.com/CDidiou/aiematour/blob/v3.0/src/aiematour/common/messages.py)
- [Codec VP1.0](https://github.com/CDidiou/aiematour/blob/v3.0/src/aiematour/common/protocol.py)
- [Terrain](https://github.com/CDidiou/aiematour/blob/v3.0/src/aiematour/common/terrain.py)
- [Serveur WebSocket](https://github.com/CDidiou/aiematour/blob/v3.0/src/aiematour/server/websocket_server.py)
- [Gestion des salons](https://github.com/CDidiou/aiematour/blob/v3.0/src/aiematour/server/lobby_manager.py)

## 8. Vérification automatisée Godot — premier run réussi

Le workflow GitHub Actions `.github/workflows/godot-headless.yml` a été exécuté avec succès.

- **Run :** [51390024033](https://github.com/CDidiou/AieMaTour-Godot/actions/runs/51390024033)
- **Commit testé :** `fd6250ff5bcaf1a4349d0422a131fd57c13d6224` sur `main`
- **Job :** `import-and-launch`
- **Version détectée :** `4.8.stable.official.6b1d9928d`
- **Résultat global :** `completed / success`
- **Durée observée :** environ 21 secondes.

Les étapes suivantes ont toutes réussi :
1. checkout du dépôt ;
2. installation de Godot 4.8 ;
3. affichage de la version ;
4. import du projet avec `godot --headless --editor --path . --quit` ;
5. lancement de la scène principale avec `godot --headless --path . --quit-after 5`.

Les logs confirment l'import du système de fichiers, l'enregistrement des classes, le scan des actions et le réimport des ressources graphiques. Au lancement, la console affiche : `AieMaTour V4 - Menu principal chargé`.

**Portée exacte du résultat :** cette exécution valide le checkout, l'import du projet et le démarrage headless de la scène principale avec Godot 4.8. Elle ne valide pas le parcours solo interactif, l'authentification, les échanges WebSocket avec le serveur Python V3.0, les snapshots, les actions en partie, le duel, ni l'export ou l'exécution Android.

**Observation non bloquante :** le workflow utilise `actions/checkout@v4`. Les logs signalent que cette version cible Node.js 20, désormais déprécié par le runner GitHub qui bascule vers Node.js 24. Prévoir une mise à jour de l'action checkout vers une version récente compatible.

**Prochain jalon :** lancer un test d'intégration réel du parcours solo Godot ↔ serveur Python V3.0 et consigner les étapes, versions, logs et résultats.
---

**Conclusion finale (mise à jour après le combat réel accéléré) :** le projet Godot importe et démarre sous Godot 4.8 headless. Le parcours réseau solo, le rejeu, la reprise/resynchronisation et le traitement UI des trois issues passent en CI. Un combat accéléré par les règles de test a également été joué par ticks normaux : le Golem se déplace et détruit la tour adverse, le serveur détecte la victoire normale et transmet `partie_finished` au client Godot. Ce jalon moteur → serveur → client est validé. Les règles standard/IA, la défaite normale du client, le duel, les erreurs réseau exhaustives, les essais interactifs et Android restent à valider. G2 n'est pas encore entièrement close.


## 9. Intégration réseau solo Godot ↔ Python V3.0 — premier run réussi

Le workflow `.github/workflows/godot-solo-integration.yml` a exécuté avec succès le scénario `tests/integration/solo_server.gd`.

- **Run GitHub Actions :** [51391166276](https://github.com/CDidiou/AieMaTour-Godot/actions/runs/51391166276)
- **Job :** `solo-network-integration`
- **Commit Godot testé :** `aa6f805c6e10e9cd3b5468aadcf83e4133d28f26`
- **Serveur Python :** dépôt `CDidiou/aiematour`, tag `v3.0`, commit résolu `320b024ee5283d2f67840cd8ec970963b97608bf`
- **Environnement :** Godot `4.8.stable.official.6b1d9928d`, Python `3.13.18`, runner Ubuntu 26.04
- **Résultat :** `completed / success`, job réussi en environ 27 secondes.

### Séquence effectivement observée dans les logs

1. Le client Godot se connecte à `ws://127.0.0.1:8766`.
2. Authentification réussie sous le pseudo `Godot-CI`.
3. Salon solo créé et commande `pret` envoyée.
4. Réception de `debut_partie` avec camp A et un `partie_id`.
5. Réception d'un snapshot, puis envoi d'une action de pose de Ninja.
6. Réception de `action_result accepted`.
7. Vérification que le Ninja apparaît dans un snapshot côté client.
8. Envoi d'un abandon contrôlé et réception de `partie_finished` avec raison `abandon`.
9. Retour au salon, nouvelle commande `pret`, puis second `debut_partie` avec un `partie_id` différent.
10. Réception d'un snapshot après rejeu ; le script termine avec `[solo-integration] SUCCÈS` et code de sortie 0.

### Portée exacte et limites

**Ce qui est démontré :** le client Godot et le serveur Python V3.0 communiquent réellement via WebSocket sur le parcours solo testé. L'authentification, la création/préparation du salon, le démarrage, la réception d'état, une action acceptée et reflétée dans un snapshot, la fin par abandon et le rejeu sont exercés avec succès.

**Ce qui reste à tester :** le parcours dans l'interface graphique et sur appareil, une partie jouée jusqu'à une victoire/défaite normale, le traitement de l'égalité, la reconnexion après coupure, la resynchronisation, les messages invalides et codes de fermeture, le duel, ainsi que l'export et l'exécution Android. Le scénario automatisé ne remplace donc pas une validation complète de G2 ni des tests utilisateurs.

**Prochain jalon :** compléter la robustesse réseau (reconnexion/resync et erreurs de protocole), puis réaliser une partie solo interactive jusqu'à son issue normale.


## 10. Extension des tests G2 — reconnexion et fins de partie (CI réussie)

Deux contrôles supplémentaires ont été ajoutés au dépôt :

- `tests/integration/solo_server.gd` : après le rejeu, ferme volontairement le WebSocket, attend les signaux `connection_lost` et `connection_resumed`, envoie `resync_request`, puis exige un snapshot dont le tick est postérieur au dernier tick reçu avant la coupure.
- `tests/ui/endings_headless.gd` : instancie la vraie scène `Lobby.tscn` et appelle le traitement de fin de partie pour victoire (camp A), défaite (camp B) et égalité. Vérifie le titre affiché, la remise à zéro de `partie_id` et l'arrêt du suivi du trafic réseau.
- `.github/workflows/godot-solo-integration.yml` : exécute désormais aussi le test UI headless après le scénario réseau.

**Exécution :** le run [51393983129 — CI intégration solo, run #6](https://github.com/CDidiou/AieMaTour-Godot/actions/runs/51393983129), sur le commit `4fbfa1fdddb75a4b27eaef9dd3a6f302bd976b63`, est terminé avec `completed / success`. Le job `solo-network-integration` a réussi en environ 24 secondes. Les logs montrent explicitement : coupure WebSocket volontaire ; émission de `connection_lost` ; reprise de session ; envoi de `resync_request` ; réception d'un snapshot au tick 1 ; sortie `[solo-integration] SUCCÈS`. Le test UI termine également par `[ui-endings] SUCCÈS`.

**Limites restantes :** le test UI injecte des payloads représentatifs victoire/défaite/égalité dans le véritable gestionnaire de fin du Lobby ; il ne simule pas encore une partie complète gagnée/perdue par destruction de tours. Le test de reconnexion utilise une fermeture de socket volontaire et vérifie la reprise et la resynchronisation ; il ne couvre pas toutes les causes de fermeture ni les délais d'expiration. Aucun test manuel avec fenêtre Godot, aucun essai sur appareil Android et aucun export APK n'ont été effectués. Le dépôt ne contient pas `export_presets.cfg`, condition préalable à un export Android reproductible dans la CI.

**Prochaines actions :** ajouter des tests de fermeture anormale, expiration de reprise et erreurs de protocole ; automatiser une fin de partie normale par destruction de tours si un scénario déterministe est disponible ; ajouter un preset Android debug et une validation d'export ; organiser ensuite un essai interactif sur appareil.

## 11. Vérification des issues après destruction des tours — CI réussie

Un scénario Python dédié a été ajouté : [`tests/integration/engine_match_outcomes.py`](https://github.com/CDidiou/AieMaTour-Godot/blob/main/tests/integration/engine_match_outcomes.py). Il utilise le vrai moteur Python V3.0 et les méthodes métier `Tour.blesser()` puis `Partie.actualiser_etat()` pour vérifier trois états :

- destruction de la tour B uniquement : camp A vainqueur, victoire pour A et défaite pour B ;
- destruction de la tour A uniquement : camp B vainqueur, défaite pour A et victoire pour B ;
- destruction des deux tours : aucun vainqueur, égalité pour les deux camps.

Le test est intégré au workflow `.github/workflows/godot-solo-integration.yml` après le test réseau solo.

**Exécution réussie :**
- **Run :** [51396768870 — intégration solo, run #13](https://github.com/CDidiou/AieMaTour-Godot/actions/runs/51396768870)
- **Commit testé :** `2ead24142abf560e0b0d333b6f0f5b7d06745ee6`
- **Job :** `solo-network-integration`, `completed / success`
- **Godot :** `4.8.stable.official.6b1d9928d`
- **Logs :** les trois assertions affichent `[engine-match] SUCCÈS`. Le parcours réseau solo (y compris reconnexion/resync) et le test UI victoire/défaite/égalité passent également sur ce run.

**Portée exacte — attention :** ce test valide le calcul des issues du moteur après destruction des tours. Il applique les dégâts via `Tour.blesser()` puis appelle `Partie.actualiser_etat()`. Il ne simule pas encore un combat complet où les soldats se déplacent, attaquent et détruisent les tours au fil des ticks. Il ne valide donc pas encore le déroulement d'un match réel jusqu'à sa conclusion.

**Prochaine étape pour la validation complète :** ajouter un scénario déterministe qui fait progresser `Partie.avancer()` jusqu'à la destruction effective des tours par les unités, puis vérifier que le serveur WebSocket transmet le résultat final au client Godot sans abandon artificiel.


## 12. Combat réel solo jusqu'à destruction de tour — CI réussie

Le scénario réseau Godot a été étendu pour jouer une partie réelle jusqu'à une issue normale, sans commande d'abandon.

### Montage de test

- Le workflow lance toujours le véritable serveur WebSocket Python V3.0 et le véritable client Godot 4.8.
- Le serveur utilise maintenant le fixture `tests/integration/server_fixture.py`, qui instancie le vrai `ServeurWebSocket` et le vrai moteur `Partie`, avec des règles accélérées dédiées au test et sans IA adverse.
- Le client Godot place un Golem du camp A dans sa zone autorisée. La simulation avance ensuite par les ticks normaux du moteur ; le soldat se déplace, atteint la tour B et l'attaque.
- Le client attend le message réseau `partie_finished` et exige `raison=tours_detruites`, `vainqueur=A`, `egalite=false`. L'abandon n'est pas utilisé pour conclure ce premier match.
- Le scénario poursuit ensuite le rejeu, la coupure WebSocket volontaire et la reconnexion/resynchronisation.

### Résultat vérifié

- **Run :** [51398980585 — Godot solo server integration #18](https://github.com/CDidiou/AieMaTour-Godot/actions/runs/51398980585)
- **Commit testé :** `82f77566b4b90ec930fb661fbee7996e18da1644`
- **Job :** `solo-network-integration`, `completed / success`
- **Godot :** `4.8.stable.official.6b1d9928d`
- **Serveur Python :** tag `v3.0`
- **Durée du combat :** 19 ticks de simulation.

Les logs confirment successivement :
1. authentification du client Godot ;
2. création du salon et démarrage de la partie ;
3. action de pose du Golem acceptée ;
4. Golem présent dans un snapshot ;
5. réception de `partie_finished` avec `vainqueur=A`, `egalite=false`, `raison=tours_detruites` et `ticks=19` ;
6. retour au salon et rejeu avec un nouvel identifiant ;
7. coupure WebSocket, reprise de session, demande de resynchronisation et snapshot reçu ;
8. fin du script avec `[solo-integration] SUCCÈS`.

Les étapes supplémentaires du même workflow passent également : calcul des trois issues du moteur Python (victoire/défaite/égalité après destruction des tours) et test headless du traitement UI des trois résultats.

### Portée et limites

**Acquis :** un vrai cycle de combat moteur — déplacement et attaque du Golem par ticks normaux — détruit la tour adverse ; le serveur détecte l'issue normale et la transmet au client Godot via WebSocket. Le rejeu et la reconnexion restent fonctionnels après cette victoire.

**Limite :** le fixture utilise des règles artificiellement accélérées (PV des tours réduits, vitesse du camp A augmentée, dégâts des tours neutralisés, pas d'IA adverse) pour rendre le scénario court et déterministe. Ce test prouve l'enchaînement moteur → serveur → client, mais ne valide pas l'équilibrage d'une partie standard, ni une partie complète avec les paramètres normaux ou l'IA.

**Prochaine validation :** jouer une partie avec les règles normales (et l'IA découverte), puis vérifier aussi une défaite normale du client. Les essais interactifs avec fenêtre Godot et sur Android restent séparés.

**Conclusion G2 :** le jalon de combat réseau solo jusqu'à une fin normale est désormais validé dans un scénario accéléré automatisé. G2 progresse nettement, mais n'est pas entièrement close tant que les règles standard, le duel, les erreurs réseau et Android ne sont pas validés.


## 13. Mise à jour de l'audit — état V4.0 au 24 décembre 2026

Cette section complète et, lorsqu'il y a contradiction, remplace les constats plus anciens des sections précédentes. Elle distingue les éléments visibles dans le dépôt GitHub de ceux signalés pendant la revue comme travaux récents de l'auteur, qui devront être confirmés sur le commit correspondant.

### 13.1 Avancées d'interface signalées depuis le dernier audit

Les évolutions suivantes sont signalées comme réalisées ou constatées sur la version de travail actuelle :

| Élément | État V4.0 signalé | Référence V3.0 / comportement historique | Suite |
|---|---|---|---|
| Chargement du thème | Chargement du thème désormais opérationnel côté Godot | Thèmes sélectionnables depuis les réglages Pygame | Vérifier les thèmes disponibles, les ressources facultatives et le repli en cas de thème invalide |
| Portées d'attaque | Touche **P** pour afficher/masquer les portées | Même commande dans le client Pygame | Vérifier que l'état est cohérent après nouvelle partie et changement de camp |
| Noms des joueurs | Affichage du nom des joueurs en haut et en bas de l'écran de jeu | Informations joueurs présentes dans le parcours duel historique | Vérifier l'ordre, l'orientation, les pseudos longs et le cas solo |
| Cartes de personnages en jeu | Les six cartes sont disposées sur **deux lignes** | Les six cartes étaient disposées sur une seule ligne | Disposition actuelle à conserver ; contrôler le rendu portrait/paysage et les petites résolutions |

Ces quatre points sont des constats de travail communiqués pour cette mise à jour. Ils ne sont pas tous vérifiables dans les fichiers actuellement consultés sur la branche GitHub : en particulier, le script `game_view.gd` récupéré depuis `main` construit encore une grille avec `GridContainer.columns = 3` (donc deux rangées pour six personnages), mais ne montre pas explicitement les libellés de joueurs ni le traitement de la touche P. Il faudra synchroniser le dépôt avec le dernier état de travail pour que l'audit de code puisse les confirmer.

### 13.2 Thèmes : fonctionnalité désormais présente dans le dépôt

Le dépôt contient `scripts/theme_store.gd` et `scripts/settings.gd`. Le premier :
- recherche les thèmes JSON dans `res://resources/themes/` ;
- sélectionne le thème mémorisé dans `user://client.cfg`, avec repli sur `classic` ;
- vérifie les sections et la présence des six images obligatoires ;
- refuse les chemins de ressources sortant de `resources/` ;
- expose couleurs, nombres, textures, polices et sons ;
- applique la police générale à la fenêtre et une police spécifique aux titres.

Le second propose le choix du thème et de la difficulté solo, puis enregistre les préférences. `main.gd` applique le thème au menu et réapplique les réglages après fermeture de l'écran de configuration ; `lobby.gd`, `game_view.gd` et `board.gd` consomment également `ThemeStore`.

**Conclusion actualisée :** le chargement et l'application des thèmes ne sont plus une fonctionnalité absente. La couverture restante porte sur les essais fonctionnels : changement effectif de thème, persistance après redémarrage, ressource manquante, JSON invalide, thème incomplet et rendu de chaque écran. La validation statique du chargeur ne remplace pas ces essais.

### 13.3 Menu : réglages présents, catalogue toujours absent

Le menu principal actuel contient les entrées Solo, Duel, Cartes, Réglages et Quitter. Dans `main.gd`, le bouton Réglages est réactivé et ouvre `settings.gd` : les anciens constats indiquant que les réglages sont désactivés sont donc dépassés.

En revanche, le bouton **Cartes** de `scenes/Main.tscn` est toujours déclaré `disabled = true`. Aucun écran de catalogue Godot n'est actuellement relié au menu. C'est un écart fonctionnel net par rapport au client Pygame V3.0 : son écran `EcranCartes` présente le catalogue des six personnages avec portrait, statistiques, forces et faiblesses.

**Écart restant prioritaire côté menu :** créer l'écran Catalogue/Cartes dans Godot et le relier au bouton correspondant. Le catalogue devrait réutiliser les données de référence du jeu plutôt que recopier en dur les caractéristiques. Il faudra notamment décider si l'écran est consultable hors connexion et comment il s'adapte au format portrait.

Le menu propose aussi désormais un chemin Duel vers le Lobby ; cela ne signifie pas que le parcours duel est terminé ou validé. La création, la liste et la jonction des salons sont présentes dans le code de `lobby.gd` et `duel_room.gd`, mais restent à valider de bout en bout avec deux clients.

### 13.4 Corrections de constats devenus obsolètes

La lecture de l'arborescence actuelle de `main` montre également que plusieurs remarques anciennes doivent être rectifiées :

- **Icône :** `icon.svg` et `icon.svg.import` sont présents à la racine ; la remarque signalant l'absence de `icon.svg` est à considérer comme levée.
- **Export :** `export_presets.cfg` est présent. Cela lève l'affirmation selon laquelle aucun preset d'export n'existe, mais ne prouve ni qu'un APK peut être construit dans l'environnement courant, ni que l'application fonctionne sur un appareil Android. Il faut contrôler le preset et effectuer un export réel.
- **Réactions :** les ressources d'emoji sont présentes dans le dépôt. `assets.gd`, `game_view.gd`, `board.gd` et `lobby.gd` contiennent le chargement, l'envoi en duel et l'affichage des réactions. L'ancien constat « réactions non traitées » est dépassé au niveau du code ; le comportement reste à valider en duel avec deux clients.
- **Réglages :** le bouton Réglages est réactivé par `main.gd`, même si la scène conserve `disabled = true` dans le fichier TSCN avant exécution. Le constat doit donc être formulé à l'exécution : le bouton est activé par le script et ouvre l'écran des réglages.
- **Catalogue :** contrairement aux réglages, le bouton Cartes reste désactivé et aucun écran catalogue n'est relié au menu.

### 13.5 État fonctionnel consolidé après cette mise à jour

| Fonctionnalité | État retenu |
|---|---|
| Connexion et parcours solo réseau | Validés par les scénarios CI déjà documentés |
| Combat solo accéléré jusqu'à une victoire normale | Validé par CI ; paramètres de test non représentatifs d'une partie standard |
| Reconnexion et resynchronisation | Validées dans le scénario CI volontairement déclenché |
| Chargement des thèmes | Implémenté dans le dépôt ; fonctionnement signalé comme opérationnel, cas limites à tester |
| Réglages du menu | Présents et accessibles dans le code actuel |
| Affichage des portées par P | Signalé comme opérationnel dans la version de travail ; confirmation dans le dépôt à faire |
| Noms des joueurs haut/bas | Signalé comme réalisé ; confirmation dans le dépôt à faire |
| Cartes de personnages en deux lignes | Présent dans le code actuel (grille à trois colonnes pour six cartes) |
| Catalogue détaillé accessible depuis le menu | Absent ; bouton Cartes désactivé |
| Réactions | Implémentées dans le code ; validation duel à deux clients à réaliser |
| Duel réseau | Parcours partiellement présent ; validation complète à deux clients non acquise |
| Android | Preset présent ; export et essai sur appareil non validés |

### 13.6 Prochaines actions recommandées

1. **Synchroniser le dépôt avec la version de travail récente**, en particulier les changements de touche P et d'affichage des noms, puis rattacher les constats à un commit précis.
2. **Créer l'écran Catalogue** des six personnages (portrait, coût, PV, dégâts, vitesse, portée, forces/faiblesses) et activer le bouton Cartes.
3. Réaliser une recette visuelle de l'écran de jeu : orientation A/B, noms des deux joueurs, portées avec P, grille de cartes, tailles d'écran portrait et paysage.
4. Tester les thèmes : changement, sauvegarde, redémarrage, ressource absente et thème invalide.
5. Valider le duel avec deux clients : salons, démarrage, pseudos, réactions, rejeu, départ d'un joueur et reprise après coupure.
6. Vérifier le preset Android, produire un APK debug et effectuer un essai sur appareil.

**Conclusion actualisée :** le portage V4.0 a progressé au-delà du premier prototype réseau décrit dans les premières sections : les réglages et le chargement des thèmes existent, les réactions sont câblées, et le menu permet d'entrer dans le parcours duel. L'écart fonctionnel le plus visible signalé à ce stade est le **catalogue des personnages**, encore absent du menu Godot. Le duel complet, la validation visuelle, les cas limites de thèmes et Android restent des jalons distincts avant de considérer le portage comme fonctionnel.
