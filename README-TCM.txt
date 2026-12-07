Telephonie Configuration Manager (TCM)
CISSSBSL / DRI
========================================

DEMARRAGE
---------
Lancer TCM par TCM.cmd (recommande). Depuis la v3.12.4, lancer TCM.ps1
autrement (terminal, "Executer avec PowerShell") fonctionne aussi : le
script se relance tout seul en "powershell -File", le seul mode ou les
onglets Plan numeros / Index MAC / Index Poste se remplissent.


OU SONT LES FICHIERS
---------------------
- Villes.json, Sources.txt, Mac_Index.json, Poste_Index.json,
  Plan_numerotation.json (tous dans le sous-dossier config)
  -> a cote du script (meme dossier que TCM.ps1). PARTAGES entre tous les
     usagers d'un meme deploiement.

- Villes.json = la liste des villes affichees dans l'onglet Poste (un
  chemin complet par ville). Il n'y a AUCUNE detection automatique : seules
  les villes de ce fichier apparaissent. Cree vide au premier lancement,
  gere par le menu Fichier > Villes... (Ajouter / Retirer). Dans une ville,
  un sous-dossier n'est un etablissement que s'il contient extensions,
  modeles ou des fichiers <MAC>.cfg (sinon ignore).

- Preferences par utilisateur (theme, dernier dossier "Ouvrir...", etc.)
  -> %LOCALAPPDATA%\TCM\GestionDesPostes.prefs
     Propres a chaque personne/poste, pas partagees.

- Journal de demarrage (pour comprendre pourquoi ca prend du temps a
  s'ouvrir, ou diagnostiquer un probleme au lancement)
  -> %LOCALAPPDATA%\TCM\Logs\demarrage.log  (ecrase a chaque lancement --
     ne garde que le DERNIER demarrage, pas un historique)


DEPANNAGE RAPIDE
-----------------
- Onglets vides / grilles blanches -> version anterieure a 3.12.4 lancee
  sans TCM.cmd. Relance par TCM.cmd ou mets a jour.
- Demarrage ou ouverture d'onglet lente -> ouvre demarrage.log (voir plus
  haut), chaque ligne donne le temps ecoule (+XXXXms) depuis le debut -- ca
  montre quelle etape prend le plus de temps. Les onglets Plan numeros/
  Index MAC/Index Poste se chargent seulement a la premiere visite (pas au
  demarrage) -- une pause au premier clic dessus est normale sur un gros
  index.
- Aucune ville -> menu Fichier > Villes..., ajoute le dossier de chaque
  ville (Villes.json est vide au depart) et verifie que le dossier reseau
  est accessible.
- Pour retirer completement TCM d'un poste : supprimer le dossier
  %LOCALAPPDATA%\TCM\ (preferences, journal -- rien d'important n'y est
  stocke a long terme, tout se regenere).


PREREQUIS POUR TCM.PYW (version Python)
---------------------------------------
- Aucune bibliotheque pip a installer : TCM.pyw n'utilise que la
  bibliotheque standard de Python (tkinter, os, shutil, json, hashlib...).
- Python 3.8 ou plus ; 3.12 ou plus recommande (date de creation exacte des
  anciens .bak migres vers l'historique).
- tkinter doit etre present : avec l'installateur python.org, laisser
  cochee l'option "tcl/tk and IDLE". Verification : python -c "import tkinter"
- Lancer : double-clic sur TelConfigManager.cmd (recommande). Il lance TCM.pyw si
  Python et tkinter sont presents, sinon il bascule tout seul sur TCM.ps1
  (PowerShell, rien a installer). Sans lanceur : double-clic sur TCM.pyw, ou
  pythonw TCM.pyw  (python TCM.pyw pour voir les erreurs dans la console).
- Les usagers sans Python utilisent TCM.cmd (version PowerShell, TCM.ps1).


CORRECTION 1.3.2 : onglet Raccourci
-----------------------------------
- Ctrl+Z pendant la saisie d'une cellule n'efface plus le tableau ; hors saisie,
  les cellules saisies s'annulent une a la fois.
- Ctrl+C copie la ou les lignes choisies, sans les colonnes vides.


NOUVEAUTE 1.3.0 : index automatique
-----------------------------------
- TCM_Index.ps1 (ou TCM_Index.pyw) refait Poste_Index.json sans fenetre. Il
  utilise TCM.ps1 / TCM.pyw, places dans le meme dossier.
- IP des telephones non lues (celles deja connues sont conservees).
- Rien n'est ecrit si une ville est inaccessible, si une lecture echoue ou si
  le nombre de postes chute (-Forcer pour accepter une vraie baisse).
- Corrige dans TCM.ps1 : les IP des telephones se perdaient a la relecture de
  l'index.
- Sauvegarde (1.3.1) : avant d'ecrire, l'ancien index est copie dans
  backup\Index\Poste_Index_AAAAMMJJ-HHMMSS.json. Copies gardees 30 jours, puis
  supprimees par le programme (la plus recente est toujours gardee). Si la
  copie echoue, l'index n'est pas remplace. Pour restaurer : recopier le
  fichier voulu sur config\Poste_Index.json.
- Resultat : log\Actions_<compte>.log (erreurs : Erreurs_ps1_<compte>.log).
  Code de sortie 0 = reussi, 1 = echec.
- Planification sur le serveur, 6 h et 18 h (PowerShell ou cmd en
  administrateur ; remplacer DOMAINE\compte, le mot de passe est demande) :
    schtasks /Create /TN "TCM Index" /SC HOURLY /MO 12 /ST 06:00
      /RU DOMAINE\compte /RP *
      /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\CISSS\Code\TelConfigManager\TCM_Index.ps1"
  (a taper sur une seule ligne)


CORRECTION 1.2.3
----------------
- Poste libre : les ring groups, misc applications, features et autres usages du plan de
  composition sont verifies (dialplan show <no>@from-internal).


NOUVEAUTE 1.2.2
---------------
- Fenetre "Trouver un poste libre" : IP du PBX de la plage affichee ; un clic
  ouvre sa page des extensions.


CORRECTION 1.2.1
----------------
- Poste libre : un numero present comme username d'un peer, ou un peer
  realtime non charge (sip show peer <no> load), n'est plus annonce libre.


NOUVEAUTE 1.2.0
---------------
- Onglet Poste, bouton "Poste libre..." (et menu Edition > Trouver un poste
  libre...) : propose le prochain numero libre d'une plage du plan. Il doit
  etre absent de l'index et des dossiers x*****, et inconnu du PBX (sip show
  peers, sip show peer <no>, queue show <no>). Mot de passe root du PBX et
  ssh.exe requis. Voir la correction 1.2.3.


