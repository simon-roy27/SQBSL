#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
publish_release.py -- empaquete les fichiers de TCM (voir FICHIERS ci-dessous)
dans une seule archive ZIP et la publie/ecrase sur la release GitHub "TCM" du
depot simon-roy27/SQBSL :
https://github.com/simon-roy27/SQBSL/releases/tag/TCM

Un seul asset (ZIP_NOM) est publie -- si un asset du meme nom existe deja sur
cette release, il est supprime puis republie (l'API GitHub ne permet pas
d'ecraser un asset en place). Si la release "TCM" n'existe pas encore, elle
est creee. TCM (lance depuis le partage) telecharge ce ZIP et le dezippe avant de comparer les
versions -- voir ce fichier.

Necessite un jeton d'acces personnel GitHub (Personal Access Token) avec
la permission "repo" (classique) ou "Contents: Read and write" sur le
depot SQBSL (fine-grained), fourni via la variable d'environnement
GITHUB_TOKEN -- rien n'est ecrit en dur dans ce fichier. Si GITHUB_TOKEN est
absent ou refuse par GitHub, le jeton de la session `gh auth login` est utilise.

Usage (PowerShell) :
    $env:GITHUB_TOKEN = "ghp_xxx"
    python publish_release.py

Aucune dependance externe (urllib/zipfile de la bibliotheque standard
seulement), comme le reste de la suite.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
import zipfile

REPO = "simon-roy27/SQBSL"
TAG = "TCM"
API = "https://api.github.com"

# Fichiers a empaqueter dans le ZIP : nom local (dans ce dossier) -> nom dans l'archive.
FICHIERS = ["TCM.ps1", "TCM.ps1.version", "TCM.pyw", "TCM_mobile.ps1", "TCM_mobile.pyw", "TCM_Index.ps1", "TCM_Index.pyw", "TelConfigManager.cmd", "README-TCM.txt"]
DOSSIER = os.path.dirname(os.path.abspath(__file__))
ZIP_NOM = "TCM.zip"
DOSSIER_PARTAGE = r"\\10.220.32.4\tftp\TelConfigManager"  # lu par TCM pour se mettre a jour seul


def api_request(url, token, method="GET", data=None, headers=None):
    hdrs = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if headers:
        hdrs.update(headers)
    req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req) as resp:
            body = resp.read()
            return resp.status, (json.loads(body) if body else None)
    except urllib.error.HTTPError as e:
        body = e.read()
        try:
            return e.code, json.loads(body)
        except Exception:
            return e.code, body.decode("utf-8", "replace")


def get_release(token):
    status, data = api_request(f"{API}/repos/{REPO}/releases/tags/{TAG}", token)
    if status == 200:
        return data
    if status == 404:
        return None
    raise RuntimeError(f"Erreur recuperation release ({status}) : {data}")


def create_release(token):
    payload = json.dumps({
        "tag_name": TAG,
        "name": TAG,
        "body": "Binaires TelConfigManager (PS1 + Python).",
        "draft": False,
        "prerelease": False,
    }).encode("utf-8")
    status, data = api_request(f"{API}/repos/{REPO}/releases", token, method="POST", data=payload)
    if status != 201:
        raise RuntimeError(f"Erreur creation release ({status}) : {data}")
    return data


def delete_asset_if_exists(release, nom_asset, token):
    for asset in release.get("assets", []):
        if asset["name"] == nom_asset:
            status, data = api_request(f"{API}/repos/{REPO}/releases/assets/{asset['id']}", token, method="DELETE")
            if status != 204:
                raise RuntimeError(f"Erreur suppression asset existant {nom_asset} ({status}) : {data}")
            print(f"  Ancien {nom_asset} supprime.")
            return


def upload_asset(release, nom_asset, chemin_fichier, token):
    upload_url = release["upload_url"].split("{")[0]
    with open(chemin_fichier, "rb") as f:
        contenu = f.read()
    url = f"{upload_url}?name={nom_asset}"
    status, data = api_request(url, token, method="POST", data=contenu,
                                headers={"Content-Type": "application/octet-stream"})
    if status != 201:
        raise RuntimeError(f"Erreur upload {nom_asset} ({status}) : {data}")
    print(f"  {nom_asset} publie ({len(contenu)} octets).")


