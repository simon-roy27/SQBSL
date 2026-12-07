import base64, ctypes, faulthandler, json, os, queue, re, struct, subprocess, threading, time, tkinter as tk, traceback, webbrowser, zlib
import tkinter.font as tkfont
import io, shutil, ssl, sys, urllib.request, zipfile
from ctypes import wintypes
from datetime import datetime
from html import unescape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from tkinter import ttk, messagebox
from urllib.parse import quote, urlencode

try:
    import Chiffre
except ImportError:
    messagebox.showerror("Moniteur", "Chiffre.py est introuvable : télécharge de nouveau Moniteur.zip (SQBSL, release Monitor).")
    raise SystemExit

APPNAME = "Moniteur"
VERSION = "1.2.66"
HERE = os.path.dirname(os.path.abspath(__file__))
PREFS = os.path.join(HERE, "Moniteur.json")
LOGO = os.path.join(HERE, "MW", "web", "img", "logo.png")
LOGO_SOMBRE = os.path.join(HERE, "MW", "web", "img", "logo-dark.png")
PAGE = os.path.join(HERE, "Moniteur-Page.html")
GIM_FICHIER = os.path.join(HERE, "Moniteur.gim.json")
JOURNAL = os.path.join(HERE, "Moniteur.log")
PORT_PAGE = 8090
DUREE_OUVERTURE = 5
VITESSE_DEFAUT = 5.0

PAL = {
    "Light": dict(fond="#f4f6f9", carte="#ffffff", texte="#1f2937", gris="#64748b", bleu="#0a4d8c", entete="#e8f1fa", bord="#cbd5e1",
                  dispo="#16a34a", pause="#64748b", direct="#2563eb", finalise="#f59e0b", appel="#dc2626", sonne="#0891b2", debr="#334155", debrt="#cbd5e1"),
    "Dark": dict(fond="#0f172a", carte="#172033", texte="#e2e8f0", gris="#94a3b8", bleu="#5da9f0", entete="#1e2c47", bord="#334155",
                 dispo="#166534", pause="#3f4d63", direct="#1e40af", finalise="#92400e", appel="#991b1b", sonne="#155e75", debr="#1e293b", debrt="#cbd5e1",
                 fg_finalise="#ffffff"),
}
COLS_Q = ["File", "Ext.", "Opt.", "En attente", "Attente en cours", "Agents dispo.", "Répondus", "Abandonnés", "Attente moy.", "Durée moy."]
COLS_A = ["Agent", "En appel", "Disponibilité", "Répondus", "Dernier appel / Finalise"]
RAISONS = [(-2, "Connecter"), (-3, "Déconnecter"), (0, "Présent"), (8, "Pause"), (6, "Investigation"), (5, "Proximité"), (3, "Réunion"), (4, "Formation"), (7, "En Mandat")]
LEGENDE = [("dispo", "Disponible"), ("pause", "Non disponible"), ("debr", "Téléphone déconnecté"), ("appel", "Appel de file / Appel(s) en attente"),
           ("finalise", "Finalise un appel"), ("direct", "Appel direct"), ("sonne", "Téléphone sonne")]
POLICE_MIN = 5
POLICES = ["Segoe UI", "Calibri", "Arial Narrow", "Bahnschrift SemiCondensed", "Bahnschrift Condensed", "Consolas", "Tahoma", "Arial", "Verdana"]
RATIO_TETE = {"cols_q": 1.0}
RETOURNABLES = {"cols_q": (0,), "cols_a": (0, 1, 2)}


def coupe(f, texte):
    """Meilleure coupe en deux lignes, à un espace ou après un tiret : (largeur de la ligne la plus longue, texte avec \\n) ou None."""
    pos = {i for i, ch in enumerate(texte) if ch == " " and 0 < i < len(texte) - 1} | {i + 1 for i, ch in enumerate(texte) if ch == "-" and 0 < i < len(texte) - 2}
    meilleur = None
    for p in sorted(pos):
        a, b = texte[:p].rstrip(), texte[p:].lstrip()
        m = max(f.measure(a), f.measure(b))
        if meilleur is None or m < meilleur[0]:
            meilleur = (m, a + "\n" + b)
    return meilleur


GABARITS = {"cols_q": {4: "0:00:00"}, "cols_a": {1: "Appel Direct (0:00:00)", 2: "Investigation (0:00:00)", 4: "0:00:00/000"}}
FG_ETAT = {"dispo": "#ffffff", "pause": "#ffffff", "direct": "#ffffff", "finalise": "#111827", "appel": "#ffffff", "sonne": "#ffffff", "debr": "#cbd5e1"}


