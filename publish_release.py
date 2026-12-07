#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
publish_release.py -- empaquette les fichiers du Moniteur (voir FICHIERS) dans
une seule archive ZIP et la publie/ecrase sur la release GitHub de CIBLES :
simon-roy27/SQBSL (tag "Monitor") : https://github.com/simon-roy27/SQBSL/releases/tag/Monitor

Un seul asset (ZIP_NOM) est publie : s'il existe deja, il est supprime puis
republie. Moniteur (mise a jour integree) telecharge ce ZIP et le copie dans son dossier.

Le zip contient Moniteur.local.json, la configuration CHIFFREE (format readger.com/crypt) :
le script refuse de publier ce fichier s'il n'est pas un blob chiffre (jamais de JSON en clair).
Jamais publies : Moniteur.import.json, Moniteur.json, Moniteur.cle, ni le dossier web du serveur
(config.ini, class, library...) ; seuls l'affichage (css, js) et les programmes le sont.

Jeton GitHub ("repo" ou "Contents: Read and write" sur SQBSL) : variable
d'environnement GITHUB_TOKEN -- rien n'est ecrit en dur dans ce fichier.

Usage (PowerShell) :
    $env:GITHUB_TOKEN = "ghp_xxx"
    python publish_release.py
"""
import base64
import json
import os
import re
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

CIBLES = [
    ("simon-roy27/SQBSL", "Monitor"),
]
API = "https://api.github.com"

DOSSIER = os.path.dirname(os.path.abspath(__file__))
ZIP_NOM = "Moniteur.zip"
FICHIER_VERSION = "Moniteur.version"
CONFIG_CHIFFREE = "Moniteur.local.json"
# Chemins relatifs a ce dossier, conserves tels quels dans l'archive.
FICHIERS = [
    "Moniteur.pyw",
    "Moniteur-Page.html",
    "MW/Moniteur-Web.pyw",
    "Chiffre.py",
    CONFIG_CHIFFREE,
    FICHIER_VERSION,
    "MW/web/css/moniteur.css",
    "MW/web/js/moniteur.js",
]


def verifier_chiffre(chemin):
    """Refuse de publier la configuration si ce n'est pas un blob chiffre (base64 non-JSON, format readger.com/crypt)."""
    with open(chemin, encoding="utf-8-sig") as f:
        t = f.read().strip()
    try:
        json.loads(t)
        clair = True
    except ValueError:
        clair = False
    try:
        taille = len(base64.b64decode("".join(t.split()), validate=True))
    except Exception:
        taille = 0
    if clair or taille < 49 or not re.fullmatch(r"[A-Za-z0-9+/=\s]+", t):
        print(f"Erreur : {os.path.basename(chemin)} n'est pas un texte chiffre (readger.com/crypt) -- publication refusee.")
        sys.exit(1)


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


def get_release(repo, tag, token):
    status, data = api_request(f"{API}/repos/{repo}/releases/tags/{tag}", token)
    if status == 200:
        return data
    if status == 404:
        return None
    raise RuntimeError(f"Erreur recuperation release ({status}) : {data}")


def create_release(repo, tag, token):
    payload = json.dumps({"tag_name": tag, "name": tag, "body": "Outils de la job.", "draft": False, "prerelease": False}).encode("utf-8")
    status, data = api_request(f"{API}/repos/{repo}/releases", token, method="POST", data=payload)
    if status != 201:
        raise RuntimeError(f"Erreur creation release ({status}) : {data}")
    return data


def delete_asset_if_exists(repo, release, nom_asset, token):
    for asset in release.get("assets", []):
        if asset["name"] == nom_asset:
            status, data = api_request(f"{API}/repos/{repo}/releases/assets/{asset['id']}", token, method="DELETE")
            if status != 204:
                raise RuntimeError(f"Erreur suppression asset existant {nom_asset} ({status}) : {data}")
            print(f"  Ancien {nom_asset} supprime.")
            return


