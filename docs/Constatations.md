# Audit technique — AieMaTour V4.0 (client Godot)

**État examiné :** 24 décembre 2026  
**Dépôt client :** [CDidiou/AieMaTour-Godot](https://github.com/CDidiou/AieMaTour-Godot), branche `main`  
**Référence serveur :** [CDidiou/aiematour](https://github.com/CDidiou/aiematour), tag `v3.0`  
**Périmètre :** code Godot, contrats JSON, ressources, documentation et workflow CI. Les validations indiquées ci-dessous sont distinguées des simples constats de code.

## 1. Synthèse et verdict

V4.0 est un prototype déjà substantiel : le client Godot possède un parcours solo connecté au serveur Python V3.0, un rendu de partie, les actions de pose, les thèmes, les réactions et une première interface de duel. Le projet n'est donc plus au stade d'une simple preuve de connexion.

Le socle solo est le domaine le mieux avancé. La CI couvre un combat réseau jusqu'à une victoire normale dans un scénario accéléré, le rejeu, la reprise de connexion et plusieurs états de fin. Cela ne vaut toutefois pas validation d'une partie aux paramètres normaux, ni validation du parcours graphique sur les plateformes cibles.

**Le principal manque fonctionnel visible est le catalogue des personnages dans le menu.** Les autres enjeux importants sont la fiabilité du contrat client/serveur, la validation réelle du duel et la qualité de l'expérience sur les différentes tailles d'écran.

| Domaine | État actuel | Niveau de confiance |
|---|---|---|
| Projet Godot 4.8 et menu | Présents ; scène principale importée et lancée en headless par CI | Validé techniquement |
| Solo réseau | Authentification, salon, partie, action, fin normale accélérée, rejeu | Validé sur scénario CI |
| Reconnexion / resynchronisation | Reprise après coupure volontaire et réception d'un snapshot | Validé sur scénario CI ciblé |
| Rendu de partie | Terrain, tours, soldats, tirs, interpolation partielle, énergie et cartes | Implémenté ; recette visuelle à faire |
| Thèmes | Chargement JSON, sélection, sauvegarde et application | Implémenté ; cas limites à tester |
| Portées (touche P) et noms des joueurs | Fonctionnalités indiquées comme réalisées dans l'état de travail | À confirmer sur le commit publié |
| Cartes de personnages en jeu | Six cartes réparties sur deux lignes | Présent dans le code |
| Réactions | Envoi, limitation de fréquence et affichage | Implémenté ; validation à deux clients nécessaire |
| Catalogue depuis le menu | Bouton Cartes désactivé, écran absent | Manquant |
| Duel réseau | Écrans de liste/salon et branche de connexion présents | Non validé de bout en bout |
| Android | Preset d'export présent, adaptations mobiles amorcées | Export et essai sur appareil non validés |

## 2. État fonctionnel

### Menu et navigation

Le menu permet d'entrer en solo, en duel et dans les réglages. Le bouton Réglages est activé par le script principal et ouvre un écran qui permet de choisir le thème et la difficulté solo. Le parcours duel possède un écran de liste et de salon.

Le bouton **Cartes** reste désactivé dans `scenes/Main.tscn` : il n'existe pas encore d'écran catalogue relié au menu.

### Partie et interface

L'écran de jeu construit les cartes depuis le catalogue reçu au démarrage de partie. Les six cartes sont organisées en deux rangées. Le terrain est dessiné dans un repère logique 432 × 576, avec rotation de 180° pour le camp B. Les snapshots sont tamponnés et les positions des soldats sont interpolées ; les autres entités ne bénéficient pas toutes d'une interpolation équivalente.

Le chargement des thèmes est désormais présent : thèmes JSON embarqués, contrôle des chemins, vérification des images obligatoires, persistance du choix et application des polices. Les réglages exposent également la difficulté solo.

La touche P pour afficher/masquer la portée et l'affichage des noms des joueurs en haut et en bas font partie des évolutions signalées sur la version de travail. Ces deux éléments ne sont pas identifiables dans les scripts de jeu récupérés sur la branche publique examinée : il faut donc les considérer comme réalisés côté développement, mais pas encore confirmés par le code publié.

### Réseau et serveur

Le client sépare le transport WebSocket de l'interface. Il gère l'authentification, les messages de partie, les résultats d'action, les réactions et une reprise de session avec demande de resynchronisation.

Le workflow CI utilise le serveur Python V3.0 et le client Godot 4.8. Il vérifie notamment une pose acceptée, un combat accéléré qui détruit une tour et produit `partie_finished`, le rejeu et une reprise après coupure. Les tests de fin vérifient également les affichages victoire, défaite et égalité.

La couverture reste ciblée : les tests n'établissent pas que le jeu est équilibré ou jouable dans les conditions normales, que le duel fonctionne avec deux clients réels, ni que toutes les erreurs réseau sont correctement gérées.

## 3. Problèmes et risques techniques à traiter

### Contrat de handshake : avertissement de version probablement permanent

Dans `api_client.gd`, `_handle_welcome()` compare `payload.version_contrat` à la version locale. Or le message `WelcomePayload` du serveur Python V3.0 expose `version_serveur`, `version_acceptee` et `triche_autorisee`, mais pas `version_contrat`.

Avec ce serveur de référence, le client lit donc une valeur par défaut de -1 et affiche un avertissement de différence de contrat alors que la version du protocole est acceptée. C'est un faux signal qui dégrade le diagnostic des vraies incompatibilités.

**Recommandation :** aligner le contrôle sur les champs réellement négociés par VP1.0. Ne pas introduire un champ de version de contrat uniquement côté client. Si une version de schéma doit être négociée, faire évoluer explicitement le protocole et le serveur, avec un test de compatibilité dédié.

### Catalogue : distinguer contenu embarqué et références de compte

Le catalogue consultable depuis le menu est absent, mais les ressources du jeu (portraits, images, thèmes, polices et sons) sont embarquées dans le client Godot. Ce choix est explicite dans les décisions V4 : une évolution du contenu graphique — nouveau thème, nouvelle illustration ou nouveau personnage — est livrée avec une nouvelle version du client. Il ne faut donc pas concevoir le catalogue comme un contenu téléchargé dynamiquement ni comme une ressource fournie par le serveur de parties.

Le dépôt Python fournit déjà un catalogue de référence et le serveur de parties transmet les données utiles au démarrage d'une partie. Cela relève du contrat de simulation et du déroulement du match ; ce serveur n'est pas le service de comptes ni le référentiel des identités persistantes.

La V7 est décrite dans la roadmap comme une évolution ultérieure : comptes, profils, statistiques persistantes et serveur de joueurs (identité et API REST, avec ressources distantes éventuelles). Elle n'est pas engagée et ses contrats ne sont pas définis. Les contrôles de références de cartes associés aux joueurs devront être conçus dans ce cadre, avec le serveur de joueurs, et non ajoutés au serveur de parties actuel.

**Recommandation :** pour la parité V4, réaliser un écran Catalogue local, alimenté par les données et ressources embarquées dans le client. Garder des identifiants stables pour les personnages/cartes et une version explicite du catalogue embarqué. Au moment de concevoir V7, définir avec le serveur de joueurs les vérifications de références (identifiants connus, compatibilité de version et règles liées au profil/compte, selon le besoin produit). Le serveur de parties continuera à valider les règles d'une partie à partir de son propre contrat ; il ne doit pas devenir un serveur de comptes ou de distribution de thèmes.

### Layout : risque de lisibilité et d'espace disponible

Le projet cible un viewport de base 480 × 800 et adapte l'écran de jeu en portrait ou paysage. Le panneau de jeu a une largeur minimale de 320 px et les cartes utilisent une grille de trois colonnes. Cette composition mérite une vérification sur petits écrans : en paysage, la largeur restante du terrain peut devenir faible ; en portrait, le panneau et les deux rangées de cartes peuvent réduire la hauteur utile du terrain.

**Recommandation :** définir quelques profils de mise en page explicites plutôt que de dépendre uniquement du rapport largeur/hauteur : téléphone portrait, téléphone paysage et fenêtre desktop. Tester les pseudos longs, les libellés localisés, les résolutions réduites et les zones tactiles. Les contrôles essentiels doivent rester lisibles et faciles à toucher.

### Modèle d'état et retours d'action

Le client envoie une action de pose et traite le refus serveur. Le retour accepté est moins visible que le refus : l'interface ne doit pas laisser croire qu'une action est appliquée avant que l'état autoritatif du serveur la confirme.

**Recommandation :** conserver une distinction nette entre action envoyée, acceptée/refusée et présence effective dans un snapshot. Prévoir un état visuel transitoire et une expiration en cas d'absence de réponse, sans faire du client l'autorité sur l'énergie ou les règles de pose.

### Reprise réseau

La reprise après coupure volontaire est testée, ce qui est un bon socle. Les scénarios de fermeture définitive, jeton expiré, reprise impossible, serveur indisponible et application mobile passée en arrière-plan ne sont pas tous couverts.

**Recommandation :** compléter les tests par une matrice de défaillances et vérifier le retour utilisateur pour chaque cas. Une erreur définitive de protocole ne doit pas déclencher une boucle de reprise ; une reprise réussie doit toujours être suivie d'une resynchronisation cohérente de l'état de partie.

### Thèmes et ressources

Le chargeur vérifie les chemins et les six images de personnages requises. Les autres ressources peuvent être absentes et produire un avertissement ou un repli. La fonctionnalité existe, mais les comportements de repli et la cohérence visuelle de tous les écrans ne sont pas démontrés par les tests réseau.

**Recommandation :** ajouter des tests automatisés du chargeur (JSON invalide, thème absent, ressource facultative manquante, chemin interdit, thème incomplet), puis une courte recette visuelle de chaque thème. S'assurer qu'un changement de thème ne laisse pas certains contrôles avec des couleurs ou polices provenant de l'ancien thème.

## 4. Recommandations priorisées

1. **P0 — Fiabiliser le handshake VP1.0.** Corriger la lecture de `version_contrat` pour qu'elle corresponde au message réellement émis par V3.0, puis ajouter un test de contrat sur le vrai `welcome`. C'est une correction ciblée qui évite les faux avertissements.
2. **P1 — Livrer le catalogue local du client.** Présenter les cartes à partir des données et ressources embarquées, sans dépendance au serveur de parties ni téléchargement de thèmes. C'est le manque fonctionnel le plus évident par rapport au client historique. Préserver des identifiants stables pour préparer les contrôles de références qui relèveront du serveur de joueurs en V7.
3. **P1 — Fermer la validation du duel.** Exécuter un parcours avec deux instances clientes : création, découverte, jonction, préparation, noms, réactions, départ d'un joueur, rejeu et coupure/reprise. Ne pas assimiler la présence des écrans à une validation du mode.
4. **P1 — Faire une recette ergonomique multi-résolution.** Vérifier portrait/paysage, disposition des cartes, portées avec P, noms des deux camps, zones tactiles et dialogues. Corriger les débordements avant d'ajouter des effets visuels.
5. **P2 — Renforcer les tests de robustesse.** Couvrir les erreurs de protocole, les codes de fermeture, les jetons expirés, les snapshots incohérents et les ressources de thème manquantes.
6. **P2 — Valider Android réellement.** Le preset `export_presets.cfg` est présent ; produire un APK debug, l'installer sur un appareil et tester connexion, mise en veille/reprise, retour Android, tactile et changement d'orientation.
7. **P3 — Améliorer progressivement le rendu.** Après stabilisation fonctionnelle, envisager interpolation des tours et effets, états de pose en attente et retours visuels plus explicites. Ne pas prioriser ces finitions avant le catalogue, le duel et la recette mobile.

## 5. Critère de sortie du démonstrateur

Le démonstrateur V4.0 pourra être considéré comme suffisamment cohérent pour une première validation utilisateur lorsque :
- le catalogue local est accessible depuis le menu et présente les données embarquées cohérentes avec la version du client ;
- une partie solo se déroule avec les paramètres normaux jusqu'à ses trois issues possibles ;
- deux clients terminent un duel complet, y compris rejeu et départ d'un joueur ;
- les thèmes, commandes et informations de joueurs sont vérifiés sur les formats d'écran retenus ;
- un APK debug fonctionne sur un appareil Android ;
- la CI conserve les tests de contrat, solo, reconnexion et issues de partie.

**Conclusion :** le socle technique solo est crédible et déjà testé en intégration. Le prochain effort ne devrait pas être une accumulation de fonctionnalités secondaires : il doit réduire les écarts entre l'expérience historique et Godot, sécuriser le contrat réseau, rendre le catalogue embarqué accessible et démontrer le duel et Android dans des conditions réelles. La future vérification des références liées aux joueurs appartient à la V7 et au serveur de joueurs, pas au serveur de parties.
