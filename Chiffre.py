import base64, ctypes, hashlib, hmac, json, os
from ctypes import wintypes

MARQUE = "DPAPI1:"
ENTROPIE = b"Moniteur"
SECRET = "Moniteur.local.json"
CLE = "Moniteur.cle"
IMPORT = "Moniteur.import.json"
CLES = ("titre", "ids", "pied", "liens", "contacts", "logo", "logo_sombre")
ITERATIONS = 1000000
_dernier = {}
_verrou = set()


# ---- AES-256-GCM, format identique à readger.com/crypt : base64(sel 16 + nonce 16 + tag 16 + texte chiffré) ----
def _sbox():
    box, p, q = [0] * 256, 1, 1
    while True:
        p = p ^ ((p << 1) & 0xFF) ^ (0x1B if p & 0x80 else 0)
        q ^= q << 1
        q ^= q << 2
        q ^= q << 4
        q &= 0xFF
        if q & 0x80:
            q ^= 0x09
        x = q ^ ((q << 1 | q >> 7) & 0xFF) ^ ((q << 2 | q >> 6) & 0xFF) ^ ((q << 3 | q >> 5) & 0xFF) ^ ((q << 4 | q >> 4) & 0xFF)
        box[p] = (x ^ 0x63) & 0xFF
        if p == 1:
            break
    box[0] = 0x63
    return box


_SBOX = _sbox()


def _xt(a):
    return ((a << 1) ^ 0x1B) & 0xFF if a & 0x80 else a << 1


def _cles_rondes(cle):
    w = [list(cle[4 * i:4 * i + 4]) for i in range(8)]
    rcon = 1
    for i in range(8, 60):
        t = list(w[i - 1])
        if i % 8 == 0:
            t = [_SBOX[b] for b in t[1:] + t[:1]]
            t[0] ^= rcon
            rcon = _xt(rcon)
        elif i % 8 == 4:
            t = [_SBOX[b] for b in t]
        w.append([a ^ b for a, b in zip(w[i - 8], t)])
    return [sum(w[4 * r:4 * r + 4], []) for r in range(15)]