def upload_asset(release, nom_asset, chemin_fichier, token):
    upload_url = release["upload_url"].split("{")[0]
    with open(chemin_fichier, "rb") as f:
        contenu = f.read()
    status, data = api_request(f"{upload_url}?name={nom_asset}", token, method="POST", data=contenu,
                               headers={"Content-Type": "application/octet-stream"})
    if status != 201:
        raise RuntimeError(f"Erreur upload {nom_asset} ({status}) : {data}")
    print(f"  {nom_asset} publie ({len(contenu)} octets).")


def lire_version_pyw(nom):
    with open(os.path.join(DOSSIER, nom), encoding="utf-8-sig") as f:
        m = re.search(r'^VERSION = "(\d+\.\d+\.\d+)"', f.read(), re.M)
    if not m:
        print(f"Erreur : VERSION introuvable dans {nom}.")
        sys.exit(1)
    return m.group(1)


def ecrire_version():
    """Ecrit Moniteur.version a partir de VERSION des deux .pyw (qui doivent etre identiques)."""
    v1, v2 = lire_version_pyw("Moniteur.pyw"), lire_version_pyw("MW/Moniteur-Web.pyw")
    if v1 != v2:
        print(f"Erreur : versions differentes (Moniteur.pyw {v1} / Moniteur-Web.pyw {v2}). Aligne-les avant de publier.")
        sys.exit(1)
    with open(os.path.join(DOSSIER, FICHIER_VERSION), "w", encoding="utf-8", newline="") as f:
        f.write(v1)
    print(f"Version : {v1}")


def main():
    ecrire_version()
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if not token:
        print("Erreur : variable d'environnement GITHUB_TOKEN manquante.")
        print("  PowerShell : $env:GITHUB_TOKEN = 'ghp_xxx' ; python publish_release.py")
        sys.exit(1)

    chemins = {}
    for rel in FICHIERS:
        chemin = os.path.join(DOSSIER, *rel.split("/"))
        if not os.path.isfile(chemin):
            print(f"Erreur : fichier introuvable : {chemin}")
            if rel == CONFIG_CHIFFREE:
                print("  Cree-le sur readger.com/crypt (ou lance Moniteur une fois avec Moniteur.import.json) avant de publier.")
            sys.exit(1)
        if rel == CONFIG_CHIFFREE:
            verifier_chiffre(chemin)
        chemins[rel] = chemin

    with tempfile.TemporaryDirectory() as tmp:
        chemin_zip = os.path.join(tmp, ZIP_NOM)
        print(f"Empaquetage de {len(chemins)} fichier(s) dans {ZIP_NOM}...")
        with zipfile.ZipFile(chemin_zip, "w", zipfile.ZIP_DEFLATED) as zf:
            for rel, chemin in chemins.items():
                zf.write(chemin, arcname=rel)
                print(f"  + {rel}")

        echecs = []
        for repo, tag in CIBLES:
            print(f"\nRecherche de la release '{tag}' sur {repo}...")
            try:
                release = get_release(repo, tag, token)
                if release is None:
                    print(f"  Release '{tag}' introuvable -- creation...")
                    release = create_release(repo, tag, token)
                else:
                    print("  Release trouvee.")

                print(f"Publication de {ZIP_NOM}...")
                delete_asset_if_exists(repo, release, ZIP_NOM, token)
                upload_asset(release, ZIP_NOM, chemin_zip, token)
                print(f"Publication de {FICHIER_VERSION} (lu par Moniteur pour savoir s'il y a une mise a jour)...")
                delete_asset_if_exists(repo, release, FICHIER_VERSION, token)
                upload_asset(release, FICHIER_VERSION, chemins[FICHIER_VERSION], token)
                print(f"  https://github.com/{repo}/releases/tag/{tag}")
            except RuntimeError as e:
                print(f"  Erreur : {e}")
                echecs.append(f"{repo}@{tag}")

    if echecs:
        print(f"\nEchec : {', '.join(echecs)}")
        sys.exit(1)
    print("\nTermine.")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as e:
        print(f"\nErreur : {e}")
        sys.exit(1)
