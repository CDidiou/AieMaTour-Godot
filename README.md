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

Le client utilise le protocole **VP1.0**, avec des messages JSON échangés via WebSocket.

### Connexions

Un seul serveur, `aiematour-serveur`, sert le solo et le duel. L'adresse est saisie une fois et mémorisée ; le choix solo ou duel vient après la connexion.

| Client | Adresse | Port |
|---|---|---:|
| Sur le PC du serveur | `127.0.0.1` | `8765` |
| Autre appareil (LAN) | Adresse IP locale du serveur | `8765` |

L'écran de connexion cherche les serveurs du réseau local (UDP 8765) et les liste : toucher une ligne remplit l'adresse et le port. La saisie manuelle reste possible. Sur Android, l'export doit déclarer les permissions `INTERNET` et `CHANGE_WIFI_MULTICAST_STATE`.

Dans la liste des salons d'un duel, « Regarder » permet de suivre la partie des autres, sans y jouer. Il faut un serveur V6 : mettre le serveur à jour avant le client.

Par Internet, saisir l'adresse complète `wss://nom-de-domaine` (le port est ignoré) et le code d'accès du serveur. Voir `docs/deployment/deployment.md` du dépôt serveur.

Le processus d'authentification suit cet ordre :

1. `hello` : présentation du client et de sa version de protocole.
2. `welcome` : validation de la compatibilité par le serveur.
3. `connexion` : identification du joueur.
4. `connecte` : confirmation de l'authentification.

Les échanges utilisent des trames WebSocket texte contenant du JSON UTF-8.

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