# ACR Simple Special Generator

Créer des spéciales pour **Assetto Corsa Rally** à partir de vraies routes, en français et en quelques clics : on pose
le départ, les points de passage et l'arrivée sur la carte, l'appli fait le reste.

C'est une surcouche **non officielle** pour [ACR Map Generator](https://github.com/icq4ever/ACRMapGenerator) d'icq4ever,
qui fait tout le travail de fond (relief, route, fabrication du mod). Elle y ajoute le français et un « mode simple ».
Le « Mode avancé » rend l'appli d'origine.

> Fait pour la version **0.15.1** d'ACR Map Generator, sous Windows. Projet jeune : les fonctions les plus récentes ont
> été essayées en simulation, pas toutes dans le jeu. Signalez ce qui cloche dans les *Issues*, avec le texte du Journal.

![Le mode simple : la spéciale sur la carte, avec ses arbres, ses objets et les outils pour la modifier](images/carte.jpg)

![La même spéciale en 3D dans l'appli, avec ses maisons, ses arbres et ses murs](images/vue-3d.jpg)

## Installer

1. Ici : bouton vert **Code** > **Download ZIP**, puis tout décompresser.
2. Double-cliquer sur `Installer.cmd`. Il télécharge aussi l'appli officielle 0.15.1 sur
   [la page d'icq4ever](https://github.com/icq4ever/ACRMapGenerator/releases) si elle manque ou si elle est plus
   ancienne, montre ses conditions d'utilisation et l'installe après votre accord.
3. Ouvrir **ACR Simple Special Generator** (bureau ou menu Démarrer), puis Settings > Language > Français.

Quand une nouvelle version sort, l'appli le dit à l'accueil et s'en charge en un clic (à partir de la 1.1), l'appli
**officielle** comprise. Une mise à jour de l'appli officielle faite à la main efface cet ajout : relancer `Installer.cmd`.

## Ce que ça fait

- **Tracer** : la route suit les vraies routes entre les points, puis téléchargement, décors, notes et installation
  s'enchaînent.
- **Changer la route** : largeur, forme, revêtement par portion, départ et arrivée, prolongement, lignes peintes.
- **Bosses** : ajouter dos d'âne, bosses et sauts ; aplanir celles qui n'existent pas en vrai.
- **Objets** : murs, clôtures, glissières, spectateurs, panneaux, véhicules, ensembles tout prêts, avec tailles et couleurs.
- **Décor** : qualité, quantité d'arbres et d'herbe, maisons, sol, 11 revêtements de route.
- **Paysage** (France) : les vraies essences d'arbres, des maisons de la région avec façades, volets et toits, la ville et
  les routes au loin, de vrais bois et champs sur les collines, des rochers et des buissons dans les talus.
- **Petite connexion** : reprise automatique après une coupure, et moins à télécharger si on veut.
- **Importer / Exporter** : un rallye ou une spéciale en zip, ou un tracé GPX ou KML.

Le détail est dans [LISEZ-MOI.txt](LISEZ-MOI.txt).

## Les fichiers

| Fichier | Rôle |
|---|---|
| `Installer.cmd`, `installer.ps1` | ajoutent le tout à l'appli officielle |
| `officiel.ps1`, `officiel.json` | installent la bonne version de l'appli officielle, après vérification du fichier |
| `rapide.js` | le mode simple |
| `fr/` | la traduction française |
| `lignes.ps1`, `bosses.ps1` | à l'installation d'une spéciale : lignes, tailles, arbres, sol aplani, bosses |
| `talus.ps1`, `maisons.ps1`, `bord.ps1`, `foret.ps1`, `paysage.ps1`, `details.ps1` | à l'installation d'une spéciale : bords de route, maisons, arbres, paysage |
| `facades/` | les images des murs, des toits et des routes au loin |
| `maj.ps1`, `version.txt`, `nouveautes.json` | la mise à jour en un clic |
| `partage.ps1`, `Importer-un-rallye.cmd`, `Exporter-un-rallye.cmd` | importer et exporter |

## Licence et crédits

- Licence [MIT](LICENSE). Basé sur **ACR Map Generator**, © Yi donghoon (icq4ever) et ses contributeurs, MIT ou Apache-2.0.
  La traduction reprend ses textes.
- Les spéciales utilisent des données ouvertes (IGN, OpenStreetMap et d'autres) : si vous en partagez une, gardez son
  `CREDITS.md` et citez ACR Map Generator, comme ses [conditions](https://github.com/icq4ever/ACRMapGenerator/blob/main/TERMS.md)
  le demandent.
- Images de `facades/` : faites à partir de photos d'[ambientCG](https://ambientcg.com) (CC0).
- Bâtiments, forêts et champs : IGN (BD TOPO, BD Forêt) et ASP/IGN (RPG), licence Etalab 2.0.
- Jeu hors ligne uniquement. Assetto Corsa Rally est une marque de ses propriétaires ; ce projet ne leur est pas affilié,
  pas plus qu'à icq4ever.
