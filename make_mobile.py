"""Génère TCM_mobile.pyw et TCM_mobile.ps1 à partir de TCM.pyw / TCM.ps1 : même programme, données lues sur le tftp au lieu du dossier du script."""
import sys
from pathlib import Path

DOSSIER = Path(__file__).resolve().parent
RACINE_TFTP = r"\\10.220.32.4\tftp\TelConfigManager"


def remplacer(texte, ancien, nouveau):
    if texte.count(ancien) != 1:
        sys.exit(f"Point d'ancrage introuvable ou multiple : {ancien[:70]!r}")
    return texte.replace(ancien, nouveau)


def remplacer_n(texte, ancien, nouveau, n):
    if texte.count(ancien) != n:
        sys.exit(f"Point d'ancrage attendu {n} fois, trouvé {texte.count(ancien)} : {ancien[:70]!r}")
    return texte.replace(ancien, nouveau)


PRELUDE_PY = '''MOBILE_DATAROOT = r"%s"
MOBILE_FICHIER_TEST = "Plan_numerotation.json"


def mobile_verifier_tftp(fenetre, racine):
    """Attend que les données de TCM soient lisibles sur le tftp (Oui = réessayer, Non = ouvrir le dossier, Annuler = quitter)."""
    test = os.path.join(racine, 'config', MOBILE_FICHIER_TEST)
    while True:
        if test_chemin_accessible(test, 5.0):
            return Path(racine)
        texte = (f"Impossible de lire les données de TCM sur le tftp :\\n{test}\\n\\n"
                 "Vérifie que tu es connecté au réseau du CISSS (VPN), puis :\\n"
                 "    Oui = Réessayer\\n    Non = Ouvrir le dossier\\n    Annuler = Quitter")
        rep = messagebox.askyesnocancel("TCM mobile — tftp inaccessible", texte, icon='error', parent=fenetre)
        if rep is None:
            sys.exit(1)
        if rep is False:
            try:
                os.startfile(racine)
            except OSError:
                pass


''' % RACINE_TFTP

PRELUDE_PS = '''function Test-TftpMobile([string]$chemin) {
    $ps = [powershell]::Create()
    [void]$ps.AddScript({ param($p) Test-Path -LiteralPath $p }).AddArgument($chemin)
    $async = $ps.BeginInvoke()
    if (-not $async.AsyncWaitHandle.WaitOne(5000)) { return $false }
    try { return [bool]$ps.EndInvoke($async)[0] } catch { return $false } finally { $ps.Dispose() }
}

function Resolve-TftpMobile([string]$racine) {
    Add-Type -AssemblyName System.Windows.Forms
    $test = Join-Path (Join-Path $racine 'config') 'Plan_numerotation.json'
    while ($true) {
        if (Test-TftpMobile $test) { return $racine }
        $msg = "Impossible de lire les données de TCM sur le tftp :`r`n$test`r`n`r`nVérifie que tu es connecté au réseau du CISSS (VPN), puis :`r`n    Oui = Réessayer`r`n    Non = Ouvrir le dossier`r`n    Annuler = Quitter"
        $rep = [System.Windows.Forms.MessageBox]::Show($msg, "TCM mobile — tftp inaccessible", 'YesNoCancel', 'Error')
        if ($rep -eq 'Cancel') { exit 1 }
        if ($rep -eq 'No') { try { Start-Process explorer.exe -ArgumentList "`"$racine`"" } catch {} }
    }
}
$script:MobileDataRoot = '%s'
''' % RACINE_TFTP


def generer_py():
    t = (DOSSIER / 'TCM.pyw').read_bytes().decode('utf-8')
    t = remplacer(t, 'class TcmError(Exception):', PRELUDE_PY + 'class TcmError(Exception):')
    t = remplacer(t, "data_root = Path(args.dataroot) if args.dataroot and Path(args.dataroot).exists() else SCRIPT_DIR",
                  "data_root = mobile_verifier_tftp(self.root, args.dataroot or MOBILE_DATAROOT)")
    t = remplacer(t, 'text=f"v{VERSION} {STAGE} Python",', 'text=f"v{VERSION} {STAGE} Python Mobile",')
    t = remplacer_n(t, '{STAGE} — Python")', '{STAGE} — Python Mobile")', 4)
    t = remplacer(t, 'root.title(f"{APPNAME} {VERSION} {STAGE} {ORG}")', 'root.title(f"{APPNAME} {VERSION} {STAGE} Mobile {ORG}")')
    (DOSSIER / 'TCM_mobile.pyw').write_bytes(t.encode('utf-8'))


def generer_ps():
    t = (DOSSIER / 'TCM.ps1').read_bytes().decode('utf-8-sig')
    t = remplacer(t, '$script:DataRoot = if ($DataRoot -and (Test-Path -LiteralPath $DataRoot)) { $DataRoot } else { $PSScriptRoot }',
                  PRELUDE_PS + '$script:DataRoot = Resolve-TftpMobile $(if ($DataRoot) { $DataRoot } else { $script:MobileDataRoot })')
    t = remplacer(t, '$lblVer.Text = "v$script:VERSION" + " " + "$script:STAGE" + " PowerShell"', '$lblVer.Text = "v$script:VERSION" + " " + "$script:STAGE" + " PowerShell Mobile"')
    t = remplacer_n(t, '$($script:STAGE) — PowerShell"', '$($script:STAGE) — PowerShell Mobile"', 4)
    t = remplacer(t, '$script:STAGE + " " + $script:ORG', '$script:STAGE + " Mobile " + $script:ORG')
    (DOSSIER / 'TCM_mobile.ps1').write_bytes(t.encode('utf-8-sig'))


if __name__ == '__main__':
    generer_py()
    generer_ps()
    print("TCM_mobile.pyw et TCM_mobile.ps1 générés.")
