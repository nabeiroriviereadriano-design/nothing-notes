# Journal des versions

## 3.3.0

- **Rappels.** Sur une tâche suivie : *Rappel → Me le rappeler…* (date et
  heure). La notification arrive à l'heure, même application fermée, sur Android
  et Windows. Toucher la notification ouvre la page. Désactivable dans les
  paramètres.
- **Pages verrouillées.** *⋮ → Verrouiller la page…* : le titre et le contenu
  sont chiffrés (AES-256-GCM, clé dérivée de votre code) et l'ancien historique
  en clair est effacé. Ouverture par code, ou par empreinte / visage /
  Windows Hello si vous l'activez. Les pages se referment quand l'application
  passe en arrière-plan. Le même code s'utilise sur tous vos appareils.
- **Croquis.** Bloc *Croquis* (menu `/`) : dessin au doigt, à la souris ou au
  stylet. Trois couleurs, trois épaisseurs, gomme, annuler / rétablir.
  *Annoter l'image* dessine par-dessus une photo. Les croquis sont exportés en
  PDF, en HTML et en Markdown.
- **Notes audio et dictée.** Bloc *Note audio* : enregistrez un mémo, réécoutez-le
  dans la page, il se synchronise comme une pièce jointe. *Dictée* (bouton micro
  ou menu `/`) : vous parlez, le texte s'écrit.
- La synchronisation passe en version 3 : mettez à jour tous vos appareils (la
  mise à jour intégrée le propose).

## 3.2.0

- **Liens cliquables.** Au doigt, toucher un lien l'ouvre : adresse web dans le
  navigateur, lien vers une page dans l'application. Si vous êtes déjà en train
  de modifier ce bloc, le toucher place seulement le curseur, et le bouton
  « Ouvrir le lien » reste dans la barre d'outils. À la souris, `Ctrl+clic`
  ouvre le lien (`⌘+clic` sur Mac).
- Les adresses écrites telles quelles (`https://…`, `www.…`) sont reconnues comme
  des liens : soulignées en rouge et ouvrables, sans syntaxe particulière.
- Bases de données : les propriétés « Lien » ont un bouton pour ouvrir l'adresse.
- Par sécurité, seuls les liens web, mail et téléphone s'ouvrent.

## 3.1.0

- **Mises à jour depuis l'application.** Nothing Notes signale une nouvelle version
  (vérification une fois par jour, désactivable) et l'installe : téléchargement
  depuis GitHub avec vérification de l'empreinte SHA-256, puis sauvegarde
  automatique. Sur Windows, l'application se ferme, se met à jour et se relance
  seule. Sur Android, l'installateur du système demande confirmation.
- **Android : signature fixe.** Tous les APK sont désormais signés avec la même
  clé, donc chaque mise à jour s'installe par-dessus la précédente et garde les
  notes. Le passage de la 3.0 à la 3.1 demande encore une réinstallation : voir
  « Passer de la 3.0 à la 3.1 » dans le guide.
- Les sauvegardes faites avant une mise à jour apparaissent dans *Sauvegardes*.
  Les 5 plus récentes sont gardées.

## 3.0.0

Mise à jour **sans perte de données** : sauvegarde vérifiée avant migration,
contrôle complet après, remise en place automatique en cas d'écart (voir
[MIGRATION-3.0.md](MIGRATION-3.0.md)). Mode d'emploi : [GUIDE.md](GUIDE.md).

**Nouveau**
- Pages et sous-pages : arborescence, fil d'Ariane, récents, déplacement,
  duplication et corbeille en cascade, icône de page.
- Éditeur : Titre 3, blocs repliables, menu d'insertion `/` (grands boutons sur
  téléphone), glisser-déposer des blocs, `Ctrl+Maj+↑/↓`.
- Liens entre pages avec `@`, section « Mentionnée dans » (rétroliens), ouverture
  rapide `Ctrl+P`.
- Tâches : une case à cocher peut être suivie (statut, échéance, priorité) sans
  être dupliquée ; vue Tâches avec filtres (à faire, en cours, terminées, en
  retard).
- Bases de données légères : propriétés texte, nombre, date, case à cocher,
  statut, sélection et lien ; vues tableau, liste et calendrier ; tri, filtres,
  recherche ; modèles d'entrée ; lisibles sur téléphone.
- Modèles : note rapide, cours, réunion, projet, liste de tâches, journal, fiche
  de révision, et vos propres modèles. Un modèle ne remplace jamais le contenu
  existant.
- Import de fichiers Markdown ; partage Android entrant et sortant.
- Export TXT / Markdown / HTML / PDF des nouveaux blocs, des propriétés et des
  bases.
- Sauvegardes : création manuelle, liste, restauration (l'état remplacé est
  lui-même sauvegardé).
- Accents rouges, utilisés avec parcimonie : bouton +, élément actif, priorités,
  tâches en retard, alertes. Textes rouges éclaircis en thème sombre pour rester
  lisibles.
- Calendrier et sélecteurs de date en français.

**Sécurité des données**
- Les champs inconnus (version future) sont conservés partout.
- L'éditeur ouvert ne peut plus réécrire un champ modifié ailleurs (menu, autre
  appareil).
- La synchronisation refuse un appareil 2.0, qui effacerait les nouveaux champs,
  et affiche un message clair. Il faut mettre à jour les deux appareils.
- Le compteur du journal de synchronisation ne recule jamais, même après une
  restauration.

## 2.0.0

Synchronisation directe entre appareils sur le réseau local, par code à 6
chiffres, chiffrée ; plus de compte ni de serveur.

## 1.0.0

Première version.