def _bloc(rk, b):
    s = [x ^ y for x, y in zip(b, rk[0])]
    for r in range(1, 15):
        s = [_SBOX[x] for x in s]
        s = [s[((i // 4 + i % 4) % 4) * 4 + i % 4] for i in range(16)]
        if r < 14:
            m = []
            for c in range(4):
                a = s[4 * c:4 * c + 4]
                t = a[0] ^ a[1] ^ a[2] ^ a[3]
                m += [a[0] ^ t ^ _xt(a[0] ^ a[1]), a[1] ^ t ^ _xt(a[1] ^ a[2]), a[2] ^ t ^ _xt(a[2] ^ a[3]), a[3] ^ t ^ _xt(a[3] ^ a[0])]
            s = m
        s = [x ^ y for x, y in zip(s, rk[r])]
    return bytes(s)


def _mul(x, y):
    z, v = 0, y
    for i in range(127, -1, -1):
        if (x >> i) & 1:
            z ^= v
        v = (v >> 1) ^ (0xE1 << 120) if v & 1 else v >> 1
    return z


def _ghash(h, data):
    y = 0
    for i in range(0, len(data), 16):
        y = _mul(y ^ int.from_bytes(data[i:i + 16], "big"), h)
    return y


def _gcm(cle, nonce, donnees, dechiffrer=False, tag_recu=None):
    """Retourne (texte, tag) ; en déchiffrement, lève ValueError si le tag ne correspond pas."""
    rk = _cles_rondes(cle)
    h = int.from_bytes(_bloc(rk, bytes(16)), "big")
    if len(nonce) == 12:
        j0 = int.from_bytes(nonce + b"\0\0\0\1", "big")
    else:
        j0 = _ghash(h, nonce + bytes((-len(nonce)) % 16 + 8) + (len(nonce) * 8).to_bytes(8, "big"))
    sortie, ctr = bytearray(), j0
    for i in range(0, len(donnees), 16):
        ctr = (ctr & ~0xFFFFFFFF) | ((ctr + 1) & 0xFFFFFFFF)
        ks = _bloc(rk, ctr.to_bytes(16, "big"))
        sortie += bytes(a ^ b for a, b in zip(donnees[i:i + 16], ks))
    chiffre = donnees if dechiffrer else bytes(sortie)
    s = _ghash(h, chiffre + bytes((-len(chiffre)) % 16) + bytes(8) + (len(chiffre) * 8).to_bytes(8, "big"))
    tag = (int.from_bytes(_bloc(rk, j0.to_bytes(16, "big")), "big") ^ s).to_bytes(16, "big")
    if dechiffrer and not hmac.compare_digest(tag, tag_recu):
        raise ValueError("phrase secrète incorrecte ou texte invalide")
    return bytes(sortie), tag


def _cle(phrase, sel):
    return hashlib.pbkdf2_hmac("sha256", phrase.encode("latin-1"), sel, ITERATIONS, 32)


def chiffrer(texte, phrase):
    sel, nonce = os.urandom(16), os.urandom(16)
    ct, tag = _gcm(_cle(phrase, sel), nonce, texte.encode("utf-8"))
    return base64.b64encode(sel + nonce + tag + ct).decode("ascii")


def dechiffrer(blob, phrase):
    data = base64.b64decode("".join(blob.split()))
    if len(data) < 48:
        raise ValueError("texte trop court")
    sel, nonce, tag, ct = data[:16], data[16:32], data[32:48], data[48:]
    return _gcm(_cle(phrase, sel), nonce, ct, True, tag)[0].decode("utf-8")


# ---- DPAPI : mémorise la phrase secrète sur ce poste, pour ce compte Windows seulement ----
class _Blob(ctypes.Structure):
    _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.c_void_p)]


def _blob(donnees):
    tampon = ctypes.create_string_buffer(donnees, len(donnees))
    return _Blob(len(donnees), ctypes.cast(tampon, ctypes.c_void_p)), tampon


def _dpapi(fonction, donnees):
    entree, t1 = _blob(donnees)
    entropie, t2 = _blob(ENTROPIE)
    sortie = _Blob()
    fn = getattr(ctypes.windll.crypt32, fonction)
    fn.restype = wintypes.BOOL
    if not fn(ctypes.byref(entree), None, ctypes.byref(entropie), None, None, 1, ctypes.byref(sortie)):
        raise OSError("DPAPI")
    try:
        return ctypes.string_at(sortie.pbData, sortie.cbData)
    finally:
        ctypes.windll.kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        ctypes.windll.kernel32.LocalFree(sortie.pbData)


def _phrase_memorisee(dossier):
    try:
        with open(os.path.join(dossier, CLE), encoding="utf-8") as f:
            t = f.read().strip()
        return _dpapi("CryptUnprotectData", base64.b64decode(t[len(MARQUE):])).decode("utf-8")
    except Exception:
        return None


def _memoriser(dossier, phrase):
    try:
        with open(os.path.join(dossier, CLE), "w", encoding="utf-8") as f:
            f.write(MARQUE + base64.b64encode(_dpapi("CryptProtectData", phrase.encode("utf-8"))).decode("ascii"))
    except Exception:
        pass


def demander_phrase(confirmer=False, erreur=""):
    """Boîte de saisie masquée, centrée à l'écran ; retourne la phrase ou None si annulée."""
    import tkinter as tk
    racine = tk.Tk()
    racine.withdraw()
    d = tk.Toplevel(racine)
    d.title("Moniteur")
    d.resizable(False, False)
    res = []
    tk.Label(d, text="Choisis une phrase secrète pour la configuration :" if confirmer else "Phrase secrète de la configuration :").pack(padx=16, pady=(14, 4))
    e1 = tk.Entry(d, show="*", width=36)
    e1.pack(padx=16)
    e2 = None
    if confirmer:
        tk.Label(d, text="Confirme-la :").pack(padx=16, pady=(8, 0))
        e2 = tk.Entry(d, show="*", width=36)
        e2.pack(padx=16)
    msg = tk.Label(d, text=erreur, fg="#b91c1c")
    msg.pack(padx=16, pady=(6, 0))

    def ok(_=None):
        if not e1.get():
            return
        if e2 is not None and e1.get() != e2.get():
            msg.config(text="Les deux saisies diffèrent.")
            return
        try:
            e1.get().encode("latin-1")
        except UnicodeEncodeError:
            msg.config(text="Caractères non Latin-1 (évite les émojis).")
            return
        res.append(e1.get())
        d.destroy()
    tk.Button(d, text="OK", command=ok, width=10).pack(pady=10)
    d.bind("<Return>", ok)
    d.bind("<Escape>", lambda _: d.destroy())
    d.protocol("WM_DELETE_WINDOW", d.destroy)
    d.update_idletasks()
    d.geometry("+%d+%d" % ((d.winfo_screenwidth() - d.winfo_reqwidth()) // 2, (d.winfo_screenheight() - d.winfo_reqheight()) // 3))
    d.attributes("-topmost", True)
    d.grab_set()
    e1.focus_force()
    racine.wait_window(d)
    racine.destroy()
    return res[0] if res else None


# ---- fichier de configuration chiffré + réglages d'affichage en clair ----
def _ouvrir(dossier):
    """Déchiffre Moniteur.local.json : phrase mémorisée, sinon saisie (3 essais). Retourne un dict ou None."""
    with open(os.path.join(dossier, SECRET), encoding="utf-8-sig") as f:
        blob = f.read().strip()
    phrase, erreur = _phrase_memorisee(dossier), ""
    for _ in range(4):
        if phrase:
            try:
                texte = dechiffrer(blob, phrase)
            except Exception:
                erreur = "Phrase incorrecte."
            else:
                try:
                    s = json.loads(texte)
                except ValueError:
                    from tkinter import messagebox
                    messagebox.showerror("Moniteur", "La phrase est correcte, mais le contenu du fichier chiffré n'est pas un JSON valide.\nChiffre-le de nouveau à partir d'un JSON valide.")
                    return None
                _memoriser(dossier, phrase)
                return s
        phrase = demander_phrase(False, erreur)
        if not phrase:
            return None
    return None


def _ecrire(dossier, s):
    if dossier in _verrou:
        return False
    phrase = _phrase_memorisee(dossier) or demander_phrase(True)
    if not phrase:
        return False
    try:
        with open(os.path.join(dossier, SECRET), "w", encoding="utf-8") as f:
            f.write(chiffrer(json.dumps(s, ensure_ascii=False), phrase))
        _memoriser(dossier, phrase)
        _dernier[dossier] = dict(s)
        return True
    except Exception:
        return False


def importer(dossier, s):
    """Intègre Moniteur.import.json (en clair, à déposer une fois) ; il est supprimé une fois la configuration chiffrée écrite."""
    try:
        with open(os.path.join(dossier, IMPORT), encoding="utf-8-sig") as f:
            cfg = json.load(f)
        s.update({k: cfg[k] for k in ("url",) + CLES if k in cfg})
    except Exception:
        pass


def charger_prefs(dossier, nom_clair, defaut):
    p = dict(defaut)
    try:
        with open(os.path.join(dossier, nom_clair), encoding="utf-8") as f:
            p.update(json.load(f))
    except Exception:
        pass
    s = {}
    _verrou.discard(dossier)
    if os.path.isfile(os.path.join(dossier, SECRET)):
        try:
            s = _ouvrir(dossier)
        except Exception:
            s = None
        if s is None:
            s = {}
            _verrou.add(dossier)
    _dernier[dossier] = dict(s)
    if not s.get("url") and p.get("url"):
        s["url"] = p["url"]
    importer(dossier, s)
    p["url"] = s.get("url", "")
    p["local"] = {k: s[k] for k in CLES if k in s}
    sauver_prefs(dossier, nom_clair, p)
    return p


def sauver_prefs(dossier, nom_clair, p):
    s = {"url": p.get("url", ""), **(p.get("local") or {})}
    ecrit = _dernier.get(dossier) == s or _ecrire(dossier, s)
    clair = {k: v for k, v in p.items() if k not in ("url", "local")}
    if not ecrit:
        clair["url"] = p.get("url", "")
    elif os.path.isfile(os.path.join(dossier, IMPORT)):
        try:
            os.remove(os.path.join(dossier, IMPORT))
        except OSError:
            pass
    try:
        with open(os.path.join(dossier, nom_clair), "w", encoding="utf-8") as f:
            json.dump(clair, f)
    except Exception:
        pass


def _cli(dossier=None, args=None):
    """python Chiffre.py chiffrer [clair.json] [--force]  |  python Chiffre.py verifier  |  python Chiffre.py logo [image.png]  |  python Chiffre.py ajouter url|titre|ids|pied [valeur]"""
    import getpass, sys
    dossier = dossier or os.path.dirname(os.path.abspath(__file__))
    args = list(sys.argv[1:] if args is None else args)
    cmd = args.pop(0) if args else ""
    force = "--force" in args
    args = [a for a in args if a != "--force"]
    dest = os.path.join(dossier, SECRET)
    if cmd == "chiffrer":
        defaut = not args
        src = args[0] if args else os.path.join(dossier, IMPORT)
        try:
            with open(src, encoding="utf-8-sig") as f:
                texte = json.dumps(json.load(f), ensure_ascii=False)
        except (OSError, ValueError) as e:
            print("Impossible de lire un JSON valide dans %s : %s" % (src, e))
            return 1
        if os.path.exists(dest) and not force:
            print("%s existe déjà : relance avec --force pour le remplacer." % SECRET)
            return 1
        phrase = getpass.getpass("Phrase secrète : ")
        if not phrase or phrase != getpass.getpass("Confirme-la : "):
            print("Phrases vides ou différentes : rien n'a été écrit.")
            return 1
        try:
            phrase.encode("latin-1")
        except UnicodeEncodeError:
            print("La phrase contient des caractères hors Latin-1 (évite les émojis) : rien n'a été écrit.")
            return 1
        with open(dest, "w", encoding="utf-8") as f:
            f.write(chiffrer(texte, phrase))
        _memoriser(dossier, phrase)
        if defaut:
            os.remove(src)
        print("%s écrit (chiffré, phrase mémorisée pour ce compte Windows)." % SECRET)
        return 0
    if cmd == "ajouter":
        cle = args[0] if args else ""
        if cle not in ("url", "titre", "ids", "pied"):
            print("Clé à ajouter : url, titre, ids, pied (liens et contacts : utilise « chiffrer » ; logo : utilise « logo »).")
            return 1
        valeur = args[1] if len(args) > 1 else input("Valeur de « %s » : " % cle).strip()
        try:
            with open(dest, encoding="utf-8-sig") as f:
                blob = f.read().strip()
        except OSError:
            print("%s introuvable." % SECRET)
            return 1
        phrase = _phrase_memorisee(dossier) or getpass.getpass("Phrase secrète : ")
        try:
            cfg = json.loads(dechiffrer(blob, phrase))
        except Exception as e:
            print("ÉCHEC du déchiffrement : %s" % e)
            return 1
        cfg[cle] = valeur
        with open(dest, "w", encoding="utf-8") as f:
            f.write(chiffrer(json.dumps(cfg, ensure_ascii=False), phrase))
        print("« %s » enregistré dans %s." % (cle, SECRET))
        return 0
    if cmd == "logo":
        src = args[0] if args else os.path.join(dossier, "MW", "web", "img", "logo.png")
        try:
            with open(dest, encoding="utf-8-sig") as f:
                blob = f.read().strip()
            with open(src, "rb") as f:
                image = base64.b64encode(f.read()).decode("ascii")
        except OSError as e:
            print("Fichier illisible : %s" % e)
            return 1
        phrase = _phrase_memorisee(dossier) or getpass.getpass("Phrase secrète : ")
        try:
            cfg = json.loads(dechiffrer(blob, phrase))
        except Exception as e:
            print("ÉCHEC du déchiffrement : %s" % e)
            return 1
        cfg["logo"] = image
        base, ext = os.path.splitext(src)
        sombre = base + "-dark" + ext
        if os.path.isfile(sombre):
            with open(sombre, "rb") as f:
                cfg["logo_sombre"] = base64.b64encode(f.read()).decode("ascii")
        with open(dest, "w", encoding="utf-8") as f:
            f.write(chiffrer(json.dumps(cfg, ensure_ascii=False), phrase))
        print("Logo (%d octets) ajouté dans %s%s." % (len(image) * 3 // 4, SECRET, " ; version sombre (%s) ajoutée aussi" % os.path.basename(sombre) if "logo_sombre" in cfg else ""))
        return 0
    if cmd == "verifier":
        try:
            with open(dest, encoding="utf-8-sig") as f:
                blob = f.read().strip()
        except OSError:
            print("%s introuvable." % SECRET)
            return 1
        phrase = getpass.getpass("Phrase secrète : ")
        try:
            texte = dechiffrer(blob, phrase)
        except Exception as e:
            print("ÉCHEC du déchiffrement : %s" % e)
            return 1
        try:
            cfg = json.loads(texte)
        except ValueError as e:
            print("Phrase correcte, mais le contenu n'est pas un JSON valide : %s" % e)
            return 1
        print("OK : phrase correcte, JSON valide. Clés : %s" % ", ".join(sorted(cfg)))
        return 0
    print(_cli.__doc__)
    return 2


if __name__ == "__main__":
    import sys
    sys.exit(_cli())