def blanchir_logo(png):
    """Thème sombre : le lettrage noir du logo (PNG RGBA 8 bits) devient blanc ; l'emblème en couleurs et la transparence sont conservés."""
    pos, blocs = 8, []
    while pos < len(png):
        n, t = struct.unpack(">I4s", png[pos:pos + 8])
        blocs.append((t, png[pos + 8:pos + 8 + n]))
        pos += 12 + n
    w, h, prof, ty = struct.unpack(">IIBB", blocs[0][1][:10])
    if prof != 8 or ty != 6:
        return png
    brut = zlib.decompress(b"".join(b[1] for b in blocs if b[0] == b"IDAT"))
    stride, i, prec, sortie = w * 4, 0, bytearray(w * 4), bytearray()
    for _ in range(h):
        f, ligne, i = brut[i], bytearray(brut[i + 1:i + 1 + stride]), i + 1 + stride
        for x in range(stride):
            a = ligne[x - 4] if x >= 4 else 0
            b = prec[x]
            c = prec[x - 4] if x >= 4 else 0
            if f == 1:
                ligne[x] = (ligne[x] + a) & 255
            elif f == 2:
                ligne[x] = (ligne[x] + b) & 255
            elif f == 3:
                ligne[x] = (ligne[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                ligne[x] = (ligne[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prec = bytearray(ligne)
        for x in range(0, stride, 4):
            mx, mn = max(ligne[x:x + 3]), min(ligne[x:x + 3])
            if mx < 110 and mx - mn < 40:
                ligne[x] = ligne[x + 1] = ligne[x + 2] = 255
        sortie += b"\0" + ligne

    def bloc(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return b"\x89PNG\r\n\x1a\n" + bloc(b"IHDR", blocs[0][1]) + bloc(b"IDAT", zlib.compress(bytes(sortie), 6)) + bloc(b"IEND", b"")


def ombre(h, f=0.84):
    return "#%02x%02x%02x" % tuple(int(int(h[i:i + 2], 16) * f) for i in (1, 3, 5))


C418 = {"318", "416", "509", "712", "721", "722", "723", "724", "725", "727", "730", "731", "732", "734", "736", "739", "740", "749", "750", "775", "779", "785", "896"}
C581 = {"246", "314", "456", "525", "624", "720", "824"}


def load_prefs():
    return Chiffre.charger_prefs(HERE, "Moniteur.json", {"url": "", "inverser": False, "vues": {}})


def save_prefs(p):
    Chiffre.sauver_prefs(HERE, "Moniteur.json", p)


def http(url, post=None, timeout=8):
    cmd = ["curl.exe", "-s", "-L", "--negotiate", "-u", ":", "--max-time", str(timeout)]
    if post is not None:
        cmd += ["-d", post]
    cmd.append(url)
    r = subprocess.run(cmd, capture_output=True, creationflags=0x08000000, timeout=timeout + 3)
    if r.returncode:
        raise OSError("curl %d" % r.returncode)
    return r.stdout.decode("utf-8", "replace")


def ecrans():
    res = []
    cb_t = ctypes.WINFUNCTYPE(ctypes.c_int, wintypes.HANDLE, wintypes.HDC, ctypes.POINTER(wintypes.RECT), wintypes.LPARAM)

    def cb(h, dc, r, lp):
        rc = r.contents
        res.append((rc.left, rc.top, rc.right - rc.left, rc.bottom - rc.top))
        return 1
    ctypes.windll.user32.EnumDisplayMonitors(0, 0, cb_t(cb), 0)
    return sorted(res)


class DEVMODE(ctypes.Structure):
    _fields_ = [("dmDeviceName", wintypes.WCHAR * 32), ("dmSpecVersion", wintypes.WORD), ("dmDriverVersion", wintypes.WORD), ("dmSize", wintypes.WORD),
                ("dmDriverExtra", wintypes.WORD), ("dmFields", wintypes.DWORD), ("dmPositionX", wintypes.LONG), ("dmPositionY", wintypes.LONG),
                ("dmDisplayOrientation", wintypes.DWORD), ("dmDisplayFixedOutput", wintypes.DWORD), ("dmColor", ctypes.c_short), ("dmDuplex", ctypes.c_short),
                ("dmYResolution", ctypes.c_short), ("dmTTOption", ctypes.c_short), ("dmCollate", ctypes.c_short), ("dmFormName", wintypes.WCHAR * 32),
                ("dmLogPixels", wintypes.WORD), ("dmBitsPerPel", wintypes.DWORD), ("dmPelsWidth", wintypes.DWORD), ("dmPelsHeight", wintypes.DWORD),
                ("dmDisplayFlags", wintypes.DWORD), ("dmDisplayFrequency", wintypes.DWORD), ("dmICMMethod", wintypes.DWORD), ("dmICMIntent", wintypes.DWORD),
                ("dmMediaType", wintypes.DWORD), ("dmDitherType", wintypes.DWORD), ("dmReserved1", wintypes.DWORD), ("dmReserved2", wintypes.DWORD),
                ("dmPanningWidth", wintypes.DWORD), ("dmPanningHeight", wintypes.DWORD)]


class MONITORINFOEX(ctypes.Structure):
    _fields_ = [("cbSize", wintypes.DWORD), ("rcMonitor", wintypes.RECT), ("rcWork", wintypes.RECT), ("dwFlags", wintypes.DWORD), ("szDevice", wintypes.WCHAR * 32)]


ORIENTATIONS = ("Paysage", "Portrait (90°)", "Paysage inversé", "Portrait (270°)")
DELAI_ORIENTATION = 15


def peripherique_sous(win):
    """Nom du périphérique d'affichage (ex. \\\\.\\DISPLAY2) de l'écran où se trouve la fenêtre."""
    u = ctypes.windll.user32
    u.MonitorFromPoint.argtypes = [wintypes.POINT, wintypes.DWORD]
    u.MonitorFromPoint.restype = ctypes.c_void_p
    u.GetMonitorInfoW.argtypes = [ctypes.c_void_p, ctypes.POINTER(MONITORINFOEX)]
    h = u.MonitorFromPoint(wintypes.POINT(win.winfo_rootx() + win.winfo_width() // 2, win.winfo_rooty() + win.winfo_height() // 2), 2)
    mi = MONITORINFOEX()
    mi.cbSize = ctypes.sizeof(mi)
    if not u.GetMonitorInfoW(h, ctypes.byref(mi)):
        raise OSError("écran introuvable")
    return mi.szDevice


def reglages_ecran(peripherique):
    dm = DEVMODE()
    dm.dmSize = ctypes.sizeof(DEVMODE)
    if not ctypes.windll.user32.EnumDisplaySettingsW(peripherique, -1, ctypes.byref(dm)):
        raise OSError("réglages de l'écran illisibles")
    return dm


def pivoter_ecran(peripherique, orientation, tester=False):
    """Applique l'orientation (0 à 3) à l'écran, en inversant largeur et hauteur au besoin ; tester=True valide sans rien changer."""
    dm = reglages_ecran(peripherique)
    if dm.dmDisplayOrientation % 2 != orientation % 2:
        dm.dmPelsWidth, dm.dmPelsHeight = dm.dmPelsHeight, dm.dmPelsWidth
    dm.dmDisplayOrientation = orientation
    dm.dmFields = 0x20 | 0x80 | 0x80000 | 0x100000
    r = ctypes.windll.user32.ChangeDisplaySettingsExW(peripherique, ctypes.byref(dm), None, 2 if tester else 1, None)
    if r:
        raise OSError("Windows refuse cette orientation (code %d)" % r)


def nz(x):
    return "" if x is None else x


def vals(o):
    if isinstance(o, dict):
        return list(o.values())
    return o if isinstance(o, list) else []


def parse_link(h):
    h = "" if h is None else str(h)
    r = {"texte": unescape(re.sub(r"<[^>]+>", "", h)), "popup": None}
    m = re.search(r"callpopup\((\d+),'((?:[^'\\]|\\.)*)','((?:[^'\\]|\\.)*)','([^']*)'(?:,'([^']*)')?\)", h)
    if m:
        r["popup"] = dict(t=int(m.group(1)), nom=m.group(2), dest=m.group(3), type=m.group(4), src=m.group(5) or "")
    return r


def since(s):
    m = re.match(r"(\d+)-(\d+)-(\d+)[ T](\d+):(\d+):(\d+)", s or "")
    if not m:
        return None
    return max(0, int(abs(time.time() - datetime(*map(int, m.groups())).timestamp())))


def dur(s):
    j, h, m, x = s // 86400, s // 3600 % 24, s // 60 % 60, s % 60
    if not h and not j:
        return "%02d:%02d" % (m, x)
    return (("%d:" % j) if j else "") + "%d:%02d:%02d" % (h, m, x)


def valider_dest(d):
    if len(d) == 7:
        v = d[:3]
        return "418" + d if v in C418 else "581" + d if v in C581 else "1418" + d
    if len(d) == 10:
        return d if d[3:6] in C418 | C581 else "1" + d
    if len(d) == 11 and d[4:7] in C418 | C581:
        return d[1:]
    return d


def fmt_tel(n):
    s = re.sub(r"\D", "", str(n))
    for ln, pat in ((10, r"(\d{3})(\d{3})(\d{4})"), (11, r"(\d)(\d{3})(\d{3})(\d{4})"), (7, r"(\d{3})(\d{4})")):
        if len(s) == ln:
            return "-".join(re.match(pat, s).groups())
    return str(n)


def lire(chemin):
    with open(chemin, "rb") as f:
        return f.read()


def logos(boot):
    """Logo clair et logo sombre (PNG en octets, ou None) : config chiffrée d'abord, sinon fichiers de développement."""
    clair = base64.b64decode(boot["logo"]) if boot.get("logo") else lire(LOGO) if os.path.isfile(LOGO) else None
    sombre = base64.b64decode(boot["logo_sombre"]) if boot.get("logo_sombre") else lire(LOGO_SOMBRE) if os.path.isfile(LOGO_SOMBRE) else None
    return clair, sombre


def texte_gim(g):
    """Texte de la bannière : « GIM EN COURS — titre — description — depuis 14:32 (00:12:05) »."""
    t = "".join(" — " + g[k] for k in ("texte", "description") if g.get(k))
    return "GIM EN COURS%s — depuis %s (%s)" % (t, time.strftime("%H:%M", time.localtime(g["depuis"])), dur(max(0, int(time.time() - g["depuis"]))))


def vitesse_valide(v):
    """Vitesse de défilement en « em » par seconde (1 em = la hauteur du texte), la même dans la fenêtre et dans la page."""
    try:
        return min(20.0, max(1.0, float(v)))
    except (TypeError, ValueError):
        return VITESSE_DEFAUT


def phase_ouverture(g):
    """Vrai pendant les premières secondes d'une GIM : le pied de page clignote « OUVERTURE DE GIM »."""
    return bool(g["actif"]) and time.time() - g["depuis"] < DUREE_OUVERTURE


def etat_agent(app):
    """Libellé et couleurs (fond, texte) du statut de l'agent connecté."""
    a = app.agent
    txt, bg, fg = "Déconnecté", "#fde8e8", "#b91c1c"
    if a and int(a.get("connecte") or 0) == 1:
        if not int(a.get("en_pause") or 0):
            txt, bg, fg = "Présent", "#ecfdf3", "#15803d"
        elif a.get("en_pause_depuis"):
            s = since(a["en_pause_depuis"])
            txt, bg, fg = "%s%s" % (a.get("en_pause_raison") or "Pause", "" if s is None else " (%s)" % dur(s)), "#e2e8f0", "#475569"
    u = app.boot["user"]
    return "%s (%s) — %s" % (u["nom"], u["extension"], txt), bg, fg


def rangees_q(qs):
    """Rangées des files : liste de (iid, tag, valeurs, meta) — partagée par la fenêtre et la page web."""
    res = []
    for i, q in enumerate(qs):
        nom, ext = parse_link(q.get("nom")), parse_link(q.get("extension"))
        tag = q.get("css_class") if q.get("css_class") in ("avecagent", "aucunagent", "appelencours") else ""
        if tag and i % 2:
            tag += "_b"
        res.append(("q%d" % i, tag, [nom["texte"], ext["texte"], nz(q.get("opt")), nz(q.get("appels_attente")), "---", nz(q.get("nbr_agents_connectes")),
                                     nz(q.get("appels_repondus")), nz(q.get("appels_abandonnes")), nz(q.get("temps_dattente_moy")), nz(q.get("duree_dappel_moy"))],
                    dict(since=q.get("attente_encours"), np=nom["popup"], ep=ext["popup"])))
    return res


def rangees_a(ags):
    """Rangées des agents (titres de groupes inclus) : liste de (iid, tag, valeurs, meta ou None)."""
    res, vus, grp, r = [], {}, None, 0

    def cle(base):
        vus[base] = vus.get(base, 0) + 1
        return base if vus[base] == 1 else "%s_%d" % (base, vus[base])
    for a in ags:
        if int(a.get("connecte") or 0) <= 0:
            continue
        if a.get("queuegroupe") != grp:
            grp = a.get("queuegroupe")
            if int(grp or 0) != 0:
                res.append((cle("tg%s" % grp), "titre", [a.get("queuegroupenom"), "", "", "", ""], None))
        nom = parse_link(a.get("prenom_nom"))
        k = set((a.get("css_class") or "").split())
        tag = "debr" if "debranche" in k else "sonne" if "sonne" in k else "appel" if "enappel" in k else "finalise" if "finalise" in k else             "pause" if ("enpause" in k or "nondisponible" in k) else "direct" if "enappeldirect" in k else "dispo"
        if r % 2:
            tag += "_b"
        r += 1
        res.append((cle("a%s" % a.get("extension")), tag, [nom["texte"], "---", "---", nz(a.get("nbr_appels_journee")), "---"],
                    dict(popup=nom["popup"], cid=a.get("appel_callerid"), ad=a.get("appel"), pd=a.get("pause"), pr=a.get("pause_raison"),
                         pr2=a.get("pause_raison_2"), dd=a.get("dernier_appel"), da=int(a.get("dernier_appel_attente") or 0))))
    return res


def dyn_q(m):
    s = since(m["since"]) if m and m.get("since") else None
    return "---" if s is None else dur(s)


def dyn_a(m):
    """Colonnes qui changent chaque seconde pour un agent : (en appel, disponibilité, dernier appel)."""
    sa = since(m["ad"]) if m["ad"] and m["cid"] else None
    sp = since(m["pd"]) if m["pd"] and m["pr"] else None
    sd = since(m["dd"]) if m["dd"] else None
    if sd is None:
        dernier = "---"
    else:
        r = m["da"] - sd
        dernier = dur(sd) + ("/%d" % r if r > 0 else "")
    return ("---" if sa is None else "%s (%s)" % (m["cid"], dur(sa)),
            "---" if sp is None else "%s (%s)%s" % (m["pr"], dur(sp), (" " + m["pr2"]) if m["pr2"] else ""), dernier)


def couleurs_tags(c):
    """Couleurs (fond, texte) de chaque étiquette de rangée pour une palette."""
    base = {"avecagent": (c["dispo"], FG_ETAT["dispo"]), "aucunagent": (c["pause"], FG_ETAT["pause"]), "appelencours": (c["appel"], FG_ETAT["appel"]), "": (c["carte"], c["texte"]),
            "dispo": (c["dispo"], FG_ETAT["dispo"]), "pause": (c["pause"], FG_ETAT["pause"]), "direct": (c["direct"], FG_ETAT["direct"]),
            "finalise": (c["finalise"], c.get("fg_finalise", FG_ETAT["finalise"])), "appel": (c["appel"], FG_ETAT["appel"]), "sonne": (c["sonne"], FG_ETAT["sonne"]),
            "debr": (c["debr"], FG_ETAT["debr"]), "titre": (c["entete"], c["bleu"])}
    for tag in [t for t in base if t not in ("", "titre")]:
        base[tag + "_b"] = (ombre(base[tag][0]), base[tag][1])
    return base


class Flux(tk.Frame):
    """Range ses éléments en lignes et passe à la ligne quand la largeur manque : aucun texte n'est coupé."""

    def __init__(self, parent, **kw):
        super().__init__(parent, **kw)
        self.items = []
        self.caches = set()
        self._sig = None
        self._job = None
        self.bind("<Configure>", lambda e: self.planifier())

    def ajouter(self, w, padx=3, pady=0, droite=False):
        self.items.append((w, padx, pady, droite))
        w.bind("<Configure>", lambda e: self.planifier(), add="+")
        self.planifier()

    def montrer(self, w, oui=True):
        (self.caches.discard if oui else self.caches.add)(w)
        self.planifier()

    def visibles(self):
        return [i for i in self.items if i[0] not in self.caches]

    def largeur_ligne(self):
        return sum(i[0].winfo_reqwidth() + 2 * i[1] for i in self.visibles())

    def planifier(self):
        if self._job is None:
            self._job = self.after_idle(self.ranger)

    def ranger(self):
        self._job = None
        W = self.winfo_width()
        vis = self.visibles()
        sig = (W, tuple((id(i[0]), i[0].winfo_reqwidth(), i[0].winfo_reqheight()) for i in vis))
        if W < 50 or sig == self._sig:
            return
        self._sig = sig
        rangees, cour, x = [], [], 0
        for it in vis:
            lw = it[0].winfo_reqwidth() + 2 * it[1]
            if cour and x + lw > W:
                rangees.append(cour)
                cour, x = [], 0
            cour.append(it)
            x += lw
        rangees.append(cour)
        for it in self.caches:
            it.place_forget()
        y = 0
        for ligne in rangees:
            x, poussee = 0, False
            droite_w = sum(i[0].winfo_reqwidth() + 2 * i[1] for i in ligne if i[3])
            for w, px, py, d in ligne:
                if len(rangees) == 1 and d and not poussee:
                    x = max(x, W - droite_w)
                    poussee = True
                w.place(x=x + px, y=y + py)
                x += w.winfo_reqwidth() + 2 * px
            y += max(w.winfo_reqheight() + 2 * py for w, px, py, d in ligne)
        self.configure(height=max(1, y))


UPDATE_URL = "https://github.com/simon-roy27/SQBSL/releases/download/Monitor/"
UPDATE_ZIP = "Moniteur.zip"
UPDATE_VERSION_FILE = "Moniteur.version"
UPDATE_EVERY_MS = 6 * 3600 * 1000
UPDATE_ROUGE = "#dc2626"
PROGRAMMES = ("Moniteur.pyw", os.path.join("MW", "Moniteur-Web.pyw"))


def ver_tuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", v)[:3])


def ssl_context():
    """Certificat vérifié, sans la règle stricte que refusent les proxys d'entreprise (clé SKI absente)."""
    ctx = ssl.create_default_context()
    ctx.verify_flags &= ~ssl.VERIFY_X509_STRICT
    return ctx


class Updater:
    """Surveille GitHub (release Monitor) ; une mise à jour remplace les fichiers du dossier puis relance Moniteur."""

    def __init__(self):
        self.app = None
        self.found = None
        self.vues = []
        self._offered = None

    @staticmethod
    def dev():
        return os.path.exists(os.path.join(HERE, "publish_release.py"))

    def start(self, app):
        self.app = app
        if not self.dev():
            app.root.after(3000, self.check)

    def check(self):
        threading.Thread(target=self._read, args=(False,), daemon=True).start()
        self.app.root.after(UPDATE_EVERY_MS, self.check)

    def check_now(self):
        if self.dev():
            messagebox.showinfo(APPNAME, "Dossier de développement : mise à jour désactivée.", parent=self.app.parent())
            return
        threading.Thread(target=self._read, args=(True,), daemon=True).start()

    def _read(self, manual):
        try:
            with urllib.request.urlopen(UPDATE_URL + UPDATE_VERSION_FILE, timeout=8, context=ssl_context()) as r:
                v = r.read().decode("utf-8-sig").strip()
        except (OSError, ValueError):
            v = None
        try:
            self.app.root.after(0, lambda: self._result(v, manual))
        except (RuntimeError, tk.TclError):
            pass

    def _result(self, v, manual):
        parent = self.app.parent()
        if v and re.fullmatch(r"\d+\.\d+\.\d+", v) and ver_tuple(v) > ver_tuple(VERSION):
            self.found = v
            for vue in self.vues:
                self.paint(vue)
            if manual or self._offered != v:
                self._offered = v
                self.offer()
        elif manual and not v:
            messagebox.showwarning(APPNAME, "Impossible de lire la version sur GitHub (release Monitor).", parent=parent)
        elif manual:
            messagebox.showinfo(APPNAME, "Tu as déjà la dernière version (%s)." % VERSION, parent=parent)

    def paint(self, vue):
        if not self.found:
            return
        try:
            vue.lt.configure(text="%s — mise à jour %s disponible (cliquer)" % (vue.lt_base, self.found), fg=UPDATE_ROUGE,
                             cursor="hand2", font=(vue.fam, max(8, vue.hs_haut - 1), "bold"))
            vue.lt.bind("<Button-1>", lambda e: self.offer())
        except tk.TclError:
            pass

    def offer(self):
        if not self.found:
            return
        app = self.app
        if not messagebox.askyesno(APPNAME, "La version %s est disponible (actuelle : %s).\n\nL'installer maintenant ? Moniteur va redémarrer."
                                   % (self.found, VERSION), parent=app.parent()):
            return
        try:
            self.install()
        except Exception as e:
            messagebox.showerror(APPNAME, "La mise à jour n'a pas été faite :\n%s" % e, parent=app.parent())
            return
        subprocess.Popen([sys.executable, os.path.join(HERE, "Moniteur.pyw"), *sys.argv[1:]], cwd=HERE)
        app.quit()

    def install(self):
        with urllib.request.urlopen(UPDATE_URL + UPDATE_ZIP, timeout=60, context=ssl_context()) as r:
            data = r.read()
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            fichiers = {n: z.read(n) for n in z.namelist() if not n.endswith("/") and n != "Update.py"}
        if fichiers.get(UPDATE_VERSION_FILE, b"").decode("utf-8-sig").strip() != self.found:
            raise OSError("l'archive ne contient pas la version %s (publication en cours ?)" % self.found)
        cibles = []
        for nom, contenu in fichiers.items():
            dst = os.path.normpath(os.path.join(HERE, *nom.split("/")))
            if os.path.commonpath([HERE, dst]) != HERE:
                raise OSError("chemin refusé dans l'archive : %s" % nom)
            cibles.append((dst, contenu))
        for nom in PROGRAMMES:
            src = os.path.join(HERE, nom)
            base, ext = os.path.splitext(os.path.basename(nom))
            arch = os.path.join(HERE, "Archives", "%s_%s%s" % (base, VERSION, ext))
            if os.path.exists(src) and not os.path.exists(arch):
                os.makedirs(os.path.dirname(arch), exist_ok=True)
                shutil.copy2(src, arch)
        prets = []
        try:
            for dst, contenu in cibles:
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                with open(dst + ".new", "wb") as f:
                    f.write(contenu)
                prets.append(dst)
            for dst in prets:
                os.replace(dst + ".new", dst)
        finally:
            for dst in prets:
                if os.path.exists(dst + ".new"):
                    os.remove(dst + ".new")


UPDATER = Updater()


class Vue:
    """Une fenêtre d'affichage : mode 'files', 'agents' ou 'tout'."""

    def __init__(self, app, win, mode, n):
        self.app, self.win, self.mode, self.n = app, win, mode, n
        self.reg = []
        self.meta = {}
        self.tq = self.ta = self.bt = self.lbl_etat = None
        self.job = None
        self.rect = None
        self.fs = False
        self.manque_ecran = False
        self.sn = "V%d" % n
        self.vp = app.p["vues"].setdefault(mode, {})
        self.vp.setdefault("scale", 1.0)
        self.vp.setdefault("ajuster", True)
        self.vp.setdefault("theme", "Auto")
        self.vp.setdefault("gras", False)
        self.vp.setdefault("bas", 1.0)
        self.bas = set()
        self.ui_pt = 10
        self.hs_haut = 10
        self.compact = False
        self.appl = {}
        self.cols = {}
        self.longs = {}
        self.refit = True
        self.avec_donnees = set()
        self.brut = {}
        self.retour = {}
        self.barres = []
        self.flux = []
        self.bar = None
        self.reessais = 0
        self.garde = []
        self.recompute()
        titre = {"files": " — Files", "agents": " — Agents"}.get(mode, "")
        win.title("%s%s — v%s" % (APPNAME, titre, VERSION))
        win.protocol("WM_DELETE_WINDOW", app.quit)
        win.bind("<F12>", lambda e: app.quit())
        win.bind("<Button-1>", lambda e: win.focus_force(), add="+")
        win.bind("<F5>", lambda e: self.toggle_ajuster())
        win.bind("<F6>", lambda e: self.set_scale(-0.1))
        win.bind("<F7>", lambda e: self.set_scale(0.1))
        win.bind("<F11>", lambda e: self.plein_ecran(not self.fs))
        self.build()
        win.bind("<Configure>", lambda e: self.limiter_textes() if e.widget is win else None, add="+")

    def plein_ecran(self, on):
        win, r = self.win, self.rect
        self.fs = on
        win.withdraw()
        if on:
            win.overrideredirect(True)
            if r is None:
                r = (0, 0, win.winfo_screenwidth(), win.winfo_screenheight())
            win.geometry("%dx%d+%d+%d" % (r[2], r[3], r[0], r[1]))
            win.attributes("-topmost", True)
        else:
            win.attributes("-topmost", False)
            win.overrideredirect(False)
            if r:
                w, h = int(r[2] * 0.8), int(r[3] * 0.8)
                win.geometry("%dx%d+%d+%d" % (w, h, r[0] + (r[2] - w) // 2, r[1] + (r[3] - h) // 2))
        win.update_idletasks()
        win.deiconify()
        win.focus_force()

    def w(self, widget, role):
        self.reg.append((widget, role))
        return widget

    def btn(self, parent, txt, cmd, side="left"):
        b = self.w(tk.Button(parent, text=txt, command=cmd, relief="flat", padx=10, pady=3, bd=0), "btn")
        if isinstance(parent, Flux):
            parent.ajouter(b, 3, 5, droite=side == "right")
        else:
            b.pack(side=side, padx=3, pady=5)
        return b

    def build(self):
        app, win = self.app, self.win
        user = app.boot.get("user")
        head = self.head = self.w(Flux(win), "bleu")
        self.defile = tk.Canvas(win, bg="#b91c1c", highlightthickness=0, bd=0)
        self.defile_txt = self.defile.create_text(0, 0, anchor="w", fill="#ffffff", text="")
        self.anim = None
        self.defile_etat = None
        self.defile_t = None
        self.logo_banniere = None
        self.defile_x = 0
        self.defile_lx = 0
        self.defile_em = 20.0
        self.pied_h = 0
        self.defile_box = 0
        self.defile_logo = None
        self.barres.append(head)
        head.pack(fill="x")
        titre = app.boot.get("titre") or "Moniteur"
        contacts = [("%s : %s" % (c[2] if len(c) > 2 else c[0], c[1]), False) for c in app.boot.get("contacts") or []]
        page = {"files": " — Files d'attente", "agents": " — Agents"}.get(self.mode, "")
        for t, b in [(titre + page, True)] + contacts:
            head.ajouter(self.w(tk.Label(head, text=t), "bleub" if b else "bleu"), 10, 6)
        self.lbl_sync = self.w(tk.Label(head, text=""), "bleu")
        head.ajouter(self.lbl_sync, 8, 0, droite=True)
        self.b_aj = self.btn(head, "", self.toggle_ajuster, "right")
        moins = self.btn(head, "A−", lambda: self.set_scale(-0.1), "right")
        plus = self.btn(head, "A+", lambda: self.set_scale(0.1), "right")
        self.b_piv = self.btn(head, "Pivoter ▾", lambda: self.menu_orientation(self.b_piv), "right")
        theme = self.b_theme = self.btn(head, "Thème", self.cycle_theme, "right")
        self.b_gras = self.btn(head, "Gras", self.toggle_gras, "right")
        self.b_pol = self.btn(head, "Police ▾", lambda: self.menu_police(self.b_pol), "right")
        suite = [self.btn(head, t, c, "right") for t, c in (("Aide", app.aide), ("Colonnes ↺", self.reset_cols), ("Page web", app.ouvrir_page), ("Relancer", app.placer), ("Minimiser", app.minimiser), ("Quitter", app.quit))]
        self.btns_entete = [self.b_aj, moins, plus, self.b_piv, theme, self.b_gras, self.b_pol] + suite
        self.b_menu = self.btn(head, "☰", lambda: self.menu_hamburger(self.b_menu), "right")
        head.montrer(self.b_menu, False)
        self.flux.append(head)

        if user and self.mode in ("agents", "tout"):
            bar = self.bar = self.w(Flux(win), "fond")
            self.barres.append(bar)
            bar.pack(fill="x", padx=6)
            self.btn(bar, "Bottin…", app.show_bottin)
            self.btn(bar, "Bottin Octopus…", app.show_octopus)
            self.btn(bar, "Combiné…", lambda: app.saisie("Inscrire la destination", "", lambda n: app.call(valider_dest(n), "composer")))
            self.btn(bar, "Coller…", app.coller)
            self.bs = self.btn(bar, "Statut ▾", lambda: app.menu_statut(self.bs))
            self.bt = self.btn(bar, "Transfert direct…", app.show_transfert)
            bar.montrer(self.bt, False)
            self.lbl_etat = self.w(tk.Label(bar, text="…", padx=10, pady=3), "etat")
            bar.ajouter(self.lbl_etat, 8, 0)
            self.flux.append(bar)

        foot = self.foot = self.w(tk.Frame(win), "fond")
        foot.pack(side="bottom", fill="x")
        self.img = None
        self.logo0 = None
        self.logo_png = self.logo_blanc = self.logo_sombre_png = None
        self.logo_f = 0
        self.lbl_logo = None
        ligne = self.w(tk.Frame(foot), "fond")
        ligne.pack(pady=4)
        self.logo_png, self.logo_sombre_png = app.logos
        if self.logo_png:
            try:
                self.logo0 = tk.PhotoImage(master=win, data=base64.b64encode(self.logo_png).decode("ascii"))
                self.lbl_logo = self.w(tk.Label(ligne), "fond")
                self.lbl_logo.pack(side="left", padx=(0, 10))
                self.bas.add(self.lbl_logo)
            except Exception:
                pass
        lt = self.w(tk.Label(ligne, text="%s v%s%s" % (titre, VERSION, " - " + app.boot["pied"] if app.boot.get("pied") else "")), "gris")
        lt.pack(side="left")
        self.lt = lt
        self.lt_base = lt.cget("text")
        UPDATER.vues.append(self)
        UPDATER.paint(self)
        self.bas.add(lt)
        zb = self.w(tk.Frame(foot), "fond")
        zb.place(relx=1.0, rely=1.0, anchor="se")
        self.btn(zb, "A−", lambda: self.set_bas(-0.1))
        self.btn(zb, "A+", lambda: self.set_bas(0.1))
        self.lbl_msg = self.w(tk.Label(win, anchor="w", padx=8), "titre")
        self.lbl_msg.pack(side="bottom", fill="x")
        self.bas.add(self.lbl_msg)

        leg = self.leg = self.w(Flux(win), "fond")
        leg.pack(side="bottom", fill="x", padx=6, pady=4)
        self.flux.append(leg)
        for k, t in LEGENDE:
            chip = self.w(tk.Label(leg, text=t, padx=8, pady=2), "chip:" + k)
            leg.ajouter(chip, 3, 1)
            self.bas.add(chip)
        if self.mode in ("files", "tout"):
            self.octo_flux = self.w(Flux(win), "fond")
            self.octo_flux.pack(side="bottom", fill="x", padx=8)
            self.flux.append(self.octo_flux)
            self.lbl_octo = [self.w(tk.Label(self.octo_flux, anchor="w", pady=3), "fond") for _ in range(4)]
            for lbl in self.lbl_octo:
                self.octo_flux.ajouter(lbl, 8, 0)
                self.bas.add(lbl)
            self.maj_octo("Octopus —")
        else:
            self.lbl_octo = None
            self.octo_flux = None

        body = self.body = self.w(tk.Frame(win), "fond")
        body.pack(fill="both", expand=True, padx=6, pady=4)
        if self.mode == "tout":
            pw = tk.PanedWindow(body, orient="horizontal", sashwidth=6, bd=0)
            self.w(pw, "fond")
            pw.pack(fill="both", expand=True)
            self.tq = self.carte(pw, "FILES D'ATTENTE", COLS_Q, 10, True)
            self.ta = self.carte(pw, "AGENTS", COLS_A, 5, True)
        elif self.mode == "files":
            self.tq = self.carte(body, "FILES D'ATTENTE", COLS_Q, 10, False)
        else:
            self.ta = self.carte(body, "AGENTS", COLS_A, 5, False)
        for t, kind in ((self.tq, "q"), (self.ta, "a")):
            if t is not None:
                t.bind("<ButtonRelease-1>", lambda e, t=t, k=kind: app.click(self, t, e, k))
                t.bind("<Configure>", lambda e: self.ajuster_plus())

    def carte(self, parent, titre, cols, n, paned):
        fr = self.w(tk.Frame(parent), "fond")
        inner = tk.Frame(fr)
        inner.pack(fill="both", expand=True)
        t = ttk.Treeview(inner, columns=list(range(n)), show="headings", selectmode="none", style=self.sn + ("Q" if n == 10 else "A") + ".Treeview")
        for i, c in enumerate(cols):
            t.heading(i, text=c)
            t.column(i, anchor="w" if i == 0 else "center", width=190 if i == 0 else 90, minwidth=40, stretch=True)
        t.cle = "cols_q" if n == 10 else "cols_a"
        sv = self.vp.get(t.cle)
        if isinstance(sv, list) and len(sv) == n:
            for i, w in enumerate(sv):
                t.column(i, width=int(w))
        sb = ttk.Scrollbar(inner, orient="vertical", command=t.yview)
        t.pack(side="left", fill="both", expand=True)

        def defiler(a, b):
            sb.set(a, b)
            if float(a) <= 0.0 and float(b) >= 1.0:
                sb.pack_forget()
            elif not sb.winfo_manager():
                sb.pack(side="right", fill="y", before=t)
        t.configure(yscrollcommand=defiler)
        sbx = ttk.Scrollbar(fr, orient="horizontal", command=t.xview)

        def defiler_x(a, b):
            sbx.set(a, b)
            if float(a) <= 0.0 and float(b) >= 1.0:
                sbx.pack_forget()
            elif not sbx.winfo_manager():
                sbx.pack(side="bottom", fill="x", before=inner)
        t.configure(xscrollcommand=defiler_x)
        if paned:
            parent.add(fr, stretch="always", width=860 if n == 10 else 600)
        else:
            fr.pack(fill="both", expand=True)
        return t

    # ---- thème / taille (propres à chaque fenêtre) ----
    def theme_name(self):
        t = self.vp["theme"]
        if t == "Auto":
            try:
                import winreg
                k = winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize")
                t = "Light" if winreg.QueryValueEx(k, "AppsUseLightTheme")[0] else "Dark"
            except Exception:
                t = "Light"
        return t

    def recompute(self):
        self.pal = PAL[self.theme_name()]

    def menu_orientation(self, bouton):
        try:
            dev = peripherique_sous(self.win)
            actuelle = reglages_ecran(dev).dmDisplayOrientation
        except Exception as e:
            self.lbl_msg.configure(text="Orientation indisponible : %s" % e)
            return
        m = tk.Menu(self.win, tearoff=0)
        for i, nom in enumerate(ORIENTATIONS):
            m.add_command(label=("✓ " if i == actuelle else "    ") + nom, command=lambda i=i: self.pivoter(dev, i, actuelle))
        m.tk_popup(bouton.winfo_rootx(), bouton.winfo_rooty() + bouton.winfo_height())

    def pivoter(self, dev, nouvelle, ancienne):
        """Pivote l'écran Windows ; sans confirmation dans DELAI_ORIENTATION s, l'ancienne orientation revient."""
        if nouvelle == ancienne:
            return
        try:
            pivoter_ecran(dev, nouvelle, tester=True)
            pivoter_ecran(dev, nouvelle)
        except Exception as e:
            self.lbl_msg.configure(text="Rotation impossible : %s" % e)
            return
        app = self.app
        app.root.after(1200, app.placer)
        d = app.dialog("Orientation")
        restant = [DELAI_ORIENTATION]
        garde = []
        lbl = tk.Label(d, padx=20, pady=14, bg=self.pal["fond"], fg=self.pal["texte"], font=("Segoe UI", 11))
        lbl.pack()

        def tic():
            if garde or not d.winfo_exists():
                return
            lbl.configure(text="Garder l'orientation « %s » ?\nRetour automatique dans %d s." % (ORIENTATIONS[nouvelle], restant[0]))
            if restant[0] <= 0:
                d.destroy()
                return
            restant[0] -= 1
            d.after(1000, tic)

        def garder(_=None):
            garde.append(1)
            d.destroy()
        b = tk.Button(d, text="Garder", command=garder, padx=14)
        b.pack(pady=(0, 14))
        d.bind("<Return>", garder)
        b.focus_set()
        tic()
        app.finir(d)
        if not garde:
            try:
                pivoter_ecran(dev, ancienne)
            except Exception as e:
                self.lbl_msg.configure(text="Retour impossible : %s" % e)
            app.root.after(1200, app.placer)

    def libelle_theme(self):
        """« Thème : Auto (sombre) », « Thème : Clair » ou « Thème : Sombre » : le thème actif."""
        noms = {"Light": "Clair", "Dark": "Sombre"}
        if self.vp["theme"] == "Auto":
            return "Thème : Auto (%s)" % noms[self.theme_name()].lower()
        return "Thème : " + noms[self.vp["theme"]]

    def cycle_theme(self):
        o = ["Auto", "Light", "Dark"]
        self.vp["theme"] = o[(o.index(self.vp["theme"]) + 1) % 3]
        save_prefs(self.app.p)
        self.recompute()
        self.apply_theme()
        self.lbl_msg.configure(text=self.libelle_theme())

    def set_scale(self, d):
        """A− / A+ : taille choisie par l'utilisateur, plafonnée par la place disponible (rien ne doit être coupé)."""
        if self.vp["ajuster"]:
            actuelle = next((self.appl[k][0][4] for k in (self.sn + "Q", self.sn + "A") if k in self.appl), None)
            if actuelle:
                self.vp["scale"] = actuelle / 10
        self.vp["ajuster"] = False
        self.vp["scale"] = round(min(2.5, max(0.5, self.vp["scale"] + d)), 1)
        save_prefs(self.app.p)
        self.apply_theme()
        self.win.after(600, self.verifier_taille)

    def verifier_taille(self):
        """Si la taille demandée ne tient pas, on garde la plus grande qui tient et on le dit."""
        reelle = next((self.appl[k][0][4] for k in (self.sn + "Q", self.sn + "A") if k in self.appl), None)
        if reelle and not self.vp["ajuster"] and reelle < int(round(10 * self.vp["scale"])):
            self.vp["scale"] = round(reelle / 10, 1)
            save_prefs(self.app.p)
            self.lbl_msg.configure(text="Taille maximale : au-delà, du texte serait coupé")

    def set_bas(self, d):
        self.vp["bas"] = round(min(2.5, max(0.6, self.vp["bas"] + d)), 1)
        save_prefs(self.app.p)
        self.apply_theme()

    def toggle_ajuster(self):
        self.vp["ajuster"] = not self.vp["ajuster"]
        save_prefs(self.app.p)
        self.apply_theme()

    def logo_fit(self):
        if self.logo0 is None:
            return
        sombre = self.theme_name() == "Dark"
        if sombre and self.logo_blanc is None:
            try:
                png = self.logo_sombre_png or blanchir_logo(self.logo_png)
                self.logo_blanc = tk.PhotoImage(master=self.win, data=base64.b64encode(png).decode("ascii"))
            except Exception:
                self.logo_blanc = self.logo0
        src = self.logo_blanc if sombre else self.logo0
        cible = max(16, int(42 * self.vp["bas"]))
        f = max(1, int(round(src.height() / cible)))
        if (f, sombre) != self.logo_f:
            self.logo_f = (f, sombre)
            self.img = src.subsample(f)
            self.lbl_logo.configure(image=self.img)

    def set_ui(self, pt):
        if abs(pt - self.ui_pt) <= 1:
            return
        now = time.time()
        self.garde = [t for t in self.garde if now - t < 1.5]
        if len(self.garde) >= 6:
            return
        self.garde.append(now)
        self.ui_pt = pt
        self.apply_theme(False)
        self.ajuster_plus()

    def apply_theme(self, refit=True):
        c = self.pal
        hsb = max(7, int(round(10 * self.vp["bas"])))
        for w, role in self.reg:
            try:
                if isinstance(w, (tk.Frame, tk.PanedWindow)):
                    w.configure(bg=c["bleu"] if role == "bleu" else c["fond"])
                    continue
                hs = hsb if w in self.bas else self.hs_haut
                if role in ("bleu", "bleub"):
                    w.configure(bg=c["bleu"], fg="#ffffff", font=(self.fam, hs, "bold" if role == "bleub" else "normal"))
                elif role == "btn":
                    w.configure(bg=c["entete"], fg=c["bleu"], activebackground=c["bord"], activeforeground=c["bleu"], font=(self.fam, hs))
                elif role == "fond":
                    w.configure(bg=c["fond"], fg=c["texte"], font=(self.fam, hs))
                elif role == "gris":
                    alerte = bool(UPDATER.found) and w is getattr(self, "lt", None)
                    w.configure(bg=c["fond"], fg=UPDATE_ROUGE if alerte else c["gris"],
                                font=(self.fam, max(8, hs - 1), "bold") if alerte else (self.fam, max(8, hs - 1)))
                elif role == "titre":
                    w.configure(bg=c["entete"], fg=c["bleu"], font=(self.fam, max(8, hs - 1), "bold"))
                elif role == "etat":
                    w.configure(font=(self.fam, hs, "bold"))
                elif role.startswith("chip:"):
                    k = role[5:]
                    w.configure(bg=c[k], fg=c.get("fg_" + k, FG_ETAT.get(k, c["texte"])), font=(self.fam, max(8, hs - 1)))
            except Exception:
                pass
        self.win.configure(bg=c["fond"])
        self.b_aj.configure(text="Ajusté" if self.vp["ajuster"] else "Manuel")
        self.b_gras.configure(text="Gras ✓" if self.vp["gras"] else "Gras")
        self.b_theme.configure(text=self.libelle_theme())
        for t in (self.tq, self.ta):
            if t is None:
                continue
            for tag, (bg, fg) in couleurs_tags(c).items():
                t.tag_configure(tag, background=bg, foreground=fg)
        self.etat()
        self.logo_fit()
        for f in self.flux:
            f.planifier()
        self.limiter_textes()
        if refit:
            self.refit = True
            self.ajuster()

    def save_cols(self, tree):
        if self.vp["ajuster"]:
            return
        w = [int(tree.column(i, "width")) for i in range(len(tree["columns"]))]
        if self.vp.get(tree.cle) != w:
            self.vp[tree.cle] = w
            save_prefs(self.app.p)

    def reset_cols(self):
        for t, n in ((self.tq, 10), (self.ta, 5)):
            if t is not None:
                self.vp.pop(t.cle, None)
                for i in range(n):
                    t.column(i, width=190 if i == 0 else 90)
        self.longs.clear()
        self.cols.clear()
        self.retour.clear()
        self.refit = True
        save_prefs(self.app.p)
        self.lbl_msg.configure(text="Largeur des colonnes réinitialisée")
        self.ajuster_plus()

    def largeurs(self, t, pt, hp=None, memo=None, bas=False):
        """Largeur de chaque colonne : texte des rangées en pt, en-tête de colonne en hp (gras) ; memo évite de remesurer.
        bas=True : largeur minimale si les textes longs des colonnes RETOURNABLES passent sur deux lignes."""
        hp = hp or pt
        memo = {} if memo is None else memo
        n = len(t["columns"])
        if "v" not in memo:
            memo["v"] = []
            for iid in t.get_children():
                br = self.brut.get((t.cle, iid), {})
                memo["v"].append([br.get(c, str(v)) for c, v in enumerate(t.item(iid, "values"))])
            memo["h"] = [str(t.heading(i, "text")) for i in range(n)]
        if ("c", pt) not in memo:
            f = memo[("f", pt, 0)] = self.police(pt)
            longs = self.longs.setdefault(t.cle, [GABARITS.get(t.cle, {}).get(i, "") for i in range(n)])
            corps, bas_c = [], []
            for i in range(n):
                best, bw = longs[i], f.measure(longs[i])
                for r in memo["v"]:
                    w = f.measure(r[i])
                    if w > bw:
                        best, bw = r[i], w
                longs[i] = best
                corps.append(bw)
                if i in RETOURNABLES.get(t.cle, ()):
                    mini = 0
                    for txt in [longs[i]] + [r[i] for r in memo["v"]]:
                        c = coupe(f, txt)
                        mini = max(mini, min(f.measure(txt), c[0]) if c else f.measure(txt))
                    bas_c.append(mini)
                else:
                    bas_c.append(bw)
            memo[("c", pt)] = (corps, f.measure("0:00"), bas_c)
        if ("e", hp) not in memo:
            fb = memo[("f", hp, 1)] = tkfont.Font(family=self.fam, size=hp, weight="bold")
            memo[("e", hp)] = [fb.measure(x) for x in memo["h"]]
        corps, marge, bas_c = memo[("c", pt)]
        tete = memo[("e", hp)]
        dyn = (4,) if t.cle == "cols_q" else (1, 2, 4)
        pad = int(pt * 1.4) + 10
        ref = bas_c if bas else corps
        return [max(ref[i], tete[i]) + (marge if i in dyn else 0) + pad for i in range(n)]

    @staticmethod
    def repartir(haut, bas, dispo):
        """Largeurs comprises entre bas et haut dont la somme tient dans dispo : on retire d'abord aux colonnes qui peuvent passer
        sur deux lignes, au prorata de leur marge."""
        exces = sum(haut) - dispo
        if exces <= 0:
            part = (dispo - sum(haut)) // len(haut)
            return [x + part for x in haut]
        marge = [h - b for h, b in zip(haut, bas)]
        f = min(1.0, exces / max(1, sum(marge)))
        return [h - int(m * f + 0.999) for h, m in zip(haut, marge)]

    def police(self, pt):
        """Police du texte des rangées, en gras si le bouton Gras est actif."""
        return tkfont.Font(family=self.fam, size=pt, weight="bold" if self.vp["gras"] else "normal")

    def toggle_gras(self):
        self.vp["gras"] = not self.vp["gras"]
        save_prefs(self.app.p)
        self.apply_theme()

    def deux_lignes(self, pt):
        """Hauteur de rangée nécessaire pour deux lignes de texte."""
        return int(tkfont.Font(family=self.fam, size=pt).metrics("linespace") * 2.2) + 8

    def habille(self, cle, col, raw):
        """Texte affiché : sur deux lignes si, et seulement si, il dépasse la largeur de sa colonne."""
        r = self.retour.get(cle)
        if not r or col not in RETOURNABLES.get(cle, ()) or r[0].measure(raw) <= r[1][col]:
            return raw
        c = coupe(r[0], raw)
        return c[1] if c and c[0] <= r[1][col] else raw

    def afficher(self, t, iid, col, raw):
        self.brut.setdefault((t.cle, iid), {})[col] = raw
        txt = self.habille(t.cle, col, raw)
        if str(t.set(iid, col)) != txt:
            t.set(iid, col, txt)

    def regler_retour(self, t, pt, cols, retour):
        """Mémorise la police et la largeur disponible de chaque colonne, puis remet les cellules en forme (une ou deux lignes)."""
        if retour:
            f = self.police(pt)
            pad, marge = int(pt * 1.4) + 10, f.measure("0:00")
            dyn = (4,) if t.cle == "cols_q" else (1, 2, 4)
            self.retour[t.cle] = (f, [cols[i] - pad - (marge if i in dyn else 0) for i in range(len(cols))])
        else:
            self.retour[t.cle] = None
        for iid in t.get_children():
            for col, raw in self.brut.get((t.cle, iid), {}).items():
                if col in RETOURNABLES.get(t.cle, ()):
                    self.afficher(t, iid, col, raw)

    @staticmethod
    def elargir(courant, besoin):
        """Comme un glisser à la main : seules les colonnes devenues trop étroites s'élargissent, en prenant la place sur le jeu
        des autres ; les colonnes qui suffisent ne bougent pas. None si le jeu ne suffit pas (il faut alors tout réajuster)."""
        cols = list(courant)
        manque = {i: besoin[i] - cols[i] for i in range(len(cols)) if cols[i] < besoin[i]}
        if not manque:
            return cols
        jeu = {i: cols[i] - besoin[i] for i in range(len(cols)) if cols[i] > besoin[i]}
        total, dispo = sum(manque.values()), sum(jeu.values())
        if dispo < total:
            return None
        for i, m in manque.items():
            cols[i] += m
        reste = total
        for i, j in sorted(jeu.items(), key=lambda kv: -kv[1]):
            pris = min(j, reste, int(total * j / dispo) + 1)
            cols[i] -= pris
            reste -= pris
        return cols

    def police_largeur(self, t, pt, dispo):
        """Plus grande police de rangée (≤ pt) dont les colonnes tiennent ; l'en-tête peut descendre à 60 % pour laisser grandir les rangées."""
        memo = {}
        while pt > POLICE_MIN:
            for hp in range(pt, max(POLICE_MIN, int(pt * RATIO_TETE.get(t.cle, 0.6))) - 1, -1):
                if sum(self.largeurs(t, pt, hp, memo)) <= dispo:
                    return pt, hp, memo
            pt -= 1
        return POLICE_MIN, POLICE_MIN, memo

    def plan(self, t, pt, dispo, H, tete, n):
        """Choisit entre réduire la police (une ligne par cellule) et passer les textes longs sur deux lignes, selon ce qui
        garde la plus grande police. Retourne (police des rangées, police d'en-tête, mesures, deux lignes ?)."""
        pt1, hp1, memo1 = self.police_largeur(t, pt, dispo)
        if pt1 >= pt or n == 0 or not RETOURNABLES.get(t.cle):
            return pt1, hp1, memo1, False
        memo2 = {}
        for p in range(pt, pt1, -1):
            if tete + n * self.deux_lignes(p) > H - 4:
                continue
            for hp in range(p, max(POLICE_MIN, int(p * RATIO_TETE.get(t.cle, 0.6))) - 1, -1):
                if sum(self.largeurs(t, p, hp, memo2, True)) <= dispo:
                    return p, hp, memo2, True
        return pt1, hp1, memo1, False

    def hauteur_rangee(self, t, pt, mini, H):
        """Minimum = mini ; le reste de l'espace libre est réparti à parts égales entre les rangées."""
        rangs = t.get_children()
        if not rangs or H < 50:
            return mini
        t.update_idletasks()
        box = t.bbox(rangs[0])
        tete = box[1] if box else tkfont.Font(family=self.fam, size=pt, weight="bold").metrics("linespace") + 12
        libre = H - tete - len(rangs) * mini - 2
        return mini + libre // len(rangs) if libre > 0 else mini

    def ajuster_plus(self):
        if self.job:
            self.win.after_cancel(self.job)
        self.job = self.win.after(120, self.ajuster)

    def limiter_textes(self):
        """Les textes longs du bas passent à la ligne au lieu d'être coupés."""
        W = self.win.winfo_width()
        if W < 200:
            return
        self.lbl_msg.configure(wraplength=W - 24)
        lg =self.lbl_logo.winfo_reqwidth() if self.lbl_logo is not None else 0
        self.lt.configure(wraplength=max(120, W - lg - 40))

    def maj_octo(self, texte):
        """Ligne Octopus : chaque groupe (« Incident : a / b / c ») reste d'une pièce ; on ne passe à la ligne qu'entre les groupes."""
        parts = re.split(r"\s{2,}", texte.strip())
        for i, lbl in enumerate(self.lbl_octo):
            if i < len(parts):
                lbl.configure(text=parts[i])
            self.octo_flux.montrer(lbl, i < len(parts))

    def ajuster_entete(self):
        """En-tête : réduit la police jusqu'à 8 pt pour garder les boutons ; s'il manque encore de la place, les boutons passent
        dans le menu ☰ (ils restent tous accessibles). Les textes de l'en-tête ne sont jamais coupés."""
        W = self.win.winfo_width()
        if W < 300 or not self.barres:
            return False
        self.win.update_idletasks()
        tete = self.barres[0]
        marges = {i[0]: i[1] for i in tete.items}
        largeur = lambda w: w.winfo_reqwidth() + 2 * marges[w]
        B = sum(largeur(b) for b in self.btns_entete)
        M = largeur(self.b_menu)
        L = sum(largeur(i[0]) for i in tete.items if i[0] not in self.btns_entete and i[0] is not self.b_menu)
        hs = self.hs_haut
        hyst = 20 if self.compact else 0
        choix = next(((h, False) for h in (10, 9, 8) if (L + B) * h / hs + hyst <= W), None)
        if choix is None:
            choix = next(((h, True) for h in (10, 9, 8) if (L + M) * h / hs <= W), (10, True))
        h, compact = choix
        if h == hs and compact == self.compact:
            return False
        self.hs_haut = h
        if compact != self.compact:
            self.compact = compact
            for b in self.btns_entete:
                tete.montrer(b, not compact)
            tete.montrer(self.b_menu, compact)
        self.apply_theme(False)
        return True

    def menu_hamburger(self, bouton):
        """Menu ☰ : les boutons de l'en-tête quand la place manque."""
        m = tk.Menu(self.win, tearoff=0, font=(self.fam, 14))
        autres = {self.b_piv: lambda: self.menu_orientation(self.b_menu), self.b_pol: lambda: self.menu_police(self.b_menu)}
        for b in self.btns_entete:
            m.add_command(label=b.cget("text"), command=autres.get(b, b.invoke))
        m.tk_popup(bouton.winfo_rootx(), bouton.winfo_rooty() + bouton.winfo_height())

    @property
    def fam(self):
        return self.vp.get("police") or "Segoe UI"

    def set_police(self, nom):
        self.vp["police"] = nom
        save_prefs(self.app.p)
        self.apply_theme()

    def menu_police(self, bouton):
        """Choix de la police au goût de l'utilisateur : polices courantes installées, ou toute la liste."""
        installees = set(tkfont.families(self.win))
        m = tk.Menu(self.win, tearoff=0, font=(self.fam, 14))
        for nom in POLICES:
            if nom in installees:
                m.add_command(label=("✓ " if nom == self.fam else "    ") + nom, command=lambda n=nom: self.set_police(n))
        m.add_separator()
        m.add_command(label="Autre police…", command=self.choisir_police)
        m.tk_popup(bouton.winfo_rootx(), bouton.winfo_rooty() + bouton.winfo_height())

    def choisir_police(self):
        app = self.app
        d = app.dialog("Choisir une police")
        noms = sorted({n for n in tkfont.families(self.win) if not n.startswith("@")}, key=str.lower)
        fr = tk.Frame(d, bg=self.pal["fond"])
        fr.pack(padx=10, pady=10)
        lb = tk.Listbox(fr, height=16, width=34, exportselection=False, font=(self.fam, 12))
        sb = ttk.Scrollbar(fr, command=lb.yview)
        lb.configure(yscrollcommand=sb.set)
        lb.pack(side="left")
        sb.pack(side="left", fill="y")
        for n in noms:
            lb.insert("end", n)
        if self.fam in noms:
            lb.selection_set(noms.index(self.fam))
            lb.see(noms.index(self.fam))

        def valider(_=None):
            sel = lb.curselection()
            if sel:
                d.destroy()
                self.set_police(noms[sel[0]])
        lb.bind("<Double-Button-1>", valider)
        d.bind("<Return>", valider)
        d.bind("<Escape>", lambda _: d.destroy())
        tk.Button(d, text="Choisir", command=valider, padx=14).pack(pady=(0, 10))
        app.finir(d)

    def ajuster(self):
        """Réajustement complet (police, rangées, colonnes) seulement au démarrage, au premier remplissage et sur action
        (Relancer, thème, A+ / A−, rotation) ; sinon une donnée plus longue n'élargit que sa colonne, comme à la main."""
        self.job = None
        if self.ajuster_entete():
            self.ajuster_plus()
        a = self.app
        c = self.pal
        st = a.style
        pts = []
        reessai = saute = False
        for t, chars in ((self.tq, 105), (self.ta, 80)):
            if t is None:
                continue
            sty = self.sn + ("Q" if t is self.tq else "A")
            H, W = t.winfo_height(), t.winfo_width()
            kids = t.get_children()
            tete_est = (t.bbox(kids[0]) or (0, 50))[1] if kids else 50
            memo = {}
            gele = self.appl.get(sty)
            complet = self.refit or gele is None or (bool(kids) and sty not in self.avec_donnees)
            retour = False
            if H < 50 or W < 50:
                saute = True
                continue
            if not complet:
                # Règle n° 1 : rien ne doit être coupé ni caché. Si la place manque (colonne trop longue, rangées de trop),
                # le réajustement complet est le seul moyen de tout garder visible, même sans action de l'utilisateur.
                pt, hp, retour = gele[0][4], gele[0][5], gele[0][6]
                etat = self.cols.get(sty)
                w = self.largeurs(t, pt, hp, memo, retour)
                mini_actuel = self.deux_lignes(pt) if retour else int(pt * 2.7)
                if (isinstance(etat, tuple) and self.elargir(etat[2], w) is None) or tete_est + len(kids) * mini_actuel > H:
                    complet = True
            if complet:
                pt = int(max(POLICE_MIN, min(40, (H - tete_est - 4) / (max(1, len(kids)) * 2.7))))
                if not self.vp["ajuster"]:
                    pt = min(pt, int(round(10 * self.vp["scale"])))
                pt, hp, memo, retour = self.plan(t, pt, W - 6, H, tete_est, len(kids))
                if kids:
                    self.avec_donnees.add(sty)
            mini = self.deux_lignes(pt) if retour else int(pt * 2.7)
            base = (c["carte"], c["texte"], c["entete"], c["bleu"], pt, hp, retour, self.vp["gras"], self.fam)
            ancien = self.appl.get(sty)
            if ancien is None or ancien[0] != base:
                st.configure(sty + ".Treeview", background=c["carte"], fieldbackground=c["carte"], foreground=c["texte"], rowheight=mini, font=(self.fam, pt, "bold") if self.vp["gras"] else (self.fam, pt), borderwidth=0)
                st.configure(sty + ".Treeview.Heading", background=c["entete"], foreground=c["bleu"], font=(self.fam, hp, "bold"), relief="flat")
                st.map(sty + ".Treeview", background=[("selected", c["carte"])], foreground=[("selected", c["texte"])])
                st.map(sty + ".Treeview.Heading", background=[("active", c["entete"])], foreground=[("active", c["bleu"])])
                rowh = self.hauteur_rangee(t, pt, mini, H)
                st.configure(sty + ".Treeview", rowheight=rowh)
            else:
                rowh = self.hauteur_rangee(t, pt, mini, H)
                if rowh != ancien[1]:
                    st.configure(sty + ".Treeview", rowheight=rowh)
            self.appl[sty] = (base, rowh)
            haut = self.largeurs(t, pt, hp, memo)
            bas = self.largeurs(t, pt, hp, memo, True) if retour else haut
            besoin = bas if retour else haut
            etat = self.cols.get(sty)
            cols = None
            if not complet and isinstance(etat, tuple) and etat[0] == base and len(etat[2]) == len(besoin):
                cols = self.elargir(etat[2], besoin)
                if cols is None:
                    cols = [max(etat[2][i], besoin[i]) for i in range(len(besoin))]
            if cols is None:
                cols = self.repartir(haut, bas, W - 6)
            avant = etat[2] if isinstance(etat, tuple) and len(etat[2]) == len(cols) else None
            for i, x in enumerate(cols):
                if avant is None or avant[i] != x:
                    t.column(i, width=x, stretch=False)
            self.cols[sty] = (base, W, cols)
            self.regler_retour(t, pt, cols, retour)
            t.update_idletasks()
            kids = t.get_children()
            tete_nouv = (t.bbox(kids[0]) or (0, tete_est))[1] if kids else tete_est
            if complet and abs(tete_nouv - tete_est) > 6 and self.reessais < 2:
                self.reessais += 1
                reessai = True
                self.ajuster_plus()
            else:
                self.reessais = 0
            pts.append(pt)
        if not reessai and not saute:
            self.refit = False

    # ---- rendu ----
    def maj_rangees(self, t, voulus, dyn):
        """Met le tableau à jour en place : on n'ajoute, ne déplace ou ne supprime que les rangées qui changent et on ne réécrit
        que les cellules modifiées (hors colonnes dyn, remplies chaque seconde par tick) : pas de clignotement."""
        ids = [v[0] for v in voulus]
        for iid in t.get_children():
            if iid not in ids:
                t.delete(iid)
                self.meta.pop(iid, None)
                self.brut.pop((t.cle, iid), None)
        for i, (iid, tag, values) in enumerate(voulus):
            if t.exists(iid):
                if t.index(iid) != i:
                    t.move(iid, "", i)
                if tuple(t.item(iid, "tags")) != (tag,):
                    t.item(iid, tags=(tag,))
                br = self.brut.setdefault((t.cle, iid), {})
                for c, v in enumerate(values):
                    if c not in dyn and br.get(c) != str(v):
                        self.afficher(t, iid, c, str(v))
            else:
                self.brut[(t.cle, iid)] = {c: str(v) for c, v in enumerate(values)}
                t.insert("", i, iid=iid, tags=(tag,), values=[self.habille(t.cle, c, str(v)) for c, v in enumerate(values)])

    def render_q(self, qs):
        if self.tq is None:
            return
        rows = rangees_q(qs)
        for iid, _, _, m in rows:
            self.meta[iid] = m
        self.maj_rangees(self.tq, [r[:3] for r in rows], (4,))
        self.ajuster_plus()

    def render_a(self, ags):
        if self.ta is None:
            return
        rows = rangees_a(ags)
        for iid, _, _, m in rows:
            if m:
                self.meta[iid] = m
        self.maj_rangees(self.ta, [r[:3] for r in rows], (1, 2, 4))
        self.ajuster_plus()

    def tick(self):
        if not self.app.gim["actif"] and not self.defile.winfo_manager():
            h = self.win.winfo_height() - self.body.winfo_y() - self.body.winfo_height() - 4
            if h > 20:
                self.pied_h = h
        if self.tq is not None:
            for iid in self.tq.get_children():
                self.afficher(self.tq, iid, 4, dyn_q(self.meta.get(iid)))
        if self.ta is not None:
            for iid in self.ta.get_children():
                m = self.meta.get(iid)
                if not m or iid.startswith("t"):
                    continue
                for col, txt in zip((1, 2, 4), dyn_a(m)):
                    self.afficher(self.ta, iid, col, txt)
        self.etat()

    def etat(self):
        if self.lbl_etat is None:
            return
        txt, bg, fg = etat_agent(self.app)
        self.lbl_etat.configure(text=txt, bg=bg, fg=fg)

    def maj_gim(self):
        """Pendant une GIM, le pied de page (légende, Octopus, logo) est remplacé par une bannière de poste de nouvelles, de même hauteur : le logo précède le message et défile avec lui."""
        actif = self.app.gim["actif"]
        visible = bool(self.defile.winfo_manager())
        pied = [(self.foot, {}), (self.lbl_msg, {}), (self.leg, dict(padx=6, pady=4)), (self.octo_flux, dict(padx=8))]
        if actif and not visible:
            pied_h = self.pied_h or self.win.winfo_height() - self.body.winfo_y() - self.body.winfo_height() - 4
            for w, _ in pied:
                if w is not None:
                    w.pack_forget()
            police = (self.fam, max(14, self.hs_haut + 8), "bold")
            haut = tkfont.Font(family=police[0], size=police[1], weight="bold").metrics("linespace") + 14
            if pied_h > haut:
                pt = police[1]
                while pt < 60 and tkfont.Font(family=police[0], size=pt + 1, weight="bold").metrics("linespace") * 1.5 < pied_h:
                    pt += 1
                haut, police = pied_h, (police[0], pt, "bold")
            self.defile.configure(height=haut)
            self.defile.itemconfigure(self.defile_txt, font=police)
            self.defile.pack(side="bottom", fill="x", before=self.body)
            self.defile_em = police[1] * self.win.winfo_fpixels("1i") / 72
            self.logo_defile(haut)
            self.defile.update_idletasks()
            self.defile_etat = None
        elif not actif and visible:
            self.defile.pack_forget()
            for w, kw in pied:
                if w is not None:
                    w.pack(side="bottom", fill="x", before=self.body, **kw)
        if actif and not self.anim:
            self.defiler()
        self.refit = True
        self.ajuster_plus()

    def logo_defile(self, haut):
        """Logo à lettrage blanc, sans fond, placé juste avant le message : il défile avec lui."""
        c = self.defile
        c.delete("logo")
        self.defile_logo, self.defile_box, self.defile_lx = None, 0, 0
        if self.logo0 is None:
            return
        if self.logo_banniere is None:
            try:
                png = self.logo_sombre_png or blanchir_logo(self.logo_png)
                self.logo_banniere = tk.PhotoImage(master=self.win, data=base64.b64encode(png).decode("ascii"))
            except Exception:
                self.logo_banniere = self.logo0
        self.defile_logo = self.logo_banniere.subsample(max(1, -(-self.logo_banniere.height() // (haut - 8))))
        c.create_image(0, haut // 2, image=self.defile_logo, anchor="w", tags="logo")
        self.defile_box = self.defile_logo.width() + int(self.defile_em * 0.8)

    def defiler(self):
        g, c, t = self.app.gim, self.defile, self.defile_txt
        if not g["actif"] or not c.winfo_manager():
            self.anim = None
            return
        W = c.winfo_width()
        y = int(c.cget("height")) // 2
        if phase_ouverture(g):
            if self.defile_etat != "ouverture":
                self.defile_etat = "ouverture"
                c.itemconfigure(t, text="OUVERTURE DE GIM", anchor="center")
                c.itemconfigure("logo", state="hidden")
                c.coords(t, W // 2, y)
            c.configure(bg="#b91c1c" if int(time.time() * 2.5) % 2 else "#1d4ed8")
        else:
            if self.defile_etat != "defile":
                self.defile_etat = "defile"
                c.itemconfigure(t, anchor="w")
                c.itemconfigure("logo", state="normal")
                self.defile_x = W
                self.defile_t = None
            texte = texte_gim(g) + "     •     "
            if c.itemcget(t, "text") != texte:
                c.itemconfigure(t, text=texte)
            c.configure(bg="#b91c1c" if int(time.time()) % 2 else "#7f1d1d")
            maintenant = time.time()
            dx = vitesse_valide(g.get("vitesse")) * self.defile_em * min(0.2, maintenant - (self.defile_t or maintenant))
            self.defile_t = maintenant
            box = c.bbox(t)
            x = W if box and box[2] - dx < 0 else self.defile_x - dx
            self.defile_x = x
            c.coords(t, x + self.defile_box, y)
            c.move("logo", x - self.defile_lx, 0)
            self.defile_lx = x
        self.anim = self.win.after(40, self.defiler)

def ouvrir_journal():
    """Journal des erreurs et des blocages (Moniteur.log) : si l'interface ne répond plus pendant 20 s, la pile de chaque fil y est écrite."""
    try:
        if os.path.isfile(JOURNAL) and os.path.getsize(JOURNAL) > 200000:
            os.remove(JOURNAL)
        f = open(JOURNAL, "a", encoding="utf-8", buffering=1)
        f.write("\n== %s v%s démarré ==\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), VERSION))
        faulthandler.enable(file=f)
        return f
    except (OSError, RuntimeError, ValueError):
        return None


def charger_gim():
    try:
        with open(GIM_FICHIER, encoding="utf-8") as f:
            g = json.load(f)
        if g.get("actif") and float(g["depuis"]) > 0:
            return {"actif": True, "depuis": float(g["depuis"]), "texte": str(g.get("texte") or ""), "description": str(g.get("description") or ""), "vitesse": vitesse_valide(g.get("vitesse"))}
    except Exception:
        pass
    return {"actif": False, "depuis": 0.0, "texte": "", "description": "", "vitesse": VITESSE_DEFAUT}


def sauver_gim(g):
    try:
        with open(GIM_FICHIER, "w", encoding="utf-8") as f:
            json.dump(g, f)
    except OSError:
        pass


def donnees_page(app):
    """Tout ce que la page web affiche, calculé avec les mêmes fonctions que les fenêtres."""
    fast = app.fast or {}
    q = []
    for iid, tag, v, m in rangees_q(vals(fast.get("queues"))):
        v[4] = dyn_q(m)
        q.append({"tag": tag, "cells": v})
    a = []
    for iid, tag, v, m in rangees_a(vals(fast.get("agents"))):
        if m:
            v[1], v[2], v[4] = dyn_a(m)
        a.append({"tag": tag, "cells": v})
    b = app.boot
    contacts = ["%s : %s" % (c[2] if len(c) > 2 else c[0], c[1]) for c in b.get("contacts") or []]
    etat = dict(zip(("texte", "bg", "fg"), etat_agent(app))) if b.get("user") else None
    return {"version": VERSION, "titre": b.get("titre") or "Moniteur", "pied": b.get("pied") or "", "contacts": contacts, "etat": etat,
            "sync": app.sync, "message": app.message, "octo": re.split(r"\s{2,}", app.octo.strip()),
            "cols_q": COLS_Q, "cols_a": COLS_A, "files": q, "agents": a, "legende": LEGENDE,
            "pal": PAL, "tags": {k: couleurs_tags(v) for k, v in PAL.items()}, "logo": bool(app.logos[0]),
            "gim": dict(app.gim, maintenant=time.time(), bandeau=texte_gim(app.gim) if app.gim["actif"] else "", ouverture=phase_ouverture(app.gim))}


def demarrer_serveur(app):
    """Serveur local en lecture seule (127.0.0.1) : sert la page web et ses données ; seul la GIM peut être activé depuis la page."""
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def envoyer(self, corps, ctype="application/json; charset=utf-8", code=200):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(corps)))
            self.send_header("Cache-Control", "no-store")
            o = self.headers.get("Origin", "")
            if o == "null" or re.match(r"http://(localhost|127\.0\.0\.1)(:\d+)?$", o):
                self.send_header("Access-Control-Allow-Origin", o)
                self.send_header("Access-Control-Allow-Headers", "X-Moniteur, Content-Type")
            self.end_headers()
            self.wfile.write(corps)

        def do_OPTIONS(self):
            self.envoyer(b"", "text/plain", 204 if self.local() else 403)

        def local(self):
            return self.headers.get("Host", "").split(":")[0] in ("localhost", "127.0.0.1")

        def do_GET(self):
            if not self.local():
                return self.envoyer(b"403", "text/plain", 403)
            chemin = self.path.split("?")[0]
            try:
                if chemin in ("/", "/index.html"):
                    return self.envoyer(lire(PAGE), "text/html; charset=utf-8")
                if chemin == "/api/etat":
                    return self.envoyer(json.dumps(donnees_page(app), ensure_ascii=False).encode("utf-8"))
                if chemin in ("/logo.png", "/logo-dark.png"):
                    clair, sombre = app.logos
                    png = clair if chemin == "/logo.png" else (sombre or (blanchir_logo(clair) if clair else None))
                    if png:
                        return self.envoyer(png, "image/png")
            except Exception as e:
                return self.envoyer(("Erreur : %s" % e).encode("utf-8"), "text/plain; charset=utf-8", 500)
            self.envoyer(b"404", "text/plain", 404)

        def do_POST(self):
            if not self.local() or self.path != "/api/gim" or self.headers.get("X-Moniteur") != "1":
                return self.envoyer(b"403", "text/plain", 403)
            try:
                d = json.loads(self.rfile.read(min(4096, int(self.headers.get("Content-Length") or 0))) or b"{}")
                propre = lambda k, n: re.sub(r"[\x00-\x1f]", " ", str(d.get(k) or "")).strip()[:n]
                if d.get("action") == "demarrer" or (d.get("action") == "modifier" and app.gim["actif"]):
                    app.regler_gim(True, propre("texte", 80), propre("description", 300), d.get("vitesse"))
                elif d.get("action") == "terminer":
                    app.regler_gim(False)
                else:
                    return self.envoyer(b"400", "text/plain", 400)
            except Exception as e:
                return self.envoyer(("Erreur : %s" % e).encode("utf-8"), "text/plain; charset=utf-8", 400)
            self.envoyer(json.dumps(dict(app.gim, maintenant=time.time())).encode("utf-8"))

    for port in range(PORT_PAGE, PORT_PAGE + 11):
        try:
            srv = ThreadingHTTPServer(("127.0.0.1", port), H)
        except OSError:
            continue
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        return srv
    return None


class App:
    def __init__(self):
        try:
            ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except Exception:
            pass
        self.p = load_prefs()
        self.root = tk.Tk()
        self.root.report_callback_exception = self.erreur_tk
        self.q = queue.Queue()
        self.boot = {"user": None, "bottin": []}
        self.agent = None
        self.fast = None
        self.sig = {"q": "", "a": ""}
        self.octo = "Octopus —"
        self.sync = ""
        self.message = ""
        self.stop = False
        self.gim = charger_gim()
        self.journal = ouvrir_journal()
        self.serveur = None
        self.views = []
        self.style = ttk.Style(self.root)
        try:
            self.style.theme_use("clam")
        except Exception:
            pass
        self.root.withdraw()
        if not self.p["url"]:
            messagebox.showerror(APPNAME, "Aucune adresse de serveur : ajoute la clé « url » dans %s (python Chiffre.py ajouter url)." % Chiffre.SECRET)
            self.root.destroy()
            raise SystemExit
        self.url = self.p["url"].rstrip("/") + "/"
        try:
            self.load_boot()
        except Exception as e:
            messagebox.showerror(APPNAME, "Connexion impossible à %s\n%s" % (self.url, e))
            self.root.destroy()
            raise SystemExit
        self.logos = logos(self.boot)
        self.creer_vues()
        self.serveur = demarrer_serveur(self)
        self.root.deiconify()
        threading.Thread(target=self.worker, daemon=True).start()
        self.root.after(200, self.pump)
        self.root.after(1000, self.tick)
        UPDATER.start(self)
        self.root.after(400, self.placer)
        for ms in (1500, 3500):
            self.root.after(ms, self.placer)

    # ---- fenêtres ----
    def creer_vues(self):
        ec = ecrans()
        if len(ec) >= 2:
            modes = ["agents", "files"] if self.p["inverser"] else ["files", "agents"]
        else:
            modes = ["tout"]
        self.views = []
        for i, m in enumerate(modes):
            win = self.root if i == 0 else tk.Toplevel(self.root)
            self.views.append(Vue(self, win, m, i))
        for v in self.views:
            v.apply_theme()
            v.maj_gim()

    def placer(self):
        ec = ecrans()
        for i, v in enumerate(self.views):
            try:
                v.manque_ecran = len(self.views) >= 2 and i >= len(ec)
                if len(self.views) >= 2 and i < len(ec):
                    v.rect = ec[i]
                    v.plein_ecran(True)
                else:
                    v.rect = None
                    v.plein_ecran(False)
                    sw, sh = v.win.winfo_screenwidth(), v.win.winfo_screenheight()
                    w, h = min(1500, sw - 40), min(850, sh - 80)
                    v.win.geometry("%dx%d+%d+%d" % (w, h, (sw - w) // 2, (sh - h) // 2))
            except Exception:
                pass
        for v in self.views:
            v.refit = True
            v.ajuster_plus()

    def minimiser(self):
        self.reduit = True
        for v in self.views:
            try:
                v.win.attributes("-topmost", False)
                v.win.overrideredirect(False)
                v.win.update_idletasks()
                v.win.iconify()
            except Exception:
                pass
        self.root.after(500, self.surveiller_restauration)

    def surveiller_restauration(self):
        if all(v.win.state() == "iconic" for v in self.views):
            self.root.after(300, self.surveiller_restauration)
            return
        for v in self.views:
            v.win.deiconify()
        self.reduit = False
        self.root.after(100, self.placer)

    def quit(self):
        self.stop = True
        faulthandler.cancel_dump_traceback_later()
        try:
            self.root.destroy()
        except Exception:
            pass

    def parent(self):
        try:
            f = self.root.focus_get()
            return f.winfo_toplevel() if f else self.views[0].win
        except Exception:
            return self.views[0].win

    def center_on(self, win):
        win.update_idletasks()
        r = self.parent()
        x = r.winfo_rootx() + (r.winfo_width() - win.winfo_reqwidth()) // 2
        y = r.winfo_rooty() + (r.winfo_height() - win.winfo_reqheight()) // 2
        win.geometry("+%d+%d" % (max(0, x), max(0, y)))

    def load_boot(self):
        html = http(self.url + "index.php")
        m = re.search(r"window\.MONITEUR\s*=\s*(\{.*?\});\s*</script>", html, re.S)
        if m:
            self.boot = json.loads(m.group(1))
        else:
            self.boot = {"user": None, "bottin": []}
            try:
                st = json.loads(http(self.item("status")))
                a = st.get("agent")
                if isinstance(a, dict) and a.get("extension"):
                    self.boot["user"] = {"nom": ("%s %s" % (a.get("prenom", ""), a.get("nom", ""))).strip(), "extension": str(a.get("extension")), "gda": 0}
                    for v, t in re.findall(r'<option value="(\d+)">(.*?)</option>', html, re.S):
                        self.boot["bottin"].append([re.sub(r"\s*\([^)]*\)\s*$", "", unescape(t)).strip(), v])
            except Exception:
                pass
        self.boot.update({k: v for k, v in (self.p.get("local") or {}).items() if k in Chiffre.CLES})

    def item(self, name, extra=""):
        return self.url + "queues.php?action=getcontentjson&item=%s%s" % (name, extra)

    @property
    def pal(self):
        top = self.parent()
        for v in self.views:
            if v.win is top:
                return v.pal
        return self.views[0].pal

    def ouvrir_page(self):
        if self.serveur:
            webbrowser.open("http://localhost:%d/" % self.serveur.server_port)
        else:
            self.msg("Serveur de la page web indisponible (ports %d à %d occupés ou page introuvable)." % (PORT_PAGE, PORT_PAGE + 10))

    def regler_gim(self, actif, texte="", description="", vitesse=VITESSE_DEFAUT):
        """Active ou termine la GIM (appelé par la page web) ; la bannière des fenêtres suit."""
        self.gim = {"actif": bool(actif), "depuis": self.gim["depuis"] if self.gim["actif"] and actif else time.time(), "texte": texte if actif else "", "description": description if actif else "", "vitesse": vitesse_valide(vitesse)}
        sauver_gim(self.gim)
        self.root.after(0, lambda: [v.maj_gim() for v in self.views])

    def msg(self, t):
        self.message = t
        for v in self.views:
            v.lbl_msg.configure(text=t)

    # ---- réseau ----
    def worker(self):
        nxt = {"fast": 0, "status": 0, "divers": 0}
        while not self.stop:
            now = time.time()
            for n in ("fast", "status", "divers"):
                if now < nxt[n] or (n == "status" and not self.boot.get("user")):
                    continue
                try:
                    self.q.put((n, json.loads(http(self.item(n)))))
                except Exception as e:
                    self.q.put(("err", str(e)))
                    nxt[n] = time.time() + 4
                    continue
                nxt[n] = time.time() + (10 if n == "divers" else 2)
            time.sleep(0.25)

    def pump(self):
        try:
            while True:
                n, d = self.q.get_nowait()
                if n == "err":
                    self.msg("Connexion impossible : " + d)
                elif n == "fast":
                    self.on_fast(d)
                elif n == "status":
                    if int(d.get("reboot", 8)) != 8:
                        self.msg("Version du serveur modifiée — relance le moniteur.")
                    a = d.get("agent")
                    self.agent = a if isinstance(a, dict) else None
                    for v in self.views:
                        v.etat()
                elif n == "divers":
                    m = {x["id"]: x["value"] for x in vals(d)}
                    if m:
                        g = m.get
                        self.octo = "Octopus (nouveau / aujourd'hui / hier) —  Incident : %s / %s / %s    SR : %s / %s / %s    Tâche : %s / %s / %s" % (
                            g("octopusinnouveau"), g("octopusintoday"), g("octopusinyesterday"), g("octopussrnouveau"), g("octopussrtoday"),
                            g("octopussryesterday"), g("octopustachenouveau"), g("octopustachetoday"), g("octopustacheyesterday"))
                        for v in self.views:
                            if v.lbl_octo is not None:
                                v.maj_octo(self.octo)
        except queue.Empty:
            pass
        if not self.stop:
            self.root.after(200, self.pump)

    def on_fast(self, d):
        self.fast = d
        self.sync = time.strftime("%H:%M:%S")
        qs, ags = vals(d.get("queues")), vals(d.get("agents"))
        sq, sa = json.dumps(qs, sort_keys=True), json.dumps(ags, sort_keys=True)
        if sq != self.sig["q"]:
            self.sig["q"] = sq
            for v in self.views:
                v.render_q(qs)
        if sa != self.sig["a"]:
            self.sig["a"] = sa
            for v in self.views:
                v.render_a(ags)
        ap = d.get("appelencours")
        visible = isinstance(ap, dict) and bool(ap.get("callerid"))
        for v in self.views:
            if v.bt is not None:
                if visible:
                    v.bt.configure(text="Transfert direct… (%s)" % ap["callerid"])
                    v.bar.montrer(v.bt, True)
                else:
                    v.bar.montrer(v.bt, False)
            v.lbl_sync.configure(text="Dernière synchro : " + self.sync)
        self.msg("")
        self.tick(once=True)

    def erreur_tk(self, exc, val, tb):
        if self.journal:
            self.journal.write("%s erreur :\n%s" % (time.strftime("%H:%M:%S"), "".join(traceback.format_exception(exc, val, tb))))

    def tick(self, once=False):
        if self.journal and not self.stop:
            faulthandler.dump_traceback_later(20, repeat=True, file=self.journal)
        for v in self.views:
            v.tick()
        if any(v.manque_ecran for v in self.views) and not getattr(self, "reduit", False):
            ec = ecrans()
            if any(v.manque_ecran and i < len(ec) for i, v in enumerate(self.views)):
                self.placer()
        if not once and not self.stop:
            self.root.after(1000, self.tick)

    # ---- actions ----
    def call(self, dest, typ, src="", digits=""):
        q = {"action": "callanddigits" if digits else "call", "destination": dest, "type": typ, "_": int(time.time() * 1000)}
        if src:
            q["source"] = src
        if digits:
            q["digits"] = digits
            self.msg("Veuillez décrocher, l'extension sera composée une fois l'appel initialisé.")

        def run():
            try:
                r = http(self.url + "controlleurs/controlleur_asterisk.php?" + urlencode(q))
                self.root.after(0, lambda: self.msg(re.sub(r"<[^>]+>", "", r).strip()))
            except Exception:
                self.root.after(0, lambda: self.msg("Échec de la communication avec le serveur"))
        threading.Thread(target=run, daemon=True).start()

    def do_popup(self, p):
        if not p:
            return
        txt = {1: "Voulez-vous vraiment appeler %s?" % p["nom"], 2: "Voulez-vous vraiment appeler la file %s?" % p["nom"],
               3: "Voulez-vous vraiment prendre l'appel de la file %s?" % p["nom"]}.get(p["t"])
        if txt and messagebox.askyesno("Confirmation", txt, parent=self.parent()):
            self.call(p["dest"], p["type"], p["src"])

    def click(self, vue, tree, e, kind):
        vue.save_cols(tree)
        iid, col = tree.identify_row(e.y), tree.identify_column(e.x)
        m = vue.meta.get(iid)
        if not m:
            return
        if kind == "q":
            self.do_popup(m["np"] if col == "#1" else m["ep"] if col == "#2" else None)
        elif col == "#1":
            self.do_popup(m.get("popup"))

    def dialog(self, titre):
        d = tk.Toplevel(self.parent())
        d.title(titre)
        d.transient(self.parent())
        d.attributes("-topmost", True)
        d.configure(bg=self.pal["fond"])
        return d

    def finir(self, d):
        self.center_on(d)
        d.grab_set()
        d.focus_set()
        self.root.wait_window(d)

    def saisie(self, titre, val, ok):
        d = self.dialog(titre)
        tk.Label(d, text=titre, bg=self.pal["fond"], fg=self.pal["texte"]).pack(padx=12, pady=(12, 4), anchor="w")
        v = tk.StringVar(value=val)
        e = tk.Entry(d, textvariable=v, width=24)
        e.pack(padx=12, fill="x")
        e.focus_set()
        v.trace_add("write", lambda *_: v.set(re.sub(r"\D", "", v.get())[:11]) if v.get() != re.sub(r"\D", "", v.get())[:11] else None)

        def go(*_):
            if v.get():
                d.destroy()
                ok(v.get())
        e.bind("<Return>", go)
        d.bind("<Escape>", lambda _: d.destroy())
        f = tk.Frame(d, bg=self.pal["fond"])
        f.pack(pady=10)
        tk.Button(f, text="Composer", command=go).pack(side="left", padx=4)
        tk.Button(f, text="Annuler", command=d.destroy).pack(side="left", padx=4)
        self.finir(d)

    def coller(self):
        try:
            t = self.root.clipboard_get()
        except Exception:
            t = ""
        d = re.sub(r"\D", "", t)[:11]
        self.saisie("Coller un numéro", valider_dest(d), lambda n: self.call(valider_dest(n), "composer"))

    def pick(self, titre, bouton, ok):
        items = [(str(b[0]), str(b[1])) for b in self.boot.get("bottin", [])]
        d = self.dialog(titre)
        v = tk.StringVar()
        e = tk.Entry(d, textvariable=v, width=60)
        e.pack(padx=10, pady=(10, 4), fill="x")
        lb = tk.Listbox(d, width=60, height=14, exportselection=False)
        lb.pack(padx=10, fill="both", expand=True)
        vis = []

        def fill(*_):
            f = v.get().lower().strip()
            vis[:] = [i for i in items if not f or f in (i[0] + " " + i[1]).lower()][:200]
            lb.delete(0, "end")
            for i in vis:
                lb.insert("end", "%s (%s)" % (i[0], fmt_tel(i[1])))
            if vis:
                lb.selection_set(0)
        v.trace_add("write", fill)
        fill()

        def go(*_):
            s = lb.curselection()
            if s:
                n = vis[s[0]][1]
                d.destroy()
                ok(n)

        def move(dl):
            s = lb.curselection()
            i = max(0, min(len(vis) - 1, (s[0] if s else 0) + dl))
            lb.selection_clear(0, "end")
            lb.selection_set(i)
            lb.see(i)
            return "break"
        e.bind("<Down>", lambda _: move(1))
        e.bind("<Up>", lambda _: move(-1))
        e.bind("<Return>", go)
        lb.bind("<Double-Button-1>", go)
        d.bind("<Escape>", lambda _: d.destroy())
        f = tk.Frame(d)
        f.pack(pady=8)
        tk.Button(f, text=bouton, command=go).pack(side="left", padx=4)
        tk.Button(f, text="Annuler", command=d.destroy).pack(side="left", padx=4)
        e.focus_set()
        self.finir(d)

    def show_bottin(self):
        self.pick("Bottin — choisir la destination", "Composer", lambda n: self.call(valider_dest(n), "composer"))

    def show_transfert(self):
        ap = (self.fast or {}).get("appelencours")
        if isinstance(ap, dict) and ap.get("callerid"):
            self.pick("Transférer l'appel — choisir la destination", "Transférer", lambda n: self.call(n, "redirige", ap.get("channel", "")))

    def show_octopus(self):
        d = self.dialog("Bottin Octopus")
        tk.Label(d, text="Recherche (nom, prénom ou # d'employé). 3 caractères minimum. Double-clic : téléphone ou extension.").pack(padx=10, pady=(10, 2), anchor="w")
        v = tk.StringVar()
        e = tk.Entry(d, textvariable=v)
        e.pack(padx=10, fill="x")
        cols = ["Nom", "Téléphone", "Extension", "Mobile", "Site", "Maison", "Département"]
        t = ttk.Treeview(d, columns=list(range(7)), show="headings", height=14)
        for i, c in enumerate(cols):
            t.heading(i, text=c)
            t.column(i, width=190 if i == 0 else 110)
        t.pack(padx=10, pady=8, fill="both", expand=True)
        rows = {}
        job = [None]

        def search():
            txt = v.get()

            def run():
                try:
                    r = vals(json.loads(http(self.item("searchoctopus", "&searchoctopusfilter=" + quote(txt)))))
                except Exception:
                    r = None
                self.root.after(0, lambda: show(r))
            threading.Thread(target=run, daemon=True).start()

        def show(r):
            if not d.winfo_exists():
                return
            t.delete(*t.get_children())
            rows.clear()
            if r is None:
                self.msg("Erreur de recherche Octopus")
                return
            for i, u in enumerate(r):
                rows[str(i)] = u
                t.insert("", "end", iid=str(i), values=["%s %s" % (u.get("FirstName"), u.get("LastName")), u.get("Phone"), u.get("PhoneExtension"), u.get("MobilePhone"),
                                                         u.get("Site"), u.get("HomePhone"), u.get("Departement")])

        def changed(*_):
            if job[0]:
                d.after_cancel(job[0])
            if len(re.sub(r"[*\s]", "", v.get())) >= 3:
                job[0] = d.after(350, search)
            else:
                t.delete(*t.get_children())
        v.trace_add("write", changed)

        def dbl(ev):
            iid, col = t.identify_row(ev.y), t.identify_column(ev.x)
            u = rows.get(iid)
            if not u:
                return
            num = lambda s: valider_dest(re.sub(r"\D", "", s or ""))
            if col == "#2":
                self.call(num(u.get("Phone")), "composer")
            elif col == "#3":
                self.call(num(u.get("Phone")), "callanddigit", "", u.get("PhoneExtension") or "")
            elif col == "#4" and u.get("MobilePhone"):
                self.call(num(u.get("MobilePhone")), "composer")
        t.bind("<Double-Button-1>", dbl)
        d.bind("<Escape>", lambda _: d.destroy())
        tk.Button(d, text="Fermer", command=d.destroy).pack(pady=(0, 10))
        e.focus_set()
        self.finir(d)

    # ---- statut (IDS) ----
    def menu_statut(self, bouton):
        m = tk.Menu(self.root, tearoff=0)
        for i, n in RAISONS:
            m.add_command(label=n, command=lambda i=i: self.raison_popup(i))
        m.tk_popup(bouton.winfo_rootx(), bouton.winfo_rooty() + bouton.winfo_height())

    def ids_url(self):
        return (self.boot.get("ids") or "").rstrip("/")

    def ids(self, path, post=None):
        try:
            if not self.ids_url():
                raise OSError("IDS")
            http(self.ids_url() + path, post)
            return True
        except Exception:
            self.root.after(0, lambda: self.msg("Impossible de joindre le serveur IDS (%s)." % (self.ids_url() or "non configuré")))
            return False

    def change_statut(self, i, raison):
        a = self.agent or {}
        if (int(a.get("en_pause") or 0) and str(a.get("en_pause_type")) == str(i) and (a.get("en_pause_raison_2") or "") == raison) or (not int(a.get("en_pause") or 0) and i == -1):
            self.msg("Statut déjà activé")
            return

        def run():
            if not self.ids("/voip/changeagentstatus.php", "status=absence&absence%5Bid%5D=" + str(i) + "&async=false"):
                return
            try:
                http(self.url + "controlleurs/controlleur_input.php", urlencode({"action": "setPauseTdb", "pause": 1, "type": i, "raison": raison}))
                self.root.after(0, lambda: self.msg("Statut changé"))
            except Exception:
                self.root.after(0, lambda: self.msg("Échec de l'enregistrement du statut"))
        threading.Thread(target=run, daemon=True).start()

    def raison_popup(self, i):
        ext = (self.boot.get("user") or {}).get("extension", "")
        if i == -2:
            threading.Thread(target=lambda: self.ids("/voip/changeagentstatus.php?status=opensession&interface=" + str(ext)) and self.root.after(0, lambda: self.msg("Connection effectuée")), daemon=True).start()
            return
        if i == -3:
            threading.Thread(target=lambda: self.ids("/voip/changeagentstatus.php?status=endsession") and self.root.after(0, lambda: self.msg("Déconnection effectuée")), daemon=True).start()
            return
        if i in (5, 6, 7):
            d = self.dialog("Confirmation")
            tk.Label(d, text="Décrire brièvement le mandat actuel" if i == 7 else "Inscrire le numéro de requête Octopus si possible.", bg=self.pal["fond"], fg=self.pal["texte"]).pack(padx=12, pady=(12, 4))
            v = tk.StringVar()
            e = tk.Entry(d, textvariable=v, width=34)
            e.pack(padx=12)
            if i != 7:
                v.trace_add("write", lambda *_: v.set(re.sub(r"[^0-9-]", "", v.get())) if re.search(r"[^0-9-]", v.get()) else None)
            res = []

            def go(*_):
                res.append(v.get()[:25])
                d.destroy()
            e.bind("<Return>", go)
            d.bind("<Escape>", lambda _: d.destroy())
            f = tk.Frame(d, bg=self.pal["fond"])
            f.pack(pady=10)
            tk.Button(f, text="Ok", command=go).pack(side="left", padx=4)
            tk.Button(f, text="Passer", command=lambda: (res.append(""), d.destroy())).pack(side="left", padx=4)
            e.focus_set()
            self.finir(d)
            if res:
                self.change_statut(i, res[0])
            return
        self.change_statut(i, "")

    def aide(self):
        d = self.dialog("Aide — %s v%s" % (APPNAME, VERSION))
        txt = tk.Text(d, width=82, height=21, wrap="word", bg=self.pal["carte"], fg=self.pal["texte"], relief="flat")
        txt.pack(padx=10, pady=10)
        txt.insert("1.0", "Files : vert = agent disponible, gris = aucun agent, rouge = appel(s) en attente. Clique sur le nom d'une file pour prendre son appel, ou sur son extension pour l'appeler.\n\n"
                   "Agents : la couleur indique l'état (rouge = appel de file, ambre = finalise, bleu = appel direct, cyan = sonne, gris = non disponible). Clique sur un nom pour l'appeler. Le « /n » du dernier appel est le temps de finalisation restant.\n\n"
                   "Fenêtres : avec deux écrans, Files s'ouvre sur le premier et Agents sur le second, en plein écran. Fermer une fenêtre ferme le programme. « Relancer » replace les fenêtres ; « Minimiser » les réduit dans la barre des tâches (les rouvrir les remet en plein écran).\n\n"
                   "Boutons : Bottin (liste filtrable), Bottin Octopus (3 caractères minimum, double-clic sur un numéro), Combiné (saisie), Coller (presse-papiers), Transfert direct (visible pendant un appel). Statut : passe par le serveur IDS (%s) avec ton compte Windows.\n\n"
                   "Colonnes : tire la bordure d'un en-tête pour changer sa largeur ; elle est mémorisée par fenêtre (« Colonnes ↺ » la réinitialise).\n\n"
                   "Ajusté / Manuel : la taille du texte s'adapte à l'écran, ou A− / A+ en manuel. Thème : Auto, Clair, Sombre. Gras : texte des rangées en gras ou normal. Police : choix de la police (courantes, ou toute la liste). ☰ : apparaît quand l'en-tête manque de place et regroupe ses boutons. Pivoter : change l'orientation de l'écran Windows (paysage ou portrait) ; sans confirmation en 15 s, l'ancienne orientation revient. F5 : Ajusté / Manuel. F6 : A−. F7 : A+. F11 : plein écran. F12 : quitter. Rafraîchissement : 2 s (files, agents), 10 s (Octopus).\n\n"
                   "Page web : le fichier Moniteur-Page.html s'ouvre aussi directement (double-clic) tant que ce programme tourne ; le bouton « Page web » ouvre la même vue en une seule fenêtre (portrait 1080×1920 de préférence), en lecture seule. C'est là qu'on démarre ou termine la GIM : une bannière rouge « GIM EN COURS » qui défile, comme dans un poste de nouvelles, remplace alors le pied de page de la page et de ces fenêtres (état gardé dans Moniteur.gim.json). « Modifier la GIM » change le titre, la description et la vitesse de défilement (réglable aussi au démarrage, la même dans la page et dans les fenêtres) sans relancer l'ouverture. Au démarrage, le pied de page clignote rouge et bleu « OUVERTURE DE GIM » pendant 5 secondes, puis la bannière défile, le logo en avant du message ; la description saisie suit le titre.\n"
                   "Mise à jour : Moniteur vérifie seul GitHub (release Monitor) au démarrage puis toutes les 6 heures ; le texte du pied de page devient rouge quand une version plus récente existe (clique dessus, ou « Vérifier les mises à jour » ici). L'installation remplace les fichiers du dossier, garde l'ancien programme dans Archives et redémarre Moniteur.\n\n"
                   "Adresse du serveur : %s  (fichier %s)" % (self.ids_url() or "non configuré", self.p["url"], os.path.join(HERE, Chiffre.SECRET)))
        txt.configure(state="disabled")
        bas = tk.Frame(d)
        bas.pack(pady=(0, 10))
        tk.Button(bas, text="Vérifier les mises à jour", command=UPDATER.check_now).pack(side="left", padx=(0, 6))
        tk.Button(bas, text="Fermer", command=d.destroy).pack(side="left")
        d.bind("<Escape>", lambda _: d.destroy())
        self.finir(d)


if __name__ == "__main__":
    App().root.mainloop()
