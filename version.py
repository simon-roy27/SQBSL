"""
Crée par Simon Roy
Denière modification : 2026-12-07

"""
VERSION = "0.0.7"
import re
import sys
from pathlib import Path
from datetime import date


def traiter_fichier(fichier):
    # Vérifier que le fichier existe
    if not fichier.is_file():
        print(f"ERREUR : fichier introuvable : {fichier}")
        return False

    # Lire en octets : garde le BOM et les fins de ligne (TCM.ps1 est en UTF-8 avec BOM)
    contenu = fichier.read_bytes().decode("utf-8")

    # ============================================================
    # VERSION
    # ============================================================

    pattern_version = r'(^\s*(?:\$script:)?VERSION\s*=\s*["\'])(\d+)\.(\d+)\.(\d+)(["\'])'

    match_version = re.search(
        pattern_version,
        contenu,
        re.MULTILINE
    )

    if not match_version:
        print(f"ERREUR : aucune ligne VERSION trouvée dans {fichier}")
        return False

    # Récupérer la version actuelle
    majeur = int(match_version.group(2))
    mineur = int(match_version.group(3))
    patch = int(match_version.group(4))

    ancienne_version = f"{majeur}.{mineur}.{patch}"

    # Incrémenter de 0.0.1
    patch += 1

    nouvelle_version = f"{majeur}.{mineur}.{patch}"

    # Modifier la version
    contenu = re.sub(
        pattern_version,
        rf'\g<1>{nouvelle_version}\g<5>',
        contenu,
        count=1,
        flags=re.MULTILINE
    )

    # ============================================================
    # DATE DE DERNIÈRE MODIFICATION
    # ============================================================

    aujourd_hui = date.today().strftime("%Y-%m-%d")

    pattern_date = r'(^\s*(?:Denière|Dernière) modification\s*[:=]\s*)\d{4}-\d{2}-\d{2}'

    match_date = re.search(
        pattern_date,
        contenu,
        re.MULTILINE
    )

    if not match_date:
        print(f"ERREUR : aucune ligne 'Denière modification' trouvée dans {fichier}")
        return False

    # Modifier la date
    contenu = re.sub(
        pattern_date,
        rf'\g<1>{aujourd_hui}',
        contenu,
        count=1,
        flags=re.MULTILINE
    )

    # ============================================================
    # SAUVEGARDE
    # ============================================================

    fichier.write_bytes(contenu.encode("utf-8"))

    print(f"{fichier}")
    print(f"    Version : {ancienne_version} -> {nouvelle_version}")
    print(f"    Date    : {aujourd_hui}")

    return True


DOSSIER = Path(__file__).resolve().parent
FICHIERS_TCM = ("TCM.pyw", "TCM.ps1")
FICHIERS_MOBILES = ("TCM_mobile.pyw", "TCM_mobile.ps1")


def regenerer_derives():
    """Mobiles (copies generees de TCM.*) et TCM.ps1.version, que TCM lit pour savoir s'il y a une mise a jour."""
    sys.path.insert(0, str(DOSSIER))
    import make_mobile
    make_mobile.generer_py()
    make_mobile.generer_ps()
    texte = (DOSSIER / "TCM.ps1").read_bytes().decode("utf-8-sig")
    version = re.search(r'^\$script:VERSION\s*=\s*"(\d+\.\d+\.\d+)"', texte, re.MULTILINE).group(1)
    (DOSSIER / "TCM.ps1.version").write_bytes(version.encode("utf-8"))
    print(f"TCM.ps1.version regenere ({version}).")
    return version


def verifier_mobiles(version):
    """Les mobiles sont regeneres : on controle qu'ils portent bien la meme version et la meme date que TCM.*."""
    ok = 0
    for nom in FICHIERS_MOBILES:
        texte = (DOSSIER / nom).read_bytes().decode("utf-8")
        m = re.search(r'^\s*(?:\$script:)?VERSION\s*=\s*["\'](\d+\.\d+\.\d+)["\']', texte, re.MULTILINE)
        d = re.search(r'^\s*(?:Denière|Dernière) modification\s*[:=]\s*(\d{4}-\d{2}-\d{2})', texte, re.MULTILINE)
        bon = bool(m) and m.group(1) == version and bool(d) and d.group(1) == date.today().strftime("%Y-%m-%d")
        print(f"\n{DOSSIER / nom}\n    Version : {m.group(1) if m else '?'}  Date : {d.group(1) if d else '?'}  {'(regenere)' if bon else 'ERREUR'}")
        ok += bon
    return ok


def main():
    # Sans parametre : tous les TCM (TCM.pyw, TCM.ps1 + mobiles et .version derives)
    tcm = len(sys.argv) < 2
    fichiers = [str(DOSSIER / n) for n in FICHIERS_TCM] if tcm else sys.argv[1:]

    succes = 0
    erreurs = 0

    # Traiter chaque fichier
    for nom_fichier in fichiers:
        print()

        fichier = Path(nom_fichier)

        if traiter_fichier(fichier):
            succes += 1
        else:
            erreurs += 1

    if tcm and not erreurs:
        version = regenerer_derives()
        mobiles_ok = verifier_mobiles(version)
        succes += mobiles_ok
        erreurs += len(FICHIERS_MOBILES) - mobiles_ok

    # Résumé
    print()
    print("=" * 50)
    print(f"Fichiers traités : {succes}")
    print(f"Erreurs          : {erreurs}")
    print("=" * 50)

    input("\nAppuyez sur une touche pour continuer...")

if __name__ == "__main__":
    main()