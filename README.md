# Folders

A native macOS file browser with a built-in storage cleaner. SwiftUI, no dependencies.
**[Français plus bas ↓](#français)**

- **Browse** like Finder: sidebar, back/forward, icon and list views, group by kind or date, Quick Look thumbnails, `⌘L` to type a path.
- **Folder tiles** that show item count and size at a glance; loose files stacked by kind.
- **Storage inspector** on the right: what takes the space in the current folder, plus suggestions (installers for apps you already have, large untouched files) and a one-click *Tidy*.
- **Storage screen** (click your Mac at the bottom of the sidebar): breaks down "System Data" — Time Machine local snapshots, developer caches, app caches, logs, purgeable space, swap.
- **Leftovers cleaner**: finds data, settings, caches, login items *and* Privacy & Security permissions left behind by apps you deleted. Grouped per app, with what you lose if you remove each one.
- **Nothing is deleted outright** — everything goes to the Trash so you can undo.

> UI is currently in French.

## Build

Requires macOS 15+ and Xcode (for `actool`).

```sh
./build-app.sh          # builds Folders.app next to the script
open Folders.app
```

Then grant **Full Disk Access** (System Settings → Privacy & Security) for complete storage numbers and to detect leftover permissions.

`swift run` also works for quick iteration.

## Status

Personal project, early stage. Not sandboxed, not notarized, not on the App Store.

---

## Français

Un navigateur de fichiers natif pour macOS avec un nettoyeur de stockage intégré. SwiftUI, aucune dépendance.

- **Navigation** façon Finder : barre latérale, précédent/suivant, vue icônes et liste, regroupement par type ou par date, vignettes Quick Look, `⌘L` pour taper un chemin.
- **Tuiles de dossiers** avec nombre d'éléments et taille ; fichiers en vrac empilés par type.
- **Inspecteur de stockage** à droite : ce qui prend de la place dans le dossier, suggestions (installeurs d'apps déjà installées, gros fichiers oubliés) et bouton *Ranger*.
- **Écran Stockage** (clic sur votre Mac en bas de la barre latérale) : détaille les « Données système » — instantanés Time Machine, caches développeur, caches d'apps, journaux, espace purgeable, swap.
- **Nettoyeur de restes** : retrouve données, réglages, caches, lancements automatiques *et* autorisations de Confidentialité laissés par les apps supprimées. Regroupés par app, avec ce que vous perdez en les supprimant.
- **Rien n'est supprimé définitivement** : tout part à la Corbeille.

### Compiler

macOS 15+ et Xcode requis.

```sh
./build-app.sh
open Folders.app
```

Puis autorisez l'**Accès complet au disque** (Réglages Système → Confidentialité et sécurité).

## License

MIT
