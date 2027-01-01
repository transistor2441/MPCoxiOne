# MPCoxiOne : manuel d'utilisation

[English](MANUAL.md) · **Français** · [Retour au README](../README.fr.md)

Firmware 1.5, script 1.14. MPCoxiOne est **en développement** : les commandes peuvent encore changer. Testé sur une MPC Live
III uniquement. Les lignes se comptent depuis le haut : la ligne 1 est la plus haute, la ligne 8 la plus basse.

## Faciles à confondre

| Ces gestes | Différence |
|---|---|
| **Rec** / **Shift + Rec** | L'overdub ajoute à ce qui existe / un enregistrement normal. |
| **Ligne 7** / **Mute tenu + ligne 7** | Mute tout de suite / prépare plusieurs mutes, appliqués quand tu relâches Mute. |
| **Ligne 8** / **Shift + ligne 8** / **Mute tenu + ligne 8** | Arrête les clips de la piste / arme la piste / solo. |
| **Shift + Paste** | Efface le clip. Ne colle rien. |
| **Stop** / **Shift + Stop** | Arrête le transport / arrête les clips. |

## Tous les boutons

| Bouton | Appui | Avec Shift |
|---|---|---|
| **1** | page Clips | |
| **2** | page Steps ; encore : relit la grille | affiche l'état du script |
| **3** | page de [MPCbeatGen](https://github.com/transistor2441/MPCbeatGen) ; encore : page Clips | |
| **4** | rien pour l'instant (« Effets: plus tard ») | |
| **Keyboard** (Preview) | page Pads ; encore : page Clips | réglages du clavier : gamme, accords… |
| **Arranger** | vue Lancement / vue Clips | |
| **Play** | lecture / arrêt | tap tempo |
| **Stop** | arrêt ; à l'arrêt, retour au début | arrête tous les clips |
| **Rec** | overdub ; encore : termine l'enregistrement | enregistre |
| **Undo** | annuler | rétablir |
| **Copy** | tenu + clip ou scène : copier. Seul : oublier la copie | tenu + clip : dupliquer |
| **Paste** | tenu + clip ou scène : coller | tenu + clip : effacer |
| **Mute** | tenu + lignes 7 et 8 : mutes groupés, solo. Page Pads : écran Pad Mute de la MPC | |
| **Save** | écran Save de la MPC | |
| **Load** | navigateur de la MPC | |
| **Back** | écran Matrix / écran Main | réglages de l'OXI |
| **Mod** | encodeurs : Q-Links / mixer de la piste | |
| **Encodeurs 1 à 4** (appui) | groupe de Q-Links 1 à 4 | |
| **Flèches** | déplacent la fenêtre ; tenir pour répéter | d'une page |

Les autres boutons ne font rien sur les pages Clips, Pads et Steps. Sur la page 3, MPCbeatGen utilise RANDOM, UNDO, INIT
et les flèches : voir [son README](https://github.com/transistor2441/MPCbeatGen/blob/main/README.fr.md#piloter-avec-loxi-one-03).

## Page Clips (bouton 1)

Au démarrage, la vue **Lancement** montre l'arrangement en haut, les scènes à droite et 15 pistes × 5 clips.
**Arranger** passe à la vue **Clips** (16 pistes × 6 clips) et revient ; depuis la page Pads, il ramène à la
vue Lancement.

| Geste | Effet |
|---|---|
| Pad blanc, ligne 1 (vue Lancement) | rendre la piste à l'arrangement ; dernier pad : toutes les pistes |
| Pad, colonne 16 (vue Lancement) | lancer la scène ; ligne 7 : tout démuter ; ligne 8 : tout arrêter (avec Shift : désarmer les autres pistes) |
| Pad, autres lignes au-dessus des mutes | lancer le clip |
| Pad, ligne 7 | mute de la piste (sombre = mutée) |
| Pad, ligne 8 | arrêter les clips de la piste |
| Shift + clip | sélectionner ; sur un emplacement vide, créer un clip |
| Shift + ligne 7 / ligne 8 | sélectionner / armer la piste |
| Mute tenu + ligne 7 | préparer plusieurs mutes, appliqués ensemble en relâchant |
| Mute tenu + ligne 8 | solo |
| Rec tenu + clip | overdub dans ce clip (avec Shift : enregistrer). N'arme que cette piste ; plusieurs clips dans le même appui s'ajoutent |
| Copy + clip, puis Paste + clip | copier, coller. Copy seul : oublier la copie |
| Shift + Copy + clip | dupliquer dans le prochain emplacement libre dessous |
| Shift + Paste + clip | effacer (Undo pour revenir) |
| Flèches 16 32 48 64 | déplacer la fenêtre ; avec Shift, d'une page. La vue Matrix de la MPC suit, et inversement |
| Shift + scène | capturer les clips en cours dans une nouvelle scène |

## Page Pads (Keyboard)

Les 128 pads de la piste : banques A à D en bas, E à H en haut. Shift = vélocité 127. Mute ouvre l'écran
Pad Mute de la MPC. Les flèches 16 et 64 changent de piste.

### Le clavier de l'OXI (firmware 1.5, script 1.14)

Sur une piste Plugin, Keygroup, MIDI ou CV, l'OXI joue ses propres notes, sans passer par Pad Perform. Les toniques ont la
couleur de la piste ; un pad tenu éclaire les autres pads qui jouent la même note. Flèches 48 et 32 : octave.

**Shift + Keyboard** ouvre les réglages sur les 4 encodeurs, encore : le second écran, encore : fermer. On continue à jouer
pendant les réglages.

| Écran | Encodeur 1 | 2 | 3 | 4 |
|---|---|---|---|---|
| 1 | **Type** | **Tonique** | **Gamme** (20) | **Octave** (-2 à 6) |
| 2 | **Disposition** | **Accord** | **Voicing** | **Velocite** |

- **Type.** *Notes* : seulement la gamme. *Chromatic* : toutes les notes, celles hors gamme sombres. *Chords* : accords de la
  gamme. *Chrom Chords* : le même accord partout. *Progressions* : une progression par ligne (de bas en haut 1-5-6-4,
  1-6-4-5, 6-4-1-5, 2-5-1-6, 1-4-5-4, 1-7-6-7, 1-3-4-5, 4-5-3-6), par groupes de 4 pads : simple, avec septièmes,
  renversée, à l'octave. *MPC* : les pads de la MPC, qui suivent Pad Perform.
- **Disposition.** *Quartes*, *Octaves* (une par ligne), *Pads 4x4* (les banques de la MPC), *Piano*.
- La tonique et la gamme sont communes aux pistes ; le reste est gardé pour chaque piste. Un script ne peut rien
  enregistrer : ces choix reviennent au départ au redémarrage de la MPC. Le départ se règle en haut du script.
- **Règle MPCtakt.** Sur une piste Plugin dont le nom contient « MPCtakt » : Chromatic, C, Pads 4x4, première note C-2. Le
  script ne voit pas le plugin, seulement le nom de la piste.
- La piste doit recevoir le MIDI de l'OXI (entrée MIDI « All Ports »). Une piste Drum garde les pads de la MPC.
- La page Steps passe toujours par les pads de la MPC, donc par Pad Perform.
- Avec un firmware avant 1.5, Shift + Keyboard ouvre la fenêtre Pad Perform de la MPC.

**Couleurs de MPCtakt** (firmware 1.3, script 1.11, MPCtakt 0.52). Le sampler
[MPCtakt](https://github.com/transistor2441/MPCtakt) envoie lui-même ses couleurs à l'OXI quand son option
**OXI Colors** (page MIDI) est allumée. Sur une piste dont le nom contient « MPCtakt », la page Pads les
montre. Banque A : les sons, plus sombres quand ils sont coupés. Banques C, E et G : les actions de la page
ouverte dans MPCtakt (GEN : Keep, nouveau son, son proche ; MUTE : mute en rouge, solo en jaune, mute tenu ;
KITS : les emplacements 1 à 48, l'actuel en blanc, les vides éteints ; SIMILAR : le pad, suivant, précédent ;
ailleurs : choisir, copier, coller). Banques B, D, F et H éteintes. Ailleurs, dans l'écran Pad Mute, ou 5 secondes après le dernier
envoi de MPCtakt (option coupée, plugin retiré), la page reprend les couleurs de la MPC. Allume l'option
dans une seule instance de MPCtakt. Réglages `taktColours` et `taktName` en haut du script.

## Page Steps (bouton 2)

La grille du clip sélectionné : 8 pads de la MPC (le plus grave en bas) × 16 steps, une mesure à la fois. Les
notes déjà présentes s'affichent dans la couleur du pad. La ligne bleutée est le pad choisi sur la MPC.

| Geste | Effet |
|---|---|
| Pad | ajouter ou enlever la note |
| Shift + pad | écouter et choisir ce pad de la MPC |
| Flèches 16 / 64 (gauche, droite) | mesure précédente, suivante. À gauche sur la mesure 1 : recaler |
| Flèches 48 / 32 (bas, haut) | 8 pads plus bas, plus haut ; avec Shift, 16 |
| Shift + gauche | la grille suit la mesure jouée (au démarrage) |
| Shift + droite, ou gauche / droite pendant la lecture | rester sur une mesure |
| Bouton 2 | relire la grille |
| Shift + bouton 2 | afficher l'état du script, utile pour signaler un problème |

Sur un emplacement vide, la première note crée le clip.

Un script ne peut pas lire directement les notes d'un clip. Il choisit donc chaque pad par une frappe presque
muette, puis lit les lumières des 16 boutons de steps de la MPC. Ce qui est lu reste en mémoire : changer de
mesure ne frappe plus aucun pad. À la première lecture, « Lecture muette: oui » indique que la MPC accepte une
frappe sans aucun son ; le script relit alors tout seul ce qui change sur la MPC. Avec « non », il ne lit rien de
lui-même pendant la lecture, et une page nouvelle peut couper brièvement un son.

- Sur les écrans Mute, Matrix, Step Sequencer et Next Sequence de la MPC, une frappe de pad ferait autre chose :
  l'OXI n'y lit rien, et passe sur Main quand tu écris sur un autre pad. Les autres écrans conviennent.
- L'OXI met les 16 boutons de steps de la MPC en mode **Lock** (Shift + Next sur la MPC), indispensable pour la
  lecture. Pour revenir ensuite au mode Follow sur la MPC : Shift + Prev.
- Pendant un enregistrement, la grille n'est pas relue et seul le pad choisi est modifiable.
- Coupe **Full Level** sur la MPC, sinon les frappes de lecture pourraient s'entendre.
- Les steps sont des doubles croches en 4/4.
- La MPC ne donne pas la longueur du clip. L'OXI l'apprend quand le clip joue, au plus tard après un tour complet
  (« 1/4 » remplace « 1/? » à l'écran). À l'arrêt, une mesure identique à la précédente sur les 8 pads est prise
  pour la fin ; appuie encore sur la flèche dans les 3 secondes pour continuer.
- Si tu allonges un clip sur la MPC, la nouvelle longueur est apprise en jouant. À l'arrêt, appuie deux fois sur la
  flèche droite.
- `readLevel` et `quietLevel`, en haut de `oxiOneMpc.lua`, règlent la force des frappes de lecture.

## Encodeurs

Tourner règle les Q-Links. Appuyer sur l'encodeur 1 à 4 choisit le groupe de Q-Links. Mod passe au
mixer de la piste (volume, pan, send 1, send 2). Shift = réglage fin.

## Partout

Play, Stop (deux fois : retour au début), Rec = overdub, Shift + Rec = enregistrer, Shift + Play = tap
tempo, Shift + Stop = arrêter tous les clips, Undo, Shift + Undo = redo, Save, Load = navigateur,
Back = écran Matrix ou Main, Shift + Back = réglages de l'OXI.

## Réglages de l'OXI (Shift + Back)

Back quitte cette page. Les changements durent jusqu'à l'extinction de l'OXI ; pour les garder, règle-les dans le script.

| Encodeur | À l'écran | Ce qu'il règle |
|---|---|---|
| 1 | Pads | Luminosité des pads, 5 à 100 %. Plus bas, la batterie dure plus. |
| 2 | Boutons | Luminosité des boutons, 0 à 7. |
| 3 | Ecran | Luminosité de l'écran. |
| 4 | Vitesse | Accélération des encodeurs, x1 à x4. |
| 4, tenu 2 s | mise a jour | Redémarre l'OXI en mode **mise à jour du firmware**. |

La ligne du bas montre la batterie : charge, tension, « USB » si une alimentation est reconnue, et l'évolution sur 10
minutes.

## Réglages du script

En haut de `oxiOneMpc.lua`. Redémarre la MPC après un changement.

| Réglage | Défaut | Ce qu'il fait |
|---|---|---|
| `padLevel` | 45 | Luminosité des pads, 5 à 100. |
| `buttonLevel` | 1 | Luminosité des boutons, 0 à 7. |
| `contrast` | 127 | Luminosité de l'écran, 0 à 127. |
| `acceleration` | 2 | Encodeurs : 0 aucune, 3 forte. |
| `launchView` | true | Démarre dans la vue Lancement ; false : vue Clips. |
| `followScreen` | true | La fenêtre de l'OXI et la vue Matrix de la MPC se déplacent ensemble. |
| `selectOnLaunch` | false | true : lancer un clip sélectionne aussi sa piste. |
| `padVelocity` | 100 | Vélocité sur la page Pads. |
| `showWindow` | false | Affiche un cadre « OXI » sur la MPC. Laisse-le éteint : MPC 3.11.0 peut planter quand le script est rechargé. |
| `quietLevel`, `readLevel` | 0.003, 0.01 | Force des frappes qui lisent la page Steps. |
| `qlinkColumns` | true | Mêmes groupes de 4 Q-Links que la MPC ; false : par lignes. |
| `keysType`, `keysRoot`, `keysScale`, `keysOctave`, `keysLayout` | Notes, C, Major, 1, Quartes | Clavier au démarrage. |
| `taktColours`, `taktName` | true, "MPCtakt" | Couleurs de MPCtakt sur la page Pads, pour les pistes dont le nom contient ce texte. |
