import atexit, ctypes, json, os, re, subprocess, sys, threading, tkinter as tk, webbrowser
from ctypes import wintypes
from html import unescape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from tkinter import messagebox
from urllib.parse import urlparse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
try:
    import Chiffre
except ImportError:
    messagebox.showerror("Moniteur", "Chiffre.py est introuvable : relance Update.py.")
    raise SystemExit

APPNAME = "Moniteur — serveur web local"
VERSION = "1.2.65"
HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "web")
PORT0 = 8080
PROXY = ("/queues.php", "/controlleurs/controlleur_asterisk.php", "/controlleurs/controlleur_input.php")
TYPES = {".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".jpg": "image/jpeg", ".png": "image/png", ".gif": "image/gif", ".ico": "image/x-icon"}


def load_prefs():
    return Chiffre.charger_prefs(ROOT, "Moniteur-Web.json", {"url": ""})


def save_prefs(p):
    Chiffre.sauver_prefs(ROOT, "Moniteur-Web.json", p)


def fetch(url, data=None, timeout=10):
    cmd = ["curl.exe", "-s", "-L", "--negotiate", "-u", ":", "--max-time", str(timeout)]
    if data is not None:
        cmd += ["--data-binary", "@-", "-H", "Content-Type: application/x-www-form-urlencoded"]
    cmd.append(url)
    r = subprocess.run(cmd, input=data, capture_output=True, creationflags=0x08000000, timeout=timeout + 3)
    if r.returncode:
        raise OSError("curl %d" % r.returncode)
    return r.stdout


class Serveur:
    def __init__(self, base, local=None):
        self.base = base.rstrip("/")
        self.port = None
        self.local = local or {}
        self.ids_cible = ""

    def boot(self):
        b = {"user": None, "docs": "", "bottin": [], "ids": "/ids"}
        try:
            st = json.loads(fetch(self.base + "/queues.php?action=getcontentjson&item=status").decode("utf-8", "replace"))
            a = st.get("agent")
            if isinstance(a, dict) and a.get("extension"):
                b["user"] = {"nom": ("%s %s" % (a.get("prenom", ""), a.get("nom", ""))).strip(), "extension": str(a.get("extension")), "gda": int(a.get("acces_gda") or 0)}
        except Exception:
            pass
        cfg = {}
        try:
            html = fetch(self.base + "/index.php").decode("utf-8", "replace")
            m = re.search(r"window\.MONITEUR\s*=\s*(\{.*?\});\s*</script>", html, re.S)
            cfg = json.loads(m.group(1)) if m else {}
            if b["user"]:
                for v, t in re.findall(r'<option value="(\d+)">(.*?)</option>', html, re.S):
                    b["bottin"].append([re.sub(r"\s*\([^)]*\)\s*$", "", unescape(t)).strip(), v])
        except Exception:
            pass
        cfg.update(self.local)
        self.ids_cible = (cfg.get("ids") or "").rstrip("/")
        b.update({k: cfg[k] for k in ("titre", "liens", "contacts", "pied", "logo", "logo_sombre") if k in cfg})
        return b

    def page(self):
        boot = json.dumps(self.boot(), ensure_ascii=False).replace("<", "\\u003c")
        return ('<!DOCTYPE html><html lang="fr"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
                '<title>Moniteur</title><link rel="stylesheet" href="css/moniteur.css"></head><body>'
                '<script>window.MONITEUR = %s;</script><script src="js/moniteur.js"></script></body></html>' % boot).encode("utf-8")

    def handler(self):
        srv = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def send(self, body, ctype="text/html; charset=utf-8", code=200):
                self.send_response(code)
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(body)

            def route(self, post):
                if self.headers.get("Host", "").split(":")[0] not in ("localhost", "127.0.0.1"):
                    return self.send(b"403", "text/plain", 403)
                path = urlparse(self.path).path
                data = self.rfile.read(int(self.headers.get("Content-Length") or 0)) if post else None
                try:
                    if path in ("/", "/index.php"):
                        return self.send(srv.page())
                    if path in PROXY:
                        return self.send(fetch(srv.base + self.path, data), "text/plain; charset=utf-8")
                    if path.startswith("/ids/voip/"):
                        if not srv.ids_cible:
                            raise OSError("serveur IDS non configuré")
                        return self.send(fetch(srv.ids_cible + self.path[4:], data), "text/plain; charset=utf-8")
                except Exception as e:
                    return self.send(("Erreur : %s" % e).encode("utf-8"), "text/plain; charset=utf-8", 502)
                f = os.path.abspath(os.path.join(WEB, path.lstrip("/").replace("/", os.sep)))
                if f.startswith(WEB + os.sep) and os.path.isfile(f):
                    with open(f, "rb") as fh:
                        return self.send(fh.read(), TYPES.get(os.path.splitext(f)[1].lower(), "application/octet-stream"))
                self.send(b"404", "text/plain", 404)

            def do_GET(self):
                self.route(False)

            def do_POST(self):
                self.route(True)
        return H

    def start(self):
        for port in range(PORT0, PORT0 + 11):
            try:
                self.httpd = ThreadingHTTPServer(("127.0.0.1", port), self.handler())
                self.port = port
                threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
                return port
            except OSError:
                continue
        raise OSError("Aucun port libre entre %d et %d" % (PORT0, PORT0 + 10))


def ecrans():
    res = []
    cb_t = ctypes.WINFUNCTYPE(ctypes.c_int, wintypes.HANDLE, wintypes.HDC, ctypes.POINTER(wintypes.RECT), wintypes.LPARAM)

    def cb(h, dc, r, lp):
        rc = r.contents
        res.append((rc.left, rc.top, rc.right - rc.left, rc.bottom - rc.top))
        return 1
    ctypes.windll.user32.EnumDisplayMonitors(0, 0, cb_t(cb), 0)
    return sorted(res)


def navigateur():
    pf = [os.environ.get("ProgramFiles", r"C:\Program Files"), os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")]
    for rel in (r"Microsoft\Edge\Application\msedge.exe", r"Google\Chrome\Application\chrome.exe"):
        for base in pf:
            c = os.path.join(base, rel)
            if os.path.isfile(c):
                return c
    return None


def fermer_fenetres():
    motif = os.path.join(HERE, "Navigateur").replace("'", "''") + "\\*"
    cmd = "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*%s*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" % motif
    try:
        subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", cmd], creationflags=0x08000000, timeout=20)
    except Exception:
        pass


def ouvrir_deux_ecrans(url, inverser, parent):
    ec = ecrans()
    exe = navigateur()
    if len(ec) < 2 or not exe:
        messagebox.showinfo(APPNAME, "Deux écrans et Edge ou Chrome sont nécessaires.\nÉcrans détectés : %d" % len(ec), parent=parent)
        return False
    vues = ["files", "agents"]
    if inverser:
        vues.reverse()
    for (x, y, w, h), vue in zip(ec[:2], vues):
        profil = os.path.join(HERE, "Navigateur", vue)
        subprocess.Popen([exe, "--app=%s?vue=%s" % (url, vue), "--window-position=%d,%d" % (x, y), "--window-size=%d,%d" % (w, h), "--start-fullscreen",
                          "--user-data-dir=" + profil, "--no-first-run", "--no-default-browser-check"])
    return True


def centrer(win, parent=None):
    win.update_idletasks()
    if parent is not None:
        x = parent.winfo_rootx() + (parent.winfo_width() - win.winfo_reqwidth()) // 2
        y = parent.winfo_rooty() + (parent.winfo_height() - win.winfo_reqheight()) // 2
    else:
        x = (win.winfo_screenwidth() - win.winfo_reqwidth()) // 2
        y = (win.winfo_screenheight() - win.winfo_reqheight()) // 2
    win.geometry("+%d+%d" % (max(0, x), max(0, y)))


def main():
    root = tk.Tk()
    root.withdraw()
    if not os.path.isdir(WEB):
        messagebox.showerror(APPNAME, "Le dossier « web » est introuvable à côté du programme :\n" + WEB)
        return
    p = load_prefs()
    if not p.get("url"):
        messagebox.showerror(APPNAME, "Aucune adresse de serveur : ajoute la clé « url » dans %s (python Chiffre.py ajouter url)." % Chiffre.SECRET)
        return
    s = Serveur(p["url"], p.get("local"))
    try:
        port = s.start()
    except OSError as e:
        messagebox.showerror(APPNAME, str(e))
        return
    url = "http://localhost:%d/" % port
    root.title("%s — v%s" % (APPNAME, VERSION))
    root.resizable(False, False)
    tk.Label(root, text="Files et Agents sont ouverts sur tes deux écrans.\nAdresse locale :", padx=20).pack(pady=(16, 2))
    lien = tk.Label(root, text=url, fg="#0a4d8c", cursor="hand2", font=("Segoe UI", 12, "underline"))
    lien.pack()
    lien.bind("<Button-1>", lambda e: webbrowser.open(url))
    tk.Label(root, text="Source : %s\nFermer cette fenêtre arrête le serveur et ferme les pages Files et Agents." % p["url"], fg="#64748b", padx=20).pack(pady=8)
    f = tk.Frame(root)
    f.pack(pady=(0, 14))
    inv = tk.BooleanVar(value=bool(p.get("inverser")))

    def relancer(silencieux=False):
        p["inverser"] = inv.get()
        save_prefs(p)
        fermer_fenetres()
        if not ouvrir_deux_ecrans(url, inv.get(), root) and silencieux:
            webbrowser.open(url)

    def quitter():
        fermer_fenetres()
        root.destroy()
    tk.Button(f, text="Relancer Files | Agents", command=relancer, padx=12).pack(side="left", padx=4)
    tk.Button(f, text="Ouvrir", command=lambda: webbrowser.open(url), padx=12).pack(side="left", padx=4)
    tk.Button(f, text="Quitter", command=quitter, padx=12).pack(side="left", padx=4)
    tk.Checkbutton(root, text="Inverser les écrans (Agents à gauche)", variable=inv).pack(pady=(0, 12))
    centrer(root)
    root.deiconify()
    root.protocol("WM_DELETE_WINDOW", quitter)
    atexit.register(fermer_fenetres)
    root.after(300, lambda: relancer(True))
    root.mainloop()


if __name__ == "__main__":
    main()
