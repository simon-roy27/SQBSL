"""
Téléphonie Configuration Manager
DESC    = Provisioning des téléphones IP (Polycom / Yealink / FlyingVoice)
AUTHOR  = Simon Roy
ORG     = CISSSBSL · DRI
Python  = équivalent de TCM.ps1 (PowerShell)
Denière modification : 2026-12-07
"""
VERSION = "1.3.17"
import argparse
import base64
import codecs
import ctypes
import fnmatch
import functools
import hashlib
import io
import json
import ntpath
import os
import re
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import traceback
import time
import unicodedata
import urllib.request
import zipfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
import tkinter as tk
import tkinter.font as tkfont
from xml.sax.saxutils import escape as xml_escape

STAGE = ""
APPNAME = "Téléphonie Configuration Manager"
AUTHOR = "Simon Roy"
ORG = "CISSSBSL / DRI"
SCRIPT_DIR = Path(__file__).resolve().parent
SCRIPT_NAME = Path(__file__).name
DEFAULT_BASE = "\\\\10.220.32.4\\tftp\\"
MODELES_DIR = "\\\\10.220.32.4\\tftp\\modeles"

LIGHT = dict(FormBg='#eef1f5', HeaderBg='#f8f9fb', HeaderBorder='#cbd5e1', ToolbarBg='#eef1f5', ToolbarBorder='#cbd5e1',
             StatusBg='#eef1f5', Text='#1f2937', Muted='#64748b', StatusText='#64748b', Input='#fbfcfd', Grid='#f9fafc',
             Button='#fbfcfd', Border='#cbd5e1', Hover='#e8f1fa', Pressed='#cfe0f2', ButtonBorder='#aeb8c6', Warn='#b06c00', Accent='#0a4d8c',
             Disabled='#9ca3af')
RAC = dict(FormBg='#f1f3f6', HeaderBg='#f8f9fb', HeaderBorder='#e1e4e8', ToolbarBg='#eef1f5', ToolbarBorder='#e1e4e8',
           Separator='#e1e4e8', SearchBg='#f8f9fb', SearchBorder='#d2d6dc', StatusBg='#f3f4f6', StatusText='#5a626e',
           Text='#2a2f36', MutedText='#6c7582', GroupLabel='#5a626e', ButtonBg='#fbfcfd', ButtonBorder='#aeb8c6',
           ButtonHover='#e8f1fd', ButtonPressed='#cce0f4', ButtonDisabledBg='#fbfcfd', ButtonDisabledText='#8a93a0',
           InputBg='#fbfcfd', InputDisabledBg='#f4f5f7', InputDisabledText='#a0a6ae', GridBg='#f9fafc',
           GridAltRow='#f2f4f7', GridLine='#e0e3e7', GridHeaderBg='#f0f2f5', GridSelectionBg='#3d7ebf',
           GridSelectionText='#ffffff', DangerAccent='#c42b2b', Accent='#0078d4')

BRANDS = {
    'Polycom': dict(Template=['polycom_MAC.cfg', 'polycom_MAC-basic.cfg'], Style='Attr',
                    UserKeys=['reg.1.address', 'reg.1.label', 'reg.1.auth.userId'], UserGet='reg.1.address',
                    PassKey='reg.1.auth.password', SrvKeys=['reg.1.server.1.address', 'reg.1.server.2.address'], Folder=True),
    'Yealink': dict(Template=['yealink_MAC.cfg'], Style='KV',
                    UserKeys=['account.1.label', 'account.1.display_name', 'account.1.auth_name', 'account.1.user_name'],
                    UserGet='account.1.user_name', PassKey='account.1.password',
                    SrvKeys=['account.1.sip_server.1.address'], Folder=False),
    'FlyingVoice': dict(Template=['flyingvoice_MAC.cfg'], Style='KV',
                        UserKeys=['account.1.label', 'account.1.display_name', 'account.1.auth_name', 'account.1.user_name'],
                        UserGet='account.1.user_name', PassKey='account.1.password',
                        SrvKeys=['account.1.sip_server_host', 'account.1.outbound_host'], Folder=False),
}
_CASQUE_ENTETE = ['', '']
_CASQUE_COMMUN = ['  up.headsetMode="1"', '  up.analogHeadsetOption="2"']
_CASQUE_USB = ['  feature.usbTop.power.enabled="1"', '  feature.usbRear.power.enabled="1"']
_CASQUE_LOG = ['  log.level.change.usb="0"', '  log.level.change.pltmg="0"', '  log.level.change.plthb="0"',
               '  log.level.change.sip="0"']
CASQUES_POLYCOM = {
    'Aucun': [],
    'CS540': _CASQUE_ENTETE + _CASQUE_COMMUN + [''],
    'Poly SAVI 8440': _CASQUE_ENTETE + _CASQUE_USB + ['  usb.hub4G.unsupportedDevices="0xAB03,0xAB09"'] + _CASQUE_COMMUN + _CASQUE_LOG + [''],
    'Poly SAVI 8245': _CASQUE_ENTETE + _CASQUE_USB + ['  usb.hub4G.unsupportedDevices="0xAB03"'] + _CASQUE_COMMUN + _CASQUE_LOG + [''],
}


MOBILE_DATAROOT = r"\\10.220.32.4\tftp\TelConfigManager"
MOBILE_FICHIER_TEST = "Plan_numerotation.json"


def mobile_verifier_tftp(fenetre, racine):
    """Attend que les données de TCM soient lisibles sur le tftp (Oui = réessayer, Non = ouvrir le dossier, Annuler = quitter)."""
    test = os.path.join(racine, 'config', MOBILE_FICHIER_TEST)
    while True:
        if test_chemin_accessible(test, 5.0):
            return Path(racine)
        texte = (f"Impossible de lire les données de TCM sur le tftp :\n{test}\n\n"
                 "Vérifie que tu es connecté au réseau du CISSS (VPN), puis :\n"
                 "    Oui = Réessayer\n    Non = Ouvrir le dossier\n    Annuler = Quitter")
        rep = messagebox.askyesnocancel("TCM mobile — tftp inaccessible", texte, icon='error', parent=fenetre)
        if rep is None:
            sys.exit(1)
        if rep is False:
            try:
                os.startfile(racine)
            except OSError:
                pass


class TcmError(Exception):
    pass


def parse_args():
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument('--base', '-Base', default='')
    ap.add_argument('--ecran', '-Ecran', type=int, default=0)
    ap.add_argument('--pleinecran', '-PleinEcran', type=int, default=0)
    ap.add_argument('--dataroot', '-DataRoot', default='')
    return ap.parse_known_args()[0]


def read_text(p):
    with open(p, 'rb') as f:
        b = f.read()
    for bom, enc in ((codecs.BOM_UTF16_LE, 'utf-16'), (codecs.BOM_UTF16_BE, 'utf-16')):
        if b.startswith(bom):
            return b.decode(enc)
    return b.decode('utf-8-sig', errors='replace')


def sans_accents(t):
    """Retire les accents (é -> e) et les caractères illisibles."""
    t = re.sub('[\x80-\x9f\ufffd]', '', t)
    for k, v in (('œ', 'oe'), ('Œ', 'OE'), ('æ', 'ae'), ('Æ', 'AE'), ('ß', 'ss')):
        t = t.replace(k, v)
    return ''.join(c for c in unicodedata.normalize('NFKD', t) if unicodedata.category(c) != 'Mn')


def lire_csv(p):
    """(texte, note) d'un CSV. Encodage détecté : UTF-16 (BOM), UTF-8, sinon ANSI Windows (Excel) ; UTF-8 lu en ANSI réparé.
    Si des caractères restent illisibles, tous les accents sont retirés (note non vide)."""
    with open(p, 'rb') as f:
        b = f.read()
    if b.startswith(codecs.BOM_UTF16_LE) or b.startswith(codecs.BOM_UTF16_BE):
        texte = b.decode('utf-16')
    else:
        try:
            texte = b.decode('utf-8-sig')
        except UnicodeDecodeError:
            texte = b.decode('cp1252', errors='replace')
    if re.search('[ÃÂ]', texte):
        try:
            texte = texte.encode('cp1252').decode('utf-8')
        except (UnicodeEncodeError, UnicodeDecodeError):
            pass
    if re.search('[\x80-\x9f\ufffd]', texte):
        return sans_accents(texte), "L'encodage du fichier n'est pas fiable : les accents ont été retirés (é devient e). Enregistre le CSV en UTF-8 ou en ANSI pour les garder."
    return texte, None


def lignes_csv(app, fn, titre):
    texte, note = lire_csv(fn)
    if note:
        app.msg(note, titre, 'warning')
    return [l for l in texte.splitlines() if l.strip()]


def write_text(p, t):
    with open(p, 'wb') as f:
        f.write(t.encode('utf-8'))


def read_lines(p):
    return [l for l in read_text(p).splitlines()]


def to_widget(t):
    return t.replace('\r\n', '\n')


def eol_of(t):
    return '\r\n' if '\r\n' in t else '\n'


def from_widget(t, eol):
    return t.replace('\r\n', '\n').replace('\n', eol)


def dump_json(obj):
    return json.dumps(obj, indent=4, ensure_ascii=False, separators=(',', ':  '))


def sort_key(s):
    s = unicodedata.normalize('NFD', str(s)).casefold()
    return ''.join(c for c in s if unicodedata.category(c) != 'Mn')


def leaf(path):
    return ntpath.basename(str(path).rstrip('\\/'))


def parent_dir(path):
    return ntpath.dirname(str(path).rstrip('\\/'))


def norm_mac(m):
    return re.sub(r'[^0-9A-Fa-f]', '', m or '').lower()


def test_mac(m):
    return bool(re.match(r'^[0-9a-f]{12}$', m or '', re.I))


def test_user(u):
    return bool(re.match(r'^\d+$', u or ''))


def test_ipv4(s):
    s = str(s or '')
    if not re.match(r'^\d{1,3}(\.\d{1,3}){3}$', s):
        return False
    return all(int(o) <= 255 for o in s.split('.'))


def test_pbx_ip(s):
    return test_ipv4(s) and str(s).startswith('10.')


def ouvrir_telephone_web(ip, https=True):
    ip = str(ip).strip()
    if test_ipv4(ip):
        os.startfile(f"{'https' if https else 'http'}://{ip}")


def copier_presse_papiers(texte):
    """Copie le texte dans le presse-papiers de Windows (Unicode, sans passer par Tk). Retourne True si copié."""
    k32, u32 = ctypes.WinDLL('kernel32', use_last_error=True), ctypes.WinDLL('user32', use_last_error=True)
    k32.GlobalAlloc.argtypes, k32.GlobalAlloc.restype = [ctypes.c_uint, ctypes.c_size_t], ctypes.c_void_p
    k32.GlobalLock.argtypes, k32.GlobalLock.restype = [ctypes.c_void_p], ctypes.c_void_p
    k32.GlobalUnlock.argtypes = [ctypes.c_void_p]
    k32.GlobalFree.argtypes = [ctypes.c_void_p]
    u32.OpenClipboard.argtypes = [ctypes.c_void_p]
    u32.SetClipboardData.argtypes, u32.SetClipboardData.restype = [ctypes.c_uint, ctypes.c_void_p], ctypes.c_void_p
    data = (texte + chr(0)).encode('utf-16le')
    for _ in range(10):
        if u32.OpenClipboard(None):
            break
        time.sleep(0.05)
    else:
        return False
    try:
        u32.EmptyClipboard()
        h = k32.GlobalAlloc(0x0002, len(data))  # GMEM_MOVEABLE
        if not h:
            return False
        ctypes.memmove(k32.GlobalLock(h), data, len(data))
        k32.GlobalUnlock(h)
        if not u32.SetClipboardData(13, h):  # CF_UNICODETEXT
            k32.GlobalFree(h)
            return False
        return True
    finally:
        u32.CloseClipboard()


def ouvrir_pbx_web(ip, poste='', extensions=False):
    ip = str(ip).strip()
    if test_pbx_ip(ip):
        url = f"http://{ip}/"
        if re.fullmatch(r'\d+', str(poste).strip()):
            url += f"admin/config.php?display=extensions&extdisplay={str(poste).strip()}"
        elif extensions:
            url += "admin/config.php?display=extensions"
        os.startfile(url)


DELAI_MDP_PBX = 120
CMD_INSTALL_SSH = "Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0"


def redemarrer_poste_ssh(ip, poste, mdp):
    """Envoie `sip notify polycom-check-cfg <poste>` au PBX en SSH (root)."""
    return ssh_asterisk(ip, mdp, f'sip notify polycom-check-cfg {poste}')


def lire_ip_telephones(ip, mdp):
    """(code, {n° de poste: IP du téléphone}, sortie) d'après `sip show peers` du PBX."""
    code, sortie = ssh_asterisk(ip, mdp, 'sip show peers')
    ips = {}
    if code == 0:
        for ligne in sortie.splitlines():
            t = ligne.split()
            if len(t) >= 2 and re.fullmatch(r'\d{1,3}(\.\d{1,3}){3}', t[1]):
                ips[t[0].split('/')[0]] = t[1]
    return code, ips, sortie


def lire_ip_telephone(ip, poste, mdp):
    """(code, IP du téléphone ou '', sortie) d'après `sip show peer <poste>` du PBX."""
    code, sortie = ssh_asterisk(ip, mdp, f'sip show peer {poste}', 12)
    m = re.search(r'Addr->IP\s*:\s*(\d{1,3}(?:\.\d{1,3}){3})', sortie) or re.search(r'Reg\. Contact\s*:\s*sips?:[^@\s]*@(\d{1,3}(?:\.\d{1,3}){3})', sortie)
    return code, (m.group(1) if m and code == 0 else ''), sortie


def statut_telephone(sortie):
    """(texte, couleur) du statut SIP du téléphone d'après la ligne `Status` de `sip show peer`."""
    m = re.search(r'^\s*Status\s*:\s*(\S+)(?:\s*\((\d+)\s*ms\))?', sortie, re.M)
    s = m.group(1).upper() if m else ''
    ms = f" ({m.group(2)} ms)" if m and m.group(2) else ''
    if s == 'OK':
        return f"● En ligne{ms}", '#1e8c1e'
    if s == 'LAGGED':
        return f"● Lent{ms}", '#c27a00'
    if s == 'UNREACHABLE':
        return "● Hors ligne", '#c81e1e'
    return "● Inconnu", '#64748b'


def etat_poste_pbx(ip, numero, mdp):
    """'libre' ou ce qui occupe le numéro (`sip show peer`, `queue show`, `dialplan show`) ; TcmError si le PBX ne répond pas clairement."""
    tests = (('peer', f'sip show peer {numero} load', rf'Peer {numero} not found', r'^\s*\*?\s*Name\s*:'),
             ('queue', f'queue show {numero}', r'No such queue', rf'^\s*{numero}\s+has\s+\d+\s+calls'))
    for genre, commande, absent, present in tests:
        code, sortie = ssh_asterisk(ip, mdp, commande, 12)
        if code != 0:
            raise TcmError(message_echec_ssh(sortie))
        if re.search(absent, sortie, re.I):
            continue
        if re.search(present, sortie, re.I | re.M):
            return genre
        raise TcmError(f"Réponse inattendue à « {commande} » : {(sortie or '(vide)').splitlines()[-1][:80]}")
    return usage_dialplan(ip, numero, mdp) or 'libre'


def usage_dialplan(ip, numero, mdp):
    """Usage du numéro exact dans le plan de composition (ring group, misc application, feature, autre contexte), '' s'il n'y est pas."""
    commande = f'dialplan show {numero}@from-internal'
    code, sortie = ssh_asterisk(ip, mdp, commande, 12)
    if code != 0:
        raise TcmError(message_echec_ssh(sortie))
    contexte = ''
    for ligne in sortie.splitlines():
        m = re.search(r"\[\s*(?:Included )?[Cc]ontext '([^']+)'", ligne)
        if m:
            contexte = m.group(1)
        elif re.match(rf"\s*'{numero}'[^=]*=>", ligne):
            if contexte == 'ext-group':
                return 'ring group'
            if contexte == 'app-miscapps':
                return 'misc application'
            if contexte == 'ext-featurecodes' or contexte.startswith('app-'):
                return 'feature'
            return contexte or 'plan de composition'
    if re.search(rf'no existence of {numero}@from-internal|-=\s*\d+\s+extensions?\b', sortie, re.I):
        return ''
    raise TcmError(f"Réponse inattendue à « {commande} » : {(sortie or '(vide)').splitlines()[-1][:80]}")


def lire_peers_pbx(ip, mdp):
    """Noms et usernames des peers SIP connus du PBX (`sip show peers`), enregistrés ou non."""
    code, sortie = ssh_asterisk(ip, mdp, 'sip show peers')
    if code != 0:
        raise TcmError(message_echec_ssh(sortie))
    if 'sip peers' not in sortie.lower():
        raise TcmError(f"Réponse inattendue à « sip show peers » : {(sortie or '(vide)').splitlines()[-1][:80]}")
    return {nom for t in (ligne.split() for ligne in sortie.splitlines()) if t for nom in t[0].split('/')}


def ssh_asterisk(ip, mdp, commande, delai=25):
    """Exécute `asterisk -rx <commande>` sur le PBX en SSH (root) ; le mot de passe n'existe que dans l'environnement du processus ssh."""
    askpass = os.path.join(tempfile.gettempdir(), f"tcm_askpass_{os.getpid()}.cmd")
    with open(askpass, 'w', encoding='ascii') as f:
        f.write("@echo off\r\nsetlocal enabledelayedexpansion\r\necho(!TCM_SSH_PW!\r\n")
    env = dict(os.environ, TCM_SSH_PW=mdp, SSH_ASKPASS=askpass, SSH_ASKPASS_REQUIRE='force', DISPLAY='tcm')
    cmd = ['ssh', '-o', 'StrictHostKeyChecking=accept-new', '-o', 'PreferredAuthentications=password,keyboard-interactive',
           '-o', 'NumberOfPasswordPrompts=1', '-o', 'ConnectTimeout=8', f'root@{ip}',
           f'asterisk -rx "{commande}"']
    try:
        r = subprocess.run(cmd, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=delai,
                           creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    finally:
        try:
            os.remove(askpass)
        except OSError:
            pass
    return r.returncode, (r.stdout + r.stderr).strip()


def message_echec_ssh(sortie):
    s = (sortie or '').lower()
    if 'permission denied' in s:
        return "Mot de passe incorrect"
    if any(k in s for k in ('timed out', 'refused', 'no route', 'could not resolve', 'délai')):
        return "PBX injoignable"
    return (sortie or "Échec").splitlines()[-1][:80]


class MessageTemporaire:
    """Étiquette qui affiche un résultat (vert = ok, rouge = erreur) puis s'efface seule ; placer(texte) la positionne."""
    def __init__(self, label, placer):
        self.label, self.placer, self.timer = label, placer, None

    def montrer(self, texte, ok, duree=10000):
        self.effacer()
        self.label.configure(text=texte, fg='#1a7f37' if ok else '#c62828')
        self.placer(texte)
        self.timer = self.label.after(duree, self.effacer)

    def effacer(self):
        if self.timer:
            self.label.after_cancel(self.timer)
            self.timer = None
        self.label.place_forget()


def detect_brand(txt):
    if re.search('<APPLICATION', txt, re.I) and re.search(r'\[MACADDRESS\]', txt, re.I):
        return 'Polycom'
    if re.search('sip_server_host', txt, re.I):
        return 'FlyingVoice'
    if re.search(r'^\s*account\.1\.', txt, re.I | re.M):
        return 'Yealink'
    return None


def get_field(txt, key, style):
    k = re.escape(key)
    if style == 'Attr':
        m = re.search(k + '="([^"]*)"', txt, re.I)
    else:
        m = re.search(r'^\s*' + k + r'\s*=\s*(.*?)\s*$', txt, re.I | re.M)
    return m.group(1) if m else None


def set_field(txt, key, val, style):
    k = re.escape(key)
    if style == 'Attr':
        return re.sub(k + '="[^"]*"', lambda m: f'{key}="{val}"', txt)
    return re.sub(r'^(\s*' + k + r'\s*=\s*)[^\r\n]*', lambda m: m.group(1) + val, txt, flags=re.M)


SEG_VERSION = r'[^"\\/]*\d+\.\d+[^"\\/]*'
RE_VERSION_DOSSIER = r'(APP_FILE_PATH="(?:[^"]*[\\/])?)(' + SEG_VERSION + r')([\\/][^"\\/]*")'


def get_polycom_version(master_txt):
    """Nom du dossier de version (ex. 6.4.7, 6.48, Edge8.5.0) qui contient le fichier APP_FILE_PATH."""
    m = re.search(RE_VERSION_DOSSIER, master_txt or '', re.I)
    return m.group(2) if m else None


def set_polycom_version(master_txt, version):
    return re.sub(RE_VERSION_DOSSIER, lambda m: m.group(1) + version + m.group(3), master_txt or '', flags=re.I)


def get_polycom_versions_dispo(etab_path, master_txt):
    m = re.search(r'APP_FILE_PATH="([^"]*)"', master_txt or '', re.I)
    if not m:
        return []
    chemin = m.group(1).replace('/', '\\')
    relatif = chemin.startswith('..\\')
    chemin = re.sub(r'^(\.\.\\)+', '', chemin).lstrip('\\')
    dossier_versions = ntpath.dirname(ntpath.dirname(chemin))
    if not dossier_versions:
        return []
    if relatif:
        dossier_versions = re.sub(r'^modeles\\', '', dossier_versions, flags=re.I)
    d = os.path.join(MODELES_DIR if relatif else etab_path, dossier_versions)
    if not os.path.exists(d):
        return []
    try:
        noms = [e.name for e in os.scandir(d) if e.is_dir() and re.search(r'\d+\.\d+', e.name)]
    except OSError:
        return []
    return sorted(noms, key=sort_key)


def get_casque_actuel(texte):
    if re.search(r'usb\.hub4G\.unsupportedDevices="0xAB03,0xAB09"', texte or '', re.I):
        return 'Poly SAVI 8440'
    if re.search(r'usb\.hub4G\.unsupportedDevices="0xAB03"', texte or '', re.I):
        return 'Poly SAVI 8245'
    if re.search(r'up\.headsetMode="1"', texte or '', re.I):
        return 'CS540'
    return 'Aucun'


def remove_lignes_casque(texte):
    cles = [r'up\.headsetMode', r'up\.analogHeadsetOption', r'feature\.usbTop\.power\.enabled', r'feature\.usbRear\.power\.enabled',
            r'usb\.hub4G\.unsupportedDevices', r'log\.level\.change\.usb', r'log\.level\.change\.pltmg',
            r'log\.level\.change\.plthb', r'log\.level\.change\.sip']
    t = texte
    for cle in cles:
        t = re.sub(r'^[ \t]*' + cle + r'="[^"]*"[ \t]*\r?\n?', '', t, flags=re.M)
    idx = t.rfind('/>')
    if idx > 0:
        t = t[:idx].rstrip() + t[idx:]
    return t


def add_lignes_avant_fermeture(texte, lignes):
    if not lignes:
        return texte
    bloc = '\n'.join(lignes) + '\n'
    idx = texte.rfind('/>')
    if idx >= 0:
        return texte[:idx] + bloc + texte[idx:]
    return texte.rstrip() + '\n' + bloc


def test_poste_config_text(text, style):
    if style == 'Attr':
        try:
            ET.fromstring(re.sub(r'^<\?xml[^>]*\?>', '', text))
            return True, "Syntaxe XML valide."
        except ET.ParseError as e:
            return False, f"XML invalide : {e}"
    bad = []
    for ln, line in enumerate(re.split(r'\r?\n', text), 1):
        l = line.strip()
        if l == '' or l.startswith('#') or l.startswith('!'):
            continue
        if not re.match(r'^[\w.\-]+\s*=', l):
            bad.append(f"ligne {ln} : « {l} »")
    if not bad:
        return True, "Syntaxe OK."
    return False, "Ligne(s) qui ne ressemble(nt) pas à « clé = valeur » : " + " ; ".join(bad)


def get_extra_lines(old_txt, new_txt, style):
    if not old_txt or not old_txt.strip():
        return ""
    if style == 'Attr':
        new_keys = {m.group(1) for m in re.finditer(r'([\w.\-]+)="[^"]*"', new_txt)}
        extra = [m.group(0) for m in re.finditer(r'[\w.\-]+="[^"]*"', old_txt) if m.group(0).split('=', 1)[0] not in new_keys]
        return "\r\n".join(extra)
    new_keys = {m.group(1) for m in re.finditer(r'^\s*([\w.\-]+?)\s*=', new_txt, re.M)}
    extra = []
    for line in re.split(r'\r?\n', old_txt):
        m = re.match(r'^\s*([\w.\-]+?)\s*=', line, re.I)
        if m and m.group(1) not in new_keys:
            extra.append(line)
    return "\r\n".join(extra)


def format_source_chemin(chemin):
    c = str(chemin or '').strip()
    if not c:
        return ''
    c = c.rstrip('\\/')
    if re.match(r'^[a-zA-Z]:$', c):
        c += '\\'
    return c


def format_ville_etab(ville, etab):
    return f"{ville} / {etab}" if etab else ville


def liste_dir(path, dirs=False):
    try:
        entries = [e for e in os.scandir(path) if (e.is_dir() if dirs else e.is_file())]
    except OSError:
        return []
    return sorted(entries, key=lambda e: sort_key(e.name))


def ext_roots(etab_path):
    return [os.path.join(etab_path, n) for n in ('extensions', 'Polycom') if os.path.exists(os.path.join(etab_path, n))]


def ext_root(etab_path):
    return (ext_roots(etab_path) or [os.path.join(etab_path, 'extensions')])[0]


def ext_dir_poste(etab_path, nom_racine, user):
    voulu = os.path.join(etab_path, nom_racine, f"x{user}")
    if os.path.exists(voulu):
        return voulu
    return next((p for p in (os.path.join(r, f"x{user}") for r in ext_roots(etab_path)) if os.path.exists(p)), voulu)


def has_poste_direct_file(chemin):
    return any(re.match(r'^[0-9a-fA-F]{12}$', os.path.splitext(e.name)[0]) and e.name.lower().endswith('.cfg')
               for e in liste_dir(chemin))


def test_chemin_accessible(chemin, timeout_s=2.0):
    res = []

    def run():
        res.append(os.path.exists(chemin))
    t = threading.Thread(target=run, daemon=True)
    t.start()
    t.join(timeout_s)
    return bool(res and res[0])


def json_est_objet(v):
    return isinstance(v, dict)


def json_est_liste(v):
    return isinstance(v, list)


def json_formater_cellule(v):
    if v is None:
        return ''
    if isinstance(v, str):
        if '.' in v and re.match(r'^-?\d+\.0+$', v):
            return re.sub(r'\.0+$', '', v)
        return v
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (list, dict)):
        return json.dumps(v, separators=(',', ':'), ensure_ascii=False)
    s = str(v)
    if re.match(r'^-?\d+\.0+$', s):
        s = re.sub(r'\.0+$', '', s)
    return s


def json_maj_type(types, col, v):
    if types.get(col) == 'txt' or v is None:
        return
    if isinstance(v, str):
        if v.strip():
            types[col] = 'txt'
        return
    if isinstance(v, bool):
        types[col] = 'txt'
    elif isinstance(v, (int, float)):
        types[col] = 'num'
    else:
        types[col] = 'txt'


def json_ajouter_colonne(modele, types, nom_reel):
    aff = '(sans nom)' if not str(nom_reel).strip() else str(nom_reel)
    if aff in modele['NomsReels'] and modele['NomsReels'][aff] != nom_reel:
        i = 2
        while f"{aff}_{i}" in modele['NomsReels']:
            i += 1
        aff = f"{aff}_{i}"
    if aff not in modele['NomsReels']:
        modele['NomsReels'][aff] = nom_reel
        modele['Colonnes'].append(aff)
        types[aff] = None
    return aff


def json_table_modele(chemin):
    m = dict(Forme='vide', NomTableau=None, Colonnes=[], Cles=[], NomsReels={}, ColonnesNum={}, Lignes=[], Meta={}, Erreur=None, Resume='')
    types = {}
    if not os.path.exists(chemin):
        m['Forme'] = 'inconnu'
        m['Erreur'] = f"Fichier introuvable : {chemin}"
        return m
    try:
        texte = read_text(chemin)
    except OSError as e:
        m['Forme'] = 'inconnu'
        m['Erreur'] = f"Erreur de lecture : {e}"
        return m
    if not texte.strip():
        m['Resume'] = "Fichier vide."
        return m
    try:
        racine = json.loads(texte)
    except ValueError as e:
        m['Forme'] = 'inconnu'
        m['Erreur'] = f"JSON invalide : {e}"
        return m
    entrees = None
    if isinstance(racine, list):
        m['Forme'] = 'tableau'
        entrees = racine
    elif json_est_objet(racine):
        for nom, val in racine.items():
            if isinstance(val, list) and any(json_est_objet(x) for x in val):
                m['Forme'] = 'enveloppe'
                m['NomTableau'] = nom
                entrees = val
                break
        if m['Forme'] == 'enveloppe':
            for nom, val in racine.items():
                if nom != m['NomTableau']:
                    m['Meta'][nom] = val
        else:
            if not any(isinstance(v, (list, dict)) for v in racine.values()):
                m['Forme'] = 'inconnu'
                m['Erreur'] = "Structure JSON non reconnue (ni tableau d'objets, ni arbre Ville/Établissement)."
                return m
            m['Forme'] = 'plan'
            m['Cles'] = ['Ville', 'Etablissement']
            for c in m['Cles']:
                json_ajouter_colonne(m, types, c)
                types[c] = 'txt'
            nb_villes = 0
            for ville, val in racine.items():
                nb_villes += 1
                groupes = []
                if isinstance(val, list):
                    groupes.append(('', val))
                elif json_est_objet(val):
                    for etab, ev in val.items():
                        if isinstance(ev, list):
                            groupes.append((etab, ev))
                        elif json_est_objet(ev):
                            groupes.append((etab, [ev]))
                for nom_g, ents in groupes:
                    for e in ents:
                        ligne = {'Ville': str(ville), 'Etablissement': str(nom_g)}
                        if json_est_objet(e):
                            for k, v in e.items():
                                aff = json_ajouter_colonne(m, types, k)
                                json_maj_type(types, aff, v)
                                ligne[aff] = json_formater_cellule(v)
                        else:
                            aff = json_ajouter_colonne(m, types, 'Valeur')
                            json_maj_type(types, aff, e)
                            ligne[aff] = json_formater_cellule(e)
                        m['Lignes'].append(ligne)
            for c in m['Colonnes']:
                m['ColonnesNum'][c] = types.get(c) == 'num'
            m['Resume'] = f"{len(m['Lignes'])} plage(s) · {nb_villes} ville(s)"
            return m
    else:
        m['Forme'] = 'inconnu'
        m['Erreur'] = "Structure JSON non reconnue (valeur simple à la racine)."
        return m
    col_cache = {}
    type_locked = {}
    for e in entrees:
        ligne = {}
        if json_est_objet(e):
            for k, val in e.items():
                aff = col_cache.get(k)
                if not aff:
                    aff = json_ajouter_colonne(m, types, str(k))
                    col_cache[k] = aff
                if not type_locked.get(aff) and val is not None:
                    if isinstance(val, str):
                        if val.strip():
                            types[aff] = 'txt'
                            type_locked[aff] = True
                    elif isinstance(val, bool):
                        types[aff] = 'txt'
                        type_locked[aff] = True
                    elif isinstance(val, (int, float)):
                        types[aff] = 'num'
                    else:
                        types[aff] = 'txt'
                        type_locked[aff] = True
                ligne[aff] = json_formater_cellule(val)
        else:
            aff = json_ajouter_colonne(m, types, 'Valeur')
            json_maj_type(types, aff, e)
            ligne[aff] = json_formater_cellule(e)
        m['Lignes'].append(ligne)
    for c in m['Colonnes']:
        m['ColonnesNum'][c] = types.get(c) == 'num'
    detail = [f"{k} = {v}" for k, v in m['Meta'].items() if not isinstance(v, (list, dict))]
    m['Resume'] = f"{len(m['Lignes'])} ligne(s)" + (" · " + " · ".join(detail) if detail else '')
    return m


def json_valeur_table(texte, numerique):
    t = str(texte)
    if not numerique:
        return t
    n = t.strip()
    if re.match(r'^-?\d+$', n):
        return int(n)
    if re.match(r'^-?\d+\.\d+$', n):
        return float(n)
    return t


def json_depuis_table(modele, lignes):
    nr = modele['NomsReels']

    def entree(l, cols):
        return {nr[c]: json_valeur_table(l.get(c, ''), modele['ColonnesNum'].get(c)) for c in cols}
    forme = modele['Forme']
    if forme == 'plan':
        arbre = {}
        cols_entree = [c for c in modele['Colonnes'] if c not in modele['Cles']]
        for l in lignes:
            ville = str(l.get('Ville', '')).strip()
            etab = str(l.get('Etablissement', '')).strip()
            arbre.setdefault(ville, {}).setdefault(etab, []).append(entree(l, cols_entree))
        return arbre
    arr = [entree(l, modele['Colonnes']) for l in lignes]
    if forme == 'enveloppe':
        obj = dict(modele['Meta'])
        if 'Genere' in obj:
            obj['Genere'] = datetime.now().strftime('%Y-%m-%dT%H:%M:%S')
        for k in ('NombrePostes', 'NombrePlages', 'Nombre'):
            if k in obj:
                obj[k] = len(arr)
        obj[modele['NomTableau']] = arr
        return obj
    return arr


@dataclass
class Poste:
    mac: str
    master: str
    brand: str = ''
    user: str = ''
    ext_dir: str = None
    field_file: str = ''
    defn: dict = None

    def __post_init__(self):
        if not self.field_file:
            self.field_file = self.master

    @property
    def est_polycom(self):
        return bool(self.defn and self.defn['Folder'])


def ecrire_directory_xml(fname, keys, rows, cols):
    """Écrit un fichier raccourci (directory XML) avec les colonnes `keys` de `rows` (valeurs dans l'ordre de `cols`)."""
    lignes = ['<?xml version="1.0" standalone="yes"?>', '<directory>', "\t<item_list>"]
    for row in rows:
        lignes.append("\t\t<item>")
        for k in keys:
            lignes.append(f"\t\t\t<{k}>{xml_escape(row[cols.index(k)])}</{k}>")
        lignes.append("\t\t</item>")
    lignes += ["\t</item_list>", '</directory>']
    with open(fname, 'w', encoding='utf-8-sig', newline='') as f:
        f.write("\r\n".join(lignes) + "\r\n")


MODELES_CSV = {
    'postes': ("modele_import_postes.csv", "Création de postes en lot : une ligne = un poste.\nColonnes (séparées par « ; ») : dossier ; marque ; secret SIP ; IP PBX ; (inutilisée) ; MAC ; n° de poste.",
               ["dossier;marque;secret;ip_pbx;inutilisee;mac;poste",
                "\\MRC\\Ville\\Etablissement;polycom;MotDePasseSIP;10.220.32.31;;0004f2aabbcc;49621",
                "\\MRC\\Ville\\Etablissement;yealink;MotDePasseSIP;10.220.32.31;;805ec0cf9d84;49622"]),
    'rac': ("modele_import_raccourci.csv", "Raccourcis d'UN poste : les lignes remplacent celles du tableau, dans l'ordre.\nEn-têtes reconnus : fn, ln, ct, sd, rt, ol, ad, ar, bw, bb (séparés par « ; »).",
            ["fn;ln;ct;sd;rt;ol;ad;ar;bw;bb", "Jean;Tremblay;49621;1;ringerdefault;0;0;0;0;0", "Marie;Roy;49622;2;ringerdefault;0;0;0;0;0"]),
    'multi': ("modele_import_raccourcis_multi.csv", "Raccourcis de PLUSIEURS postes : la colonne « poste » (n° de poste) est obligatoire ; toutes les lignes d'un même poste forment son raccourci.\nAutres colonnes facultatives : fn, ln, ct, rt, ol, ad, ar, bw, bb (« sd » est numéroté tout seul).",
              ["poste;fn;ln;ct;rt;ol;ad;ar;bw;bb", "49621;Jean;Tremblay;49621;ringerdefault;0;0;0;0;0", "49621;Marie;Roy;49622;ringerdefault;0;0;0;0;0",
               "49622;Jean;Tremblay;49621;ringerdefault;0;0;0;0;0"]),
}


def proposer_modele_csv(app, kind):
    """Avant un import CSV : explique le format et offre d'enregistrer un fichier modèle. True = continuer vers le choix du fichier."""
    nom, explication, lignes = MODELES_CSV[kind]
    r = app.ask_yes_no_cancel(f"{explication}\n\nOui = choisir le fichier à importer\nNon = enregistrer un fichier modèle (à remplir dans Excel)\nAnnuler = fermer",
                              "Import CSV", 'question')
    if r is None:
        return False
    if r:
        return True
    fn = filedialog.asksaveasfilename(parent=app.root, title="Enregistrer le modèle CSV", initialfile=nom, defaultextension='.csv',
                                      filetypes=[("CSV File (*.csv)", "*.csv"), ("Tous les fichiers (*.*)", "*.*")])
    if fn:
        try:
            with open(os.path.normpath(fn), 'w', encoding='utf-8-sig', newline='') as f:
                f.write("\r\n".join(lignes) + "\r\n")
            app.msg(f"Modèle enregistré :\r\n{fn}\r\n\r\nRemplis-le puis relance l'import.", "Import CSV")
        except OSError as e:
            app.msg(f"Échec de l'écriture :\r\n{e}", "Import CSV", 'error')
    return False


HISTO_RX = re.compile(r'^(?P<base>.+)\.(?P<d>\d{8}-\d{6})-\d{3}$')


def birth_time(st):
    return getattr(st, 'st_birthtime', st.st_ctime)


def sha256_fichier(chemin):
    h = hashlib.sha256()
    with open(chemin, 'rb') as f:
        for bloc in iter(lambda: f.read(1 << 20), b''):
            h.update(bloc)
    return h.hexdigest()


FICHIERS_CONFIG = ('Sources.txt', 'Plan_numerotation.json', 'Mac_Index.json',
                   'Poste_Index.json', 'Villes.json', 'PBX_IP.json', 'Historique.json')


def migrer_config(data_root):
    """Range dans data_root/config les fichiers de réglages et d'index restés à la racine."""
    cfg = data_root / 'config'
    try:
        cfg.mkdir(exist_ok=True)
        for n in FICHIERS_CONFIG:
            if (data_root / n).exists() and not (cfg / n).exists():
                shutil.move(str(data_root / n), str(cfg / n))
    except OSError:
        pass
    return cfg


JOURS_BACKUP_INDEX = 30


def scanner_index(racines, suivi=None, erreurs=None):
    """(index MAC, index n° de poste) lus dans les .cfg des villes ; `suivi` retourne True pour arrêter, `erreurs` reçoit les lectures impossibles."""
    nouveau_mac, nouveau_poste, n = {}, {}, 0
    onerror = None if erreurs is None else erreurs.append
    for racine in racines:
        racine_n = racine.rstrip('\\')
        for dirpath, dirnames, filenames in os.walk(racine, onerror=onerror):
            prof = 0 if os.path.normcase(dirpath.rstrip('\\')) == os.path.normcase(racine_n) else len(os.path.relpath(dirpath, racine).split(os.sep))
            if prof >= 2:
                dirnames[:] = []
            dirnames.sort(key=sort_key)
            for fn in sorted(filenames, key=sort_key):
                base, ext = os.path.splitext(fn)
                if ext.lower() != '.cfg' or not re.match(r'^[0-9a-fA-F]{12}$', base):
                    continue
                mac = base.lower()
                etab_dir = dirpath.rstrip('\\')
                if etab_dir.lower() == racine_n.lower():
                    ville, etab = leaf(etab_dir), ''
                elif parent_dir(etab_dir).lower() == racine_n.lower():
                    ville, etab = leaf(racine_n), leaf(etab_dir)
                else:
                    ville, etab = leaf(parent_dir(etab_dir)), leaf(etab_dir)
                nouveau_mac[mac] = dict(Ville=ville, Etablissement=etab)
                try:
                    txt = read_text(os.path.join(dirpath, fn))
                    b = detect_brand(txt)
                    if b:
                        defn = BRANDS[b]
                        if defn['Folder']:
                            m = re.search(r'(?:extensions|Polycom)/x(\d+)/', txt)
                            poste = m.group(1) if m else None
                            web = os.path.join(dirpath, f"{os.path.splitext(fn)[0]}-web.cfg")
                            if not poste and os.path.exists(web):
                                poste = get_field(read_text(web), defn['UserGet'], defn['Style'])
                        else:
                            poste = get_field(txt, defn['UserGet'], defn['Style'])
                        if poste and re.match(r'^\d+$', poste):
                            nouveau_poste[str(poste)] = dict(Mac=mac, Ville=ville, Etablissement=etab)
                except OSError as e:
                    if erreurs is not None:
                        erreurs.append(e)
                except ValueError:
                    pass
                n += 1
                if suivi and suivi(n, ville, etab):
                    return nouveau_mac, nouveau_poste
    return nouveau_mac, nouveau_poste


class Data:
    def __init__(self, data_root, base):
        self.data_root = data_root
        self.base = base
        self.theme_pref = 'Light'
        self.remember_open_dir = True
        self.historique_root = data_root / 'Historique'
        self.historique_jours = 7
        self.historique_info_cache = {}
        self.base_history = []
        self.sources = []
        self.plan = []
        self.mac_index = {}
        self.poste_index = {}
        self.ip_tel = {}
        self.villes_config = []
        self.access_cache = {}
        self.prefs_dir = Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'TCM'
        self.prefs_file = self.prefs_dir / 'GestionDesPostes.prefs'
        self.prefs_file_ancien = Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'GestionDesPostes.prefs'
        cfg = migrer_config(data_root)
        self.sources_file = cfg / 'Sources.txt'
        self.plan_file = cfg / 'Plan_numerotation.json'
        self.mac_file = cfg / 'Mac_Index.json'
        self.poste_file = cfg / 'Poste_Index.json'
        self.villes_file = cfg / 'Villes.json'
        self.pbx_file = cfg / 'PBX_IP.json'
        self.historique_config_file = cfg / 'Historique.json'
        self.rac_colonnes_file = cfg / 'RacColonnes.json'
        self.pbx_ip = {}
        self.log_dir = self.prefs_dir / 'Logs'
        self.log_file = self.log_dir / 'demarrage-pyw.log'
        self.err_file = self.log_dir / 'erreurs-pyw.log'
        self.log_net_dir = data_root / 'log'
        self._chrono = time.monotonic()
        self._log_init = False

    def log(self, msg):
        try:
            self.log_dir.mkdir(parents=True, exist_ok=True)
            if not self._log_init:
                self._log_init = True
                entete = (f"=== {datetime.now():%Y-%m-%d %H:%M:%S} -- TCM {VERSION} -- {SCRIPT_NAME} -- "
                          f"racine script : {SCRIPT_DIR} -- racine données : {self.data_root} ===")
                self.log_file.write_text(entete + "\r\n", encoding='utf-8-sig')
            ms = int((time.monotonic() - self._chrono) * 1000)
            with open(self.log_file, 'a', encoding='utf-8', newline='') as f:
                f.write(f"[+{ms:6d}ms] {msg}\r\n")
        except OSError:
            pass

    def log_erreur(self, contexte, detail):
        """Ajoute une erreur (avec sa trace) à Erreurs_pyw_<usager>.log dans le dossier log de la racine ; copie locale si le réseau est inaccessible."""
        usager = os.environ.get('USERNAME', '')
        texte = str(detail).rstrip().replace('\r\n', '\n').replace('\n', '\r\n')
        bloc = (f"=== {datetime.now():%Y-%m-%d %H:%M:%S}\tMachine={os.environ.get('COMPUTERNAME', '')}\tUtilisateur={usager}"
                f"\tVersion={VERSION}\tMoteur=Python\t{contexte}\r\n{texte}\r\n")
        if self._ligne_log_reseau(self.log_net_dir / f"Erreurs_pyw_{usager}.log", bloc):
            return
        try:
            self.log_dir.mkdir(parents=True, exist_ok=True)
            with open(self.err_file, 'a', encoding='utf-8', newline='') as f:
                f.write(bloc + "\r\n")
        except OSError:
            pass

    @staticmethod
    def ips_locales():
        try:
            adresses = sorted({a[4][0] for a in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)})
            if adresses:
                return ', '.join(adresses)
        except OSError:
            pass
        return '?'

    def _ligne_log_reseau(self, fichier, ligne):
        try:
            self.log_net_dir.mkdir(parents=True, exist_ok=True)
        except OSError:
            pass
        for _ in range(5):
            try:
                with open(fichier, 'a', encoding='utf-8', newline='') as f:
                    f.write(ligne + "\r\n")
                return True
            except OSError:
                time.sleep(0.2)
        return False

    def log_ouverture(self):
        ligne = (f"{datetime.now():%Y-%m-%d %H:%M:%S}\tMachine={os.environ.get('COMPUTERNAME', '')}\tIP={self.ips_locales()}"
                 f"\tUtilisateur={os.environ.get('USERNAME', '')}\tVersion={VERSION}\tMoteur=Python")
        self._ligne_log_reseau(self.log_net_dir / 'Ouvertures.log', ligne)

    def log_action(self, action, detail=''):
        ligne = f"{datetime.now():%Y-%m-%d %H:%M:%S}\tMachine={os.environ.get('COMPUTERNAME', '')}\t{action}" + (f"\t{detail}" if detail else '')
        self._ligne_log_reseau(self.log_net_dir / f"Actions_{os.environ.get('USERNAME', '')}.log", ligne)

    def historique_dossier(self, chemin):
        d = os.path.dirname(os.path.abspath(chemin))
        for racine in self.villes_roots_actifs():
            r = racine.rstrip('\\')
            if d.lower() == r.lower() or d.lower().startswith(r.lower() + '\\'):
                return os.path.join(str(self.historique_root), leaf(r), d[len(r):].lstrip('\\')).rstrip('\\')
        rel = re.sub(r'^\\\\', 'UNC\\\\', d).replace(':', '')
        return os.path.join(str(self.historique_root), rel).rstrip('\\')

    def save_historique(self, chemin):
        """Copie le fichier dans l'historique avec l'horodatage dans le nom (appelé avant chaque écrasement)."""
        if not os.path.exists(chemin):
            return
        try:
            d = self.historique_dossier(chemin)
            os.makedirs(d, exist_ok=True)
            t = datetime.now()
            while True:
                dest = os.path.join(d, f"{os.path.basename(chemin)}.{t:%Y%m%d-%H%M%S}-{t.microsecond // 1000:03d}")
                if not os.path.exists(dest):
                    break
                t += timedelta(milliseconds=1)
            shutil.copy2(chemin, dest)
        except OSError as e:
            self.log(f"Historique : échec de la sauvegarde de {chemin} : {e}")

    def historique_versions(self, chemin):
        d = self.historique_dossier(chemin)
        base = os.path.basename(chemin).lower()
        out = []
        if os.path.isdir(d):
            for e in os.scandir(d):
                m = HISTO_RX.match(e.name)
                if m and e.is_file() and m['base'].lower() == base:
                    out.append(dict(Date=datetime.strptime(m['d'], '%Y%m%d-%H%M%S'), Taille=e.stat().st_size, Chemin=e.path))
        return sorted(out, key=lambda v: v['Date'], reverse=True)

    def clear_historique(self):
        """Supprime les versions de plus de historique_jours jours, en gardant toujours la plus récente de chaque fichier."""
        racine = str(self.historique_root)
        if not os.path.isdir(racine):
            return
        try:
            limite = datetime.now() - timedelta(days=self.historique_jours)
            supprimes = 0
            for dirpath, _, fichiers in os.walk(racine):
                groupes = {}
                for fn in fichiers:
                    m = HISTO_RX.match(fn)
                    if m:
                        groupes.setdefault(m['base'], []).append((datetime.strptime(m['d'], '%Y%m%d-%H%M%S'), fn))
                for versions in groupes.values():
                    versions.sort(reverse=True)
                    for date, fn in versions[1:]:
                        if date < limite:
                            os.remove(os.path.join(dirpath, fn))
                            supprimes += 1
            if supprimes:
                self.log(f"Historique : {supprimes} ancienne(s) version(s) supprimée(s) (> {self.historique_jours} jours)")
        except OSError as e:
            self.log(f"Historique : échec du nettoyage : {e}")

    @staticmethod
    def historique_original(rel, base, carte):
        parties = rel.split('\\')
        reste = '\\'.join(parties[1:])
        tete = parties[0]
        if tete in carte:
            d = os.path.join(carte[tete], reste)
        elif tete == 'UNC':
            d = '\\\\' + reste
        elif re.fullmatch(r'[A-Za-z]', tete):
            d = f"{tete}:\\{reste}"
        else:
            return ''
        return os.path.join(d, base)

    def historique_entrees(self):
        racine = str(self.historique_root)
        sortie = []
        if not os.path.isdir(racine):
            return sortie
        carte = self.ville_dossier_map()
        for dirpath, _, fichiers in os.walk(racine):
            rel = os.path.relpath(dirpath, racine)
            rel = '' if rel == '.' else rel
            for fn in fichiers:
                m = HISTO_RX.match(fn)
                if not m:
                    continue
                chemin = os.path.join(dirpath, fn)
                try:
                    taille = os.stat(chemin).st_size
                except OSError:
                    continue
                sortie.append(dict(Fichier=m['base'], Date=datetime.strptime(m['d'], '%Y%m%d-%H%M%S'), Octets=taille, Dossier=rel,
                                   Chemin=chemin, Original=self.historique_original(rel, m['base'], carte)))
        return sortie

    def historique_info(self, chemin, fichier):
        """N° de poste et serveur lus dans le contenu d'une version (vides si le fichier n'en contient pas) ; en cache car une version ne change jamais."""
        if chemin in self.historique_info_cache:
            return self.historique_info_cache[chemin]
        poste = serveur = ''
        if fichier.lower().endswith('.cfg'):
            try:
                txt = read_text(chemin)
                marque = detect_brand(txt)
                if not marque and re.search(r'reg\.1\.address="', txt):
                    marque = 'Polycom'
                if marque:
                    defn = BRANDS[marque]
                    poste = get_field(txt, defn['UserGet'], defn['Style']) or ''
                    serveur = get_field(txt, defn['SrvKeys'][0], defn['Style']) or ''
                    if not poste and (m := re.search(r'(?:extensions|Polycom)/x(\d+)/', txt)):
                        poste = m.group(1)
            except OSError:
                pass
        info = (str(poste), str(serveur))
        self.historique_info_cache[chemin] = info
        return info

    def poste_par_mac(self):
        return {str(v.get('Mac', '')).lower(): str(n) for n, v in self.poste_index.items()}

    def bak_fichiers(self, prog=None):
        n = 0
        for racine in self.villes_roots_actifs():
            r = racine.rstrip('\\')
            for dirpath, dirnames, fichiers in os.walk(r):
                rel = os.path.relpath(dirpath, r)
                prof = 0 if rel == '.' else len(rel.split(os.sep))
                if prof >= 3:
                    dirnames[:] = []
                if os.path.basename(dirpath).lower() == 'modeles':
                    dirnames[:] = []
                    continue
                for fn in fichiers:
                    n += 1
                    if prog and n % 100 == 0:
                        prog.pump()
                    if prog and prog.cancelled:
                        return
                    if re.search(r'\.bak\d*$', fn):
                        yield os.path.join(dirpath, fn)

    def add_base_history(self, chemin):
        if not chemin:
            return
        norm = chemin.rstrip('\\').lower()
        reste = [h for h in self.base_history if h.rstrip('\\').lower() != norm]
        self.base_history = ([chemin] + reste)[:8]

    def sync_primary_base(self):
        actives = [s for s in self.sources if s['Actif']]
        if actives:
            self.base = actives[0]['Chemin'].rstrip('\\') + '\\'

    def load_prefs(self):
        chemin = self.prefs_file if self.prefs_file.exists() else (self.prefs_file_ancien if self.prefs_file_ancien.exists() else None)
        if chemin:
            try:
                for l in read_lines(chemin):
                    if m := re.match(r'^\s*Theme\s*=\s*(Auto|Light|Dark)\s*$', l, re.I):
                        self.theme_pref = m.group(1)
                    if m := re.match(r'^\s*RememberOpenDir\s*=\s*(0|1)\s*$', l, re.I):
                        self.remember_open_dir = m.group(1) == '1'
                    if (m := re.match(r'^\s*HistoriqueJours\s*=\s*(\d{1,3})\s*$', l, re.I)) and int(m.group(1)) >= 1:
                        self.historique_jours = int(m.group(1))
                    if m := re.match(r'^\s*BasePath\s*=\s*(.+?)\s*$', l, re.I):
                        self.base = m.group(1)
                    if m := re.match(r'^\s*BaseHistory\s*=\s*(.*)$', l, re.I):
                        self.base_history = [x for x in m.group(1).split('|') if x]
            except OSError:
                pass
        self.load_historique_config()
        if chemin == self.prefs_file_ancien:
            self.save_prefs()

    def load_historique_config(self):
        try:
            if self.historique_config_file.exists():
                n = int(json.loads(read_text(self.historique_config_file)).get('Jours'))
                if 1 <= n <= 365:
                    self.historique_jours = n
            else:
                self.save_historique_config()
        except (OSError, ValueError, TypeError, AttributeError):
            pass

    def save_historique_config(self):
        try:
            write_text(self.historique_config_file, json.dumps({'Jours': self.historique_jours}, indent=2))
            return True
        except OSError:
            return False

    def save_prefs(self):
        try:
            self.prefs_dir.mkdir(parents=True, exist_ok=True)
            lignes = [f"Theme={self.theme_pref}", f"RememberOpenDir={1 if self.remember_open_dir else 0}",
                      f"BasePath={self.base}", f"BaseHistory={'|'.join(self.base_history)}"]
            self.prefs_file.write_text("\r\n".join(lignes) + "\r\n", encoding='utf-8-sig')
        except OSError:
            pass

    @staticmethod
    def _parse_sources(lignes):
        out = []
        for l in lignes:
            parts = l.strip().split('|', 1)
            if len(parts) == 2 and parts[0]:
                out.append({'Chemin': parts[0], 'Actif': parts[1] == '1'})
        return out

    def load_sources(self):
        self.sources = []
        chargees = False
        try:
            if self.sources_file.exists():
                self.sources = self._parse_sources([l for l in read_lines(self.sources_file) if l.strip()])
                chargees = True
        except OSError:
            pass
        if not chargees:
            ancien = []
            try:
                if self.prefs_file_ancien.exists():
                    for l in read_lines(self.prefs_file_ancien):
                        if m := re.match(r'^\s*Sources\s*=\s*(.*)$', l, re.I):
                            ancien = self._parse_sources([x for x in m.group(1).split(';') if x])
            except OSError:
                pass
            if ancien:
                self.sources = ancien
            elif self.base:
                self.sources = [{'Chemin': format_source_chemin(self.base), 'Actif': True}]
            if self.sources:
                self.save_sources()
        for s in self.sources:
            self.add_base_history(s['Chemin'])
        self.sync_primary_base()

    def save_sources(self):
        try:
            lignes = [f"{s['Chemin']}|{1 if s['Actif'] else 0}" for s in self.sources]
            self.sources_file.write_text("\r\n".join(lignes) + "\r\n", encoding='utf-8-sig')
        except OSError:
            pass

    def load_pbx_ip(self):
        self.pbx_ip = {}
        try:
            racine = json.loads(read_text(self.pbx_file)) if self.pbx_file.exists() else {}
            for ville, etabs in (racine.items() if isinstance(racine, dict) else ()):
                for etab, ip in (etabs.items() if isinstance(etabs, dict) else ()):
                    if str(ip or '').strip():
                        self.pbx_ip[(str(ville).strip().lower(), str(etab).strip().lower())] = str(ip).strip()
        except (OSError, ValueError):
            self.pbx_ip = {}
        for e in getattr(self, 'plan', []):
            if e.get('Ip'):
                self.pbx_ip[(e['Ville'].strip().lower(), e['Etablissement'].strip().lower())] = e['Ip']

    def poste_et_pbx_de_mac(self, mac):
        """(n° de poste, IP du PBX) d'après les index, ou None si la MAC est inconnue."""
        m = norm_mac(mac)
        e = self.mac_index.get(m)
        if not e:
            return None
        poste = next((n for n, v in self.poste_index.items() if v['Mac'] == m), '')
        return poste, self.get_pbx_ip(e['Ville'], e['Etablissement'])

    def get_pbx_ip(self, ville, etab):
        return self.pbx_ip.get((str(ville).strip().lower(), str(etab).strip().lower()), '')

    def format_ville_etab_ip(self, ville, etab):
        ip = self.get_pbx_ip(ville, etab)
        return f"{format_ville_etab(ville, etab)}  [PBX {ip}]" if ip else format_ville_etab(ville, etab)

    def load_plan(self):
        self.plan = []
        self.load_pbx_ip()

        def entier(v):
            t = str(v if v is not None else '').strip()
            if not t:
                return None
            try:
                return int(float(t))
            except ValueError:
                return None
        try:
            if not self.plan_file.exists():
                return
            texte = read_text(self.plan_file)
            if not texte.strip():
                return
            racine = json.loads(texte)
            out = []
            if isinstance(racine, dict) and 'Plages' in racine:
                for p in (racine['Plages'] if isinstance(racine['Plages'], list) else [racine['Plages']]):
                    debut, fin = entier(p.get('Debut')), entier(p.get('Fin'))
                    if debut is None or fin is None or debut > fin:
                        continue
                    out.append(dict(Debut=debut, Fin=fin, Ville=str(p.get('Ville') or '').strip(),
                                    Etablissement=str(p.get('Site') or '').strip(), Zone=str(p.get('Zone') or '').strip(), Desc='',
                                    Ip=str(p.get('Ip') or p.get('ip') or '').strip()))
            elif isinstance(racine, dict):
                for ville, etabs in racine.items():
                    if not isinstance(etabs, dict):
                        continue
                    for etab, entrees in etabs.items():
                        for e in (entrees if isinstance(entrees, list) else [entrees]):
                            if not isinstance(e, dict):
                                continue
                            debut, fin = entier(e.get('debut')), entier(e.get('fin'))
                            if debut is None or fin is None or debut > fin:
                                continue
                            out.append(dict(Debut=debut, Fin=fin, Ville=str(ville).strip(), Etablissement=str(etab).strip(),
                                            Zone=str(e.get('info1') or '').strip(), Desc=str(e.get('info3') or '').strip(), Ip=str(e.get('ip') or '').strip()))
            self.plan = out
            self.load_pbx_ip()
        except (OSError, ValueError, AttributeError):
            self.plan = []

    def find_plan_matches(self, prefix):
        p = str(prefix).strip()
        if not re.match(r'^\d+$', p):
            return []
        out = []
        for e in self.plan:
            width = len(str(e['Fin']))
            if len(p) > width:
                continue
            lo, hi = int(p.ljust(width, '0')), int(p.ljust(width, '9'))
            if not (hi < e['Debut'] or lo > e['Fin']):
                out.append(e)
        return out

    def test_poste_dans_plan(self, numero, ville, etab):
        if not self.plan or not re.match(r'^\d+$', numero):
            return None
        n = int(numero)
        matches = [e for e in self.plan if e['Debut'] <= n <= e['Fin']]
        if not matches:
            return False, f"Le numéro de poste {numero} ne correspond à AUCUNE plage du plan de numérotation."
        if any(e['Ville'] == ville and e['Etablissement'] == etab for e in matches):
            return True, ""
        ailleurs = "\r\n".join(f"{e['Ville']} / {e['Etablissement']} ({e['Debut']}-{e['Fin']})" for e in matches)
        return False, f"Le numéro de poste {numero} appartient à la plage d'un AUTRE établissement dans le plan :\r\n{ailleurs}"

    def postes_hors_inventaire(self, plage, depart):
        """N° de la plage, à partir de `depart`, absents de l'index des postes et des dossiers x***** de la ville."""
        pris = set(self.poste_index)
        for ville in (v for v in self.villes() if v.lower() == plage['Ville'].lower()):
            for etab in self.etabs(ville):
                for racine in ext_roots(self.etab_path(ville, etab)):
                    pris.update(e.name[1:] for e in liste_dir(racine, dirs=True) if e.name.lower().startswith('x'))
        return [str(n) for n in range(max(plage['Debut'], depart), plage['Fin'] + 1) if str(n) not in pris]

    def _save_index(self, fichier, postes):
        try:
            contenu = {'Genere': datetime.now().strftime('%Y-%m-%dT%H:%M:%S'), 'NombrePostes': len(postes), 'Postes': postes}
            tmp = f"{fichier}.tmp"
            write_text(tmp, dump_json(contenu))
            os.replace(tmp, fichier)
        except OSError:
            pass

    def _load_index(self, fichier):
        if not fichier.exists():
            return []
        raw = json.loads(read_text(fichier))
        postes = raw.get('Postes') if isinstance(raw, dict) else None
        return postes if isinstance(postes, list) else ([postes] if postes else [])

    def migrer_mac_index(self):
        if not self.mac_file.exists():
            return
        try:
            for p in self._load_index(self.mac_file):
                m = norm_mac(str(p.get('Mac') or ''))
                if test_mac(m) and m not in self.mac_index:
                    self.mac_index[m] = dict(Ville=str(p.get('Ville') or ''), Etablissement=str(p.get('Etablissement') or ''))
            self.save_poste_index()
            self.save_historique(str(self.mac_file))
            os.remove(self.mac_file)
        except (OSError, ValueError, AttributeError):
            pass

    def save_mac_index(self):
        self.save_poste_index()

    def set_mac_entry(self, mac, ville, etab, persister=True):
        m = norm_mac(mac)
        if not test_mac(m):
            return
        self.mac_index[m] = dict(Ville=ville, Etablissement=etab)
        if persister:
            self.save_mac_index()

    def remove_mac_entry(self, mac, persister=True):
        m = norm_mac(mac)
        if m in self.mac_index:
            del self.mac_index[m]
            if persister:
                self.save_mac_index()

    def load_poste_index(self):
        self.poste_index, self.mac_index, self.ip_tel = {}, {}, {}
        try:
            for p in self._load_index(self.poste_file):
                mac = norm_mac(str(p.get('Mac') or ''))
                if not test_mac(mac):
                    continue
                if str(p.get('IP Téléphone') or '').strip():
                    self.ip_tel[mac] = str(p['IP Téléphone']).strip()
                ville, etab = str(p.get('Ville') or ''), str(p.get('Etablissement') or '')
                self.mac_index[mac] = dict(Ville=ville, Etablissement=etab)
                poste = str(p.get('Poste') or '').strip()
                if re.match(r'^\d+$', poste):
                    self.poste_index[poste] = dict(Mac=mac, Ville=ville, Etablissement=etab)
        except (OSError, ValueError, AttributeError):
            self.poste_index, self.mac_index, self.ip_tel = {}, {}, {}
        self.migrer_mac_index()

    def save_poste_index(self):
        par_mac = {v['Mac']: n for n, v in self.poste_index.items()}
        lignes = [dict(Poste=par_mac.get(m, ''), Mac=m, Ville=v['Ville'], Etablissement=v['Etablissement'], **{'IP Téléphone': self.ip_tel.get(m, '')})
                  for m, v in sorted(self.mac_index.items())]
        lignes += [dict(Poste=n, Mac=v['Mac'], Ville=v['Ville'], Etablissement=v['Etablissement'], **{'IP Téléphone': self.ip_tel.get(v['Mac'], '')})
                   for n, v in self.poste_index.items() if v['Mac'] not in self.mac_index]
        self._save_index(self.poste_file, lignes)

    def set_poste_entry(self, poste, mac, ville, etab, persister=True):
        p, m = str(poste).strip(), norm_mac(mac)
        if not p or not re.match(r'^\d+$', p) or not test_mac(m):
            return
        self.poste_index[p] = dict(Mac=m, Ville=ville, Etablissement=etab)
        if persister:
            self.save_poste_index()

    def remove_poste_entry(self, poste, persister=True):
        p = str(poste).strip()
        if p in self.poste_index:
            del self.poste_index[p]
            if persister:
                self.save_poste_index()

    def remove_poste_index_for_mac(self, mac, garde_user, persister=True):
        m, g, touche = norm_mac(mac), str(garde_user).strip(), False
        for k in list(self.poste_index):
            if k != g and self.poste_index[k]['Mac'] == m:
                del self.poste_index[k]
                touche = True
        if touche and persister:
            self.save_poste_index()

    def load_villes_config(self):
        self.villes_config = []
        try:
            if not self.villes_file.exists():
                write_text(self.villes_file, '{\n  "Villes": [\n  ]\n}\n')
                return
            raw = json.loads(read_text(self.villes_file))
            villes = raw.get('Villes') if isinstance(raw, dict) else None
            villes = villes if isinstance(villes, list) else ([villes] if villes else [])
            self.villes_config = [c for c in (format_source_chemin(str(v).replace('/', '\\')) for v in villes) if c]
        except (OSError, ValueError, AttributeError) as e:
            self.log(f"Villes.json illisible : {e}")
            self.villes_config = []

    def save_villes_config(self):
        write_text(self.villes_file, dump_json({'Villes': list(self.villes_config)}))

    def add_ville(self, chemin):
        c = format_source_chemin(chemin)
        if not c or any(v.lower() == c.lower() for v in self.villes_config):
            return False
        self.villes_config.append(c)
        self.save_villes_config()
        return True

    def remove_ville(self, chemin):
        """Retire la ville de la liste et ses postes de l'index (sauf si une autre ville porte le même nom) ; retourne le nombre de postes retirés."""
        self.villes_config = [v for v in self.villes_config if v.lower() != chemin.lower()]
        self.save_villes_config()
        nom = leaf(chemin).lower()
        if any(leaf(v).lower() == nom for v in self.villes_config):
            return 0
        avant = len(self.mac_index) + len(self.poste_index)
        self.mac_index = {m: e for m, e in self.mac_index.items() if e['Ville'].lower() != nom}
        self.poste_index = {p: e for p, e in self.poste_index.items() if e['Ville'].lower() != nom}
        retires = avant - len(self.mac_index) - len(self.poste_index)
        if retires:
            self.save_poste_index()
        return retires

    def source_accessible(self, chemin):
        cle = chemin.lower()
        now = time.monotonic()
        entree = self.access_cache.get(cle)
        if entree and entree[1] > now:
            return entree[0]
        ok = test_chemin_accessible(chemin)
        self.access_cache[cle] = (ok, now + 20)
        return ok

    def sauvegarder_index(self):
        """Copie l'index dans backup\\Index avant son remplacement ; TcmError si la copie échoue."""
        if not self.poste_file.exists():
            return
        try:
            dossier = self.data_root / 'backup' / 'Index'
            dossier.mkdir(parents=True, exist_ok=True)
            shutil.copy2(self.poste_file, dossier / f"Poste_Index_{datetime.now():%Y%m%d-%H%M%S}.json")
        except OSError as e:
            raise TcmError(f"Sauvegarde de l'index impossible : {e}")

    def purger_sauvegardes_index(self):
        """Supprime les sauvegardes d'index de plus de JOURS_BACKUP_INDEX jours, en gardant toujours la plus récente ; retourne le nombre supprimé."""
        limite = f"Poste_Index_{datetime.now() - timedelta(days=JOURS_BACKUP_INDEX):%Y%m%d-%H%M%S}.json"
        fichiers = sorted(f for f in (self.data_root / 'backup' / 'Index').glob('Poste_Index_*.json')
                          if re.fullmatch(r'Poste_Index_\d{8}-\d{6}\.json', f.name))
        vieux = [f for f in fichiers[:-1] if f.name < limite]
        for f in vieux:
            f.unlink()
        return len(vieux)

    def index_automatique(self, forcer=False):
        """Reconstruit les index sans interface (sans lire les IP) ; TcmError et fichiers inchangés si le résultat est douteux."""
        self.load_villes_config()
        if not self.villes_config:
            raise TcmError(f"Aucune ville dans {self.villes_file}.")
        absentes = [c for c in self.villes_config if not test_chemin_accessible(c, 15.0)]
        if absentes:
            raise TcmError(f"Ville(s) inaccessible(s) : {', '.join(absentes)}")

        def lire():
            existait = self.poste_file.exists() and self.poste_file.stat().st_size > 200
            self.load_poste_index()
            if existait and not self.mac_index:
                raise TcmError(f"Index existant illisible : {self.poste_file}")
            return dict(self.mac_index), dict(self.poste_index)
        avant = lire()
        erreurs = []
        nouveaux = scanner_index(self.villes_config, erreurs=erreurs)
        if erreurs:
            raise TcmError(f"{len(erreurs)} lecture(s) impossible(s), dont : {erreurs[0]}")
        if not nouveaux[0]:
            raise TcmError("Aucun poste trouvé.")
        if not forcer:
            if len(nouveaux[0]) < 0.8 * len(avant[0]):
                raise TcmError(f"Seulement {len(nouveaux[0])} poste(s) contre {len(avant[0])} avant (-Forcer pour accepter).")
            vides = {v['Ville'] for v in avant[0].values()} - {v['Ville'] for v in nouveaux[0].values()}
            if vides:
                raise TcmError(f"Plus aucun poste pour : {', '.join(sorted(vides))} (-Forcer pour accepter).")
        maintenant = lire()
        for ancien, actuel, neuf in zip(avant, maintenant, nouveaux):
            for k in set(ancien) | set(actuel):
                if ancien.get(k) != actuel.get(k):
                    if k in actuel:
                        neuf[k] = actuel[k]
                    else:
                        neuf.pop(k, None)
        self.mac_index, self.poste_index = nouveaux
        self.ip_tel = {m: ip for m, ip in self.ip_tel.items() if m in self.mac_index}
        self.sauvegarder_index()
        marque = self.poste_file.stat().st_mtime_ns if self.poste_file.exists() else 0
        self.save_poste_index()
        if not self.poste_file.exists() or self.poste_file.stat().st_mtime_ns == marque:
            raise TcmError(f"Écriture impossible : {self.poste_file}")
        bilan = f"{len(self.mac_index)} poste(s), {len(self.poste_index)} avec un n°"
        try:
            return f"{bilan}, {self.purger_sauvegardes_index()} ancienne(s) sauvegarde(s) supprimée(s)"
        except OSError as e:
            return f"{bilan}, nettoyage des sauvegardes impossible : {e}"

    def villes_roots_actifs(self):
        return [c for c in self.villes_config if self.source_accessible(c)]

    def ville_dossier_map(self):
        m = {}
        for racine in self.villes_roots_actifs():
            m.setdefault(leaf(racine), racine)
        return m

    def villes(self):
        return sorted(self.ville_dossier_map(), key=sort_key)

    def test_dossier_avec_postes_directs(self, chemin):
        if has_poste_direct_file(chemin):
            return True
        if not ext_roots(chemin):
            return False
        return not any(e.name.lower() not in ('extensions', 'polycom', 'modeles') for e in liste_dir(chemin, dirs=True))

    @staticmethod
    def test_est_etab(chemin):
        if ext_roots(chemin) or os.path.exists(os.path.join(chemin, 'modeles')):
            return True
        return has_poste_direct_file(chemin)

    def etabs(self, v):
        m = self.ville_dossier_map()
        if v not in m:
            return []
        d = m[v]
        if not os.path.exists(d):
            return []
        if self.test_dossier_avec_postes_directs(d):
            return ['']
        return [e.name for e in liste_dir(d, dirs=True) if self.test_est_etab(e.path)]

    def etab_path(self, v, e):
        m = self.ville_dossier_map()
        ville = m[v] if v in m else os.path.join(self.base, 'MRC', v)
        if (e == '' or e == v) and self.test_dossier_avec_postes_directs(ville):
            return ville
        return os.path.join(ville, e)

    def ville_etab_from_path(self, etab_path):
        chemin = str(etab_path).rstrip('\\')
        for nom, racine in self.ville_dossier_map().items():
            if racine.rstrip('\\').lower() == chemin.lower():
                return nom, ''
        return leaf(parent_dir(etab_path)), leaf(etab_path)

    def resolve_poste(self, p, etab_path):
        txt = read_text(p.master)
        brand = detect_brand(txt)
        if not brand:
            raise TcmError(f"Marque non reconnue pour {p.mac}.")
        defn = BRANDS[brand]
        ext_dir, field_file, user = None, p.master, p.user
        if defn['Folder']:
            m = re.search(r'(extensions|Polycom)/x(\d+)/', txt, re.I)
            web = os.path.join(etab_path, f"{p.mac}-web.cfg")
            if m:
                user = m.group(2)
                ext_dir = ext_dir_poste(etab_path, m.group(1), user)
                field_file = os.path.join(ext_dir, f"{p.mac}-basic.cfg")
            elif os.path.exists(web):
                field_file = web
                user = get_field(read_text(web), defn['UserGet'], defn['Style']) or ''

        p.brand, p.defn, p.ext_dir, p.field_file, p.user = brand, defn, ext_dir, field_file, user
        return p

    def rac_cible(self, mac):
        """Dossier où vit le fichier raccourci de cette MAC (son x*****, sinon l'établissement), ou None si la MAC est inconnue."""
        e = self.mac_index.get(mac)
        if not e:
            return None
        etab_path = self.etab_path(e['Ville'], e['Etablissement'])
        master = os.path.join(etab_path, f"{mac}.cfg")
        if not os.path.exists(master):
            return None
        try:
            return self.resolve_poste(Poste(mac, master), etab_path).ext_dir or etab_path
        except (TcmError, OSError):
            return None

    def find_poste_rapide(self, etab_path, query):
        if not os.path.exists(etab_path):
            raise TcmError("Établissement introuvable.")
        q = str(query).strip()
        if not q:
            raise TcmError("Entre un n° de poste ou une MAC.")
        mac_norm = norm_mac(q)
        if re.match(r'^[0-9a-f]{12}$', mac_norm, re.I):
            master = os.path.join(etab_path, f"{mac_norm}.cfg")
            if not os.path.exists(master):
                raise TcmError(f"Aucun poste avec la MAC {mac_norm} dans cet établissement.")
            return self.resolve_poste(Poste(mac_norm, master), etab_path)
        if not re.match(r'^\d+$', q):
            raise TcmError("Entrée invalide : tape une MAC (12 caractères hex) ou un n° de poste (chiffres).")
        ext_dir = next((p for p in (os.path.join(r, f"x{q}") for r in ext_roots(etab_path)) if os.path.exists(p)), None)
        if ext_dir:
            basic = next((e for e in liste_dir(ext_dir) if fnmatch.fnmatch(e.name.lower(), '*-basic.cfg')), None)
            if basic:
                mac = re.sub(r'-basic\.cfg$', '', basic.name, flags=re.I).lower()
                master = os.path.join(etab_path, f"{mac}.cfg")
                if os.path.exists(master):
                    return self.resolve_poste(Poste(mac, master, user=q), etab_path)
        entree = self.poste_index.get(q)
        if entree:
            master = os.path.join(etab_path, f"{entree['Mac']}.cfg")
            if os.path.exists(master):
                return self.resolve_poste(Poste(entree['Mac'], master, user=q), etab_path)
        return None

    @staticmethod
    def get_template(nom):
        p = os.path.join(MODELES_DIR, nom)
        if not os.path.exists(p):
            raise TcmError(f"Modèle introuvable : {p}")
        return read_text(p)

    def poste_template_texts(self, defn, user, pw, srv1, srv2):
        valeurs = {'NNNNN': user, 'PPPPP': pw, 'AAAAA': srv1, 'BBBBB': srv2}

        def remplacer(txt, rx):
            return re.sub(rx, lambda m: valeurs[m.group(0)], txt)
        tous = 'NNNNN|PPPPP|AAAAA|BBBBB'
        if defn['Folder']:
            return remplacer(self.get_template(defn['Template'][0]), 'NNNNN'), remplacer(self.get_template(defn['Template'][1]), tous)
        return remplacer(self.get_template(defn['Template'][0]), tous), None

    @staticmethod
    def old_mac_files(etab_path, mac):
        found = []
        for racine in ext_roots(etab_path):
            for d in liste_dir(racine, dirs=True):
                if not fnmatch.fnmatch(d.name.lower(), 'x*'):
                    continue
                found += [e.path for e in liste_dir(d.path) if fnmatch.fnmatch(e.name.lower(), f"{mac.lower()}-basic*.cfg")]
        return found

    def remove_old_mac_files(self, etab_path, mac):
        removed = []
        for racine in ext_roots(etab_path):
            for d in liste_dir(racine, dirs=True):
                if not fnmatch.fnmatch(d.name.lower(), 'x*'):
                    continue
                for e in liste_dir(d.path):
                    if fnmatch.fnmatch(e.name.lower(), f"{mac.lower()}-basic*.cfg"):
                        os.remove(e.path)
                        removed.append(e.path)
                try:
                    if not os.listdir(d.path):
                        os.rmdir(d.path)
                except OSError:
                    pass
        return removed

    @staticmethod
    def mac_dans_dossier_poste(etab_path, user, new_mac):
        new = norm_mac(new_mac)
        for racine in ext_roots(etab_path):
            for e in liste_dir(os.path.join(racine, f"x{user}")):
                m = re.match(r'^([0-9a-f]{12})-basic', e.name, re.I)
                if m and m.group(1).lower() != new:
                    return m.group(1).lower()
        return None

    def ancien_poste_mac(self, etab_path, user, new_mac):
        u = str(user).strip()
        if not u:
            return None
        e = self.poste_index.get(u)
        if e and e['Mac'] and e['Mac'] != norm_mac(new_mac):
            ville, etab = self.ville_etab_from_path(etab_path)
            if e['Ville'].lower() == ville.lower() and e['Etablissement'].lower() == etab.lower():
                return e['Mac']
        return self.mac_dans_dossier_poste(etab_path, u, new_mac)

    def ancien_poste_files(self, etab_path, old_mac):
        rx = re.compile(f"^{old_mac}(_OLD\\d*)?\\.cfg$", re.I)
        f = [e.path for e in liste_dir(etab_path) if rx.match(e.name)]
        return f + self.old_mac_files(etab_path, old_mac)

    def remove_ancien_poste(self, etab_path, old_mac):
        rx = re.compile(f"^{old_mac}(_OLD\\d*)?\\.cfg$", re.I)
        for e in liste_dir(etab_path):
            if rx.match(e.name):
                os.remove(e.path)
        self.remove_old_mac_files(etab_path, old_mac)
        self.remove_mac_entry(old_mac, False)

    def new_poste_core(self, etab_path, brand, mac, user, pw='', srv1='', srv2='', extra_master='', extra_basic=''):
        mac = norm_mac(mac)
        if not test_mac(mac):
            raise TcmError(f"MAC invalide : '{mac}'.")
        if not test_user(user):
            raise TcmError(f"Numéro de poste invalide : '{user}'.")
        defn = BRANDS.get(brand)
        if not defn:
            raise TcmError(f"Marque inconnue : {brand}")
        os.makedirs(etab_path, exist_ok=True)
        master = os.path.join(etab_path, f"{mac}.cfg")
        master_txt, basic_txt = self.poste_template_texts(defn, user, pw, srv1, srv2)
        if extra_master:
            master_txt = master_txt.rstrip() + "\r\n" + from_widget(extra_master, "\r\n")
        self.remove_old_mac_files(etab_path, mac)
        if defn['Folder']:
            if extra_basic:
                basic_txt = basic_txt.rstrip() + "\r\n" + from_widget(extra_basic, "\r\n")
            racine = ext_root(etab_path)
            if os.path.basename(racine) != 'extensions':
                master_txt = master_txt.replace('extensions/', os.path.basename(racine) + '/')
            ext_dir = os.path.join(racine, f"x{user}")
            basic = os.path.join(ext_dir, f"{mac}-basic.cfg")
            os.makedirs(ext_dir, exist_ok=True)
            write_text(master, master_txt)
            write_text(basic, basic_txt)
            return dict(Mac=mac, Files=[master, basic], Archived=[])
        write_text(master, master_txt)
        return dict(Mac=mac, Files=[master], Archived=[])

    def set_poste_core(self, etab_path, p, new_mac='', new_user='', raw_text='', master_text=''):
        defn, changes = p.defn, []
        if new_user and not test_user(new_user):
            raise TcmError(f"Numéro de poste invalide : '{new_user}'.")
        if master_text and defn['Folder'] and p.master and p.master != p.field_file:
            if not os.path.exists(p.master):
                raise TcmError(f"Fichier maître introuvable : {p.master}")
            old_master = read_text(p.master)
            if master_text != to_widget(old_master):
                self.save_historique(p.master)
                write_text(p.master, from_widget(master_text, eol_of(old_master)))
                changes.append("contenu du fichier maître modifié")
        if raw_text:
            if not os.path.exists(p.field_file):
                raise TcmError(f"Fichier SIP introuvable : {p.field_file}")
            old = read_text(p.field_file)
            if raw_text != to_widget(old):
                self.save_historique(p.field_file)
                write_text(p.field_file, from_widget(raw_text, eol_of(old)))
                changes.append("contenu du fichier SIP modifié")
        if new_user and new_user != p.user:
            changes.append(f"n° poste -> {new_user}")
        if defn['Folder'] and p.ext_dir and new_user and new_user != p.user:
            racine = os.path.dirname(p.ext_dir)
            new_ext = os.path.join(racine, f"x{new_user}")
            if os.path.exists(new_ext):
                raise TcmError(f"Le dossier {os.path.basename(racine)}\\x{new_user} existe déjà.")
            os.rename(p.ext_dir, new_ext)
            m = read_text(p.master)
            self.save_historique(p.master)
            m = re.sub(f"(extensions|Polycom)/x{re.escape(p.user)}(?=[/\"])", lambda mm: f"{mm.group(1)}/x{new_user}", m, flags=re.I)
            write_text(p.master, m)
            p.ext_dir = new_ext
            p.field_file = os.path.join(new_ext, f"{p.mac}-basic.cfg")
            changes.append(f"dossier -> x{new_user}")
        if new_mac:
            new_mac = norm_mac(new_mac)
            if not test_mac(new_mac):
                raise TcmError(f"Nouvelle MAC invalide : '{new_mac}'.")
            if new_mac != p.mac:
                if os.path.exists(os.path.join(etab_path, f"{new_mac}.cfg")):
                    raise TcmError(f"Un poste {new_mac} existe déjà.")
                dossiers = [etab_path] + ([p.ext_dir] if defn['Folder'] and p.ext_dir and os.path.exists(p.ext_dir) else [])
                for d in dossiers:
                    for e in liste_dir(d):
                        if e.name.lower().startswith(p.mac.lower()):
                            nn = re.sub(re.escape(p.mac), new_mac, e.name, flags=re.I)
                            os.rename(e.path, os.path.join(d, nn))
                            changes.append(f"{e.name} -> {nn}")
        return dict(Mac=new_mac if new_mac else p.mac, Changes=changes)

    def deplacer_poste_core(self, p, src, dst):
        """Copie les fichiers du poste dans l'établissement dst puis supprime ceux de src (historique conservé) ; retourne le dossier SIP créé ou None."""
        norm = lambda c: os.path.normcase(os.path.normpath(c))
        if norm(src) == norm(dst):
            raise TcmError("Le poste est déjà dans cet établissement.")
        if not os.path.isdir(dst):
            raise TcmError("Établissement de destination introuvable.")
        rx = re.compile(f"^{re.escape(p.mac)}(-web)?\\.cfg$", re.I)
        plan = [(e.path, os.path.join(dst, e.name)) for e in liste_dir(src) if rx.match(e.name)]
        racine_dst = ext_root(dst)
        dossier_dst = None
        if p.defn['Folder'] and p.ext_dir:
            dossier_dst = os.path.join(racine_dst, f"x{p.user}")
            if any(True for _ in liste_dir(dossier_dst)):
                raise TcmError(f"Le dossier {os.path.basename(racine_dst)}\\x{p.user} existe déjà à destination (un autre poste a ce numéro).")
            plan += [(e.path, os.path.join(dossier_dst, e.name)) for e in liste_dir(p.ext_dir) if e.name.lower().startswith(p.mac.lower())]
        existants = [c for _, c in plan if os.path.exists(c)]
        if existants:
            raise TcmError("Des fichiers existent déjà à destination :\r\n" + "\r\n".join(existants))
        faits = []
        try:
            for source, cible in plan:
                os.makedirs(os.path.dirname(cible), exist_ok=True)
                if p.defn['Folder'] and norm(source) == norm(p.master) and os.path.basename(racine_dst).lower() != 'extensions':
                    write_text(cible, re.sub(r'(extensions|Polycom)/x', os.path.basename(racine_dst) + '/x', read_text(source), flags=re.I))
                else:
                    shutil.copy2(source, cible)
                faits.append(cible)
        except (OSError, TcmError):
            for c in faits:
                try:
                    os.remove(c)
                except OSError:
                    pass
            raise
        for source, _ in plan:
            self.save_historique(source)
            os.remove(source)
        if p.ext_dir and os.path.isdir(p.ext_dir) and not os.listdir(p.ext_dir):
            os.rmdir(p.ext_dir)
        return dossier_dst

    @staticmethod
    def remove_poste_core(p):
        removed = []
        if os.path.exists(p.master):
            os.remove(p.master)
            removed.append(p.master)
        if p.defn and p.defn['Folder'] and p.ext_dir and os.path.exists(p.ext_dir):
            for e in liste_dir(p.ext_dir):
                if e.name.lower().startswith(p.mac.lower()):
                    os.remove(e.path)
                    removed.append(e.path)
            if not os.listdir(p.ext_dir):
                os.rmdir(p.ext_dir)
        return removed


def norm_brand(b):
    bl = b.lower()
    if 'poly' in bl:
        return 'Polycom'
    if 'yea' in bl:
        return 'Yealink'
    if 'fly' in bl:
        return 'FlyingVoice'
    return b


DPI = 96.0
FONTS = {}


def px(n):
    return int(round(n * DPI / 96.0))


def init_gfx(root):
    global DPI
    DPI = root.winfo_fpixels('1i')

    def f(pt, bold=False, family='Segoe UI'):
        return tkfont.Font(root=root, family=family, size=-max(1, round(pt * DPI / 72)), weight='bold' if bold else 'normal')
    FONTS.update(base=f(9.5), bold=f(9.5, True), mono=f(9.5, family='Consolas'), small_bold=f(7, True), title=f(15, True),
                 sub=f(10), head=f(12, True), body=f(10.5), tip=f(10.5, True), about_title=f(14, True), about=f(9),
                 nav_icon=f(18), nav_label=f(13), splash=f(9.5), splash_ver=f(7.5), btn_small=f(8))
    root.option_add('*Font', FONTS['base'])
    root.bind_class('Text', '<Control-a>', lambda e: (e.widget.tag_add('sel', '1.0', 'end-1c'), 'break')[-1])
    root.bind_class('Entry', '<Control-a>', lambda e: (e.widget.selection_range(0, 'end'), 'break')[-1])
    install_entry_undo(root)
    style = ttk.Style(root)
    style.theme_use('clam')
    style.configure('TCombobox', fieldbackground=LIGHT['Input'], background=LIGHT['Button'], foreground=LIGHT['Text'],
                    bordercolor=LIGHT['Border'], arrowcolor=LIGHT['Text'], lightcolor=LIGHT['Input'], darkcolor=LIGHT['Input'])
    style.map('TCombobox', fieldbackground=[('readonly', LIGHT['Input']), ('disabled', LIGHT['FormBg'])],
              foreground=[('disabled', LIGHT['Disabled'])], selectbackground=[('readonly', LIGHT['Input'])],
              selectforeground=[('readonly', LIGHT['Text'])])
    root.option_add('*TCombobox*Listbox.font', FONTS['base'])
    style.configure('Horizontal.TProgressbar', troughcolor=LIGHT['Border'], background=LIGHT['Accent'], bordercolor=LIGHT['Border'])
    style.configure('TNotebook', background=LIGHT['FormBg'])


def chars_for(px_w, font=None):
    font = font or FONTS['base']
    return max(1, int(px(px_w) / max(1, font.measure('0'))))


def center_geometry(parent, w, h):
    parent.update_idletasks()
    x = parent.winfo_rootx() + (parent.winfo_width() - w) // 2
    y = parent.winfo_rooty() + (parent.winfo_height() - h) // 2
    return f"{w}x{h}+{max(0, x)}+{max(0, y)}"


class _RECT(ctypes.Structure):
    _fields_ = [('l', ctypes.c_long), ('t', ctypes.c_long), ('r', ctypes.c_long), ('b', ctypes.c_long)]


def recenter(win, parent):
    """Centre win sur parent en pixels réels de l'écran (Tk se trompe quand les écrans n'ont pas le même DPI)."""
    win.update_idletasks()
    if not parent.winfo_viewable():
        return
    user32 = ctypes.windll.user32
    set_ctx = getattr(user32, 'SetThreadDpiAwarenessContext', None)
    if not set_ctx:
        return
    set_ctx.argtypes, set_ctx.restype = [ctypes.c_void_p], ctypes.c_void_p
    user32.GetAncestor.argtypes, user32.GetAncestor.restype = [ctypes.c_void_p, ctypes.c_uint], ctypes.c_void_p
    user32.GetWindowRect.argtypes = [ctypes.c_void_p, ctypes.POINTER(_RECT)]
    user32.SetWindowPos.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint]
    old = set_ctx(ctypes.c_void_p(-4))
    try:
        hw, hp = user32.GetAncestor(win.winfo_id(), 2), user32.GetAncestor(parent.winfo_id(), 2)
        a, b = _RECT(), _RECT()
        user32.GetWindowRect(hp, ctypes.byref(a))
        user32.GetWindowRect(hw, ctypes.byref(b))
        x = a.l + ((a.r - a.l) - (b.r - b.l)) // 2
        y = a.t + ((a.b - a.t) - (b.b - b.t)) // 2
        user32.SetWindowPos(hw, None, x, y, 0, 0, 0x0001 | 0x0004 | 0x0010)
    finally:
        if old:
            set_ctx(old)


SPLASH = {'w': None}


def masquer_splash():
    """Cache le splash (toujours au premier plan) pour qu'une boîte de dialogue ne s'ouvre pas derrière lui."""
    if SPLASH['w'] is not None:
        try:
            SPLASH['w'].withdraw()
        except tk.TclError:
            SPLASH['w'] = None


def restaurer_splash():
    if SPLASH['w'] is not None:
        try:
            SPLASH['w'].deiconify()
            SPLASH['w'].attributes('-topmost', True)
            SPLASH['w'].update_idletasks()
        except tk.TclError:
            SPLASH['w'] = None


def sans_splash(fn):
    @functools.wraps(fn)
    def enveloppe(*a, **k):
        masquer_splash()
        try:
            return fn(*a, **k)
        finally:
            restaurer_splash()
    return enveloppe


def make_dialog(parent, title, w, h, resizable=False, minsize=None, bg=None):
    masquer_splash()
    d = tk.Toplevel(parent)
    d.bind('<Destroy>', lambda e: restaurer_splash() if e.widget is d else None, add='+')
    d.withdraw()
    d.title(title)
    d.configure(bg=bg or LIGHT['FormBg'])
    d.transient(parent)
    d.geometry(center_geometry(parent, px(w), px(h)))
    d.resizable(resizable, resizable)
    if minsize:
        d.minsize(px(minsize[0]), px(minsize[1]))
    recenter(d, parent)
    d.deiconify()
    d.update_idletasks()
    try:
        d.grab_set()
    except tk.TclError:
        pass
    d.result = None
    return d


_IMAGES_BOUTONS = {}


def rounded_btn_image(widget, w, h, fill, border, bg, r):
    """Image d'un bouton à coins arrondis (remplissage + bordure de 1 px, coins fondus dans `bg`), gardée en cache."""
    cle = (w, h, fill, border, bg, r)
    if cle in _IMAGES_BOUTONS:
        return _IMAGES_BOUTONS[cle]

    def rgb(c):
        return tuple(v // 256 for v in widget.winfo_rgb(c))
    cf, cb, cg = rgb(fill), rgb(border), rgb(bg)
    hf, hb, hg = '#%02x%02x%02x' % cf, '#%02x%02x%02x' % cb, '#%02x%02x%02x' % cg

    def dedans(x, y, ins):
        x0, y0, x1, y1, rr = ins, ins, w - ins, h - ins, max(r - ins, 0)
        if not (x0 <= x <= x1 and y0 <= y <= y1):
            return False
        dx = max(x0 + rr - x, 0, x - (x1 - rr))
        dy = max(y0 + rr - y, 0, y - (y1 - rr))
        return dx * dx + dy * dy <= rr * rr
    sous = ((0.25, 0.25), (0.75, 0.25), (0.75, 0.75), (0.25, 0.75))

    def pixel(x, y):
        ext = sum(dedans(x + sx, y + sy, 0) for sx, sy in sous) / 4
        if ext == 0:
            return hg
        inn = sum(dedans(x + sx, y + sy, 1) for sx, sy in sous) / 4
        c = [cg[i] * (1 - ext) + cb[i] * (ext - inn) + cf[i] * inn for i in range(3)]
        return '#%02x%02x%02x' % tuple(round(v) for v in c)
    milieu = '{' + ' '.join([hb] + [hf] * (w - 2) + [hb]) + '}'
    lignes = []
    for y in range(h):
        if r + 1 <= y < h - r - 1:
            lignes.append(milieu)
            continue
        gauche = [pixel(x, y) for x in range(min(r + 1, w))]
        droite = [pixel(x, y) for x in range(max(w - r - 1, r + 1), w)]
        centre = w - len(gauche) - len(droite)
        fond = hb if y in (0, h - 1) else hf
        lignes.append('{' + ' '.join(gauche + [fond] * centre + droite) + '}')
    img = tk.PhotoImage(master=widget, width=w, height=h)
    img.put(' '.join(lignes))
    _IMAGES_BOUTONS[cle] = img
    return img


class FlatBtn(tk.Button):
    def __init__(self, parent, text, command=None, w=None, h=28, rac=False, font=None):
        self._rac = rac
        p = RAC if rac else LIGHT
        self._c = dict(bg=p['ButtonBg'] if rac else p['Button'], fg=p['Text'], border=p['ButtonBorder'],
                       hover=p['ButtonHover'] if rac else p['Hover'], pressed=p['ButtonPressed'] if rac else p['Pressed'],
                       dbg=p['ButtonDisabledBg'] if rac else p['Button'], dfg=p['ButtonDisabledText'] if rac else p['Disabled'])
        try:
            pbg = parent.cget('bg')
        except tk.TclError:
            pbg = p['FormBg']
        f = font or FONTS['base']
        width = px(w) if w else max(px(40), f.measure(text) + px(24))
        height = px(h)
        self._imgs = {k: rounded_btn_image(parent, width, height, self._c[c], self._c['border'], pbg, px(5))
                      for k, c in (('n', 'bg'), ('h', 'hover'), ('p', 'pressed'), ('d', 'dbg'))}
        self._actif = True
        super().__init__(parent, text=text, command=(lambda: self._actif and command and command()) if command else None, relief='flat', bd=0, bg=pbg, fg=self._c['fg'], font=f,
                         activebackground=pbg, activeforeground=self._c['fg'], disabledforeground=self._c['dfg'],
                         highlightthickness=0, takefocus=0, image=self._imgs['n'], compound='center', width=width, height=height,
                         padx=0, pady=0)
        self.bind('<Enter>', lambda e: self._montrer('h'))
        self.bind('<Leave>', lambda e: self._montrer('n'))
        self.bind('<ButtonPress-1>', lambda e: self._montrer('p'))
        self.bind('<ButtonRelease-1>', lambda e: self._montrer('h'))

    def _montrer(self, etat):
        if self._actif:
            self.configure(image=self._imgs[etat])

    def set_enabled(self, on):
        self._actif = on
        self.configure(image=self._imgs['n' if on else 'd'], fg=self._c['fg'] if on else self._c['dfg'],
                       activeforeground=self._c['fg'] if on else self._c['dfg'])


def install_entry_undo(root):
    piles = {}

    def suivre(e):
        w = e.widget
        etat = piles.setdefault(w, {'dernier': w.get(), 'pile': []})
        cur = w.get()
        if cur != etat['dernier']:
            etat['pile'].append(etat['dernier'])
            del etat['pile'][:-200]
            etat['dernier'] = cur

    def annuler(e):
        w = e.widget
        etat = piles.get(w)
        if etat and etat['pile'] and str(w['state']) == 'normal':
            prev = etat['pile'].pop()
            w.delete(0, 'end')
            w.insert(0, prev)
            etat['dernier'] = prev
        return 'break'

    root.bind_class('Entry', '<FocusIn>', lambda e: piles.__setitem__(e.widget, {'dernier': e.widget.get(), 'pile': []}), add='+')
    root.bind_class('Entry', '<KeyRelease>', suivre, add='+')
    root.bind_class('Entry', '<Control-z>', annuler)


class TextBox(tk.Text):
    def __init__(self, master, on_change=None, **kw):
        super().__init__(master, **kw)
        self.on_change = on_change
        self._mute = 0
        self._orig = f"{self._w}_orig"
        self.tk.call('rename', self._w, self._orig)
        self.tk.createcommand(self._w, self._proxy)

    def _proxy(self, *args):
        try:
            result = self.tk.call((self._orig,) + args)
        except tk.TclError:
            if args[:2] in (('edit', 'undo'), ('edit', 'redo')):
                return ''
            raise
        if args and args[0] in ('insert', 'delete', 'replace') and self.on_change and not self._mute:
            self.on_change()
        return result

    def get_text(self):
        return self.get('1.0', 'end-1c')

    def set_text(self, text, notify=True, keep_caret=False):
        prev = str(self['state'])
        off = len(self.get('1.0', 'insert'))
        self.configure(state='normal')
        self._mute += 1
        try:
            self.delete('1.0', 'end')
            self.insert('1.0', text)
        finally:
            self._mute -= 1
            self.configure(state=prev)
        if keep_caret:
            self.mark_set('insert', f"1.0+{min(off, len(text))}c")
        if notify and self.on_change:
            self.on_change()

    def set_mode(self, mode, bg_input=None):
        bg_input = bg_input or LIGHT['Input']
        if mode == 'normal':
            self.configure(state='normal', bg=bg_input, fg=LIGHT['Text'])
        elif mode == 'readonly':
            self.configure(state='disabled', bg=bg_input, fg=LIGHT['Text'])
        else:
            self.configure(state='disabled', bg=LIGHT['FormBg'], fg=LIGHT['Disabled'])


def make_text_area(parent, on_change=None, wrap='word'):
    frame = tk.Frame(parent, bg=LIGHT['Border'], bd=0)
    inner = tk.Frame(frame, bg=LIGHT['Input'])
    inner.pack(fill='both', expand=True, padx=1, pady=1)
    sb = ttk.Scrollbar(inner, orient='vertical')
    tb = TextBox(inner, on_change=on_change, wrap=wrap, font=FONTS['mono'], relief='flat', bd=0, undo=True, maxundo=200,
                 bg=LIGHT['Input'], fg=LIGHT['Text'], insertbackground=LIGHT['Text'], highlightthickness=0,
                 yscrollcommand=sb.set, padx=px(4), pady=px(2), tabs=(px(32),))
    sb.configure(command=tb.yview)
    sb.pack(side='right', fill='y')
    tb.pack(side='left', fill='both', expand=True)
    return frame, tb


def make_entry(parent, textvariable=None, width_px=110, **kw):
    return tk.Entry(parent, textvariable=textvariable, width=chars_for(width_px), relief='solid', bd=1, bg=LIGHT['Input'],
                    fg=LIGHT['Text'], insertbackground=LIGHT['Text'], disabledbackground=LIGHT['FormBg'],
                    disabledforeground=LIGHT['Disabled'], highlightthickness=0, font=FONTS['base'], **kw)


def make_label(parent, text, bg=None, fg=None, font=None, **kw):
    return tk.Label(parent, text=text, bg=bg or LIGHT['FormBg'], fg=fg or LIGHT['Text'], font=font or FONTS['base'], **kw)


def button_bar(parent, specs, bg=None, pad_right=14):
    bar = tk.Frame(parent, bg=bg or LIGHT['FormBg'], height=px(54))
    bar.pack_propagate(False)
    bar.pack(side='bottom', fill='x')
    boutons = []
    for text, cmd, w in reversed(specs):
        b = FlatBtn(bar, text, cmd, w=w, h=30)
        b.pack(side='right', padx=(px(6), px(pad_right) if not boutons else 0), pady=px(11))
        boutons.append(b)
    return bar, list(reversed(boutons))


def center_on_screen(win, w, h, work_area=None):
    if work_area:
        x0, y0, x1, y1 = work_area
    else:
        x0, y0, x1, y1 = 0, 0, win.winfo_screenwidth(), win.winfo_screenheight()
    win.geometry(f"{w}x{h}+{x0 + ((x1 - x0) - w) // 2}+{y0 + ((y1 - y0) - h) // 2}")


def work_areas():
    areas = []
    try:
        user32 = ctypes.windll.user32

        class RECT(ctypes.Structure):
            _fields_ = [('l', ctypes.c_long), ('t', ctypes.c_long), ('r', ctypes.c_long), ('b', ctypes.c_long)]

        class MONITORINFO(ctypes.Structure):
            _fields_ = [('cbSize', ctypes.c_ulong), ('rcMonitor', RECT), ('rcWork', RECT), ('dwFlags', ctypes.c_ulong)]
        proc_t = ctypes.WINFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(RECT), ctypes.c_double)

        def cb(hmon, hdc, rect, data):
            mi = MONITORINFO()
            mi.cbSize = ctypes.sizeof(MONITORINFO)
            user32.GetMonitorInfoW(ctypes.c_void_p(hmon), ctypes.byref(mi))
            areas.append((mi.rcWork.l, mi.rcWork.t, mi.rcWork.r, mi.rcWork.b, bool(mi.dwFlags & 1)))
            return 1
        user32.EnumDisplayMonitors(None, None, proc_t(cb), 0)
    except (AttributeError, OSError):
        pass
    return areas


class GridTable(tk.Frame):
    """Tableau éditable (ttk.Treeview) : tri par en-tête, édition en place, ligne d'ajout, glisser-déposer."""

    def __init__(self, master, gp, columns, widths, *, name='Grid', new_row=False, on_edit=None, on_header=None,
                 on_double=None, row_height=28, head_height=30, stretch_last=False, drag=None, reorder=False):
        super().__init__(master, bg=gp['bg'])
        self.gp, self.columns, self.new_row = gp, list(columns), new_row
        self.on_edit, self.on_header, self.on_double, self.drag = on_edit, on_header, on_double, drag
        self.reorder, self._hdr_press = reorder, None
        self.rows, self.visible = [], []
        self.sort_col, self.sort_asc = None, True
        self.cur_col = 0
        self.editor = None
        self.read_only = False
        self._press = None
        self._dragging = False
        self._indicator = None
        style = ttk.Style(self)
        sn = f"{name}.Treeview"
        style.configure(sn, background=gp['bg'], fieldbackground=gp['bg'], foreground=gp['fg'], rowheight=px(row_height),
                        bordercolor=gp['line'], lightcolor=gp['line'], darkcolor=gp['line'], font=FONTS['base'], borderwidth=0)
        style.configure(f"{sn}.Heading", background=gp['headbg'], foreground=gp['fg'], relief='flat', font=FONTS['base'],
                        padding=(px(4), max(0, (px(head_height) - px(18)) // 2)), bordercolor=gp['line'])
        style.map(sn, background=[('selected', gp['selbg'])], foreground=[('selected', gp['selfg'])])
        style.map(f"{sn}.Heading", background=[('active', gp['headbg'])])
        self.tree = ttk.Treeview(self, columns=[f"c{i}" for i in range(len(columns))], show='headings', style=sn,
                                 selectmode='extended')
        vs = ttk.Scrollbar(self, orient='vertical', command=self.tree.yview)
        hs = ttk.Scrollbar(self, orient='horizontal', command=self.tree.xview)
        self.tree.configure(yscrollcommand=vs.set, xscrollcommand=hs.set)
        self.tree.grid(row=0, column=0, sticky='nsew')
        vs.grid(row=0, column=1, sticky='ns')
        hs.grid(row=1, column=0, sticky='ew')
        self.grid_rowconfigure(0, weight=1)
        self.grid_columnconfigure(0, weight=1)
        self.headings = {}
        for i, c in enumerate(self.columns):
            self.tree.heading(f"c{i}", text=c, anchor='w', command=lambda i=i: self._header_click(i))
            self.headings[i] = c
            self.tree.column(f"c{i}", width=px(widths[i] if widths else 100), minwidth=px(30), stretch=False, anchor='w')
        if stretch_last:
            self.tree.column(f"c{len(columns) - 1}", stretch=True)
        self.tree.tag_configure('odd', background=gp['alt'])
        self.tree.tag_configure('even', background=gp['bg'])
        self.tree.tag_configure('newrow', foreground=gp.get('muted', gp['fg']))
        self.tree.bind('<Button-1>', self._on_click, add='+')
        self.tree.bind('<Double-1>', self._on_double, add='+')
        self.tree.bind('<F2>', lambda e: self._edit_current(None))
        self.tree.bind('<Key>', self._on_key, add='+')
        self.tree.bind('<Left>', lambda e: self._move_col(-1))
        self.tree.bind('<Right>', lambda e: self._move_col(1))
        self.tree.bind('<B1-Motion>', self._on_motion)
        self.tree.bind('<ButtonRelease-1>', self._on_release, add='+')
        self.tree.bind('<ButtonRelease-1>', self._on_header_release, add='+')
        self.tree.bind('<MouseWheel>', lambda e: self.tree.yview_scroll(-1 * (e.delta // 120), 'units'))

    def set_columns(self, columns, widths=None):
        self.cancel_edit()
        self.columns = list(columns)
        self.sort_col = None
        self.tree.configure(columns=[f"c{i}" for i in range(len(columns))], displaycolumns='#all')
        for i, c in enumerate(self.columns):
            self.tree.heading(f"c{i}", text=c, anchor='w', command=lambda i=i: self._header_click(i))
            self.tree.column(f"c{i}", width=px(widths[i] if widths else 100), minwidth=px(30), stretch=False, anchor='w')
        if self.columns:
            self.tree.column(f"c{len(self.columns) - 1}", stretch=True)

    def sort_by(self, i, asc):
        self.sort_col, self.sort_asc = i, asc
        for k, c in enumerate(self.columns):
            self.tree.heading(f"c{k}", text=c + (('  ▲' if asc else '  ▼') if k == i else ''))

    def display_columns(self):
        d = self.tree['displaycolumns']
        return [f"c{i}" for i in range(len(self.columns))] if d in ('#all', ('#all',), '') else list(d)

    def set_visible_columns(self, idx_list):
        self.tree.configure(displaycolumns=[f"c{i}" for i in idx_list])

    def set_heading(self, i, text):
        self.tree.heading(f"c{i}", text=text)

    def set_width(self, i, w):
        self.tree.column(f"c{i}", width=px(w))

    def autosize(self, minw=70, maxw=260, pad=14, max_rows=500):
        f = FONTS['base']
        for i, c in enumerate(self.columns):
            w = f.measure(c)
            for r in self.rows[:max_rows]:
                w = max(w, f.measure(r[i] if i < len(r) else ''))
            self.tree.column(f"c{i}", width=max(px(minw), min(px(maxw), w + px(pad) + px(8))))

    def set_data(self, rows, flt=None, keep=True):
        self.rows = rows
        self.refresh(flt, keep)

    def refresh(self, flt=None, keep=True):
        self.cancel_edit()
        sel = set(self.selected()) if keep else set()
        cur = self.current() if keep else None
        self.tree.delete(*self.tree.get_children())
        self.visible = [i for i, r in enumerate(self.rows) if flt is None or flt(r)]
        if self.sort_col is not None:
            sc = self.sort_col
            self.visible.sort(key=lambda i: sort_key(self.rows[i][sc]), reverse=not self.sort_asc)
        for pos, i in enumerate(self.visible):
            self.tree.insert('', 'end', iid=str(i), values=self.rows[i], tags=('odd' if pos % 2 else 'even',))
        if self.new_row and not self.read_only:
            self.tree.insert('', 'end', iid='new', values=[''] * len(self.columns), tags=('newrow',))
        keepsel = [str(i) for i in sel if i in set(self.visible)]
        if keepsel:
            self.tree.selection_set(keepsel)
        if cur is not None and str(cur) in self.tree.get_children():
            self.tree.focus(str(cur))

    def update_row(self, i):
        if str(i) in self.tree.get_children():
            self.tree.item(str(i), values=self.rows[i])

    def selected(self):
        return [int(i) for i in self.tree.selection() if i != 'new']

    def current(self):
        f = self.tree.focus()
        return int(f) if f and f != 'new' else None

    def select_only(self, i, focus=True):
        if i is None or str(i) not in self.tree.get_children():
            return
        self.tree.selection_set(str(i))
        if focus:
            self.tree.focus(str(i))
        self.tree.see(str(i))

    def select_first(self):
        if self.visible:
            self.select_only(self.visible[0])

    def _col_index(self, event):
        cid = self.tree.identify_column(event.x)
        if not cid:
            return None
        try:
            dc = self.display_columns()
            name = dc[int(cid[1:]) - 1]
            return int(name[1:])
        except (IndexError, ValueError):
            return None

    def _header_click(self, i):
        if self.on_header:
            self.on_header(i)

    def _on_click(self, e):
        region = self.tree.identify_region(e.x, e.y)
        self._press = None
        if region == 'cell':
            ci = self._col_index(e)
            if ci is not None:
                self.cur_col = ci
            row = self.tree.identify_row(e.y)
            if row and row != 'new':
                self._press = (e.x, e.y, int(row), bool(e.state & 0x0005))
        elif region == 'heading':
            self._hdr_press = (e.x, self._col_index(e)) if self.reorder else None
        else:
            self.cancel_edit()

    def _on_double(self, e):
        if self.tree.identify_region(e.x, e.y) != 'cell':
            return
        row = self.tree.identify_row(e.y)
        if self.on_double:
            if row and row != 'new':
                self.on_double(int(row))
            return
        self._begin_edit(row, self.cur_col, None)

    def _on_key(self, e):
        if e.char and e.char.isprintable() and not (e.state & 0x0004) and not (e.state & 0x20000) and e.keysym not in ('Return', 'Escape', 'Tab'):
            self._edit_current(e.char)
            return 'break'

    def _move_col(self, d):
        dc = [int(c[1:]) for c in self.display_columns()]
        if self.cur_col in dc:
            self.cur_col = dc[max(0, min(len(dc) - 1, dc.index(self.cur_col) + d))]
        return 'break'

    def _edit_current(self, initial):
        f = self.tree.focus()
        if not f:
            sel = self.tree.selection()
            f = sel[0] if sel else ('new' if self.new_row else None)
        if f:
            self._begin_edit(f, self.cur_col, initial)
        return 'break'

    def _begin_edit(self, iid, col, initial):
        if self.read_only or not iid:
            return
        self.cancel_edit()
        self.tree.see(iid)
        self.tree.update_idletasks()
        bbox = self.tree.bbox(iid, f"c{col}")
        if not bbox:
            return
        x, y, w, h = bbox
        old = '' if iid == 'new' else str(self.rows[int(iid)][col])
        var = tk.StringVar(value=old if initial is None else initial)
        ed = tk.Entry(self.tree, textvariable=var, relief='solid', bd=1, bg=LIGHT['Input'], fg=LIGHT['Text'], font=FONTS['base'],
                      highlightthickness=0, insertbackground=LIGHT['Text'])
        ed.place(x=x, y=y, width=w, height=h)
        ed.focus_set()
        ed.icursor('end')
        if initial is None:
            ed.selection_range(0, 'end')
        self.editor = (ed, iid, col, old, var)
        ed.bind('<Return>', lambda e: self._commit_et_aller(1, 0))
        ed.bind('<KP_Enter>', lambda e: self._commit_et_aller(1, 0))
        ed.bind('<Tab>', lambda e: self._commit_et_aller(0, 1))
        ed.bind('<Shift-Tab>', lambda e: self._commit_et_aller(0, -1))
        ed.bind('<ISO_Left_Tab>', lambda e: self._commit_et_aller(0, -1))
        ed.bind('<Escape>', lambda e: self.cancel_edit())
        ed.bind('<FocusOut>', lambda e: self._commit())

    def _commit_et_aller(self, dl, dc):
        """Valide la cellule en cours puis édite la voisine (dl = lignes, dc = colonnes) ; sans voisine, ne fait que valider."""
        if not self.editor:
            return 'break'
        iid, col = self.editor[1], self.editor[2]
        ordre = list(self.tree.get_children())
        cols = [int(c[1:]) for c in self.display_columns()]
        cible = None
        if iid in ordre and iid != 'new':
            pos = ordre.index(iid)
            if dl and 0 <= pos + dl < len(ordre) and ordre[pos + dl] != 'new':
                cible = (ordre[pos + dl], col)
            elif dc and col in cols and 0 <= cols.index(col) + dc < len(cols):
                cible = (iid, cols[cols.index(col) + dc])
        self._commit()
        if cible:
            self.cur_col = cible[1]
            self.select_only(int(cible[0]))
            self._begin_edit(cible[0], cible[1], None)
        return 'break'

    def cancel_edit(self):
        if self.editor:
            ed = self.editor[0]
            self.editor = None
            ed.destroy()
            self.tree.focus_set()

    def _commit(self):
        if not self.editor:
            return
        ed, iid, col, old, var = self.editor
        new = var.get()
        self.editor = None
        ed.destroy()
        self.tree.focus_set()
        if iid == 'new':
            if new == '':
                return
            self.rows.append([''] * len(self.columns))
            idx = len(self.rows) - 1
            self.rows[idx][col] = new
            self.refresh()
            self.select_only(idx)
            if self.on_edit:
                self.on_edit(idx, col, '', new, True)
            return
        idx = int(iid)
        if new != old:
            self.rows[idx][col] = new
            self.update_row(idx)
            if self.on_edit:
                self.on_edit(idx, col, old, new, False)

    def _on_motion(self, e):
        if not self.drag or not self._press:
            return None
        x0, y0, row, modif = self._press
        if self._dragging:
            self._show_indicator(e.y)
            return 'break'
        if modif or (abs(e.x - x0) < px(5) and abs(e.y - y0) < px(5)) or len(self.tree.selection()) != 1:
            return None
        self._dragging = True
        self.tree.configure(cursor='hand2')
        self.drag['start']()
        return 'break'

    def _drop_index(self, y):
        row = self.tree.identify_row(y)
        if row and row != 'new':
            x, ry, w, h = self.tree.bbox(row)
            return int(row) + (1 if y > ry + h / 2 else 0), ry + (h if y > ry + h / 2 else 0)
        last = self.tree.bbox(self.tree.get_children()[-1]) if self.tree.get_children() else None
        return len(self.rows), (last[1] + last[3] if last else 0)

    def _show_indicator(self, y):
        _, ly = self._drop_index(y)
        if not self._indicator:
            self._indicator = tk.Frame(self.tree, bg=self.gp['selbg'], height=2)
        self._indicator.place(x=0, y=max(0, ly - 1), relwidth=1, height=2)

    def _on_header_release(self, e):
        press, self._hdr_press = self._hdr_press, None
        if not press or abs(e.x - press[0]) < px(6) or press[1] is None:
            return
        dst = self._col_index(e)
        if dst is None or dst == press[1]:
            return
        order = self.display_columns()
        src_name, dst_name = f"c{press[1]}", f"c{dst}"
        order.remove(src_name)
        order.insert(order.index(dst_name) + (1 if e.x > press[0] else 0), src_name)
        self.tree.configure(displaycolumns=order)

    def _on_release(self, e):
        if not self._dragging:
            return
        self._dragging = False
        self.tree.configure(cursor='')
        if self._indicator:
            self._indicator.destroy()
            self._indicator = None
        src = self._press[2] if self._press else None
        self._press = None
        if src is not None:
            dst, _ = self._drop_index(e.y)
            self.drag['drop'](src, dst)


AIDE_POSTES = [
    ('title', "Gestion des postes\n"),
    ('sub', "Mode d'emploi rapide\n\n\n"),
    ('body', "Ce logiciel gère les fichiers de configuration des téléphones IP\n(Polycom, Yealink, FlyingVoice) sur le partage réseau des postes.\n\n\n"),
    ('head', "1.  Trouver un poste  (3 façons)\n\n"),
    ('tip', "Façon A - par la liste\n"),
    ('body', "     1.  Choisis la VILLE (1er menu déroulant). La liste vient de Villes.json\n          (menu Fichier -> Villes... pour ajouter / retirer une ville).\n     2.  Choisis l'ÉTABLISSEMENT (2e menu déroulant).\n     3.  Tape le NUMÉRO DE POSTE ou la MAC, puis appuie sur Entrée\n          (ou clique « Rechercher »).\n\n     Le poste s'affiche et les cases se remplissent toutes seules.\n\n"),
    ('tip', "Façon B - par le fichier\n"),
    ('body', "     1.  Barre d'outils  ->  « Ouvrir... ».\n     2.  Choisis le fichier du poste dans le bon dossier :\n              -  le fichier de la MAC   (ex. 0004f2aabbcc.cfg)\n              -  ou le fichier ...-basic.cfg\n\n     Le logiciel retrouve le poste et remplit les cases tout seul.\n\n     Par défaut, « Ouvrir... » repart du dernier dossier ouvert (mémorisé\n     d'un lancement à l'autre) — désactivable dans le menu Fichier\n     (« Se souvenir du dernier dossier », s'applique aussi à l'onglet\n     Raccourci).\n\n"),
    ('tip', "Façon C - recherche rapide (loupe)\n"),
    ('body', "     1.  Clique la loupe 🔍 en haut à droite.\n     2.  Tape un NUMÉRO DE POSTE ou une MAC (2 caractères minimum, début ou milieu du numéro)\n          — une liste live apparaît en dessous, à chaque caractère\n          tapé. Si les deux matchent, les résultats sont affichés en\n          2 groupes séparés (« — Postes — » / « — MAC — »).\n     3.  Clique un résultat (ou Entrée) pour y aller directement.\n\n     N° de poste : tous les brands SI Poste_Index.json est à jour\n     (menu Édition > Reconstruire les index) ; sinon Polycom seulement\n     (leur n° est dans le nom du dossier, donc instantané même sans\n     index) -- pour Yealink/FlyingVoice sans index à jour, utilise la\n     Façon A à la place. MAC : tous les brands (index dédié).\n\n     Grisée si Plan_numerotation.json ET\n     Poste_Index.json sont tous absents/invalides — voir sections 9\n     et 10 ci-dessous.\n\n\n"),
    ('head', "2.  Modifier un poste\n\n"),
    ('body', "     1.  Trouve le poste (une des 3 façons ci-dessus).\n     2.  Change ce que tu veux dans les cases :\n              -  MAC Address      (l'adresse du téléphone)\n              -  Numéro de poste\n              -  SIP Secret       (le mot de passe)\n              -  IP serveur PBX   (toujours 10.x.x.x)\n     3.  Clique « Enregistrer ».\n          (l'ancienne version est gardée dans l'historique -- voir la section 11)\n\n"),
    ('tipwarn', "     Téléphone remplacé (brisé) ?\n"),
    ('body', "     Mets simplement la NOUVELLE MAC dans la case MAC Address et\n     Enregistre. Le logiciel renomme tout seul tous les fichiers du\n     poste (.cfg, -basic, -web, -phone).\n\n"),
    ('tipwarn', "     Changements non enregistrés ?\n"),
    ('body', "     Si tu quittes le logiciel, charges / ouvres / crées un autre\n     poste ou changes de ville / établissement sans avoir enregistré,\n     une question te le rappelle :\n          -  Oui      ->  enregistre, puis continue (si l'enregistrement\n                         échoue, rien ne se passe et tu ne perds rien).\n          -  Non      ->  continue sans enregistrer.\n          -  Annuler  ->  ne fait rien, tu restes sur le poste.\n     Changer d'onglet ne pose PAS la question.\n\n"),
    ('tipwarn', "     Polycom : Version et Casque\n"),
    ('body', "     -  « Version » : choisit la version du logiciel du téléphone\n          parmi celles du dossier des modèles (celui de l'établissement, ou le\n          dossier central pour les postes de MRC dont le chemin commence par\n          ../../../modeles) — met à jour le fichier maître tout seul.\n     -  « Casque » : Aucun / CS540 / Poly SAVI 8440 / Poly SAVI 8245.\n          Ajoute (ou retire) tout seul les lignes du casque à la fin du\n          fichier SIP (-basic.cfg). Changer de casque remplace les\n          lignes de l'ancien ; « Aucun » les retire toutes.\n     Rien n'est écrit sur le disque avant « Enregistrer ».\n\n\n"),
    ('head', "3.  Le fichier complet (2e ligne, sonnerie, volume, etc.)\n\n"),
    ('body', "     Sous les cases, une grande boîte montre le contenu COMPLET du\n     fichier du poste — pas juste les 4 cases ci-dessus. Elle sert pour\n     tout ce que les cases ne couvrent pas : 2e ligne SIP, sonnerie\n     personnalisée, volume, ou n'importe quelle autre clé.\n\n     -  Change une case  ->  la boîte se met à jour toute seule.\n     -  Modifie la boîte directement (ajoute/change une ligne)  ->\n          les cases se mettent à jour toutes seules si la clé y correspond.\n     -  Un voyant sous la boîte indique « ✓ Syntaxe OK » ou\n          « ✗ ... » si le contenu est mal formé (guillemet manquant,\n          balise cassée, etc.) — Enregistrer demande confirmation\n          si ça reste rouge.\n\n     Attention : ce voyant vérifie seulement que le fichier est bien\n     FORMÉ, pas que les clés tapées sont de vrais paramètres reconnus\n     par le téléphone.\n\n\n"),
    ('head', "4.  Vérifications automatiques\n\n"),
    ('body', "     -  Une case devient ROUGE quand la valeur est invalide.\n     -  MAC : 12 caractères (0-9 et a-f). Les « : » et « - » sont tolérés.\n     -  IP serveur PBX : forme 10.x.x.x (chaque nombre entre 0 et 255).\n\n     Tant qu'une case est rouge, l'enregistrement est refusé.\n\n\n"),
    ('head', "5.  Créer un poste\n\n"),
    ('body', "     1.  Choisis la ville et l'établissement.\n     2.  Barre d'outils  ->  « Créer un poste... ».\n     3.  Choisis la marque, puis remplis MAC / n° / SIP Secret / IP PBX.\n\n"),
    ('tipwarn', "     Poste déjà existant (recréation) ?\n"),
    ('body', "     Le nouveau fichier repart du modèle standard, qui ne connaît pas\n     tes ajouts (2e ligne, sonnerie...). Si le programme en détecte,\n     une fenêtre te les montre AVANT d'écrire quoi que ce soit — tu\n     peux les garder, les modifier, ou Annuler pour ne rien changer.\n     L'ancien fichier est remplacé (après confirmation) et les anciens fichiers de même MAC dans extensions\\x***** sont supprimés (les fichiers d'une autre MAC sont gardés ; un dossier x***** vide est effacé).\n\n"),
    ('tipwarn', "     Même numéro, nouvelle MAC ?\n"),
    ('body', "     Si le numéro de poste existe déjà avec une autre MAC dans le même\n     établissement (téléphone changé), l'ancienne MAC est supprimée : ses\n     fichiers (.cfg et -basic) et son entrée d'index. L'ancienne MAC vient de l'index, ou à défaut du dossier extensions\\x<poste>. Une fenêtre liste tout\n     ce qui sera supprimé et demande confirmation avant d'écrire.\n\n"),
    ('tipwarn', "     Numéro hors plage ?\n"),
    ('body', "     Si Plan_numerotation.json existe, le numéro de poste est comparé à\n     la plage prévue pour cet établissement. S'il n'appartient à AUCUNE\n     plage, ou à la plage d'un AUTRE établissement, un avertissement\n     s'affiche avant la création — tu peux continuer quand même si le\n     plan est simplement incomplet/périmé.\n\n\n"),
    ('head', "6.  Créer plusieurs postes (import CSV)\n\n"),
    ('body', "     1.  Menu Édition  ->  « Importer un CSV (création en lot)... ».\n     2.  Choisis ton fichier CSV.\n     3.  Une fenêtre d'aperçu montre TOUS les postes à créer.\n          Vérifie la liste, puis clique « Créer ».\n\n\n"),
    ('head', "7.  Supprimer un poste\n\n"),
    ('body', "     1.  Trouve le poste.\n     2.  Barre d'outils  ->  « Supprimer... », puis confirme.\n\n\n"),
    ('head', "8.  Exporter les fichiers d'un poste\n\n"),
    ('body', "     1.  Trouve le poste.\n     2.  Barre d'outils (ou menu Édition)  ->  « Exporter... ».\n     3.  Choisis un dossier de destination.\n\n     Copie le fichier maître (<MAC>.cfg) et, si c'est un Polycom, le\n     fichier SIP (<MAC>-basic.cfg) aussi. Rien n'est déplacé ni modifié\n     dans le dossier réseau — c'est une copie.\n\n\n"),
    ('head', "8.1  Redémarrer un poste Polycom\n\n"),
    ('body', "     1.  Charge un poste Polycom (le bouton « 🔁 Redémarrer » apparaît\n          dans la barre d'outils seulement pour un Polycom).\n     2.  Clique-le et confirme.\n     3.  Tape le mot de passe root du PBX (demandé à chaque fois, jamais\n          gardé nulle part).\n\n     Le logiciel se connecte en SSH à l'IP du PBX du poste, lance\n     « asterisk -rx \"sip notify polycom-check-cfg <poste>\" » puis se\n     déconnecte. Le résultat s'affiche sous le bouton : en vert si c'est\n     ok, en rouge si le mot de passe est incorrect ou si le PBX est\n     injoignable. Demande le client OpenSSH de Windows (ssh.exe).\n\n\n"),
    ('head', "8.2  Déplacer un poste vers un autre établissement\n\n"),
    ('body', "     1.  Charge le poste.\n     2.  Dans le groupe « ☎ Poste », change « Ville » et « Établissement »\n          (les deux menus du bas, pas ceux de « 🔍 Recherche »).\n     3.  « Enregistrer » et confirme.\n\n     Les fichiers du poste (<MAC>.cfg, -web.cfg, dossier x*****) sont copiés\n     dans le nouvel établissement puis retirés de l'ancien (une copie\n     reste dans l'historique), et les index sont mis à jour. L'IP serveur\n     PBX du poste n'est pas modifiée : change-la au besoin. Refusé si le\n     poste ou son dossier x***** existe déjà à destination.\n\n\n"),
    ('head', "8.3  Copier un champ\n\n"),
    ('body', "     Le bouton 📋 à droite du numéro de poste, de la MAC, du SIP Secret et\n     de l'IP serveur PBX copie le contenu du champ dans le presse-papiers\n     (✔ confirme la copie).\n\n\n"),
    ('head', "8.4  Rafraîchir et ouvrir l'emplacement\n\n"),
    ('body', "     -  « ↻ Rafraîchir » : relit le poste chargé depuis le disque (et recharge\n         le plan et l'index des postes). Sans poste chargé, recharge les villes.\n         Les autres onglets (Plan numéros, Index, Firmware, Historique) ont\n         le leur ; celui de Raccourci relit le fichier ouvert.\n     -  « 📁 Ouvrir l'emplacement » (au-dessus du fichier maître) : ouvre l'Explorateur sur le fichier du poste.\n     -  « 📄 Emplacement du basic » (Polycom seulement, au-dessus du fichier SIP) : ouvre l'Explorateur sur le\n         fichier <MAC>-basic.cfg du poste.\n     -  « ✖ Fermer » : vide le poste ET le raccourci (rappelle d'enregistrer\n         s'il y a des modifications).\n\n\n"),
    ('head', "8.5  Changer seulement le n° de poste\n\n"),
    ('body', "     Quand tu changes SEULEMENT le n° de poste d'un Polycom (MAC et\n     emplacement inchangés, IP du PBX valide), une case apparaît sous les\n     champs : « Redémarrer le téléphone (ancien n° de poste ...) après\n     l'enregistrement ». Cochée (par défaut), le téléphone est redémarré via\n     le PBX sur l'ANCIEN n° de poste dès que l'enregistrement est fait, pour\n     qu'il relise sa configuration (mot de passe du PBX demandé, comme 8.1).\n\n\n"),
    ('head', "8.6  Trouver un poste libre\n\n"),
    ('body', "     1.  Bouton « 🔎 Poste libre... » (cadre Recherche) ou menu Édition  ->\n          « Trouver un poste libre... ». La plage de la ville / établissement\n          choisi est proposée en premier.\n     2.  Choisis la plage et, au besoin, le n° de départ.\n     3.  « Chercher le suivant libre » (mot de passe root du PBX).\n\n     Les numéros présents dans l'index des postes ou dans un dossier x*****\n     de la ville sont écartés. Les autres sont vérifiés sur le PBX de la\n     plage : « sip show peers », puis « sip show peer <n°> load »,\n     « queue show <n°> » et « dialplan show <n°>@from-internal »\n     (ring groups, misc applications, features, etc.). Reclique le même bouton pour le libre suivant ;\n     « 📋 Copier » copie le numéro. Un clic sur l'IP du PBX\n     ouvre sa page des extensions. Si le PBX ne répond pas clairement,\n     aucun numéro n'est annoncé libre. Non vérifiées : les extensions\n     PJSIP sans entrée au plan de composition.\n\n\n"),
    ('head', "9.  Plan de numérotation (pour la recherche rapide)\n\n"),
    ('body', f"     Le fichier Plan_numerotation.json (dossier config, à côté de {SCRIPT_NAME}) dit\n     quelle plage de numéros appartient à quelle ville/établissement —\n     c'est ce qui alimente la loupe (Façon C, section 1) et l'avertissement\n     à la création d'un poste (section 5). Menu Édition :\n\n"),
    ('body', "     -  « Régénérer le plan de numérotation (XLSX/CSV)... »\n          Choisis un fichier Excel ou CSV à jour. Le logiciel devine\n          les colonnes (Zone/Ville/Site/Début/Fin) tout seul et te\n          montre son choix AVANT d'écrire quoi que ce soit — tu\n          confirmes (Oui) ou tu annules (Non), rien n'est perdu.\n          Marche même sans Excel installé (essaie LibreOffice, puis\n          une lecture directe du fichier en dernier recours).\n\n     -  « Modifier Plan_numerotation.json (texte)... »\n          Ouvre le fichier dans le bloc-notes pour une retouche à la\n          main (ex. corriger une ville mal orthographiée).\n\n     -  « Recharger le plan de numérotation »\n          Relit le fichier sans redémarrer — à utiliser après une\n          modification manuelle.\n\n\n"),
    ('head', "10.  Index Poste (pour la recherche rapide)\n\n"),
    ('body', f"     Poste_Index.json (dossier config, à côté de {SCRIPT_NAME})\n     dit quelle MAC et quel n° de poste (vide s'il est inconnu) se trouvent\n     dans quel établissement — permet à la recherche (Façon A et\n     la loupe) de sauter directement au bon fichier au lieu de lire\n     le contenu de CHAQUE .cfg de l'établissement un par un (lent sur\n     un gros établissement / réseau lent, surtout si le poste\n     cherché n'existe pas). Contrairement au plan de numérotation,\n     il se met à jour TOUT SEUL à chaque Enregistrer /\n     Créer / Supprimer / import CSV, pas besoin d'y toucher.\n\n     -  « Reconstruire l'index des postes... » (menu Édition)\n          Le refait à zéro en scannant les villes de Villes.json. Demande une fois le mot de passe root des PBX (le même pour tous) puis lit « sip show peers » sur chaque PBX inventorié : l'IP de chaque téléphone est ajoutée à l'index (colonne « IP Téléphone », lien dans l'onglet Poste : https:// pour Polycom, http:// pour Yealink et FlyingVoice). Mot de passe vide = IP non lues (anciennes conservées). Quand tu ouvres un poste, l'IP de son téléphone est aussi rafraîchie (« sip show peer »), le mot de passe étant gardé 2 minutes après sa dernière utilisation puis redemandé (ou menu Édition > Oublier le mot de passe des PBX). À utiliser au\n          tout premier lancement, ou si des fichiers ont été touchés\n          en dehors de ce logiciel -- sans un index Poste à jour,\n          chercher un poste qui n'existe pas reste lent (un bouton\n          Annuler apparaît alors après un moment). Une fenêtre montre\n          la progression (peut prendre un moment avec des milliers\n          de postes).\n\n     -  Index automatique (serveur)\n          TCM_Index.pyw ou TCM_Index.ps1 refait les index sans fenêtre,\n          pour le Planificateur de tâches (2 fois par jour). Il ne lit\n          pas les IP (les connues sont gardées) et n'écrit rien si une\n          ville est inaccessible, si une lecture échoue ou si le nombre\n          de postes chute. Avant d'écrire, il copie l'ancien index dans\n          backup\\Index ; les copies sont gardées 30 jours. Voir\n          README-TCM.txt.\n\n     Les onglets Plan numéros ET Index Poste affichent\n     leur contenu sous forme de TABLE (une ligne par plage / par\n     poste) : clic sur un en-tête pour trier, « 🔎 Filtre » pour ne\n     garder que les lignes contenant un texte, taper directement dans\n     une cellule (ou F2) pour corriger une valeur, clic droit sur une\n     ligne pour la supprimer, et la ligne vide du bas pour en ajouter\n     une. **Double-clic sur une ligne d'Index Poste** :\n     bascule direct vers l'onglet Postes avec le poste chargé (comme\n     une recherche manuelle) -- pas d'effet sur l'onglet Plan numéros.\n     « 💾 Sauvegarder » réécrit le fichier JSON à partir de la table\n     (Ville / Établissement redeviennent l'arbre du plan) et recharge\n     ce que le logiciel a en mémoire ; « ↻ Rafraîchir » relit le\n     disque. « 📄 Texte » / « 📄 CSV » exportent la table telle\n     qu'affichée (tri et filtre inclus), et « 📝 Éditer » ouvre le JSON brut\n     dans le Bloc-notes s'il faut y toucher à la main.\n\n\n"),
    ('body', "     Adresses IP du PBX : colonne « ip » du plan (modifiable dans l'onglet\n     Plan numéros), avec PBX_IP.json (dossier config) en repli pour les\n     établissements absents du plan. Une IP par ville/établissement, affichée dans la recherche rapide et dans\n     l'onglet Plan numéros, et préremplie à la création d'un poste.\n     Menu Édition -> « Générer PBX_IP.json depuis les postes... » : lit\n     l'IP serveur d'un échantillon de postes de chaque établissement,\n     montre ce qui sera ajouté (et les écarts, sans y toucher), puis\n     écrit après confirmation. Une IP déjà saisie n'est jamais écrasée.\n\n\n"),
    ('body', "     Variantes de dossiers reconnues : le dossier des extensions peut\n     s'appeler « extensions » ou « Polycom » (selon l'établissement), et un\n     Polycom peut aussi garder ses champs dans <MAC>-web.cfg, à côté du\n     fichier maître, sans dossier x*****.\n\n\n"),
    ('body', "     Les adresses IP du PBX sont cliquables : dans les onglets Plan\n     numéros et Index Poste (colonne IP), et le libellé « IP\n     serveur PBX » de l'onglet Postes. Un clic ouvre http://<IP> dans le\n     navigateur ; dans l'Index Poste et l'onglet Postes, la page FreePBX de l'extension\n     (/admin/config.php?display=extensions&extdisplay=<n° de poste>).\n\n"),
    ('body', "     Menu Édition -> « Appliquer l'IP du plan aux postes de\n     l'établissement... » : pour l'établissement choisi dans l'onglet\n     Postes, compare l'IP serveur de chaque poste à l'IP du plan (ou de\n     PBX_IP.json), montre combien diffèrent, puis, après confirmation,\n     remplace seulement cette IP. Chaque fichier modifié est d'abord\n     copié dans l'historique. Changer l'IP dans le plan ne modifie JAMAIS\n     les postes tout seul.\n\n\n"),
    ('head', "11.  Historique et restauration\n\n"),
    ('body', f"     Chaque fois qu'un fichier est écrasé (« Enregistrer » d'un poste,\n     « Sauvegarder » dans Raccourci), l'ancienne version est copiée dans\n     le dossier Historique (à côté de {SCRIPT_NAME}), classée comme les\n     villes. Les fichiers .bak ne sont plus créés. Ceux qui existent déjà se déplacent\n     dans l'historique, une seule fois : menu Édition ->\n     « 📥 Migrer les anciens .bak vers l'historique... ».\n\n"),
    ('tipwarn', "     Restaurer une ancienne version\n"),
    ('body', "     -  Poste : menu Édition -> « 🕘 Historique du poste / restaurer... »\n     -  Raccourci : menu Raccourci -> « 🕘 Historique / restaurer... »\n     Choisis la date dans la liste, regarde l'aperçu à droite, puis clique\n     « Restaurer ». La version actuelle est sauvegardée juste avant : tu\n     peux donc revenir en arrière si ce n'était pas la bonne. Le fichier\n     restauré s'ouvre ensuite tout seul dans le bon onglet (Postes ou\n     Raccourci).\n\n"),
    ('tipwarn', "     Durée de conservation\n"),
    ('body', "     7 jours par défaut. Pour la changer : menu Fichier ->\n     « 🕘 Durée de l'historique (jours)... » (entre 1 et 365, commune à\n     tous les utilisateurs : fichier Historique.json du dossier config). Les versions plus vieilles sont supprimées au\n     démarrage, SAUF la plus récente de chaque fichier, toujours gardée.\n\n\n"),
    ('head', "12.  Onglet Historique\n\n"),
    ('body', "     Liste les versions de l'historique (fichier, n° de poste, serveur, date,\n     taille, statut, dossier). Tri par clic sur un en-tête, « 🔎 Filtre » pour\n     chercher (ex. un n° de poste ou une IP de serveur).\n     Le n° de poste et le serveur sont lus dans le contenu de CHAQUE version :\n     ils restent vides quand le fichier n'en contient pas (ex. le fichier maître\n     Polycom n'a pas de serveur). Pour un fichier Raccourci (.xml), le n° vient\n     de l'index des postes.\n\n     -  « ↻ Rafraîchir » : relit l'historique.\n     -  « ☑ Périmés » : sélectionne les versions plus vieilles que la durée\n          de conservation (la plus récente de chaque fichier est exclue).\n     -  « 🗑 Supprimer » : supprime les lignes sélectionnées (confirmation,\n          puis une barre de progression).\n     -  « ↩ Restaurer » : remet UNE version à son emplacement d'origine\n          (la version actuelle est sauvegardée avant), puis ouvre le\n          fichier dans l'onglet Postes ou Raccourci.\n     -  « 📥 Migrer les .bak » : cherche les anciens fichiers .bak dans toutes\n          les villes et les déplace dans l'historique (une seule fois ; la\n          recherche peut être longue, un bouton Annuler est offert).\n\n\n"),
    ('head', "13.  Onglet Firmware\n\n"),
    ('body', f"     Montre, en arborescence, le contenu du dossier central des modèles\n     ({MODELES_DIR}) : les versions (6.4.7, etc.),\n     leurs sous-dossiers et leurs fichiers, avec le nombre de fichiers et la\n     taille de chaque dossier. Lecture seule.\n\n     -  « ↻ Rafraîchir » : relit le dossier (barre de progression).\n     -  « ⊞ Tout ouvrir » / « ⊟ Tout fermer » : déplie ou replie l'arbre.\n     -  « 🔎 Filtre » : garde seulement les fichiers qui contiennent le texte\n          (ex. 6.4.7 ou 8440) et déplie les branches.\n     -  « 📄 CSV » : exporte la liste affichée.\n\n\n"),
    ('head', "14.  Thème (apparence)\n\n"),
    ('body', "     Retiré pour l'instant (toujours en Clair) — sera remis plus tard.\n\n\n"),
    ('head', "15.  Mise à jour\n\n"),
    ('body', "     TCM vérifie seul, au démarrage puis toutes les 6 heures, la version publiée sur\n     GitHub et sur \\\\10.220.32.4\\tftp\\TelConfigManager (TCM.ps1.version). Si une version plus récente existe,\n     le texte de la barre d'état devient rouge et une fenêtre propose de l'installer ;\n     cliquer sur le texte rouge la propose de nouveau. L'installation met à jour les\n     4 versions (PowerShell, Python, mobiles) d'un coup, garde l'ancienne dans Archives\n     puis redémarre TCM.\n     TCM regarde GitHub (release TCM) et télécharge TCM.zip ; une mise à jour\n     installée depuis un TCM mobile local met aussi le partage à jour. Si GitHub est\n     injoignable, une copie locale lit le partage. Update.py n'est plus utilisé.\n     Menu Aide > « Vérifier les mises à jour... » : lance la vérification tout de suite.\n\n\n"),
    ('head', "16.  Quitter et redémarrer\n\n"),
    ('body', "     « ✕ Quitter  F12 » (en-tête) ferme TCM. « ↻ Redémarrer » le ferme puis le relance avec les mêmes\n     réglages (utile après une mise à jour ou un changement de configuration). Les deux proposent\n     d'abord d'enregistrer les modifications non enregistrées ; « Annuler » ne ferme rien."),
]

AIDE_RAC = [
    ('title', "Raccourci\n"),
    ('sub', "Éditeur d'annuaire XML - mode d'emploi\n\n\n"),
    ('body', "Ce logiciel ouvre, modifie et enregistre le fichier d'annuaire XML\ndes téléphones, sous forme de tableau facile à éditer.\n\n\n"),
    ('head', "1.  Ouvrir un fichier\n\n"),
    ('body', "     -  « Ouvrir » (ou touche F9) : ouvre un fichier XML existant.\n     -  « Nouveau » : repart d'un tableau vide.\n     -  « ↻ Rafraîchir » : relit le fichier ouvert depuis le disque.\n     -  « 🗑 Suppr. fichier » : supprime le fichier raccourci COMPLET (confirmation ;\n         copie gardée dans l'historique) et vide le tableau.\n     -  « Import CSV » : construit le tableau à partir d'un fichier CSV.\n     -  « Import multi » : écrit les raccourcis de PLUSIEURS postes d'un coup\n         (voir 1.1).\n\n"),
    ('head', "1.1  CSV multi-postes\n\n"),
    ('body', "     Fichier CSV, séparateur « ; », première ligne = en-têtes. La colonne\n     « poste » (n° de poste) est obligatoire ; les autres sont facultatives : fn, ln, ct, rt,\n     ol, ad, ar, bw, bb. Une ligne = un raccourci ; toutes les lignes d'un\n     même poste forment son raccourci. « sd » est numéroté tout seul.\n     Exemple :\n         poste;fn;ln;ct\n         49621;Jean;Tremblay;49621\n         49621;Marie;Roy;49622\n         49622;Jean;Tremblay;49621\n     (Une colonne « mac » à la place de « poste » est aussi acceptée.)\n     Chaque poste doit être dans l'index des postes ; le fichier\n     <MAC>-directory.xml s'écrit dans le dossier du poste (son x*****, sinon\n     l'établissement). Un aperçu indique les fichiers nouveaux, ceux qui\n     seront REMPLACÉS (l'ancienne version va dans l'historique) et les postes\n     ignorés ; rien n'est écrit avant ta confirmation.\n     Chaque « Import CSV » (Postes, Raccourci) propose d'abord d'enregistrer un\n     fichier modèle à remplir.\n\n\n"),
    ('head', "2.  Modifier le tableau\n\n"),
    ('body', "     -  Clique dans une cellule pour changer sa valeur directement.\n     -  Ctrl+Z pendant la saisie : annule le texte de la cellule ; sinon :\n          annule la dernière action (une cellule saisie à la fois).\n     -  Ctrl+C : copie la ou les lignes choisies, sans les colonnes vides.\n     -  « Insérer » : ajoute une ligne.  « Dupliquer » : copie la ligne.\n     -  « Supprimer » (ou touche Suppr) : efface la/les ligne(s) choisie(s).\n     -  Glisse une ligne avec la souris pour la déplacer dans le tableau.\n     -  « Annuler » (ou Ctrl+Z) : revient en arrière.\n     -  Les boutons COLONNES (enfoncé = colonne visible) affichent / masquent des colonnes.\n\n\n"),
    ('head', "3.  Outils\n\n"),
    ('body', "     -  « Config SD » : outil de configuration de la colonne SD.\n     -  « BW = 1 » / « BW = 0 » : met la colonne BW à 1 ou 0 pour TOUTES\n         les lignes.\n     -  « Sél. = 1 » / « Sél. = 0 » : idem, mais seulement pour les lignes\n         sélectionnées.\n\n\n"),
    ('head', "4.  Enregistrer\n\n"),
    ('body', "     -  « Sauvegarder » : écrit le fichier XML. L'ancienne version est\n         gardée dans l'historique (plus de fichier .bak).\n     -  « Export CSV » : enregistre le tableau au format CSV.\n     -  « 🔁 Redémarrer » (OUTILS) : redémarre le téléphone dont la MAC est\n         affichée, via le PBX (comme dans l'onglet Poste, section 8.1 ;\n         le n° de poste et l'IP du PBX viennent des index).\n     -  « Sauvegarder » s'ouvre dans le dossier du poste chargé (onglet Poste).\n     -  « 🕘 Historique / restaurer... » (menu Raccourci) : liste les\n         versions du fichier ouvert, avec aperçu, et remet l'ancienne que\n         tu choisis (la version actuelle est sauvegardée avant). Durée de\n         conservation : menu Fichier -> « Durée de l'historique ».\n\n"),
    ('tipdanger', "     Changements non enregistrés ?\n"),
    ('body', "     Si tu quittes le logiciel, fais « Nouveau » / « Ouvrir », ou charges\n     un autre poste dans l'onglet Postes (ce qui charge aussi son\n     raccourci) sans avoir sauvegardé, une question te le rappelle :\n     Oui = sauvegarder puis continuer, Non = continuer sans\n     sauvegarder, Annuler = rester. Changer d'onglet ne la pose PAS.\n\n\n"),
    ('head', "5.  Apparence (thème)\n\n"),
    ('body', "     Retiré pour l'instant (toujours en Clair) — sera remis plus tard.\n\n\n"),
    ('tip', "Raccourcis clavier\n"),
    ('body', "     F9 = Ouvrir     F12 = Quitter     Suppr = Supprimer     Ctrl+Z = Annuler     Ctrl+C = Copier"),
]


def help_text_widget(parent, tokens, bg, fg, muted, warn):
    wrap = tk.Frame(parent, bg=bg)
    sb = ttk.Scrollbar(wrap, orient='vertical')
    t = tk.Text(wrap, wrap='word', bg=bg, fg=fg, relief='flat', bd=0, highlightthickness=0, cursor='arrow',
                padx=px(20), pady=px(18), yscrollcommand=sb.set, takefocus=0)
    sb.configure(command=t.yview)
    sb.pack(side='right', fill='y')
    t.pack(side='left', fill='both', expand=True)
    t.tag_configure('title', font=FONTS['title'], foreground=fg)
    t.tag_configure('sub', font=FONTS['sub'], foreground=muted)
    t.tag_configure('head', font=FONTS['head'], foreground=fg)
    t.tag_configure('body', font=FONTS['body'], foreground=fg)
    t.tag_configure('tip', font=FONTS['tip'], foreground=fg)
    t.tag_configure('tipwarn', font=FONTS['tip'], foreground=warn)
    t.tag_configure('tipdanger', font=FONTS['tip'], foreground=warn)
    for tag, txt in tokens:
        t.insert('end', txt, tag)
    t.configure(state='disabled')
    t.bind('<MouseWheel>', lambda e: t.yview_scroll(-1 * (e.delta // 120) * 3, 'units'))
    return wrap


class Popup:
    """Fenêtre de progression (marquee) ou d'annulation, centrée sur la fenêtre principale."""

    def __init__(self, app, title, text, cancel=False):
        self.app, self.cancelled, self.closed = app, False, False
        h = 112 if cancel else 90
        self.win = tk.Toplevel(app.root)
        self.win.title(title)
        self.win.configure(bg=LIGHT['FormBg'])
        self.win.transient(app.root)
        self.win.resizable(False, False)
        self.win.geometry(center_geometry(app.root, px(380), px(h)))
        self.win.protocol('WM_DELETE_WINDOW', self._cancel if cancel else (lambda: None))
        self.label = tk.Label(self.win, text=text, bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], justify='left', anchor='nw',
                              wraplength=px(348))
        self.label.place(x=px(16), y=px(14), width=px(348), height=px(46 if cancel else 36))
        if cancel:
            FlatBtn(self.win, "✖ Annuler", self._cancel, w=100, h=28).place(x=px(140), y=px(68))
        else:
            self.bar = ttk.Progressbar(self.win, mode='indeterminate', style='Horizontal.TProgressbar')
            self.bar.place(x=px(16), y=px(54), width=px(348), height=px(18))
            self.bar.start(30)
        self.win.update_idletasks()
        try:
            self.win.grab_set()
        except tk.TclError:
            pass
        recenter(self.win, app.root)
        self.win.update()

    def _cancel(self):
        self.cancelled = True

    def set_text(self, text):
        if not self.closed:
            self.label.configure(text=text.replace('\r\n', '\n'))
            recenter(self.win, self.app.root)

    def pump(self):
        if not self.closed:
            self.win.update()

    def set_progress(self, valeur, maximum, text=None):
        if self.closed or not hasattr(self, 'bar'):
            return
        maximum = max(1, maximum)
        if str(self.bar['mode']) != 'determinate':
            self.bar.stop()
            self.bar.configure(mode='determinate')
        self.bar.configure(maximum=maximum, value=min(valeur, maximum))
        if text:
            self.set_text(text)
        self.pump()

    def close(self):
        if self.closed:
            return
        self.closed = True
        try:
            self.win.grab_release()
        except tk.TclError:
            pass
        self.win.destroy()
        self.app.root.focus_force()


class App:
    def __init__(self, args):
        self.args = args
        try:
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("Readger.TCM")
        except (AttributeError, OSError):
            pass
        try:
            ctypes.windll.user32.SetProcessDPIAware()
        except (AttributeError, OSError):
            pass
        self.root = tk.Tk()
        self.root.withdraw()
        init_gfx(self.root)
        data_root = mobile_verifier_tftp(self.root, args.dataroot or MOBILE_DATAROOT)
        self.d = Data(data_root, args.base or DEFAULT_BASE)
        self.root.report_callback_exception = self._erreur_callback
        self.d.log("Démarrage du script")
        self.d.log_ouverture()
        self.confirmation_faite = False
        self.qs_items = []
        self.tab_refreshers = {}
        self.splash = self.show_splash()
        self.d.log("Fin Show-SplashScreen -- debut Build-TabbedForm")
        self.build_hub()
        self.d.log("Fin Build-TabbedForm -- fermeture du splash, affichage de la fenetre")
        self.close_splash()
        self.d.log("Demarrage termine -- Application.Run")
        self.root.deiconify()
        self.root.lift()
        UPDATER.start(self)
        if not self.poste.cb_v['values']:
            self.root.after(100, lambda: self.msg("Aucune ville dans la liste (menu Fichier > Villes...).", APPNAME, 'warning'))

    def show_splash(self):
        w = tk.Toplevel(self.root)
        w.overrideredirect(True)
        w.attributes('-topmost', True)
        w.configure(bg='#202020')
        center_on_screen(w, px(360), px(120))
        tk.Label(w, text=f"{APPNAME}\nChargement...", bg='#202020', fg='#ffffff', font=FONTS['splash']).place(x=px(16), y=px(14), width=px(328), height=px(46))
        bar = ttk.Progressbar(w, mode='indeterminate', style='Horizontal.TProgressbar')
        bar.place(x=px(16), y=px(74), width=px(328), height=px(18))
        bar.start(30)
        tk.Label(w, text=f"v{VERSION} {STAGE} Python Mobile", bg='#202020', fg='#9ca3af', font=FONTS['splash_ver']).place(x=px(16), y=px(96), width=px(328), height=px(16))
        w.update()
        SPLASH['w'] = w
        return w, bar

    def close_splash(self):
        w, bar = self.splash
        SPLASH['w'] = None
        bar.stop()
        bar.configure(mode='determinate', maximum=100, value=0)
        for i in range(1, 21):
            bar['value'] = min(100, i * 5)
            w.update()
            time.sleep(0.05)
        w.destroy()

    def _erreur_callback(self, exc, val, tb):
        trace = "".join(traceback.format_exception(exc, val, tb))
        self.d.log("ERREUR Tk : " + trace.replace("\n", " | "))
        self.d.log_erreur("Erreur interface (Tk)", trace)

    @sans_splash
    def msg(self, text, title=None, icon='info'):
        fn = {'info': messagebox.showinfo, 'warning': messagebox.showwarning, 'error': messagebox.showerror}[icon]
        fn(title or APPNAME, str(text).replace('\r\n', '\n'), parent=self.root)

    @sans_splash
    def ask_yes_no(self, text, title, icon='warning', default_no=False):
        return messagebox.askyesno(title, str(text).replace('\r\n', '\n'), icon=icon, default='no' if default_no else 'yes', parent=self.root)

    @sans_splash
    def ask_yes_no_cancel(self, text, title, icon='warning'):
        return messagebox.askyesnocancel(title, str(text).replace('\r\n', '\n'), icon=icon, parent=self.root)

    def popup(self, title, text, cancel=False):
        return Popup(self, title, text, cancel)

    def select_folder(self, titre, initial=None):
        kw = dict(parent=self.root, title=titre, mustexist=False)
        if initial and os.path.exists(initial):
            kw['initialdir'] = initial
        r = filedialog.askdirectory(**kw)
        return os.path.normpath(r) if r else None

    def build_hub(self):
        d, root = self.d, self.root
        root.title(f"{APPNAME} {VERSION} {STAGE} Mobile {ORG}")
        root.configure(bg=LIGHT['FormBg'])
        ico = SCRIPT_DIR / 'telm.ico'
        if ico.exists():
            try:
                root.iconbitmap(default=str(ico))
                root.iconbitmap(str(ico))
                data = ico.read_bytes()
                nb = int.from_bytes(data[4:6], 'little')
                self._icons = []
                for k in range(nb):
                    sz, off = int.from_bytes(data[14 + 16 * k:18 + 16 * k], 'little'), int.from_bytes(data[18 + 16 * k:22 + 16 * k], 'little')
                    self._icons.append(tk.PhotoImage(data=base64.b64encode(data[off:off + sz])))
                root.iconphoto(True, *self._icons)
            except (tk.TclError, OSError):
                pass
        w, h = px(1330), px(640)
        root.minsize(w, h)
        areas = work_areas()
        idx = self.args.ecran
        area = areas[idx - 1][:4] if 1 <= idx <= len(areas) else next((a[:4] for a in areas if a[4]), None)
        center_on_screen(root, w, h, area)
        root.state('zoomed')
        root.protocol('WM_DELETE_WINDOW', self.on_close)
        d.log("Build-TabbedForm : debut Load-Prefs")
        d.load_prefs()
        d.log(f"Build-TabbedForm : debut Load-Sources (source de donnees : {d.data_root})")
        d.load_sources()
        d.load_villes_config()
        d.load_plan()
        d.load_poste_index()
        d.clear_historique()
        d.log("Build-TabbedForm : fin des chargements -- debut Build-MainForm (onglet Postes)")
        d.theme_pref = 'Light'
        self.var_remember = tk.BooleanVar(value=d.remember_open_dir)

        self.header = tk.Frame(root, bg=LIGHT['HeaderBg'], height=px(50))
        self.header.pack_propagate(False)
        tk.Frame(self.header, bg=LIGHT['HeaderBorder'], height=1).pack(side='bottom', fill='x')
        self.header.pack(side='top', fill='x')
        self.lbl_count = tk.Label(self.header, text="Aucun poste chargé", bg=LIGHT['HeaderBg'], fg=LIGHT['Text'], font=FONTS['base'])
        self.lbl_count.pack(side='left', padx=px(14))
        self.btn_restart = FlatBtn(self.header, "↻ Redémarrer", lambda: self.on_close(restart=True), w=124, h=28)
        self.btn_restart.pack(side='right', padx=(px(8), px(12)), pady=px(10))
        self.btn_quit = FlatBtn(self.header, "✕ Quitter  F12", self.root_close, w=124, h=28)
        self.btn_quit.pack(side='right', padx=(px(8), 0), pady=px(10))
        self.btn_qsearch = LoupeBtn(self.header, self.toggle_quick_search)
        self.btn_qsearch.pack(side='right', padx=(px(6), 0), pady=px(10))
        self.qs_tip = Tooltip(self.btn_qsearch, '')
        self.var_qs = tk.StringVar()
        self.txt_qsearch = make_entry(self.header, self.var_qs, 220)
        Tooltip(self.txt_qsearch, "N° de poste (Polycom) ou MAC (tous brands)")
        self.var_qs.trace_add('write', lambda *a: self.update_quick_search_list())
        self.txt_qsearch.bind('<Escape>', lambda e: (self.hide_quick_search(), 'break')[-1])
        self.txt_qsearch.bind('<Down>', self._qs_focus_list)
        self.txt_qsearch.bind('<Return>', lambda e: (self.do_quick_jump(), 'break')[-1])
        self.lst_qsearch = tk.Listbox(root, height=6, activestyle='none', bg=LIGHT['Grid'], fg=LIGHT['Text'], font=FONTS['base'],
                                      relief='solid', bd=1, exportselection=False, selectbackground=LIGHT['Accent'], selectforeground='#ffffff')
        self.lst_qsearch.bind('<Return>', lambda e: (self.do_quick_jump(), 'break')[-1])
        self.lst_qsearch.bind('<Escape>', lambda e: (self.hide_quick_search(), 'break')[-1])
        self.lst_qsearch.bind('<Double-Button-1>', lambda e: self.do_quick_jump())
        root.bind_all('<ButtonPress-1>', self._qs_click_outside, add='+')
        self.header.bind('<Configure>', lambda e: self.position_quick_search_list() if self.lst_qsearch.winfo_ismapped() else None)

        body = tk.Frame(root, bg=LIGHT['FormBg'])
        body.pack(side='top', fill='both', expand=True)
        self.nav = tk.Frame(body, bg=LIGHT['ToolbarBg'], width=px(190))
        self.nav.pack(side='left', fill='y')
        self.nav.pack_propagate(False)
        self.stack = tk.Frame(body, bg=LIGHT['FormBg'])
        self.stack.pack(side='left', fill='both', expand=True)
        self.stack.grid_rowconfigure(0, weight=1)
        self.stack.grid_columnconfigure(0, weight=1)
        self.pages = {}
        self.nav_items = {}
        for key, texte, icone in (('edit', "Postes", "📞"), ('rac', "Raccourci", "📇"), ('plan', "Plan numéros", "🔢"),
                                  ('poste', "Index Poste", "＃"), ('historique', "Historique", "🕘"), ('firmware', "Firmware", "📦")):
            page = tk.Frame(self.stack, bg=LIGHT['FormBg'])
            page.grid(row=0, column=0, sticky='nsew')
            self.pages[key] = page
            self._nav_item(key, texte, icone)

        self.poste = PostePage(self, self.pages['edit'])
        d.log("Build-TabbedForm : fin Build-MainForm")
        d.log("Build-TabbedForm : debut Build-RacMainForm (onglet Raccourci, construit meme cache)")
        self.rac = RacPage(self, self.pages['rac'])
        self.rac.import_prefs()
        d.log("Build-TabbedForm : fin Build-RacMainForm")
        d.log("Build-TabbedForm : debut onglet Plan numeros")
        self.json_plan = JsonTablePage(self, self.pages['plan'], d.plan_file, lambda: (d.load_plan(), self.update_qsearch_availability()))
        d.log("Build-TabbedForm : debut onglet Index Poste")
        self.json_poste = JsonTablePage(self, self.pages['poste'], d.poste_file, lambda: (d.load_poste_index(), self.update_qsearch_availability()),
                                        lambda v: self.poste.goto_depuis_index(v.get('Ville', ''), v.get('Etablissement', ''), v.get('Poste') or v.get('Mac', '')))
        d.log("Build-TabbedForm : debut onglet Historique")
        self.historique = HistoriquePage(self, self.pages['historique'])
        d.log("Build-TabbedForm : debut onglet Firmware")
        self.firmware = FirmwarePage(self, self.pages['firmware'])
        d.log("Build-TabbedForm : fin des onglets JSON")
        self.tab_refreshers = {'plan': self.json_plan.recharger_si_change,
                               'poste': self.json_poste.recharger_si_change, 'historique': self.historique.recharger_si_change,
                               'firmware': self.firmware.recharger_si_change}
        self.build_menu()
        self.update_qsearch_availability()
        self.poste.load_villes()
        self.poste.clear_fields()
        self.poste.set_status("Choisis une ville, un établissement, puis cherche un poste — ou Ouvrir un fichier.")
        self.rac.set_controls_enabled(False)
        self.select_page('edit')
        root.bind('<F12>', lambda e: self.root_close())
        root.bind('<F1>', lambda e: self.show_combined_help())
        root.bind('<F9>', lambda e: self.rac.ouvrir() if self.current_page == 'rac' else None)

    def _nav_item(self, key, texte, icone):
        row = tk.Frame(self.nav, bg=LIGHT['ToolbarBg'], height=px(46), cursor='hand2')
        row.pack(fill='x')
        row.pack_propagate(False)
        bar = tk.Frame(row, bg=LIGHT['ToolbarBg'], width=3)
        bar.pack(side='left', fill='y')
        ic = tk.Label(row, text=icone, font=FONTS['nav_icon'], bg=LIGHT['ToolbarBg'], fg=LIGHT['Text'], width=2)
        ic.pack(side='left', padx=(px(3), 0))
        lb = tk.Label(row, text=texte, font=FONTS['nav_label'], bg=LIGHT['ToolbarBg'], fg=LIGHT['Text'], anchor='w')
        lb.pack(side='left', fill='x', expand=True, padx=(px(4), 0))
        for w in (row, ic, lb, bar):
            w.bind('<Button-1>', lambda e, k=key: self.select_page(k))
        self.nav_items[key] = (row, bar, ic, lb)

    def select_page(self, key):
        self.current_page = key
        self.pages[key].tkraise()
        for k, (row, bar, ic, lb) in self.nav_items.items():
            actif = k == key
            bg = LIGHT['Hover'] if actif else LIGHT['ToolbarBg']
            for w in (row, ic, lb):
                w.configure(bg=bg)
            bar.configure(bg=LIGHT['Accent'] if actif else bg)
        if key in self.tab_refreshers:
            self.tab_refreshers[key]()

    def build_menu(self):
        root, d = self.root, self.d
        mb = tk.Menu(root, tearoff=0)

        def sub(label):
            m = tk.Menu(mb, tearoff=0, font=FONTS['base'])
            mb.add_cascade(label=label, menu=m)
            return m

        def cmd(menu, label, fn, page=None):
            menu.add_command(label=label, command=(lambda: (self.select_page(page), fn())) if page else fn)
        m = sub("Fichier")
        cmd(m, "📂 Ouvrir...", self.ouvrir_selon_onglet)
        m.add_separator()
        m.add_checkbutton(label="Se souvenir du dernier dossier (Ouvrir...)", variable=self.var_remember, command=self.toggle_remember_dir)
        cmd(m, "🕘 Durée de l'historique (jours)...", self.set_historique_jours)
        m.add_separator()
        cmd(m, "🌐 Villes...", self.invoke_villes_dialog)
        m.add_separator()
        cmd(m, "✕ Quitter  F12", self.root_close)
        p = self.poste
        m = sub("Édition")
        cmd(m, "💾 Enregistrer les modifications", p.do_save, 'edit')
        m.add_separator()
        cmd(m, "➕ Créer un poste...", p.do_create, 'edit')
        cmd(m, "🔎 Trouver un poste libre...", self.trouver_poste_libre, 'edit')
        cmd(m, "🗑 Supprimer le poste...", p.do_delete, 'edit')
        cmd(m, "📤 Exporter le poste...", p.do_export, 'edit')
        m.add_separator()
        cmd(m, "📋 Importer un CSV (création en lot)...", p.do_import_csv, 'edit')
        m.add_separator()
        cmd(m, "🔄 Régénérer le plan de numérotation (XLSX/CSV)... (Développement en cours)", lambda: None, 'edit')
        cmd(m, "📝 Modifier Plan_numerotation.json (texte)...", self.modifier_plan_texte, 'edit')
        cmd(m, "🔄 Recharger le plan de numérotation", self.recharger_plan, 'edit')
        m.add_separator()
        cmd(m, "🗂 Reconstruire l'index des postes...", self.build_indexes, 'edit')
        cmd(m, "🔑 Oublier le mot de passe des PBX", self.oublier_mdp_pbx, 'edit')
        cmd(m, "🌐 Générer PBX_IP.json depuis les postes...", self.maj_pbx_ip, 'edit')
        cmd(m, "🌐 Appliquer l'IP du plan aux postes de l'établissement...", self.appliquer_ip_plan, 'edit')
        cmd(m, "🕘 Historique du poste / restaurer...", self.historique_poste, 'edit')
        cmd(m, "📥 Migrer les anciens .bak vers l'historique...", self.migrer_bak, 'edit')
        r = self.rac
        m = sub("Raccourci")
        cmd(m, "🆕 Nouveau", r.nouveau, 'rac')
        cmd(m, "💾 Sauvegarder...", r.sauvegarder, 'rac')
        m.add_separator()
        cmd(m, "📥 Importer CSV...", r.import_csv, 'rac')
        cmd(m, "📤 Exporter le fichier...", r.exporter_fichier, 'rac')
        cmd(m, "📤 Exporter CSV...", r.export_csv, 'rac')
        m.add_separator()
        cmd(m, "➕ Insérer", r.inserer, 'rac')
        cmd(m, "📑 Dupliquer", r.dupliquer, 'rac')
        cmd(m, "🗑 Supprimer  Suppr", r.supprimer, 'rac')
        m.add_separator()
        cmd(m, "↩ Annuler  Ctrl+Z", r.undo, 'rac')
        cmd(m, "🕘 Historique / restaurer...", self.historique_rac, 'rac')
        m.add_separator()
        cmd(m, "⚙ Config SD", r.config_sd, 'rac')
        m.add_separator()
        cmd(m, "BW = 1 (toutes les lignes)", lambda: r.set_bw("1", False), 'rac')
        cmd(m, "BW = 0 (toutes les lignes)", lambda: r.set_bw("0", False), 'rac')
        cmd(m, "BW = 1 (lignes sélectionnées)", lambda: r.set_bw("1", True), 'rac')
        cmd(m, "BW = 0 (lignes sélectionnées)", lambda: r.set_bw("0", True), 'rac')
        m = sub("Aide")
        cmd(m, "❓ Mode d'emploi  F1", self.show_combined_help)
        cmd(m, "❓ Mode d'emploi -- Postes...", lambda: self.show_help(AIDE_POSTES, "Mode d'emploi", LIGHT, 700, 600))
        cmd(m, "❓ Mode d'emploi -- Raccourci...", lambda: self.show_help(AIDE_RAC, "Mode d'emploi", None, 720, 600))
        m.add_separator()
        cmd(m, "🔄 Vérifier les mises à jour...", UPDATER.check_now)
        cmd(m, "📋 Voir les logs...", self.show_logs)
        cmd(m, "ℹ️ À propos...", self.show_about)
        root.configure(menu=mb)

    def ouvrir_selon_onglet(self):
        if self.current_page == 'edit':
            self.poste.do_open()
        elif self.current_page == 'rac':
            self.rac.ouvrir()
        else:
            self.msg("Choisis d'abord l'onglet Postes ou Raccourci.", "Ouvrir", 'warning')

    def toggle_remember_dir(self):
        self.d.remember_open_dir = bool(self.var_remember.get())
        self.d.save_prefs()

    def modifier_plan_texte(self):
        if self.d.plan_file.exists():
            subprocess.Popen(['notepad.exe', str(self.d.plan_file)])
        else:
            self.msg(f"Fichier introuvable :\r\n{self.d.plan_file}", "Modifier le plan", 'warning')

    def recharger_plan(self):
        self.d.load_plan()
        self.update_qsearch_availability()
        self.poste.set_status(f"Plan de numérotation rechargé : {len(self.d.plan)} plage(s).")

    def show_logs(self):
        try:
            self.d.log_net_dir.mkdir(parents=True, exist_ok=True)
            os.startfile(str(self.d.log_net_dir))
        except OSError as e:
            self.msg(f"Impossible d'ouvrir le dossier des logs :\r\n{e}", "Logs", 'error')

    def root_close(self):
        self.on_close()

    def on_close(self, restart=False):
        self.d.log("Redémarrage demandé" if restart else "Fermeture demandée (on_close)")
        if not self.confirm_save_before("redémarrer" if restart else "quitter", poste=True, rac=True):
            return
        self.rac.modified = False
        if restart:
            restart_process()
        self.root.destroy()

    def confirm_save_before(self, action, poste=False, rac=False):
        if self.confirmation_faite:
            return True
        poste_mod = poste and self.poste.is_modified()
        rac_mod = rac and self.rac.modified
        if not (poste_mod or rac_mod):
            return True
        quoi = (["le poste"] if poste_mod else []) + (["le fichier raccourci"] if rac_mod else [])
        rep = self.ask_yes_no_cancel(f"Des modifications ne sont pas enregistrées ({' et '.join(quoi)}).\r\n\r\nLes enregistrer avant de {action} ?",
                                     "Modifications non enregistrées")
        if rep is None:
            return False
        if rep is False:
            return True
        if rac_mod:
            self.rac.sauvegarder()
            if self.rac.modified:
                return False
        if poste_mod:
            self.poste.do_save()
            if self.poste.is_modified():
                return False
        return True

    mdp_pbx = None
    mdp_pbx_t = 0.0

    def obtenir_mdp_pbx(self, insister=False):
        """Mot de passe root des PBX, gardé DELAI_MDP_PBX secondes ('' = refusé, ne plus redemander sauf si insister)."""
        if self.mdp_pbx is not None and time.monotonic() - self.mdp_pbx_t > DELAI_MDP_PBX:
            self.mdp_pbx = None
        if self.mdp_pbx is None or (insister and not self.mdp_pbx):
            r = self.input_form(f"Mot de passe root des PBX (gardé {DELAI_MDP_PBX // 60} min)", [dict(Name='mdp', Label="Mot de passe", Value="", Secret=True)], 380)
            self.mdp_pbx, self.mdp_pbx_t = (r['mdp'] if r else ''), time.monotonic()
        if self.mdp_pbx:
            self.mdp_pbx_t = time.monotonic()
        return self.mdp_pbx

    def oublier_mdp_pbx(self):
        self.mdp_pbx = None

    def redemarrer_telephone(self, ip, poste, afficher):
        if not self.ask_yes_no(f"Redémarrer le poste {poste} via le PBX {ip} ?", "Redémarrer", default_no=True):
            return
        mdp = self.obtenir_mdp_pbx(insister=True)
        if not mdp:
            return
        self.root.configure(cursor='watch')
        self.root.update_idletasks()
        try:
            code, sortie = redemarrer_poste_ssh(ip, poste, mdp)
        except FileNotFoundError:
            code, sortie = -2, ""
        except subprocess.TimeoutExpired:
            code, sortie = -1, "Délai dépassé."
        finally:
            self.root.configure(cursor='')
        self.d.log_action("Redémarrer", f"poste {poste} via {ip} : {'ok' if code == 0 else 'échec'}")
        if code != 0 and message_echec_ssh(sortie) == "Mot de passe incorrect":
            self.mdp_pbx = None
        if code == 0:
            afficher(f"✔ Redémarrage du poste {poste} demandé", True)
        elif code == -2:
            afficher("✖ ssh.exe introuvable. Installer (PowerShell admin) : " + CMD_INSTALL_SSH, False, 30000)
        else:
            afficher("✖ " + message_echec_ssh(sortie), False)

    def input_form(self, title, fields, width=380):
        n = len(fields)
        y_end = 15 + 34 * n
        dlg = make_dialog(self.root, title, width, y_end + 54)
        entries = {}
        y = 15
        for fld in fields:
            tk.Label(dlg, text=fld['Label'], bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], anchor='w').place(x=px(12), y=px(y + 3), width=px(140))
            e = make_entry(dlg, None, width - 190, show='•' if fld.get('Secret') else '')
            e.insert(0, str(fld.get('Value', '')))
            e.place(x=px(160), y=px(y), width=px(width - 190), height=px(24))
            entries[fld['Name']] = e
            y += 34

        def ok():
            dlg.result = {k: v.get().strip() for k, v in entries.items()}
            dlg.destroy()
        FlatBtn(dlg, "✔ OK", ok, w=80, h=28).place(x=px(width - 190), y=px(y + 8))
        FlatBtn(dlg, "✖ Annuler", dlg.destroy, w=80, h=28).place(x=px(width - 100), y=px(y + 8))
        dlg.bind('<Return>', lambda e: ok())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        first = next(iter(entries.values()))
        first.focus_set()
        dlg.wait_window()
        return dlg.result

    def trouver_poste_libre(self):
        d, titre = self.d, "Trouver un poste libre"
        if not d.plan:
            self.msg("Aucune plage dans le plan de numérotation (Plan_numerotation.json).", titre, 'warning')
            return
        ville, etab = self.poste.cb_v.get().lower(), (self.poste.selected_etab() or '').lower()

        def rang(e):
            if e['Ville'].lower() != ville:
                return 2
            return 0 if e['Etablissement'].lower() == etab else 1
        plages = sorted(d.plan, key=rang)
        libelles = [f"{format_ville_etab(e['Ville'], e['Etablissement'])} : {e['Debut']}-{e['Fin']}" + (f" — {e['Desc']}" if e['Desc'] else '') for e in plages]
        dlg = make_dialog(self.root, titre, 620, 220)
        make_label(dlg, "Plage du plan :").place(x=px(12), y=px(18))
        cb = ttk.Combobox(dlg, state='readonly', values=libelles, font=FONTS['base'])
        cb.place(x=px(130), y=px(16), width=px(478), height=px(26))
        cb.current(0)
        make_label(dlg, "À partir du n° :").place(x=px(12), y=px(56))
        var_depart = tk.StringVar(value=str(plages[0]['Debut']))
        make_entry(dlg, var_depart, 110).place(x=px(130), y=px(54), width=px(110), height=px(24))
        resultat = make_label(dlg, "", anchor='nw', justify='left', wraplength=px(590))
        resultat.place(x=px(12), y=px(90), width=px(596), height=px(66))
        trouve = {'n': ''}
        make_label(dlg, "PBX :").place(x=px(265), y=px(56))
        police = tkfont.Font(font=FONTS['base'])
        police.configure(underline=True)
        lien = tk.Label(dlg, bg=LIGHT['FormBg'], font=police, anchor='w')
        lien.police = police
        lien.place(x=px(315), y=px(54), width=px(160), height=px(24))
        lien.bind('<Button-1>', lambda e: ouvrir_pbx_web(pbx_de(plages[cb.current()]), extensions=True))

        def pbx_de(plage):
            return plage['Ip'] or d.get_pbx_ip(plage['Ville'], plage['Etablissement'])

        def montrer_pbx():
            ip = pbx_de(plages[cb.current()])
            ok = test_pbx_ip(ip)
            lien.configure(text=ip if ok else "—", fg=LIGHT['Accent'] if ok else LIGHT['Text'], cursor='hand2' if ok else '')

        def afficher(texte, couleur=None):
            resultat.configure(text=texte, fg=couleur or LIGHT['Text'])

        def plage_changee(e=None):
            montrer_pbx()
            var_depart.set(str(plages[cb.current()]['Debut']))
            trouve['n'] = ''
            btn_copier.set_enabled(False)
            afficher("")

        def chercher():
            trouve['n'] = ''
            btn_copier.set_enabled(False)
            plage, depart = plages[cb.current()], var_depart.get().strip()
            if depart and not test_user(depart):
                afficher("✖ Le n° de départ doit contenir seulement des chiffres.", '#c62828')
                return
            pbx = pbx_de(plage)
            if not test_pbx_ip(pbx):
                afficher("✖ Aucune IP de PBX valide pour cette plage (plan ou PBX_IP.json).", '#c62828')
                return
            mdp = self.obtenir_mdp_pbx(insister=True)
            dlg.grab_set()
            if not mdp:
                return
            afficher("")
            prog = self.popup(titre, "Lecture de l'inventaire...", cancel=True)

            def attendre(fn, *args):
                res = []

                def tache():
                    try:
                        res.append((fn(*args), None))
                    except Exception as e:
                        res.append((None, e))
                fil = threading.Thread(target=tache, daemon=True)
                fil.start()
                while fil.is_alive():
                    prog.pump()
                    time.sleep(0.05)
                if res[0][1]:
                    raise res[0][1]
                return res[0][0]
            numero, occupes, erreur = '', [], ''
            try:
                candidats = attendre(d.postes_hors_inventaire, plage, int(depart or plage['Debut']))
                prog.set_text(f"PBX {pbx} : sip show peers...")
                peers = attendre(lire_peers_pbx, pbx, mdp) if candidats else set()
                for n in (n for n in candidats if n not in peers):
                    if prog.cancelled:
                        break
                    prog.set_text(f"PBX {pbx} : vérification du {n} (peer, queue, plan de composition)...")
                    etat = attendre(etat_poste_pbx, pbx, n, mdp)
                    if prog.cancelled:
                        break
                    if etat == 'libre':
                        numero = n
                        break
                    occupes.append(f"{n} ({etat})")
            except FileNotFoundError:
                erreur = "ssh.exe introuvable. Installer (PowerShell admin) : " + CMD_INSTALL_SSH
            except subprocess.TimeoutExpired:
                erreur = "PBX injoignable (délai dépassé)."
            except (TcmError, OSError) as e:
                erreur = str(e)
            finally:
                annule = prog.cancelled
                prog.close()
                dlg.grab_set()
            ecartes = f"\nÉcartés par le PBX : {', '.join(occupes[-8:])}" if occupes else ""
            if erreur:
                if erreur == "Mot de passe incorrect":
                    self.mdp_pbx = None
                afficher(f"✖ {erreur}", '#c62828')
            elif numero:
                trouve['n'] = numero
                btn_copier.set_enabled(True)
                var_depart.set(str(int(numero) + 1))
                afficher(f"✔ Poste libre : {numero}  (PBX {pbx} : ni peer, ni queue, ni plan de composition){ecartes}", '#1a7f37')
                d.log_action(titre, f"{numero} via {pbx}")
            elif annule:
                afficher("Recherche annulée." + ecartes)
            else:
                afficher("Aucun poste libre trouvé jusqu'à la fin de la plage." + ecartes, '#c62828')

        def copier():
            if trouve['n'] and copier_presse_papiers(trouve['n']):
                afficher(f"✔ Poste {trouve['n']} copié dans le presse-papiers.", '#1a7f37')
        _, boutons = button_bar(dlg, [("🔎 Chercher le suivant libre", chercher, 200), ("📋 Copier", copier, 100), ("✖ Fermer", dlg.destroy, 100)], pad_right=12)
        btn_copier = boutons[1]
        btn_copier.set_enabled(False)
        montrer_pbx()
        cb.bind('<<ComboboxSelected>>', plage_changee)
        dlg.bind('<Return>', lambda e: chercher())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()

    def export_fichiers(self, fichiers, titre):
        existants = [f for f in fichiers if f and os.path.exists(f)]
        if not existants:
            self.msg("Rien à exporter.", titre, 'warning')
            return
        dossier = self.select_folder("Choisis le dossier de destination.")
        if not dossier:
            return
        collisions = [f for f in existants if os.path.exists(os.path.join(dossier, os.path.basename(f)))]
        if collisions:
            noms = "\r\n".join(os.path.basename(f) for f in collisions)
            if not self.ask_yes_no(f"Ces fichiers existent déjà dans le dossier choisi et seront ÉCRASÉS :\r\n{noms}\r\n\r\nContinuer ?", titre, default_no=True):
                return
        copies = []
        for src in existants:
            try:
                dest = os.path.join(dossier, os.path.basename(src))
                shutil.copy2(src, dest)
                copies.append(os.path.basename(dest))
            except OSError:
                pass
        if not copies:
            self.msg("Échec de l'export -- aucun fichier copié.", titre, 'error')
            return
        self.msg(f"Exporté vers :\r\n{dossier}\r\n\r\n" + "\r\n".join(copies), titre)

    def show_about(self):
        dlg = make_dialog(self.root, "À propos", 640, 260)
        lignes = [("Téléphone Configuration Manager  CISSSBSL / DRI", True, 14), ("Gestion des postes + Raccourci - Python", False, 9), ("", False, 4),
                  (f"Version : {VERSION}", False, 9), (f"Créé par : {AUTHOR}", False, 9), (f"Organisation : {ORG}", False, 9),
                  ("Contact : simon.roy6@sante.quebec", False, 9)]
        y = 18
        for i, (t, b, s) in enumerate(lignes):
            hh = s + 12
            if t:
                f = FONTS['about_title'] if b else FONTS['about']
                if i == len(lignes) - 1:
                    prefixe, adresse = t.split(' : ', 1)
                    pre = tk.Label(dlg, text=prefixe + ' : ', bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=f, anchor='w')
                    largeur = f.measure(pre['text'])
                    pre.place(x=px(20), y=px(y), width=largeur, height=px(hh))
                    lb = tk.Label(dlg, text=adresse, bg=LIGHT['FormBg'], fg=LIGHT['Accent'], font=f, anchor='w', cursor='hand2')
                    lb.bind('<Button-1>', lambda e: os.startfile("mailto:simon.roy6@sante.quebec?subject=Opinions%20sur%20TelConfigManager"))
                    lb.bind('<Enter>', lambda e, l=lb: l.configure(font=tkfont.Font(font=FONTS['about'], underline=True)))
                    lb.bind('<Leave>', lambda e, l=lb: l.configure(font=FONTS['about']))
                else:
                    lb = tk.Label(dlg, text=t, bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=f, anchor='w')
                if i == len(lignes) - 1:
                    lb.place(x=px(20) + largeur, y=px(y), width=f.measure(adresse), height=px(hh))
                else:
                    lb.place(x=px(20), y=px(y), width=px(600), height=px(hh))
            y += hh
        FlatBtn(dlg, "✔ OK", dlg.destroy, w=90, h=28).place(x=px(640 - 90 - 40), y=px(y + 12))
        dlg.geometry(center_geometry(self.root, px(640), px(y + 54)))
        recenter(dlg, self.root)
        dlg.bind('<Return>', lambda e: dlg.destroy())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()

    def show_help(self, tokens, title, pal, w, h):
        rac = pal is None
        dlg = make_dialog(self.root, title, w, h, resizable=True, minsize=(520 if not rac else 540, 440), bg=(RAC if rac else LIGHT)['FormBg'])
        bar, _ = button_bar(dlg, [("✖ Fermer", dlg.destroy, 110)], bg=(RAC if rac else LIGHT)['FormBg'])
        if rac:
            wrap = help_text_widget(dlg, tokens, RAC['InputBg'], RAC['Text'], RAC['MutedText'], RAC['DangerAccent'])
        else:
            wrap = help_text_widget(dlg, tokens, LIGHT['Input'], LIGHT['Text'], LIGHT['Muted'], LIGHT['Warn'])
        wrap.pack(side='top', fill='both', expand=True)
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.bind('<Return>', lambda e: dlg.destroy())
        dlg.wait_window()

    def show_combined_help(self):
        dlg = make_dialog(self.root, "Mode d'emploi -- Postes + Raccourci", 760, 640, resizable=True, minsize=(560, 460))
        button_bar(dlg, [("✖ Fermer", dlg.destroy, 110)])
        nb = ttk.Notebook(dlg)
        nb.pack(side='top', fill='both', expand=True)
        p1 = help_text_widget(nb, AIDE_POSTES, LIGHT['Input'], LIGHT['Text'], LIGHT['Muted'], LIGHT['Warn'])
        p2 = help_text_widget(nb, AIDE_RAC, RAC['InputBg'], RAC['Text'], RAC['MutedText'], RAC['DangerAccent'])
        nb.add(p1, text="Postes")
        nb.add(p2, text="Raccourci")
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.bind('<Return>', lambda e: dlg.destroy())
        dlg.wait_window()

    def invoke_villes_dialog(self):
        d = self.d
        dlg = make_dialog(self.root, "Villes (Villes.json)", 560, 320)
        tk.Label(dlg, text="Liste des villes affichées dans l'onglet Poste (contenu de Villes.json).\nChaque entrée est le dossier complet d'une ville -- ex. \\\\10.220.32.4\\tftp\\MRC\\Rimouski.",
                 bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], justify='left', anchor='nw').place(x=px(12), y=px(10), width=px(536), height=px(34))
        fl = tk.Frame(dlg, bg=LIGHT['Border'])
        fl.place(x=px(12), y=px(48), width=px(536), height=px(176))
        lb = tk.Listbox(fl, bg=LIGHT['Input'], fg=LIGHT['Text'], font=FONTS['base'], relief='flat', bd=0, activestyle='none',
                        exportselection=False, selectbackground=LIGHT['Accent'], selectforeground='#ffffff')
        sbv = ttk.Scrollbar(fl, orient='vertical', command=lb.yview)
        sbh = ttk.Scrollbar(fl, orient='horizontal', command=lb.xview)
        lb.configure(yscrollcommand=sbv.set, xscrollcommand=sbh.set)
        sbv.pack(side='right', fill='y')
        sbh.pack(side='bottom', fill='x')
        lb.pack(side='left', fill='both', expand=True, padx=1, pady=1)
        lbl_resume = tk.Label(dlg, bg=LIGHT['FormBg'], fg=LIGHT['Muted'], font=FONTS['base'], anchor='w')
        lbl_resume.place(x=px(12), y=px(230), width=px(536), height=px(20))

        def remplir():
            lb.delete(0, 'end')
            for v in sorted(d.villes_config, key=sort_key):
                lb.insert('end', v)
            lbl_resume.configure(text=f"{len(d.villes_config)} ville(s) dans la liste.")

        def refresh_apres_changement():
            d.save_sources()
            d.save_prefs()
            self.poste.load_villes()
            self.update_qsearch_availability()

        def ajouter():
            dossier = self.select_folder("Choisis le dossier d'une ville (contient les dossiers d'établissements, ou directement les postes).")
            if not dossier:
                return
            if d.add_ville(dossier):
                remplir()
                refresh_apres_changement()
            else:
                self.msg("Cette ville est déjà dans la liste.", "Ajouter une ville", 'info')

        def retirer():
            sel = lb.curselection()
            if not sel:
                return
            chemin = lb.get(sel[0])
            if not self.ask_yes_no(f"Retirer cette ville de la liste ?\r\n{chemin}\r\n\r\n(les fichiers réseau ne sont pas touchés ; les postes de cette ville sont retirés de l'index)", "Retirer une ville"):
                return
            d.remove_ville(chemin)
            remplir()
            refresh_apres_changement()
        remplir()
        FlatBtn(dlg, "➕ Ajouter...", ajouter, w=120, h=28).place(x=px(12), y=px(256))
        FlatBtn(dlg, "🗑 Retirer", retirer, w=110, h=28).place(x=px(138), y=px(256))
        FlatBtn(dlg, "✖ Fermer", dlg.destroy, w=100, h=28).place(x=px(448), y=px(256))
        dlg.bind('<Return>', lambda e: dlg.destroy())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()

    def maj_pbx_ip(self):
        d = self.d
        prog = self.popup("PBX_IP.json", "Lecture des postes...", cancel=True)
        detectes = []
        try:
            for ville in d.villes():
                for etab in d.etabs(ville):
                    if prog.cancelled:
                        break
                    chemin = d.etab_path(ville, etab)
                    prog.set_text(format_ville_etab(ville, etab))
                    prog.pump()
                    ips = {}
                    macs = [e for e in liste_dir(chemin) if re.fullmatch(r'[0-9a-fA-F]{12}\.cfg', e.name)][:12]
                    for e in macs:
                        try:
                            p = d.resolve_poste(Poste(mac=e.name[:-4].lower(), master=e.path), chemin)
                            ip = (get_field(read_text(p.field_file), p.defn['SrvKeys'][0], p.defn['Style']) or '').strip()
                        except (OSError, ValueError, TcmError):
                            continue
                        if test_pbx_ip(ip):
                            ips[ip] = ips.get(ip, 0) + 1
                    detectes.append((ville, etab, ips))
        finally:
            annule = prog.cancelled
            prog.close()
        if annule:
            self.poste.set_status("Génération de PBX_IP.json annulée -- rien n'a été modifié.")
            return
        d.load_pbx_ip()
        ajouts, diff, mixtes, sans, connus = [], [], [], [], set()
        for ville, etab, ips in detectes:
            nom = format_ville_etab(ville, etab)
            connus.add((ville.strip().lower(), etab.strip().lower()))
            if not ips:
                sans.append(nom)
                continue
            trie = sorted(ips.items(), key=lambda kv: -kv[1])
            ip = trie[0][0]
            if len(trie) > 1:
                mixtes.append(f"{nom} : " + ', '.join(f"{k} (x{v})" for k, v in trie))
            actuelle = d.get_pbx_ip(ville, etab)
            if not actuelle:
                ajouts.append((ville, etab, ip, nom))
            elif actuelle != ip:
                diff.append(f"{nom} : fichier {actuelle}, postes {ip}")
        orphelins = sorted(f"{v} / {e}" if e else v for v, e in d.pbx_ip if (v, e) not in connus)

        def bloc(titre, lignes):
            if not lignes:
                return ""
            suite = f"\r\n  (+ {len(lignes) - 15} autres)" if len(lignes) > 15 else ""
            return f"\r\n\r\n{titre} ({len(lignes)}) :\r\n  " + "\r\n  ".join(lignes[:15]) + suite
        texte = (f"{len(detectes)} établissement(s) lu(s)." + bloc("À ajouter", [f"{n} -> {ip}" for _, _, ip, n in ajouts])
                 + bloc("Différent du fichier (non modifié)", diff) + bloc("Plusieurs IP dans l'établissement", mixtes)
                 + bloc("Aucune IP trouvée", sans) + bloc("Dans le fichier mais sans dossier correspondant", orphelins))
        if not ajouts:
            self.msg(f"{texte}\r\n\r\nRien à ajouter.", "PBX_IP.json")
            return
        if not self.ask_yes_no(f"{texte}\r\n\r\nAjouter les {len(ajouts)} IP à PBX_IP.json ?", "PBX_IP.json", icon='question'):
            return
        try:
            racine = json.loads(read_text(d.pbx_file)) if d.pbx_file.exists() else {}
            for ville, etab, ip, _ in ajouts:
                kv = next((k for k in racine if k.lower() == ville.lower()), ville)
                sous = racine.setdefault(kv, {})
                ke = next((k for k in sous if k.lower() == etab.lower()), etab)
                sous[ke] = ip
            d.save_historique(str(d.pbx_file))
            write_text(d.pbx_file, json.dumps(racine, indent=4, ensure_ascii=False))
        except (OSError, ValueError) as e:
            self.msg(f"Échec de l'écriture :\r\n{e}", "PBX_IP.json", 'error')
            return
        d.load_pbx_ip()
        d.log_action("Générer PBX_IP", f"{len(ajouts)} IP ajoutée(s)")
        self.poste.set_status(f"PBX_IP.json : {len(ajouts)} IP ajoutée(s). Rafraîchis l'onglet Plan numéros pour les voir.")

    def appliquer_ip_plan(self):
        d, p = self.d, self.poste
        path = p.cur_path()
        if not path:
            self.msg("Choisis d'abord une ville et un établissement (onglet Postes).", "IP du plan", 'warning')
            return
        if not self.confirm_save_before("appliquer l'IP du plan", poste=True):
            return
        ville, etab = d.ville_etab_from_path(path)
        nom = format_ville_etab(ville, etab)
        ip = d.get_pbx_ip(ville, etab)
        if not ip:
            self.msg(f"Aucune IP PBX pour {nom} dans le plan ni dans PBX_IP.json.", "IP du plan", 'warning')
            return
        a_changer, deja_ok, sans = [], 0, 0
        masters = [e for e in liste_dir(path) if re.fullmatch(r'[0-9a-fA-F]{12}\.cfg', e.name)]
        prog = self.popup("IP du plan", "Lecture des postes...", cancel=True)
        try:
            for i, e in enumerate(masters, 1):
                if prog.cancelled:
                    break
                prog.set_text(f"Lecture ({i} / {len(masters)})\r\n{e.name[:-4]}")
                prog.pump()
                try:
                    pst = d.resolve_poste(Poste(mac=e.name[:-4].lower(), master=e.path), path)
                    txt = read_text(pst.field_file)
                    cle, style = pst.defn['SrvKeys'][0], pst.defn['Style']
                    actuelle = (get_field(txt, cle, style) or '').strip()
                    if actuelle == ip:
                        deja_ok += 1
                        continue
                    nouveau = set_field(txt, cle, ip, style)
                    if nouveau == txt:
                        sans += 1
                        continue
                    a_changer.append(dict(Mac=pst.mac, User=pst.user, Fichier=pst.field_file, Ancienne=actuelle, Texte=nouveau))
                except (OSError, ValueError, TcmError):
                    sans += 1
        finally:
            annule = prog.cancelled
            prog.close()
        if annule:
            p.set_status("Application de l'IP du plan annulée -- rien n'a été modifié.")
            return
        resume = (f"{nom} -- IP du plan : {ip}\r\n{len(masters)} poste(s) lu(s) : {deja_ok} déjà à jour, {len(a_changer)} à modifier, "
                  f"{sans} non modifiable(s) (IP serveur introuvable dans le fichier).")
        if not a_changer:
            self.msg(f"{resume}\r\n\r\nRien à modifier.", "IP du plan")
            return
        lignes = [f"  {c['Mac']}" + (f" (poste {c['User']})" if c['User'] else '') + f" : {c['Ancienne'] or '(vide)'} -> {ip}" for c in a_changer[:15]]
        suite = f"\r\n  (+ {len(a_changer) - 15} autres)" if len(a_changer) > 15 else ""
        if not self.ask_yes_no(f"{resume}\r\n\r\n" + "\r\n".join(lignes) + suite
                               + f"\r\n\r\nModifier ces {len(a_changer)} poste(s) ? Chaque fichier est d'abord copié dans l'historique.", "IP du plan", default_no=True):
            return
        fait = echecs = 0
        prog = self.popup("IP du plan", "Écriture...", cancel=True)
        try:
            for c in a_changer:
                if prog.cancelled:
                    break
                prog.set_text(f"Écriture ({fait + echecs + 1} / {len(a_changer)})\r\n{c['Mac']}")
                prog.pump()
                try:
                    d.save_historique(c['Fichier'])
                    write_text(c['Fichier'], c['Texte'])
                    fait += 1
                except OSError:
                    echecs += 1
        finally:
            prog.close()
        d.log_action("Appliquer IP du plan", f"{nom} : {ip} -- {fait} poste(s) modifié(s), {echecs} échec(s)")
        if p.cur and any(c['Mac'] == p.cur.mac for c in a_changer):
            try:
                p.load_poste_into_fields(d.find_poste_rapide(path, p.cur.mac), path)
            except (OSError, TcmError):
                p.clear_fields()
        p.set_status(f"IP du plan appliquée : {fait} poste(s) modifié(s) dans {nom}.")
        fin = f"{fait} poste(s) modifié(s) sur {len(a_changer)}."
        if echecs:
            fin += f"\r\n{echecs} échec(s) (fichier ouvert ou accès refusé)."
        if fait + echecs < len(a_changer):
            fin += "\r\nArrêté avant la fin : relance l'action pour les autres."
        self.msg(fin, "IP du plan", 'warning' if echecs else 'info')

    def maj_ip_telephones(self, prog, mdp):
        d = self.d
        d.load_pbx_ip()
        par_pbx = {}
        for poste, v in d.poste_index.items():
            ip = d.get_pbx_ip(v['Ville'], v['Etablissement'])
            if ip:
                par_pbx.setdefault(ip, []).append((poste, v['Mac']))
        trouves, echecs = 0, []
        for i, (pbx, postes) in enumerate(sorted(par_pbx.items()), 1):
            if prog.cancelled:
                break
            prog.set_text(f"IP des téléphones : PBX {pbx} ({i}/{len(par_pbx)})...")
            prog.pump()
            try:
                code, ips, sortie = lire_ip_telephones(pbx, mdp)
            except FileNotFoundError:
                return "\r\n\r\nIP des téléphones non lues : ssh.exe introuvable (" + CMD_INSTALL_SSH + ")."
            except subprocess.TimeoutExpired:
                code, ips, sortie = -1, {}, "Délai dépassé."
            if code != 0:
                raison = message_echec_ssh(sortie)
                echecs.append(f"{pbx} : {raison}")
                if raison == "Mot de passe incorrect":
                    self.mdp_pbx = None
                    break
                continue
            for poste, mac in postes:
                d.ip_tel[mac] = ips.get(poste, 'Unknown')
                trouves += poste in ips
        d.log_action("IP téléphones", f"{trouves} IP lue(s), {len(echecs)} PBX en échec")
        txt = f"\r\n\r\nIP des téléphones lues : {trouves}."
        if echecs:
            txt += "\r\nPBX en échec (anciennes IP conservées) :\r\n  " + "\r\n  ".join(echecs[:10])
        return txt

    def build_indexes(self):
        d, p = self.d, self.poste
        r = self.input_form("Mot de passe root des PBX (vide = ne pas lire les IP des téléphones)",
                            [dict(Name='mdp', Label="Mot de passe", Value="", Secret=True)], 380)
        mdp = r['mdp'] if r else ''
        if mdp:
            self.mdp_pbx, self.mdp_pbx_t = mdp, time.monotonic()
        prog = self.popup("Reconstruction des index", "Démarrage du scan...", cancel=True)
        self.root.configure(cursor='watch')
        p.set_status("Reconstruction de l'index des postes en cours...")
        try:
            racines = d.villes_roots_actifs()

            def suivi(n, ville, etab):
                if n % 50 == 0:
                    prog.set_text(f"{n} poste(s) trouvé(s)...\r\n{format_ville_etab(ville, etab)}")
                    prog.pump()
                return prog.cancelled
            nouveau_mac, nouveau_poste = scanner_index(racines, suivi)
            if prog.cancelled:
                prog.close()
                p.set_status("Reconstruction des index annulée -- fichiers existants inchangés.")
                return
            d.mac_index, d.poste_index = nouveau_mac, nouveau_poste
            d.ip_tel = {m: ip for m, ip in d.ip_tel.items() if m in nouveau_mac}
            rapport_ip = self.maj_ip_telephones(prog, mdp) if mdp else ""
            prog.set_text(f"{len(nouveau_mac)} poste(s) trouvé(s) -- écriture des fichiers...")
            prog.pump()
            d.save_mac_index()
            d.save_poste_index()
            self.update_qsearch_availability()
            p.set_status(f"Index reconstruit : {len(d.mac_index)} poste(s), dont {len(d.poste_index)} avec un n° de poste.")
            d.log_action("Reconstruire index", f"{len(d.mac_index)} poste(s), {len(d.poste_index)} avec un n°")
            prog.close()
            self.msg(f"{len(d.mac_index)} poste(s) indexé(s), dont {len(d.poste_index)} avec un n° de poste.\r\nLes {len(d.mac_index) - len(d.poste_index)} autres n'ont pas de n° reconnu dans leur fichier." + rapport_ip,
                     "Index des postes")
        except Exception as e:
            prog.close()
            p.set_status("Échec de la reconstruction des index.")
            self.msg(f"Échec de la reconstruction des index :\r\n{e}", "Index des postes", 'error')
        finally:
            self.root.configure(cursor='')

    def set_historique_jours(self):
        d = self.d
        r = self.input_form("Durée de l'historique", [dict(Name='jours', Label="Garder (jours) :", Value=str(d.historique_jours))], 360)
        if not r:
            return
        try:
            n = int(r['jours'])
        except ValueError:
            n = 0
        if not 1 <= n <= 365:
            self.msg("Entre un nombre de jours entre 1 et 365.", "Durée de l'historique", 'warning')
            return
        if n == d.historique_jours:
            return
        ancien, d.historique_jours = d.historique_jours, n
        if not d.save_historique_config():
            d.historique_jours = ancien
            self.msg(f"Impossible d'écrire {d.historique_config_file} (dossier config partagé en lecture seule ?). La durée n'a pas changé.",
                     "Durée de l'historique", 'warning')
            return
        d.clear_historique()
        self.poste.set_status(f"Historique conservé {n} jour(s) (la version la plus récente de chaque fichier est toujours gardée).")

    def historique_dialog(self, titre, fichiers):
        """Fenêtre de consultation et de restauration des versions ; retourne les fichiers restaurés."""
        d, P = self.d, LIGHT
        dlg = make_dialog(self.root, titre, 780, 470, resizable=True, minsize=(640, 380))
        restaures, versions = [], []
        var_f = tk.StringVar(value=fichiers[0] if fichiers else '')

        def apercu(event=None):
            sel = lb.curselection()
            btn_rest.set_enabled(bool(sel))
            txt.configure(state='normal')
            txt.delete('1.0', 'end')
            if sel:
                try:
                    txt.insert('1.0', to_widget(read_text(versions[sel[0]]['Chemin'])))
                except OSError as e:
                    txt.insert('1.0', f"Lecture impossible : {e}")
            txt.configure(state='disabled')

        def charger(event=None):
            versions[:] = d.historique_versions(var_f.get())
            lb.delete(0, 'end')
            for v in versions:
                lb.insert('end', f"{v['Date']:%Y-%m-%d %H:%M:%S}    {max(1, round(v['Taille'] / 1024))} Ko")
            lbl.configure(text=(f"{len(versions)} version(s) -- gardées {d.historique_jours} jours, la plus récente toujours conservée."
                                if versions else "Aucune version sauvegardée pour ce fichier."))
            if versions:
                lb.selection_set(0)
            apercu()

        def restaurer():
            sel = lb.curselection()
            if not sel:
                return
            v, chemin = versions[sel[0]], var_f.get()
            date = f"{v['Date']:%Y-%m-%d %H:%M:%S}"
            if not self.ask_yes_no(f"Restaurer la version du {date} ?\r\n\r\nLa version actuelle sera d'abord sauvegardée dans l'historique.", "Restaurer", 'question'):
                return
            try:
                d.save_historique(chemin)
                shutil.copy2(v['Chemin'], chemin)
            except OSError as e:
                self.msg(f"Échec de la restauration :\r\n{e}", "Restaurer", 'error')
                return
            restaures.append(chemin)
            d.log_action("Restaurer historique", f"{chemin} <- version du {date}")
            charger()
            lbl.configure(text=f"Restauré : version du {date}. La version précédente est dans la liste.")

        cb = ttk.Combobox(dlg, textvariable=var_f, values=list(fichiers), state='readonly', font=FONTS['base'])
        cb.pack(side='top', fill='x', padx=px(12), pady=(px(12), px(6)))
        bar, (btn_rest, _) = button_bar(dlg, [("↩ Restaurer cette version", restaurer, 210), ("Fermer", dlg.destroy, 88)])
        lbl = tk.Label(dlg, text="", bg=P['FormBg'], fg=P['Muted'], font=FONTS['base'], anchor='w')
        lbl.pack(side='bottom', fill='x', padx=px(12))
        corps = tk.Frame(dlg, bg=P['FormBg'])
        corps.pack(side='top', fill='both', expand=True, padx=px(12))
        lb = tk.Listbox(corps, width=32, activestyle='none', exportselection=False, bg=P['Grid'], fg=P['Text'], font=FONTS['base'],
                        relief='solid', bd=1, selectbackground=P['Accent'], selectforeground='#ffffff')
        lb.pack(side='left', fill='y')
        txt = tk.Text(corps, wrap='none', bg=P['Grid'], fg=P['Text'], font=('Consolas', 9), relief='solid', bd=1, state='disabled')
        txt.pack(side='left', fill='both', expand=True, padx=(px(10), 0))
        lb.bind('<<ListboxSelect>>', apercu)
        cb.bind('<<ComboboxSelected>>', charger)
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        charger()
        dlg.wait_window()
        return list(dict.fromkeys(restaures))

    def open_fichier_restaure(self, chemin):
        """Ouvre un fichier restauré dans son onglet : Raccourci pour un .xml, sinon le poste correspondant dans Postes."""
        nom = os.path.basename(chemin)
        if nom.lower().endswith('.xml'):
            if not self.confirm_save_before("ouvrir le fichier restauré", rac=True):
                return
            self.select_page('rac')
            self.rac.ouvrir_fichier(chemin)
            return
        m = re.match(r'^([0-9a-fA-F]{12})', nom)
        if not m:
            return
        em = re.match(r'^(.+?)\\(?:extensions|Polycom)\\x\d+\\[^\\]+$', chemin, re.I)
        dossier = em.group(1) if em else os.path.dirname(chemin)
        ville, etab = self.d.ville_etab_from_path(dossier)
        self.poste.goto_depuis_index(ville, etab, m.group(1))

    def historique_poste(self):
        p = self.poste.cur
        if not p:
            self.msg("Charge d'abord un poste (onglet Postes).", "Historique", 'warning')
            return
        if not self.confirm_save_before("ouvrir l'historique", poste=True):
            return
        fichiers = list(dict.fromkeys(f for f in (p.master, p.field_file) if f))
        restaures = self.historique_dialog(f"Historique du poste {p.mac}", fichiers)
        if restaures:
            self.open_fichier_restaure(restaures[0])

    def historique_rac(self):
        if not self.confirm_save_before("ouvrir l'historique", rac=True):
            return
        fichier = self.rac.fichier
        if not fichier:
            kw = dict(parent=self.root, title="Fichier dont on veut l'historique", filetypes=[("XML File (*.xml)", "*.xml"), ("Tous les fichiers (*.*)", "*.*")])
            if self.rac.last_dir and os.path.exists(self.rac.last_dir):
                kw['initialdir'] = self.rac.last_dir
            fichier = filedialog.askopenfilename(**kw)
            if not fichier:
                return
            fichier = os.path.normpath(fichier)
        restaures = self.historique_dialog(f"Historique -- {os.path.basename(fichier)}", [fichier])
        if restaures:
            self.open_fichier_restaure(restaures[0])

    def remove_fichiers_avec_popup(self, chemins, titre):
        """Supprime les fichiers avec une barre de progression ; retourne le nombre de succès, d'échecs et les chemins supprimés."""
        prog = self.popup(titre, "Suppression...")
        supprimes, echecs = set(), 0
        try:
            for i, c in enumerate(chemins):
                if i % 5 == 0:
                    prog.set_progress(i, len(chemins), f"Suppression ({i} / {len(chemins)})\r\n{os.path.basename(c)}")
                try:
                    os.remove(c)
                    supprimes.add(c)
                except OSError:
                    echecs += 1
        finally:
            prog.close()
        return len(supprimes), echecs, supprimes

    def migrer_bak(self):
        """Déplace les anciens .bak vers l'historique (date de création conservée) ; retourne le nombre déplacé."""
        d = self.d
        prog = self.popup("Anciens .bak", "Recherche des anciens .bak...", cancel=True)
        try:
            trouves = list(d.bak_fichiers(prog))
        finally:
            annule = prog.cancelled
            prog.close()
        if annule:
            self.poste.set_status("Migration des .bak annulée -- rien déplacé.")
            return 0
        if not trouves:
            self.msg("Aucun ancien fichier .bak trouvé.", "Anciens .bak")
            return 0
        octets = sum(os.path.getsize(f) for f in trouves if os.path.exists(f))
        if not self.ask_yes_no(f"{len(trouves)} ancien(s) fichier(s) .bak ({round(octets / 1024)} Ko) seront DÉPLACÉS dans l'historique, avec leur date de création.\r\n\r\n"
                               f"Rien n'est supprimé : les versions plus vieilles que {d.historique_jours} jours seront nettoyées ensuite par la purge normale "
                               "(la plus récente de chaque fichier est toujours gardée).\r\n\r\nContinuer ?", "Anciens .bak", 'question'):
            return 0
        prog = self.popup("Anciens .bak", "Déplacement...")
        ok = echecs = 0
        try:
            for i, f in enumerate(trouves):
                if i % 5 == 0:
                    prog.set_progress(i, len(trouves), f"Déplacement ({i} / {len(trouves)})\r\n{os.path.basename(f)}")
                try:
                    original = re.sub(r'\.bak\d*$', '', f)
                    dossier = d.historique_dossier(original)
                    os.makedirs(dossier, exist_ok=True)
                    t = datetime.fromtimestamp(birth_time(os.stat(f)))
                    while True:
                        dest = os.path.join(dossier, f"{os.path.basename(original)}.{t:%Y%m%d-%H%M%S}-{t.microsecond // 1000:03d}")
                        if not os.path.exists(dest):
                            break
                        t += timedelta(milliseconds=1)
                    shutil.move(f, dest)
                    ok += 1
                except OSError:
                    echecs += 1
        finally:
            prog.close()
        d.log_action("Migrer .bak", f"{ok} déplacé(s), {echecs} échec(s)")
        self.poste.set_status(f"{ok} ancien(s) .bak déplacé(s) dans l'historique.")
        self.msg(f"{ok} fichier(s) .bak déplacé(s) dans l'historique."
                 + (f"\r\n{echecs} n'ont pas pu être déplacé(s) (fichier ouvert ou accès refusé)." if echecs else "")
                 + "\r\n\r\nOuvre l'onglet Historique pour les voir et supprimer les périmés.", "Anciens .bak")
        return ok

    def update_qsearch_availability(self):
        d = self.d
        on = bool(d.plan or d.mac_index or d.poste_index)
        self.btn_qsearch.set_enabled(on)
        self.qs_tip.text = ("Recherche rapide par n° de poste (tous brands si l'index Poste est à jour, sinon Polycom seulement) ou par MAC (tous brands)"
                            if on else f"Plan_numerotation.json et Poste_Index.json introuvables/invalides (dossier config, à côté de {SCRIPT_NAME})")

    def toggle_quick_search(self):
        if not self.btn_qsearch.enabled:
            return
        if self.txt_qsearch.winfo_ismapped():
            self.hide_quick_search()
        else:
            self.txt_qsearch.pack(side='right', padx=(0, px(6)), pady=px(13))
            self.txt_qsearch.focus_set()
            self.txt_qsearch.selection_range(0, 'end')

    def hide_quick_search_list(self):
        self.lst_qsearch.place_forget()
        self.lst_qsearch.delete(0, 'end')
        self.qs_items = []

    def hide_quick_search(self):
        self.hide_quick_search_list()
        self.var_qs.set('')
        self.txt_qsearch.pack_forget()

    def _qs_click_outside(self, e):
        if not self.txt_qsearch.winfo_ismapped():
            return
        w = str(e.widget)
        for k in (self.txt_qsearch, self.lst_qsearch, self.btn_qsearch):
            kp = str(k)
            if w == kp or w.startswith(kp + '.'):
                return
        self.hide_quick_search()

    def _qs_focus_list(self, e):
        if self.lst_qsearch.size() > 0:
            self.lst_qsearch.focus_set()
            self.lst_qsearch.selection_clear(0, 'end')
            self.lst_qsearch.selection_set(0)
            self.lst_qsearch.activate(0)
        return 'break'

    def position_quick_search_list(self):
        self.root.update_idletasks()
        largeur = px(420)
        bord_droit = self.txt_qsearch.winfo_rootx() + self.txt_qsearch.winfo_width() - self.root.winfo_rootx()
        y = self.txt_qsearch.winfo_rooty() + self.txt_qsearch.winfo_height() + 2 - self.root.winfo_rooty()
        self.lst_qsearch.place(x=max(px(8), bord_droit - largeur), y=y, width=largeur, height=px(130))
        self.lst_qsearch.lift()

    def show_quick_search_note(self, texte):
        self.lst_qsearch.delete(0, 'end')
        self.lst_qsearch.insert('end', texte)
        self.qs_items = [dict(Value=None, Display=texte)]
        self.position_quick_search_list()

    def find_real_postes_for_prefix(self, prefix):
        d, out = self.d, []
        if len(prefix) < 2:
            return out
        vus = set()
        for n in sorted((n for n in d.poste_index if prefix in n), key=lambda n: (not n.startswith(prefix), n))[:30]:
            e = d.poste_index[n]
            out.append(dict(Poste=n, Ville=e['Ville'], Etablissement=e['Etablissement']))
            vus.add(n)
        if len(out) >= 30:
            return out
        villes = {}
        villes_dispo = list(self.poste.cb_v['values'])
        for pl in d.find_plan_matches(prefix):
            if not pl['Ville']:
                continue
            v_match = next((v for v in villes_dispo if v.lower() == pl['Ville'].lower()), None)
            if v_match:
                villes[v_match] = True
        for ville in villes:
            for etab in d.etabs(ville):
                for e in (x for racine in ext_roots(d.etab_path(ville, etab)) for x in liste_dir(racine, dirs=True)):
                    if not e.name.lower().startswith(f"x{prefix}"):
                        continue
                    num = re.sub(r'^x', '', e.name, flags=re.I)
                    if re.match(r'^\d+$', num) and num not in vus:
                        out.append(dict(Poste=num, Ville=ville, Etablissement=etab))
                        vus.add(num)
                        if len(out) >= 30:
                            return out
        return out

    def find_mac_matches(self, prefix):
        p, out = prefix.lower(), []
        for m in sorted((m for m in self.d.mac_index if p in m), key=lambda m: (not m.startswith(p), m))[:30]:
            e = self.d.mac_index[m]
            out.append(dict(Mac=m, Ville=e['Ville'], Etablissement=e['Etablissement']))
        return out

    def update_quick_search_list(self):
        q = self.var_qs.get().strip()
        self.lst_qsearch.delete(0, 'end')
        self.qs_items = []
        if not q or not re.match(r'^[0-9a-fA-F]+$', q):
            self.hide_quick_search_list()
            return
        if len(q) < 2:
            self.show_quick_search_note("Tape encore un caractère... (recherche à partir de 2)")
            return
        if len(q) > 12:
            self.show_quick_search_note("Maximum 12 caractères (longueur d'une MAC).")
            return
        postes, macs = [], []
        if re.match(r'^\d+$', q):
            try:
                postes = sorted(self.find_real_postes_for_prefix(q), key=lambda r: (not r['Poste'].startswith(q), r['Poste']))
            except OSError:
                postes = []
        try:
            macs = sorted(self.find_mac_matches(q), key=lambda r: (not r['Mac'].startswith(q.lower()), r['Mac']))
        except OSError:
            macs = []
        if not postes and not macs:
            self.show_quick_search_note("Aucune correspondance.")
            return
        entetes = bool(postes and macs)
        if postes:
            if entetes:
                self.qs_items.append(dict(Value=None, Display="— Postes —"))
            for r in postes:
                self.qs_items.append(dict(Value=r['Poste'], Ville=r['Ville'], Etablissement=r['Etablissement'],
                                          Display=f"{r['Poste']}  ->  {self.d.format_ville_etab_ip(r['Ville'], r['Etablissement'])}"))
        if macs:
            if entetes:
                self.qs_items.append(dict(Value=None, Display="— MAC —"))
            for m in macs:
                self.qs_items.append(dict(Value=m['Mac'], Ville=m['Ville'], Etablissement=m['Etablissement'],
                                          Display=f"{m['Mac']}  ->  {self.d.format_ville_etab_ip(m['Ville'], m['Etablissement'])}"))
        for it in self.qs_items:
            self.lst_qsearch.insert('end', it['Display'])
        self.position_quick_search_list()

    def do_quick_jump(self):
        sel = self.lst_qsearch.curselection()
        entry = self.qs_items[sel[0]] if sel and sel[0] < len(self.qs_items) else None
        if not entry or not entry.get('Value'):
            entry = next((i for i in self.qs_items if i.get('Value')), None)
        if not entry or not entry.get('Value'):
            return
        self.hide_quick_search()
        if not self.confirm_save_before("charger un autre poste", poste=True, rac=True):
            return
        if not self.poste.select_ville_etab(entry['Ville'], entry['Etablissement']):
            self.msg(f"« {format_ville_etab(entry['Ville'], entry['Etablissement'])} » introuvable dans MRC (déplacé ou supprimé depuis).", "Recherche rapide", 'warning')
            return
        self.select_page('edit')
        self.poste.var_search.set(entry['Value'])
        self.confirmation_faite = True
        try:
            self.poste.do_find()
        finally:
            self.confirmation_faite = False


class LoupeBtn(tk.Canvas):
    def __init__(self, parent, command):
        super().__init__(parent, width=px(34), height=px(28), bg=LIGHT['Button'], highlightthickness=1,
                         highlightbackground=LIGHT['Border'], bd=0, cursor='hand2')
        self.command, self.enabled = command, True
        self.bind('<Button-1>', lambda e: self.command() if self.enabled else None)
        self.bind('<Enter>', lambda e: self.configure(bg=LIGHT['Hover']) if self.enabled else None)
        self.bind('<Leave>', lambda e: self.configure(bg=LIGHT['Button']))
        self._draw()

    def _draw(self):
        self.delete('all')
        c = LIGHT['Text'] if self.enabled else LIGHT['Muted']
        cx, cy, r = px(13), px(12), px(6)
        self.create_oval(cx - r, cy - r, cx + r, cy + r, outline=c, width=max(2, px(2)))
        x1, y1 = cx + r * 0.7071, cy + r * 0.7071
        self.create_line(x1, y1, x1 + px(6), y1 + px(6), fill=c, width=max(2, px(2)), capstyle='round')

    def set_enabled(self, on):
        self.enabled = on
        self.configure(cursor='hand2' if on else 'arrow')
        self._draw()


class Tooltip:
    def __init__(self, widget, text):
        self.widget, self.text, self.tip, self.job = widget, text, None, None
        widget.bind('<Enter>', self._schedule, add='+')
        widget.bind('<Leave>', self._hide, add='+')
        widget.bind('<ButtonPress>', self._hide, add='+')

    def _schedule(self, e=None):
        self._hide()
        self.job = self.widget.after(500, self._show)

    def _show(self):
        if self.tip or not self.text:
            return
        self.tip = tk.Toplevel(self.widget)
        self.tip.overrideredirect(True)
        self.tip.attributes('-topmost', True)
        tk.Label(self.tip, text=self.text, bg='#ffffe1', fg='#000000', relief='solid', bd=1, font=FONTS['base'], justify='left',
                 wraplength=px(420), padx=px(4), pady=px(2)).pack()
        self.tip.update_idletasks()
        x = self.widget.winfo_rootx() + px(10)
        y = self.widget.winfo_rooty() + self.widget.winfo_height() + px(4)
        self.tip.geometry(f"+{x}+{y}")

    def _hide(self, e=None):
        if self.job:
            self.widget.after_cancel(self.job)
            self.job = None
        if self.tip:
            self.tip.destroy()
            self.tip = None


UPDATE_DIR = r"\\10.220.32.4\tftp\TelConfigManager"
UPDATE_URL = "https://github.com/simon-roy27/SQBSL/releases/download/TCM/"
UPDATE_ZIP = "TCM.zip"
UPDATE_VERSION_FILE = "TCM.ps1.version"
UPDATE_FILES = ("TCM.ps1", "TCM.pyw", "TCM_mobile.ps1", "TCM_mobile.pyw", "TCM_Index.ps1", "TCM_Index.pyw",
                "TelConfigManager.cmd", "README-TCM.txt", UPDATE_VERSION_FILE)
UPDATE_EVERY_MS = 6 * 3600 * 1000
UPDATE_RED = '#c42b2b'
GITHUB_NAME = "GitHub (release TCM)"


def _ver_tuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", v)[:3])


def _ssl_context():
    """Certificat verifie, sans la regle stricte que refusent les proxys d'entreprise (cle SKI absente)."""
    ctx = ssl.create_default_context()
    ctx.verify_flags &= ~ssl.VERIFY_X509_STRICT
    return ctx


def restart_process():
    subprocess.Popen([sys.executable, str(SCRIPT_DIR / SCRIPT_NAME), *sys.argv[1:]], cwd=str(SCRIPT_DIR))


def _dir_version(folder):
    try:
        return (Path(folder) / UPDATE_VERSION_FILE).read_text(encoding='utf-8-sig').strip()
    except OSError:
        return ""


class Updater:
    """La source est GitHub (release TCM) ; le partage ne sert que si GitHub est injoignable (copie locale).
    Une mise a jour installee depuis GitHub met aussi a jour le partage, ou qu'elle soit vue."""

    def __init__(self):
        self.app = None
        self.found = None
        self.source = None          # "github" ou "share"
        self.share_note = None
        self.bars = []
        self._offered = None

    @staticmethod
    def on_share():
        return os.path.normcase(os.path.abspath(UPDATE_DIR)) == os.path.normcase(os.path.abspath(str(SCRIPT_DIR)))

    def start(self, app):
        self.app = app
        app.root.after(3000, self.check)

    def check(self):
        threading.Thread(target=self._read, args=(False,), daemon=True).start()
        self.app.root.after(UPDATE_EVERY_MS, self.check)

    def check_now(self):
        threading.Thread(target=self._read, args=(True,), daemon=True).start()

    def _fetch_version(self):
        try:
            with urllib.request.urlopen(UPDATE_URL + UPDATE_VERSION_FILE, timeout=8, context=_ssl_context()) as r:
                return r.read().decode('utf-8-sig').strip(), "github"
        except (OSError, ValueError):
            pass
        if not self.on_share():
            v = _dir_version(UPDATE_DIR)
            if v:
                return v, "share"
        return None, None

    def _read(self, manual):
        v, source = self._fetch_version()
        try:
            self.app.root.after(0, lambda: self._result(v, source, manual))
        except RuntimeError:
            pass

    def _result(self, v, source, manual):
        if v and re.fullmatch(r"\d+\.\d+\.\d+", v) and _ver_tuple(v) > _ver_tuple(VERSION):
            self.source = source
            self._found(v, manual)
        elif manual and not v:
            ailleurs = "" if self.on_share() else f"\nni sur {UPDATE_DIR}"
            self.app.msg(f"Impossible de lire la version sur {GITHUB_NAME}{ailleurs}.", "Mise à jour", 'warning')
        elif manual:
            self.app.msg(f"Tu as déjà la dernière version ({VERSION}).", "Mise à jour")

    def _found(self, v, force=False):
        self.found = v
        for bar in self.bars:
            self.paint(bar)
        if force or self._offered != v:
            self._offered = v
            self.offer()

    def paint(self, bar):
        if not self.found:
            return
        bar.info.configure(text=f"{bar.base_info} — mise à jour {self.found} disponible (cliquer)", fg=UPDATE_RED,
                           font=FONTS['bold'], cursor='hand2')
        bar.info.bind('<Button-1>', lambda e: self.offer())

    def offer(self):
        if not self.found:
            return
        app = self.app
        if self.on_share():
            partage = "\n\nLe partage sera mis à jour pour tous les postes."
        elif self.source == "github":
            partage = "\n\nLe partage sera aussi mis à jour pour les autres postes."
        else:
            partage = ""
        if not app.ask_yes_no(f"La version {self.found} est disponible (actuelle : {VERSION}).{partage}\n\nL'installer maintenant ? "
                              "TCM va redémarrer ; pense à enregistrer ton travail avant.", "Mise à jour", 'question'):
            return
        if not app.confirm_save_before("installer la mise à jour", poste=True, rac=True):
            return
        app.root.configure(cursor='watch')
        app.root.update_idletasks()
        try:
            self.install()
        except Exception as e:
            app.root.configure(cursor='')
            app.msg(f"La mise à jour n'a pas été faite :\n{e}", "Mise à jour", 'error')
            return
        app.d.log(f"Mise à jour {VERSION} -> {self.found}")
        if self.share_note:
            app.msg(self.share_note, "Mise à jour", 'warning')
        restart_process()
        app.root.destroy()

    def _source_files(self):
        files = {}
        if self.source == "github":
            with urllib.request.urlopen(UPDATE_URL + UPDATE_ZIP, timeout=60, context=_ssl_context()) as r:
                data = r.read()
            with zipfile.ZipFile(io.BytesIO(data)) as z:
                noms = set(z.namelist())
                files = {n: z.read(n) for n in UPDATE_FILES if n in noms}
        else:
            for n in UPDATE_FILES:
                chemin = os.path.join(UPDATE_DIR, n)
                if os.path.isfile(chemin):
                    with open(chemin, 'rb') as f:
                        files[n] = f.read()
        missing = [n for n in UPDATE_FILES if n not in files]
        if missing:
            raise OSError("fichiers introuvables sur la source : " + ", ".join(missing))
        if files[UPDATE_VERSION_FILE].decode('utf-8-sig').strip() != self.found:
            raise OSError(f"la source ne contient plus la version {self.found} (publication en cours ?)")
        return files

    @staticmethod
    def _write(folder, files, old_version):
        folder = Path(folder)
        archives = folder / 'Archives'
        for ext in ('.ps1', '.pyw'):
            src = folder / f'TCM{ext}'
            dst = archives / f'TCM_{old_version}{ext}'
            if old_version and src.exists() and not dst.exists():
                archives.mkdir(exist_ok=True)
                shutil.copy2(src, dst)
        staged = []
        try:
            for name, data in files.items():
                tmp = folder / (name + '.new')
                tmp.write_bytes(data)
                staged.append((tmp, folder / name))
            for tmp, dst in staged:
                os.replace(tmp, dst)
        finally:
            for tmp, _ in staged:
                tmp.unlink(missing_ok=True)

    def install(self):
        files = self._source_files()
        self.share_note = None
        if self.on_share():
            self._write(SCRIPT_DIR, files, VERSION)
        elif SCRIPT_NAME in files:
            self._write(SCRIPT_DIR, {SCRIPT_NAME: files[SCRIPT_NAME]}, "")
        else:
            raise OSError(f"{SCRIPT_NAME} n'existe pas dans la mise à jour")
        if self.source == "github" and not self.on_share():
            try:
                ancienne = _dir_version(UPDATE_DIR)
                if ancienne != self.found:
                    self._write(UPDATE_DIR, files, ancienne)
            except OSError as e:
                self.share_note = f"Cette copie est à jour, mais le partage n'a pas pu l'être :\n{e}"


UPDATER = Updater()


class StatusBar(tk.Frame):
    def __init__(self, parent, pal_bg, pal_text, pal_muted, info):
        super().__init__(parent, bg=pal_bg, height=px(24))
        self.pack_propagate(False)
        self.lbl = tk.Label(self, text="Prêt", bg=pal_bg, fg=pal_text, font=FONTS['base'], anchor='w')
        self.lbl.pack(side='left', fill='x', expand=True, padx=(px(8), 0))
        self.info = tk.Label(self, text=info, bg=pal_bg, fg=pal_muted, font=FONTS['base'], anchor='e')
        self.info.pack(side='right', padx=(0, px(8)))
        self.base_info = info
        UPDATER.bars.append(self)
        UPDATER.paint(self)

    def set(self, text):
        self.lbl.configure(text=text)
        self.update_idletasks()


class PostePage:
    def __init__(self, app, parent):
        self.app, self.d = app, app.d
        self.cur = None
        self.cur_etab_path = None
        self.cur_user = self.cur_raw_text = self.cur_master_text = self.cur_master_path_user = ""
        self.sync_guard = False
        self.suppress_etab_events = False
        self.last_open_dir = None
        self.etabs_list = []
        self.est_plate = False
        P = LIGHT
        self.frame = tk.Frame(parent, bg=P['FormBg'])
        self.frame.pack(fill='both', expand=True)
        self.status = StatusBar(self.frame, P['StatusBg'], P['StatusText'], P['Muted'], f"{APPNAME} v{VERSION} {STAGE} — Python Mobile")
        self.status.pack(side='bottom', fill='x')

        tb = tk.Frame(self.frame, bg=P['ToolbarBg'], height=px(58))
        tb.pack_propagate(False)
        tb.pack(side='top', fill='x')
        tk.Frame(tb, bg=P['ToolbarBorder'], height=1).pack(side='bottom', fill='x')
        row = tk.Frame(tb, bg=P['ToolbarBg'])
        row.pack(side='top', fill='x', pady=(px(8), 0))
        self.btn_save = FlatBtn(row, "💾 Enregistrer", self.do_save, w=126)
        self.btn_save.set_enabled(False)
        for i, (b) in enumerate([self.btn_save,
                                 FlatBtn(row, "➕ Créer un poste...", self.do_create, w=140),
                                 FlatBtn(row, "📂 Ouvrir...", self.do_open, w=104),
                                 FlatBtn(row, "↻ Rafraîchir", self.do_refresh, w=104),
                                 FlatBtn(row, "🗑 Supprimer...", self.do_delete, w=102),
                                 FlatBtn(row, "📤 Exporter...", self.do_export, w=104),
                                 FlatBtn(row, "✖ Fermer", self.do_close, w=84)]):
            b.pack(side='left', padx=(px(14) if i == 0 else px(5), px(5)))
        self.btn_reboot = FlatBtn(row, "🔁 Redémarrer", self.do_reboot, w=130)
        self.lbl_reboot = tk.Label(tb, text="", bg=P['ToolbarBg'], font=FONTS['base'], anchor='w')
        self.msg_reboot = MessageTemporaire(self.lbl_reboot, self.placer_msg_reboot)

        content = tk.Frame(self.frame, bg=P['FormBg'])
        content.pack(side='top', fill='both', expand=True)
        self.content = content
        content.grid_columnconfigure(0, weight=1)
        content.grid_rowconfigure(4, weight=1)

        rech = tk.LabelFrame(content, text="🔍 Recherche", bg=P['FormBg'], fg=P['Text'], font=FONTS['base'], bd=1, relief='groove')
        rech.grid(row=0, column=0, sticky='ew', padx=px(14), pady=(px(10), 0))
        r0 = tk.Frame(rech, bg=P['FormBg'])
        r0.pack(side='top', fill='x', padx=px(10), pady=(px(6), 0))
        r0.grid_columnconfigure(3, weight=1)
        make_label(r0, "Ville :").grid(row=0, column=0, sticky='w')
        self.cb_v = ttk.Combobox(r0, state='readonly', width=chars_for(200), font=FONTS['base'])
        self.cb_v.grid(row=0, column=1, padx=(px(3), px(20)))
        make_label(r0, "Établissement :").grid(row=0, column=2, sticky='w')
        self.cb_e = ttk.Combobox(r0, state='readonly', width=chars_for(300), font=FONTS['base'])
        self.cb_e.grid(row=0, column=3, sticky='ew', padx=(px(3), 0))
        self.cb_v.bind('<<ComboboxSelected>>', lambda e: self.on_ville_changed())
        self.cb_e.bind('<<ComboboxSelected>>', lambda e: self.on_etab_changed())

        r1 = tk.Frame(rech, bg=P['FormBg'])
        r1.pack(side='top', fill='x', padx=px(10), pady=(px(8), px(8)))
        r1.grid_columnconfigure(1, weight=1)
        make_label(r1, "N° de poste ou MAC :").grid(row=0, column=0, sticky='w')
        self.var_search = tk.StringVar()
        self.txt_search = make_entry(r1, self.var_search, 300)
        self.txt_search.grid(row=0, column=1, sticky='ew', padx=px(8), ipady=px(2))
        self.txt_search.bind('<Return>', lambda e: (self.do_find(), 'break')[-1])
        FlatBtn(r1, "➤ Rechercher", self.do_find, w=120, h=26).grid(row=0, column=2)
        FlatBtn(r1, "🔎 Poste libre...", self.app.trouver_poste_libre, w=130, h=26).grid(row=0, column=3, padx=(px(8), 0))

        grp = tk.LabelFrame(content, text="☎ Poste", bg=P['FormBg'], fg=P['Text'], font=FONTS['base'], bd=1, relief='groove')
        grp.grid(row=2, column=0, sticky='ew', padx=px(14), pady=(px(14), 0))
        self.lbl_brand = make_label(grp, "Marque : —")
        self.lbl_brand.grid(row=0, column=0, columnspan=3, sticky='w', padx=px(16), pady=(px(6), px(8)))
        make_label(grp, "IP téléphone :", anchor='e').grid(row=0, column=3, sticky='e', padx=(px(12), px(4)), pady=(px(6), px(8)))
        self.lbl_ip_tel = make_label(grp, "—", anchor='w')
        self.lbl_ip_tel.grid(row=0, column=4, sticky='w', pady=(px(6), px(8)))
        self.lbl_ip_tel.bind('<Button-1>', lambda e: ouvrir_telephone_web(self.lbl_ip_tel.cget('text'), not self.cur or self.cur.est_polycom))
        Tooltip(self.lbl_ip_tel, "Dernière IP connue du téléphone (index) : ouvre https://<IP> (Polycom) ou http://<IP> (Yealink, FlyingVoice) dans le navigateur")
        self.maj_ip_tel("")
        self.lbl_statut_tel = make_label(grp, "", anchor='w')
        self.lbl_statut_tel.grid(row=0, column=5, sticky='w', padx=(px(12), 0), pady=(px(6), px(8)))
        Tooltip(self.lbl_statut_tel, "Statut SIP du téléphone d'après le PBX (sip show peer) : en ligne, lent, hors ligne ou inconnu")
        self.var_user, self.var_mac, self.var_pass, self.var_srv1, self.var_version = (tk.StringVar() for _ in range(5))
        self.f_user = make_entry(grp, self.var_user, 110)
        self.f_mac = make_entry(grp, self.var_mac, 105)
        self.f_pass = make_entry(grp, self.var_pass, 110)
        self.f_srv1 = make_entry(grp, self.var_srv1, 105)
        self.lbl_version = make_label(grp, "Version :", anchor='e')
        self.cb_version = ttk.Combobox(grp, textvariable=self.var_version, width=chars_for(95), font=FONTS['base'])
        self.lbl_headset = make_label(grp, "Casque :", anchor='e')
        self.cb_headset = ttk.Combobox(grp, state='readonly', values=list(CASQUES_POLYCOM), width=chars_for(95), font=FONTS['base'])
        pad = dict(padx=(px(8), px(4)), pady=px(5))
        for r, (l1, e1, l2, e2) in enumerate([("Numéro de poste :", self.f_user, "MAC Address :", self.f_mac),
                                              ("SIP Secret :", self.f_pass, "IP serveur PBX :", self.f_srv1)], start=1):
            make_label(grp, l1, anchor='e').grid(row=r, column=0, sticky='e', **pad)
            e1.grid(row=r, column=1, sticky='w', ipady=px(2), pady=px(5))
            self.bouton_copier(grp, e1).grid(row=r, column=2, sticky='w', padx=(px(3), 0), pady=px(5))
            lb2 = make_label(grp, l2, anchor='e')
            lb2.grid(row=r, column=3, sticky='e', padx=(px(12), px(4)), pady=px(5))
            if l2.startswith("IP serveur"):
                lb2.configure(fg=LIGHT['Accent'], cursor='hand2', font=tkfont.Font(font=FONTS['base'], underline=True))
                lb2.bind('<Button-1>', lambda e: ouvrir_pbx_web(self.var_srv1.get(), self.var_user.get()))
                Tooltip(lb2, "Ouvrir http://<IP> dans le navigateur")
            e2.grid(row=r, column=4, sticky='w', ipady=px(2), pady=px(5))
            self.bouton_copier(grp, e2).grid(row=r, column=5, sticky='w', padx=(px(3), 0), pady=px(5))
        self.var_reboot_ancien = tk.BooleanVar(value=True)
        self.chk_reboot = tk.Checkbutton(grp, variable=self.var_reboot_ancien, bg=P['FormBg'], activebackground=P['FormBg'], fg=P['Text'],
                                         font=FONTS['base'], anchor='w', takefocus=0)
        self.chk_reboot.grid(row=4, column=0, columnspan=8, sticky='w', padx=px(16), pady=(0, px(6)))
        self.chk_reboot.grid_remove()
        pad_dest = dict(padx=(px(8), px(4)), pady=px(5))
        make_label(grp, "Ville :", anchor='e').grid(row=3, column=0, sticky='e', **pad_dest)
        self.cb_pv = ttk.Combobox(grp, state='disabled', width=chars_for(135), font=FONTS['base'])
        self.cb_pv.grid(row=3, column=1, columnspan=2, sticky='w', pady=px(5))
        make_label(grp, "Établissement :", anchor='e').grid(row=3, column=3, sticky='e', padx=(px(16), px(4)), pady=px(5))
        self.cb_pe = ttk.Combobox(grp, state='disabled', width=chars_for(240), font=FONTS['base'])
        self.cb_pe.grid(row=3, column=4, columnspan=4, sticky='w', pady=px(5))
        self.cb_pv.bind('<<ComboboxSelected>>', lambda e: self.on_poste_ville_changed())
        self.cb_pe.bind('<<ComboboxSelected>>', lambda e: self.maj_chk_reboot(), add='+')
        Tooltip(self.cb_pv, "Changer la ville ou l'établissement puis Enregistrer = déplacer les fichiers du poste")
        Tooltip(self.cb_pe, "Changer la ville ou l'établissement puis Enregistrer = déplacer les fichiers du poste")
        self.lbl_version.grid(row=1, column=6, sticky='e', padx=(px(16), px(4)), pady=px(5))
        self.cb_version.grid(row=1, column=7, sticky='w', pady=px(5), padx=(0, px(8)))
        self.lbl_headset.grid(row=2, column=6, sticky='e', padx=(px(16), px(4)), pady=px(5))
        self.cb_headset.grid(row=2, column=7, sticky='w', pady=px(5), padx=(0, px(8)))
        Tooltip(self.cb_version, "Version du firmware Polycom (dossier modeles\\ de l'établissement, ex. 6.4.7)")
        Tooltip(self.cb_headset, "Ajoute/retire les lignes de config du casque dans le fichier SIP (Polycom seulement)")

        lbls = tk.Frame(content, bg=P['FormBg'])
        lbls.grid(row=3, column=0, sticky='ew', padx=px(14), pady=(px(12), px(4)))
        lbls.grid_columnconfigure((0, 1), weight=1, uniform='cols')
        f_m = tk.Frame(lbls, bg=P['FormBg'])
        f_m.grid(row=0, column=0, sticky='ew')
        make_label(f_m, "Fichier maître (<MAC>.cfg) :").pack(side='left')
        FlatBtn(f_m, "📁 Ouvrir l'emplacement", self.do_open_location, w=164, h=24).pack(side='right')
        f_s = tk.Frame(lbls, bg=P['FormBg'])
        f_s.grid(row=0, column=1, sticky='ew', padx=(px(10), 0))
        make_label(f_s, "Fichier SIP (<MAC>-basic.cfg) — synchronisé avec les champs ci-dessus :").pack(side='left')
        self.btn_basic = FlatBtn(f_s, "📄 Emplacement du basic", self.do_open_basic, w=176, h=24)
        boxes = tk.Frame(content, bg=P['FormBg'])
        boxes.grid(row=4, column=0, sticky='nsew', padx=px(14))
        boxes.grid_columnconfigure((0, 1), weight=1, uniform='cols')
        boxes.grid_rowconfigure(0, weight=1)
        fm, self.tb_master = make_text_area(boxes, self.on_box_changed)
        fm.grid(row=0, column=0, sticky='nsew')
        fr, self.tb_raw = make_text_area(boxes, self.on_box_changed)
        fr.grid(row=0, column=1, sticky='nsew', padx=(px(10), 0))
        self.lbl_raw_status = make_label(content, "", anchor='w')
        self.lbl_raw_status.grid(row=5, column=0, sticky='ew', padx=px(14), pady=(px(4), px(4)))

        self.var_mac.trace_add('write', lambda *a: (self.validate_mac(), self.maj_chk_reboot()))
        self.var_user.trace_add('write', lambda *a: (self.validate_user(), self.sync_fields_to_box(), self.maj_chk_reboot()))
        self.var_pass.trace_add('write', lambda *a: self.sync_fields_to_box())
        self.var_srv1.trace_add('write', lambda *a: (self.validate_ip(), self.sync_fields_to_box(), self.maj_chk_reboot()))
        self.var_version.trace_add('write', lambda *a: self.sync_version_to_master())
        self.cb_headset.bind('<<ComboboxSelected>>', lambda e: self.sync_casque_to_box())

    def set_status(self, text):
        self.status.set(text)

    def msg(self, *a, **k):
        self.app.msg(*a, **k)

    @property
    def lbl_count(self):
        return self.app.lbl_count

    def selected_etab(self):
        i = self.cb_e.current()
        return None if i < 0 else self.etabs_list[i]

    def cur_path(self):
        v = self.cb_v.get()
        e = self.selected_etab()
        if v and e is not None:
            return self.d.etab_path(v, e)
        return None

    def load_villes(self):
        sel = self.cb_v.get()
        villes = self.d.villes()
        self.cb_v['values'] = villes
        if sel and sel in villes:
            self.on_ville_changed()
        elif sel:
            self.cb_v.set('')
            self.on_ville_changed()

    def fill_etabs(self, ville):
        self.etabs_list = self.d.etabs(ville) if ville else []
        self.cb_e['values'] = self.etabs_list
        self.est_plate = len(self.etabs_list) == 1 and self.etabs_list[0] == ''
        self.cb_e.configure(state='disabled' if self.est_plate else 'readonly')
        if self.est_plate:
            self.cb_e.current(0)
        else:
            self.cb_e.set('')

    def confirm_changer_ville_etab(self):
        if self.suppress_etab_events or not self.cur:
            return True
        if self.app.confirm_save_before("changer d'établissement", poste=True):
            return True
        v, e = self.d.ville_etab_from_path(self.cur_etab_path)
        self.select_ville_etab(v, e)
        return False

    def on_ville_changed(self):
        if not self.confirm_changer_ville_etab():
            return
        self.fill_etabs(self.cb_v.get())
        if self.suppress_etab_events:
            return
        self.clear_fields()
        self.set_status("Tape un n° de poste ou une MAC, puis Rechercher." if self.est_plate else "Choisis un établissement.")

    def on_etab_changed(self):
        if self.suppress_etab_events or not self.confirm_changer_ville_etab():
            return
        self.clear_fields()
        self.set_status("Tape un n° de poste ou une MAC, puis Rechercher.")

    def select_ville_etab(self, ville, etab):
        v_match = next((v for v in self.cb_v['values'] if v.lower() == ville.lower()), None)
        if not v_match:
            return False
        self.suppress_etab_events = True
        try:
            self.cb_v.set(v_match)
            self.fill_etabs(v_match)
            e_match = next((i for i in self.etabs_list if etab and i.lower() == etab.lower()), None)
            if e_match is None and len(self.etabs_list) == 1 and (not etab or etab.lower() == ville.lower()):
                e_match = self.etabs_list[0]
            if e_match is not None:
                self.cb_e.current(self.etabs_list.index(e_match))
        finally:
            self.suppress_etab_events = False
        return e_match is not None

    def sync_ville_etab_to_path(self, etab_path):
        try:
            etab, ville = leaf(etab_path), leaf(parent_dir(etab_path))
            if ville in self.cb_v['values']:
                self.suppress_etab_events = True
                try:
                    self.cb_v.set(ville)
                    self.fill_etabs(ville)
                    if etab in self.etabs_list:
                        self.cb_e.current(self.etabs_list.index(etab))
                finally:
                    self.suppress_etab_events = False
        except (tk.TclError, ValueError):
            self.suppress_etab_events = False

    def goto_depuis_index(self, ville, etab, recherche):
        if not str(recherche).strip():
            return
        if not self.app.confirm_save_before("charger un autre poste", poste=True, rac=True):
            return
        if not self.select_ville_etab(ville, etab):
            self.msg(f"« {format_ville_etab(ville, etab)} » introuvable dans les sources (déplacé ou supprimé depuis).", "Ouvrir depuis l'index", 'warning')
            return
        self.app.select_page('edit')
        self.var_search.set(recherche)
        self.app.confirmation_faite = True
        try:
            self.do_find()
        finally:
            self.app.confirmation_faite = False

    def live_box(self):
        return self.tb_raw if (self.cur and self.cur.defn and self.cur.defn['Folder']) else self.tb_master

    def set_fields_enabled(self, on):
        for e in (self.f_mac, self.f_user, self.f_pass, self.f_srv1):
            e.configure(state='normal' if on else 'disabled')
        mode = 'normal' if on else 'disabled'
        self.tb_raw.set_mode(mode)
        self.tb_master.set_mode(mode)
        self.btn_save.set_enabled(on)
        self.cb_pv.configure(state='readonly' if on else 'disabled')
        plat = bool(self.cb_pv.get()) and self.d.etabs(self.cb_pv.get()) == ['']
        self.cb_pe.configure(state='readonly' if on and not plat else 'disabled')
        if not on:
            self.cb_pv.set('')
            self.cb_pe.set('')
            self.cb_pe['values'] = []
            self.maj_btn_reboot(False)

    def remplir_destination(self, ville, etab):
        self.cb_pv['values'] = self.d.villes()
        self.cb_pv.set(ville)
        self.cb_pe['values'] = self.d.etabs(ville)
        self.cb_pe.set(etab)
        self.cb_pe.configure(state='disabled' if self.d.etabs(ville) == [''] else 'readonly')

    def on_poste_ville_changed(self):
        etabs = self.d.etabs(self.cb_pv.get())
        self.cb_pe['values'] = etabs
        self.cb_pe.set('')
        self.cb_pe.configure(state='disabled' if etabs == [''] else 'readonly')
        self.maj_chk_reboot()

    def destination_choisie(self):
        """(ville, etab) choisis dans le groupe Poste s'ils diffèrent de l'emplacement actuel, sinon None ; TcmError si incomplet."""
        if not self.cur:
            return None
        v0, e0 = self.d.ville_etab_from_path(self.cur_etab_path)
        v, e = self.cb_pv.get(), self.cb_pe.get()
        if (v, e) == (v0, e0):
            return None
        if not v or (e == '' and self.d.etabs(v) != ['']):
            raise TcmError("Choisis l'établissement de destination (ou remets l'emplacement d'origine).")
        return v, e

    def placer_msg_reboot(self, texte):
        if len(texte) > 45:
            self.lbl_reboot.place(relx=1.0, x=-px(14), y=px(38), anchor='ne')
        else:
            self.lbl_reboot.place(in_=self.btn_reboot, relx=0, rely=1.0, y=px(2))

    def bouton_copier(self, parent, champ):
        """Bouton qui copie le contenu du champ dans le presse-papiers."""
        def copier():
            b.configure(text="✔" if copier_presse_papiers(champ.get()) else "✖")
            b.after(900, lambda: b.configure(text="📋"))
        b = FlatBtn(parent, "📋", copier, w=26, h=22)
        Tooltip(b, "Copier le contenu du champ")
        return b

    def maj_btn_reboot(self, visible):
        self.msg_reboot.effacer()
        self.btn_basic.pack_forget()
        self.btn_reboot.pack_forget()
        if visible:
            self.btn_basic.pack(side='right')
            self.btn_reboot.pack(side='left', padx=(px(5), px(5)))
        self.maj_chk_reboot()

    def ancien_poste_a_redemarrer(self):
        """Ancien n° de poste si seul le n° de poste d'un Polycom a changé (MAC et emplacement inchangés, IP PBX valide), sinon None."""
        p = self.cur
        if not p or not p.est_polycom:
            return None
        mac_in, user_in, ip_in, ancien = self.var_mac.get().strip(), self.var_user.get().strip(), self.var_srv1.get().strip(), self.cur_user
        if not (test_user(user_in) and test_user(ancien) and user_in != ancien and test_pbx_ip(ip_in)):
            return None
        if mac_in and norm_mac(mac_in) != p.mac:
            return None
        try:
            if self.destination_choisie():
                return None
        except TcmError:
            return None
        return ancien

    def maj_chk_reboot(self):
        ancien = self.ancien_poste_a_redemarrer() if hasattr(self, 'chk_reboot') else None
        if ancien:
            self.chk_reboot.configure(text=f"Redémarrer le téléphone (ancien n° de poste {ancien}) après l'enregistrement")
            self.chk_reboot.grid()
        elif hasattr(self, 'chk_reboot'):
            self.chk_reboot.grid_remove()

    def do_refresh(self):
        if not self.app.confirm_save_before("rafraîchir", poste=True):
            return
        d = self.d
        d.load_plan()
        d.load_poste_index()
        self.app.update_qsearch_availability()
        if not self.cur:
            self.load_villes()
            self.set_status("Villes, plan de numérotation et index des postes rechargés.")
            return
        try:
            p = d.find_poste_rapide(self.cur_etab_path, self.cur.mac)
            if not p:
                raise TcmError("Poste introuvable à son emplacement.")
            self.load_poste_into_fields(p, self.cur_etab_path)
            self.set_status("Poste relu depuis le disque ; plan et index rechargés.")
        except (TcmError, OSError) as e:
            self.msg(f"Impossible de relire le poste :\r\n{e}", "Rafraîchir", 'warning')

    def do_close(self):
        if not self.app.confirm_save_before("fermer", poste=True, rac=True):
            return
        self.clear_fields()
        self.var_search.set('')
        self.app.rac.vider()
        self.set_status("Poste et raccourci fermés.")

    def do_open_location(self):
        p = self.cur
        try:
            if p and os.path.exists(p.master):
                subprocess.Popen(['explorer', '/select,', os.path.normpath(p.master)])
                return
            chemin = self.cur_path()
            if chemin and os.path.isdir(chemin):
                os.startfile(chemin)
                return
        except OSError as e:
            self.msg(f"Impossible d'ouvrir l'emplacement :\r\n{e}", "Ouvrir l'emplacement", 'error')
            return
        self.msg("Charge d'abord un poste, ou choisis un établissement.", "Ouvrir l'emplacement", 'warning')

    def do_open_basic(self):
        p = self.cur
        if p and p.field_file and p.field_file != p.master and os.path.exists(p.field_file):
            try:
                subprocess.Popen(['explorer', '/select,', os.path.normpath(p.field_file)])
            except OSError as e:
                self.msg(f"Impossible d'ouvrir l'emplacement :\r\n{e}", "Emplacement du basic", 'error')
            return
        self.msg("Le fichier basic de ce poste est introuvable.", "Emplacement du basic", 'warning')

    def mark_field(self, entry, ok):
        entry.configure(bg=LIGHT['Input'] if ok else '#ffcdcd', fg=LIGHT['Text'] if ok else '#780000')

    def validate_mac(self):
        t = self.var_mac.get().strip()
        self.mark_field(self.f_mac, t == '' or test_mac(norm_mac(t)))

    def validate_ip(self):
        t = self.var_srv1.get().strip()
        self.mark_field(self.f_srv1, t == '' or test_pbx_ip(t))

    def validate_user(self):
        t = self.var_user.get().strip()
        self.mark_field(self.f_user, t == '' or test_user(t))

    def on_box_changed(self):
        self.sync_box_to_fields()
        self.update_raw_validity()

    def sync_fields_to_box(self):
        box = self.live_box()
        if self.sync_guard or not self.cur or not box:
            return
        self.sync_guard = True
        try:
            defn = self.cur.defn
            style, t = defn['Style'], box.get_text()
            user = self.var_user.get()
            if user:
                for k in defn['UserKeys']:
                    t = set_field(t, k, user, style)
            t = set_field(t, defn['PassKey'], self.var_pass.get(), style)
            if self.var_srv1.get():
                t = set_field(t, defn['SrvKeys'][0], self.var_srv1.get(), style)
            if t != box.get_text():
                box.set_text(t, keep_caret=True)
            if defn['Folder'] and self.cur_master_path_user and user and user != self.cur_master_path_user:
                mt = re.sub(f"(extensions|Polycom)/x{re.escape(self.cur_master_path_user)}(?=[/\"])", lambda m: f"{m.group(1)}/x{user}",
                            self.tb_master.get_text(), flags=re.I)
                if mt != self.tb_master.get_text():
                    self.tb_master.set_text(mt)
                    self.cur_master_path_user = user
        finally:
            self.sync_guard = False

    def sync_version_to_master(self):
        if self.sync_guard or not self.cur or not self.cur.defn or not self.cur.defn['Folder']:
            return
        v = self.var_version.get().strip()
        if not v:
            return
        nt = set_polycom_version(self.tb_master.get_text(), v)
        if nt != self.tb_master.get_text():
            self.tb_master.set_text(nt)

    def sync_casque_to_box(self):
        if self.sync_guard or not self.cur or not self.cur.defn or not self.cur.defn['Folder']:
            return
        box, choix = self.live_box(), self.cb_headset.get()
        if not box or not choix:
            return
        t = remove_lignes_casque(box.get_text())
        if choix in CASQUES_POLYCOM:
            t = add_lignes_avant_fermeture(t, CASQUES_POLYCOM[choix])
        if t != box.get_text():
            box.set_text(t, keep_caret=True)

    def sync_box_to_fields(self):
        box = self.live_box()
        if self.sync_guard or not self.cur or not box:
            return
        self.sync_guard = True
        try:
            defn, t = self.cur.defn, box.get_text()
            style = defn['Style']
            self.var_user.set(get_field(t, defn['UserGet'], style) or '')
            self.var_pass.set(get_field(t, defn['PassKey'], style) or '')
            self.var_srv1.set(get_field(t, defn['SrvKeys'][0], style) or '')
        finally:
            self.sync_guard = False

    def update_raw_validity(self):
        box = self.live_box()
        if not self.cur or not box.get_text():
            self.lbl_raw_status.configure(text="")
            return
        ok, message = test_poste_config_text(box.get_text(), self.cur.defn['Style'])
        if ok:
            self.lbl_raw_status.configure(text=f"✓ {message}", fg='#1e8c1e')
        else:
            self.lbl_raw_status.configure(text=f"✗ {message}", fg='#c81e1e')

    def maj_ip_tel(self, ip):
        if hasattr(self, 'lbl_statut_tel'):
            self.lbl_statut_tel.configure(text="")
        ip = str(ip or '').strip()
        lien = test_ipv4(ip)
        self.lbl_ip_tel.configure(text=ip if lien or ip == 'Unknown' else "—", cursor='hand2' if lien else '',
                                  fg=LIGHT['Accent'] if lien else LIGHT['Text'],
                                  font=tkfont.Font(font=FONTS['base'], underline=lien))

    def maj_ip_tel_depuis_pbx(self, p):
        poste, pbx, mac = self.cur_user, self.cur_srv1, norm_mac(p.mac)
        if not (re.fullmatch(r'\d+', poste) and test_pbx_ip(pbx)):
            return
        mdp = self.app.obtenir_mdp_pbx()
        if not mdp:
            return
        res = []

        def tache():
            try:
                res.append(lire_ip_telephone(pbx, poste, mdp))
            except (OSError, subprocess.TimeoutExpired):
                res.append((-1, '', 'Délai dépassé.'))

        def attendre():
            if not res:
                self.app.root.after(200, attendre)
                return
            code, ip_tel, sortie = res[0]
            if code != 0:
                if message_echec_ssh(sortie) == "Mot de passe incorrect":
                    self.app.mdp_pbx = None
                self.set_status(f"IP du téléphone non lue : {message_echec_ssh(sortie)}")
                return
            if not self.cur or norm_mac(self.cur.mac) != mac:
                return
            ip_tel = ip_tel or 'Unknown'
            self.maj_ip_tel(ip_tel)
            texte, couleur = statut_telephone(sortie)
            self.lbl_statut_tel.configure(text=texte, fg=couleur)
            if self.d.ip_tel.get(mac) != ip_tel:
                self.d.ip_tel[mac] = ip_tel
                self.d.save_poste_index()

        threading.Thread(target=tache, daemon=True).start()
        self.app.root.after(200, attendre)

    def clear_fields(self):
        self.cur = None
        self.cur_etab_path = None
        self.cur_user = self.cur_raw_text = self.cur_master_text = self.cur_master_path_user = ""
        self.sync_guard = True
        try:
            for v in (self.var_mac, self.var_user, self.var_pass, self.var_srv1):
                v.set("")
            self.tb_raw.set_text("", notify=False)
            self.tb_raw.edit_reset()
            self.tb_master.set_text("", notify=False)
            self.tb_master.edit_reset()
            self.var_version.set("")
            self.cb_version['values'] = []
            self.cb_headset.set('')
        finally:
            self.sync_guard = False
        self.lbl_brand.configure(text="Marque : —")
        self.maj_ip_tel("")
        for w in (self.lbl_version, self.cb_version, self.lbl_headset, self.cb_headset):
            w.grid_remove()
        self.cb_version.configure(state='disabled')
        self.cb_headset.configure(state='disabled')
        self.set_fields_enabled(False)
        self.lbl_raw_status.configure(text="")
        self.lbl_count.configure(text="Aucun poste chargé")

    def load_poste_into_fields(self, p, etab_path):
        cur_user, cur_pass, cs1, ft = p.user, "", "", ""
        if os.path.exists(p.field_file):
            ft = read_text(p.field_file)
            ru = get_field(ft, p.defn['UserGet'], p.defn['Style'])
            if ru:
                cur_user = ru
            cur_pass = get_field(ft, p.defn['PassKey'], p.defn['Style'])
            cs1 = get_field(ft, p.defn['SrvKeys'][0], p.defn['Style'])
        else:
            self.msg(f"Le fichier SIP de ce poste est absent :\r\n{p.field_file}", "Poste", 'warning')
        self.cur, self.cur_etab_path = p, etab_path
        self.remplir_destination(*self.d.ville_etab_from_path(etab_path))
        self.cur_user, self.cur_pass, self.cur_srv1 = str(cur_user or ''), str(cur_pass or ''), str(cs1 or '')
        self.cur_raw_text = to_widget(ft)
        self.lbl_brand.configure(text=f"Marque : {p.brand}")
        self.maj_ip_tel(self.d.ip_tel.get(norm_mac(p.mac), ''))
        est_polycom = p.est_polycom
        self.sync_guard = True
        try:
            self.var_mac.set(p.mac)
            self.var_user.set(self.cur_user)
            self.var_pass.set(self.cur_pass)
            self.var_srv1.set(self.cur_srv1)
            self.tb_raw.set_mode('normal')
            self.tb_raw.set_text(to_widget(ft) if est_polycom else "", notify=False)
            self.tb_raw.edit_reset()
            self.cur_master_text = to_widget(read_text(p.master)) if os.path.exists(p.master) else ""
            self.cur_master_path_user = self.cur_user
            self.tb_master.set_mode('normal')
            self.tb_master.set_text(self.cur_master_text, notify=False)
            self.tb_master.edit_reset()
        finally:
            self.sync_guard = False
        self.set_fields_enabled(True)
        self.maj_btn_reboot(est_polycom)
        self.maj_ip_tel_depuis_pbx(p)
        self.f_mac.focus_set()
        self.tb_raw.set_mode('normal' if est_polycom else 'disabled')
        if est_polycom:
            for w in (self.lbl_version, self.cb_version, self.lbl_headset, self.cb_headset):
                w.grid()
            self.cb_version.configure(state='normal')
            self.cb_headset.configure(state='readonly')
            self.sync_guard = True
            try:
                self.cb_version['values'] = get_polycom_versions_dispo(etab_path, self.cur_master_text)
                self.var_version.set(get_polycom_version(self.cur_master_text) or '')
                self.cb_headset.set(get_casque_actuel(ft))
            finally:
                self.sync_guard = False
        else:
            for w in (self.lbl_version, self.cb_version, self.lbl_headset, self.cb_headset):
                w.grid_remove()
            self.cb_version.configure(state='disabled')
            self.cb_headset.configure(state='disabled')
        self.tb_master.set_mode('normal')
        self.update_raw_validity()
        self.set_status("Poste trouvé. Modifie les champs puis Enregistrer.")
        self.lbl_count.configure(text=f"Poste chargé : n° {cur_user} — MAC {p.mac}")
        self.app.rac.sync_from_poste(p)

    def is_modified(self):
        p = self.cur
        if not p:
            return False
        mac_in, user_in = self.var_mac.get().strip(), self.var_user.get().strip()
        if mac_in and norm_mac(mac_in) != p.mac:
            return True
        if user_in and user_in != self.cur_user:
            return True
        if (self.cb_pv.get(), self.cb_pe.get()) != self.d.ville_etab_from_path(self.cur_etab_path):
            return True
        box = self.live_box()
        if box and box.get_text() != self.cur_raw_text:
            return True
        return bool(p.defn and p.defn['Folder'] and p.master != p.field_file and self.tb_master.get_text() != self.cur_master_text)

    def find_poste_from_file(self, file):
        if not os.path.exists(file):
            raise TcmError("Fichier introuvable.")
        name, dirp = os.path.basename(file), os.path.dirname(file)
        m = re.match(r'^([0-9a-fA-F]{12})', name)
        if not m:
            raise TcmError("Nom de fichier inattendu.\r\nChoisis un fichier <MAC>.cfg ou <MAC>-basic.cfg.")
        mac, etab_path = m.group(1).lower(), dirp
        if re.match(r'^x\d+$', os.path.basename(dirp), re.I):
            ext_root = os.path.dirname(dirp)
            if re.match(r'^(extensions|Polycom)$', os.path.basename(ext_root), re.I):
                etab_path = os.path.dirname(ext_root)
        master = os.path.join(etab_path, f"{mac}.cfg")
        if not os.path.exists(master):
            raise TcmError(f"Fichier maître introuvable :\r\n{master}")
        return self.d.resolve_poste(Poste(mac, master), etab_path), etab_path

    def find_poste(self, path, q):
        p = self.d.find_poste_rapide(path, q)
        if p:
            return p
        popup = self.app.popup("Recherche en cours", f"Recherche du poste {q}...\r\n(peut prendre un moment sur un gros établissement)", cancel=True)
        try:
            i = 0
            for e in os.scandir(path):
                if not (e.is_file() and e.name.lower().endswith('.cfg')):
                    continue
                i += 1
                if i % 5 == 0:
                    popup.pump()
                    if popup.cancelled:
                        return None
                mac = os.path.splitext(e.name)[0].lower()
                if not re.match(r'^[0-9a-f]{12}$', mac):
                    continue
                try:
                    txt = read_text(e.path)
                except OSError:
                    continue
                b = detect_brand(txt)
                if not b or b == 'Polycom':
                    continue
                defn = BRANDS[b]
                u = get_field(txt, defn['UserGet'], defn['Style'])
                if str(u or '') == q:
                    return Poste(mac, e.path, brand=b, user=u, field_file=e.path, defn=defn)
        finally:
            popup.close()
        raise TcmError(f"Aucun poste n° {q} trouvé dans cet établissement.")

    def busy(self, on):
        self.app.root.configure(cursor='watch' if on else '')
        self.app.root.update_idletasks()

    def do_open(self):
        if not self.app.confirm_save_before("ouvrir un autre poste", poste=True, rac=True):
            return
        d = self.d
        kw = dict(parent=self.app.root, title="Ouvrir un poste — choisis le <MAC>.cfg ou le <MAC>-basic.cfg",
                  filetypes=[("Config téléphone (*.cfg)", "*.cfg"), ("Tous (*.*)", "*.*")])
        if d.remember_open_dir and self.last_open_dir and os.path.exists(self.last_open_dir):
            kw['initialdir'] = self.last_open_dir
        else:
            start = os.path.join(d.base, 'MRC')
            if os.path.exists(start):
                kw['initialdir'] = start
            elif os.path.exists(d.base):
                kw['initialdir'] = d.base
        fn = filedialog.askopenfilename(**kw)
        if not fn:
            return
        fn = os.path.normpath(fn)
        if d.remember_open_dir:
            self.last_open_dir = os.path.dirname(fn)
        self.busy(True)
        try:
            p, etab_path = self.find_poste_from_file(fn)
        except (TcmError, OSError) as e:
            self.busy(False)
            self.msg(str(e), "Ouvrir", 'warning')
            return
        finally:
            self.busy(False)
        self.sync_ville_etab_to_path(etab_path)
        self.var_search.set(p.mac)
        self.load_poste_into_fields(p, etab_path)

    def do_find(self):
        q = self.var_search.get()
        if not q.strip():
            self.msg("Entre un n° de poste ou une MAC.", "Rechercher", 'warning')
            return
        if not self.app.confirm_save_before("charger un autre poste", poste=True, rac=True):
            return
        path = self.cur_path()
        if not path:
            mac_norm = norm_mac(q)
            entree = self.d.mac_index.get(mac_norm) if test_mac(mac_norm) else None
            if not entree or not self.select_ville_etab(entree['Ville'], entree['Etablissement']):
                self.msg("Choisis d'abord une ville et un établissement (ou tape une MAC connue de l'index -- menu Édition > Reconstruire les index).", "Rechercher", 'warning')
                return
            path = self.cur_path()
        self.busy(True)
        try:
            p = self.find_poste(path, q.strip())
        except (TcmError, OSError) as e:
            self.clear_fields()
            self.set_status("Introuvable.")
            self.busy(False)
            self.msg(str(e), "Rechercher", 'warning')
            return
        finally:
            self.busy(False)
        if not p:
            self.set_status("Recherche annulée.")
            return
        self.load_poste_into_fields(p, path)

    def do_save(self):
        if not self.cur:
            self.msg("Cherche d'abord un poste.", "Enregistrer", 'warning')
            return
        p, path, d = self.cur, self.cur_etab_path, self.d
        try:
            mac_in, user_in, ip_in = self.var_mac.get().strip(), self.var_user.get().strip(), self.var_srv1.get().strip()
            if not test_mac(norm_mac(mac_in)):
                self.msg(f"MAC invalide : « {mac_in} ».\r\nElle doit contenir 12 caractères hexadécimaux (0-9, a-f).", "Enregistrer", 'warning')
                self.f_mac.focus_set()
                return
            if user_in != '' and not test_user(user_in):
                self.msg(f"Numéro de poste invalide : « {user_in} ».\r\nUniquement des chiffres.", "Enregistrer", 'warning')
                self.f_user.focus_set()
                return
            if ip_in != '' and not test_pbx_ip(ip_in):
                self.msg(f"IP serveur PBX invalide : « {ip_in} ».\r\nElle doit être de la forme 10.x.x.x (chaque nombre 0-255).", "Enregistrer", 'warning')
                self.f_srv1.focus_set()
                return
            live = self.live_box()
            ok, message = test_poste_config_text(live.get_text(), p.defn['Style'])
            if not ok:
                if not self.app.ask_yes_no(f"Le contenu du fichier ne semble pas valide :\r\n{message}\r\n\r\nLe téléphone risque de rejeter ce fichier. Enregistrer quand même ?", "Enregistrer", default_no=True):
                    return
            nm = mac_in if mac_in and norm_mac(mac_in) != p.mac else ""
            nu = user_in if user_in and user_in != self.cur_user else ""
            raw_changed = live.get_text() != self.cur_raw_text
            master_changed = bool(p.defn and p.defn['Folder'] and p.master != p.field_file and self.tb_master.get_text() != self.cur_master_text)
            dest = self.destination_choisie()
            if not (nm or nu or raw_changed or master_changed or dest):
                self.msg("Aucun changement.", "Enregistrer")
                return
            if dest:
                v1, e1 = d.ville_etab_from_path(path)
                txt = f"Déplacer le poste de {format_ville_etab(v1, e1)} vers {format_ville_etab(*dest)} ?\r\nLes fichiers seront retirés de l'ancien emplacement."
                ip_dst = d.get_pbx_ip(*dest)
                if ip_dst and ip_dst != ip_in:
                    txt += f"\r\n\r\nLe PBX de la destination est {ip_dst} ; l'IP serveur du poste ({ip_in or 'vide'}) n'est pas modifiée."
                if not self.app.ask_yes_no(txt, "Déplacer", 'question', default_no=True):
                    return
            ancien_poste = self.ancien_poste_a_redemarrer() if self.var_reboot_ancien.get() else None
            res = d.set_poste_core(path, p, new_mac=nm, new_user=nu, raw_text=live.get_text(),
                                   master_text=self.tb_master.get_text() if master_changed else "")
            if nm or nu:
                ville, etab = d.ville_etab_from_path(path)
                if nm:
                    d.remove_mac_entry(p.mac, False)
                    d.set_mac_entry(res['Mac'], ville, etab, True)
                final_user = nu or p.user
                if final_user:
                    if nu and p.user and p.user != final_user:
                        d.remove_poste_entry(p.user, False)
                    d.set_poste_entry(final_user, res['Mac'], ville, etab, True)
            if dest:
                dst = d.etab_path(*dest)
                d.deplacer_poste_core(d.find_poste_rapide(path, res['Mac']), path, dst)
                d.set_mac_entry(res['Mac'], *dest, True)
                final_user = nu or p.user
                if final_user:
                    d.set_poste_entry(final_user, res['Mac'], *dest, True)
                res['Changes'].append(f"déplacé vers {format_ville_etab(*dest)}")
                path = dst
                self.sync_ville_etab_to_path(dst)
            d.log_action("Enregistrer", f"MAC={res['Mac']}; {'; '.join(res['Changes'])}")
            self.msg("Enregistré :\r\n - " + "\r\n - ".join(res['Changes']), "Enregistrer")
            self.var_search.set(res['Mac'])
            try:
                self.load_poste_into_fields(d.find_poste_rapide(path, res['Mac']), path)
            except (TcmError, OSError):
                self.clear_fields()
            if ancien_poste:
                self.app.redemarrer_telephone(ip_in, ancien_poste, self.msg_reboot.montrer)
        except (TcmError, OSError) as e:
            self.msg(f"Erreur : {e}", "Enregistrer", 'error')

    def choose_brand(self):
        dlg = make_dialog(self.app.root, "Modèle", 260, 130)
        cb = ttk.Combobox(dlg, state='readonly', values=list(BRANDS), font=FONTS['base'])
        cb.current(0)
        cb.place(x=px(20), y=px(20), width=px(200))

        def ok():
            dlg.result = cb.get()
            dlg.destroy()
        FlatBtn(dlg, "➡ Suivant", ok, w=90).place(x=px(130), y=px(55))
        dlg.bind('<Return>', lambda e: ok())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()
        return dlg.result

    def show_extra_lines_dialog(self, contexte, extra):
        dlg = make_dialog(self.app.root, "Configuration supplémentaire détectée", 560, 400, resizable=True)
        tk.Label(dlg, text=f"Ce poste ({contexte}) contient des lignes qui ne font pas partie du modèle standard\n(ex : 2e ligne SIP, sonnerie personnalisée). Elles seront ajoutées telles quelles\nà la fin du nouveau fichier. Tu peux les modifier ou les vider ci-dessous. OK = conserver.",
                 bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], justify='left', anchor='nw').place(x=px(12), y=px(10), width=px(536), height=px(55))
        bar, _ = button_bar(dlg, [("✔ OK", lambda: ok(), 110), ("✖ Annuler", dlg.destroy, 110)], pad_right=12)
        fr, tb = make_text_area(dlg, wrap='none')
        fr.pack(side='top', fill='both', expand=True, padx=px(12), pady=(px(70), px(0)))
        tb.insert('1.0', to_widget(extra))

        def ok():
            dlg.result = tb.get('1.0', 'end-1c')
            dlg.destroy()
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()
        return dlg.result

    def do_create(self):
        app, d = self.app, self.d
        if not app.confirm_save_before("créer un autre poste", poste=True, rac=True):
            return
        path = self.cur_path()
        if not path:
            self.msg("Choisis d'abord une ville et un établissement.", "Créer", 'warning')
            return
        brand = self.choose_brand()
        if not brand:
            return
        flds = [dict(Name='mac', Label="MAC Address", Value=""), dict(Name='user', Label="Numéro de poste", Value=""),
                dict(Name='pass', Label="SIP Secret", Value=""), dict(Name='srv1', Label="IP serveur PBX", Value=d.get_pbx_ip(*d.ville_etab_from_path(path)))]
        r = app.input_form(f"Créer un poste {brand}", flds, 420)
        if not r:
            return
        if not test_mac(norm_mac(r['mac'])):
            self.msg(f"MAC invalide : « {r['mac']} ».\r\n12 caractères hexadécimaux (0-9, a-f).", "Créer", 'warning')
            return
        if not test_user(r['user']):
            self.msg(f"Numéro de poste invalide : « {r['user']} ».\r\nUniquement des chiffres.", "Créer", 'warning')
            return
        if r['srv1'] != '' and not test_pbx_ip(r['srv1']):
            self.msg(f"IP serveur PBX invalide : « {r['srv1']} ».\r\nElle doit être de la forme 10.x.x.x.", "Créer", 'warning')
            return
        ville, etab = d.ville_etab_from_path(path)
        chk = d.test_poste_dans_plan(r['user'], ville, etab)
        if chk and not chk[0]:
            if not app.ask_yes_no(f"{chk[1]}\r\n\r\nCréer quand même ?", "Créer", default_no=True):
                return
        try:
            mac = norm_mac(r['mac'])
            defn = BRANDS[brand]
            master = os.path.join(path, f"{mac}.cfg")
            basic = os.path.join(ext_root(path), f"x{r['user']}", f"{mac}-basic.cfg") if defn['Folder'] else None
            extra_master = extra_basic = ""
            anciens = d.old_mac_files(path, mac)
            ancienne_mac = d.ancien_poste_mac(path, r['user'], mac)
            ancien_files = d.ancien_poste_files(path, ancienne_mac) if ancienne_mac else []
            rel = lambda f: f[len(path.rstrip('\\')):].lstrip('\\')
            if os.path.exists(master) or anciens or ancien_files:
                lst = ([master] if os.path.exists(master) else []) + anciens
                txt = ""
                if lst:
                    txt += f"Un poste avec la MAC {mac} existe déjà dans cet établissement.\r\n\r\nCréer le poste va écraser / supprimer :\r\n" + "\r\n".join("  - " + rel(f) for f in lst) + "\r\n\r\n"
                if ancien_files:
                    txt += f"Le poste {r['user']} utilisait l'ancienne MAC {ancienne_mac}. Ses fichiers seront supprimés (ainsi que son entrée dans l'index) :\r\n" + "\r\n".join("  - " + rel(f) for f in ancien_files) + "\r\n\r\n"
                txt += "(Les fichiers d'une autre MAC dans extensions\\x***** sont conservés ; un dossier vide est supprimé.)\r\n\r\nContinuer ?"
                if not app.ask_yes_no(txt, "Créer", default_no=True):
                    return
            if os.path.exists(master) or (basic and os.path.exists(basic)):
                t_master, t_basic = d.poste_template_texts(defn, r['user'], r['pass'], r['srv1'], "")
                if os.path.exists(master):
                    found = get_extra_lines(read_text(master), t_master, defn['Style'])
                    if found:
                        extra_master = self.show_extra_lines_dialog(f"{mac}.cfg — fichier maître", found)
                        if extra_master is None:
                            return
                if basic and os.path.exists(basic):
                    found = get_extra_lines(read_text(basic), t_basic, defn['Style'])
                    if found:
                        extra_basic = self.show_extra_lines_dialog(f"{mac}-basic.cfg — fichier SIP", found)
                        if extra_basic is None:
                            return
            res = d.new_poste_core(path, brand, r['mac'], r['user'], r['pass'], r['srv1'], "", extra_master, extra_basic)
            ville, etab = d.ville_etab_from_path(path)
            if ancienne_mac:
                d.remove_ancien_poste(path, ancienne_mac)
            d.set_mac_entry(res['Mac'], ville, etab, True)
            d.remove_poste_index_for_mac(res['Mac'], r['user'], False)
            d.set_poste_entry(r['user'], res['Mac'], ville, etab, True)
            mm = "Poste créé :\r\n" + "\r\n".join(res['Files'])
            d.log_action("Créer", f"MAC={res['Mac']}; N°={r['user']}; {ville}/{etab}; Marque={brand}")
            self.msg(mm, "Créer")
            self.var_search.set(res['Mac'])
            try:
                self.load_poste_into_fields(d.find_poste_rapide(path, res['Mac']), path)
            except (TcmError, OSError):
                pass
        except (TcmError, OSError) as e:
            self.msg(f"Erreur : {e}", "Créer", 'error')

    def do_delete(self):
        if not self.cur:
            self.msg("Cherche d'abord un poste à supprimer.", "Supprimer", 'warning')
            return
        p, d = self.cur, self.d
        if not self.app.ask_yes_no(f"Supprimer le poste {p.mac} (n° {p.user}) ?\r\nLes fichiers de config seront supprimés.", "Supprimer", default_no=True):
            return
        try:
            rm = d.remove_poste_core(p)
            d.remove_mac_entry(p.mac)
            if p.user:
                d.remove_poste_entry(p.user)
            d.log_action("Supprimer", f"MAC={p.mac}; N°={p.user}")
            self.msg(f"{len(rm)} fichier(s) supprimé(s).", "Supprimer")
            self.clear_fields()
            self.var_search.set("")
            self.set_status("Poste supprimé.")
        except (TcmError, OSError) as e:
            self.msg(f"Erreur : {e}", "Supprimer", 'error')


    def do_reboot(self):
        ip, poste = self.var_srv1.get().strip(), self.var_user.get().strip()
        if not self.cur or not test_pbx_ip(ip) or not test_user(poste):
            self.msg("Il faut un n° de poste et une IP de PBX valides.", "Redémarrer", 'warning')
            return
        self.app.redemarrer_telephone(ip, poste, self.msg_reboot.montrer)

    def do_export(self):
        if not self.cur:
            self.msg("Aucun poste chargé à exporter.", "Exporter", 'warning')
            return
        p = self.cur
        fichiers = [p.master]
        if p.defn and p.defn['Folder'] and p.field_file and p.field_file != p.master:
            fichiers.append(p.field_file)
        self.app.export_fichiers(fichiers, "Exporter")

    def show_csv_preview(self, rows):
        dlg = make_dialog(self.app.root, "Aperçu de l'import — vérifie avant de créer", 940, 520, resizable=True, minsize=(620, 360))
        n_new = sum(1 for r in rows if r['Valid'] and not r['Ecrase'])
        n_old = sum(1 for r in rows if r['Valid'] and r['Ecrase'])
        n_bad = sum(1 for r in rows if not r['Valid'])
        tk.Label(dlg, text=f"{len(rows)} ligne(s) : {n_new} nouveau(x), {n_old} écrasement(s), {n_bad} ignorée(s).", bg=LIGHT['FormBg'],
                 fg=LIGHT['Text'], font=FONTS['base'], anchor='w').pack(side='top', fill='x', padx=px(12), pady=px(8))
        n_tot = n_new + n_old
        ok_text = f"✔ Créer {n_tot} poste(s)" + (f" (dont {n_old} écrasement(s))" if n_old else "")
        if n_tot == 0:
            ok_text = "✖ Rien à créer"

        def ok():
            dlg.result = True
            dlg.destroy()
        bar, btns = button_bar(dlg, [(ok_text, ok, max(110, len(ok_text) * 8 + 20)), ("✖ Annuler", dlg.destroy, 110)], pad_right=12)
        if n_tot == 0:
            btns[0].set_enabled(False)
        cols = ("État", "Destination", "Modèle", "Numéro de poste", "MAC Address", "SIP Secret", "IP serveur PBX")
        gp = dict(bg=LIGHT['Grid'], alt=LIGHT['Grid'], fg=LIGHT['Text'], headbg=LIGHT['ToolbarBg'], line=LIGHT['Border'], selbg=LIGHT['Hover'],
                  selfg=LIGHT['Text'], muted=LIGHT['Muted'])
        data = []
        for r in rows:
            etat = f"Ignoré — {r['Note']}" if not r['Valid'] else ("Écrase (ancien poste remplacé)" if r['Ecrase'] else "Nouveau")
            data.append([etat, r['Dest'], r['Brand'], r['User'], r['Mac'], r['Secret'], r['Pbx']])
        gt = GridTable(dlg, gp, cols, [130, 240, 90, 120, 140, 150, 120], name='Csv', new_row=False)
        gt.read_only = True
        gt.pack(side='top', fill='both', expand=True)
        gt.set_data(data)
        gt.tree.tag_configure('bad', foreground=LIGHT['Muted'])
        gt.tree.tag_configure('warn', foreground=LIGHT['Warn'])
        for i, r in enumerate(rows):
            if not r['Valid']:
                gt.tree.item(str(i), tags=('bad',))
            elif r['Ecrase']:
                gt.tree.item(str(i), tags=('warn',))
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()
        return bool(dlg.result)

    def do_import_csv(self):
        app, d = self.app, self.d
        if not proposer_modele_csv(app, 'postes'):
            return
        fn = filedialog.askopenfilename(parent=app.root, title="Importer un CSV — création en lot",
                                        filetypes=[("CSV (*.csv)", "*.csv"), ("Tous (*.*)", "*.*")])
        if not fn:
            return
        try:
            lines = lignes_csv(app, fn, "Import CSV")
            if lines and lines[0].split(';')[0].strip().lower() == 'dossier':
                lines = lines[1:]
        except OSError as e:
            app.msg(f"Lecture CSV échouée : {e}", "Import CSV", 'error')
            return
        if not lines:
            app.msg("CSV vide.", "Import CSV", 'warning')
            return
        rows = []
        popup = app.popup("Import CSV", f"Lecture du fichier CSV en cours...\r\n0 / {len(lines)}", cancel=True)
        annule = False
        try:
            for i, line in enumerate(lines):
                if i % 5 == 0:
                    popup.set_text(f"Lecture du fichier CSV en cours...\r\n{i} / {len(lines)}")
                    popup.pump()
                    if popup.cancelled:
                        annule = True
                        break
                c = line.split(';')
                if len(c) < 7:
                    continue
                mac = c[5].strip()
                valid = bool(re.match(r'^[0-9a-f]{12}$', norm_mac(mac), re.I))
                dest, brand = c[0].strip().lstrip('\\/'), norm_brand(c[1].strip())
                if os.path.basename(d.base.rstrip('\\/')).lower() == 'mrc':
                    dest = re.sub(r'^MRC([\\/]|$)', '', dest, flags=re.I)
                secret, pbx, user = c[2].strip(), c[3].strip(), c[6].strip()
                ecrase = False
                if valid:
                    try:
                        etab_path = os.path.join(d.base, dest)
                        ecrase = os.path.exists(os.path.join(etab_path, f"{mac}.cfg")) or bool(d.ancien_poste_mac(etab_path, user, mac))
                    except OSError:
                        pass
                rows.append(dict(Line=i + 1, Dest=dest, Brand=brand, Mac=mac, User=user, Secret=secret, Pbx=pbx, Valid=valid, Ecrase=ecrase,
                                 Note="" if valid else "MAC invalide"))
        finally:
            popup.close()
        if annule:
            app.msg("Import annulé pendant la lecture du CSV.", "Import CSV", 'warning')
            return
        if not rows:
            app.msg("Aucune ligne exploitable dans le CSV.", "Import CSV", 'warning')
            return
        if not self.show_csv_preview(rows):
            return
        ok, errs, import_annule = 0, [], False
        a_traiter = [r for r in rows if r['Valid']]
        self.busy(True)
        popup = app.popup("Import CSV", f"Importation en cours...\r\n0 / {len(a_traiter)}", cancel=True)
        try:
            mac_touche = poste_touche = False
            for n, r in enumerate(a_traiter, 1):
                if n % 3 == 0:
                    popup.pump()
                    if popup.cancelled:
                        import_annule = True
                        break
                popup.set_text(f"Importation en cours...\r\n{n} / {len(a_traiter)} -- {r['Mac']}")
                try:
                    etab_path = os.path.join(d.base, r['Dest'])
                    ancienne_mac = d.ancien_poste_mac(etab_path, r['User'], r['Mac'])
                    res = d.new_poste_core(etab_path, r['Brand'], r['Mac'], r['User'], r['Secret'], r['Pbx'])
                    ville, etab = d.ville_etab_from_path(etab_path)
                    if ancienne_mac:
                        d.remove_ancien_poste(etab_path, ancienne_mac)
                        mac_touche = True
                    d.set_mac_entry(res['Mac'], ville, etab, False)
                    mac_touche = True
                    d.remove_poste_index_for_mac(res['Mac'], r['User'], False)
                    poste_touche = True
                    if r['User']:
                        d.set_poste_entry(r['User'], res['Mac'], ville, etab, False)
                        poste_touche = True
                    ok += 1
                except (TcmError, OSError) as e:
                    errs.append(f"Ligne {r['Line']} ({r['Mac']}) : {e}")
            if mac_touche:
                d.save_mac_index()
            if poste_touche:
                d.save_poste_index()
        finally:
            self.busy(False)
            popup.close()
        m = f"{ok} poste(s) créé(s)."
        if import_annule:
            m += "\r\n\r\n⚠ Import annulé -- les postes déjà créés avant l'annulation restent créés (rien n'est défait)."
        if errs:
            m += f"\r\n\r\n{len(errs)} erreur(s) :\r\n" + "\r\n".join(errs[:15])
        d.log_action("Import CSV", f"{ok} créé(s), {len(errs)} erreur(s)" + (", annulé" if import_annule else ""))
        app.msg(m, "Import CSV", 'warning' if (errs or import_annule) else 'info')
        self.load_villes()


RAC_TYPES = ("texte", "numérique", "binaire")
RAC_COLS_FIXES = ("fn", "ln", "ct", "sd")
RAC_COLS_DEFAUT = [["fn", "texte"], ["ln", "texte"], ["ct", "texte"], ["sd", "numérique"], ["rt", "texte"], ["ol", "binaire"], ["ad", "binaire"],
                   ["ar", "binaire"], ["bw", "binaire"], ["bb", "binaire"], ["loc", "binaire"]]


def rac_defaut(nom, type_):
    if nom in ("fn", "ln", "ct"):
        return " "
    if nom == "sd":
        return ""
    if nom == "rt":
        return "ringerdefault"
    return "0" if type_ in ("binaire", "numérique") else ""


def rac_largeur(nom, type_):
    return {"fn": 220, "ln": 220, "ct": 220, "rt": 180}.get(nom) or (150 if type_ == "texte" else 55)


class RacPage:
    def __init__(self, app, parent):
        self.app, self.d = app, app.d
        self.charger_colonnes()
        self.modified = False
        self.fichier = None
        self.last_dir = ""
        self.undo_stack = []
        self.sort_state = {}
        self.managed = []
        P = RAC
        self.frame = tk.Frame(parent, bg=P['FormBg'])
        self.frame.pack(fill='both', expand=True)
        self.status = StatusBar(self.frame, P['StatusBg'], P['StatusText'], P['MutedText'], f"{APPNAME} v{VERSION} {STAGE} — Python Mobile")
        self.status.pack(side='bottom', fill='x')

        hdr = tk.Frame(self.frame, bg=P['HeaderBg'], height=px(54))
        hdr.pack_propagate(False)
        hdr.pack(side='top', fill='x')
        tk.Frame(hdr, bg=P['HeaderBorder'], height=2).pack(side='bottom', fill='x')
        tk.Label(hdr, text="MAC :", bg=P['HeaderBg'], fg=P['Text'], font=FONTS['base']).place(x=px(14), y=px(19))
        self.var_mac = tk.StringVar()
        self.txb_mac = self._entry(hdr, self.var_mac, 160)
        self.txb_mac.place(x=px(60), y=px(15), height=px(24))
        self.lbl_rows = tk.Label(hdr, text="0 entrée", bg=P['HeaderBg'], fg=P['Text'], font=FONTS['base'])
        self.lbl_rows.place(relx=1.0, x=-px(14), y=px(19), anchor='ne')

        tbp = tk.Frame(self.frame, bg=P['ToolbarBg'], height=px(160))
        tbp.pack_propagate(False)
        tbp.pack(side='top', fill='x')
        tk.Frame(tbp, bg=P['ToolbarBorder'], height=1).pack(side='bottom', fill='x')
        self._build_toolbar(tbp)

        srch = tk.Frame(self.frame, bg=P['SearchBg'], height=px(46))
        srch.pack_propagate(False)
        srch.pack(side='top', fill='x')
        tk.Frame(srch, bg=P['SearchBorder'], height=1).pack(side='bottom', fill='x')
        tk.Label(srch, text="Recherche :", bg=P['SearchBg'], fg=P['Text'], font=FONTS['base']).place(x=px(12), y=px(15))
        self.var_search = tk.StringVar()
        self.txb_search = self._entry(srch, self.var_search, 230)
        self.txb_search.place(x=px(96), y=px(12), height=px(24))
        self.var_search.trace_add('write', lambda *a: self.update_filter())
        bx = FlatBtn(srch, "x", lambda: self.var_search.set(''), w=26, h=27, rac=True, font=FONTS['btn_small'])
        bx.place(x=px(331), y=px(9))
        self.lbl_count = tk.Label(srch, text="", bg=P['SearchBg'], fg=P['MutedText'], font=FONTS['base'])
        self.lbl_count.place(x=px(362), y=px(15))

        gp = dict(bg=P['GridBg'], alt=P['GridAltRow'], fg=P['Text'], headbg=P['GridHeaderBg'], line=P['GridLine'],
                  selbg=P['GridSelectionBg'], selfg=P['GridSelectionText'])
        self.grid = GridTable(self.frame, gp, self.COLS, self.WIDTHS, name='Rac', on_header=self.on_header_click, on_edit=self.cellule_modifiee,
                              drag=dict(start=self.snapshot, drop=self.on_drop))
        self.grid.pack(side='top', fill='both', expand=True)
        self.grid.tree.bind('<Delete>', lambda e: (self.supprimer(), 'break')[-1])
        self.grid.tree.bind('<Control-z>', lambda e: (self.undo(), 'break')[-1])
        self.grid.tree.bind('<Control-c>', lambda e: (self.copier_lignes(), 'break')[-1])

    def _entry(self, parent, var, w):
        return tk.Entry(parent, textvariable=var, width=chars_for(w), relief='solid', bd=1, bg=RAC['InputBg'], fg=RAC['Text'],
                        disabledbackground=RAC['InputDisabledBg'], disabledforeground=RAC['InputDisabledText'],
                        insertbackground=RAC['Text'], highlightthickness=0, font=FONTS['base'])

    def _build_toolbar(self, tbp):
        P = RAC
        bw, y1, y2 = 112, 26, 57

        def btn(text, cmd, managed=True):
            b = FlatBtn(tbp, text, cmd, w=bw, h=28, rac=True)
            if managed:
                self.managed.append(b)
            return b
        b_new, b_open = btn("🆕 Nouveau", self.nouveau, False), btn("📂 Ouvrir  F9", self.ouvrir, False)
        b_refresh = btn("↻ Rafraîchir", self.rafraichir, False)
        b_delfile = btn("🗑 Suppr. fichier", self.supprimer_fichier, False)
        b_save, b_imp = btn("💾 Sauvegarder", self.sauvegarder), btn("📥 Import CSV", self.import_csv)
        b_impm = btn("📥 Import multi", self.import_csv_multi, False)
        b_ins, b_dup = btn("➕ Insérer", self.inserer), btn("📑 Dupliquer", self.dupliquer)
        b_del, b_undo = btn("🗑 Supprimer", self.supprimer), btn("↩ Annuler  ^Z", self.undo, False)
        b_cfg, b_expf = btn("⚙ Config SD", self.config_sd), btn("📤 Export fichier", self.exporter_fichier)
        b_exp = btn("📤 Export CSV", self.export_csv)
        b_reb = btn("🔁 Redémarrer", self.do_reboot, False)
        self.lbl_reboot = tk.Label(tbp, text="", bg=P['ToolbarBg'], font=FONTS['base'], anchor='w')
        self.msg_reboot = MessageTemporaire(self.lbl_reboot, lambda texte: self.lbl_reboot.place(in_=b_reb, relx=0, rely=1.0, y=px(2)))
        b_bw1, b_bw0 = btn("✅ BW = 1", lambda: self.set_bw("1", False)), btn("⬜ BW = 0", lambda: self.set_bw("0", False))
        b_s1, b_s0 = btn("✅ Sél. = 1", lambda: self.set_bw("1", True)), btn("⬜ Sél. = 0", lambda: self.set_bw("0", True))
        x = 8
        for titre, r1, r2 in (("FICHIER", [b_new, b_open, b_refresh, b_delfile], [b_save, b_imp, b_impm]), ("ÉDITION", [b_ins, b_dup], [b_del, b_undo]),
                              ("OUTILS", [b_cfg, b_expf], [b_exp, b_reb]), ("BW", [b_bw1, b_s1], [b_bw0, b_s0])):
            tk.Label(tbp, text=titre, bg=P['ToolbarBg'], fg=P['GroupLabel'], font=FONTS['small_bold']).place(x=px(x), y=px(8))
            for row, y in ((r1, y1), (r2, y2)):
                for i, b in enumerate(row):
                    b.place(x=px(x + i * (bw + 3)), y=px(y))
            gw = max(len(r1), len(r2)) * (bw + 3) - 3
            x += gw + 20
            tk.Frame(tbp, bg=P['Separator'], width=1).place(x=px(x - 10), y=px(10), width=1, height=px(78))
            x += 10
        y_col = y2 + 28 + 14
        tk.Label(tbp, text="COLONNES", bg=P['ToolbarBg'], fg=P['GroupLabel'], font=FONTS['small_bold']).place(x=px(8), y=px(y_col))
        self.tbp, self.y_col = tbp, y_col
        self._build_checks()

    def _build_checks(self, visibles=None):
        P = RAC
        for w in getattr(self, 'checks', []) + getattr(self, 'col_btns', []):
            w.destroy()
        self.col_vars, self.checks, self.col_btns = [], [], []
        tbp, y_col = self.tbp, self.y_col
        for i, c in enumerate(self.COLS):
            v = tk.BooleanVar(value=visibles is None or c in visibles)
            ck = tk.Checkbutton(tbp, text=c, variable=v, command=lambda i=i: self.on_check(i), indicatoron=False, selectcolor=P['ButtonPressed'],
                                bg=P['ButtonBg'], activebackground=P['ButtonHover'], font=FONTS['base'], bd=1, relief='raised', takefocus=0,
                                highlightthickness=1, highlightbackground=P['ButtonBorder'], padx=0)
            ck.place(x=px(8 + i * 53), y=px(y_col + 16), width=px(50), height=px(26))
            self.col_vars.append(v)
            self.checks.append(ck)
            if getattr(self, 'ctrl_on', True) is False:
                ck.configure(state='disabled')
        x = 8 + len(self.COLS) * 53 + 6
        for texte, cmd, tip in (("+", self.ajouter_colonne, "Ajouter une colonne (texte, numérique ou binaire)"),
                                ("−", self.retirer_colonne, "Retirer une colonne")):
            b = FlatBtn(tbp, texte, cmd, w=34, h=26, rac=True)
            Tooltip(b, tip)
            b.place(x=px(x), y=px(y_col + 16))
            x += 39
            self.col_btns.append(b)
        self.update_checkbox_colors()

    def charger_colonnes(self):
        spec = RAC_COLS_DEFAUT
        try:
            f = self.d.rac_colonnes_file
            if f.exists():
                lu = [[str(n), str(t)] for n, t in json.loads(read_text(f))['Colonnes']]
                if all(c in [n for n, _ in lu] for c in RAC_COLS_FIXES) and all(t in RAC_TYPES for _, t in lu):
                    spec = lu
        except (OSError, ValueError, TypeError, KeyError, AttributeError):
            pass
        self.appliquer_colonnes(spec)

    def appliquer_colonnes(self, spec):
        self.spec = [list(c) for c in spec]
        self.COLS = [n for n, _ in self.spec]
        self.WIDTHS = [rac_largeur(n, t) for n, t in self.spec]
        self.DEFS = [rac_defaut(n, t) for n, t in self.spec]

    def dialogue_colonne(self, titre, avec_nom, choix):
        w, y = 360, 15
        dlg = make_dialog(self.app.root, titre, w, 15 + (36 if avec_nom else 0) + 26 * len(choix) + 54)
        var = tk.StringVar(value=choix[0])
        ent = None
        if avec_nom:
            tk.Label(dlg, text="Nom :", bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], anchor='w').place(x=px(12), y=px(y + 3))
            ent = make_entry(dlg, None, 200)
            ent.place(x=px(80), y=px(y), width=px(200), height=px(24))
            y += 36
        for c in choix:
            tk.Radiobutton(dlg, text=c, value=c, variable=var, bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], anchor='w',
                           activebackground=LIGHT['FormBg'], takefocus=0).place(x=px(12), y=px(y), width=px(w - 24))
            y += 26

        def ok():
            dlg.result = ((ent.get().strip().lower() if ent else ''), var.get())
            dlg.destroy()
        FlatBtn(dlg, "✔ OK", ok, w=80, h=28).place(x=px(w - 190), y=px(y + 8))
        FlatBtn(dlg, "✖ Annuler", dlg.destroy, w=80, h=28).place(x=px(w - 100), y=px(y + 8))
        dlg.bind('<Return>', lambda e: ok())
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        if ent:
            ent.focus_set()
        dlg.wait_window()
        return dlg.result

    def ajouter_colonne(self):
        r = self.dialogue_colonne("Ajouter une colonne — nom et type", True, list(RAC_TYPES))
        if not r:
            return
        nom, type_ = r
        if not re.fullmatch(r'[a-z][a-z0-9_]*', nom):
            self.app.msg("Nom invalide : lettres minuscules, chiffres et _ seulement, en commençant par une lettre (c'est le nom de la balise XML).", "Ajouter une colonne", 'warning')
            return
        if nom in self.COLS:
            self.app.msg(f"La colonne « {nom} » existe déjà.", "Ajouter une colonne", 'warning')
            return
        self.modifier_colonnes(self.spec + [[nom, type_]], f"Colonne « {nom} » ({type_}) ajoutée")

    def retirer_colonne(self):
        r = self.dialogue_colonne("Retirer une colonne", False, list(self.COLS))
        if not r:
            return
        nom = r[1]
        if nom in RAC_COLS_FIXES:
            self.app.msg(f"La colonne « {nom} » est obligatoire (le logiciel s'en sert) : elle ne peut pas être retirée.", "Retirer une colonne", 'warning')
            return
        if not self.app.ask_yes_no(f"Retirer la colonne « {nom} » ?\r\nElle ne sera plus lue ni écrite dans les fichiers raccourci.", "Retirer une colonne", default_no=True):
            return
        self.modifier_colonnes([c for c in self.spec if c[0] != nom], f"Colonne « {nom} » retirée")

    def modifier_colonnes(self, spec, message):
        anciennes, visibles, rows = list(self.COLS), set(self.vis_keys()), self.grid.rows
        self.appliquer_colonnes(spec)
        self.grid.rows = [[r[anciennes.index(c)] if c in anciennes else self.DEFS[i] for i, c in enumerate(self.COLS)] for r in rows]
        self.undo_stack = []
        self.grid.set_columns(self.COLS, self.WIDTHS)
        self.sort_state = {}
        self._build_checks({c for c in self.COLS if c in visibles or c not in anciennes})
        self.apply_column_visibility()
        self.grid.refresh(self.flt(), keep=False)
        try:
            write_text(self.d.rac_colonnes_file, json.dumps({'Colonnes': self.spec}, indent=2, ensure_ascii=False))
        except OSError:
            self.app.msg("Impossible d'enregistrer la liste des colonnes (RacColonnes.json).", "Colonnes", 'warning')
        if rows:
            self.set_modified()
        self.set_status(message)

    def update_checkbox_colors(self):
        P = RAC
        for ck, v in zip(self.checks, self.col_vars):
            ck.configure(fg=P['Text'], activeforeground=P['Text'], disabledforeground=P['ButtonDisabledText'])

    def on_check(self, i):
        self.apply_column_visibility()
        self.update_checkbox_colors()
        self.set_status(f"Colonne « {self.COLS[i]} » {'affichée' if self.col_vars[i].get() else 'masquée'}")

    def apply_column_visibility(self):
        self.grid.set_visible_columns([i for i, v in enumerate(self.col_vars) if v.get()])

    def set_status(self, msg):
        self.status.set(msg)

    def set_modified(self):
        self.modified = True

    def set_clean(self):
        self.modified = False

    def update_row_count(self):
        n = len(self.grid.rows)
        self.lbl_rows.configure(text="1 entrée" if n == 1 else f"{n} entrées")

    def set_controls_enabled(self, on):
        for b in self.managed:
            b.set_enabled(on)
        self.txb_mac.configure(state='normal' if on else 'disabled')
        self.txb_search.configure(state='normal' if on else 'disabled')
        self.ctrl_on = on
        for ck in self.checks:
            ck.configure(state='normal' if on else 'disabled')
        self.update_checkbox_colors()

    def set_column_widths(self):
        for i, w in enumerate(self.WIDTHS):
            self.grid.set_width(i, w)

    def sync_column_checks(self, visible):
        for i, c in enumerate(self.COLS):
            self.col_vars[i].set(c in visible)
        self.apply_column_visibility()
        self.update_checkbox_colors()

    def set_all_columns_visible(self):
        for v in self.col_vars:
            v.set(True)
        self.apply_column_visibility()
        self.update_checkbox_colors()

    def flt(self):
        text = self.var_search.get().strip().lower()
        if not text:
            return None
        fn, ln, ct = (self.COLS.index(c) for c in ("fn", "ln", "ct"))
        return lambda r: text in r[fn].lower() or text in r[ln].lower() or text in r[ct].lower()

    def set_rows(self, rows):
        self.grid.rows = rows
        self.grid.refresh(self.flt(), keep=False)
        self.grid.select_first()

    def update_filter(self):
        self.grid.refresh(self.flt())
        text = self.var_search.get().strip().lower()
        if not text:
            self.lbl_count.configure(text="")
        else:
            total, vis = len(self.grid.rows), len(self.grid.visible)
            self.lbl_count.configure(text=f"{vis} / {total} résultat{'s' if vis > 1 else ''}")

    def clear_glyphs(self):
        self.sort_state = {}
        for i, c in enumerate(self.COLS):
            self.grid.set_heading(i, c)

    def set_glyph(self, i, asc):
        self.clear_glyphs()
        self.sort_state[i] = asc
        self.grid.set_heading(i, self.COLS[i] + ('  ▲' if asc else '  ▼'))

    def sort_rows(self, i, asc):
        numeric = self.spec[i][1] == "numérique"

        def cmp(x, y):
            sx, sy = x[i], y[i]
            if numeric:
                try:
                    ax, ay = int(sx), int(sy)
                    return (ax > ay) - (ax < ay)
                except ValueError:
                    pass
            kx, ky = sort_key(sx), sort_key(sy)
            return (kx > ky) - (kx < ky)
        rows = sorted(self.grid.rows, key=functools.cmp_to_key(cmp))
        if not asc:
            rows.reverse()
        self.set_rows(rows)

    def on_header_click(self, i):
        asc = not (self.sort_state.get(i) is True)
        self.clear_glyphs()
        self.sort_rows(i, asc)
        self.update_filter()
        self.set_glyph(i, asc)
        self.set_status(f"Trié par {self.COLS[i]}  {'A -> Z' if asc else 'Z -> A'}")

    def snapshot(self, rows=None):
        self.undo_stack.append([list(r) for r in (self.grid.rows if rows is None else rows)])
        if len(self.undo_stack) > 200:
            self.undo_stack.pop(0)

    def cellule_modifiee(self, idx, col, ancien, nouveau, neuve):
        """Fait de chaque cellule saisie une étape annulable."""
        avant = [list(r) for r in self.grid.rows]
        if neuve:
            del avant[idx]
        else:
            avant[idx][col] = ancien
        self.snapshot(avant)
        self.set_modified()

    def copier_lignes(self):
        """Copie les lignes sélectionnées, sans les colonnes vides (valeurs séparées par une tabulation)."""
        colonnes = [int(c[1:]) for c in self.grid.display_columns()]
        indices = sorted(int(i) for i in self.grid.tree.selection() if i != 'new')
        lignes = ['\t'.join(v for v in (str(self.grid.rows[i][c]).strip() for c in colonnes) if v) for i in indices]
        lignes = [l for l in lignes if l]
        if lignes and copier_presse_papiers('\r\n'.join(lignes)):
            self.set_status("1 ligne copiée" if len(lignes) == 1 else f"{len(lignes)} lignes copiées")

    def undo(self):
        if not self.undo_stack:
            self.set_status("Rien à annuler")
            return
        snap = self.undo_stack.pop()
        self.clear_glyphs()
        self.set_rows(snap)
        self.update_filter()
        self.update_row_count()
        self.set_modified()
        n = len(self.undo_stack)
        pl = "s" if n != 1 else ""
        self.set_status(f"Annulé  —  {n} action{pl} restante{pl}")

    def validation_issues(self):
        issues, sd_seen = [], {}
        fi, li, si = (self.COLS.index(c) for c in ("fn", "ln", "sd"))
        for r, row in enumerate(self.grid.rows):
            if not row[fi].strip() and not row[li].strip():
                issues.append(f"Ligne {r + 1} : fn et ln sont tous les deux vides")
            sd = row[si].strip()
            if sd in sd_seen:
                issues.append(f"SD '{sd}' en double  (lignes {sd_seen[sd] + 1} et {r + 1})")
            else:
                sd_seen[sd] = r
        return issues

    def import_directory_xml(self, fname):
        root = ET.parse(fname).getroot()
        items = list(root.iter('item'))
        seen = set()
        for item in items:
            for child in item:
                if child.tag in self.COLS:
                    seen.add(child.tag)
        rows = []
        for item in items:
            vals = []
            for i, c in enumerate(self.COLS):
                node = item.find(c)
                v = ''.join(node.itertext()) if node is not None else None
                vals.append(v if v is not None and v.strip() else self.DEFS[i])
            rows.append(vals)
        self.set_rows(rows)
        self.sync_column_checks(seen)
        si = self.COLS.index("sd")
        self.clear_glyphs()
        self.sort_rows(si, True)
        self.update_filter()
        self.set_glyph(si, True)
        self.update_row_count()

    def sync_from_poste(self, p):
        fichier = os.path.join(p.ext_dir, f"{p.mac}-directory.xml") if p.ext_dir else None
        if fichier and os.path.exists(fichier):
            try:
                self.import_directory_xml(fichier)
            except (ET.ParseError, OSError) as e:
                self.app.msg(f"Lecture du raccourci impossible :\r\n{e}", "Raccourci", 'warning')
                return
            self.last_dir = p.ext_dir
            self.var_mac.set(p.mac)
            self.set_column_widths()
            self.set_controls_enabled(True)
            self.undo_stack.clear()
            self.set_clean()
            self.set_status(f"Synchronisé depuis {p.mac}.cfg — {len(self.grid.rows)} entrées")
        else:
            self.set_rows([])
            self.var_mac.set(p.mac)
            self.set_controls_enabled(True)
            self.undo_stack.clear()
            self.set_clean()
            self.update_row_count()
            self.set_status("Aucun raccourci pour ce poste.")

    def nouveau(self):
        if not self.app.confirm_save_before("créer un nouveau fichier raccourci", rac=True):
            return
        self.fichier = None
        si = self.COLS.index("sd")
        rows = []
        for i in range(5):
            v = list(self.DEFS)
            v[si] = str(i + 1)
            rows.append(v)
        self.set_rows(rows)
        self.set_all_columns_visible()
        if not self.var_mac.get().strip():
            self.var_mac.set("MAC")
        self.set_column_widths()
        self.set_controls_enabled(True)
        self.undo_stack.clear()
        self.update_row_count()
        self.set_clean()
        self.set_status("Nouveau fichier créé — 5 entrées vides")

    def ouvrir(self):
        d = self.d
        if not self.app.confirm_save_before("ouvrir un autre fichier raccourci", poste=True, rac=True):
            return
        kw = dict(parent=self.app.root, title="Ouvrir", filetypes=[("XML File (*.xml)", "*.xml"), ("Tous les fichiers (*.*)", "*.*")])
        if d.remember_open_dir and self.last_dir and os.path.exists(self.last_dir):
            kw['initialdir'] = self.last_dir
        else:
            start = os.path.join(d.base, 'MRC')
            if os.path.exists(start):
                kw['initialdir'] = start
            elif os.path.exists(d.base):
                kw['initialdir'] = d.base
        fn = filedialog.askopenfilename(**kw)
        if not fn:
            return
        fn = os.path.normpath(fn)
        if d.remember_open_dir:
            self.last_dir = os.path.dirname(fn)
        self.ouvrir_fichier(fn)

    def vider(self):
        self.fichier = None
        self.var_mac.set("")
        self.set_rows([])
        self.set_all_columns_visible()
        self.set_controls_enabled(False)
        self.undo_stack.clear()
        self.update_row_count()
        self.set_clean()
        self.set_status("Raccourci fermé.")

    def supprimer_fichier(self):
        p = self.app.poste.cur
        fichier = self.fichier
        if not (fichier and os.path.exists(fichier)) and p and p.ext_dir:
            fichier = os.path.join(p.ext_dir, f"{p.mac}-directory.xml")
        if not (fichier and os.path.exists(fichier)):
            self.app.msg("Aucun fichier raccourci ouvert à supprimer.", "Supprimer le fichier", 'warning')
            return
        if not self.app.ask_yes_no(f"Supprimer le fichier raccourci complet ?\r\n\r\n{fichier}\r\n\r\nUne copie est gardée dans l'historique.",
                                   "Supprimer le fichier", default_no=True):
            return
        try:
            self.d.save_historique(fichier)
            os.remove(fichier)
        except OSError as e:
            self.app.msg(f"Suppression impossible :\r\n{e}", "Supprimer le fichier", 'error')
            return
        self.d.log_action("Supprimer raccourci", fichier)
        self.vider()
        self.set_status(f"Fichier supprimé : {os.path.basename(fichier)} (copie dans l'historique)")

    def rafraichir(self):
        if not self.app.confirm_save_before("rafraîchir", rac=True):
            return
        p = self.app.poste.cur
        if self.fichier and os.path.exists(self.fichier):
            self.ouvrir_fichier(self.fichier)
        elif p and p.ext_dir and os.path.exists(os.path.join(p.ext_dir, f"{p.mac}-directory.xml")):
            self.sync_from_poste(p)
        else:
            self.set_status("Rien à rafraîchir : aucun fichier ouvert.")

    def ouvrir_fichier(self, fn):
        try:
            self.import_directory_xml(fn)
        except (ET.ParseError, OSError) as e:
            self.app.msg(f"Lecture du fichier impossible :\r\n{e}", "Ouvrir", 'error')
            return
        b = os.path.basename(fn)
        self.var_mac.set(b[:b.index("-")] if "-" in b else "")
        self.set_column_widths()
        self.set_controls_enabled(True)
        self.undo_stack.clear()
        self.set_clean()
        self.fichier = fn
        self.set_status(f"Ouvert : {b}  —  {len(self.grid.rows)} entrées")
        self.sync_poste_from_file(fn)

    def sync_poste_from_file(self, fichier):
        try:
            b = os.path.basename(fichier)
            if "-" not in b:
                return
            mac = norm_mac(b[:b.index("-")])
            if not test_mac(mac):
                return
            ext_dir = os.path.dirname(fichier)
            etab_path = os.path.dirname(os.path.dirname(ext_dir))
            if not os.path.exists(etab_path):
                return
            poste = self.app.poste
            p = poste.find_poste(etab_path, mac)
            poste.sync_ville_etab_to_path(etab_path)
            poste.var_search.set(p.mac)
            poste.load_poste_into_fields(p, etab_path)
        except (TcmError, OSError, AttributeError):
            pass

    def vis_keys(self):
        return [self.COLS[i] for i, v in enumerate(self.col_vars) if v.get()]

    def do_reboot(self):
        info = self.d.poste_et_pbx_de_mac(self.var_mac.get())
        if not info or not test_user(info[0]) or not test_pbx_ip(info[1]):
            self.app.msg("Impossible de retrouver le n° de poste ou l'IP du PBX de cette MAC (index des postes / PBX_IP.json).\r\nCharge le poste dans l'onglet Poste et utilise son bouton « Redémarrer ».", "Redémarrer", 'warning')
            return
        self.app.redemarrer_telephone(info[1], info[0], self.msg_reboot.montrer)

    def dossier_poste(self):
        """Dossier du poste chargé dans l'onglet Poste si c'est celui du raccourci affiché (son dossier x*****, sinon l'établissement)."""
        p = self.app.poste.cur
        if not p or p.mac != norm_mac(self.var_mac.get()):
            return None
        for c in (p.ext_dir, self.app.poste.cur_etab_path):
            if c and os.path.isdir(c):
                return c
        return None

    def sauvegarder(self):
        issues = self.validation_issues()
        if issues:
            msg = f"{len(issues)} problème(s) :\n\n" + "\n".join(issues) + "\n\nSauvegarder quand même ?"
            if not self.app.ask_yes_no(msg, "Validation", default_no=True):
                return
        kw = dict(parent=self.app.root, title="Sauvegarder", initialfile=f"{self.var_mac.get()}-directory.xml", defaultextension='.xml',
                  filetypes=[("XML File (*.xml)", "*.xml"), ("Tous les fichiers (*.*)", "*.*")])
        depart = self.dossier_poste() or self.last_dir
        if depart and os.path.exists(depart):
            kw['initialdir'] = depart
        fname = filedialog.asksaveasfilename(**kw)
        if not fname:
            return
        fname = os.path.normpath(fname)
        self.last_dir = os.path.dirname(fname)
        self.d.save_historique(fname)
        try:
            ecrire_directory_xml(fname, self.vis_keys(), self.grid.rows, self.COLS)
        except OSError as e:
            self.app.msg(f"Échec de l'écriture :\r\n{e}", "Sauvegarder", 'error')
            return
        self.fichier = fname
        self.config_sd()
        self.set_clean()
        self.set_status(f"Sauvegardé : {os.path.basename(fname)}  —  {len(self.grid.rows)} entrées")

    def current_index(self):
        return self.grid.current()

    def select_row(self, i):
        self.grid.refresh(self.flt(), keep=False)
        self.grid.select_only(i)

    def inserer(self):
        self.snapshot()
        row = self.current_index()
        row = len(self.grid.rows) if row is None else max(0, row)
        self.grid.rows.insert(row, list(self.DEFS))
        self.select_row(row)
        self.config_sd()
        self.update_row_count()
        self.set_modified()
        self.set_status(f"Ligne insérée à la position {row + 1} — SD renumérotés")

    def dupliquer(self):
        row = self.current_index()
        if row is None:
            return
        self.snapshot()
        self.grid.rows.insert(row + 1, list(self.grid.rows[row]))
        self.select_row(row + 1)
        self.config_sd()
        self.update_row_count()
        self.set_modified()
        self.set_status(f"Ligne {row + 1} dupliquée — SD renumérotés")

    def supprimer(self):
        rows = sorted(self.grid.selected(), reverse=True)
        if not rows:
            return
        self.snapshot()
        for idx in rows:
            del self.grid.rows[idx]
        self.grid.refresh(self.flt(), keep=False)
        self.update_row_count()
        self.set_modified()
        pl = "s" if len(rows) > 1 else ""
        self.set_status(f"{len(rows)} ligne{pl} supprimée{pl}")

    def config_sd(self):
        sc = self.COLS.index("sd")
        for r, row in enumerate(self.grid.rows):
            row[sc] = str(r + 1)
        self.grid.refresh(self.flt())
        self.set_status(f"SD renumérotés — {len(self.grid.rows)} entrées")

    def set_bw(self, val, sel_only):
        if "bw" not in self.COLS:
            self.set_status("La colonne bw n'existe pas : ajoute-la avec « + » (binaire).")
            return
        bw = self.COLS.index("bw")
        self.snapshot()
        if sel_only:
            sel = self.grid.selected()
            if not sel:
                self.set_status("Aucune ligne sélectionnée")
                return
            for i in sel:
                self.grid.rows[i][bw] = val
            self.grid.refresh(self.flt())
            self.set_modified()
            self.set_status(f"BW = {val} sur {len(sel)} ligne{'s' if len(sel) > 1 else ''} sélectionnée{'s' if len(sel) > 1 else ''}")
        else:
            for r in self.grid.rows:
                r[bw] = val
            self.grid.refresh(self.flt())
            self.set_modified()
            self.set_status(f"BW = {val} sur toutes les lignes ({len(self.grid.rows)} entrées)")

    def on_drop(self, src, dst):
        if dst == src or dst == src + 1:
            return
        vals = self.grid.rows.pop(src)
        if dst > src:
            dst -= 1
        self.grid.rows.insert(dst, vals)
        self.select_row(dst)
        self.config_sd()
        self.set_modified()
        self.set_status("Ligne déplacée — SD renumérotés")

    def exporter_fichier(self):
        if not self.last_dir or not self.var_mac.get():
            self.app.msg("Aucun fichier chargé/sauvegardé à exporter.", "Exporter", 'warning')
            return
        self.app.export_fichiers([os.path.join(self.last_dir, f"{self.var_mac.get()}-directory.xml")], "Exporter")

    def export_csv(self):
        kw = dict(parent=self.app.root, title="Exporter CSV", initialfile=f"{self.var_mac.get()}-directory.csv", defaultextension='.csv',
                  filetypes=[("CSV File (*.csv)", "*.csv"), ("Tous les fichiers (*.*)", "*.*")])
        if self.last_dir and os.path.exists(self.last_dir):
            kw['initialdir'] = self.last_dir
        fn = filedialog.asksaveasfilename(**kw)
        if not fn:
            return
        fn = os.path.normpath(fn)
        self.last_dir = os.path.dirname(fn)
        keys = self.vis_keys()
        flt = self.flt()
        exported = 0
        try:
            with open(fn, 'w', encoding='utf-8-sig', newline='') as f:
                f.write(";".join(keys) + "\r\n")
                for r in self.grid.rows:
                    if flt and not flt(r):
                        continue
                    f.write(";".join(r[self.COLS.index(k)].strip() for k in keys) + "\r\n")
                    exported += 1
        except OSError as e:
            self.app.msg(f"Échec de l'export :\r\n{e}", "Exporter CSV", 'error')
            return
        self.set_status(f"Exporté : {os.path.basename(fn)}  —  {exported} entrée{'s' if exported > 1 else ''}")

    def import_csv(self):
        if not proposer_modele_csv(self.app, 'rac'):
            return
        kw = dict(parent=self.app.root, title="Importer CSV", filetypes=[("CSV File (*.csv)", "*.csv"), ("Tous les fichiers (*.*)", "*.*")])
        if self.last_dir and os.path.exists(self.last_dir):
            kw['initialdir'] = self.last_dir
        fn = filedialog.askopenfilename(**kw)
        if not fn:
            return
        fn = os.path.normpath(fn)
        self.last_dir = os.path.dirname(fn)
        try:
            lines = lignes_csv(self.app, fn, "Importer CSV")
        except OSError as e:
            self.app.msg(f"Lecture CSV échouée :\r\n{e}", "Importer CSV", 'error')
            return
        if not lines:
            self.set_status("CSV vide — aucune donnée importée")
            return
        headers = [h.strip() for h in lines[0].split(';')]
        col_map = {h: self.COLS.index(name) for h, name in enumerate(headers) if name in self.COLS}
        if not col_map:
            self.set_status("CSV — aucune colonne reconnue dans l'en-tête")
            return
        self.snapshot()
        added = 0
        for i in range(len(lines) - 1):
            parts = lines[i + 1].split(';')
            if i >= len(self.grid.rows):
                self.grid.rows.append(list(self.DEFS))
                added += 1
            for key, gi in col_map.items():
                if key < len(parts):
                    self.grid.rows[i][gi] = parts[key].strip()
        self.grid.refresh(self.flt())
        self.update_row_count()
        self.set_modified()
        reconnues = ", ".join(h for h in headers if h in self.COLS)
        added_text = f"  ({added} ajoutée(s))" if added else ""
        self.set_status(f"CSV importé  —  {len(lines) - 1} ligne(s){added_text}  —  colonnes : {reconnues}")

    def apercu_csv_multi(self, plan):
        dlg = make_dialog(self.app.root, "Aperçu — raccourcis de plusieurs postes", 940, 480, resizable=True, minsize=(620, 340))
        valides = [r for r in plan if r['Dossier']]
        n_old = sum(1 for r in valides if r['Ecrase'])
        tk.Label(dlg, text=f"{len(plan)} poste(s) dans le CSV : {len(valides) - n_old} nouveau(x) fichier(s), {n_old} remplacement(s), {len(plan) - len(valides)} ignoré(s).",
                 bg=LIGHT['FormBg'], fg=LIGHT['Text'], font=FONTS['base'], anchor='w').pack(side='top', fill='x', padx=px(12), pady=px(8))
        ok_text = "✖ Rien à écrire"
        if valides:
            ok_text = f"✔ Écrire {len(valides)} fichier(s)" + (f" (dont {n_old} remplacement(s))" if n_old else "")

        def ok():
            dlg.result = True
            dlg.destroy()
        bar, btns = button_bar(dlg, [(ok_text, ok, max(110, len(ok_text) * 8 + 20)), ("✖ Annuler", dlg.destroy, 110)], pad_right=12)
        if not valides:
            btns[0].set_enabled(False)
        gp = dict(bg=LIGHT['Grid'], alt=LIGHT['Grid'], fg=LIGHT['Text'], headbg=LIGHT['ToolbarBg'], line=LIGHT['Border'], selbg=LIGHT['Hover'],
                  selfg=LIGHT['Text'], muted=LIGHT['Muted'])
        gt = GridTable(dlg, gp, ("État", "Poste", "MAC", "Entrées", "Fichier"), [210, 90, 130, 70, 400], name='CsvRac', new_row=False, stretch_last=True)
        gt.read_only = True
        gt.pack(side='top', fill='both', expand=True)
        gt.set_data([[("Remplace le fichier existant" if r['Ecrase'] else "Nouveau fichier") if r['Dossier'] else r['Note'], r['Poste'], r['Mac'],
                      str(len(r['Rows'])), r['Fichier']] for r in plan])
        gt.tree.tag_configure('bad', foreground=LIGHT['Muted'])
        gt.tree.tag_configure('warn', foreground=LIGHT['Warn'])
        for i, r in enumerate(plan):
            if not r['Dossier']:
                gt.tree.item(str(i), tags=('bad',))
            elif r['Ecrase']:
                gt.tree.item(str(i), tags=('warn',))
        dlg.bind('<Escape>', lambda e: dlg.destroy())
        dlg.wait_window()
        return bool(dlg.result)

    def import_csv_multi(self):
        if not proposer_modele_csv(self.app, 'multi'):
            return
        kw = dict(parent=self.app.root, title="Importer un CSV — raccourcis de plusieurs postes",
                  filetypes=[("CSV File (*.csv)", "*.csv"), ("Tous les fichiers (*.*)", "*.*")])
        if self.last_dir and os.path.exists(self.last_dir):
            kw['initialdir'] = self.last_dir
        fn = filedialog.askopenfilename(**kw)
        if not fn:
            return
        try:
            lignes = lignes_csv(self.app, os.path.normpath(fn), "CSV multi-postes")
        except OSError as e:
            self.app.msg(f"Lecture CSV échouée :\r\n{e}", "CSV multi-postes", 'error')
            return
        entetes = [h.strip().lower() for h in lignes[0].split(';')] if lignes else []
        par_poste = 'poste' in entetes
        if not par_poste and 'mac' not in entetes:
            self.app.msg("Le CSV doit avoir une ligne d'en-tête avec une colonne « poste » (n° de poste) ou « mac » (séparateur « ; »).\r\nAutres colonnes possibles : "
                         + ", ".join(c for c in self.COLS if c != 'sd') + ".", "CSV multi-postes", 'warning')
            return
        i_cle = entetes.index('poste' if par_poste else 'mac')
        col_map = {i: self.COLS.index(h) for i, h in enumerate(entetes) if h in self.COLS and h != 'sd'}
        groupes = {}
        for ligne in lignes[1:]:
            parts = [x.strip() for x in ligne.split(';')]
            cle = parts[i_cle] if i_cle < len(parts) else ''
            cle = re.sub(r'\D', '', cle) if par_poste else norm_mac(cle)
            row = list(self.DEFS)
            for i, gi in col_map.items():
                if i < len(parts):
                    row[gi] = parts[i]
            groupes.setdefault(cle, []).append(row)
        plan = []
        for cle, rows in groupes.items():
            for n, row in enumerate(rows, 1):
                row[self.COLS.index('sd')] = str(n)
            if par_poste:
                poste, mac = cle, (self.d.poste_index.get(cle) or {}).get('Mac', '')
                note = "Poste inconnu de l'index des postes" if cle else "N° de poste vide"
            else:
                mac = cle
                poste = next((n for n, v in self.d.poste_index.items() if v['Mac'] == mac), '')
                note = "MAC inconnue de l'index des postes" if test_mac(mac) else "MAC invalide"
            dossier = self.d.rac_cible(mac) if test_mac(mac) else None
            fichier = os.path.join(dossier, f"{mac}-directory.xml") if dossier else ''
            plan.append(dict(Poste=poste or "—", Mac=mac or "—", Rows=rows, Dossier=dossier, Fichier=fichier, Note=note, Ecrase=bool(fichier) and os.path.exists(fichier)))
        if not plan:
            self.set_status("CSV vide — aucune donnée importée")
            return
        if not self.apercu_csv_multi(plan):
            return
        ok, errs = 0, []
        for r in (r for r in plan if r['Dossier']):
            try:
                os.makedirs(r['Dossier'], exist_ok=True)
                self.d.save_historique(r['Fichier'])
                ecrire_directory_xml(r['Fichier'], self.COLS, r['Rows'], self.COLS)
                ok += 1
            except OSError as e:
                errs.append(f"{r['Poste']} / {r['Mac']} : {e}")
        self.d.log_action("Import CSV raccourcis", f"{ok} fichier(s), {len(errs)} erreur(s)")
        m = f"{ok} fichier(s) raccourci écrit(s)." + (f"\r\n\r\n{len(errs)} erreur(s) :\r\n" + "\r\n".join(errs[:15]) if errs else "")
        self.app.msg(m, "CSV multi-postes", 'warning' if errs else 'info')
        self.set_status(f"CSV multi-postes : {ok} fichier(s) écrit(s)")

    def import_prefs(self):
        path = Path(os.environ.get('APPDATA', str(Path.home()))) / 'CISSSBSL' / 'Raccourci.ini'
        if not path.exists():
            return
        try:
            for line in read_lines(path):
                k, _, v = line.partition('=')
                if k.strip() == 'LastDir':
                    self.last_dir = v.strip()
        except OSError:
            pass


class JsonTablePage:
    def __init__(self, app, parent, chemin, apres_sauvegarde, on_double=None):
        self.app, self.chemin, self.apres_sauvegarde = app, chemin, apres_sauvegarde
        self.nom = chemin.name
        self.modele = None
        self.modifie = False
        self.derniere_ecriture = None
        self.col_calc = []
        P = LIGHT
        self.frame = tk.Frame(parent, bg=P['FormBg'])
        self.frame.pack(fill='both', expand=True)
        self.status = StatusBar(self.frame, P['StatusBg'], P['StatusText'], P['Muted'], f"{APPNAME} v{VERSION} {STAGE} — Python Mobile")
        self.status.pack(side='bottom', fill='x')
        barre = tk.Frame(self.frame, bg=P['ToolbarBg'], height=px(46))
        barre.pack_propagate(False)
        barre.pack(side='top', fill='x')
        defs = [("↻ Rafraîchir", self.rafraichir, 118, f"Relire {self.nom} depuis le disque"),
                ("💾 Sauvegarder", self.sauvegarder, 130, f"Réécrire {self.nom} à partir de la table (le JSON est régénéré)"),
                ("📄 Texte", lambda: self.exporter('txt'), 96, "Exporter la table en texte aligné (.txt)"),
                ("📄 CSV", lambda: self.exporter('csv'), 88, "Exporter la table en .csv (ouvrable dans Excel)"),
                ("📝 Éditer", self.editer_texte, 88, "Ouvrir le JSON brut dans le Bloc-notes")]
        self.btns = []
        for i, (t, c, w, tip) in enumerate(defs):
            b = FlatBtn(barre, t, c, w=w, h=32)
            b.pack(side='left', padx=(px(12) if i == 0 else px(3), px(3)), pady=px(7))
            Tooltip(b, tip)
            self.btns.append(b)
        self.btn_save = self.btns[1]
        pan = tk.Frame(barre, bg=P['ToolbarBg'])
        pan.pack(side='right', padx=(0, px(8)))
        make_label(pan, "🔎 Filtre :", bg=P['ToolbarBg']).pack(side='left', padx=(0, px(4)))
        self.var_filtre = tk.StringVar()
        ent = make_entry(pan, self.var_filtre, 104)
        ent.pack(side='left', ipady=px(2))
        Tooltip(ent, "Affiche seulement les lignes contenant ce texte (toutes colonnes)")
        bc = FlatBtn(pan, "✖", lambda: self.var_filtre.set(''), w=22, h=28)
        bc.pack(side='left', padx=(px(4), 0))
        Tooltip(bc, "Effacer le filtre")
        self.var_filtre.trace_add('write', lambda *a: self.appliquer_filtre())

        gp = dict(bg=P['Grid'], alt=P['FormBg'], fg=P['Text'], headbg=P['ToolbarBg'], line=P['Border'], selbg=P['Hover'], selfg=P['Text'])
        self.grid = GridTable(self.frame, gp, [], None, name='Json', new_row=True, reorder=True, on_edit=self.on_edit, on_header=self.on_header,
                              on_double=(lambda i: self.on_double_row(i)) if on_double else None, row_height=24)
        self.on_double = on_double
        self.grid.pack(side='top', fill='both', expand=True)
        self.grid.tree.bind('<Button-1>', self._clic_ip, add='+')
        self.grid.tree.bind('<Motion>', self._survol_ip, add='+')
        self.menu = tk.Menu(self.grid.tree, tearoff=0)
        self.menu.add_command(label="🗑 Supprimer la ou les lignes sélectionnées", command=self.supprimer_lignes)
        self.grid.tree.bind('<Button-3>', self._popup_menu)
        self.grid.tree.bind('<Delete>', lambda e: (self.supprimer_lignes(), 'break')[-1])
        self.charger()

    def _ip_sous_curseur(self, e):
        tree = self.grid.tree
        row, col = tree.identify_row(e.y), tree.identify_column(e.x)
        if not row or row == 'new' or not col.startswith('#') or tree.identify_region(e.x, e.y) != 'cell':
            return None
        noms = self.grid.display_columns()
        n = int(col[1:]) - 1
        if not 0 <= n < len(noms):
            return None
        i = int(noms[n][1:])
        if i >= len(self.grid.columns) or self.grid.columns[i].lower() not in ('ip', 'ip pbx'):
            return None
        ip = str(tree.set(row, noms[n])).strip()
        return ip if test_pbx_ip(ip) else None

    def _clic_ip(self, e):
        ip = self._ip_sous_curseur(e)
        if ip:
            poste = ''
            if 'Poste' in self.grid.columns:
                poste = self.grid.tree.set(self.grid.tree.identify_row(e.y), f"c{self.grid.columns.index('Poste')}")
            ouvrir_pbx_web(ip, poste)

    def _survol_ip(self, e):
        self.grid.tree.configure(cursor='hand2' if self._ip_sous_curseur(e) else '')

    def _popup_menu(self, e):
        row = self.grid.tree.identify_row(e.y)
        if row and row not in self.grid.tree.selection():
            self.grid.tree.selection_set(row)
        self.menu.tk_popup(e.x_root, e.y_root)

    def set_status(self, t):
        self.status.set(t)

    def marquer_modifie(self):
        self.modifie = True
        if "(modifié" not in self.status.lbl.cget('text'):
            self.set_status(f"{self.nom} — {self.modele['Resume']}  (modifié, non enregistré)")

    def on_edit(self, idx, col, old, new, is_new):
        if col >= len(self.modele['Colonnes']):
            self.grid.rows[idx][col] = old
            self.grid.refresh(self.flt(), keep=False)
            return
        self.marquer_modifie()

    def on_double_row(self, idx):
        vals = {c: str(self.grid.rows[idx][i]) for i, c in enumerate(self.grid.columns)}
        self.on_double(vals)

    def flt(self):
        q = self.var_filtre.get().strip().lower()
        if not q:
            return None
        return lambda r: any(q in str(c).lower() for c in r)

    def appliquer_filtre(self):
        if self.modele is not None:
            self.grid.refresh(self.flt())

    def on_header(self, i):
        asc = not (self.grid.sort_col == i and self.grid.sort_asc)
        self.grid.sort_by(i, asc)
        self.grid.refresh(self.flt())

    def charger(self):
        m = json_table_modele(self.chemin)
        self.modele = m
        self.modifie = False
        cols = m['Colonnes']
        self.col_calc = ['IP PBX'] if self.nom == 'Poste_Index.json' and {'Ville', 'Etablissement'} <= set(cols) else []
        self.grid.set_columns(cols + self.col_calc)
        peut = m['Forme'] in ('plan', 'enveloppe', 'tableau')
        self.grid.read_only = not peut
        self.grid.rows = [[str(l.get(c, '')) for c in cols] for l in m['Lignes']]
        if self.col_calc:
            d = self.app.d
            d.load_pbx_ip()
            iv, ie = cols.index('Ville'), cols.index('Etablissement')
            for r in self.grid.rows:
                r.append(d.get_pbx_ip(r[iv], r[ie]))
        try:
            self.derniere_ecriture = os.path.getmtime(self.chemin)
        except OSError:
            self.derniere_ecriture = None
        self.grid.autosize()
        self.grid.refresh(self.flt(), keep=False)
        self.btn_save.set_enabled(peut)
        if m['Erreur']:
            self.set_status(f"{self.nom} — {m['Erreur']}   (« 📝 » pour corriger le JSON à la main)")
        else:
            self.set_status(f"{self.nom} — {m['Resume']}")

    def charger_avec_popup(self):
        prog = self.app.popup("Chargement", f"Chargement de {self.nom}...")
        try:
            self.charger()
        finally:
            prog.close()

    def rafraichir(self):
        if self.modifie and not self.app.ask_yes_no("Des modifications ne sont pas enregistrées. Les abandonner et relire le fichier ?", "Rafraîchir"):
            return
        self.charger_avec_popup()

    def recharger_si_change(self):
        if self.modifie:
            return
        try:
            ecrit = os.path.getmtime(self.chemin)
        except OSError:
            ecrit = None
        if ecrit and self.derniere_ecriture and ecrit == self.derniere_ecriture:
            return
        self.charger_avec_popup()

    def lire_lignes(self):
        self.grid.cancel_edit()
        cols = self.modele['Colonnes']
        out = []
        for r in self.grid.rows:
            vals = {c: str(r[i]) for i, c in enumerate(cols)}
            if any(v.strip() for v in vals.values()):
                out.append(vals)
        return out

    def sauvegarder(self):
        if not self.modele:
            return
        if self.modele['Erreur']:
            self.app.msg(f"Impossible de réécrire ce fichier : il n'a pas pu être lu comme une table.\r\n\r\n{self.modele['Erreur']}", "Sauvegarder", 'warning')
            return
        lignes = self.lire_lignes()
        if self.modele['Forme'] == 'plan':
            sans_ville = [l for l in lignes if not l.get('Ville', '').strip()]
            if sans_ville:
                self.app.msg(f"{len(sans_ville)} ligne(s) sans « Ville » -- chaque plage doit appartenir à une ville. Corrige avant de sauvegarder.", "Sauvegarder", 'warning')
                return
        try:
            objet = json_depuis_table(self.modele, lignes)
            texte = dump_json(objet)
            json.loads(texte)
            tmp = f"{self.chemin}.tmp"
            write_text(tmp, texte)
            os.replace(tmp, self.chemin)
        except (OSError, ValueError, KeyError) as e:
            self.app.msg(f"Échec de la sauvegarde :\r\n{e}", "Sauvegarder", 'error')
            return
        n = len(lignes)
        self.charger_avec_popup()
        if self.apres_sauvegarde:
            try:
                self.apres_sauvegarde()
            except Exception:
                pass
        self.set_status(f"{self.nom} — sauvegardé ({n} ligne(s)). {self.modele['Resume']}")

    def exporter(self, ext):
        if not self.modele or not self.modele['Colonnes']:
            self.app.msg("Rien à exporter.", "Exporter", 'warning')
            return
        fn = filedialog.asksaveasfilename(parent=self.app.root, initialfile=f"{self.chemin.stem}.{ext}", defaultextension=f".{ext}",
                                          filetypes=[(f"Fichier .{ext} (*.{ext})", f"*.{ext}"), ("Tous les fichiers (*.*)", "*.*")])
        if not fn:
            return
        cols = list(self.modele['Colonnes']) + self.col_calc
        lignes = [[str(self.grid.rows[i][k]) for k in range(len(cols))] for i in self.grid.visible]
        try:
            if ext == 'csv':
                import csv
                with open(fn, 'w', encoding='utf-8-sig', newline='') as f:
                    w = csv.writer(f, quoting=csv.QUOTE_ALL, lineterminator="\r\n")
                    w.writerow(cols)
                    w.writerows(lignes)
            else:
                larg = [min(max([len(c)] + [len(v[i]) for v in lignes]), 60) for i, c in enumerate(cols)]
                out = [f"{self.nom} -- {self.modele['Resume']}", f"Exporté le {datetime.now():%Y-%m-%d %H:%M:%S}", "",
                       '  '.join(c.ljust(larg[i]) for i, c in enumerate(cols)).rstrip(), '  '.join('-' * w for w in larg)]
                for vals in lignes:
                    cells = []
                    for i, v in enumerate(vals):
                        if len(v) > larg[i]:
                            v = v[:max(1, larg[i] - 1)] + '…'
                        cells.append(v.ljust(larg[i]))
                    out.append('  '.join(cells).rstrip())
                with open(fn, 'w', encoding='utf-8', newline='') as f:
                    f.write("\r\n".join(out) + "\r\n")
            self.set_status(f"Exporté ({len(lignes)} ligne(s) affichée(s)) : {fn}")
        except OSError as e:
            self.app.msg(f"Échec de l'export :\r\n{e}", "Exporter", 'error')

    def editer_texte(self):
        if self.chemin.exists():
            subprocess.Popen(['notepad.exe', str(self.chemin)])
        else:
            self.app.msg(f"Fichier introuvable :\r\n{self.chemin}", "Ouvrir", 'warning')

    def supprimer_lignes(self):
        if self.grid.read_only:
            return
        sel = self.grid.selected()
        if not sel:
            return
        if not self.app.ask_yes_no(f"Supprimer {len(sel)} ligne(s) de la table ?\r\n(rien n'est écrit sur le disque avant « Sauvegarder »)", "Supprimer"):
            return
        for i in sorted(sel, reverse=True):
            del self.grid.rows[i]
        self.grid.refresh(self.flt(), keep=False)
        self.marquer_modifie()


def firmware_lignes(dossier, progression=None, vides=None):
    """Liste les fichiers du dossier central des modèles (version, sous-dossier, nom, taille, date), triés par version."""
    dossiers = []
    for r, _, _ in os.walk(dossier):
        dossiers.append(r)
        if progression and progression(len(dossiers), 0, os.path.basename(r)):
            return None
    base = dossier.rstrip('\\')
    lignes = []
    for i, d in enumerate(dossiers):
        if progression and progression(i, len(dossiers), os.path.basename(d)):
            return None
        rel = d[len(base):].lstrip('\\')
        version = next((x for x in rel.split('\\') if re.search(r'\d+\.\d+', x)), '')
        try:
            tout = list(os.scandir(d))
        except OSError as err:
            if vides is not None and rel:
                vides.append((rel, f"illisible : {err.strerror or err}"))
            continue
        entrees = [e for e in tout if e.is_file()]
        if vides is not None and rel and not tout:
            vides.append((rel, "vide"))
        for e in entrees:
            try:
                st = e.stat()
            except OSError:
                continue
            lignes.append(dict(Version=version, Dossier=rel, Fichier=e.name, Octets=st.st_size, Taille=f"{st.st_size / 1048576:.2f}",
                               Modifie=f"{datetime.fromtimestamp(st.st_mtime):%Y-%m-%d %H:%M}"))
    lignes.sort(key=lambda l: (tuple(int(x) for x in re.findall(r'\d+', l['Version'])) or (0,), l['Dossier'], l['Fichier']))
    return lignes


def tab_chrome(app, parent, defs):
    """Cadre commun des onglets de liste : barre de boutons, filtre et barre d'état."""
    P = LIGHT
    frame = tk.Frame(parent, bg=P['FormBg'])
    frame.pack(fill='both', expand=True)
    status = StatusBar(frame, P['StatusBg'], P['StatusText'], P['Muted'], f"{APPNAME} v{VERSION} {STAGE} — Python Mobile")
    status.pack(side='bottom', fill='x')
    barre = tk.Frame(frame, bg=P['ToolbarBg'], height=px(46))
    barre.pack_propagate(False)
    barre.pack(side='top', fill='x')
    btns = []
    for i, (t, c, w, tip) in enumerate(defs):
        b = FlatBtn(barre, t, c, w=w, h=32)
        b.pack(side='left', padx=(px(12) if i == 0 else px(3), px(3)), pady=px(7))
        Tooltip(b, tip)
        btns.append(b)
    pan = tk.Frame(barre, bg=P['ToolbarBg'])
    pan.pack(side='right', padx=(0, px(8)))
    make_label(pan, "🔎 Filtre :", bg=P['ToolbarBg']).pack(side='left', padx=(0, px(4)))
    var = tk.StringVar()
    ent = make_entry(pan, var, 104)
    ent.pack(side='left', ipady=px(2))
    Tooltip(ent, "Affiche seulement les lignes contenant ce texte")
    bc = FlatBtn(pan, "✖", lambda: var.set(''), w=22, h=28)
    bc.pack(side='left', padx=(px(4), 0))
    Tooltip(bc, "Effacer le filtre")
    return frame, status, btns, var


class FirmwarePage:
    DELAI_RECHARGE = 30

    def __init__(self, app, parent):
        self.app = app
        self.lignes = []
        self.derniere_charge = 0
        defs = [("↻ Rafraîchir", self.charger_avec_popup, 118, f"Relire le dossier {MODELES_DIR}"),
                ("⊞ Tout ouvrir", lambda: self.ouvrir_tout(True), 122, "Déplier tous les dossiers"),
                ("⊟ Tout fermer", lambda: self.ouvrir_tout(False), 122, "Replier tous les dossiers"),
                ("📄 CSV", self.exporter_csv, 88, "Exporter la liste affichée en .csv (ouvrable dans Excel)")]
        self.frame, self.status, btns, self.var_filtre = tab_chrome(app, parent, defs)
        P = LIGHT
        corps = tk.Frame(self.frame, bg=P['Grid'])
        corps.pack(side='top', fill='both', expand=True)
        sn = 'Fw.Treeview'
        style = ttk.Style(self.frame)
        style.configure(sn, background=P['Grid'], fieldbackground=P['Grid'], foreground=P['Text'], rowheight=px(24), font=FONTS['base'], borderwidth=0)
        style.map(sn, background=[('selected', P['Hover'])], foreground=[('selected', P['Text'])])
        self.tree = ttk.Treeview(corps, show='tree', style=sn, selectmode='browse')
        self.tree.column('#0', width=px(900), stretch=True)
        vs = ttk.Scrollbar(corps, orient='vertical', command=self.tree.yview)
        self.tree.configure(yscrollcommand=vs.set)
        self.tree.pack(side='left', fill='both', expand=True)
        vs.pack(side='right', fill='y')
        self.tree.bind('<MouseWheel>', lambda e: self.tree.yview_scroll(-1 * (e.delta // 120), 'units'))
        self.var_filtre.trace_add('write', lambda *a: self.construire())

    def filtrees(self):
        q = self.var_filtre.get().strip().lower()
        return [l for l in self.lignes if not q or q in f"{l['Dossier']} {l['Fichier']} {l['Version']}".lower()]

    def ouvrir_tout(self, ouvert, iid=''):
        for i in self.tree.get_children(iid):
            self.tree.item(i, open=ouvert)
            self.ouvrir_tout(ouvert, i)
        if not ouvert and not iid:
            for i in self.tree.get_children(''):
                self.tree.item(i, open=True)

    def construire(self):
        lignes = self.filtrees()

        def vide():
            return dict(dossiers={}, fichiers=[], n=0, octets=0)
        racine = vide()
        for l in lignes:
            noeud = racine
            noeud['n'] += 1
            noeud['octets'] += l['Octets']
            for seg in [s for s in l['Dossier'].split('\\') if s]:
                noeud = noeud['dossiers'].setdefault(seg, vide())
                noeud['n'] += 1
                noeud['octets'] += l['Octets']
            noeud['fichiers'].append(l)

        def cle(item):
            return (0, tuple(int(x) for x in re.findall(r'\d+', item[0]))) if re.search(r'\d+\.\d+', item[0]) else (1, sort_key(item[0]))

        def ajouter(parent, nom, n):
            icone = '📦' if re.search(r'\d+\.\d+', nom) else '📁'
            note = f"  —  {n['note']}" if n.get('note') else ''
            iid = self.tree.insert(parent, 'end', text=f"{icone} {nom}      ({n['n']} fichier(s), {n['octets'] / 1048576:.1f} Mo){note}", open=False)
            for nom2, n2 in sorted(n['dossiers'].items(), key=cle):
                ajouter(iid, nom2, n2)
            for f in sorted(n['fichiers'], key=lambda f: sort_key(f['Fichier'])):
                self.tree.insert(iid, 'end', text=f"📄 {f['Fichier']}      {f['Taille']} Mo      {f['Modifie']}")
            return iid
        q = self.var_filtre.get().strip().lower()
        for rel, note in getattr(self, 'vides', []):
            if q and q not in rel.lower():
                continue
            noeud = racine
            for seg in [x for x in rel.split('\\') if x]:
                noeud = noeud['dossiers'].setdefault(seg, vide())
            noeud['note'] = note
        self.tree.delete(*self.tree.get_children())
        racine_iid = ajouter('', leaf(MODELES_DIR), racine)
        self.tree.item(racine_iid, open=True)
        if self.var_filtre.get().strip():
            self.ouvrir_tout(True)

    def charger_avec_popup(self):
        prog = self.app.popup("Chargement", f"Recherche de {MODELES_DIR}...", cancel=True)

        def avancer(i, n, nom):
            prog.set_text(f"Lecture des dossiers ({i} / {n or '...'})\r\n{nom}")
            prog.pump()
            return prog.cancelled
        try:
            if not test_chemin_accessible(MODELES_DIR, 5.0):
                self.status.set(f"Dossier introuvable ou serveur indisponible : {MODELES_DIR}")
                self.derniere_charge = time.time()
                return
            vides = []
            lues = firmware_lignes(MODELES_DIR, avancer, vides)
            if lues is None:
                self.status.set(f"Chargement annulé -- {MODELES_DIR}")
                self.derniere_charge = time.time()
                return
            self.lignes, self.vides = lues, vides
            self.construire()
            self.derniere_charge = time.time()
            octets = sum(l['Octets'] for l in self.lignes)
            versions = {l['Version'] for l in self.lignes if l['Version']}
            self.status.set(f"{len(self.lignes)} fichier(s), {len(versions)} version(s), {octets / 1048576:.1f} Mo — {MODELES_DIR}")
        finally:
            prog.close()

    def recharger_si_change(self):
        if time.time() - self.derniere_charge > self.DELAI_RECHARGE:
            self.charger_avec_popup()

    def exporter_csv(self):
        lignes = self.filtrees()
        if not lignes:
            return
        fn = filedialog.asksaveasfilename(parent=self.app.root, initialfile="Firmware.csv", defaultextension=".csv",
                                          filetypes=[("Fichier .csv (*.csv)", "*.csv"), ("Tous les fichiers (*.*)", "*.*")])
        if not fn:
            return
        try:
            import csv
            with open(fn, 'w', encoding='utf-8-sig', newline='') as f:
                w = csv.writer(f, quoting=csv.QUOTE_ALL, lineterminator="\r\n")
                w.writerow(['Version', 'Dossier', 'Fichier', 'Taille (Mo)', 'Modifié'])
                w.writerows([[l['Version'], l['Dossier'], l['Fichier'], l['Taille'], l['Modifie']] for l in lignes])
            self.status.set(f"Exporté ({len(lignes)} ligne(s)) : {fn}")
        except OSError as e:
            self.app.msg(f"Échec de l'export :\r\n{e}", "Exporter", 'error')


class HistoriquePage:
    COLS = ['Fichier', 'Poste', 'Serveur', 'Date', 'Taille (Ko)', 'Statut', 'Dossier', 'Chemin', 'Original']
    DELAI_RECHARGE = 30

    def __init__(self, app, parent):
        self.app, self.d = app, app.d
        self.derniere_charge = 0
        defs = [("↻ Rafraîchir", self.charger_avec_popup, 118, "Relire l'historique"),
                ("↩ Restaurer", self.restaurer, 112, "Remettre la version sélectionnée à son emplacement d'origine (la version actuelle est sauvegardée avant)"),
                ("☑ Périmés", self.selectionner_perimes, 104, "Sélectionner les versions périmées (la plus récente de chaque fichier est exclue)"),
                ("🗑 Supprimer", self.supprimer, 118, "Supprimer les lignes sélectionnées"),
                ("📥 Migrer les .bak", self.migrer, 150, "Déplacer les anciens fichiers .bak (cherchés dans toutes les villes) vers l'historique")]
        self.frame, self.status, self.btns, self.var_filtre = tab_chrome(app, parent, defs)
        P = LIGHT
        self.note = make_label(self.frame, "", anchor='w', justify='left')
        self.note.pack(side='top', fill='x', padx=px(12), pady=(px(4), px(4)))
        self.maj_note()
        gp = dict(bg=P['Grid'], alt=P['FormBg'], fg=P['Text'], headbg=P['ToolbarBg'], line=P['Border'], selbg=P['Hover'], selfg=P['Text'])
        self.grid = GridTable(self.frame, gp, self.COLS, None, name='Histo', on_header=self.on_header, row_height=24)
        self.grid.read_only = True
        self.grid.set_visible_columns(range(7))
        self.grid.pack(side='top', fill='both', expand=True)
        self.var_filtre.trace_add('write', lambda *a: self.grid.refresh(self.flt()))

    def flt(self):
        q = self.var_filtre.get().strip().lower()
        if not q:
            return None
        return lambda r: any(q in str(r[i]).lower() for i in (0, 1, 2, 3, 5, 6))

    def on_header(self, i):
        asc = not (self.grid.sort_col == i and self.grid.sort_asc)
        self.grid.sort_by(i, asc)
        self.grid.refresh(self.flt())

    def maj_statut(self):
        perimes = sum(1 for r in self.grid.rows if r[5] == 'Périmé')
        self.status.set(f"{len(self.grid.rows)} entrée(s) dont {perimes} périmée(s)")
        self.maj_note()

    def maj_note(self):
        self.note.configure(text=f"Historique des {self.d.historique_jours} derniers jours est conservé. Tous les fichiers plus anciens sont supprimés "
                                 "pour conserver l'espace du disque dur (la version la plus récente de chaque fichier est toujours gardée).",
                            wraplength=px(1100))

    def charger(self, prog=None):
        d = self.d
        d.load_historique_config()
        limite = datetime.now() - timedelta(days=d.historique_jours)
        hist = d.historique_entrees()
        recent = {}
        for e in hist:
            k = (e['Dossier'], e['Fichier'])
            if k not in recent or e['Date'] > recent[k]['Date']:
                recent[k] = e
        par_mac = d.poste_par_mac()
        hist.sort(key=lambda e: e['Date'], reverse=True)
        rows = []
        for i, e in enumerate(hist):
            if prog and i % 10 == 0:
                prog.set_progress(i, len(hist), f"Lecture des versions ({i} / {len(hist)})")
            st = 'Dernière version (gardée)' if recent[(e['Dossier'], e['Fichier'])]['Chemin'] == e['Chemin'] else ('Périmé' if e['Date'] < limite else '—')
            poste, serveur = d.historique_info(e['Chemin'], e['Fichier'])
            if not poste and (m := re.match(r'^([0-9a-fA-F]{12})', e['Fichier'])):
                poste = par_mac.get(m.group(1).lower(), '')
            rows.append([e['Fichier'], poste, serveur, f"{e['Date']:%Y-%m-%d %H:%M:%S}", str(max(1, round(e['Octets'] / 1024))), st,
                         e['Dossier'], e['Chemin'], e['Original']])
        self.grid.rows = rows
        self.grid.autosize()
        self.grid.refresh(self.flt(), keep=False)
        self.derniere_charge = time.time()
        self.maj_statut()

    def charger_avec_popup(self):
        prog = self.app.popup("Historique", "Lecture de l'historique...")
        try:
            self.charger(prog)
        finally:
            prog.close()

    def recharger_si_change(self):
        if time.time() - self.derniere_charge > self.DELAI_RECHARGE:
            self.charger_avec_popup()

    def selectionner_perimes(self):
        ids = [str(i) for i in self.grid.visible if self.grid.rows[i][5] == 'Périmé']
        self.grid.tree.selection_set(ids)
        self.status.set(f"{len(ids)} ligne(s) périmée(s) sélectionnée(s) -- « 🗑 Supprimer » pour les retirer.")

    def supprimer(self):
        chemins = [self.grid.rows[i][7] for i in self.grid.selected()]
        if not chemins:
            self.app.msg("Sélectionne d'abord une ou plusieurs lignes.", "Historique", 'warning')
            return
        if not self.app.ask_yes_no(f"Supprimer définitivement {len(chemins)} fichier(s) ?", "Historique"):
            return
        ok, echecs, supprimes = self.app.remove_fichiers_avec_popup(chemins, "Suppression")
        self.grid.rows = [r for r in self.grid.rows if r[7] not in supprimes]
        self.grid.refresh(self.flt(), keep=False)
        self.d.log_action("Historique : suppression", f"{ok} supprimé(s), {echecs} échec(s)")
        self.maj_statut()
        if echecs:
            self.app.msg(f"{ok} supprimé(s). {echecs} n'ont pas pu l'être (fichier ouvert ou accès refusé).", "Historique", 'warning')

    def restaurer(self):
        sel = self.grid.selected()
        if len(sel) != 1:
            self.app.msg("Sélectionne une seule version à restaurer.", "Restaurer", 'warning')
            return
        r = self.grid.rows[sel[0]]
        original, date = r[8], r[3]
        if not original:
            self.app.msg("L'emplacement d'origine de cette version est inconnu : elle ne peut pas être restaurée d'ici.", "Restaurer", 'warning')
            return
        if not self.app.ask_yes_no(f"Restaurer la version du {date} vers :\r\n{original}\r\n\r\nLa version actuelle sera d'abord sauvegardée dans l'historique.",
                                   "Restaurer", 'question'):
            return
        if not self.app.confirm_save_before("restaurer ce fichier", poste=True, rac=True):
            return
        try:
            self.d.save_historique(original)
            shutil.copy2(r[7], original)
        except OSError as e:
            self.app.msg(f"Échec de la restauration :\r\n{e}", "Restaurer", 'error')
            return
        self.d.log_action("Restaurer historique", f"{original} <- version du {date}")
        self.charger_avec_popup()
        self.status.set(f"Restauré : {original}")
        self.app.open_fichier_restaure(original)

    def migrer(self):
        if self.app.migrer_bak() > 0:
            self.charger_avec_popup()


def main():
    args = parse_args()
    app = App(args)
    try:
        import faulthandler
        app.d.log_dir.mkdir(parents=True, exist_ok=True)
        try:
            app.d.log_net_dir.mkdir(parents=True, exist_ok=True)
            app.crash_log = open(app.d.log_net_dir / f"Crash_pyw_{os.environ.get('USERNAME', '')}.log", 'a', encoding='utf-8')
        except OSError:
            app.crash_log = open(app.d.log_dir / 'crash-pyw.log', 'a', encoding='utf-8')
        faulthandler.enable(app.crash_log)
    except Exception:
        pass
    while True:
        try:
            app.root.mainloop()
            break
        except Exception:
            app.d.log("ERREUR mainloop : " + traceback.format_exc().replace("\n", " | "))
            app.d.log_erreur("Erreur mainloop", traceback.format_exc())
            try:
                if not app.root.winfo_exists():
                    break
            except (tk.TclError, OSError):
                break
    app.d.log("Fin normale de mainloop")


if __name__ == '__main__':
    main()