def ecrire_version():
    """Ecrit TCM.ps1.version a partir de $script:VERSION de TCM.ps1 (TCM compare ce fichier pour savoir s'il y a une mise a jour)."""
    with open(os.path.join(DOSSIER, "TCM.ps1"), encoding="utf-8-sig") as f:
        m = re.search(r'^\$script:VERSION\s*=\s*"(\d+\.\d+\.\d+)"', f.read(), re.M)
    if not m:
        print("Erreur : $script:VERSION introuvable dans TCM.ps1.")
        sys.exit(1)
    with open(os.path.join(DOSSIER, "TCM.ps1.version"), "w", encoding="utf-8", newline="") as f:
        f.write(m.group(1))
    print(f"Version : {m.group(1)}")


def copier_vers_partage():
    """Copie les fichiers (TCM.ps1.version en dernier) sur le partage reseau que TCM surveille ; ignore si injoignable."""
    resultat = []
    t = threading.Thread(target=lambda: resultat.append(os.path.isdir(DOSSIER_PARTAGE)), daemon=True)
    t.start()
    t.join(8)
    if not (resultat and resultat[0]):
        print(f"\nPartage {DOSSIER_PARTAGE} injoignable : copie manuelle necessaire (TCM ne verra la mise a jour qu'apres).")
        return
    noms = [n for n in FICHIERS if n != "TCM.ps1.version"] + ["TCM.ps1.version"]
    print(f"\nCopie sur le partage {DOSSIER_PARTAGE}...")
    for nom in noms:
        shutil.copy2(os.path.join(DOSSIER, nom), os.path.join(DOSSIER_PARTAGE, nom))
        print(f"  + {nom}")


def jeton_valide(token):
    return bool(token) and api_request(f"{API}/user", token)[0] == 200


def obtenir_jeton():
    """Jeton GITHUB_TOKEN s'il est accepté par GitHub, sinon celui de la session `gh auth login`."""
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if jeton_valide(token):
        return token
    if token:
        print("GITHUB_TOKEN refusé par GitHub (expiré ou révoqué) -- essai avec le jeton de gh...")
    gh = shutil.which("gh")
    if gh:
        try:
            r = subprocess.run([gh, "auth", "token"], capture_output=True, text=True, timeout=20)
            if r.returncode == 0 and jeton_valide(r.stdout.strip()):
                return r.stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            pass
    print("Erreur : aucun jeton GitHub valide.")
    print("  Soit : gh auth login   (puis relancer ; rien d'autre à configurer)")
    print("  Soit : $env:GITHUB_TOKEN = 'ghp_xxx' ; python publish_release.py")
    print("  (jeton avec la permission 'repo', ou 'Contents: Read and write' sur SQBSL en fine-grained)")
    sys.exit(1)


def main():
    ecrire_version()
    import make_mobile
    make_mobile.generer_py()
    make_mobile.generer_ps()
    token = obtenir_jeton()

    chemins = {}
    for nom in FICHIERS:
        chemin = os.path.join(DOSSIER, nom)
        if not os.path.isfile(chemin):
            print(f"Erreur : fichier introuvable : {chemin}")
            sys.exit(1)
        chemins[nom] = chemin

    with tempfile.TemporaryDirectory() as tmp:
        chemin_zip = os.path.join(tmp, ZIP_NOM)
        print(f"Empaquetage de {len(chemins)} fichier(s) dans {ZIP_NOM}...")
        with zipfile.ZipFile(chemin_zip, "w", zipfile.ZIP_DEFLATED) as zf:
            for nom, chemin in chemins.items():
                zf.write(chemin, arcname=nom)
                print(f"  + {nom}")

        print(f"\nRecherche de la release '{TAG}' sur {REPO}...")
        release = get_release(token)
        if release is None:
            print(f"  Release '{TAG}' introuvable -- creation...")
            release = create_release(token)
        else:
            print("  Release trouvee.")

        print(f"Publication de {ZIP_NOM}...")
        delete_asset_if_exists(release, ZIP_NOM, token)
        upload_asset(release, ZIP_NOM, chemin_zip, token)

        print("Publication de TCM.ps1.version (lu par TCM pour savoir s'il y a une mise a jour)...")
        delete_asset_if_exists(release, "TCM.ps1.version", token)
        upload_asset(release, "TCM.ps1.version", chemins["TCM.ps1.version"], token)

    copier_vers_partage()

    print("\nTermine.")
    print(f"https://github.com/{REPO}/releases/tag/{TAG}")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as e:
        print(f"\nErreur : {e}")
        sys.exit(1)
