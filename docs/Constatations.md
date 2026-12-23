# Audit technique — AieMaTour-Godot (chantier V4.0)

**Date de l'audit initial :** 23 décembre 2026  
**Dernière mise à jour :** 23 décembre 2026  
**Dépôt audité :** https://github.com/CDidiou/AieMaTour-Godot  
**Branche :** `main`  
**Référence serveur :** dépôt `CDidiou/aiematour`, tag `v3.0`  
**Nature de l'audit :** revue statique complétée par une première validation automatisée réussie sous Godot 4.8 headless. Aucun test réseau de bout en bout ni test Android n'a encore été réalisé.

## 1. Synthèse exécutive

Le dépôt Godot contient davantage qu'une simple preuve de connexion : il comporte déjà un premier parcours solo, un client WebSocket, un mécanisme de reprise, un écran de partie, un rendu du terrain, le décodage de snapshots, une interpolation de soldats et l'envoi d'actions de pose.

Il reste toutefois un **prototype de début V4.0**, et non un portage fonctionnel du client Pygame. Le duel n'est pas implémenté dans l'interface actuelle, les réactions et plusieurs événements ne sont pas traités. Une première exécution automatisée confirme désormais que Godot 4.8 importe le projet et lance la scène principale en mode headless ; cela ne valide pas encore le parcours de jeu ni les échanges avec le serveur.

### Verdict par domaine

| Domaine | État constaté dans le code | Validation |
|---|---|---|
| Projet Godot importable | `project.godot` présent ; import headless réussi sous Godot 4.8 ; référence d’icône à contrôler séparément | Validé par CI (import) |
| Menu principal | Partiel : entrée solo active, duel/cartes/réglages désactivés | Non exécuté |
| Connexion WebSocket | Implémentée | Non testée en exécution |
| Handshake VP1.0 / authentification | Implémentés, mais incohérence sur `version_contrat` | Non validés |
| Parcours salon solo | Partiellement implémenté | Non testé |
| Connexion à un serveur duel | Transport générique possible, parcours duel absent | Non implémenté côté interface |
| Début de partie / snapshots | Traitement présent | Non testé |
| Terrain / tours / soldats / projectiles | Rendu présent | Non testé |
| Interpolation | Interpolation des positions des soldats présente | Non testée |
| Action de pose | Envoi et affichage des refus présents | Non testé |
| Réactions | Non traitées par le client de jeu | À faire |
| Reconnexion | Logique présente dans `api_client.gd` | Non testée ; défaut de code de fermeture |
| Android | Quelques adaptations de disposition et valeurs par défaut mobiles | Non testé ; export absent |
| Tests automatisés Godot | Aucun fichier de test dans le dépôt | Absent |
| CI Godot | Workflow headless actif ; import et lancement de la scène principale réussis | Validé sur un run GitHub Actions |

**Conclusion :** le prototype a franchi le jalon d'import et de lancement headless de G2. La priorité est maintenant de corriger les écarts de contrat et de démontrer le parcours solo de bout en bout contre le serveur Python V3.0 avant d'élargir au duel.

## 2. Périmètre et méthode

Le dépôt `AieMaTour-Godot` observé sur `main` contient 83 entrées versionnées :
- `README.md` ;
- deux scènes (`Main.tscn`, `Lobby.tscn`) ;
- six scripts GDScript (`main.gd`, `lobby.gd`, `network/api_client.gd`, `game/assets.gd`, `game/board.gd`, `game/game_view.gd`) ;
- les contrats JSON et leurs exemples ;
- les images du terrain, des six personnages et de la tour.

Le tag Python `v3.0` existe. Il pointe sur le commit `320b024ee5283d2f67840cd8ec970963b97608bf` et porte le message « Client pur : solo et duel rejoignent un serveur indépendant. Menu en écrans Pygame-ce. ». Cet audit traite donc V3.0 comme le socle serveur/client de référence pour V4.0.

Limite : les fichiers ont été lus depuis GitHub, mais ni l'éditeur Godot 4.8 ni les serveurs Python n'ont été lancés dans cet audit. Les mentions « présent » signifient « visible dans le code », pas « comportement exécuté avec succès ».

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

Le dépôt ne contient pas encore de répertoire `tests/` ni de tests GDScript. En revanche, un workflow GitHub Actions est maintenant présent dans `.github/workflows/godot-headless.yml` et a réussi son premier run : installation de Godot 4.8, import headless du projet et lancement headless de la scène principale.

**Action :** ajouter des tests GDScript et des tests de contrat/décodage. Les essais réseau réels resteront des tests d'intégration distincts, à lancer contre les serveurs Python.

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

### P2 — démontrer G2 en solo

9. Lancer le serveur solo Python V3.0 et connecter le client Godot.
10. Valider création de salon, `pret`, `debut_partie`, snapshots, action, résultat et fin de partie.
11. Corriger le résultat en cas d'égalité.
12. Tester reconnexion, resynchronisation et rejeu.
13. Consigner les essais avec versions, commandes, logs et résultats.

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

**Conclusion finale (mise à jour après le premier run CI réussi) :** le dépôt contient sa configuration Godot, déclare `Main.tscn` comme scène principale et passe désormais avec succès l'import et le lancement headless sous Godot 4.8. Le premier verrou technique G2 — projet clonable/importable et scène principale démarrable en CI — est levé. La référence à `res://icon.svg` reste à vérifier, sans être considérée comme bloquante au vu du run réussi. Les écarts de protocole et les défauts du parcours solo décrits plus haut restent à traiter. G2 n'est pas encore validée de bout en bout : le prochain jalon est une partie solo complète contre le serveur Python tagué `v3.0`, avec authentification, salon, snapshots, action, fin de partie et rejeu testés et consignés.
