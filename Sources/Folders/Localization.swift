import Foundation

/// The app is written in French; English is used when the Mac's preferred language isn't French.
let isFrench: Bool = (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")

/// Pick the French or English text.
func L(_ fr: String, _ en: String) -> String { isFrench ? fr : en }

/// "3 fichiers" / "1 file"
func plural(_ n: Int, _ frOne: String, _ frMany: String, _ enOne: String, _ enMany: String) -> String {
    "\(n) " + (isFrench ? (n > 1 ? frMany : frOne) : (n == 1 ? enOne : enMany))
}

/// Translate a fixed French string (used where the text lives in an enum or a table).
func tr(_ fr: String) -> String {
    isFrench ? fr : (english[fr] ?? fr)
}

private let english: [String: String] = [
    // Sidebar & navigation
    "Favoris": "Favorites", "Emplacements": "Locations", "Bureau": "Desktop", "Téléchargements": "Downloads",
    "Documents": "Documents", "Applications": "Applications", "Corbeille": "Trash", "Réseau": "Network",
    "Aller": "Go", "Précédent": "Back", "Suivant": "Forward", "Dossier parent": "Enclosing Folder", "Départ": "Home",
    "Stockage": "Storage", "Stockage (⇧⌘S)": "Storage (⇧⌘S)", "Éjecter": "Eject",
    "Par icônes": "as Icons", "Par liste": "as List", "Icônes": "Icons", "Liste": "List", "Présentation": "View", "Par colonnes": "as Columns", "Colonnes": "Columns", "Fichiers": "Files", "Trier par": "Sort By", "Trier les éléments": "Sort items", "Date de dernière ouverture": "Date Last Opened", "Date de l'ajout": "Date Added", "Date de création": "Date Created", "Analyse en cours…": "Analyzing…",
    "Changer la présentation": "Change the item view", "Grouper": "Group", "Grouper par": "Group By",
    "Grouper les éléments": "Group items",
    "Afficher l'inspecteur": "Show Inspector", "Masquer l'inspecteur": "Hide Inspector",
    "Afficher ou masquer l'inspecteur (⌥⌘I)": "Show or hide the inspector (⌥⌘I)",
    "Afficher la barre du chemin": "Show Path Bar", "Masquer la barre du chemin": "Hide Path Bar",
    "Afficher les fichiers cachés": "Show Hidden Files", "Masquer les fichiers cachés": "Hide Hidden Files",
    "Aller au dossier": "Go to folder", "⌘L pour taper un chemin": "⌘L to type a path",
    "Dossier vide": "Empty Folder", "Ouvrir": "Open", "Afficher dans le Finder": "Show in Finder",
    "Copier le chemin": "Copy Path", "Mettre à la corbeille": "Move to Trash", "Afficher": "Show",
    "Nom": "Name", "Date de modification": "Date Modified", "Taille": "Size", "Type": "Kind", "Date": "Date",
    "Aucun": "None", "Par type": "By Kind",
    // Kinds
    "Dossiers": "Folders", "Vidéos": "Videos", "Images": "Images", "PDF": "PDFs", "Installeurs": "Installers",
    "Archives": "Archives", "Audio": "Audio", "Code": "Code", "Apps": "Apps", "Autres": "Other",
    // Dates
    "Aujourd'hui": "Today", "Hier": "Yesterday", "7 jours précédents": "Previous 7 Days",
    "30 jours précédents": "Previous 30 Days", "Plus tôt cette année": "Earlier This Year",
    // Inspector
    "au total": "in all", "Ce qui prend de la place": "What takes the space", "Suggestions": "Suggestions",
    "Afficher moins": "Show less", "Nettoyer": "Clean Up", "Plus de 200 Mo, pas ouvert depuis 3 mois.": "Over 200 MB and untouched for 3 months.",
    "Ces apps sont déjà installées.": "These apps are already installed.",
    "Les fichiers vont dans Vidéos, Images, PDF… à l'intérieur de ce dossier. Rien n'est supprimé.":
        "Files move into Videos, Images, PDFs… inside this folder. Nothing is deleted.",
    // Storage
    "Ce Mac": "This Mac", "Vos fichiers et apps": "Your files & apps", "Données système cachées": "Hidden system data",
    "Libre": "Free", "Ce qu'il y a vraiment dedans": "What's really in there", "Analyse…": "Scanning…",
    "Instantanés locaux": "Local snapshots", "Alléger": "Thin now", "Supprimable": "Safe to clear",
    "À vérifier": "Review", "Se vide seul": "Clears itself", "Se vide au redémarrage": "Clears on restart",
    "Caches développeur": "Developer caches", "Xcode, simulateurs, npm, Homebrew… Recréés au besoin.": "Xcode, simulators, npm, Homebrew… Rebuilt on demand.",
    "Caches des apps": "App caches", "Fichiers temporaires pour charger plus vite. Recréés au besoin.": "Temporary files that make apps load faster. Rebuilt on demand.",
    "Restes d'apps supprimées": "Leftovers from deleted apps",
    "Données, réglages et autorisations d'apps désinstallées.": "Data, settings and permissions from uninstalled apps.",
    "Journaux": "Logs", "Fichiers de diagnostic que personne ne lit.": "Diagnostic files nobody reads.",
    "Déjà supprimé, mais prend encore de la place.": "Already deleted, still taking space.",
    "Espace purgeable": "Purgeable space", "macOS le libère tout seul quand il en a besoin.": "macOS frees it on its own when it needs room.",
    "Fichiers d'échange": "Swap files", "Mémoire virtuelle. Diminue après un redémarrage.": "Virtual memory. Shrinks after a restart.",
    "Les apps recréent ces fichiers quand elles en ont besoin. Récupérables dans la Corbeille.": "Apps rebuild these files when they need them. You can restore them from the Trash.",
    "Vider la corbeille ? C'est définitif.": "Empty the Trash? This can't be undone.", "Vider la corbeille": "Empty Trash",
    "Autorisez l'accès complet au disque pour des chiffres exacts.": "Grant Full Disk Access for complete numbers.",
    "Ouvrir les Réglages": "Open Settings",
    "supprimables sans risque, envoyés à la Corbeille pour pouvoir annuler.": "safe to clear, sent to the Trash so you can undo.",
    // Leftovers
    "Données (Application Support)": "Data (Application Support)", "Conteneur": "Container", "Conteneur partagé": "Shared container",
    "Caches": "Caches", "Réglages": "Settings", "État des fenêtres": "Window state", "Données web": "Web data",
    "Lancement automatique": "Login item",
    "Comptes, projets, historique. Perdus si vous réinstallez l'app.": "Accounts, projects, history. Lost if you reinstall the app.",
    "Vos réglages. L'app repartira de zéro si vous la réinstallez.": "Your settings. The app starts from scratch if you reinstall it.",
    "Sans risque : rien d'important.": "Safe: nothing important.",
    "Tâche de fond qui tente encore de se lancer. À supprimer.": "A background task still trying to launch. Remove it.",
    "Quand on met une app à la corbeille, macOS garde ses données, ses réglages et ses autorisations. Voici ce qui traîne encore.":
        "When you trash an app, macOS keeps its data, settings and permissions. Here's what's still lying around.",
    "Contient vos données : perdues si vous réinstallez l'app": "Holds your data: lost if you reinstall the app",
    "Contient vos données : comptes, projets, réglages. Perdus si vous réinstallez l'app.": "Holds your data: accounts, projects, settings. Lost if you reinstall the app.",
    "Autorisation encore active dans Confidentialité": "Permission still granted in Privacy",
    "Recherche des restes…": "Looking for leftovers…", "Rien à nettoyer": "Nothing to clean",
    "Aucun reste d'app désinstallée.": "No leftovers from uninstalled apps.",
    "Tout sélectionner": "Select All", "Tout désélectionner": "Deselect All", "Fermer": "Close",
    "Les fichiers vont dans la Corbeille : vous pouvez les récupérer tant qu'elle n'est pas vidée. Les autorisations de Confidentialité seront retirées.":
        "Files go to the Trash: you can restore them until it's emptied. Privacy permissions will be revoked.",
    "Confidentialité et sécurité": "Privacy & Security",
    // Privacy services
    "Caméra": "Camera", "Micro": "Microphone", "Enregistrement de l'écran": "Screen Recording", "Accessibilité": "Accessibility",
    "Accès complet au disque": "Full Disk Access", "Automatisation": "Automation", "Surveillance de la saisie": "Input Monitoring",
    "Contrôle de l'ordinateur": "Remote Control", "Dossier Bureau": "Desktop Folder", "Dossier Documents": "Documents Folder",
    "Dossier Téléchargements": "Downloads Folder", "Photos": "Photos", "Contacts": "Contacts", "Calendrier": "Calendar",
    "Rappels": "Reminders", "Fournisseur de fichiers": "File Provider", "Bluetooth": "Bluetooth",
]
