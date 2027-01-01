# AieMaTour-Godot

**Client Godot 4.8 du jeu AieMaTour**

AieMaTour-Godot est le nouveau client du jeu AieMaTour, développé avec **Godot 4.8 et GDScript**, avec pour objectif principal de proposer une version multiplateforme, notamment sur Android.

Ce projet constitue le portage du client historique développé avec Python et Pygame. Il communique directement avec le serveur Python existant au moyen d'une connexion WebSocket.

## 🎯 Objectifs

- Développer un client Godot moderne et multiplateforme.
- Assurer la compatibilité avec Android.
- Conserver le serveur Python existant et son architecture autoritaire.
- Réutiliser le protocole de communication VP1.0.
- Séparer clairement la logique réseau, la gestion du jeu et l'interface utilisateur.

## 🏗️ Architecture

AieMaTour repose sur une architecture client-serveur :

- **Serveur Python** : responsable des règles du jeu, des salons, de l'état des parties et de leur synchronisation.
- **Client Godot** : responsable de l'affichage, des interactions du joueur et de la communication avec le serveur.

Le client Godot ne doit pas décider lui-même des résultats des actions de jeu : le serveur reste la source de vérité.

### Technologies

| Technologie | Utilisation |
|---|---|
| Godot 4.8 | Moteur de jeu |
| GDScript | Programmation du client |
| WebSocket | Communication réseau |
| JSON | Format des messages |
| Git / GitHub | Gestion du code source |

## 🌐 Communication réseau

Le client utilise le protocole **2.0**, avec des messages JSON échangés via WebSocket.

### Connexions

Le client ne cherche pas les serveurs de jeu : il les demande au **serveur de joueurs** ([AieMaTour-Players](https://github.com/CDidiou/AieMaTour-Players)). On saisit son adresse une fois (`http://<machine>:8780`, ou `https://…` par Internet), puis on choisit :

- **Connexion** : identifiant et mot de passe (8 caractères au moins) d'un compte créé par l'administrateur, ou par « Créer un compte » avec le code d'invitation, si le serveur de joueurs l'autorise. « Mon compte » permet de changer le mot de passe et l'adresse e-mail facultative. La session est conservée (90 jours) : aux lancements suivants, on arrive directement au menu. Le mot de passe n'est jamais enregistré. « Se déconnecter » ferme la session.
- **Mode invité** : sans compte ; le pseudo (`Invité-1234`) est attribué par le serveur de jeu.

Le serveur de joueurs répond avec les serveurs de jeu, leurs adresses et un ticket. Hors du réseau local, un compte exige une adresse `https://`.

Le code d'accès n'est nécessaire qu'aux invités qui jouent par Internet. Sur Android, l'export doit déclarer la permission `INTERNET`.

Le thème `classic` est embarqué. Les autres sont publiés par le serveur de joueurs : ils se choisissent sur l'écran Solo / Duel ou dans le salon (avant « Prêt »), avec un aperçu, sont téléchargés, vérifiés puis conservés dans `user://themes/`.

**Mode amusant** : si le serveur de jeu le propose, des portraits des joueurs remplacent les personnages. Ils sont gardés dans `user://portraits/` et effacés dès qu'ils ne sont plus publiés.

Dans la liste des salons d'un duel, « Regarder » permet de suivre la partie des autres, sans y jouer.

Le processus suit cet ordre :

1. `POST /v1/tickets` auprès du serveur de joueurs : ticket et adresses.
2. `hello` puis `welcome` : compatibilité des versions ; un serveur de jeu plus ancien que le minimum donné avec le ticket n'est pas utilisé. Le serveur de joueurs refuse de même un client trop ancien (`application/config/version` de `project.godot`).
3. `connexion` : présentation du ticket (et du code), ou du jeton de reprise.
4. `connecte` : pseudo et jeton de reprise.

Les échanges utilisent des trames WebSocket texte contenant du JSON UTF-8.

## 🧪 Tests

Avant de pousser, lancer les mêmes tests d'intégration que la CI, avec les dépôts `aiematour` et `AieMaTour-Players` à côté de celui-ci, et vos serveurs arrêtés :

```bash
python tests/run_integration.py --godot chemin/vers/godot
```

Sous Windows, donner l'exécutable « console » (`Godot_v4.8-stable_win64_console.exe`). Le script utilise ses propres configurations (`tests/integration/*_test.yaml`), des clés et des préférences temporaires.

## 📁 Organisation du projet

```text
AieMaTour-Godot/
├── assets/       # Ressources graphiques et audio
├── autoload/     # Services globaux
├── contracts/    # Contrats et constantes du protocole
├── scenes/       # Scènes Godot
├── scripts/      # Scripts GDScript
└── README.md
```

## 🚧 État du développement

Le portage est actuellement en phase de prototype.

### Réalisé

- [x] Création du projet Godot 4.8.
- [x] Mise en place de la structure initiale.
- [x] Import des contrats du projet Python.
- [x] Première interface utilisateur.
- [x] Création du client WebSocket.
- [x] Connexion au serveur Python.
- [x] Handshake du protocole VP1.0.
- [x] Authentification d'un joueur.
- [x] Mise à jour en protocole VP2.0.

### À développer

- [ ] Création et gestion des salons.
- [ ] Lancement d'une partie solo.
- [ ] Réception et traitement des snapshots.
- [ ] Affichage du terrain et des soldats.
- [ ] Interpolation des mouvements.
- [ ] Gestion des actions et événements de jeu.
- [ ] Affichage des réactions.
- [ ] Gestion des deux camps et de leur orientation.
- [ ] Reconnexion après perte réseau.
- [ ] Tests sur Android.
- [ ] Finalisation du client multijoueur LAN.

## 📱 Plateformes ciblées

- Windows : développement et tests.
- Android : plateforme cible prioritaire.
- Autres plateformes compatibles avec Godot : envisagées ultérieurement.

## 🔗 Projet associé

Ce dépôt contient uniquement le client Godot.

Le serveur Python et le client historique Pygame sont développés dans le dépôt associé **AieMaTour**.

## 📜 Licence

MIT License

Copyright (c) 2026 CoinDidiou

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.


---

*Projet en cours de développement.*