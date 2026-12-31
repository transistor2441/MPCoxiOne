# MPCoxiOne

[English](README.md) · **Français**

Transforme l'**OXI ONE MK1** en surface de contrôle pour une **MPC autonome** (MPC OS 3.11) : clips, scènes,
mutes, transport, Q-Links, mixer et les 128 pads, avec les couleurs et les noms de la MPC sur l'OXI.

![Pages affichées par l'OXI ONE, rendues par la simulation](docs/apercu.png)

> **Testé** sur une MPC Live III (MPC OS 3.11.0) : clips, arrangement, scènes, mutes, pads, enregistrement et
> grille de steps. Les autres MPC n'ont pas été essayées : tes retours sont les bienvenus dans les
> [issues](https://github.com/transistor2441/MPCoxiOne/issues). Projet personnel, sans lien avec OXI Instruments ni Akai Professional.

Le projet a deux moitiés, à installer ensemble :

- un **firmware** pour l'OXI, bâti sur le [SDK d'OXI Instruments](https://github.com/transistor2441/OXI-ONE-MK1-SDK) ;
  il remplace le firmware d'origine (et donc ses modes génératifs) tant qu'il est installé ;
- un **script de contrôleur** Lua pour la MPC, qui décide du rôle de chaque pad et bouton.

| Dossier | Contenu |
|---|---|
| `install` | le firmware prêt à envoyer et l'outil d'envoi d'OXI |
| `mpc` | le dossier à copier sur la MPC |
| `firmware` | le code du firmware ; le protocole est décrit dans `proto.h` |
| `tests` | le firmware et le script reliés à une fausse MPC |

## Installer

Télécharge le projet : **Code > Download ZIP**, ou `git clone`.

### Avant de commencer

Sauvegarde tes projets OXI avec l'app OXI et garde le fichier du firmware officiel sous la main. Ce
firmware n'écrit jamais dans la mémoire des projets, mais une copie reste plus sûre.

### 1. Le firmware, sur l'OXI

Éteins l'OXI, tiens **Mute**, allume-le et branche-le à l'ordinateur. **Aucun disque n'apparaît** : l'OXI
devient un port MIDI nommé « OXI ONE FW Update ». Ferme l'app OXI et ton logiciel de musique.

Depuis le dossier du projet, sur macOS ou Linux :

```sh
cd install
python3 -m venv ~/oxi-venv
~/oxi-venv/bin/pip install python-rtmidi
~/oxi-venv/bin/python oxi_one_upload.py ports
~/oxi-venv/bin/python oxi_one_upload.py upload oxi_one_mpc.syx
```

La commande `ports` doit lister « OXI ONE FW Update » avant l'envoi. L'OXI redémarre ensuite tout seul et
attend la MPC. Envoie le `.syx` avec cet outil seulement : un logiciel SysEx ordinaire n'attend pas les
confirmations.

- **Port absent :** éteins vraiment l'OXI (il a une batterie), tiens Mute avant et pendant l'allumage, et
  essaie un autre câble : certains ne font que la charge.
- **`pip install` échoue sur Mac :** avec Python 3.13 ou plus, il faut `xcode-select --install`.

### 2. Le script, sur la MPC

1. Accède au disque interne de la MPC depuis l'ordinateur : par le réseau avec **Network SMB File Share**
   (Preferences > Enhancements), ou par USB en mode contrôleur.
2. Copie le dossier `mpc/OXI ONE MPC` entier dans `MPC Documents/Devices/`. Crée `Devices` s'il n'existe pas.
3. Éjecte le disque. Dans **Preferences > Enhancements**, active **Unverified Controller Scripts**. S'il
   était déjà actif, redémarre la MPC.

### 3. Brancher

Relie l'USB-C de l'OXI à un port USB-A de la MPC. Après une ou deux secondes, la MPC affiche « OXI ONE »
et les clips s'allument sur l'OXI.

### Revenir au firmware officiel

Tiens **Mute** à l'allumage et installe le firmware officiel de la même façon. Mute à l'allumage marche
toujours, même si un firmware est défectueux.

## Commandes

### Page Clips (bouton 1)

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

### Page Pads (Keyboard)

Les 128 pads de la piste : banques A à D en bas, E à H en haut. Shift = vélocité 127. Mute ouvre l'écran
Pad Mute de la MPC. Les flèches 16 et 64 changent de piste.

**Couleurs de MPCtakt** (firmware 1.3, script 1.11, MPCtakt 0.52). Le sampler
[MPCtakt](https://github.com/transistor2441/MPCtakt) envoie lui-même ses couleurs à l'OXI quand son option
**OXI Colors** (page MIDI) est allumée. Sur une piste dont le nom contient « MPCtakt », la page Pads les
montre. Banque A : les sons, plus sombres quand ils sont coupés. Banques C, E et G : les actions de la page
ouverte dans MPCtakt (GEN : Keep, nouveau son, son proche ; MUTE : mute en rouge, solo en jaune, mute tenu ;
KITS : les emplacements 1 à 48, l'actuel en blanc, les vides éteints ; SIMILAR : le pad, suivant, précédent ;
ailleurs : choisir, copier, coller). Banques B, D, F et H éteintes. Ailleurs, dans l'écran Pad Mute, ou 5 secondes après le dernier
envoi de MPCtakt (option coupée, plugin retiré), la page reprend les couleurs de la MPC. Allume l'option
dans une seule instance de MPCtakt. Réglages `taktColours` et `taktName` en haut du script.

### Page Steps (bouton 2)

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

### Encodeurs

Tourner règle les Q-Links. Appuyer sur l'encodeur 1 à 4 choisit le groupe de Q-Links. Mod passe au
mixer de la piste (volume, pan, send 1, send 2). Shift = réglage fin.

### Partout

Play, Stop (deux fois : retour au début), Rec = overdub, Shift + Rec = enregistrer, Shift + Play = tap
tempo, Shift + Stop = arrêter tous les clips, Undo, Shift + Undo = redo, Save, Load = navigateur,
Back = écran Matrix ou Main, Shift + Back = réglages de l'OXI.

## Si ça ne marche pas

- **L'OXI reste sur « attente du script » :** vérifie l'option Unverified Controller Scripts et que les
  deux fichiers sont dans le même dossier. Regarde ensuite le nom exact du port de l'OXI dans les
  réglages MIDI de la MPC : il doit figurer sur les lignes `input=` et `output=` de `oxiOneMpc.ini`.
- **Les pads jouent plusieurs pistes à la fois :** ces pistes sont armées. **Shift + dernier pad de la ligne 8**
  (vue Lancement) désarme toutes les pistes sauf celle qui est sélectionnée.
- **« Versions differentes » :** installe le firmware et le script de la même version du projet.
- **Tempo des clignotements :** ils suivent le BPM. Pour les caler exactement sur les temps, active
  l'envoi de l'horloge MIDI vers le port de l'OXI dans les réglages de synchro de la MPC.

- **La batterie de l'OXI baisse, branché à la MPC :** l'OXI peut demander plus de 500 mA, plus que ce que donne
  un port USB ordinaire. **Shift + Back** affiche la tension, « USB » si une alimentation est reconnue, et
  l'évolution sur 10 minutes. Si elle baisse, réduis la luminosité des pads (encodeur 1) ou intercale un hub
  USB **alimenté** entre la MPC et l'OXI. Sans « USB » à l'écran, change de câble ou de port.
- **« Oops! Your MPC recovered from an internal error » :** MPC 3.11.0 peut planter quand on désactive puis
  réactive Unverified Controller Scripts. Depuis le script 1.2 la manipulation passe, mais un redémarrage de
  la MPC reste le plus sûr. Après un plantage, elle coupe
  toutes les options d'Enhancements : réactive les scripts et, si tu t'en sers, le partage réseau.

## Personnaliser

Les premiers réglages de `oxiOneMpc.lua` se changent sans toucher au firmware : luminosité, accélération,
vue de démarrage, vélocité. Redémarre ensuite la MPC pour recharger le script.

## Compiler et tester

Il faut CMake, `arm-none-eabi-gcc` et le SDK avec ses sous-modules :

```sh
git clone --recursive https://github.com/transistor2441/OXI-ONE-MK1-SDK
cmake -S firmware -B build -DOXI_SDK=$PWD/OXI-ONE-MK1-SDK
cmake --build build
tests/run.sh $PWD/OXI-ONE-MK1-SDK      # gcc, pkg-config et liblua5.4-dev
```

## Suite prévue

- [x] Étape 1 : clips, arrangement, scènes, mutes, transport, Q-Links, mixer, pads
- [ ] Étape 2 : step sequencer et effets aux pads
- [ ] Étape 3 : moteur génératif qui tourne pendant le contrôle de la MPC. Première pièce (firmware 1.4, script 1.12) :
  le bouton **3** ouvre la page de [MPCbeatGen](https://github.com/transistor2441/MPCbeatGen) 0.3 (option OXI Control),
  qui la dessine et l'écoute lui-même par le port de l'OXI (pads et encodeurs sur le canal 13, CC 120 = page montrée).

## Crédits

`install/oxi_one_upload.py` vient du SDK d'OXI Instruments (licence MIT, `install/LICENCE-SDK-OXI.txt`), sur
lequel le firmware est bâti. La police de l'écran est la police X11 5x7, du domaine public.

## Remerciements

La page Steps s'appuie sur ce qu'ont mesuré et partagé [drj-io/MPC-Control](https://github.com/drj-io/MPC-Control)
et [sd88me/MPC-ForceLink](https://github.com/sd88me/MPC-ForceLink), une Akai Force qui pilote une MPC Live III.

## Licence

Le code de MPCoxiOne est sous licence MIT, voir [LICENSE](LICENSE). Le firmware compilé (`install/oxi_one_mpc.bin` et
`.syx`) contient aussi le SDK d'OXI Instruments, TinyUSB, les pilotes de STMicroelectronics, CMSIS et newlib, qui
gardent leurs licences : `install/LICENCE-SDK-OXI.txt` et `install/LICENCES-TIERCES.txt`.