NOUVEAUTES RECENTES (0.34.7 a 0.34.14)
--------------------------------------
Onglet Poste
- Mot de passe des PBX : garde 2 minutes APRES SA DERNIERE UTILISATION (le
  delai repart a zero a chaque usage), au lieu de 2 minutes apres la saisie.
- Bouton "Ouvrir l'emplacement" : maintenant au-dessus de la zone "Fichier
  maitre", a droite.
- Bouton "Emplacement du basic" (Polycom seulement) : au-dessus de la zone
  "Fichier SIP", a droite ; ouvre l'Explorateur sur le <MAC>-basic.cfg.
- Choix de version Polycom : la version est le nom du dossier qui contient le
  fichier de APP_FILE_PATH. Les dossiers comme 6.48 ou Edge8.5.0 sont
  maintenant listes et peuvent etre remis sur un poste.

Onglet Raccourci
- Colonnes : boutons + et - a droite des cases de colonnes.
  + demande le nom (minuscules, chiffres, _) et le type : texte, numerique ou
  binaire (binaire = 0 / 1, defaut 0). - retire une colonne (confirmation).
  fn, ln, ct et sd sont obligatoires. La colonne loc (binaire) est ajoutee
  par defaut. La liste est gardee dans config/RacColonnes.json (partagee,
  lue par le .pyw et le .ps1). Retirer une colonne l'enleve aussi des
  fichiers raccourci ecrits ensuite ; l'historique d'annulation est vide.
- Si la colonne bw est retiree, les boutons BW affichent un message au lieu
  d'agir.
- Apercu d'import multi-postes : la colonne "Fichier" suit la largeur de la
  fenetre.
- Barre d'etat a droite : meme texte que les autres onglets.

Onglet Firmware
- Les dossiers de version comme 6.48 et Edge8.5.0 sont reconnus et tries.
- Un dossier vide ou illisible est maintenant affiche avec la note "vide" ou
  "illisible : (raison)" au lieu de disparaitre.

Divers
- Le bouton "Creer un poste..." est elargi (texte coupe dans la version PS1).


TCM MOBILE (TCM_mobile.pyw / TCM_mobile.ps1)
--------------------------------------------
Meme programme que TCM, a copier sur le poste d'un usager (un seul fichier,
n'importe quel dossier local). Il ne depend pas du dossier du script : il va
lire ses donnees sur le tftp.

- Donnees lues : \\10.220.32.4\tftp\TelConfigManager\config (Plan_numerotation,
  Mac_Index, Poste_Index, Villes, PBX_IP, Sources). L'historique et le journal
  reseau sont aussi ecrits dans \\10.220.32.4\tftp\TelConfigManager. Les
  preferences restent locales (%LOCALAPPDATA%\TCM).
- Lancer : double-clic sur TCM_mobile.pyw (Python + tkinter, voir plus haut),
  ou sur TCM_mobile.ps1 clic droit > "Executer avec PowerShell" (rien a
  installer). Pour une autre racine : parametre -DataRoot (ps1) ou
  --dataroot (pyw).
- Si le tftp est illisible (hors reseau CISSS / VPN absent) : un message
  affiche le chemin teste, avec 3 choix -- Oui = Reessayer, Non = Ouvrir le
  dossier, Annuler = Quitter. Le programme n'ouvre rien tant que les donnees
  ne sont pas lisibles.

Pour les mainteneurs :
- Ces deux fichiers sont GENERES par make_mobile.py a partir de TCM.pyw et
  TCM.ps1 : ne jamais les modifier a la main, modifier TCM.* puis relancer
  python make_mobile.py (l'adresse du tftp se change en haut de ce script).
- publish_release.py relance make_mobile.py avant d'empaqueter, et inclut les
  deux fichiers dans TCM.zip (release "TCM" du depot simon-roy27/SQBSL).
- Update.py n'est plus utilise. Toute copie de TCM (partage ou mobile local) verifie GitHub
  (release TCM), telecharge TCM.zip, s'installe et met aussi le partage
  \\10.220.32.4\tftp\TelConfigManager a jour. TCM.pyw / TCM.ps1 tournent toujours depuis
  le partage ; seules les versions mobile servent en local. Si GitHub est injoignable, une
  copie locale lit le partage.
  publish_release.py publie TCM.zip et TCM.ps1.version (assets separes) sur la release,
  et copie aussi les fichiers sur le partage s'il est joignable.
