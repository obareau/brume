# Brume

La radio du monde changée en nappes. Une app macOS native (Swift, macOS 12.3 et plus, Apple Silicon et Intel).

[![Brume en accéléré : des cloches, la pluie et un ferry deviennent une nappe](docs/brume.gif)](https://github.com/obareau/brume/releases/download/v1.0.0/Brume-presentation.mp4)

**[▶ La vidéo avec le son](https://github.com/obareau/brume/releases/download/v1.0.0/Brume-presentation.mp4)** (1 min 09, 10 Mo)

1. **Choisis une station** sur le cadran : 70 000 radios, ou des sons de lieux réels (pluie, ports, cloches). Genres : SomaFM (toutes ses chaînes), ambient, dark ambient, drone, industrial, gothic, jazz… Les longues listes se feuillettent par pages de 24.
2. **Prends** : la bande garde les 30 dernières secondes entendues. Touches 1, 2, 3 : le morceau part dans une nappe.
3. **Étire** jusqu'à 1000 fois, découpe en grains ou joue en boucle, puis accorde, filtre et noie le tout.

| | |
|---|---|
| Espace | jouer / arrêter |
| 1 2 3 | prendre la radio dans la nappe 1, 2 ou 3 |
| ← → | station d'avant, d'après |
| R | enregistrer ce qui sort |
| Double-clic sur un potard | valeur d'origine ; ⇧ pour régler fin |

**RELÈVE** reprend seule un morceau de radio, nappe après nappe ; **VOYAGE** change alors de station à chaque fois.
**RENDU** calcule de 1 à 60 minutes en WAV 24 bits, plus vite que le temps réel. **♪** choisit la carte son.

## Construire

```bash
bash build_app.sh --install
```

Vérifications : `Brume --selftest` (le son), `--selftest-reseau` (vraies stations), `--selftest-sorties` (cartes son, en silence).

## Sources et droits

Annuaire : [Radio Browser](https://www.radio-browser.info), et la liste officielle de [SomaFM](https://somafm.com), radio sans publicité financée par ses auditeurs. Sons de terrain : [radio aporee maps](https://aporee.org/maps/), par archive.org ; la licence de chaque son s'affiche et reste dans la scène.
Sons de la vidéo, transformés par Brume : [cloches à Essen](https://archive.org/details/aporee_22636_26273) (Frank Schulte, domaine public), [pluie à Maribor](https://archive.org/details/aporee_14326_17332) (OR poiesis, domaine public), [ferry à Breskens](https://archive.org/details/aporee_42868_48871) (Vincent Duseigne, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)).

Une prise de radio reste soumise aux droits de l'œuvre diffusée : à vérifier avant de publier.

Idées de départ : Scaper (Sampleson), Radio To Drone (Matias Brunacci) et PaulStretch (Nasca Octavian Paul). Aucun code n'en est repris. Licence MIT.
