# Tailles et transparence des personnages --- Thème médiéval

Ce document décrit les six images d'origine du thème médiéval v1.2. Elles ne
sont plus dans ce dépôt : la version publiée (WebP, 256 px) est dans
`themes/medieval/` du dépôt `AieMaTour-Players`.

## Dimensions des fichiers

  Personnage   Fichier                     Dimensions
  ------------ ----------------------- --------------
  Golem        `medieval_golem.png`      511 × 511 px
  Ninja        `medieval_ninja.png`      535 × 534 px
  Archer       `medieval_archer.png`     509 × 519 px
  Dragon       `medieval_dragon.png`     517 × 525 px
  Pirate       `medieval_pirate.png`     531 × 531 px
  Mage         `medieval_mage.png`       471 × 523 px

Les images sont de taille proche, autour de 500 × 500 pixels. Elles ne
sont pas toutes strictement carrées : il faut donc conserver leurs
proportions lors de leur affichage (ne pas les étirer).

## Transparence

-   Les six fichiers sont au format **PNG** en mode **RGBA**.
-   Le canal alpha est présent : il permet de gérer la transparence
    pixel par pixel.
-   Le fond autour des personnages est transparent ; il n'y a pas de
    grand aplat de couleur destiné à servir de fond.
-   Les pixels semi-transparents sur les contours permettent d'adoucir
    le détourage et d'éviter des bords trop crénelés.

Les personnages peuvent ainsi être placés sur le terrain ou sur un autre
arrière-plan sans afficher de rectangle opaque autour de leur
silhouette.

## Conseils d'intégration

-   Garder le format PNG et le canal alpha lors de toute conversion ou
    exportation.
-   Ne pas convertir les fichiers en JPEG : ce format ne conserve pas la
    transparence.
-   Pour redimensionner un personnage, conserver le rapport
    largeur/hauteur.
-   Éviter de rogner les bords de l'image, afin de ne pas couper la
    silhouette ou les contours adoucis.
