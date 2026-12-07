<#
	Téléphonie Configuration Manager
	DESC    = Provisioning des téléphones IP (Polycom / Yealink / FlyingVoice)
	AUTHOR  = Simon Roy
	ORG     = CISSSBSL · DRI
	VERSION = 1.1.4 - PowerShell
	Dernière modification = 2026-12-07
#>

param(
    [string]$Base = "",
    [int]$Ecran = 0,
    [int]$PleinEcran = 0,
    [string]$DataRoot = "",
    [switch]$IndexSeul,
    [switch]$Forcer
)
$script:TcmTestPortee = $true
if ($MyInvocation.InvocationName -ne '.' -and $PSCommandPath -and -not (Get-Variable -Name TcmTestPortee -Scope Global -ErrorAction SilentlyContinue)) {
    $argsRelance = @('-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    foreach ($k in $PSBoundParameters.Keys) {
        $v = "$($PSBoundParameters[$k])"; if ($v.EndsWith('\')) { $v += '\' }
        $argsRelance += @("-$k", "`"$v`"")
    }
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argsRelance -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
    return
}
$ErrorActionPreference = "Stop"
if (-not $PSBoundParameters.ContainsKey('Base') -or -not $Base) {
    $Base = "\\10.220.32.4\tftp\"
}
if ($MyInvocation.InvocationName -ne '.' -and -not $IndexSeul) {
    try {
        $sig = '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
                [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);'
        Add-Type -MemberDefinition $sig -Name W -Namespace Native -ErrorAction SilentlyContinue
        $hc = [Native.W]::GetConsoleWindow(); if ($hc -ne [IntPtr]::Zero) { [Native.W]::ShowWindow($hc, 0) | Out-Null }
    } catch {}
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
try {
    Add-Type -MemberDefinition '[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);' -Name Aum -Namespace Native -ErrorAction Stop
    [void][Native.Aum]::SetCurrentProcessExplicitAppUserModelID('Readger.TCM')
} catch {}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
Add-Type -ReferencedAssemblies "System.Windows.Forms", "System.Drawing" -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class CenteredMessageBox {
    public static Form Splash;
    private static bool HideSplash() {
        if (Splash != null && !Splash.IsDisposed && Splash.Visible) { Splash.Hide(); return true; }
        return false;
    }
    private static void ShowSplash(bool avait) {
        if (avait && Splash != null && !Splash.IsDisposed) { Splash.Show(); Splash.TopMost = true; }
    }
    private static IntPtr hHook = IntPtr.Zero;
    private static IWin32Window _owner;
    private delegate IntPtr HookProc(int code, IntPtr wParam, IntPtr lParam);
    private static HookProc _hookProc;

    [DllImport("user32.dll")] private static extern IntPtr SetWindowsHookEx(int idHook, HookProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hInstance);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr idHook, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll")] private static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint flags);

    private struct RECT { public int Left, Top, Right, Bottom; }
    private const int HCBT_ACTIVATE = 5;
    private const uint SWP_NOSIZE = 0x0001, SWP_NOZORDER = 0x0004;

    public static DialogResult Show(IWin32Window owner, string text, string caption, MessageBoxButtons buttons, MessageBoxIcon icon) {
        bool avait = HideSplash();
        try {
            if (owner == null) { return MessageBox.Show(text, caption, buttons, icon); }
            _owner = owner;
            _hookProc = new HookProc(HookCallback);
            hHook = SetWindowsHookEx(5, _hookProc, IntPtr.Zero, GetCurrentThreadId());
            try {
                return MessageBox.Show(owner, text, caption, buttons, icon);
            } finally {
                if (hHook != IntPtr.Zero) { UnhookWindowsHookEx(hHook); hHook = IntPtr.Zero; }
            }
        } finally { ShowSplash(avait); }
    }

    public static DialogResult Show(IWin32Window owner, string text, string caption, MessageBoxButtons buttons, MessageBoxIcon icon, MessageBoxDefaultButton defaultButton) {
        bool avait = HideSplash();
        try {
            if (owner == null) { return MessageBox.Show(text, caption, buttons, icon, defaultButton); }
            _owner = owner;
            _hookProc = new HookProc(HookCallback);
            hHook = SetWindowsHookEx(5, _hookProc, IntPtr.Zero, GetCurrentThreadId());
            try {
                return MessageBox.Show(owner, text, caption, buttons, icon, defaultButton);
            } finally {
                if (hHook != IntPtr.Zero) { UnhookWindowsHookEx(hHook); hHook = IntPtr.Zero; }
            }
        } finally { ShowSplash(avait); }
    }

    private static IntPtr HookCallback(int code, IntPtr wParam, IntPtr lParam) {
        if (code == HCBT_ACTIVATE && _owner != null) {
            IntPtr hDlg = wParam;
            RECT dlgRect, ownerRect;
            GetWindowRect(hDlg, out dlgRect);
            GetWindowRect(_owner.Handle, out ownerRect);
            int dlgW = dlgRect.Right - dlgRect.Left;
            int dlgH = dlgRect.Bottom - dlgRect.Top;
            int ownerCX = (ownerRect.Left + ownerRect.Right) / 2;
            int ownerCY = (ownerRect.Top + ownerRect.Bottom) / 2;
            int x = ownerCX - dlgW / 2;
            int y = ownerCY - dlgH / 2;
            SetWindowPos(hDlg, IntPtr.Zero, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER);
        }
        return CallNextHookEx(hHook, code, wParam, lParam);
    }
}
"@
[System.Windows.Forms.Application]::EnableVisualStyles()
try { [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false) } catch {}
$script:STAGE   = ""
$script:APPNAME = "Téléphonie Configuration Manager"
$script:DESC    = "Provisioning des téléphones IP (Polycom / Yealink / FlyingVoice)"
$script:AUTHOR  = "Simon Roy"
$script:ORG     = "CISSSBSL / DRI"
$script:VERSION = "1.3.17"
$script:ScriptFileName = if ($PSCommandPath) { Split-Path -Leaf $PSCommandPath } else { "TelConfigManager.ps1" }
$script:Enc = New-Object System.Text.UTF8Encoding($false)
$script:PrefsDir = Join-Path $env:LOCALAPPDATA "TCM"
$script:PrefsFile = Join-Path $script:PrefsDir "GestionDesPostes.prefs"
$script:PrefsFileAncien = Join-Path $env:LOCALAPPDATA "GestionDesPostes.prefs"
if ($IndexSeul -and $DataRoot -and -not (Test-Path -LiteralPath $DataRoot)) { Write-Host "ÉCHEC : dossier des données inaccessible : $DataRoot"; exit 1 }
function Test-TftpMobile([string]$chemin) {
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
$script:MobileDataRoot = '\\10.220.32.4\tftp\TelConfigManager'
$script:DataRoot = Resolve-TftpMobile $(if ($DataRoot) { $DataRoot } else { $script:MobileDataRoot })
$script:ConfigDir = Join-Path $script:DataRoot 'config'
try {
    New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null
    foreach ($n in 'Sources.txt', 'Plan_numerotation.json', 'Mac_Index.json', 'Poste_Index.json', 'Villes.json', 'PBX_IP.json', 'Historique.json') {
        $ancien = Join-Path $script:DataRoot $n
        if ((Test-Path -LiteralPath $ancien) -and -not (Test-Path -LiteralPath (Join-Path $script:ConfigDir $n))) { Move-Item -LiteralPath $ancien -Destination $script:ConfigDir }
    }
} catch {}
$script:SourcesFile = Join-Path $script:ConfigDir "Sources.txt"

$script:LogDir = Join-Path $script:PrefsDir "Logs"
$script:LogFile = Join-Path $script:LogDir "demarrage-ps1.log"
$script:ErrFile = Join-Path $script:LogDir "erreurs-ps1.log"
$script:LogChrono = [System.Diagnostics.Stopwatch]::StartNew()
$script:LogInit = $false

function Write-Log([string]$msg) {
    try {
        if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
        if (-not $script:LogInit) {
            $script:LogInit = $true
            Set-Content -Path $script:LogFile -Value "=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -- TCM $script:VERSION -- $script:ScriptFileName -- racine script : $PSScriptRoot -- racine données : $script:DataRoot ===" -Encoding UTF8
        }
        $ms = $script:LogChrono.ElapsedMilliseconds
        Add-Content -Path $script:LogFile -Value ("[+{0,6}ms] {1}" -f $ms, $msg) -Encoding UTF8
    } catch {}
}
# Ajoute une erreur (message, position dans le script, trace) à Erreurs_ps1_<usager>.log dans le dossier log de la racine ; copie locale si le réseau est inaccessible.
function Write-LogErreur([string]$contexte, $err) {
    try {
        $ex = if ($err -is [System.Management.Automation.ErrorRecord]) { $err.Exception } else { $err }
        $pos = if ($err -is [System.Management.Automation.ErrorRecord]) { "$($err.InvocationInfo.PositionMessage)`r`n$($err.ScriptStackTrace)" } else { "$($ex.StackTrace)" }
        $bloc = "=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`tMachine=$env:COMPUTERNAME`tUtilisateur=$env:USERNAME`tVersion=$script:VERSION`tMoteur=PowerShell`t$contexte`r`n$($ex.GetType().FullName) : $($ex.Message)`r`n$pos`r`n"
        if (Write-LigneLogReseau (Join-Path $script:LogNetDir "Erreurs_ps1_$env:USERNAME.log") $bloc) { return }
        if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
        [IO.File]::AppendAllText($script:ErrFile, $bloc + "`r`n", [Text.UTF8Encoding]::new($false))
    } catch {}
}
Write-Log "Démarrage du script"

$script:LogNetDir = Join-Path $script:DataRoot 'log'

function Get-IPsLocales {
    try {
        $adresses = @([System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | Select-Object -Expand IPAddressToString)
        if ($adresses.Count) { return ($adresses -join ', ') }
    } catch {}
    return '?'
}

function Write-LigneLogReseau([string]$fichier, [string]$ligne) {
    try {
        if (-not (Test-Path $script:LogNetDir)) { New-Item -ItemType Directory -Path $script:LogNetDir -Force -ErrorAction SilentlyContinue | Out-Null }
        for ($i = 0; $i -lt 5; $i++) {
            try { Add-Content -LiteralPath $fichier -Value $ligne -Encoding UTF8 -ErrorAction Stop; return $true }
            catch { Start-Sleep -Milliseconds 200 }
        }
    } catch {}
    return $false
}

function Write-LogOuverture {
    $ligne = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`tMachine=$env:COMPUTERNAME`tIP=$(Get-IPsLocales)`tUtilisateur=$env:USERNAME`tVersion=$script:VERSION`tMoteur=PowerShell"
    [void](Write-LigneLogReseau (Join-Path $script:LogNetDir 'Ouvertures.log') $ligne)
}

function Write-LogAction([string]$action, [string]$detail = '') {
    $ligne = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`tMachine=$env:COMPUTERNAME`t$action" + $(if ($detail) { "`t$detail" } else { '' })
    [void](Write-LigneLogReseau (Join-Path $script:LogNetDir "Actions_$env:USERNAME.log") $ligne)
}

function Show-Logs {
    try {
        if (-not (Test-Path $script:LogNetDir)) { New-Item -ItemType Directory -Path $script:LogNetDir -Force -ErrorAction SilentlyContinue | Out-Null }
        Start-Process explorer.exe $script:LogNetDir
    } catch { Msg "Impossible d'ouvrir le dossier des logs :`r`n$_" "Logs" 'Error' }
}
Write-LogOuverture
$script:gen = 0
$script:MaxBaseHistory = 8
$script:BaseHistory = @()
$script:Sources = @()

function Add-BaseHistory([string]$chemin) {
    if (-not $chemin) { return }
    $norm = $chemin.TrimEnd('\').ToLower()
    $reste = @($script:BaseHistory | Where-Object { $_.TrimEnd('\').ToLower() -ne $norm })
    $script:BaseHistory = @($chemin) + $reste | Select-Object -First $script:MaxBaseHistory
}

function Format-SourceChemin([string]$chemin) {
    $c = "$chemin".Trim()
    if (-not $c) { return "" }
    $c = $c.TrimEnd('\', '/')
    if ($c -match '^[a-zA-Z]:$') { $c += '\' }
    return $c
}

function Get-SourcesActuelles {
    return @($script:Sources)
}

function Add-Source([string]$chemin, [bool]$actif = $true) {
    $c = Format-SourceChemin $chemin
    if (-not $c) { return $false }
    $norm = $c.ToLowerInvariant()
    if (@($script:Sources | Where-Object { (Format-SourceChemin $_.Chemin).ToLowerInvariant() -eq $norm }).Count -gt 0) { return $false }
    $script:Sources += [pscustomobject]@{ Chemin = $c; Actif = $actif }
    Add-BaseHistory $c
    Sync-PrimaryBase
    return $true
}

function Remove-Source([string]$chemin) {
    $norm = (Format-SourceChemin $chemin).ToLowerInvariant()
    $script:Sources = @($script:Sources | Where-Object { (Format-SourceChemin $_.Chemin).ToLowerInvariant() -ne $norm })
    Sync-PrimaryBase
}

function Set-SourceActif([string]$chemin, [bool]$actif) {
    $norm = (Format-SourceChemin $chemin).ToLowerInvariant()
    foreach ($s in $script:Sources) { if ((Format-SourceChemin $s.Chemin).ToLowerInvariant() -eq $norm) { $s.Actif = $actif } }
    Sync-PrimaryBase
}

function Sync-PrimaryBase {
    $actives = @($script:Sources | Where-Object { $_.Actif })
    if ($actives.Count -gt 0) { $script:Base = $actives[0].Chemin.TrimEnd('\') + '\' }
}

function Load-Prefs {
    $chemin = if (Test-Path $script:PrefsFile) { $script:PrefsFile } elseif (Test-Path $script:PrefsFileAncien) { $script:PrefsFileAncien } else { $null }
    if ($chemin) {
        try {
            foreach ($l in Get-Content $chemin) {
                if ($l -match '^\s*Theme\s*=\s*(Auto|Light|Dark)\s*$') { $script:ThemePref = $Matches[1] }
                if ($l -match '^\s*RememberOpenDir\s*=\s*(0|1)\s*$') { $script:RememberOpenDir = ($Matches[1] -eq '1') }
                if ($l -match '^\s*HistoriqueJours\s*=\s*(\d{1,3})\s*$' -and [int]$Matches[1] -ge 1) { $script:HistoriqueJours = [int]$Matches[1] }
                if ($l -match '^\s*BasePath\s*=\s*(.+?)\s*$') { $script:Base = $Matches[1] }
                if ($l -match '^\s*BaseHistory\s*=\s*(.*)$') { $script:BaseHistory = @($Matches[1] -split '\|' | Where-Object { $_ }) }
            }
        } catch {}
    }
    Load-HistoriqueConfig
    if ($chemin -eq $script:PrefsFileAncien) { Save-Prefs }
}

function Save-Prefs {
    try {
        if (-not (Test-Path $script:PrefsDir)) { New-Item -ItemType Directory -Path $script:PrefsDir -Force | Out-Null }
        @("Theme=$($script:ThemePref)", "RememberOpenDir=$(if ($script:RememberOpenDir) {1} else {0})", "BasePath=$($script:Base)", "BaseHistory=$($script:BaseHistory -join '|')") | Set-Content -Path $script:PrefsFile -Encoding UTF8
    } catch {}
}

function Load-Sources {
    $script:Sources = @()
    $chargees = $false
    try {
        if (Test-Path $script:SourcesFile) {
            $script:Sources = @(Get-Content $script:SourcesFile | Where-Object { "$_".Trim() } | ForEach-Object {
                $parts = "$_".Trim() -split '\|', 2
                if ($parts.Count -eq 2 -and $parts[0]) { [pscustomobject]@{ Chemin = $parts[0]; Actif = ($parts[1] -eq '1') } }
            })
            $chargees = $true
        }
    } catch {}
    if (-not $chargees) {
        $ancien = @()
        try {
            if (Test-Path $script:PrefsFileAncien) {
                foreach ($l in Get-Content $script:PrefsFileAncien) {
                    if ($l -match '^\s*Sources\s*=\s*(.*)$') {
                        $ancien = @($Matches[1] -split ';' | Where-Object { $_ } | ForEach-Object {
                            $parts = $_ -split '\|', 2
                            if ($parts.Count -eq 2 -and $parts[0]) { [pscustomobject]@{ Chemin = $parts[0]; Actif = ($parts[1] -eq '1') } }
                        })
                    }
                }
            }
        } catch {}
        if ($ancien.Count -gt 0) { $script:Sources = $ancien }
        elseif ($script:Base) { $script:Sources = @([pscustomobject]@{ Chemin = (Format-SourceChemin $script:Base); Actif = $true }) }
        if ($script:Sources.Count -gt 0) { Save-Sources }
    }
    foreach ($s in $script:Sources) { Add-BaseHistory $s.Chemin }
    Sync-PrimaryBase
}

function Save-Sources {
    try { ($script:Sources | ForEach-Object { "$($_.Chemin)|$(if ($_.Actif) {1} else {0})" }) | Set-Content -Path $script:SourcesFile -Encoding UTF8 } catch {}
}

function Get-JsonSerializer {
    if ($script:JsonSer) { return $script:JsonSer }
    try {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $s = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $s.MaxJsonLength = [int]::MaxValue
        $s.RecursionLimit = 200
        $script:JsonSer = $s
    }
    catch { $script:JsonSer = $null }
    return $script:JsonSer
}

function ConvertFrom-JsonTolerant([string]$texte) {
    $s = Get-JsonSerializer
    if ($s) { return $s.DeserializeObject($texte) }
    return ($texte | ConvertFrom-Json)
}

function Get-JsonProprietes($obj) {
    if ($null -eq $obj) { return @() }
    if ($obj -is [System.Collections.IDictionary]) {
        return @(foreach ($k in $obj.Keys) { [pscustomobject]@{ Nom = "$k"; Valeur = $obj[$k] } })
    }
    return @(foreach ($p in $obj.PSObject.Properties) { [pscustomobject]@{ Nom = $p.Name; Valeur = $p.Value } })
}

function ConvertTo-EntierPlan($valeur) {
    if ($null -eq $valeur) { return $null }
    $t = "$valeur".Trim()
    if (-not $t) { return $null }
    $d = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
        return [int64][Math]::Truncate($d)
    }
    return $null
}
$script:PlanNumerotationFile = Join-Path $script:ConfigDir "Plan_numerotation.json"
$script:PlanNumerotation = @()

function Load-PlanNumerotation {
    $script:PlanNumerotation = @()
    Load-PbxIp
    try {
        if (-not (Test-Path $script:PlanNumerotationFile)) { return }
        $texte = Get-Content $script:PlanNumerotationFile -Raw -ErrorAction Stop
        if (-not "$texte".Trim()) { return }
        $racine = ConvertFrom-JsonTolerant $texte
        $out = New-Object System.Collections.Generic.List[object]
        $proprietesRacine = @(Get-JsonProprietes $racine)
        $propPlages = @($proprietesRacine | Where-Object { $_.Nom -eq 'Plages' })
        if ($propPlages.Count -gt 0) {
            foreach ($p in @($propPlages[0].Valeur)) {
                $pp = @{}
                foreach ($x in (Get-JsonProprietes $p)) { $pp[$x.Nom] = $x.Valeur }
                $debut = ConvertTo-EntierPlan $pp['Debut']; $fin = ConvertTo-EntierPlan $pp['Fin']
                if ($null -eq $debut -or $null -eq $fin -or $debut -gt $fin) { continue }
                $out.Add([pscustomobject]@{ Debut = $debut; Fin = $fin; Ville = "$($pp['Ville'])".Trim(); Etablissement = "$($pp['Site'])".Trim(); Zone = "$($pp['Zone'])".Trim(); Desc = ''; Ip = "$($pp['Ip'])".Trim() })
            }
        } else {
            foreach ($pv in $proprietesRacine) {
                $ville = "$($pv.Nom)".Trim()
                foreach ($pe in (Get-JsonProprietes $pv.Valeur)) {
                    $etab = "$($pe.Nom)".Trim()
                    foreach ($e in @($pe.Valeur)) {
                        $ep = @{}
                        foreach ($x in (Get-JsonProprietes $e)) { $ep[$x.Nom] = $x.Valeur }
                        $debut = ConvertTo-EntierPlan $ep['debut']; $fin = ConvertTo-EntierPlan $ep['fin']
                        if ($null -eq $debut -or $null -eq $fin -or $debut -gt $fin) { continue }
                        $out.Add([pscustomobject]@{ Debut = $debut; Fin = $fin; Ville = $ville; Etablissement = $etab; Zone = "$($ep['info1'])".Trim(); Desc = "$($ep['info3'])".Trim(); Ip = "$($ep['ip'])".Trim() })
                    }
                }
            }
        }
        $script:PlanNumerotation = $out.ToArray()
        Load-PbxIp
    } catch { $script:PlanNumerotation = @() }
}

$script:PbxIpFile = Join-Path $script:ConfigDir "PBX_IP.json"
$script:PbxIp = @{}

function Load-PbxIp {
    $script:PbxIp = @{}
    try {
        if (-not (Test-Path $script:PbxIpFile)) { return }
        $texte = Get-Content $script:PbxIpFile -Raw -ErrorAction Stop
        if (-not "$texte".Trim()) { return }
        foreach ($pv in (Get-JsonProprietes (ConvertFrom-JsonTolerant $texte))) {
            foreach ($pe in (Get-JsonProprietes $pv.Valeur)) {
                $ip = "$($pe.Valeur)".Trim()
                if ($ip) { $script:PbxIp["$($pv.Nom)".Trim().ToLowerInvariant() + '|' + "$($pe.Nom)".Trim().ToLowerInvariant()] = $ip }
            }
        }
    } catch { $script:PbxIp = @{} }
    foreach ($e in $script:PlanNumerotation) {
        if ($e.Ip) { $script:PbxIp["$($e.Ville)".Trim().ToLowerInvariant() + '|' + "$($e.Etablissement)".Trim().ToLowerInvariant()] = $e.Ip }
    }
}

function Open-TelephoneWeb([string]$ip, [bool]$https = $true) {
    $ip = "$ip".Trim()
    if (-not (Test-IPv4 $ip)) { return }
    $url = "$(if ($https) { 'https' } else { 'http' })://$ip"
    try { Start-Process $url } catch { Msg "Impossible d'ouvrir $url :`r`n$($_.Exception.Message)" "Navigateur" 'Warning' }
}

function Set-IpTelLabel([string]$ip) {
    if (-not $script:lnkIpTel) { return }
    $ip = "$ip".Trim()
    $ok = Test-IPv4 $ip
    if ($script:lblStatutTel) { $script:lblStatutTel.Text = '' }
    $script:lnkIpTel.Text = $(if ($ok -or $ip -eq 'Unknown') { $ip } else { '—' })
    $script:lnkIpTel.Enabled = $ok
    $script:lnkIpTel.LinkBehavior = $(if ($ok) { 'AlwaysUnderline' } else { 'NeverUnderline' })
}

function Open-PbxWeb([string]$ip, [string]$poste = '', [switch]$Extensions) {
    $ip = "$ip".Trim()
    if (-not (Test-PbxIp $ip)) { return }
    $url = "http://$ip/"
    if ("$poste".Trim() -match '^\d+$') { $url += "admin/config.php?display=extensions&extdisplay=$("$poste".Trim())" }
    elseif ($Extensions) { $url += 'admin/config.php?display=extensions' }
    try { Start-Process $url } catch { Msg "Impossible d'ouvrir $url :`r`n$($_.Exception.Message)" "Navigateur" 'Warning' }
}

$script:CmdInstallSsh = 'Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0'

# Envoie `sip notify polycom-check-cfg <poste>` au PBX en SSH (root).
function Invoke-RedemarrerPosteSsh([string]$ip, [string]$poste, [string]$mdp) {
    Invoke-SshAsterisk $ip $mdp "sip notify polycom-check-cfg $poste"
}

# Retourne @{ Code; Ips = {n° de poste -> IP du téléphone}; Sortie } d'après `sip show peers` du PBX.
function Get-IpTelephonesPbx([string]$ip, [string]$mdp) {
    $res = Invoke-SshAsterisk $ip $mdp 'sip show peers'
    $ips = @{}
    if ($res.Code -eq 0) {
        foreach ($l in ($res.Sortie -split "`r?`n")) {
            $t = @($l.Trim() -split '\s+')
            if ($t.Count -ge 2 -and $t[1] -match '^\d{1,3}(\.\d{1,3}){3}$') { $ips[($t[0] -split '/')[0]] = $t[1] }
        }
    }
    @{ Code = $res.Code; Ips = $ips; Sortie = $res.Sortie }
}

# Retourne @{ Code; Ip; Sortie } : IP du téléphone d'après `sip show peer <poste>` du PBX.
function Get-IpTelephonePbx([string]$ip, [string]$poste, [string]$mdp) {
    $res = Invoke-SshAsterisk $ip $mdp "sip show peer $poste" 12000
    $ipTel = ''
    if ($res.Code -eq 0) {
        $m = [regex]::Match($res.Sortie, 'Addr->IP\s*:\s*(\d{1,3}(?:\.\d{1,3}){3})')
        if (-not $m.Success) { $m = [regex]::Match($res.Sortie, 'Reg\. Contact\s*:\s*sips?:[^@\s]*@(\d{1,3}(?:\.\d{1,3}){3})') }
        if ($m.Success) { $ipTel = $m.Groups[1].Value }
    }
    @{ Code = $res.Code; Ip = $ipTel; Sortie = $res.Sortie }
}

# Retourne @{ Texte; Couleur } : statut SIP du téléphone d'après la ligne `Status` de `sip show peer`.
function Get-StatutTelephone([string]$sortie) {
    $m = [regex]::Match($sortie, '(?m)^\s*Status\s*:\s*(\S+)(?:\s*\((\d+)\s*ms\))?')
    $s = if ($m.Success) { $m.Groups[1].Value.ToUpper() } else { '' }
    $ms = if ($m.Success -and $m.Groups[2].Success) { " ($($m.Groups[2].Value) ms)" } else { '' }
    switch ($s) {
        'OK' { @{ Texte = "● En ligne$ms"; Couleur = [System.Drawing.Color]::FromArgb(30, 140, 30) } }
        'LAGGED' { @{ Texte = "● Lent$ms"; Couleur = [System.Drawing.Color]::FromArgb(194, 122, 0) } }
        'UNREACHABLE' { @{ Texte = '● Hors ligne'; Couleur = [System.Drawing.Color]::FromArgb(200, 30, 30) } }
        default { @{ Texte = '● Inconnu'; Couleur = [System.Drawing.Color]::FromArgb(100, 116, 139) } }
    }
}

$script:MdpPbx = $null
$script:MdpPbxHeure = [datetime]::MinValue
$script:DelaiMdpPbx = 120

# Mot de passe root des PBX, gardé $script:DelaiMdpPbx secondes ('' = refusé, ne plus redemander sauf si $insister).
function Get-MdpPbx([bool]$insister = $false) {
    if ($null -ne $script:MdpPbx -and ((Get-Date) - $script:MdpPbxHeure).TotalSeconds -gt $script:DelaiMdpPbx) { $script:MdpPbx = $null }
    if ($null -eq $script:MdpPbx -or ($insister -and -not $script:MdpPbx)) {
        $r = Show-InputForm "Mot de passe root des PBX (gardé 2 min)" @(@{ Name = 'mdp'; Label = "Mot de passe :"; Value = ''; Secret = $true }) 380
        $script:MdpPbx = if ($r) { "$($r.mdp)" } else { '' }; $script:MdpPbxHeure = Get-Date
    }
    if ($script:MdpPbx) { $script:MdpPbxHeure = Get-Date }
    $script:MdpPbx
}

# Exécute une commande Asterisk de lecture et lève une erreur claire si le PBX ne répond pas.
function Invoke-LecturePbx([string]$ip, [string]$mdp, [string]$commande, [int]$delaiMs = 25000) {
    $res = Invoke-SshAsterisk $ip $mdp $commande $delaiMs
    if ($res.Code -eq -2) { throw "ssh.exe introuvable. Installer (PowerShell admin) : $script:CmdInstallSsh" }
    if ($res.Code -ne 0) { throw (Get-MessageEchecSsh $res.Sortie) }
    "$($res.Sortie)"
}

function Get-DerniereLigne([string]$sortie) {
    $l = @($sortie -split "`r?`n" | Where-Object { $_ })
    if (-not $l.Count) { return '(vide)' }
    $l[-1].Substring(0, [Math]::Min(80, $l[-1].Length))
}

# 'libre' ou ce qui occupe le numéro (`sip show peer`, `queue show`, `dialplan show`) ; erreur si le PBX ne répond pas clairement.
function Get-EtatPostePbx([string]$ip, [string]$numero, [string]$mdp) {
    $tests = @(
        @{ Genre = 'peer'; Commande = "sip show peer $numero load"; Absent = "Peer $numero not found"; Present = '(?m)^\s*\*?\s*Name\s*:' },
        @{ Genre = 'queue'; Commande = "queue show $numero"; Absent = 'No such queue'; Present = "(?m)^\s*$numero\s+has\s+\d+\s+calls" })
    foreach ($t in $tests) {
        $sortie = Invoke-LecturePbx $ip $mdp $t.Commande 12000
        if ($sortie -match $t.Absent) { continue }
        if ($sortie -match $t.Present) { return $t.Genre }
        throw "Réponse inattendue à « $($t.Commande) » : $(Get-DerniereLigne $sortie)"
    }
    $usage = Get-UsageDialplan $ip $numero $mdp
    if ($usage) { $usage } else { 'libre' }
}

# Usage du numéro exact dans le plan de composition (ring group, misc application, feature, autre contexte), '' s'il n'y est pas.
function Get-UsageDialplan([string]$ip, [string]$numero, [string]$mdp) {
    $commande = "dialplan show $numero@from-internal"
    $sortie = Invoke-LecturePbx $ip $mdp $commande 12000
    $contexte = ''
    foreach ($l in ($sortie -split "`r?`n")) {
        if ($l -match "\[\s*(?:Included )?context '([^']+)'") { $contexte = $Matches[1] }
        elseif ($l -match "^\s*'$numero'[^=]*=>") {
            if ($contexte -eq 'ext-group') { return 'ring group' }
            if ($contexte -eq 'app-miscapps') { return 'misc application' }
            if ($contexte -eq 'ext-featurecodes' -or $contexte -like 'app-*') { return 'feature' }
            if ($contexte) { return $contexte }
            return 'plan de composition'
        }
    }
    if ($sortie -match "no existence of $numero@from-internal|-=\s*\d+\s+extensions?\b") { return '' }
    throw "Réponse inattendue à « $commande » : $(Get-DerniereLigne $sortie)"
}

# Noms et usernames des peers SIP connus du PBX (`sip show peers`), enregistrés ou non.
function Get-PeersPbx([string]$ip, [string]$mdp) {
    $sortie = Invoke-LecturePbx $ip $mdp 'sip show peers'
    if ($sortie -notmatch 'sip peers') { throw "Réponse inattendue à « sip show peers » : $(Get-DerniereLigne $sortie)" }
    $noms = @{}
    foreach ($l in ($sortie -split "`r?`n")) { foreach ($n in (@($l.Trim() -split '\s+')[0] -split '/')) { if ($n) { $noms[$n] = $true } } }
    $noms
}

# Exécute `asterisk -rx <commande>` sur le PBX en SSH (root) ; le mot de passe n'existe que dans l'environnement du processus ssh.
function Invoke-SshAsterisk([string]$ip, [string]$mdp, [string]$commande, [int]$delaiMs = 25000) {
    if (-not (Get-Command ssh.exe -ErrorAction SilentlyContinue)) { return @{ Code = -2; Sortie = '' } }
    $askpass = Join-Path $env:TEMP "tcm_askpass_$PID.cmd"
    [IO.File]::WriteAllText($askpass, "@echo off`r`nsetlocal enabledelayedexpansion`r`necho(!TCM_SSH_PW!`r`n", [Text.Encoding]::ASCII)
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'ssh.exe'
        $psi.Arguments = '-o StrictHostKeyChecking=accept-new -o PreferredAuthentications=password,keyboard-interactive -o NumberOfPasswordPrompts=1 -o ConnectTimeout=8 root@' + $ip + ' "asterisk -rx \"' + $commande + '\""'
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
        $psi.EnvironmentVariables['TCM_SSH_PW'] = $mdp
        $psi.EnvironmentVariables['SSH_ASKPASS'] = $askpass
        $psi.EnvironmentVariables['SSH_ASKPASS_REQUIRE'] = 'force'
        $psi.EnvironmentVariables['DISPLAY'] = 'tcm'
        $proc = [System.Diagnostics.Process]::Start($psi)
        $proc.StandardInput.Close()
        $out = $proc.StandardOutput.ReadToEndAsync(); $err = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($delaiMs)) { try { $proc.Kill() } catch {}; return @{ Code = -1; Sortie = 'délai' } }
        return @{ Code = $proc.ExitCode; Sortie = ("$($out.Result)$($err.Result)").Trim() }
    } finally { Remove-Item -LiteralPath $askpass -Force -ErrorAction SilentlyContinue }
}

function Get-MessageEchecSsh([string]$sortie) {
    $s = "$sortie".ToLowerInvariant()
    if ($s.Contains('permission denied')) { return "Mot de passe incorrect" }
    foreach ($k in 'timed out', 'refused', 'no route', 'could not resolve', 'délai') { if ($s.Contains($k)) { return "PBX injoignable" } }
    $l = @("$sortie" -split "`r?`n" | Where-Object { $_ })
    if ($l.Count) { return $l[-1].Substring(0, [Math]::Min(80, $l[-1].Length)) }
    return "Échec"
}

function Get-PbxIp([string]$ville, [string]$etab) {
    $k = "$ville".Trim().ToLowerInvariant() + '|' + "$etab".Trim().ToLowerInvariant()
    if ($script:PbxIp.ContainsKey($k)) { $script:PbxIp[$k] } else { '' }
}

function Get-PbxIpDetectes($prog) {
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($ville in (Get-Villes)) {
        foreach ($etab in (Get-Etabs $ville)) {
            if ($prog.State.Cancelled) { return @() }
            $chemin = Get-EtabPath $ville $etab
            $prog.Label.Text = Format-VilleEtab $ville $etab; [System.Windows.Forms.Application]::DoEvents()
            $ips = @{}
            $fichiers = @([IO.Directory]::EnumerateFiles($chemin, '*.cfg') | Where-Object { [IO.Path]::GetFileNameWithoutExtension($_) -match '^[0-9a-fA-F]{12}$' } | Select-Object -First 12)
            foreach ($f in $fichiers) {
                try {
                    $mac = [IO.Path]::GetFileNameWithoutExtension($f).ToLower()
                    $p = Resolve-Poste ([pscustomobject]@{ Mac = $mac; Brand = ''; User = ''; Pass = ''; Srv1 = ''; Master = $f; ExtDir = $null; FieldFile = $f; Def = $null }) $chemin
                    $ip = "$(Get-Field (Read-Text $p.FieldFile) $p.Def.SrvKeys[0] $p.Def.Style)".Trim()
                    if (Test-PbxIp $ip) { $ips[$ip] = 1 + [int]$ips[$ip] }
                } catch {}
            }
            $out.Add([pscustomobject]@{ Ville = $ville; Etab = $etab; Ips = $ips })
        }
    }
    $out.ToArray()
}

function Update-PbxIpDepuisPostes {
    $prog = Show-CancelPopup "PBX_IP.json" "Lecture des postes..." (Get-AppOwner)
    try { $detectes = @(Get-PbxIpDetectes $prog); $annule = $prog.State.Cancelled } finally { Close-CancelPopup $prog }
    if ($annule) { if ($script:statusLbl) { $script:statusLbl.Text = "Génération de PBX_IP.json annulée -- rien n'a été modifié." }; return }
    Load-PbxIp
    $ajouts = @(); $diff = @(); $mixtes = @(); $sans = @(); $connus = @{}
    foreach ($d in $detectes) {
        $nom = Format-VilleEtab $d.Ville $d.Etab
        $connus["$($d.Ville)".ToLowerInvariant() + '|' + "$($d.Etab)".ToLowerInvariant()] = $true
        $trie = @($d.Ips.GetEnumerator() | Sort-Object Value -Descending)
        if ($trie.Count -eq 0) { $sans += $nom; continue }
        $ip = $trie[0].Key
        if ($trie.Count -gt 1) { $mixtes += "$nom : " + (($trie | ForEach-Object { "$($_.Key) (x$($_.Value))" }) -join ', ') }
        $actuelle = Get-PbxIp $d.Ville $d.Etab
        if (-not $actuelle) { $ajouts += [pscustomobject]@{ Ville = $d.Ville; Etab = $d.Etab; Ip = $ip; Nom = $nom } }
        elseif ($actuelle -ne $ip) { $diff += "$nom : fichier $actuelle, postes $ip" }
    }
    $orphelins = @($script:PbxIp.Keys | Where-Object { -not $connus.ContainsKey($_) } | Sort-Object)
    $bloc = {
        param($titre, $lignes)
        if ($lignes.Count -eq 0) { return "" }
        $l = @($lignes | Select-Object -First 15)
        "`r`n$titre ($($lignes.Count)) :`r`n  " + ($l -join "`r`n  ") + $(if ($lignes.Count -gt 15) { "`r`n  (+ $($lignes.Count - 15) autres)" })
    }
    $texte = "$($detectes.Count) établissement(s) lu(s)." +
        (& $bloc "À ajouter" @($ajouts | ForEach-Object { "$($_.Nom) -> $($_.Ip)" })) +
        (& $bloc "Différent du fichier (non modifié)" $diff) +
        (& $bloc "Plusieurs IP dans l'établissement" $mixtes) +
        (& $bloc "Aucune IP trouvée" $sans) +
        (& $bloc "Dans le fichier mais sans dossier correspondant" $orphelins)
    if ($ajouts.Count -eq 0) { Msg "$texte`r`n`r`nRien à ajouter." "PBX_IP.json"; return }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "$texte`r`n`r`nAjouter les $($ajouts.Count) IP à PBX_IP.json ?", "PBX_IP.json", 'YesNo', 'Question')
    if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $racine = [ordered]@{}
    if (Test-Path $script:PbxIpFile) {
        foreach ($pv in (Get-JsonProprietes (ConvertFrom-JsonTolerant (Get-Content $script:PbxIpFile -Raw)))) {
            $racine[$pv.Nom] = [ordered]@{}
            foreach ($pe in (Get-JsonProprietes $pv.Valeur)) { $racine[$pv.Nom][$pe.Nom] = "$($pe.Valeur)" }
        }
    }
    foreach ($a in $ajouts) {
        $kv = @($racine.Keys | Where-Object { $_ -ieq $a.Ville })[0]
        if ($null -eq $kv) { $kv = $a.Ville; $racine[$kv] = [ordered]@{} }
        $ke = @($racine[$kv].Keys | Where-Object { $_ -ieq $a.Etab })[0]
        if ($null -eq $ke) { $ke = $a.Etab }
        $racine[$kv][$ke] = $a.Ip
    }
    try {
        Save-Historique $script:PbxIpFile
        [IO.File]::WriteAllText($script:PbxIpFile, (ConvertTo-JsonLisible $racine), [Text.UTF8Encoding]::new($false))
    } catch { Msg "Échec de l'écriture :`r`n$($_.Exception.Message)" "PBX_IP.json" 'Error'; return }
    Load-PbxIp
    Write-LogAction "Générer PBX_IP" "$($ajouts.Count) IP ajoutée(s)"
    if ($script:statusLbl) { $script:statusLbl.Text = "PBX_IP.json : $($ajouts.Count) IP ajoutée(s). Rafraîchis l'onglet Plan numéros pour les voir." }
}

function Find-PlanMatches([string]$prefix) {
    $p = "$prefix".Trim()
    if ($p -notmatch '^\d+$') { return @() }
    $out = @()
    foreach ($e in $script:PlanNumerotation) {
        $width = "$($e.Fin)".Length
        if ($p.Length -gt $width) { continue }
        $lo = [int64]($p.PadRight($width, '0')); $hi = [int64]($p.PadRight($width, '9'))
        if (-not ($hi -lt $e.Debut -or $lo -gt $e.Fin)) { $out += $e }
    }
    return $out
}

function Test-PosteDansPlan([string]$numero, [string]$ville, [string]$etab) {
    if ($script:PlanNumerotation.Count -eq 0) { return $null }
    if ($numero -notmatch '^\d+$') { return $null }
    $n = [int64]$numero
    $matches = @($script:PlanNumerotation | Where-Object { $n -ge $_.Debut -and $n -le $_.Fin })
    if ($matches.Count -eq 0) {
        return [pscustomobject]@{ Ok = $false; Message = "Le numéro de poste $numero ne correspond à AUCUNE plage du plan de numérotation." }
    }
    if (@($matches | Where-Object { $_.Ville -eq $ville -and $_.Etablissement -eq $etab }).Count -gt 0) {
        return [pscustomobject]@{ Ok = $true; Message = "" }
    }
    $ailleurs = ($matches | ForEach-Object { "$($_.Ville) / $($_.Etablissement) ($($_.Debut)-$($_.Fin))" }) -join "`r`n"
    return [pscustomobject]@{ Ok = $false; Message = "Le numéro de poste $numero appartient à la plage d'un AUTRE établissement dans le plan :`r`n$ailleurs" }
}

# N° de la plage, à partir de $depart, absents de l'index des postes et des dossiers x***** de la ville.
function Get-PostesHorsInventaire($plage, [int64]$depart) {
    $pris = @{}
    foreach ($n in $script:PosteIndex.Keys) { $pris["$n"] = $true }
    foreach ($ville in @(Get-Villes | Where-Object { $_ -ieq $plage.Ville })) {
        foreach ($etab in @(Get-Etabs $ville)) {
            foreach ($racine in @(Get-ExtRoots (Get-EtabPath $ville $etab))) {
                foreach ($d in (Get-ChildItem -LiteralPath $racine -Directory -Filter 'x*' -ErrorAction SilentlyContinue)) { $pris[$d.Name.Substring(1)] = $true }
            }
        }
    }
    $out = New-Object System.Collections.Generic.List[string]
    for ($n = [Math]::Max([int64]$plage.Debut, $depart); $n -le $plage.Fin; $n++) { if (-not $pris.ContainsKey("$n")) { $out.Add("$n") } }
    , $out.ToArray()
}

function Set-ResultatPosteLibre([string]$texte, [string]$genre = '') {
    $s = $script:libre
    $s.Resultat.ForeColor = switch ($genre) { 'ok' { [System.Drawing.Color]::FromArgb(26, 127, 55) } 'erreur' { [System.Drawing.Color]::FromArgb(198, 40, 40) } default { $s.Couleur } }
    $s.Resultat.Text = $texte
}

function Find-PosteLibre {
    $s = $script:libre; $titre = "Trouver un poste libre"
    $s.Numero = ''; $s.Copier.Enabled = $false
    $plage = $s.Plages[$s.Combo.SelectedIndex]; $depart = $s.Depart.Text.Trim()
    if ($depart -and $depart -notmatch '^\d{1,12}$') { Set-ResultatPosteLibre "✖ Le n° de départ doit contenir seulement des chiffres." 'erreur'; return }
    $pbx = Get-PbxPlage $plage
    if (-not (Test-PbxIp $pbx)) { Set-ResultatPosteLibre "✖ Aucune IP de PBX valide pour cette plage (plan ou PBX_IP.json)." 'erreur'; return }
    $mdp = Get-MdpPbx $true
    if (-not $mdp) { return }
    Set-ResultatPosteLibre ''
    $numero = ''; $occupes = @(); $erreur = ''; $annule = $false
    $prog = Show-CancelPopup $titre "Lecture de l'inventaire..." $s.Form
    try {
        [System.Windows.Forms.Application]::DoEvents()
        $candidats = Get-PostesHorsInventaire $plage $(if ($depart) { [int64]$depart } else { [int64]$plage.Debut })
        if ($candidats.Count -and -not $prog.State.Cancelled) {
            $prog.Label.Text = "PBX $pbx : sip show peers..."; [System.Windows.Forms.Application]::DoEvents()
            $peers = Get-PeersPbx $pbx $mdp
            foreach ($n in $candidats) {
                if ($peers.ContainsKey($n)) { continue }
                [System.Windows.Forms.Application]::DoEvents()
                if ($prog.State.Cancelled) { break }
                $prog.Label.Text = "PBX $pbx : vérification du $n (peer, queue, plan de composition)..."; [System.Windows.Forms.Application]::DoEvents()
                $etat = Get-EtatPostePbx $pbx $n $mdp
                [System.Windows.Forms.Application]::DoEvents()
                if ($prog.State.Cancelled) { break }
                if ($etat -eq 'libre') { $numero = $n; break }
                $occupes += "$n ($etat)"
            }
        }
    } catch { $erreur = $_.Exception.Message }
    finally { $annule = $prog.State.Cancelled; Close-CancelPopup $prog }
    $ecartes = if ($occupes.Count) { "`r`nÉcartés par le PBX : " + (($occupes | Select-Object -Last 8) -join ', ') } else { '' }
    if ($erreur) {
        if ($erreur -eq 'Mot de passe incorrect') { $script:MdpPbx = $null }
        Set-ResultatPosteLibre "✖ $erreur" 'erreur'
    } elseif ($numero) {
        $s.Numero = $numero; $s.Copier.Enabled = $true
        $s.Depart.Text = "$([int64]$numero + 1)"
        Set-ResultatPosteLibre "✔ Poste libre : $numero  (PBX $pbx : ni peer, ni queue, ni plan de composition)$ecartes" 'ok'
        Write-LogAction $titre "$numero via $pbx"
    } elseif ($annule) { Set-ResultatPosteLibre "Recherche annulée.$ecartes" }
    else { Set-ResultatPosteLibre "Aucun poste libre trouvé jusqu'à la fin de la plage.$ecartes" 'erreur' }
}

# IP du PBX d'une plage du plan, à défaut celle de PBX_IP.json.
function Get-PbxPlage($plage) { if ($plage.Ip) { $plage.Ip } else { Get-PbxIp $plage.Ville $plage.Etablissement } }

# IP du PBX de la plage choisie, en lien vers sa page des extensions.
function Update-LienPbxLibre {
    $s = $script:libre; $ip = "$(Get-PbxPlage $s.Plages[$s.Combo.SelectedIndex])"; $ok = Test-PbxIp $ip
    $s.Lien.Text = $(if ($ok) { $ip } else { '—' }); $s.Lien.Enabled = $ok
}

function Show-PosteLibre([switch]$NoShow) {
    $titre = "Trouver un poste libre"
    if ($script:PlanNumerotation.Count -eq 0) { Msg "Aucune plage dans le plan de numérotation (Plan_numerotation.json)." $titre 'Warning'; return }
    $ville = "$($script:cbV.SelectedItem)"; $etab = "$($script:cbE.SelectedItem)"
    $groupes = @(@(), @(), @())
    foreach ($e in $script:PlanNumerotation) {
        $rang = if ($e.Ville -ine $ville) { 2 } elseif ($e.Etablissement -ieq $etab) { 0 } else { 1 }
        $groupes[$rang] += $e
    }
    $plages = @($groupes[0]) + @($groupes[1]) + @($groupes[2])
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $titre; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterParent'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.BackColor = $P.FormBg; $f.ForeColor = $P.Text
    $f.ClientSize = New-Object System.Drawing.Size(620, 220)
    $l1 = New-Object System.Windows.Forms.Label; $l1.Text = "Plage du plan :"; $l1.Left = 12; $l1.Top = 19; $l1.Width = 115
    $cb = New-Object System.Windows.Forms.ComboBox; $cb.Left = 130; $cb.Top = 16; $cb.Width = 478; $cb.DropDownStyle = 'DropDownList'; $cb.BackColor = $P.Input; $cb.ForeColor = $P.Text
    foreach ($e in $plages) { [void]$cb.Items.Add("$(Format-VilleEtab $e.Ville $e.Etablissement) : $($e.Debut)-$($e.Fin)" + $(if ($e.Desc) { " — $($e.Desc)" })) }
    $cb.SelectedIndex = 0
    $l2 = New-Object System.Windows.Forms.Label; $l2.Text = "À partir du n° :"; $l2.Left = 12; $l2.Top = 57; $l2.Width = 115
    $tb = New-Object System.Windows.Forms.TextBox; $tb.Left = 130; $tb.Top = 54; $tb.Width = 110; $tb.Text = "$($plages[0].Debut)"; $tb.BackColor = $P.Input; $tb.ForeColor = $P.Text
    Enable-TextUndo $tb
    $l3 = New-Object System.Windows.Forms.Label; $l3.Text = "PBX :"; $l3.Left = 265; $l3.Top = 57; $l3.Width = 48
    $lien = New-Object System.Windows.Forms.LinkLabel; $lien.Left = 315; $lien.Top = 54; $lien.Width = 160; $lien.Height = 24; $lien.TextAlign = 'MiddleLeft'
    $lien.LinkColor = $P.Accent; $lien.ActiveLinkColor = $P.Accent
    $res = New-Object System.Windows.Forms.Label; $res.Left = 12; $res.Top = 90; $res.Width = 596; $res.Height = 66
    $bChercher = New-Object System.Windows.Forms.Button; $bChercher.Text = "🔎 Chercher le suivant libre"; $bChercher.Left = 184; $bChercher.Width = 200
    $bCopier = New-Object System.Windows.Forms.Button; $bCopier.Text = "📋 Copier"; $bCopier.Left = 396; $bCopier.Width = 100; $bCopier.Enabled = $false
    $bFermer = New-Object System.Windows.Forms.Button; $bFermer.Text = "✖ Fermer"; $bFermer.Left = 508; $bFermer.Width = 100; $bFermer.DialogResult = 'Cancel'
    foreach ($b in @($bChercher, $bCopier, $bFermer)) { $b.Top = 177; $b.Height = 30; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }
    $f.Controls.AddRange(@($l1, $cb, $l2, $tb, $l3, $lien, $res, $bChercher, $bCopier, $bFermer))
    $f.AcceptButton = $bChercher; $f.CancelButton = $bFermer
    $script:libre = @{ Form = $f; Combo = $cb; Depart = $tb; Resultat = $res; Copier = $bCopier; Plages = $plages; Numero = ''; Couleur = $P.Text; Lien = $lien }
    Update-LienPbxLibre
    $lien.Add_LinkClicked({ Open-PbxWeb $script:libre.Lien.Text -Extensions })
    $cb.Add_SelectedIndexChanged({
        $s = $script:libre
        $s.Depart.Text = "$($s.Plages[$s.Combo.SelectedIndex].Debut)"; $s.Numero = ''; $s.Copier.Enabled = $false; Set-ResultatPosteLibre ''; Update-LienPbxLibre
    })
    $bChercher.Add_Click({ Find-PosteLibre })
    $bCopier.Add_Click({
        $n = $script:libre.Numero
        if ($n) { try { [System.Windows.Forms.Clipboard]::SetText($n); Set-ResultatPosteLibre "✔ Poste $n copié dans le presse-papiers." 'ok' } catch {} }
    })
    if ($NoShow) { return $f }
    try { [void]$f.ShowDialog((Get-AppOwner)) } finally { $f.Dispose() }
}

function Update-QSearchAvailability {
    if (-not $script:btnQSearch) { return }
    $script:btnQSearch.Enabled = ($script:PlanNumerotation.Count -gt 0 -or $script:MacIndex.Count -gt 0 -or $script:PosteIndex.Count -gt 0)
    if ($script:qsTip) {
        $script:qsTip.SetToolTip($script:btnQSearch, $(if ($script:btnQSearch.Enabled) { "Recherche rapide par n° de poste (tous brands si l'index Poste est à jour, sinon Polycom seulement) ou par MAC (tous brands)" } else { "Plan_numerotation.json et Poste_Index.json introuvables/invalides (dossier config)" }))
    }
}
$script:AliasesColonnes = [ordered]@{
    zone  = @('zone')
    ville = @('ville', 'municipalite', 'municipalité')
    site  = @('site', 'etablissement', 'établissement', 'installation')
    debut = @('plage ext debut', 'plage extension debut', 'ext debut', 'debut plage', 'début plage', 'debut')
    fin   = @('plage ext fin', 'plage extension fin', 'ext fin', 'fin plage', 'fin')
}

function ConvertTo-TexteNormalise {
    param([AllowNull()][object]$Valeur)
    if ($null -eq $Valeur) { return '' }
    $texte = ([string]$Valeur).Normalize([Text.NormalizationForm]::FormD).ToLowerInvariant().Trim()
    $sb = [Text.StringBuilder]::new()
    foreach ($caractere in $texte.ToCharArray()) {
        $categorie = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($caractere)
        if ($categorie -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($caractere) }
    }
    return ([regex]::Replace($sb.ToString(), '[^a-z0-9]+', ' ')).Trim()
}

function ConvertTo-NumeroPoste {
    param([AllowNull()][object]$Valeur)
    if ($null -eq $Valeur -or $Valeur -is [bool]) { return $null }
    if ($Valeur -is [byte] -or $Valeur -is [int16] -or $Valeur -is [int32] -or
        $Valeur -is [int64] -or $Valeur -is [single] -or $Valeur -is [double] -or
        $Valeur -is [decimal]) { return [int]$Valeur }
    $correspondance = [regex]::Match(([string]$Valeur -replace '\s', ''), '\d{3,}')
    if ($correspondance.Success) { return [int]$correspondance.Value }
    return $null
}

function Get-CelluleExcelTexte {
    param([object]$Feuille, [int]$Ligne, [int]$Colonne)
    $valeur = $Feuille.Cells.Item($Ligne, $Colonne).Value2
    if ($null -eq $valeur) { return '' }
    return ([string]$valeur).Trim()
}

function Find-ColonnesExcel {
    param([object]$Feuille, [int]$MaxLigne, [int]$MaxColonne)
    $meilleurScore = -1; $meilleureLigne = $null; $meilleuresColonnes = $null
    $limite = [Math]::Min($MaxLigne, 30)
    for ($ligne = 1; $ligne -le $limite; $ligne++) {
        $trouvees = @{}
        for ($colonne = 1; $colonne -le $MaxColonne; $colonne++) {
            $entete = ConvertTo-TexteNormalise (Get-CelluleExcelTexte $Feuille $ligne $colonne)
            if (-not $entete) { continue }
            foreach ($cle in $script:AliasesColonnes.Keys) {
                if ($trouvees.ContainsKey($cle)) { continue }
                foreach ($alias in $script:AliasesColonnes[$cle]) {
                    $aliasNormalise = ConvertTo-TexteNormalise $alias
                    if ($entete -eq $aliasNormalise -or $entete.Contains($aliasNormalise)) { $trouvees[$cle] = $colonne; break }
                }
            }
        }
        $score = @('zone', 'ville', 'site', 'debut', 'fin').Where({ $trouvees.ContainsKey($_) }).Count
        if ($score -gt $meilleurScore) { $meilleurScore = $score; $meilleureLigne = $ligne; $meilleuresColonnes = $trouvees }
    }
    if ($meilleurScore -ge 4 -and $meilleuresColonnes.ContainsKey('debut') -and $meilleuresColonnes.ContainsKey('fin')) {
        return [pscustomobject]@{ Ligne = $meilleureLigne; Colonnes = $meilleuresColonnes }
    }
    return $null
}

function Convert-XlsxToPlages([string]$cheminXlsx) {
    $excel = $null; $classeur = $null; $mapping = $null; $feuilleMapping = $null
    try {
        try { $excel = New-Object -ComObject Excel.Application } catch { throw "Microsoft Excel doit être installé pour convertir un fichier XLSX." }
        $excel.Visible = $false; $excel.DisplayAlerts = $false
        $classeur = $excel.Workbooks.Open($cheminXlsx, 0, $true)
        $plages = [Collections.Generic.List[object]]::new()
        foreach ($feuille in @($classeur.Worksheets)) {
            $usedRange = $null
            try {
                $usedRange = $feuille.UsedRange
                $maxLigne = $usedRange.Row + $usedRange.Rows.Count - 1
                $maxColonne = $usedRange.Column + $usedRange.Columns.Count - 1
                $schema = Find-ColonnesExcel $feuille $maxLigne $maxColonne
                if ($null -eq $schema) { continue }
                if ($null -eq $mapping) {
                    $mapping = @{}
                    foreach ($cle in @('zone', 'ville', 'site', 'debut', 'fin')) {
                        if ($schema.Colonnes.ContainsKey($cle)) { $mapping[$cle] = Get-CelluleExcelTexte $feuille $schema.Ligne $schema.Colonnes[$cle] }
                    }
                    $feuilleMapping = $feuille.Name
                }
                for ($ligne = $schema.Ligne + 1; $ligne -le $maxLigne; $ligne++) {
                    $debut = ConvertTo-NumeroPoste (Get-CelluleExcelTexte $feuille $ligne $schema.Colonnes['debut'])
                    $fin = ConvertTo-NumeroPoste (Get-CelluleExcelTexte $feuille $ligne $schema.Colonnes['fin'])
                    if ($null -eq $debut -or $null -eq $fin -or $debut -gt $fin) { continue }
                    $zone = if ($schema.Colonnes.ContainsKey('zone')) { Get-CelluleExcelTexte $feuille $ligne $schema.Colonnes['zone'] } else { '' }
                    $ville = if ($schema.Colonnes.ContainsKey('ville')) { Get-CelluleExcelTexte $feuille $ligne $schema.Colonnes['ville'] } else { '' }
                    $site = if ($schema.Colonnes.ContainsKey('site')) { Get-CelluleExcelTexte $feuille $ligne $schema.Colonnes['site'] } else { '' }
                    if (-not ($zone -or $ville -or $site)) { continue }
                    $plages.Add([pscustomobject][ordered]@{ Zone = $zone; Ville = $ville; Site = $site; Debut = $debut; Fin = $fin; Capacite = ($fin - $debut) + 1 })
                }
            } finally {
                if ($null -ne $usedRange) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($usedRange) }
                [void][Runtime.InteropServices.Marshal]::ReleaseComObject($feuille)
            }
        }
        return [pscustomobject]@{ Plages = $plages; Mapping = $mapping; Feuille = $feuilleMapping }
    } finally {
        if ($null -ne $classeur) { try { $classeur.Close($false) } catch {}; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($classeur) }
        if ($null -ne $excel) { try { $excel.Quit() } catch {}; [void][Runtime.InteropServices.Marshal]::ReleaseComObject($excel) }
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    }
}

function Find-SofficeExe {
    $cmd = Get-Command soffice.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @("$env:ProgramFiles\LibreOffice\program\soffice.exe", "${env:ProgramFiles(x86)}\LibreOffice\program\soffice.exe")) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Convert-XlsxToPlagesViaLibreOffice([string]$cheminXlsx, [string]$soffice) {
    $tmpDir = Join-Path ([IO.Path]::GetTempPath()) ("plan_lo_" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    try {
        $args = @('--headless', '--convert-to', 'csv', '--outdir', $tmpDir, $cheminXlsx)
        $proc = Start-Process -FilePath $soffice -ArgumentList $args -Wait -PassThru -WindowStyle Hidden
        if ($proc.ExitCode -ne 0) { throw "LibreOffice a échoué (code $($proc.ExitCode))." }
        $csvGenere = Join-Path $tmpDir ([IO.Path]::GetFileNameWithoutExtension($cheminXlsx) + '.csv')
        if (-not (Test-Path $csvGenere)) { throw "LibreOffice n'a produit aucun CSV -- fichier attendu introuvable." }
        $resultat = Convert-CsvToPlages $csvGenere
        $resultat.Feuille = "1re feuille seulement -- converti via LibreOffice, PAS Excel"
        return $resultat
    } finally {
        Remove-Item -Path $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem -ErrorAction SilentlyContinue

function ConvertFrom-ColonneLettre([string]$lettres) {
    $n = 0
    foreach ($c in $lettres.ToUpperInvariant().ToCharArray()) { $n = ($n * 26) + ([int][char]$c - [int][char]'A' + 1) }
    return $n
}

function Get-XlsxSharedStrings([System.IO.Compression.ZipArchive]$archive) {
    $entree = $archive.GetEntry('xl/sharedStrings.xml')
    if (-not $entree) { return @() }
    $flux = $entree.Open()
    try { $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8); [xml]$xml = $lecteur.ReadToEnd() }
    finally { $flux.Dispose() }
    $out = [Collections.Generic.List[string]]::new()
    foreach ($si in @($xml.sst.si)) {
        if ($null -eq $si) { $out.Add(''); continue }
        if ($si.t -is [string]) { $out.Add($si.t) }
        elseif ($si.t) { $out.Add([string]$si.t.'#text') }
        elseif ($si.r) { $out.Add(((@($si.r) | ForEach-Object { if ($_.t -is [string]) { $_.t } else { [string]$_.t.'#text' } }) -join '')) }
        else { $out.Add('') }
    }
    return $out.ToArray()
}

function Get-XlsxGrille([System.IO.Compression.ZipArchive]$archive, [string]$nomEntree, [string[]]$sharedStrings) {
    $entree = $archive.GetEntry($nomEntree)
    if (-not $entree) { return $null }
    $flux = $entree.Open()
    try { $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8); [xml]$xml = $lecteur.ReadToEnd() }
    finally { $flux.Dispose() }
    $cellules = @{}; $maxLigne = 0; $maxColonne = 0
    foreach ($ligneXml in @($xml.worksheet.sheetData.row)) {
        if ($null -eq $ligneXml) { continue }
        foreach ($c in @($ligneXml.c)) {
            if ($null -eq $c -or -not $c.r -or $c.r -notmatch '^([A-Z]+)(\d+)$') { continue }
            $col = ConvertFrom-ColonneLettre $Matches[1]; $lig = [int]$Matches[2]
            $idx = 0
            $texte =
                if ($c.t -eq 's') { if ([int]::TryParse([string]$c.v, [ref]$idx) -and $idx -ge 0 -and $idx -lt $sharedStrings.Count) { $sharedStrings[$idx] } else { '' } }
                elseif ($c.t -eq 'inlineStr') { if ($c.is -and $c.is.t) { [string]$c.is.t } else { '' } }
                else { [string]$c.v }
            $cellules["$lig,$col"] = $texte
            if ($lig -gt $maxLigne) { $maxLigne = $lig }
            if ($col -gt $maxColonne) { $maxColonne = $col }
        }
    }
    return [pscustomobject]@{ Cellules = $cellules; MaxLigne = $maxLigne; MaxColonne = $maxColonne }
}

function Get-CelluleGrilleTexte([object]$Grille, [int]$Ligne, [int]$Colonne) {
    $v = $Grille.Cellules["$Ligne,$Colonne"]
    if ($null -eq $v) { return '' }
    return "$v".Trim()
}

function Find-ColonnesGrille([object]$Grille) {
    $meilleurScore = -1; $meilleureLigne = $null; $meilleuresColonnes = $null
    $limite = [Math]::Min($Grille.MaxLigne, 30)
    for ($ligne = 1; $ligne -le $limite; $ligne++) {
        $trouvees = @{}
        for ($colonne = 1; $colonne -le $Grille.MaxColonne; $colonne++) {
            $entete = ConvertTo-TexteNormalise (Get-CelluleGrilleTexte $Grille $ligne $colonne)
            if (-not $entete) { continue }
            foreach ($cle in $script:AliasesColonnes.Keys) {
                if ($trouvees.ContainsKey($cle)) { continue }
                foreach ($alias in $script:AliasesColonnes[$cle]) {
                    $aliasNormalise = ConvertTo-TexteNormalise $alias
                    if ($entete -eq $aliasNormalise -or $entete.Contains($aliasNormalise)) { $trouvees[$cle] = $colonne; break }
                }
            }
        }
        $score = @('zone', 'ville', 'site', 'debut', 'fin').Where({ $trouvees.ContainsKey($_) }).Count
        if ($score -gt $meilleurScore) { $meilleurScore = $score; $meilleureLigne = $ligne; $meilleuresColonnes = $trouvees }
    }
    if ($meilleurScore -ge 4 -and $meilleuresColonnes.ContainsKey('debut') -and $meilleuresColonnes.ContainsKey('fin')) {
        return [pscustomobject]@{ Ligne = $meilleureLigne; Colonnes = $meilleuresColonnes }
    }
    return $null
}

function Convert-XlsxToPlagesNatif([string]$cheminXlsx) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $archive = [System.IO.Compression.ZipFile]::OpenRead($cheminXlsx)
    try {
        $sharedStrings = Get-XlsxSharedStrings $archive
        $feuilles = @($archive.Entries | Where-Object { $_.FullName -match '^xl/worksheets/sheet\d+\.xml$' } | Sort-Object FullName)
        if ($feuilles.Count -eq 0) { throw "Fichier XLSX invalide ou vide (aucune feuille trouvée)." }
        $plages = [Collections.Generic.List[object]]::new()
        $mapping = $null; $feuilleMapping = $null
        foreach ($f in $feuilles) {
            $grille = Get-XlsxGrille $archive $f.FullName $sharedStrings
            if ($null -eq $grille -or $grille.MaxLigne -eq 0) { continue }
            $schema = Find-ColonnesGrille $grille
            if ($null -eq $schema) { continue }
            if ($null -eq $mapping) {
                $mapping = @{}
                foreach ($cle in @('zone', 'ville', 'site', 'debut', 'fin')) {
                    if ($schema.Colonnes.ContainsKey($cle)) { $mapping[$cle] = Get-CelluleGrilleTexte $grille $schema.Ligne $schema.Colonnes[$cle] }
                }
                $feuilleMapping = "$($f.Name) -- lecture native, sans Excel/LibreOffice"
            }
            for ($ligne = $schema.Ligne + 1; $ligne -le $grille.MaxLigne; $ligne++) {
                $debut = ConvertTo-NumeroPoste (Get-CelluleGrilleTexte $grille $ligne $schema.Colonnes['debut'])
                $fin = ConvertTo-NumeroPoste (Get-CelluleGrilleTexte $grille $ligne $schema.Colonnes['fin'])
                if ($null -eq $debut -or $null -eq $fin -or $debut -gt $fin) { continue }
                $zone = if ($schema.Colonnes.ContainsKey('zone')) { Get-CelluleGrilleTexte $grille $ligne $schema.Colonnes['zone'] } else { '' }
                $ville = if ($schema.Colonnes.ContainsKey('ville')) { Get-CelluleGrilleTexte $grille $ligne $schema.Colonnes['ville'] } else { '' }
                $site = if ($schema.Colonnes.ContainsKey('site')) { Get-CelluleGrilleTexte $grille $ligne $schema.Colonnes['site'] } else { '' }
                if (-not ($zone -or $ville -or $site)) { continue }
                $plages.Add([pscustomobject][ordered]@{ Zone = $zone; Ville = $ville; Site = $site; Debut = $debut; Fin = $fin; Capacite = ($fin - $debut) + 1 })
            }
        }
        return [pscustomobject]@{ Plages = $plages; Mapping = $mapping; Feuille = $feuilleMapping }
    } finally { $archive.Dispose() }
}

function Convert-XlsxAuto([string]$cheminXlsx) {
    try { return Convert-XlsxToPlages $cheminXlsx }
    catch { if ($_.Exception.Message -notmatch 'Excel doit être installé') { throw } }
    $soffice = Find-SofficeExe
    if ($soffice) {
        try { return Convert-XlsxToPlagesViaLibreOffice $cheminXlsx $soffice } catch {}
    }
    return Convert-XlsxToPlagesNatif $cheminXlsx
}

function Convert-CsvToPlages([string]$cheminCsv) {
    $lignes = @(Import-Csv -LiteralPath $cheminCsv -Encoding UTF8)
    if ($lignes.Count -eq 0) { throw "CSV vide ou illisible." }
    $entetes = $lignes[0].PSObject.Properties.Name
    $trouvees = @{}
    foreach ($entete in $entetes) {
        $norm = ConvertTo-TexteNormalise $entete
        if (-not $norm) { continue }
        foreach ($cle in $script:AliasesColonnes.Keys) {
            if ($trouvees.ContainsKey($cle)) { continue }
            foreach ($alias in $script:AliasesColonnes[$cle]) {
                $aliasNormalise = ConvertTo-TexteNormalise $alias
                if ($norm -eq $aliasNormalise -or $norm.Contains($aliasNormalise)) { $trouvees[$cle] = $entete; break }
            }
        }
    }
    if (-not ($trouvees.ContainsKey('debut') -and $trouvees.ContainsKey('fin'))) { throw "Colonnes Début/Fin introuvables dans l'en-tête du CSV." }
    $plages = [Collections.Generic.List[object]]::new()
    foreach ($ligne in $lignes) {
        $debut = ConvertTo-NumeroPoste $ligne.($trouvees['debut'])
        $fin = ConvertTo-NumeroPoste $ligne.($trouvees['fin'])
        if ($null -eq $debut -or $null -eq $fin -or $debut -gt $fin) { continue }
        $zone = if ($trouvees.ContainsKey('zone')) { "$($ligne.($trouvees['zone']))".Trim() } else { '' }
        $ville = if ($trouvees.ContainsKey('ville')) { "$($ligne.($trouvees['ville']))".Trim() } else { '' }
        $site = if ($trouvees.ContainsKey('site')) { "$($ligne.($trouvees['site']))".Trim() } else { '' }
        if (-not ($zone -or $ville -or $site)) { continue }
        $plages.Add([pscustomobject][ordered]@{ Zone = $zone; Ville = $ville; Site = $site; Debut = $debut; Fin = $fin; Capacite = ($fin - $debut) + 1 })
    }
    return [pscustomobject]@{ Plages = $plages; Mapping = $trouvees; Feuille = $null }
}

function Confirm-ColonneMapping($mapping, [string]$source, [string]$feuille) {
    $ordre = @('zone', 'ville', 'site', 'debut', 'fin')
    $noms = @{ zone = 'Zone'; ville = 'Ville'; site = 'Site / Établissement'; debut = 'Début (obligatoire)'; fin = 'Fin (obligatoire)' }
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Vérifier les colonnes détectées"; $f.FormBorderStyle = 'Sizable'; $f.StartPosition = 'CenterParent'
    $f.MinimizeBox = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.ClientSize = New-Object System.Drawing.Size(560, 400)
    $f.MinimumSize = New-Object System.Drawing.Size(460, 320); $f.BackColor = $P.FormBg
    $entete = if ($feuille) { "Feuille « $feuille »`r`nde $(Split-Path -Leaf $source) :" } else { "En-tête de $(Split-Path -Leaf $source) :" }
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $entete; $lbl.Left = 12; $lbl.Top = 10; $lbl.Width = 536; $lbl.Height = 44; $lbl.Anchor = 'Top,Left,Right'; $lbl.ForeColor = $P.Text
    $liste = New-Object System.Windows.Forms.ListView
    $liste.View = 'Details'; $liste.FullRowSelect = $true; $liste.GridLines = $true; $liste.HideSelection = $false; $liste.MultiSelect = $false
    $liste.Left = 12; $liste.Top = 58; $liste.Width = 536; $liste.Height = 262; $liste.Anchor = 'Top,Bottom,Left,Right'
    $liste.BackColor = $P.Grid; $liste.ForeColor = $P.Text
    [void]$liste.Columns.Add("Champ", 190); [void]$liste.Columns.Add("Colonne détectée dans le fichier", 320)
    foreach ($cle in $ordre) {
        $val = if ($mapping.ContainsKey($cle)) { $mapping[$cle] } else { $null }
        $item = [System.Windows.Forms.ListViewItem]::new($noms[$cle])
        [void]$item.SubItems.Add($(if ($val) { $val } else { '(non trouvée)' }))
        if (-not $val) { $item.ForeColor = $P.Warn }
        [void]$liste.Items.Add($item)
    }
    $lblQ = New-Object System.Windows.Forms.Label
    $lblQ.Text = "Ces colonnes sont-elles correctes ? (Oui = écrire le JSON -- Non = annuler, rien n'est modifié)"; $lblQ.Left = 12; $lblQ.Top = 326; $lblQ.Width = 536; $lblQ.Height = 20; $lblQ.Anchor = 'Bottom,Left,Right'; $lblQ.ForeColor = $P.Text
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "✔ Oui"; $ok.DialogResult = 'Yes'; $ok.Left = 356; $ok.Top = 356; $ok.Width = 90; $ok.Height = 28; $ok.Anchor = 'Bottom,Right'
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = "✖ Non"; $ca.DialogResult = 'No'; $ca.Left = 458; $ca.Top = 356; $ca.Width = 90; $ca.Height = 28; $ca.Anchor = 'Bottom,Right'
    foreach ($b in @($ok, $ca)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }
    $f.Controls.AddRange(@($lbl, $liste, $lblQ, $ok, $ca)); $f.AcceptButton = $ok; $f.CancelButton = $ca
    return ($f.ShowDialog($script:form) -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Convert-PlanSourceToJson {}
$script:MacIndexFile = Join-Path $script:ConfigDir "Mac_Index.json"
$script:MacIndex = @{}
$script:IpTel = @{}

function Convert-MacIndexLegacy {
    if (-not (Test-Path -LiteralPath $script:MacIndexFile)) { return }
    try {
        $raw = Get-Content $script:MacIndexFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($p in @($raw.Postes)) {
            $m = Normalize-Mac "$($p.Mac)"
            if ((Test-Mac $m) -and -not $script:MacIndex.ContainsKey($m)) { $script:MacIndex[$m] = [pscustomobject]@{ Ville = "$($p.Ville)"; Etablissement = "$($p.Etablissement)" } }
        }
        Save-PosteIndex
        Save-Historique $script:MacIndexFile
        Remove-Item -LiteralPath $script:MacIndexFile -Force
    } catch {}
}

function Save-MacIndex { Save-PosteIndex }

function Set-MacIndexEntry([string]$mac, [string]$ville, [string]$etab, [bool]$Persister = $true) {
    $m = Normalize-Mac $mac
    if (-not (Test-Mac $m)) { return }
    $script:MacIndex[$m] = [pscustomobject]@{ Ville = $ville; Etablissement = $etab }
    if ($Persister) { Save-MacIndex }
}

function Remove-MacIndexEntry([string]$mac, [bool]$Persister = $true) {
    $m = Normalize-Mac $mac
    if ($script:MacIndex.ContainsKey($m)) { $script:MacIndex.Remove($m); if ($Persister) { Save-MacIndex } }
}

$script:PosteIndexFile = Join-Path $script:ConfigDir "Poste_Index.json"
$script:PosteIndex = @{}

function Load-PosteIndex {
    $script:PosteIndex = @{}; $script:MacIndex = @{}; $script:IpTel = @{}
    try {
        if (Test-Path $script:PosteIndexFile) {
            $raw = Get-Content $script:PosteIndexFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            foreach ($p in @($raw.Postes)) {
                $mac = Normalize-Mac "$($p.Mac)"
                if (-not (Test-Mac $mac)) { continue }
                $ipt = "$($p.'IP Téléphone')".Trim()
                if ($ipt) { $script:IpTel[$mac] = $ipt }
                $script:MacIndex[$mac] = [pscustomobject]@{ Ville = "$($p.Ville)"; Etablissement = "$($p.Etablissement)" }
                $poste = "$($p.Poste)".Trim()
                if ($poste -match '^\d+$') { $script:PosteIndex[$poste] = [pscustomobject]@{ Mac = $mac; Ville = "$($p.Ville)"; Etablissement = "$($p.Etablissement)" } }
            }
        }
    } catch { $script:PosteIndex = @{}; $script:MacIndex = @{}; $script:IpTel = @{} }
    Convert-MacIndexLegacy
}

function Save-PosteIndex {
    try {
        $parMac = @{}
        foreach ($n in $script:PosteIndex.Keys) { $parMac[$script:PosteIndex[$n].Mac] = $n }
        $postes = New-Object System.Collections.Generic.List[object]
        foreach ($m in @($script:MacIndex.Keys | Sort-Object)) {
            $postes.Add([pscustomobject]@{ Poste = $(if ($parMac.ContainsKey($m)) { $parMac[$m] } else { '' }); Mac = $m; Ville = $script:MacIndex[$m].Ville; Etablissement = $script:MacIndex[$m].Etablissement; 'IP Téléphone' = $(if ($script:IpTel.ContainsKey($m)) { $script:IpTel[$m] } else { '' }) })
        }
        foreach ($n in $script:PosteIndex.Keys) {
            if (-not $script:MacIndex.ContainsKey($script:PosteIndex[$n].Mac)) { $postes.Add([pscustomobject]@{ Poste = $n; Mac = $script:PosteIndex[$n].Mac; Ville = $script:PosteIndex[$n].Ville; Etablissement = $script:PosteIndex[$n].Etablissement; 'IP Téléphone' = $(if ($script:IpTel.ContainsKey($script:PosteIndex[$n].Mac)) { $script:IpTel[$script:PosteIndex[$n].Mac] } else { '' }) }) }
        }
        $contenu = [ordered]@{ Genere = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); NombrePostes = $postes.Count; Postes = $postes.ToArray() }
        $tmp = "$script:PosteIndexFile.tmp"
        $json = $contenu | ConvertTo-Json -Depth 4
        [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $tmp -Destination $script:PosteIndexFile -Force
    } catch {}
}

function Set-PosteIndexEntry([string]$poste, [string]$mac, [string]$ville, [string]$etab, [bool]$Persister = $true) {
    $p = "$poste".Trim(); $m = Normalize-Mac $mac
    if (-not $p -or $p -notmatch '^\d+$' -or -not (Test-Mac $m)) { return }
    $script:PosteIndex[$p] = [pscustomobject]@{ Mac = $m; Ville = $ville; Etablissement = $etab }
    if ($Persister) { Save-PosteIndex }
}

function Remove-PosteIndexEntry([string]$poste, [bool]$Persister = $true) {
    $p = "$poste".Trim()
    if ($script:PosteIndex.ContainsKey($p)) { $script:PosteIndex.Remove($p); if ($Persister) { Save-PosteIndex } }
}

function Remove-PosteIndexForMac([string]$mac, [string]$gardeUser, [bool]$Persister = $true) {
    $m = Normalize-Mac $mac; $g = "$gardeUser".Trim(); $touche = $false
    foreach ($k in @($script:PosteIndex.Keys)) {
        if ($k -ne $g -and $script:PosteIndex[$k].Mac -eq $m) { $script:PosteIndex.Remove($k); $touche = $true }
    }
    if ($touche -and $Persister) { Save-PosteIndex }
}

function Center-ProgressPopup($prog, $Owner = $script:form) {
    if (-not $prog -or -not $prog.Form -or -not $Owner) { return }
    $x = $Owner.Left + [int](($Owner.Width - $prog.Form.Width) / 2)
    $y = $Owner.Top + [int](($Owner.Height - $prog.Form.Height) / 2)
    $prog.Form.Location = New-Object System.Drawing.Point($x, $y)
}

function Show-ProgressPopup([string]$titre, [string]$texteDepart, $Owner = $script:form) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $titre; $f.FormBorderStyle = 'FixedDialog'; $f.ControlBox = $false; $f.MinimizeBox = $false; $f.MaximizeBox = $false
    $f.StartPosition = 'Manual'; $f.ShowInTaskbar = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $f.ClientSize = New-Object System.Drawing.Size(380, 90); $f.BackColor = $P.FormBg
    $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = $texteDepart; $lbl.Left = 16; $lbl.Top = 14; $lbl.Width = 348; $lbl.Height = 36; $lbl.ForeColor = $P.Text
    $bar = New-Object System.Windows.Forms.ProgressBar; $bar.Style = 'Marquee'; $bar.MarqueeAnimationSpeed = 30; $bar.Left = 16; $bar.Top = 54; $bar.Width = 348; $bar.Height = 18
    $f.Controls.AddRange(@($lbl, $bar))
    if ($Owner) { $Owner.Enabled = $false }
    $prog = [pscustomobject]@{ Form = $f; Label = $lbl; Bar = $bar; Owner = $Owner }
    Center-ProgressPopup $prog $Owner
    $f.Show($Owner)
    [System.Windows.Forms.Application]::DoEvents()
    return $prog
}

function Close-ProgressPopup($prog) {
    $ownerAFermer = if ($prog -and $prog.Owner) { $prog.Owner } else { $script:form }
    if ($ownerAFermer) { $ownerAFermer.Enabled = $true }
    if ($prog -and $prog.Form) { $prog.Form.Close() }
    if ($ownerAFermer) {
        $fenetre = $ownerAFermer.TopLevelControl
        if ($fenetre -is [System.Windows.Forms.Form]) { $fenetre.Activate() }
        $ownerAFermer.Focus() | Out-Null
    }
}

function Set-ProgressPopupValue($prog, [int]$valeur, [int]$max, [string]$texte = "") {
    $bar = $prog.Bar
    if ($bar.Style -ne 'Continuous') { $bar.Style = 'Continuous'; $bar.Minimum = 0 }
    $bar.Maximum = [Math]::Max(1, $max); $bar.Value = [Math]::Max(0, [Math]::Min($valeur, $bar.Maximum))
    if ($texte) { $prog.Label.Text = $texte }
    [System.Windows.Forms.Application]::DoEvents()
}

function Show-CancelPopup([string]$titre, [string]$texteDepart, $Owner = $script:form) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $titre; $f.FormBorderStyle = 'FixedDialog'; $f.ControlBox = $false; $f.MinimizeBox = $false; $f.MaximizeBox = $false
    $f.StartPosition = 'Manual'; $f.ShowInTaskbar = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $f.ClientSize = New-Object System.Drawing.Size(380, 112); $f.BackColor = $P.FormBg
    $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = $texteDepart; $lbl.Left = 16; $lbl.Top = 14; $lbl.Width = 348; $lbl.Height = 46; $lbl.ForeColor = $P.Text
    $state = [pscustomobject]@{ Cancelled = $false }
    $btn = New-Object System.Windows.Forms.Button; $btn.Text = "✖ Annuler"; $btn.Width = 100; $btn.Height = 28; $btn.Left = 140; $btn.Top = 68
    $btn.Add_Click({ $state.Cancelled = $true }.GetNewClosure())
    $f.Controls.AddRange(@($lbl, $btn))
    $f.Add_FormClosing({ param($s, $e) $state.Cancelled = $true }.GetNewClosure())
    if ($Owner) { $Owner.Enabled = $false }
    $popup = [pscustomobject]@{ Form = $f; State = $state; Label = $lbl; Owner = $Owner }
    Center-ProgressPopup $popup $Owner
    $f.Show($Owner)
    [System.Windows.Forms.Application]::DoEvents()
    return $popup
}

function Close-CancelPopup($popup) {
    $ownerAFermer = if ($popup -and $popup.Owner) { $popup.Owner } else { $script:form }
    if ($ownerAFermer) { $ownerAFermer.Enabled = $true }
    if ($popup -and $popup.Form) { $popup.Form.Close() }
    if ($ownerAFermer) {
        $fenetre = $ownerAFermer.TopLevelControl
        if ($fenetre -is [System.Windows.Forms.Form]) { $fenetre.Activate() }
        $ownerAFermer.Focus() | Out-Null
    }
}

function Show-SplashScreen {
    $f = New-Object System.Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.StartPosition = 'CenterScreen'; $f.ShowInTaskbar = $false; $f.TopMost = $true
    $f.ClientSize = New-Object System.Drawing.Size(360, 120); $f.BackColor = [System.Drawing.Color]::FromArgb(32, 32, 32)
    $icoPathSplash = Join-Path $PSScriptRoot "telm.ico"
    if (Test-Path -LiteralPath $icoPathSplash) { try { $f.Icon = New-Object System.Drawing.Icon($icoPathSplash) } catch {} }
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $script:APPNAME + "`r`nChargement..."
    $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $lbl.ForeColor = [System.Drawing.Color]::White
    $lbl.TextAlign = 'MiddleCenter'; $lbl.Left = 16; $lbl.Top = 14; $lbl.Width = 328; $lbl.Height = 46
    $bar = New-Object System.Windows.Forms.ProgressBar; $bar.Style = 'Marquee'; $bar.MarqueeAnimationSpeed = 30
    $bar.Left = 16; $bar.Top = 74; $bar.Width = 328; $bar.Height = 18
    $lblVer = New-Object System.Windows.Forms.Label
    $lblVer.Text = "v$script:VERSION" + " " + "$script:STAGE" + " PowerShell Mobile"
    $lblVer.Font = New-Object System.Drawing.Font("Segoe UI", 7.5); $lblVer.ForeColor = [System.Drawing.Color]::FromArgb(156, 163, 175)
    $lblVer.TextAlign = 'MiddleCenter'; $lblVer.Left = 16; $lblVer.Top = 96; $lblVer.Width = 328; $lblVer.Height = 16
    $f.Controls.AddRange(@($lbl, $bar, $lblVer))
    $f.Show()
    $f.Refresh()
    [CenteredMessageBox]::Splash = $f
    return [pscustomobject]@{ Form = $f; Bar = $bar }
}

function Close-SplashScreen($splash) {
    if (-not $splash) { return }
    [CenteredMessageBox]::Splash = $null
    $f = $splash.Form; $bar = $splash.Bar
    if ($f -and $bar) {
        $bar.Style = 'Continuous'; $bar.Minimum = 0; $bar.Maximum = 100; $bar.Value = 0
        for ($i = 1; $i -le 20; $i++) {
            $bar.Value = [Math]::Min(100, $i * 5)
            $f.Refresh()
            Start-Sleep -Milliseconds 50
        }
    }
    if ($f) { $f.Close(); $f.Dispose() }
}

function Update-IpTelephoneDepuisPbx([object]$p) {
    $poste = "$($script:curUser)".Trim(); $pbx = "$($script:curSrv1)".Trim(); $mac = Normalize-Mac "$($p.Mac)"
    if ($poste -notmatch '^\d+$' -or -not (Test-PbxIp $pbx)) { return }
    $mdp = Get-MdpPbx
    if (-not $mdp) { return }
    $form = $script:form
    if ($form) { $form.Cursor = 'WaitCursor' }
    try { $res = Get-IpTelephonePbx $pbx $poste $mdp } finally { if ($form) { $form.Cursor = 'Default' } }
    if ($res.Code -ne 0) {
        $raison = if ($res.Code -eq -2) { 'ssh.exe introuvable' } else { Get-MessageEchecSsh $res.Sortie }
        if ($raison -eq 'Mot de passe incorrect') { $script:MdpPbx = $null }
        if ($script:statusLbl) { $script:statusLbl.Text = "IP du téléphone non lue : $raison" }
        return
    }
    $ipTel = if ($res.Ip) { $res.Ip } else { 'Unknown' }
    Set-IpTelLabel $ipTel
    if ($script:lblStatutTel) { $st = Get-StatutTelephone $res.Sortie; $script:lblStatutTel.Text = $st.Texte; $script:lblStatutTel.ForeColor = $st.Couleur }
    if ("$($script:IpTel[$mac])" -ne $ipTel) { $script:IpTel[$mac] = $ipTel; Save-PosteIndex }
}

function Update-IpTelephones($prog, [string]$mdp) {
    Load-PbxIp
    $parPbx = @{}
    foreach ($n in $script:PosteIndex.Keys) {
        $v = $script:PosteIndex[$n]
        $ip = Get-PbxIp $v.Ville $v.Etablissement
        if ($ip) { if (-not $parPbx.ContainsKey($ip)) { $parPbx[$ip] = New-Object System.Collections.Generic.List[object] }; $parPbx[$ip].Add(@{ Poste = $n; Mac = $v.Mac }) }
    }
    $trouves = 0; $echecs = New-Object System.Collections.Generic.List[string]; $i = 0
    foreach ($pbx in @($parPbx.Keys | Sort-Object)) {
        if ($prog.State.Cancelled) { break }
        $i++
        $prog.Label.Text = "IP des téléphones : PBX $pbx ($i/$($parPbx.Count))..."
        [System.Windows.Forms.Application]::DoEvents()
        $res = Get-IpTelephonesPbx $pbx $mdp
        if ($res.Code -eq -2) { return "`r`n`r`nIP des téléphones non lues : ssh.exe introuvable ($script:CmdInstallSsh)." }
        if ($res.Code -ne 0) {
            $raison = Get-MessageEchecSsh $res.Sortie
            $echecs.Add("${pbx} : $raison")
            if ($raison -eq 'Mot de passe incorrect') { $script:MdpPbx = $null; break }
            continue
        }
        foreach ($p in $parPbx[$pbx]) { if ($res.Ips.ContainsKey($p.Poste)) { $script:IpTel[$p.Mac] = $res.Ips[$p.Poste]; $trouves++ } else { $script:IpTel[$p.Mac] = 'Unknown' } }
    }
    Write-LogAction "IP téléphones" "$trouves IP lue(s), $($echecs.Count) PBX en échec"
    $txt = "`r`n`r`nIP des téléphones lues : $trouves."
    if ($echecs.Count) { $txt += "`r`nPBX en échec (anciennes IP conservées) :`r`n  " + (($echecs | Select-Object -First 10) -join "`r`n  ") }
    $txt
}

# Index MAC et n° de poste lus dans les .cfg des villes ; $Suivi retourne $true pour arrêter, Erreurs liste les lectures impossibles.
function Invoke-ScanIndex($racines, [scriptblock]$Suivi) {
    $nouveauMac = @{}; $nouveauPoste = @{}; $n = 0
    $erreurs = New-Object System.Collections.Generic.List[string]
    foreach ($root in $racines) {
        $mrcRoot = $root.Racine
        foreach ($f in (Get-ChildItem -Path $mrcRoot -Recurse -Depth 2 -File -Filter '*.cfg' -ErrorAction SilentlyContinue -ErrorVariable echecs)) {
            if ($f.BaseName -notmatch '^[0-9a-fA-F]{12}$') { continue }
            $mac = $f.BaseName.ToLowerInvariant()
            $etabDir = $f.Directory
            if ($etabDir.FullName.TrimEnd('\') -eq $mrcRoot.TrimEnd('\')) {
                $ville = $etabDir.Name; $etab = ''
            } elseif ($root.EstDirect -and $etabDir.Parent.FullName.TrimEnd('\') -eq $mrcRoot.TrimEnd('\')) {
                $ville = Split-Path -Leaf $mrcRoot; $etab = $etabDir.Name
            } elseif ($etabDir.Parent.FullName.TrimEnd('\') -eq $mrcRoot.TrimEnd('\')) {
                $ville = $etabDir.Name; $etab = ''
            } else {
                $ville = $etabDir.Parent.Name; $etab = $etabDir.Name
            }
            $nouveauMac[$mac] = [pscustomobject]@{ Ville = $ville; Etablissement = $etab }
            try {
                $txt = Read-Text $f.FullName
                $b = Detect-Brand $txt
                if ($b) {
                    $def = $script:Brands[$b]
                    if ($def.Folder) {
                        $m = [regex]::Match($txt, '(?:extensions|Polycom)/x(\d+)/')
                        $poste = if ($m.Success) { $m.Groups[1].Value } else { $null }
                        if (-not $poste) {
                            $web = Join-Path $f.DirectoryName "$($f.BaseName)-web.cfg"
                            if (Test-Path -LiteralPath $web) { $poste = "$(Get-Field (Read-Text $web) $def.UserGet $def.Style)" }
                        }
                    } else {
                        $poste = Get-Field $txt $def.UserGet $def.Style
                    }
                    if ($poste -and $poste -match '^\d+$') {
                        $nouveauPoste["$poste"] = [pscustomobject]@{ Mac = $mac; Ville = $ville; Etablissement = $etab }
                    }
                }
            } catch { $erreurs.Add("$($f.FullName) : $($_.Exception.Message)") }
            $n++
            if ($Suivi -and (& $Suivi $n $ville $etab)) { return @{ Mac = $nouveauMac; Poste = $nouveauPoste; Erreurs = $erreurs } }
        }
        foreach ($e in $echecs) { $erreurs.Add("$e") }
    }
    @{ Mac = $nouveauMac; Poste = $nouveauPoste; Erreurs = $erreurs }
}

# Charge l'index des postes ; erreur si le fichier existe mais ne donne rien.
function Read-IndexVerifie {
    $existait = (Test-Path -LiteralPath $script:PosteIndexFile) -and (Get-Item -LiteralPath $script:PosteIndexFile).Length -gt 200
    Load-PosteIndex
    if ($existait -and $script:MacIndex.Count -eq 0) { throw "Index existant illisible : $script:PosteIndexFile" }
    @{ Mac = $script:MacIndex; Poste = $script:PosteIndex }
}

$script:JoursBackupIndex = 30

# Copie l'index dans backup\Index avant son remplacement ; erreur si la copie échoue.
function Backup-Index {
    if (-not (Test-Path -LiteralPath $script:PosteIndexFile)) { return }
    try {
        $dossier = Join-Path $script:DataRoot 'backup\Index'
        [void](New-Item -ItemType Directory -Path $dossier -Force -ErrorAction Stop)
        Copy-Item -LiteralPath $script:PosteIndexFile -Destination (Join-Path $dossier "Poste_Index_$((Get-Date).ToString('yyyyMMdd-HHmmss')).json") -Force -ErrorAction Stop
    } catch { throw "Sauvegarde de l'index impossible : $($_.Exception.Message)" }
}

# Supprime les sauvegardes d'index trop vieilles, en gardant toujours la plus récente ; retourne le nombre supprimé.
function Clear-BackupIndex {
    $dossier = Join-Path $script:DataRoot 'backup\Index'
    if (-not (Test-Path -LiteralPath $dossier)) { return 0 }
    $limite = "Poste_Index_$((Get-Date).AddDays(-$script:JoursBackupIndex).ToString('yyyyMMdd-HHmmss')).json"
    $fichiers = @(Get-ChildItem -LiteralPath $dossier -File -ErrorAction Stop | Where-Object { $_.Name -match '^Poste_Index_\d{8}-\d{6}\.json$' } | Sort-Object Name -Descending)
    $vieux = @($fichiers | Select-Object -Skip 1 | Where-Object { [string]::CompareOrdinal($_.Name, $limite) -lt 0 })
    foreach ($f in $vieux) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop }
    $vieux.Count
}

# Reconstruit les index sans interface (sans lire les IP) ; erreur et fichiers inchangés si le résultat est douteux.
function Invoke-IndexAutomatique([bool]$forcer) {
    Load-VillesConfig
    if (-not $script:VillesConfig.Count) { throw "Aucune ville dans $script:VillesFile." }
    $absentes = @($script:VillesConfig | Where-Object { -not (Test-Path -LiteralPath $_) })
    if ($absentes.Count) { throw "Ville(s) inaccessible(s) : $($absentes -join ', ')" }
    $avant = Read-IndexVerifie
    $neuf = Invoke-ScanIndex @($script:VillesConfig | ForEach-Object { [pscustomobject]@{ Racine = $_; EstDirect = $true } })
    if ($neuf.Erreurs.Count) { throw "$($neuf.Erreurs.Count) lecture(s) impossible(s), dont : $($neuf.Erreurs[0])" }
    if (-not $neuf.Mac.Count) { throw "Aucun poste trouvé." }
    if (-not $forcer) {
        if ($neuf.Mac.Count -lt 0.8 * $avant.Mac.Count) { throw "Seulement $($neuf.Mac.Count) poste(s) contre $($avant.Mac.Count) avant (-Forcer pour accepter)." }
        $villes = @($neuf.Mac.Values | ForEach-Object { $_.Ville } | Sort-Object -Unique)
        $vides = @($avant.Mac.Values | ForEach-Object { $_.Ville } | Sort-Object -Unique | Where-Object { $villes -notcontains $_ })
        if ($vides.Count) { throw "Plus aucun poste pour : $($vides -join ', ') (-Forcer pour accepter)." }
    }
    $actuel = Read-IndexVerifie
    foreach ($genre in 'Mac', 'Poste') {
        $a = $avant[$genre]; $b = $actuel[$genre]
        foreach ($k in @(@($a.Keys) + @($b.Keys) | Sort-Object -Unique)) {
            if ((ConvertTo-Json $a[$k] -Compress) -ne (ConvertTo-Json $b[$k] -Compress)) {
                if ($b.ContainsKey($k)) { $neuf[$genre][$k] = $b[$k] } else { $neuf[$genre].Remove($k) }
            }
        }
    }
    $script:MacIndex = $neuf.Mac; $script:PosteIndex = $neuf.Poste
    $ips = $script:IpTel; $script:IpTel = @{}
    foreach ($m in $ips.Keys) { if ($script:MacIndex.ContainsKey($m)) { $script:IpTel[$m] = $ips[$m] } }
    Backup-Index
    $marque = if (Test-Path -LiteralPath $script:PosteIndexFile) { (Get-Item -LiteralPath $script:PosteIndexFile).LastWriteTimeUtc } else { [datetime]::MinValue }
    Save-PosteIndex
    if (-not (Test-Path -LiteralPath $script:PosteIndexFile) -or (Get-Item -LiteralPath $script:PosteIndexFile).LastWriteTimeUtc -eq $marque) { throw "Écriture impossible : $script:PosteIndexFile" }
    $bilan = "$($script:MacIndex.Count) poste(s), $($script:PosteIndex.Count) avec un n°"
    try { "$bilan, $(Clear-BackupIndex) ancienne(s) sauvegarde(s) supprimée(s)" } catch { "$bilan, nettoyage des sauvegardes impossible : $($_.Exception.Message)" }
}

function Build-Indexes {
    $r = Show-InputForm "Mot de passe root des PBX (vide = ne pas lire les IP des téléphones)" @(@{ Name = 'mdp'; Label = "Mot de passe :"; Value = ''; Secret = $true }) 380
    $mdp = if ($r) { "$($r.mdp)" } else { '' }
    if ($mdp) { $script:MdpPbx = $mdp; $script:MdpPbxHeure = Get-Date }
    $rapportIp = ''
    $prog = Show-CancelPopup "Reconstruction des index" "Démarrage du scan..." $script:HubForm
    $script:form.Cursor = 'WaitCursor'
    if ($script:statusLbl) { $script:statusLbl.Text = "Reconstruction de l'index des postes en cours..." }
    $annule = $false
    try {
        $racines = @(Get-VillesRootsActifs)
        $scan = Invoke-ScanIndex $racines {
            param($n, $ville, $etab)
            if ($n % 50 -eq 0) {
                $prog.Label.Text = "$n poste(s) trouvé(s)...`r`n$(Format-VilleEtab $ville $etab)"
                $null = Center-ProgressPopup $prog $script:HubForm
                [System.Windows.Forms.Application]::DoEvents()
            }
            $prog.State.Cancelled
        }
        $nouveauMac = $scan.Mac; $nouveauPoste = $scan.Poste
        $annule = $prog.State.Cancelled
        if ($annule) {
            Close-CancelPopup $prog
            if ($script:statusLbl) { $script:statusLbl.Text = "Reconstruction des index annulée -- fichiers existants inchangés." }
            return
        }
        $script:MacIndex = $nouveauMac
        $script:PosteIndex = $nouveauPoste
        $ancien = $script:IpTel; $script:IpTel = @{}
        foreach ($m in $ancien.Keys) { if ($nouveauMac.ContainsKey($m)) { $script:IpTel[$m] = $ancien[$m] } }
        if ($mdp) { $rapportIp = Update-IpTelephones $prog $mdp }
        $prog.Label.Text = "$($nouveauMac.Count) poste(s) trouvé(s) -- écriture des fichiers..."
        [System.Windows.Forms.Application]::DoEvents()
        Save-MacIndex
        Save-PosteIndex
        Update-QSearchAvailability
        if ($script:statusLbl) { $script:statusLbl.Text = "Index reconstruit : $($script:MacIndex.Count) poste(s), dont $($script:PosteIndex.Count) avec un n° de poste." }
        Write-LogAction "Reconstruire index" "$($script:MacIndex.Count) poste(s), $($script:PosteIndex.Count) avec un n°"
        Close-CancelPopup $prog
        Msg "$($script:MacIndex.Count) poste(s) indexé(s), dont $($script:PosteIndex.Count) avec un n° de poste.`r`nLes $($script:MacIndex.Count - $script:PosteIndex.Count) autres n'ont pas de n° reconnu dans leur fichier.$rapportIp" "Index des postes" 'Information'
    } catch {
        Close-CancelPopup $prog
        if ($script:statusLbl) { $script:statusLbl.Text = "Échec de la reconstruction des index." }
        Msg "Échec de la reconstruction des index :`r`n$_" "Index des postes" 'Error'
    } finally {
        $script:form.Cursor = 'Default'
    }
}

# Déplace les anciens .bak vers l'historique (date de création conservée) ; retourne le nombre déplacé.
function Move-BakVersHistorique {
    $prog = Show-CancelPopup "Anciens .bak" "Recherche des anciens .bak..." (Get-AppOwner)
    try { $trouves = @(Get-BakFichiers $prog) } finally { $annule = $prog.State.Cancelled; Close-CancelPopup $prog }
    if ($annule) { if ($script:statusLbl) { $script:statusLbl.Text = "Migration des .bak annulée -- rien déplacé." }; return 0 }
    if ($trouves.Count -eq 0) { Msg "Aucun ancien fichier .bak trouvé." "Anciens .bak"; return 0 }
    $octets = ($trouves | Measure-Object Length -Sum).Sum
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "$($trouves.Count) ancien(s) fichier(s) .bak ($([Math]::Round($octets / 1KB)) Ko) seront DÉPLACÉS dans l'historique, avec leur date de création.`r`n`r`nRien n'est supprimé : les versions plus vieilles que $(Get-HistoriqueJours) jours seront nettoyées ensuite par la purge normale (la plus récente de chaque fichier est toujours gardée).`r`n`r`nContinuer ?", "Anciens .bak", 'YesNo', 'Question')
    if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return 0 }
    $prog = Show-ProgressPopup "Anciens .bak" "Déplacement..." (Get-AppOwner)
    $ok = 0; $echecs = 0; $i = 0
    try {
        foreach ($f in $trouves) {
            if (($i % 5) -eq 0) { Set-ProgressPopupValue $prog $i $trouves.Count "Déplacement ($i / $($trouves.Count))`r`n$($f.Name)" }
            $i++
            try {
                $original = $f.FullName -replace '\.bak\d*$', ''
                $d = Get-HistoriqueDossier $original
                [void](New-Item -ItemType Directory -Path $d -Force)
                $date = $f.CreationTime
                do { $dest = Join-Path $d "$(Split-Path -Leaf $original).$($date.ToString('yyyyMMdd-HHmmss-fff'))"; $date = $date.AddMilliseconds(1) } while (Test-Path -LiteralPath $dest)
                Move-Item -LiteralPath $f.FullName -Destination $dest -ErrorAction Stop
                $ok++
            } catch { $echecs++ }
        }
    } finally { Close-ProgressPopup $prog }
    Write-LogAction "Migrer .bak" "$ok déplacé(s), $echecs échec(s)"
    if ($script:statusLbl) { $script:statusLbl.Text = "$ok ancien(s) .bak déplacé(s) dans l'historique." }
    Msg "$ok fichier(s) .bak déplacé(s) dans l'historique.$(if ($echecs) { "`r`n$echecs n'ont pas pu être déplacé(s) (fichier ouvert ou accès refusé)." })`r`n`r`nOuvre l'onglet Historique pour les voir et supprimer les périmés." "Anciens .bak"
    $ok
}

$script:HistoriqueRoot = Join-Path $script:DataRoot 'Historique'
$script:HistoriqueJours = 7
$script:HistoriqueConfigFile = Join-Path $script:ConfigDir 'Historique.json'

function Load-HistoriqueConfig {
    try {
        if (Test-Path -LiteralPath $script:HistoriqueConfigFile) {
            $n = [int](ConvertFrom-Json (Get-Content -LiteralPath $script:HistoriqueConfigFile -Raw -ErrorAction Stop)).Jours
            if ($n -ge 1 -and $n -le 365) { $script:HistoriqueJours = $n }
        } else { Save-HistoriqueConfig | Out-Null }
    } catch {}
}

function Save-HistoriqueConfig {
    try {
        [IO.File]::WriteAllText($script:HistoriqueConfigFile, (ConvertTo-Json ([ordered]@{ Jours = $script:HistoriqueJours })), [Text.UTF8Encoding]::new($false))
        return $true
    } catch { return $false }
}
function Get-HistoriqueJours { $script:HistoriqueJours }
$script:HistoriqueInfoCache = @{}
$script:HistoriqueNomRx = '^(?<base>.+)\.(?<d>\d{8}-\d{6})-\d{3}$'

# Dossier de l'historique d'un fichier : même arborescence que la ville (Historique\<ville>\...), sinon le chemin sans lecteur.
function Get-HistoriqueDossier([string]$chemin) {
    $dir = Split-Path -Parent ([IO.Path]::GetFullPath($chemin))
    foreach ($root in (Get-VillesRootsActifs)) {
        $r = $root.Racine.TrimEnd('\')
        if ($dir -ieq $r -or $dir.StartsWith("$r\", [StringComparison]::OrdinalIgnoreCase)) {
            return (Join-Path (Join-Path $script:HistoriqueRoot (Split-Path -Leaf $r)) $dir.Substring($r.Length).TrimStart('\')).TrimEnd('\')
        }
    }
    (Join-Path $script:HistoriqueRoot (($dir -replace '^\\\\', 'UNC\') -replace ':', '')).TrimEnd('\')
}

# Copie le fichier dans l'historique avec l'horodatage dans le nom (appelé avant chaque écrasement).
function Save-Historique([string]$chemin) {
    if (-not (Test-Path -LiteralPath $chemin)) { return }
    try {
        $d = Get-HistoriqueDossier $chemin
        [void](New-Item -ItemType Directory -Path $d -Force)
        $nom = "$(Split-Path -Leaf $chemin).$((Get-Date).ToString('yyyyMMdd-HHmmss-fff'))"
        Copy-Item -LiteralPath $chemin -Destination (Join-Path $d $nom) -Force
    } catch { Write-Log "Historique : échec de la sauvegarde de $chemin : $_" }
}

function Get-HistoriqueVersions([string]$chemin) {
    $d = Get-HistoriqueDossier $chemin
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    $base = Split-Path -Leaf $chemin
    @(foreach ($f in (Get-ChildItem -LiteralPath $d -File)) {
            if ($f.Name -match $script:HistoriqueNomRx -and $Matches['base'] -ieq $base) {
                [pscustomobject]@{ Date = [datetime]::ParseExact($Matches['d'], 'yyyyMMdd-HHmmss', $null); Taille = $f.Length; Chemin = $f.FullName }
            }
        }) | Sort-Object Date -Descending
}

# Supprime les versions de plus de $script:HistoriqueJours jours, en gardant toujours la plus récente de chaque fichier.
function Clear-Historique {
    if (-not (Test-Path -LiteralPath $script:HistoriqueRoot)) { return }
    try {
        $limite = (Get-Date).AddDays(-$script:HistoriqueJours)
        $supprimes = 0
        foreach ($dossier in @(Get-Item -LiteralPath $script:HistoriqueRoot) + @(Get-ChildItem -LiteralPath $script:HistoriqueRoot -Directory -Recurse)) {
            $versions = foreach ($f in (Get-ChildItem -LiteralPath $dossier.FullName -File)) {
                if ($f.Name -match $script:HistoriqueNomRx) { [pscustomobject]@{ Fichier = $f; Base = $Matches['base']; Date = [datetime]::ParseExact($Matches['d'], 'yyyyMMdd-HHmmss', $null) } }
            }
            foreach ($g in ($versions | Group-Object Base)) {
                foreach ($v in @($g.Group | Sort-Object Date -Descending | Select-Object -Skip 1)) {
                    if ($v.Date -lt $limite) { Remove-Item -LiteralPath $v.Fichier.FullName -Force; $supprimes++ }
                }
            }
        }
        if ($supprimes) { Write-Log "Historique : $supprimes ancienne(s) version(s) supprimée(s) (> $script:HistoriqueJours jours)" }
    } catch { Write-Log "Historique : échec du nettoyage : $_" }
}

# Fenêtre de consultation et de restauration des versions ; retourne les fichiers restaurés.
function Show-HistoriqueDialog([string]$titre, [string[]]$fichiers) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $titre; $f.StartPosition = 'CenterParent'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $false
    $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.ClientSize = New-Object System.Drawing.Size(780, 470); $f.BackColor = $P.FormBg
    $cb = New-Object System.Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.Left = 12; $cb.Top = 12; $cb.Width = 756
    $cb.BackColor = $P.Input; $cb.ForeColor = $P.Text
    foreach ($x in $fichiers) { [void]$cb.Items.Add($x) }
    $lb = New-Object System.Windows.Forms.ListBox; $lb.Left = 12; $lb.Top = 46; $lb.Width = 260; $lb.Height = 372; $lb.BackColor = $P.Grid; $lb.ForeColor = $P.Text; $lb.BorderStyle = 'FixedSingle'
    $tb = New-Object System.Windows.Forms.TextBox; $tb.Left = 282; $tb.Top = 46; $tb.Width = 486; $tb.Height = 372; $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = 'Both'; $tb.WordWrap = $false
    $tb.Font = New-Object System.Drawing.Font("Consolas", 9); $tb.BackColor = $P.Grid; $tb.ForeColor = $P.Text; $tb.BorderStyle = 'FixedSingle'
    $lblInfo = New-Object System.Windows.Forms.Label; $lblInfo.Left = 12; $lblInfo.Top = 430; $lblInfo.Width = 440; $lblInfo.Height = 32; $lblInfo.ForeColor = $P.Muted
    $btnRest = New-Object System.Windows.Forms.Button; $btnRest.Text = "↩ Restaurer cette version"; $btnRest.Left = 462; $btnRest.Top = 428; $btnRest.Width = 210; $btnRest.Height = 32; $btnRest.Enabled = $false
    $btnFermer = New-Object System.Windows.Forms.Button; $btnFermer.Text = "Fermer"; $btnFermer.Left = 680; $btnFermer.Top = 428; $btnFermer.Width = 88; $btnFermer.Height = 32; $btnFermer.DialogResult = 'Cancel'
    foreach ($b in @($btnRest, $btnFermer)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }
    $f.Controls.AddRange(@($cb, $lb, $tb, $lblInfo, $btnRest, $btnFermer)); $f.CancelButton = $btnFermer
    $etat = [pscustomobject]@{ Versions = @(); Restaures = New-Object System.Collections.Generic.List[string] }
    $charger = {
        $etat.Versions = @(Get-HistoriqueVersions ([string]$cb.SelectedItem))
        $lb.Items.Clear(); $tb.Clear(); $btnRest.Enabled = $false
        foreach ($v in $etat.Versions) { [void]$lb.Items.Add("$($v.Date.ToString('yyyy-MM-dd HH:mm:ss'))    $([Math]::Max(1, [Math]::Round($v.Taille / 1KB))) Ko") }
        $lblInfo.Text = if ($etat.Versions.Count) { "$($etat.Versions.Count) version(s) -- gardées $(Get-HistoriqueJours) jours, la plus récente toujours conservée." } else { "Aucune version sauvegardée pour ce fichier." }
        if ($lb.Items.Count) { $lb.SelectedIndex = 0 }
    }.GetNewClosure()
    $cb.Add_SelectedIndexChanged($charger)
    $lb.Add_SelectedIndexChanged({
            $i = $lb.SelectedIndex
            $btnRest.Enabled = ($i -ge 0)
            if ($i -lt 0) { return }
            try { $tb.Text = (Read-Text $etat.Versions[$i].Chemin) -replace "(?<!\r)\n", "`r`n" } catch { $tb.Text = "Lecture impossible : $($_.Exception.Message)" }
        }.GetNewClosure())
    $btnRest.Add_Click({
            $i = $lb.SelectedIndex
            if ($i -lt 0) { return }
            $v = $etat.Versions[$i]; $chemin = [string]$cb.SelectedItem; $date = $v.Date.ToString('yyyy-MM-dd HH:mm:ss')
            $rep = [CenteredMessageBox]::Show($f, "Restaurer la version du $date ?`r`n`r`nLa version actuelle sera d'abord sauvegardée dans l'historique.", "Restaurer", 'YesNo', 'Question')
            if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            try {
                Save-Historique $chemin
                Copy-Item -LiteralPath $v.Chemin -Destination $chemin -Force -ErrorAction Stop
                $etat.Restaures.Add($chemin)
                Write-LogAction "Restaurer historique" "$chemin <- version du $date"
                & $charger
                $lblInfo.Text = "Restauré : version du $date. La version précédente est dans la liste."
            } catch { [CenteredMessageBox]::Show($f, "Échec de la restauration :`r`n$($_.Exception.Message)", "Restaurer", 'OK', 'Error') | Out-Null }
        }.GetNewClosure())
    if ($cb.Items.Count) { $cb.SelectedIndex = 0 }
    [void]$f.ShowDialog((Get-AppOwner))
    @($etat.Restaures | Select-Object -Unique)
}

function Set-HistoriqueJours {
    $r = Show-InputForm "Durée de l'historique" @(@{ Name = 'jours'; Label = "Garder (jours) :"; Value = [string]$script:HistoriqueJours }) 360
    if (-not $r) { return }
    $n = 0
    if (-not [int]::TryParse("$($r.jours)", [ref]$n) -or $n -lt 1 -or $n -gt 365) { Msg "Entre un nombre de jours entre 1 et 365." "Durée de l'historique" 'Warning'; return }
    if ($n -eq $script:HistoriqueJours) { return }
    $ancien = $script:HistoriqueJours
    $script:HistoriqueJours = $n
    if (-not (Save-HistoriqueConfig)) { $script:HistoriqueJours = $ancien; Msg "Impossible d'écrire $script:HistoriqueConfigFile (dossier config partagé en lecture seule ?). La durée n'a pas changé." "Durée de l'historique" 'Warning'; return }
    Clear-Historique
    if ($script:statusLbl) { $script:statusLbl.Text = "Historique conservé $n jour(s) (la version la plus récente de chaque fichier est toujours gardée)." }
}

# Ouvre un fichier restauré dans son onglet : Raccourci pour un .xml, sinon le poste correspondant dans Postes.
function Open-FichierRestaure([string]$chemin) {
    $nom = [IO.Path]::GetFileName($chemin)
    if ($nom -match '\.xml$') {
        if (-not (Confirm-EnregistrerAvant "ouvrir le fichier restauré" -Rac)) { return }
        $script:tabs.SelectedTab = $script:pageRac
        Open-RacFichier $chemin
        return
    }
    if ($nom -notmatch '^([0-9a-fA-F]{12})') { return }
    $mac = $Matches[1]
    $dossier = if ($chemin -match '^(.+?)\\(?:extensions|Polycom)\\x\d+\\[^\\]+$') { $Matches[1] } else { Split-Path -Parent $chemin }
    $ve = Get-VilleEtabFromPath $dossier
    Goto-PosteDepuisIndex $ve.Ville $ve.Etablissement $mac
}

function Invoke-HistoriquePoste {
    $p = $script:curPoste
    if (-not $p) { Msg "Charge d'abord un poste (onglet Postes)." "Historique" 'Warning'; return }
    if (-not (Confirm-EnregistrerAvant "ouvrir l'historique" -Poste)) { return }
    $fichiers = @($p.Master, $p.FieldFile | Where-Object { $_ } | Select-Object -Unique)
    $restaures = Show-HistoriqueDialog "Historique du poste $($p.Mac)" $fichiers
    if ($restaures) { Open-FichierRestaure $restaures[0] }
}

function Invoke-HistoriqueRac {
    if (-not (Confirm-EnregistrerAvant "ouvrir l'historique" -Rac)) { return }
    $fichier = $script:RacFichier
    if (-not $fichier) {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Fichier dont on veut l'historique"; $dlg.Filter = "XML File (*.xml)|*.xml|Tous les fichiers (*.*)|*.*"
        if ($script:RacLastDir -and (Test-Path $script:RacLastDir)) { $dlg.InitialDirectory = $script:RacLastDir }
        if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $fichier = $dlg.FileName
    }
    $restaures = Show-HistoriqueDialog "Historique -- $([IO.Path]::GetFileName($fichier))" @($fichier)
    if ($restaures) { Open-FichierRestaure $restaures[0] }
}

function C([int]$r, [int]$g, [int]$b) { [System.Drawing.Color]::FromArgb($r, $g, $b) }
$script:ThemePref = 'Light'
$script:RememberOpenDir = $true
$script:Light = @{ FormBg = (C 238 241 245); HeaderBg = (C 248 249 251); HeaderBorder = (C 203 213 225); ToolbarBg = (C 238 241 245); ToolbarBorder = (C 203 213 225); StatusBg = (C 238 241 245); Text = (C 31 41 55); Muted = (C 100 116 139); StatusText = (C 100 116 139); Input = (C 251 252 253); Grid = (C 249 250 252); Button = (C 251 252 253); Border = (C 203 213 225); Hover = (C 232 241 250); ButtonBorder = (C 174 184 198); Pressed = (C 207 224 242); Warn = (C 176 108 0); Accent = (C 10 77 140) }
$script:Dark = @{ FormBg = (C 32 32 32); HeaderBg = (C 32 32 32); HeaderBorder = (C 58 58 58); ToolbarBg = (C 38 38 38); ToolbarBorder = (C 58 58 58); StatusBg = (C 24 24 24); Text = (C 232 232 232); Muted = (C 154 154 154); StatusText = (C 170 170 170); Input = (C 42 42 42); Grid = (C 30 30 30); Button = (C 51 51 51); Border = (C 74 74 74); Hover = (C 62 62 62); ButtonBorder = (C 115 115 115); Pressed = (C 42 42 42); Warn = (C 232 176 80); Accent = (C 96 165 250) }

function Test-SystemDark { try { (Get-ItemPropertyValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' -ErrorAction Stop) -eq 0 } catch { $false } }

function Get-EffDark { switch ($script:ThemePref) { 'Dark' { $true } 'Light' { $false } default { Test-SystemDark } } }

function Get-ThemeButtonText { $l = switch ($script:ThemePref) { 'Light' { 'Clair' } 'Dark' { 'Sombre' } default { 'Système' } }; "🎨 Thème : $l" }

function Update-ThemeMenuChecks { if ($script:miAuto) { $script:miAuto.Checked = ($script:ThemePref -eq 'Auto'); $script:miLight.Checked = ($script:ThemePref -eq 'Light'); $script:miDark.Checked = ($script:ThemePref -eq 'Dark') } }

$script:BoutonsArrondis = New-Object System.Collections.Generic.HashSet[object]

function Paint-BoutonArrondi($b, $e) {
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $fond = if ($b.Parent) { $b.Parent.BackColor } else { [System.Drawing.SystemColors]::Control }
    $g.Clear($fond)
    $dessus = $b.Enabled -and $b.ClientRectangle.Contains($b.PointToClient([System.Windows.Forms.Cursor]::Position))
    $enfonce = $dessus -and (([System.Windows.Forms.Control]::MouseButtons -band [System.Windows.Forms.MouseButtons]::Left) -ne 0)
    $remplissage = if ($enfonce) { $b.FlatAppearance.MouseDownBackColor } elseif ($dessus) { $b.FlatAppearance.MouseOverBackColor } else { $b.BackColor }
    if ($remplissage.IsEmpty) { $remplissage = $b.BackColor }
    $d = 10
    $x = 0.5; $y = 0.5; $w = $b.Width - 1.5; $h = $b.Height - 1.5
    $chemin = New-Object System.Drawing.Drawing2D.GraphicsPath
    $chemin.AddArc($x, $y, $d, $d, 180, 90); $chemin.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $chemin.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $chemin.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $chemin.CloseFigure()
    $pinceau = New-Object System.Drawing.SolidBrush($remplissage)
    $stylo = New-Object System.Drawing.Pen($b.FlatAppearance.BorderColor)
    $g.FillPath($pinceau, $chemin); $g.DrawPath($stylo, $chemin)
    $couleur = if ($b.Enabled) { $b.ForeColor } else { [System.Drawing.Color]::FromArgb(138, 147, 160) }
    $flags = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::SingleLine -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
    [System.Windows.Forms.TextRenderer]::DrawText($g, $b.Text, $b.Font, $b.ClientRectangle, $couleur, $flags)
    $pinceau.Dispose(); $stylo.Dispose(); $chemin.Dispose()
}

function Set-BoutonArrondi($b) {
    if (-not ($b -is [System.Windows.Forms.Button]) -or -not $script:BoutonsArrondis.Add($b)) { return }
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Add_Paint({ param($s, $e) Paint-BoutonArrondi $s $e })
    foreach ($ev in 'MouseEnter', 'MouseLeave', 'MouseDown', 'MouseUp') { $b."Add_$ev"({ param($s, $e) $s.Invalidate() }) }
}

function Theme-Recurse($ctrl, $P) {
    foreach ($c in $ctrl.Controls) {
        if ($c -is [System.Windows.Forms.TextBox]) { $c.BackColor = $P.Input; $c.ForeColor = $P.Text; $c.BorderStyle = 'FixedSingle' }
        elseif ($c -is [System.Windows.Forms.ComboBox]) {
        }
        elseif ($c -is [System.Windows.Forms.Button]) { $c.FlatStyle = 'Flat'; $c.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $c; $c.FlatAppearance.MouseOverBackColor = $P.Hover; $c.FlatAppearance.MouseDownBackColor = $P.Pressed; $c.BackColor = $P.Button; $c.ForeColor = $P.Text }
        elseif ($c -is [System.Windows.Forms.ListView]) { $c.BackColor = $P.Grid; $c.ForeColor = $P.Text }
        elseif ($c -is [System.Windows.Forms.GroupBox]) { $c.ForeColor = $P.Text }
        elseif ($c -is [System.Windows.Forms.Label]) { $c.ForeColor = $P.Text }
        if ($c.Controls.Count -gt 0) { Theme-Recurse $c $P }
    }
}

function Apply-Theme {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $script:form.BackColor = $P.FormBg
    Theme-Recurse $script:form $P
    if ($script:hdr) { $script:hdr.BackColor = $P.HeaderBg }
    if ($script:hdrBorder) { $script:hdrBorder.BackColor = $P.HeaderBorder }
    if ($script:toolbar) { $script:toolbar.BackColor = $P.ToolbarBg }
    if ($script:tbBorder) { $script:tbBorder.BackColor = $P.ToolbarBorder }
    if ($script:content) { $script:content.BackColor = $P.FormBg }
    if ($script:menu) { $script:menu.BackColor = $P.ToolbarBg; $script:menu.ForeColor = $P.Text }
    if ($script:status) { $script:status.BackColor = $P.StatusBg; $script:statusLbl.ForeColor = $P.StatusText; $script:statusInfoLbl.ForeColor = $P.Muted }
    if ($script:btnTheme) { $script:btnTheme.Text = Get-ThemeButtonText }
    Update-ThemeMenuChecks
    if ($script:fMac) { Validate-MacField; Validate-UserField; Validate-IpField }
}

function Set-ThemePref($pref) { $script:ThemePref = $pref; Save-Prefs; Apply-Theme }

function Toggle-RememberOpenDir { $script:RememberOpenDir = -not $script:RememberOpenDir; Save-Prefs; if ($script:miRememberDir) { $script:miRememberDir.Checked = $script:RememberOpenDir } }

function Invoke-CycleTheme { $script:ThemePref = switch ($script:ThemePref) { 'Auto' { 'Light' } 'Light' { 'Dark' } default { 'Auto' } }; Save-Prefs; Apply-Theme }

function Get-AppOwner {
    if ($script:HubForm) { return $script:HubForm }
    if ($script:RacForm) { return $script:RacForm }
    if ($script:form) { return $script:form }
    return $null
}

$script:UpdateDir = '\\10.220.32.4\tftp\TelConfigManager'
$script:UpdateUrl = 'https://github.com/simon-roy27/SQBSL/releases/download/TCM/'
$script:UpdateZip = 'TCM.zip'
$script:UpdateVersionFile = 'TCM.ps1.version'
$script:UpdateFiles = @('TCM.ps1', 'TCM.pyw', 'TCM_mobile.ps1', 'TCM_mobile.pyw', 'TCM_Index.ps1', 'TCM_Index.pyw', 'TelConfigManager.cmd', 'README-TCM.txt', $script:UpdateVersionFile)
$script:UpdateFound = $null
$script:UpdateSource = $null
$script:UpdateShareNote = $null
$script:UpdateOffered = $null
$script:UpdateJob = $null
$script:UpdateTick = 0
$script:UpdateManual = $false
$script:UpdateLabels = New-Object System.Collections.ArrayList

function Test-DepuisPartage { [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\') -eq $script:UpdateDir.TrimEnd('\') }

function New-UpdateWebClient {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object System.Net.WebClient
    $wc.Proxy = [System.Net.WebRequest]::GetSystemWebProxy()
    $wc.Proxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
    return $wc
}

function Get-DirVersion([string]$dir) {
    $f = Join-Path $dir $script:UpdateVersionFile
    if (Test-Path -LiteralPath $f) { return (Get-Content -LiteralPath $f -Raw -Encoding UTF8).Trim() }
    return ''
}

function Set-UpdateLabelLook($lbl) {
    if (-not $script:UpdateFound) { return }
    $lbl.Text = "$($lbl.Tag) — mise à jour $($script:UpdateFound) disponible (cliquer)"
    $lbl.ForeColor = [System.Drawing.Color]::FromArgb(196, 43, 43)
    $lbl.Font = New-Object System.Drawing.Font($lbl.Font, [System.Drawing.FontStyle]::Bold)
}

function Register-UpdateLabel($lbl) {
    $lbl.Tag = $lbl.Text
    [void]$script:UpdateLabels.Add($lbl)
    $lbl.Add_Click({ Invoke-UpdateOffer })
    Set-UpdateLabelLook $lbl
}

function Get-UpdateSourceDir {
    if ($script:UpdateSource -ne 'github') { return $script:UpdateDir }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("tcm_update_" + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $tmp)
    $zip = Join-Path $tmp $script:UpdateZip
    (New-UpdateWebClient).DownloadFile($script:UpdateUrl + $script:UpdateZip, $zip)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $tmp 'x'))
    return (Join-Path $tmp 'x')
}

function Copy-UpdateFiles([string]$src, [string]$dest, [string]$ancienne, [string[]]$noms = $script:UpdateFiles) {
    $arch = Join-Path $dest 'Archives'
    foreach ($ext in '.ps1', '.pyw') {
        $a = Join-Path $dest "TCM$ext"; $dst = Join-Path $arch "TCM_$ancienne$ext"
        if ($ancienne -and (Test-Path -LiteralPath $a) -and -not (Test-Path -LiteralPath $dst)) {
            [void](New-Item -ItemType Directory -Force -Path $arch)
            Copy-Item -LiteralPath $a -Destination $dst
        }
    }
    $prep = @()
    try {
        foreach ($n in $noms) {
            $tmp = Join-Path $dest "$n.new"
            Copy-Item -LiteralPath (Join-Path $src $n) -Destination $tmp -Force
            $prep += , @($tmp, (Join-Path $dest $n))
        }
        foreach ($p in $prep) { Move-Item -LiteralPath $p[0] -Destination $p[1] -Force }
    } finally {
        foreach ($p in $prep) { Remove-Item -LiteralPath $p[0] -ErrorAction SilentlyContinue }
    }
}

function Install-Update {
    $src = Get-UpdateSourceDir
    $script:UpdateShareNote = $null
    try {
        $manque = @($script:UpdateFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $src $_)) })
        if ($manque.Count) { throw "fichiers introuvables sur la source : $($manque -join ', ')" }
        if ((Get-DirVersion $src) -ne $script:UpdateFound) { throw "la source ne contient plus la version $($script:UpdateFound) (publication en cours ?)" }
        if (Test-DepuisPartage) { Copy-UpdateFiles $src $PSScriptRoot $script:VERSION }
        elseif ($script:UpdateFiles -contains $script:ScriptFileName) { Copy-UpdateFiles $src $PSScriptRoot '' @($script:ScriptFileName) }
        else { throw "$($script:ScriptFileName) n'existe pas dans la mise à jour" }
        if ($script:UpdateSource -eq 'github' -and -not (Test-DepuisPartage)) {
            try {
                $ancienne = Get-DirVersion $script:UpdateDir
                if ($ancienne -ne $script:UpdateFound) { Copy-UpdateFiles $src $script:UpdateDir $ancienne }
            } catch { $script:UpdateShareNote = "Cette copie est à jour, mais le partage n'a pas pu l'être :`r`n$($_.Exception.Message)" }
        }
    } finally {
        if ($script:UpdateSource -eq 'github') { Remove-Item -LiteralPath (Split-Path $src -Parent) -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Restart-Tcm {
    $args2 = @([Environment]::GetCommandLineArgs() | Select-Object -Skip 1 | ForEach-Object { $v = "$_"; if ($v.EndsWith('\')) { $v += '\' }; "`"$v`"" })
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $args2 -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
}

function Invoke-UpdateOffer {
    if (-not $script:UpdateFound) { return }
    $partage = if (Test-DepuisPartage) { "`r`n`r`nLe partage sera mis à jour pour tous les postes." } elseif ($script:UpdateSource -eq 'github') { "`r`n`r`nLe partage sera aussi mis à jour pour les autres postes." } else { "" }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "La version $($script:UpdateFound) est disponible (actuelle : $($script:VERSION)).$partage`r`n`r`nL'installer maintenant ? TCM va redémarrer ; pense à enregistrer ton travail avant.", "Mise à jour", 'YesNo', 'Question')
    if ($rep -ne 'Yes') { return }
    if (-not (Confirm-EnregistrerAvant "installer la mise à jour" -Poste -Rac)) { return }
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
    try { Install-Update } catch { Msg "La mise à jour n'a pas été faite :`r`n$($_.Exception.Message)" "Mise à jour" 'Error'; return } finally { [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default }
    Write-LogAction "Mise à jour" "$($script:VERSION) -> $($script:UpdateFound)"
    if ($script:UpdateShareNote) { Msg $script:UpdateShareNote "Mise à jour" 'Warning' }
    Restart-Tcm
    $script:MainForm.Close()
}

function Start-UpdateCheck {
    if ($script:UpdateJob) { return }
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($url, $fichierPartage, $depuisPartage)
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $wc = New-Object System.Net.WebClient
            $wc.Proxy = [System.Net.WebRequest]::GetSystemWebProxy()
            $wc.Proxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
            return 'github|' + $wc.DownloadString($url).TrimStart([char]0xFEFF).Trim()
        } catch {}
        if (-not $depuisPartage) {
            try { return 'share|' + (Get-Content -LiteralPath $fichierPartage -Raw -Encoding UTF8).Trim() } catch {}
        }
        return ''
    }).AddArgument($script:UpdateUrl + $script:UpdateVersionFile).AddArgument((Join-Path $script:UpdateDir $script:UpdateVersionFile)).AddArgument([bool](Test-DepuisPartage))
    $script:UpdateJob = @{ Ps = $ps; Async = $ps.BeginInvoke() }
}

function Receive-UpdateCheck {
    $j = $script:UpdateJob
    if (-not $j -or -not $j.Async.IsCompleted) { return }
    $script:UpdateJob = $null
    $manuel = $script:UpdateManual; $script:UpdateManual = $false
    $res = ''
    try { $res = "$($j.Ps.EndInvoke($j.Async)[0])".Trim() } catch {} finally { $j.Ps.Dispose() }
    $source, $v = if ($res -match '^(github|share)\|(.*)$') { $Matches[1], $Matches[2].Trim() } else { '', '' }
    if ($v -match '^\d+\.\d+\.\d+$' -and [version]$v -gt [version]$script:VERSION) {
        $script:UpdateFound = $v; $script:UpdateSource = $source
        foreach ($l in $script:UpdateLabels) { Set-UpdateLabelLook $l }
        if ($manuel -or $script:UpdateOffered -ne $v) { $script:UpdateOffered = $v; Invoke-UpdateOffer }
    } elseif ($manuel -and $v) {
        Msg "Tu as déjà la dernière version ($($script:VERSION))." "Mise à jour"
    } elseif ($manuel) {
        $ailleurs = if (Test-DepuisPartage) { '' } else { "`r`nni sur $($script:UpdateDir)" }
        Msg "Impossible de lire la version sur GitHub (release TCM)$ailleurs." "Mise à jour" 'Warning'
    }
}

function Invoke-UpdateManuel {
    $script:UpdateManual = $true
    Start-UpdateCheck
}

function Start-UpdateTimer {
    $script:UpdateTimer = New-Object System.Windows.Forms.Timer
    $script:UpdateTimer.Interval = 1000
    $script:UpdateTimer.Add_Tick({
        $script:UpdateTick++
        if ($script:UpdateTick -eq 3 -or $script:UpdateTick % 21600 -eq 0) { Start-UpdateCheck }
        Receive-UpdateCheck
    })
    $script:UpdateTimer.Start()
}

function Msg([string]$t, [string]$titre = "", $icon = 'Information') { if (-not $titre) { $titre = $script:APPNAME }; [CenteredMessageBox]::Show((Get-AppOwner), $t, $titre, 'OK', $icon) | Out-Null }

function New-MenuItem([string]$text, [scriptblock]$action) { $mi = New-Object System.Windows.Forms.ToolStripMenuItem($text); if ($action) { $mi.Add_Click($action) }; return $mi }

function New-Sep { New-Object System.Windows.Forms.ToolStripSeparator }

function New-Border { $b = New-Object System.Windows.Forms.Panel; $b.Height = 1; $b.Dock = 'Bottom'; return $b }

function Show-About {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "À propos"; $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false; $dlg.StartPosition = 'CenterParent'; $dlg.BackColor = $P.FormBg
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $dlg.Width = 420
    $lines = @( @{ t = "Téléphone Configuration Manager  CISSSBSL / DRI"; b = $true; s = 14 }, @{ t = "Gestion des postes + Raccourci - Powershell"; b = $false; s = 9 }, @{ t = ""; b = $false; s = 4 }, @{ t = "Version : $($script:VERSION)"; b = $false; s = 9 }, @{ t = "Créé par : $($script:AUTHOR)"; b = $false; s = 9 }, @{ t = "Organisation : $($script:ORG)"; b = $false; s = 9 }, @{ t = "Contact : simon.roy6@sante.quebec"; b = $false; s = 9; link = $true } )
    $y = 18
    foreach ($ln in $lines) {
        $h = [int]$ln.s + 12
        if ($ln.t -ne "") {
            $st = if ($ln.b) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
            if ($ln.link) {
                $l = New-Object System.Windows.Forms.LinkLabel; $l.Text = $ln.t; $l.AutoSize = $false; $l.Left = 20; $l.Top = $y; $l.Width = 370; $l.Height = $h
                $l.LinkColor = $P.Accent; $l.LinkBehavior = 'HoverUnderline'; $l.LinkArea = New-Object System.Windows.Forms.LinkArea(10, 26)
                $l.Add_LinkClicked({ try { Start-Process "mailto:simon.roy6@sante.quebec?subject=Opinions%20sur%20TelConfigManager" } catch {} })
            } else {
                $l = New-Object System.Windows.Forms.Label; $l.Text = $ln.t; $l.AutoSize = $false; $l.Left = 20; $l.Top = $y; $l.Width = 370; $l.Height = $h; $l.ForeColor = $P.Text
            }
            $l.Font = New-Object System.Drawing.Font("Segoe UI", $ln.s, $st); [void]$dlg.Controls.Add($l)
        }
        $y += $h
    }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "✔ OK"; $ok.DialogResult = 'OK'; $ok.Width = 90; $ok.Height = 28; $ok.Top = $y + 12; $ok.Left = 420 - 90 - 40
    $ok.FlatStyle = 'Flat'; $ok.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $ok; $ok.BackColor = $P.Button; $ok.ForeColor = $P.Text
    [void]$dlg.Controls.Add($ok); $dlg.AcceptButton = $ok
    $dlg.ClientSize = New-Object System.Drawing.Size(404, ($y + 54))
    [void]$dlg.ShowDialog((Get-AppOwner))
}

function Show-Help {
    param([switch]$NoShow)
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Mode d'emploi"; $dlg.StartPosition = 'CenterParent'; $dlg.ShowInTaskbar = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $P.FormBg; $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $dlg.ClientSize = New-Object System.Drawing.Size(700, 600); $dlg.MinimumSize = New-Object System.Drawing.Size(520, 440)
    $fTitle = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
    $fSub = New-Object System.Drawing.Font("Segoe UI", 10)
    $fHead = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $fBody = New-Object System.Drawing.Font("Segoe UI", 10.5)
    $fTip = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $tk = @()
    $tk += @{ t = "Gestion des postes`n"; f = $fTitle; c = $P.Text }
    $tk += @{ t = "Mode d'emploi rapide`n`n`n"; f = $fSub; c = $P.Muted }
    $tk += @{ t = "Ce logiciel gère les fichiers de configuration des téléphones IP`n(Polycom, Yealink, FlyingVoice) sur le partage réseau des postes.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "1.  Trouver un poste  (3 façons)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "Façon A - par la liste`n"; f = $fTip; c = $P.Text }
    $tk += @{ t = "     1.  Choisis la VILLE (1er menu déroulant). La liste vient de Villes.json`n          (menu Fichier -> Villes... pour ajouter / retirer une ville).`n     2.  Choisis l'ÉTABLISSEMENT (2e menu déroulant).`n     3.  Tape le NUMÉRO DE POSTE ou la MAC, puis appuie sur Entrée`n          (ou clique « Rechercher »).`n`n     Le poste s'affiche et les cases se remplissent toutes seules.`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "Façon B - par le fichier`n"; f = $fTip; c = $P.Text }
    $tk += @{ t = "     1.  Barre d'outils  ->  « Ouvrir... ».`n     2.  Choisis le fichier du poste dans le bon dossier :`n              -  le fichier de la MAC   (ex. 0004f2aabbcc.cfg)`n              -  ou le fichier ...-basic.cfg`n`n     Le logiciel retrouve le poste et remplit les cases tout seul.`n`n     Par défaut, « Ouvrir... » repart du dernier dossier ouvert (mémorisé`n     d'un lancement à l'autre) — désactivable dans le menu Fichier`n     (« Se souvenir du dernier dossier », s'applique aussi à l'onglet`n     Raccourci).`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "Façon C - recherche rapide (loupe)`n"; f = $fTip; c = $P.Text }
    $tk += @{ t = "     1.  Clique la loupe 🔍 en haut à droite.`n     2.  Tape un NUMÉRO DE POSTE ou une MAC (2 caractères minimum, début ou milieu du numéro)`n          — une liste live apparaît en dessous, à chaque caractère`n          tapé. Si les deux matchent, les résultats sont affichés en`n          2 groupes séparés (« — Postes — » / « — MAC — »).`n     3.  Clique un résultat (ou Entrée) pour y aller directement.`n`n     N° de poste : tous les brands SI Poste_Index.json est à jour`n     (menu Édition > Reconstruire les index) ; sinon Polycom seulement`n     (leur n° est dans le nom du dossier, donc instantané même sans`n     index) -- pour Yealink/FlyingVoice sans index à jour, utilise la`n     Façon A à la place. MAC : tous les brands (index dédié).`n`n     Grisée si Plan_numerotation.json ET`n     Poste_Index.json sont tous absents/invalides — voir sections 9`n     et 10 ci-dessous.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "2.  Modifier un poste`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Trouve le poste (une des 3 façons ci-dessus).`n     2.  Change ce que tu veux dans les cases :`n              -  MAC Address      (l'adresse du téléphone)`n              -  Numéro de poste`n              -  SIP Secret       (le mot de passe)`n              -  IP serveur PBX   (toujours 10.x.x.x)`n     3.  Clique « Enregistrer ».`n          (l'ancienne version est gardée dans l'historique -- voir la section 11)`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Téléphone remplacé (brisé) ?`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     Mets simplement la NOUVELLE MAC dans la case MAC Address et`n     Enregistre. Le logiciel renomme tout seul tous les fichiers du`n     poste (.cfg, -basic, -web, -phone).`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Changements non enregistrés ?`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     Si tu quittes le logiciel, charges / ouvres / crées un autre`n     poste ou changes de ville / établissement sans avoir enregistré,`n     une question te le rappelle :`n          -  Oui      ->  enregistre, puis continue (si l'enregistrement`n                         échoue, rien ne se passe et tu ne perds rien).`n          -  Non      ->  continue sans enregistrer.`n          -  Annuler  ->  ne fait rien, tu restes sur le poste.`n     Changer d'onglet ne pose PAS la question.`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Polycom : Version et Casque`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     -  « Version » : choisit la version du logiciel du téléphone`n          parmi celles du dossier des modèles (celui de l'établissement, ou le`n          dossier central pour les postes de MRC dont le chemin commence par`n          ../../../modeles) — met à jour le fichier maître tout seul.`n     -  « Casque » : Aucun / CS540 / Poly SAVI 8440 / Poly SAVI 8245.`n          Ajoute (ou retire) tout seul les lignes du casque à la fin du`n          fichier SIP (-basic.cfg). Changer de casque remplace les`n          lignes de l'ancien ; « Aucun » les retire toutes.`n     Rien n'est écrit sur le disque avant « Enregistrer ».`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "3.  Le fichier complet (2e ligne, sonnerie, volume, etc.)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Sous les cases, une grande boîte montre le contenu COMPLET du`n     fichier du poste — pas juste les 4 cases ci-dessus. Elle sert pour`n     tout ce que les cases ne couvrent pas : 2e ligne SIP, sonnerie`n     personnalisée, volume, ou n'importe quelle autre clé.`n`n     -  Change une case  ->  la boîte se met à jour toute seule.`n     -  Modifie la boîte directement (ajoute/change une ligne)  ->`n          les cases se mettent à jour toutes seules si la clé y correspond.`n     -  Un voyant sous la boîte indique « ✓ Syntaxe OK » ou`n          « ✗ ... » si le contenu est mal formé (guillemet manquant,`n          balise cassée, etc.) — Enregistrer demande confirmation`n          si ça reste rouge.`n`n     Attention : ce voyant vérifie seulement que le fichier est bien`n     FORMÉ, pas que les clés tapées sont de vrais paramètres reconnus`n     par le téléphone.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "4.  Vérifications automatiques`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     -  Une case devient ROUGE quand la valeur est invalide.`n     -  MAC : 12 caractères (0-9 et a-f). Les « : » et « - » sont tolérés.`n     -  IP serveur PBX : forme 10.x.x.x (chaque nombre entre 0 et 255).`n`n     Tant qu'une case est rouge, l'enregistrement est refusé.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "5.  Créer un poste`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Choisis la ville et l'établissement.`n     2.  Barre d'outils  ->  « Créer un poste... ».`n     3.  Choisis la marque, puis remplis MAC / n° / SIP Secret / IP PBX.`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Poste déjà existant (recréation) ?`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     Le nouveau fichier repart du modèle standard, qui ne connaît pas`n     tes ajouts (2e ligne, sonnerie...). Si le programme en détecte,`n     une fenêtre te les montre AVANT d'écrire quoi que ce soit — tu`n     peux les garder, les modifier, ou Annuler pour ne rien changer.`n     L'ancien fichier est remplacé (après confirmation) et les anciens fichiers de même MAC dans extensions\x***** sont supprimés (les fichiers d'une autre MAC sont gardés ; un dossier x***** vide est effacé).`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Même numéro, nouvelle MAC ?`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     Si le numéro de poste existe déjà avec une autre MAC dans le même`n     établissement (téléphone changé), l'ancienne MAC est supprimée : ses`n     fichiers (.cfg et -basic) et son entrée d'index. L'ancienne MAC vient de l'index, ou à défaut du dossier extensions\x<poste>. Une fenêtre liste tout`n     ce qui sera supprimé et demande confirmation avant d'écrire.`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Numéro hors plage ?`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     Si Plan_numerotation.json existe, le numéro de poste est comparé à`n     la plage prévue pour cet établissement. S'il n'appartient à AUCUNE`n     plage, ou à la plage d'un AUTRE établissement, un avertissement`n     s'affiche avant la création — tu peux continuer quand même si le`n     plan est simplement incomplet/périmé.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "6.  Créer plusieurs postes (import CSV)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Menu Édition  ->  « Importer un CSV (création en lot)... ».`n     2.  Choisis ton fichier CSV.`n     3.  Une fenêtre d'aperçu montre TOUS les postes à créer.`n          Vérifie la liste, puis clique « Créer ».`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "7.  Supprimer un poste`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Trouve le poste.`n     2.  Barre d'outils  ->  « Supprimer... », puis confirme.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.  Exporter les fichiers d'un poste`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Trouve le poste.`n     2.  Barre d'outils (ou menu Édition)  ->  « Exporter... ».`n     3.  Choisis un dossier de destination.`n`n     Copie le fichier maître ($Mac.cfg) et, si c'est un Polycom, le`n     fichier SIP ($Mac-basic.cfg) aussi. Rien n'est déplacé ni modifié`n     dans le dossier réseau — c'est une copie.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.1  Redémarrer un poste Polycom`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Charge un poste Polycom (le bouton « 🔁 Redémarrer » apparaît`n          dans la barre d'outils seulement pour un Polycom).`n     2.  Clique-le et confirme.`n     3.  Tape le mot de passe root du PBX (demandé à chaque fois, jamais`n          gardé nulle part).`n`n     Le logiciel se connecte en SSH à l'IP du PBX du poste, lance`n     « asterisk -rx `"sip notify polycom-check-cfg <poste>`" » puis se`n     déconnecte. Le résultat s'affiche sous le bouton : en vert si c'est`n     ok, en rouge si le mot de passe est incorrect ou si le PBX est`n     injoignable. Demande le client OpenSSH de Windows (ssh.exe).`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.2  Déplacer un poste vers un autre établissement`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Charge le poste.`n     2.  Dans le groupe « ☎ Poste », change « Ville » et « Établissement »`n          (les deux menus du bas, pas ceux de « 🔍 Recherche »).`n     3.  « Enregistrer » et confirme.`n`n     Les fichiers du poste (<MAC>.cfg, -web.cfg, dossier x*****) sont copiés`n     dans le nouvel établissement puis retirés de l'ancien (une copie`n     reste dans l'historique), et les index sont mis à jour. L'IP serveur`n     PBX du poste n'est pas modifiée : change-la au besoin. Refusé si le`n     poste ou son dossier x***** existe déjà à destination.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.3  Copier un champ`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Le bouton 📋 à droite du numéro de poste, de la MAC, du SIP Secret et`n     de l'IP serveur PBX copie le contenu du champ dans le presse-papiers`n     (✔ confirme la copie).`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.4  Rafraîchir et ouvrir l'emplacement`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     -  « ↻ Rafraîchir » : relit le poste chargé depuis le disque (et recharge`n         le plan et l'index des postes). Sans poste chargé, recharge les villes.`n         Les autres onglets (Plan numéros, Index, Firmware, Historique) ont`n         le leur ; celui de Raccourci relit le fichier ouvert.`n     -  « 📁 Ouvrir l'emplacement » (au-dessus du fichier maître) : ouvre l'Explorateur sur le fichier du poste.`n     -  « 📄 Emplacement du basic » (Polycom seulement, au-dessus du fichier SIP) : ouvre l'Explorateur sur le`n         fichier <MAC>-basic.cfg du poste.`n     -  « ✖ Fermer » : vide le poste ET le raccourci (rappelle d'enregistrer`n         s'il y a des modifications).`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.5  Changer seulement le n° de poste`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Quand tu changes SEULEMENT le n° de poste d'un Polycom (MAC et`n     emplacement inchangés, IP du PBX valide), une case apparaît sous les`n     champs : « Redémarrer le téléphone (ancien n° de poste ...) après`n     l'enregistrement ». Cochée (par défaut), le téléphone est redémarré via`n     le PBX sur l'ANCIEN n° de poste dès que l'enregistrement est fait, pour`n     qu'il relise sa configuration (mot de passe du PBX demandé, comme 8.1).`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "8.6  Trouver un poste libre`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     1.  Bouton « 🔎 Poste libre... » (cadre Recherche) ou menu Édition  ->`n          « Trouver un poste libre... ». La plage de la ville / établissement`n          choisi est proposée en premier.`n     2.  Choisis la plage et, au besoin, le n° de départ.`n     3.  « Chercher le suivant libre » (mot de passe root du PBX).`n`n     Les numéros présents dans l'index des postes ou dans un dossier x*****`n     de la ville sont écartés. Les autres sont vérifiés sur le PBX de la`n     plage : « sip show peers », puis « sip show peer <n°> load »,`n     « queue show <n°> » et « dialplan show <n°>@from-internal »`n     (ring groups, misc applications, features, etc.). Reclique le même bouton pour le libre suivant ;`n     « 📋 Copier » copie le numéro. Un clic sur l'IP du PBX`n     ouvre sa page des extensions. Si le PBX ne répond pas clairement,`n     aucun numéro n'est annoncé libre. Non vérifiées : les extensions`n     PJSIP sans entrée au plan de composition.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "9.  Plan de numérotation (pour la recherche rapide)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Le fichier Plan_numerotation.json (dossier config, à côté de $script:ScriptFileName) dit`n     quelle plage de numéros appartient à quelle ville/établissement —`n     c'est ce qui alimente la loupe (Façon C, section 1) et l'avertissement`n     à la création d'un poste (section 5). Menu Édition :`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     -  « Régénérer le plan de numérotation (XLSX/CSV)... »`n          Choisis un fichier Excel ou CSV à jour. Le logiciel devine`n          les colonnes (Zone/Ville/Site/Début/Fin) tout seul et te`n          montre son choix AVANT d'écrire quoi que ce soit — tu`n          confirmes (Oui) ou tu annules (Non), rien n'est perdu.`n          Marche même sans Excel installé (essaie LibreOffice, puis`n          une lecture directe du fichier en dernier recours).`n`n     -  « Modifier Plan_numerotation.json (texte)... »`n          Ouvre le fichier dans le bloc-notes pour une retouche à la`n          main (ex. corriger une ville mal orthographiée).`n`n     -  « Recharger le plan de numérotation »`n          Relit le fichier sans redémarrer — à utiliser après une`n          modification manuelle.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "10.  Index Poste (pour la recherche rapide)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Poste_Index.json (dossier config, à côté de $script:ScriptFileName)`n     dit quelle MAC et quel n° de poste (vide s'il est inconnu) se trouvent`n     dans quel établissement — permet à la recherche (Façon A et`n     la loupe) de sauter directement au bon fichier au lieu de lire`n     le contenu de CHAQUE .cfg de l'établissement un par un (lent sur`n     un gros établissement / réseau lent, surtout si le poste`n     cherché n'existe pas). Contrairement au plan de numérotation,`n     il se met à jour TOUT SEUL à chaque Enregistrer /`n     Créer / Supprimer / import CSV, pas besoin d'y toucher.`n`n     -  « Reconstruire l'index des postes... » (menu Édition)`n          Le refait à zéro en scannant les villes de Villes.json. Demande une fois le mot de passe root des PBX (le même pour tous) puis lit « sip show peers » sur chaque PBX inventorié : l'IP de chaque téléphone est ajoutée à l'index (colonne « IP Téléphone », lien dans l'onglet Poste : https:// pour Polycom, http:// pour Yealink et FlyingVoice). Mot de passe vide = IP non lues (anciennes conservées). Quand tu ouvres un poste, l'IP de son téléphone est aussi rafraîchie (« sip show peer »), le mot de passe étant gardé 2 minutes après sa dernière utilisation puis redemandé (ou menu Édition > Oublier le mot de passe des PBX). À utiliser au`n          tout premier lancement, ou si des fichiers ont été touchés`n          en dehors de ce logiciel -- sans un index Poste à jour,`n          chercher un poste qui n'existe pas reste lent (un bouton`n          Annuler apparaît alors après un moment). Une fenêtre montre`n          la progression (peut prendre un moment avec des milliers`n          de postes).`n`n     -  Index automatique (serveur)`n          TCM_Index.pyw ou TCM_Index.ps1 refait les index sans fenêtre,`n          pour le Planificateur de tâches (2 fois par jour). Il ne lit`n          pas les IP (les connues sont gardées) et n'écrit rien si une`n          ville est inaccessible, si une lecture échoue ou si le nombre`n          de postes chute. Avant d'écrire, il copie l'ancien index dans`n          backup\Index ; les copies sont gardées 30 jours. Voir`n          README-TCM.txt.`n`n     Les onglets Plan numéros ET Index Poste affichent`n     leur contenu sous forme de TABLE (une ligne par plage / par`n     poste) : clic sur un en-tête pour trier, « 🔎 Filtre » pour ne`n     garder que les lignes contenant un texte, taper directement dans`n     une cellule (ou F2) pour corriger une valeur, clic droit sur une`n     ligne pour la supprimer, et la ligne vide du bas pour en ajouter`n     une. **Double-clic sur une ligne d'Index Poste** :`n     bascule direct vers l'onglet Postes avec le poste chargé (comme`n     une recherche manuelle) -- pas d'effet sur l'onglet Plan numéros.`n     « 💾 Sauvegarder » réécrit le fichier JSON à partir de la table`n     (Ville / Établissement redeviennent l'arbre du plan) et recharge`n     ce que le logiciel a en mémoire ; « ↻ Rafraîchir » relit le`n     disque. « 📄 Texte » / « 📄 CSV » exportent la table telle`n     qu'affichée (tri et filtre inclus), et « 📝 Éditer » ouvre le JSON brut`n     dans le Bloc-notes s'il faut y toucher à la main.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Adresses IP du PBX : colonne « ip » du plan (modifiable dans l'onglet`n     Plan numéros), avec PBX_IP.json (dossier config) en repli pour les`n     établissements absents du plan. Une IP par ville/établissement, affichée dans la recherche rapide et dans`n     l'onglet Plan numéros, et préremplie à la création d'un poste.`n     Menu Édition -> « Générer PBX_IP.json depuis les postes... » : lit`n     l'IP serveur d'un échantillon de postes de chaque établissement,`n     montre ce qui sera ajouté (et les écarts, sans y toucher), puis`n     écrit après confirmation. Une IP déjà saisie n'est jamais écrasée.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Variantes de dossiers reconnues : le dossier des extensions peut`n     s'appeler « extensions » ou « Polycom » (selon l'établissement), et un`n     Polycom peut aussi garder ses champs dans <MAC>-web.cfg, à côté du`n     fichier maître, sans dossier x*****.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Les adresses IP du PBX sont cliquables : dans les onglets Plan`n     numéros et Index Poste (colonne IP), et le libellé « IP`n     serveur PBX » de l'onglet Postes. Un clic ouvre http://<IP> dans le`n     navigateur ; dans l'Index Poste et l'onglet Postes, la page FreePBX de l'extension`n     (/admin/config.php?display=extensions&extdisplay=<n° de poste>).`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Menu Édition -> « Appliquer l'IP du plan aux postes de`n     l'établissement... » : pour l'établissement choisi dans l'onglet`n     Postes, compare l'IP serveur de chaque poste à l'IP du plan (ou de`n     PBX_IP.json), montre combien diffèrent, puis, après confirmation,`n     remplace seulement cette IP. Chaque fichier modifié est d'abord`n     copié dans l'historique. Changer l'IP dans le plan ne modifie JAMAIS`n     les postes tout seul.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "11.  Historique et restauration`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Chaque fois qu'un fichier est écrasé (« Enregistrer » d'un poste,`n     « Sauvegarder » dans Raccourci), l'ancienne version est copiée dans`n     le dossier Historique (à côté de $script:ScriptFileName), classée comme les`n     villes. Les fichiers .bak ne sont plus créés. Ceux qui existent déjà se déplacent`n     dans l'historique, une seule fois : menu Édition ->`n     « 📥 Migrer les anciens .bak vers l'historique... ».`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Restaurer une ancienne version`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     -  Poste : menu Édition -> « 🕘 Historique du poste / restaurer... »`n     -  Raccourci : menu Raccourci -> « 🕘 Historique / restaurer... »`n     Choisis la date dans la liste, regarde l'aperçu à droite, puis clique`n     « Restaurer ». La version actuelle est sauvegardée juste avant : tu`n     peux donc revenir en arrière si ce n'était pas la bonne. Le fichier`n     restauré s'ouvre ensuite tout seul dans le bon onglet (Postes ou`n     Raccourci).`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "     Durée de conservation`n"; f = $fTip; c = $P.Warn }
    $tk += @{ t = "     7 jours par défaut. Pour la changer : menu Fichier ->`n     « 🕘 Durée de l'historique (jours)... » (entre 1 et 365, commune à`n     tous les utilisateurs : fichier Historique.json du dossier config). Les versions plus vieilles sont supprimées au`n     démarrage, SAUF la plus récente de chaque fichier, toujours gardée.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "12.  Onglet Historique`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Liste les versions de l'historique (fichier, n° de poste, serveur, date,`n     taille, statut, dossier). Tri par clic sur un en-tête, « 🔎 Filtre » pour`n     chercher (ex. un n° de poste ou une IP de serveur).`n     Le n° de poste et le serveur sont lus dans le contenu de CHAQUE version :`n     ils restent vides quand le fichier n'en contient pas (ex. le fichier maître`n     Polycom n'a pas de serveur). Pour un fichier Raccourci (.xml), le n° vient`n     de l'index des postes.`n`n     -  « ↻ Rafraîchir » : relit l'historique.`n     -  « ☑ Périmés » : sélectionne les versions plus vieilles que la durée`n          de conservation (la plus récente de chaque fichier est exclue).`n     -  « 🗑 Supprimer » : supprime les lignes sélectionnées (confirmation,`n          puis une barre de progression).`n     -  « ↩ Restaurer » : remet UNE version à son emplacement d'origine`n          (la version actuelle est sauvegardée avant), puis ouvre le`n          fichier dans l'onglet Postes ou Raccourci.`n     -  « 📥 Migrer les .bak » : cherche les anciens fichiers .bak dans toutes`n          les villes et les déplace dans l'historique (une seule fois ; la`n          recherche peut être longue, un bouton Annuler est offert).`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "13.  Onglet Firmware`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Montre, en arborescence, le contenu du dossier central des modèles`n     ($script:ModelesDir) : les versions (6.4.7, etc.),`n     leurs sous-dossiers et leurs fichiers, avec le nombre de fichiers et la`n     taille de chaque dossier. Lecture seule.`n`n     -  « ↻ Rafraîchir » : relit le dossier (barre de progression).`n     -  « ⊞ Tout ouvrir » / « ⊟ Tout fermer » : déplie ou replie l'arbre.`n     -  « 🔎 Filtre » : garde seulement les fichiers qui contiennent le texte`n          (ex. 6.4.7 ou 8440) et déplie les branches.`n     -  « 📄 CSV » : exporte la liste affichée.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "14.  Thème (apparence)`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     Retiré pour l'instant (toujours en Clair) — sera remis plus tard.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "15.  Mise à jour`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     TCM vérifie seul, au démarrage puis toutes les 6 heures, la version publiée sur`n     GitHub et sur \\10.220.32.4\tftp\TelConfigManager (TCM.ps1.version). Si une version plus récente existe,`n     le texte de la barre d'état devient rouge et une fenêtre propose de l'installer ;`n     cliquer sur le texte rouge la propose de nouveau. L'installation met à jour les`n     4 versions (PowerShell, Python, mobiles) d'un coup, garde l'ancienne dans Archives`n     puis redémarre TCM.`n     TCM regarde GitHub (release TCM) et télécharge TCM.zip ; une mise à jour`n     installée depuis un TCM mobile local met aussi le partage à jour. Si GitHub est`n     injoignable, une copie locale lit le partage. Update.py n'est plus utilisé.`n     Menu Aide > « Vérifier les mises à jour... » : lance la vérification tout de suite.`n`n`n"; f = $fBody; c = $P.Text }
    $tk += @{ t = "16.  Quitter et redémarrer`n`n"; f = $fHead; c = $P.Text }
    $tk += @{ t = "     « ✕ Quitter  F12 » (en-tête) ferme TCM. « ↻ Redémarrer » le ferme puis le relance avec les mêmes`n     réglages (utile après une mise à jour ou un changement de configuration). Les deux proposent`n     d'abord d'enregistrer les modifications non enregistrées ; « Annuler » ne ferme rien."; f = $fBody; c = $P.Text }
    $wrap = New-Object System.Windows.Forms.Panel; $wrap.Dock = 'Fill'; $wrap.Padding = New-Object System.Windows.Forms.Padding(20, 18, 12, 6); $wrap.BackColor = $P.Input
    $rtb = New-Object System.Windows.Forms.RichTextBox
    $rtb.ReadOnly = $true; $rtb.BorderStyle = 'None'; $rtb.Dock = 'Fill'; $rtb.ScrollBars = 'Vertical'; $rtb.WordWrap = $true; $rtb.TabStop = $false
    $rtb.BackColor = $P.Input; $rtb.ForeColor = $P.Text
    [void]$wrap.Controls.Add($rtb)
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel; $bar.Dock = 'Bottom'; $bar.Height = 54; $bar.FlowDirection = 'RightToLeft'; $bar.BackColor = $P.FormBg; $bar.Padding = New-Object System.Windows.Forms.Padding(0, 11, 14, 0)
    $close = New-Object System.Windows.Forms.Button; $close.Text = "✖ Fermer"; $close.DialogResult = 'OK'; $close.Width = 110; $close.Height = 30
    $close.FlatStyle = 'Flat'; $close.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $close; $close.BackColor = $P.Button; $close.ForeColor = $P.Text
    [void]$bar.Controls.Add($close)
    [void]$dlg.Controls.Add($wrap); [void]$dlg.Controls.Add($bar)
    $dlg.AcceptButton = $close; $dlg.CancelButton = $close
    $rtb.CreateControl()
    foreach ($b in $tk) { $rtb.SelectionFont = $b.f; $rtb.SelectionColor = $b.c; $rtb.AppendText($b.t) }
    $rtb.SelectionStart = 0; $rtb.SelectionLength = 0
    $dlg.Add_Shown({ $rtb.SelectionStart = 0; $rtb.ScrollToCaret() }.GetNewClosure())
    if ($NoShow) { $bar.Visible = $false; return $dlg }
    [void]$dlg.ShowDialog((Get-AppOwner))
}

# Ctrl+Z maison pour les TextBox (l'annulation native se perd quand le texte est réécrit par programme).
function Enable-TextUndo([System.Windows.Forms.TextBoxBase]$tb) {
    $st = @{ Pile = New-Object System.Collections.Generic.List[string]; Dernier = $tb.Text; Garde = $false }
    $tb.Add_TextChanged({
        try {
            if ($st.Garde) { return }
            if ($tb.Focused) { $st.Pile.Add($st.Dernier); if ($st.Pile.Count -gt 200) { $st.Pile.RemoveAt(0) } } else { $st.Pile.Clear() }
            $st.Dernier = $tb.Text
        } catch {}
    }.GetNewClosure())
    $tb.Add_KeyDown({
        param($s, $e)
        if (-not ($e.Control -and -not $e.Shift -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Z)) { return }
        $e.Handled = $true; $e.SuppressKeyPress = $true
        try {
            if ($st.Pile.Count -eq 0 -or $tb.ReadOnly) { return }
            $prev = $st.Pile[$st.Pile.Count - 1]; $st.Pile.RemoveAt($st.Pile.Count - 1)
            $st.Garde = $true
            try { $tb.Text = $prev; $tb.SelectionStart = $prev.Length } finally { $st.Garde = $false }
            $st.Dernier = $prev
        } catch {}
    }.GetNewClosure())
}

$script:UndoHooked = @{}
function Enable-TextUndoTree([System.Windows.Forms.Control]$racine) {
    foreach ($c in $racine.Controls) {
        if ($c -is [System.Windows.Forms.TextBoxBase] -and -not $script:UndoHooked.ContainsKey($c.GetHashCode())) { $script:UndoHooked[$c.GetHashCode()] = $true; Enable-TextUndo $c }
        if ($c.HasChildren) { Enable-TextUndoTree $c }
    }
}

function Show-InputForm([string]$title, $fields, [int]$width = 380) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterParent'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }; $f.BackColor = $P.FormBg
    $y = 15; $boxes = @{}
    foreach ($fld in $fields) {
        $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = $fld.Label; $lbl.Left = 12; $lbl.Top = $y + 3; $lbl.Width = 140; $lbl.ForeColor = $P.Text; $f.Controls.Add($lbl)
        $tb = New-Object System.Windows.Forms.TextBox; $tb.Left = 160; $tb.Top = $y; $tb.Width = $width - 190; $tb.Text = [string]$fld.Value; $tb.BackColor = $P.Input; $tb.ForeColor = $P.Text
        if ($fld.Secret) { $tb.UseSystemPasswordChar = $true }
        $f.Controls.Add($tb); $boxes[$fld.Name] = $tb; $y += 34; Enable-TextUndo $tb
    }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "✔ OK"; $ok.DialogResult = 'OK'; $ok.Left = $width - 190; $ok.Top = $y + 8; $ok.Width = 80; $ok.Height = 28
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = "✖ Annuler"; $ca.DialogResult = 'Cancel'; $ca.Left = $width - 100; $ca.Top = $y + 8; $ca.Width = 80; $ca.Height = 28
    foreach ($b in @($ok, $ca)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text; $f.Controls.Add($b) }
    $f.AcceptButton = $ok; $f.CancelButton = $ca
    $f.ClientSize = New-Object System.Drawing.Size($width, ($y + 54))
    if ($f.ShowDialog((Get-AppOwner)) -eq 'OK') { $r = @{}; foreach ($k in $boxes.Keys) { $r[$k] = $boxes[$k].Text.Trim() }; return $r }
    return $null
}

function Read-Text([string]$p) { [IO.File]::ReadAllText($p) }

function Remove-Accents([string]$t) {
    $t = ($t -replace '[\u0080-\u009F\uFFFD]', '').Replace('œ', 'oe').Replace('Œ', 'OE').Replace('æ', 'ae').Replace('Æ', 'AE').Replace('ß', 'ss')
    $sb = New-Object Text.StringBuilder
    foreach ($c in $t.Normalize([Text.NormalizationForm]::FormD).ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    $sb.ToString()
}

# Lignes d'un CSV (UTF-16, UTF-8 ou ANSI Windows) ; si des caractères restent illisibles, les accents sont retirés et l'usager en est informé.
function Read-CsvLignes([string]$p, [string]$titre = "Import CSV") {
    $b = [IO.File]::ReadAllBytes($p)
    $texte = if ($b.Length -ge 2 -and (($b[0] -eq 0xFF -and $b[1] -eq 0xFE) -or ($b[0] -eq 0xFE -and $b[1] -eq 0xFF))) { [Text.Encoding]::Unicode.GetString($b) }
    else {
        try { (New-Object Text.UTF8Encoding($false, $true)).GetString($b).TrimStart([char]0xFEFF) }
        catch { [Text.Encoding]::GetEncoding(1252).GetString($b) }
    }
    if ($texte -match '[ÃÂ]') {
        try { $texte = (New-Object Text.UTF8Encoding($false, $true)).GetString([Text.Encoding]::GetEncoding(1252).GetBytes($texte)) } catch {}
    }
    if ($texte -match '[\u0080-\u009F\uFFFD]') {
        $texte = Remove-Accents $texte
        Msg "L'encodage du fichier n'est pas fiable : les accents ont été retirés (é devient e). Enregistre le CSV en UTF-8 ou en ANSI pour les garder." $titre 'Warning'
    }
    , @($texte -split "\r?\n" | Where-Object { $_.Trim().Length -gt 0 })
}

function Write-Text([string]$p, [string]$t) { [IO.File]::WriteAllText($p, $t, $script:Enc) }

function Backup-File([string]$p) { Save-Historique $p }

function Archive-Old([string]$path) {
    if (-not (Test-Path $path)) { return $null }
    $dir = [IO.Path]::GetDirectoryName($path); $base = [IO.Path]::GetFileNameWithoutExtension($path); $ext = [IO.Path]::GetExtension($path)
    $cand = Join-Path $dir ($base + "_OLD" + $ext); $i = 1
    while (Test-Path $cand) { $cand = Join-Path $dir ($base + "_OLD" + $i + $ext); $i++ }
    Rename-Item -LiteralPath $path -NewName ([IO.Path]::GetFileName($cand)); return $cand
}

function Normalize-Mac([string]$m) { ($m -replace '[^0-9A-Fa-f]', '').ToLower() }

function Test-Mac([string]$m) { $m -match '^[0-9a-f]{12}$' }

function Test-User([string]$u) { $u -match '^\d+$' }

function Test-IPv4([string]$s) { if ("$s" -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { return $false }; foreach ($o in "$s".Split('.')) { if ([int]$o -gt 255) { return $false } }; return $true }
$script:Brands = @{
    Polycom = @{ Template = @('polycom_MAC.cfg', 'polycom_MAC-basic.cfg'); Style = 'Attr'; UserKeys = @('reg.1.address', 'reg.1.label', 'reg.1.auth.userId'); UserGet = 'reg.1.address'; PassKey = 'reg.1.auth.password'; SrvKeys = @('reg.1.server.1.address', 'reg.1.server.2.address'); Folder = $true }
    Yealink = @{ Template = @('yealink_MAC.cfg'); Style = 'KV'; UserKeys = @('account.1.label', 'account.1.display_name', 'account.1.auth_name', 'account.1.user_name'); UserGet = 'account.1.user_name'; PassKey = 'account.1.password'; SrvKeys = @('account.1.sip_server.1.address'); Folder = $false }
    FlyingVoice = @{ Template = @('flyingvoice_MAC.cfg'); Style = 'KV'; UserKeys = @('account.1.label', 'account.1.display_name', 'account.1.auth_name', 'account.1.user_name'); UserGet = 'account.1.user_name'; PassKey = 'account.1.password'; SrvKeys = @('account.1.sip_server_host', 'account.1.outbound_host'); Folder = $false }
}

function Detect-Brand([string]$txt) { if ($txt -match '<APPLICATION' -and $txt -match '\[MACADDRESS\]') { return 'Polycom' }; if ($txt -match 'sip_server_host') { return 'FlyingVoice' }; if ($txt -match '(?m)^\s*account\.1\.') { return 'Yealink' }; return $null }

function Get-Field([string]$txt, [string]$key, [string]$style) { $k = [regex]::Escape($key); if ($style -eq 'Attr') { if ($txt -match ($k + '="([^"]*)"')) { return $Matches[1] } } else { if ($txt -match ('(?m)^\s*' + $k + '\s*=\s*(.*?)\s*$')) { return $Matches[1] } }; return $null }

function Set-Field([string]$txt, [string]$key, [string]$val, [string]$style) {
    $k = [regex]::Escape($key)
    if ($style -eq 'Attr') { return [regex]::Replace($txt, ($k + '="[^"]*"'), ($key + '="' + $val + '"')) }
    return [regex]::Replace($txt, ('(?m)^(\s*' + $k + '\s*=\s*)[^\r\n]*'), ('${1}' + $val))
}

$script:ReVersionDossier = 'APP_FILE_PATH="((?:[^"]*[\\/])?)([^"\\/]*\d+\.\d+[^"\\/]*)([\\/][^"\\/]*")'

function Get-PolycomVersion([string]$masterTxt) {
    if ("$masterTxt" -match $script:ReVersionDossier) { return $Matches[2] }
    return $null
}

function Set-PolycomVersion([string]$masterTxt, [string]$version) {
    $ev = [System.Text.RegularExpressions.MatchEvaluator] { param($m) 'APP_FILE_PATH="' + $m.Groups[1].Value + $version + $m.Groups[3].Value }
    [regex]::Replace("$masterTxt", $script:ReVersionDossier, $ev)
}

function Get-PolycomVersionsDisponibles([string]$etabPath, [string]$masterTxt) {
    if ("$masterTxt" -notmatch 'APP_FILE_PATH="([^"]*)"') { return @() }
    $chemin = $Matches[1] -replace '/', '\'
    $relatif = $chemin.StartsWith('..\')
    $chemin = ($chemin -replace '^(\.\.\\)+', '').TrimStart('\')
    $dossierVersions = Split-Path (Split-Path $chemin -Parent -ErrorAction SilentlyContinue) -Parent -ErrorAction SilentlyContinue
    if (-not $dossierVersions) { return @() }
    if ($relatif) { $dossierVersions = $dossierVersions -replace '(?i)^modeles\\', '' }
    $d = Join-Path $(if ($relatif) { $script:ModelesDir } else { $etabPath }) $dossierVersions
    if (-not (Test-Path $d)) { return @() }
    @(Get-ChildItem -LiteralPath $d -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\d+\.\d+' } | Select-Object -Expand Name | Sort-Object)
}
$script:CasquesPolycom = [ordered]@{
    'Aucun' = @()
    'CS540' = @(
		''
		''
        '  up.headsetMode="1"'
        '  up.analogHeadsetOption="2"'
		''
    )
    'Poly SAVI 8440' = @(
		''
		''
        '  feature.usbTop.power.enabled="1"'
        '  feature.usbRear.power.enabled="1"'
        '  usb.hub4G.unsupportedDevices="0xAB03,0xAB09"'
        '  up.headsetMode="1"'
        '  up.analogHeadsetOption="2"'
        '  log.level.change.usb="0"'
        '  log.level.change.pltmg="0"'
        '  log.level.change.plthb="0"'
        '  log.level.change.sip="0"'
		''
    )
    'Poly SAVI 8245' = @(
		''
		''
        '  feature.usbTop.power.enabled="1"'
        '  feature.usbRear.power.enabled="1"'
        '  usb.hub4G.unsupportedDevices="0xAB03"'
        '  up.headsetMode="1"'
        '  up.analogHeadsetOption="2"'
        '  log.level.change.usb="0"'
        '  log.level.change.pltmg="0"'
        '  log.level.change.plthb="0"'
        '  log.level.change.sip="0"'
		''
    )
}

function Get-CasqueActuel([string]$texte) {
    if ("$texte" -match 'usb\.hub4G\.unsupportedDevices="0xAB03,0xAB09"') { return 'Poly SAVI 8440' }
    if ("$texte" -match 'usb\.hub4G\.unsupportedDevices="0xAB03"') { return 'Poly SAVI 8245' }
    if ("$texte" -match 'up\.headsetMode="1"') { return 'CS540' }
    return 'Aucun'
}

function Remove-LignesCasque([string]$texte) {
    $cles = @('up\.headsetMode', 'up\.analogHeadsetOption', 'feature\.usbTop\.power\.enabled', 'feature\.usbRear\.power\.enabled', 'usb\.hub4G\.unsupportedDevices', 'log\.level\.change\.usb', 'log\.level\.change\.pltmg', 'log\.level\.change\.plthb', 'log\.level\.change\.sip')
    $t = $texte
    foreach ($cle in $cles) { $t = [regex]::Replace($t, '(?m)^[ \t]*' + $cle + '="[^"]*"[ \t]*\r?\n?', '') }
    $idx = $t.LastIndexOf('/>')
    if ($idx -gt 0) { $t = $t.Substring(0, $idx).TrimEnd() + $t.Substring($idx) }
    return $t
}

function Add-LignesAvantFermeture([string]$texte, [string[]]$lignes) {
    if (-not $lignes -or $lignes.Count -eq 0) { return $texte }
    $bloc = ($lignes -join "`r`n") + "`r`n"
    $idx = $texte.LastIndexOf('/>')
    if ($idx -ge 0) { return $texte.Substring(0, $idx) + $bloc + $texte.Substring($idx) }
    return $texte.TrimEnd() + "`r`n" + $bloc
}

function Test-PosteConfigText([string]$Text, [string]$style) {
    if ($style -eq 'Attr') {
        try { $doc = New-Object System.Xml.XmlDocument; $doc.LoadXml($Text); return @{ Valid = $true; Message = "Syntaxe XML valide." } }
        catch { $m = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }; return @{ Valid = $false; Message = "XML invalide : $m" } }
    } else {
        $bad = @()
        $ln = 0
        foreach ($line in ($Text -split "`r?`n")) {
            $ln++
            $l = $line.Trim()
            if ($l -eq '' -or $l.StartsWith('#') -or $l.StartsWith('!')) { continue }
            if ($l -notmatch '^[\w.\-]+\s*=') { $bad += "ligne $ln : « $l »" }
        }
        if ($bad.Count -eq 0) { return @{ Valid = $true; Message = "Syntaxe OK." } }
        return @{ Valid = $false; Message = "Ligne(s) qui ne ressemble(nt) pas à « clé = valeur » : " + ($bad -join " ; ") }
    }
}

function Get-ExtraLines([string]$OldTxt, [string]$NewTxt, [string]$style) {
    if ([string]::IsNullOrWhiteSpace($OldTxt)) { return "" }
    if ($style -eq 'Attr') {
        $newKeys = [System.Collections.Generic.HashSet[string]]::new([string[]]([regex]::Matches($NewTxt, '([\w.\-]+)="[^"]*"') | ForEach-Object { $_.Groups[1].Value }))
        $extra = [regex]::Matches($OldTxt, '[\w.\-]+="[^"]*"') | Where-Object { -not $newKeys.Contains(($_.Value -split '=', 2)[0]) } | ForEach-Object { $_.Value }
        return ($extra -join "`r`n")
    } else {
        $newKeys = [System.Collections.Generic.HashSet[string]]::new([string[]]([regex]::Matches($NewTxt, '(?m)^\s*([\w.\-]+?)\s*=') | ForEach-Object { $_.Groups[1].Value }))
        $extraLines = @()
        foreach ($line in ($OldTxt -split "`r?`n")) {
            if ($line -match '^\s*([\w.\-]+?)\s*=' -and -not $newKeys.Contains($Matches[1])) { $extraLines += $line }
        }
        return ($extraLines -join "`r`n")
    }
}

function Show-ExtraLinesDialog([string]$Contexte, [string]$Extra) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Configuration supplémentaire détectée"; $f.FormBorderStyle = 'Sizable'; $f.StartPosition = 'CenterParent'
    $f.MinimizeBox = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.ClientSize = New-Object System.Drawing.Size(560, 400)
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }; $f.BackColor = $P.FormBg
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Ce poste ($Contexte) contient des lignes qui ne font pas partie du modèle standard`r`n(ex : 2e ligne SIP, sonnerie personnalisée). Elles seront ajoutées telles quelles`r`nà la fin du nouveau fichier. Tu peux les modifier ou les vider ci-dessous. OK = conserver."
    $lbl.Left = 12; $lbl.Top = 10; $lbl.Width = 536; $lbl.Height = 55; $lbl.ForeColor = $P.Text
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true; $tb.AcceptsReturn = $true; $tb.ScrollBars = 'Vertical'; $tb.WordWrap = $false; $tb.Font = New-Object System.Drawing.Font("Consolas", 9.5)
    $tb.Left = 12; $tb.Top = 70; $tb.Width = 536; $tb.Height = 270; $tb.Anchor = 'Top,Bottom,Left,Right'
    $tb.Text = $Extra; $tb.BackColor = $P.Input; $tb.ForeColor = $P.Text
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "✔ OK"; $ok.DialogResult = 'OK'; $ok.Left = 320; $ok.Top = 350; $ok.Width = 110; $ok.Height = 28; $ok.Anchor = 'Bottom,Right'
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = "✖ Annuler"; $ca.DialogResult = 'Cancel'; $ca.Left = 438; $ca.Top = 350; $ca.Width = 110; $ca.Height = 28; $ca.Anchor = 'Bottom,Right'
    foreach ($b in @($ok, $ca)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }
    $f.Controls.AddRange(@($lbl, $tb, $ok, $ca)); $f.AcceptButton = $null; $f.CancelButton = $ca
    if ($f.ShowDialog((Get-AppOwner)) -eq 'OK') { return $tb.Text }
    return $null
}
$script:AccessCacheDureeMs = 20000
$script:AccessCache = @{}

function Test-CheminAccessible([string]$chemin, [int]$timeoutMs = 2000) {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({ param($p) Test-Path -LiteralPath $p }).AddArgument($chemin)
    $async = $ps.BeginInvoke()
    if ($async.AsyncWaitHandle.WaitOne($timeoutMs)) {
        try {
            $r = $ps.EndInvoke($async)
            return [bool]$r[0]
        }
        finally {
            try { $ps.Dispose() } catch {}
            try { $rs.Close() } catch {}
        }
    }
    return $false
}

function Test-SourceAccessibleAvecCache([string]$chemin) {
    $cle = $chemin.ToLowerInvariant()
    $maintenant = [DateTime]::UtcNow
    $entree = $script:AccessCache[$cle]
    if ($entree -and $entree.Expire -gt $maintenant) { return $entree.Ok }
    $ok = Test-CheminAccessible $chemin
    $script:AccessCache[$cle] = [pscustomobject]@{ Ok = $ok; Expire = $maintenant.AddMilliseconds($script:AccessCacheDureeMs) }
    return $ok
}

$script:VillesFile = Join-Path $script:ConfigDir "Villes.json"
$script:VillesConfig = @()

function Load-VillesConfig {
    $script:VillesConfig = @()
    try {
        if (-not (Test-Path -LiteralPath $script:VillesFile)) { New-VillesConfigVide; return }
        $raw = Get-Content -LiteralPath $script:VillesFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $script:VillesConfig = @(@($raw.Villes) | ForEach-Object { Format-SourceChemin ("$_" -replace '/', '\') } | Where-Object { $_ })
    } catch { Write-Log "Villes.json illisible : $_"; $script:VillesConfig = @() }
}

function New-VillesConfigVide {
    [IO.File]::WriteAllText($script:VillesFile, "{`n  `"Villes`": [`n  ]`n}`n", [Text.UTF8Encoding]::new($false))
}

function Get-VillesRootsActifs {
    @(foreach ($c in $script:VillesConfig) {
        if (Test-SourceAccessibleAvecCache $c) { [pscustomobject]@{ Source = $c; Racine = $c; EstDirect = $true } }
    })
}

function Test-DossierAvecPostesDirects([string]$chemin) {
    if (Get-ChildItem -LiteralPath $chemin -File -Filter '*.cfg' -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -match '^[0-9a-fA-F]{12}$' } | Select-Object -First 1) { return $true }
    if (@(Get-ExtRoots $chemin).Count -eq 0) { return $false }
    return -not (Get-ChildItem -LiteralPath $chemin -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -inotin @('extensions', 'polycom', 'modeles') } | Select-Object -First 1)
}

function Get-VilleDossierMap {
    $map = @{}
    foreach ($root in (Get-VillesRootsActifs)) {
        $nomVille = Split-Path -Leaf $root.Racine
        if (-not $map.ContainsKey($nomVille)) { $map[$nomVille] = $root.Racine }
    }
    $map
}

function Get-Villes { @((Get-VilleDossierMap).Keys | Sort-Object) }

function Format-VilleEtab([string]$ville, [string]$etab) { if ($etab) { "$ville / $etab" } else { $ville } }

function Format-VilleEtabIp([string]$ville, [string]$etab) {
    $ip = Get-PbxIp $ville $etab
    if ($ip) { "$(Format-VilleEtab $ville $etab)  [PBX $ip]" } else { Format-VilleEtab $ville $etab }
}

function Get-Etabs([string]$v) {
    $map = Get-VilleDossierMap
    if (-not $map.ContainsKey($v)) { return @() }
    $d = $map[$v]
    if (-not (Test-Path $d)) { return @() }
    if (Test-DossierAvecPostesDirects $d) { return @('') }
    @(Get-ChildItem $d -Directory | Where-Object { Test-EstEtab $_.FullName } | Select -Expand Name)
}

function Get-ExtRoots([string]$etabPath) {
    @('extensions', 'Polycom' | ForEach-Object { Join-Path $etabPath $_ } | Where-Object { Test-Path -LiteralPath $_ })
}

function Get-ExtRoot([string]$etabPath) {
    $r = @(Get-ExtRoots $etabPath)
    if ($r.Count) { $r[0] } else { Join-Path $etabPath 'extensions' }
}

function Get-ExtDirPoste([string]$etabPath, [string]$nomRacine, [string]$user) {
    $voulu = Join-Path (Join-Path $etabPath $nomRacine) "x$user"
    if (Test-Path -LiteralPath $voulu) { return $voulu }
    $autre = @(Get-ExtRoots $etabPath | ForEach-Object { Join-Path $_ "x$user" } | Where-Object { Test-Path -LiteralPath $_ })
    if ($autre.Count) { $autre[0] } else { $voulu }
}

function Test-EstEtab([string]$chemin) {
    if ((@(Get-ExtRoots $chemin).Count -gt 0) -or (Test-Path -LiteralPath (Join-Path $chemin 'modeles'))) { return $true }
    return [bool](Get-ChildItem -LiteralPath $chemin -File -Filter '*.cfg' -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -match '^[0-9a-fA-F]{12}$' } | Select-Object -First 1)
}

function Get-EtabPath([string]$v, [string]$e) {
    $map = Get-VilleDossierMap
    $ville = if ($map.ContainsKey($v)) { $map[$v] } else { Join-Path (Join-Path $Base 'MRC') $v }
    if (($e -eq '' -or $e -eq $v) -and (Test-DossierAvecPostesDirects $ville)) { return $ville }
    Join-Path $ville $e
}

function Get-VilleEtabFromPath([string]$etabPath) {
    $chemin = $etabPath.TrimEnd('\')
    $map = Get-VilleDossierMap
    foreach ($nom in $map.Keys) {
        if ($map[$nom].TrimEnd('\') -ieq $chemin) { return [pscustomobject]@{ Etablissement = ''; Ville = $nom } }
    }
    [pscustomobject]@{ Etablissement = (Split-Path -Leaf $etabPath); Ville = (Split-Path -Leaf (Split-Path -Parent $etabPath)) }
}

function Get-Postes([string]$etabPath) {
    $res = @(); if (-not (Test-Path $etabPath)) { return $res }
    $userByMac = @{}; $extDirByMac = @{}
    foreach ($extRoot in (Get-ExtRoots $etabPath)) {
        foreach ($f in [System.IO.Directory]::EnumerateFiles($extRoot, '*-basic.cfg', 'AllDirectories')) {
            $mac = ([IO.Path]::GetFileName($f) -replace '-basic\.cfg$', '').ToLower(); $dirPath = [IO.Path]::GetDirectoryName($f)
            if ([IO.Path]::GetFileName($dirPath) -match '^x(\d+)$') { $userByMac[$mac] = $Matches[1]; $extDirByMac[$mac] = $dirPath }
        }
    }
    foreach ($f in [System.IO.Directory]::EnumerateFiles($etabPath, '*.cfg')) {
        $mac = [IO.Path]::GetFileNameWithoutExtension($f).ToLower(); if ($mac -notmatch '^[0-9a-f]{12}$') { continue }
        $isPoly = $userByMac.ContainsKey($mac)
        $web = Join-Path $etabPath "$mac-web.cfg"
        $isWeb = (-not $isPoly) -and (Test-Path -LiteralPath $web)
        $extDir = $(if ($isPoly) { $extDirByMac[$mac] } else { $null })
        $ff = $(if ($isPoly) { Join-Path $extDir "$mac-basic.cfg" } elseif ($isWeb) { $web } else { $f })
        $res += [pscustomobject]@{ Mac = $mac; Brand = $(if ($isPoly -or $isWeb) { 'Polycom' } else { '?' }); User = $(if ($isPoly) { $userByMac[$mac] } else { '' }); Pass = ''; Srv1 = ''; Master = $f; ExtDir = $extDir; FieldFile = $ff; Def = $(if ($isPoly -or $isWeb) { $script:Brands['Polycom'] } else { $null }) }
    }
    $res
}

function Resolve-Poste([object]$p, [string]$etabPath) {
    $txt = Read-Text $p.Master; $brand = Detect-Brand $txt; if (-not $brand) { throw "Marque non reconnue pour $($p.Mac)." }
    $def = $script:Brands[$brand]; $extDir = $null; $fieldFile = $p.Master; $user = $p.User
    if ($def.Folder) {
        if ($txt -match '(extensions|Polycom)/x(\d+)/') { $u = $Matches[2]; $user = $u; $extDir = Get-ExtDirPoste $etabPath $Matches[1] $u; $fieldFile = Join-Path $extDir "$($p.Mac)-basic.cfg" }
        else {
            $web = Join-Path $etabPath "$($p.Mac)-web.cfg"
            if (Test-Path -LiteralPath $web) { $fieldFile = $web; $user = "$(Get-Field (Read-Text $web) $def.UserGet $def.Style)" }
        }
    }
    $p.Brand = $brand; $p.Def = $def; $p.ExtDir = $extDir; $p.FieldFile = $fieldFile; $p.User = $user; $p
}

function Find-Poste([string]$etabPath, [string]$query) {
    if (-not (Test-Path $etabPath)) { throw "Établissement introuvable." }
    $q = "$query".Trim(); if (-not $q) { throw "Entre un n° de poste ou une MAC." }
    $macNorm = Normalize-Mac $q
    if ($macNorm -match '^[0-9a-f]{12}$') {
        $master = Join-Path $etabPath "$macNorm.cfg"
        if (-not (Test-Path $master)) { throw "Aucun poste avec la MAC $macNorm dans cet établissement." }
        $p = [pscustomobject]@{ Mac = $macNorm; Brand = ''; User = ''; Pass = ''; Srv1 = ''; Master = $master; ExtDir = $null; FieldFile = $master; Def = $null }
        return (Resolve-Poste $p $etabPath)
    }
    if ($q -notmatch '^\d+$') { throw "Entrée invalide : tape une MAC (12 caractères hex) ou un n° de poste (chiffres)." }
    $extDir = @(Get-ExtRoots $etabPath | ForEach-Object { Join-Path $_ "x$q" } | Where-Object { Test-Path -LiteralPath $_ })[0]
    if ($extDir) {
        $basic = Get-ChildItem $extDir -File -Filter '*-basic.cfg' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($basic) {
            $mac = ($basic.Name -replace '-basic\.cfg$', '').ToLower()
            $master = Join-Path $etabPath "$mac.cfg"
            if (Test-Path $master) {
                $p = [pscustomobject]@{ Mac = $mac; Brand = ''; User = $q; Pass = ''; Srv1 = ''; Master = $master; ExtDir = $null; FieldFile = $master; Def = $null }
                return (Resolve-Poste $p $etabPath)
            }
        }
    }
    if ($script:PosteIndex.ContainsKey($q)) {
        $entree = $script:PosteIndex[$q]
        $master = Join-Path $etabPath "$($entree.Mac).cfg"
        if (Test-Path $master) {
            $p = [pscustomobject]@{ Mac = $entree.Mac; Brand = ''; User = $q; Pass = ''; Srv1 = ''; Master = $master; ExtDir = $null; FieldFile = $master; Def = $null }
            return (Resolve-Poste $p $etabPath)
        }
    }
    $popup = Show-CancelPopup "Recherche en cours" "Recherche du poste $q...`r`n(peut prendre un moment sur un gros établissement)"
    try {
        $i = 0
        foreach ($f in [System.IO.Directory]::EnumerateFiles($etabPath, '*.cfg')) {
            $i++
            if ($i % 5 -eq 0) {
                [System.Windows.Forms.Application]::DoEvents()
                if ($popup.State.Cancelled) { return $null }
            }
            $mac = [IO.Path]::GetFileNameWithoutExtension($f).ToLower(); if ($mac -notmatch '^[0-9a-f]{12}$') { continue }
            try { $txt = Read-Text $f } catch { continue }
            $b = Detect-Brand $txt; if (-not $b -or $b -eq 'Polycom') { continue }
            $def = $script:Brands[$b]; $u = Get-Field $txt $def.UserGet $def.Style
            if ("$u" -eq $q) { return [pscustomobject]@{ Mac = $mac; Brand = $b; User = $u; Pass = ''; Srv1 = ''; Master = $f; ExtDir = $null; FieldFile = $f; Def = $def } }
        }
    } finally {
        Close-CancelPopup $popup
    }
    throw "Aucun poste n° $q trouvé dans cet établissement."
}

$script:ModelesDir = "\\10.220.32.4\tftp\modeles"
function Get-Template([string]$nom) { $p = Join-Path $script:ModelesDir $nom; if (-not (Test-Path $p)) { throw "Modèle introuvable : $p" }; Read-Text $p }

function Get-PosteTemplateTexts([hashtable]$def, [string]$User, [string]$Pass, [string]$Srv1, [string]$Srv2) {
    $map = @{ 'NNNNN' = $User; 'PPPPP' = $Pass; 'AAAAA' = $Srv1; 'BBBBB' = $Srv2 }; $ev = { param($m) $map[$m.Value] }; $rx = 'NNNNN|PPPPP|AAAAA|BBBBB'
    if ($def.Folder) {
        [pscustomobject]@{
            Master = [regex]::Replace((Get-Template $def.Template[0]), 'NNNNN', $ev)
            Basic  = [regex]::Replace((Get-Template $def.Template[1]), $rx, $ev)
        }
    } else {
        [pscustomobject]@{ Master = [regex]::Replace((Get-Template $def.Template[0]), $rx, $ev); Basic = $null }
    }
}

function Get-OldMacFiles([string]$EtabPath, [string]$Mac) {
    $found = @()
    foreach ($extRoot in (Get-ExtRoots $EtabPath)) {
        foreach ($d in @(Get-ChildItem -LiteralPath $extRoot -Directory -Filter 'x*' -ErrorAction SilentlyContinue)) {
            $found += @(Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$Mac-basic*.cfg" } | ForEach-Object { $_.FullName })
        }
    }
    return $found
}

function Remove-OldMacFiles([string]$EtabPath, [string]$Mac) {
    $removed = @()
    foreach ($extRoot in (Get-ExtRoots $EtabPath)) {
        foreach ($d in @(Get-ChildItem -LiteralPath $extRoot -Directory -Filter 'x*' -ErrorAction SilentlyContinue)) {
            foreach ($fi in @(Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$Mac-basic*.cfg" })) {
                Remove-Item -LiteralPath $fi.FullName -Force; $removed += $fi.FullName
            }
            if (-not (Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) { Remove-Item -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue }
        }
    }
    return $removed
}

function Get-MacDansDossierPoste([string]$EtabPath, [string]$User, [string]$NewMac) {
    $new = Normalize-Mac $NewMac
    foreach ($extRoot in (Get-ExtRoots $EtabPath)) {
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $extRoot "x$User") -File -ErrorAction SilentlyContinue)) {
            if ($f.Name -match '^([0-9a-fA-F]{12})-basic' -and $Matches[1].ToLower() -ne $new) { return $Matches[1].ToLower() }
        }
    }
    return $null
}

function Get-AncienPosteMac([string]$EtabPath, [string]$User, [string]$NewMac) {
    $u = "$User".Trim(); if (-not $u) { return $null }
    if ($script:PosteIndex.ContainsKey($u)) {
        $e = $script:PosteIndex[$u]; $new = Normalize-Mac $NewMac
        if ($e.Mac -and $e.Mac -ne $new) {
            $ve = Get-VilleEtabFromPath $EtabPath
            if ("$($e.Ville)" -ieq "$($ve.Ville)" -and "$($e.Etablissement)" -ieq "$($ve.Etablissement)") { return $e.Mac }
        }
    }
    return Get-MacDansDossierPoste $EtabPath $u $NewMac
}

function Get-AncienPosteFiles([string]$EtabPath, [string]$OldMac) {
    $f = @(Get-ChildItem -LiteralPath $EtabPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "^$OldMac(_OLD\d*)?\.cfg$" } | ForEach-Object { $_.FullName })
    $f + @(Get-OldMacFiles $EtabPath $OldMac)
}

function Remove-AncienPoste([string]$EtabPath, [string]$OldMac) {
    foreach ($p in @(Get-ChildItem -LiteralPath $EtabPath -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "^$OldMac(_OLD\d*)?\.cfg$" })) { Remove-Item -LiteralPath $p.FullName -Force }
    Remove-OldMacFiles $EtabPath $OldMac | Out-Null
    Remove-MacIndexEntry $OldMac $false
}

function New-PosteCore {
    param([Parameter(Mandatory)][string]$EtabPath, [Parameter(Mandatory)][string]$Brand, [Parameter(Mandatory)][string]$Mac, [Parameter(Mandatory)][string]$User, [string]$Pass = "", [string]$Srv1 = "", [string]$Srv2 = "", [string]$ExtraMaster = "", [string]$ExtraBasic = "")
    $Mac = Normalize-Mac $Mac; if (-not (Test-Mac $Mac)) { throw "MAC invalide : '$Mac'." }; if (-not (Test-User $User)) { throw "Numéro de poste invalide : '$User'." }
    $def = $script:Brands[$Brand]; if (-not $def) { throw "Marque inconnue : $Brand" }
    if (-not (Test-Path $EtabPath)) { New-Item -ItemType Directory -Path $EtabPath -Force | Out-Null }
    $master = Join-Path $EtabPath "$Mac.cfg"; $arch = @()
    $texts = Get-PosteTemplateTexts $def $User $Pass $Srv1 $Srv2
    if ($def.Folder) {
        $masterTxt = $texts.Master; $basicTxt = $texts.Basic
        if ($ExtraMaster) { $masterTxt = $masterTxt.TrimEnd() + "`r`n" + $ExtraMaster }
        if ($ExtraBasic) { $basicTxt = $basicTxt.TrimEnd() + "`r`n" + $ExtraBasic }
        $racineExt = Get-ExtRoot $EtabPath; $nomRacine = Split-Path -Leaf $racineExt
        if ($nomRacine -ne 'extensions') { $masterTxt = $masterTxt -replace 'extensions/', "$nomRacine/" }
        $extDir = Join-Path $racineExt "x$User"; $basic = Join-Path $extDir "$Mac-basic.cfg"
        Remove-OldMacFiles $EtabPath $Mac | Out-Null
        New-Item -ItemType Directory -Path $extDir -Force | Out-Null
        Write-Text $master $masterTxt; Write-Text $basic $basicTxt
        return [pscustomobject]@{ Mac = $Mac; Files = @($master, $basic); Archived = $arch }
    } else {
        $txt = $texts.Master
        if ($ExtraMaster) { $txt = $txt.TrimEnd() + "`r`n" + $ExtraMaster }
        Remove-OldMacFiles $EtabPath $Mac | Out-Null
        Write-Text $master $txt; return [pscustomobject]@{ Mac = $Mac; Files = @($master); Archived = $arch }
    }
}

function Set-PosteCore {
    param([Parameter(Mandatory)][string]$EtabPath, [Parameter(Mandatory)][object]$Poste, [string]$NewMac = "", [string]$NewUser = "", [string]$RawText = "", [string]$MasterText = "")
    $def = $Poste.Def; $style = $def.Style; $changes = @()
    if ($NewUser -and -not (Test-User $NewUser)) { throw "Numéro de poste invalide : '$NewUser'." }
    if ($MasterText -and $def.Folder -and $Poste.Master -and $Poste.Master -ne $Poste.FieldFile) {
        if (-not (Test-Path $Poste.Master)) { throw "Fichier maître introuvable : $($Poste.Master)" }
        $oldMaster = Read-Text $Poste.Master
        if ($MasterText -ne $oldMaster) {
            Backup-File $Poste.Master
            Write-Text $Poste.Master $MasterText
            $changes += "contenu du fichier maître modifié"
        }
    }
    if ($RawText) {
        if (-not (Test-Path $Poste.FieldFile)) { throw "Fichier SIP introuvable : $($Poste.FieldFile)" }
        $old = Read-Text $Poste.FieldFile
        if ($RawText -ne $old) {
            Backup-File $Poste.FieldFile
            Write-Text $Poste.FieldFile $RawText
            $changes += "contenu du fichier SIP modifié"
        }
    }
    if ($NewUser -and $NewUser -ne $Poste.User) { $changes += "n° poste -> $NewUser" }
    if ($def.Folder -and $Poste.ExtDir -and $NewUser -and $NewUser -ne $Poste.User) {
        $racineExt = Split-Path -Parent $Poste.ExtDir
        $newExtDir = Join-Path $racineExt "x$NewUser"; if (Test-Path $newExtDir) { throw "Le dossier $(Split-Path -Leaf $racineExt)\x$NewUser existe déjà." }
        Rename-Item $Poste.ExtDir "x$NewUser"; $m = Read-Text $Poste.Master; Backup-File $Poste.Master
        $m = $m -replace ('(?<d>extensions|Polycom)/x' + [regex]::Escape($Poste.User) + '(?=[/"])'), ('${d}/x' + $NewUser); Write-Text $Poste.Master $m
        $Poste.ExtDir = $newExtDir; $Poste.FieldFile = Join-Path $newExtDir "$($Poste.Mac)-basic.cfg"; $changes += "dossier -> x$NewUser"
    }
    if ($NewMac) {
        $NewMac = Normalize-Mac $NewMac; if (-not (Test-Mac $NewMac)) { throw "Nouvelle MAC invalide : '$NewMac'." }
        if ($NewMac -ne $Poste.Mac) {
            if (Test-Path (Join-Path $EtabPath "$NewMac.cfg")) { throw "Un poste $NewMac existe déjà." }
            Get-ChildItem $EtabPath -File | Where-Object { $_.Name -like "$($Poste.Mac)*" } | ForEach-Object { $nn = $_.Name -replace [regex]::Escape($Poste.Mac), $NewMac; Rename-Item $_.FullName $nn; $changes += "$($_.Name) -> $nn" }
            if ($def.Folder -and $Poste.ExtDir -and (Test-Path $Poste.ExtDir)) { Get-ChildItem $Poste.ExtDir -File | Where-Object { $_.Name -like "$($Poste.Mac)*" } | ForEach-Object { $nn = $_.Name -replace [regex]::Escape($Poste.Mac), $NewMac; Rename-Item $_.FullName $nn; $changes += "$($_.Name) -> $nn" } }
        }
    }
    [pscustomobject]@{ Mac = $(if ($NewMac) { $NewMac } else { $Poste.Mac }); Changes = $changes }
}

function Remove-PosteCore([object]$Poste) {
    $removed = @()
    if (Test-Path $Poste.Master) { Remove-Item -LiteralPath $Poste.Master -Force; $removed += $Poste.Master }
    if ($Poste.Def -and $Poste.Def.Folder -and $Poste.ExtDir -and (Test-Path $Poste.ExtDir)) {
        Get-ChildItem $Poste.ExtDir -File | Where-Object { $_.Name -like "$($Poste.Mac)*" } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; $removed += $_.FullName }
        if (-not (Get-ChildItem $Poste.ExtDir -Force)) { Remove-Item -LiteralPath $Poste.ExtDir -Force }
    }
    $removed
}

function Norm-Brand([string]$b) { switch -Regex ($b.ToLower()) { 'poly' { 'Polycom' } 'yea' { 'Yealink' } 'fly' { 'FlyingVoice' } default { $b } } }

function Get-CurPath { if ($script:cbV.SelectedItem -and $script:cbE.SelectedIndex -ge 0) { return (Get-EtabPath $script:cbV.SelectedItem $script:cbE.SelectedItem) }; return $null }

function Load-Villes { $sel = $script:cbV.SelectedItem; $script:cbV.Items.Clear(); foreach ($v in (Get-Villes)) { $script:cbV.Items.Add($v) | Out-Null }; if ($sel -and $script:cbV.Items.Contains($sel)) { $script:cbV.SelectedItem = $sel } }

function Refresh-SourcesApresChangement {
    Save-Sources
    Save-Prefs
    if ($script:cbV) { Load-Villes }
    Update-QSearchAvailability
}

function Get-VillesConfigListe { return @($script:VillesConfig) }

function Save-VillesConfig {
    $json = [ordered]@{ Villes = @($script:VillesConfig) } | ConvertTo-Json
    [IO.File]::WriteAllText($script:VillesFile, $json, [Text.UTF8Encoding]::new($false))
}

function Add-Ville([string]$chemin) {
    $c = Format-SourceChemin $chemin
    if (-not $c) { return $false }
    if (@($script:VillesConfig | Where-Object { $_ -ieq $c }).Count -gt 0) { return $false }
    $script:VillesConfig = @($script:VillesConfig) + $c
    Save-VillesConfig
    return $true
}

function Remove-Ville([string]$chemin) {
    $script:VillesConfig = @($script:VillesConfig | Where-Object { $_ -ine $chemin })
    Save-VillesConfig
    $nom = Split-Path -Leaf $chemin.TrimEnd('\')
    if (@($script:VillesConfig | Where-Object { (Split-Path -Leaf $_.TrimEnd('\')) -ieq $nom }).Count) { return }
    $touche = $false
    foreach ($k in @($script:MacIndex.Keys)) { if ($script:MacIndex[$k].Ville -ieq $nom) { $script:MacIndex.Remove($k); $touche = $true } }
    foreach ($k in @($script:PosteIndex.Keys)) { if ($script:PosteIndex[$k].Ville -ieq $nom) { $script:PosteIndex.Remove($k); $touche = $true } }
    if ($touche) { Save-PosteIndex }
}

function Invoke-SourcesDialog([System.Windows.Forms.Form]$Owner) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Villes (Villes.json)"; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterParent'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }; $f.BackColor = $P.FormBg
    $f.ClientSize = New-Object System.Drawing.Size(560, 320)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Liste des villes affichées dans l'onglet Poste (contenu de Villes.json).`nChaque entrée est le dossier complet d'une ville -- ex. \\10.220.32.4\tftp\MRC\Rimouski."
    $lbl.Left = 12; $lbl.Top = 10; $lbl.Width = 536; $lbl.Height = 34; $lbl.ForeColor = $P.Text

    $lb = New-Object System.Windows.Forms.ListBox
    $lb.Left = 12; $lb.Top = 48; $lb.Width = 536; $lb.Height = 176; $lb.Anchor = 'Top,Bottom,Left,Right'
    $lb.BackColor = $P.Input; $lb.ForeColor = $P.Text; $lb.BorderStyle = 'FixedSingle'; $lb.HorizontalScrollbar = $true
    $remplirListe = {
        $lb.Items.Clear()
        foreach ($v in (Get-VillesConfigListe | Sort-Object)) { [void]$lb.Items.Add($v) }
    }.GetNewClosure()
    & $remplirListe

    $lblResume = New-Object System.Windows.Forms.Label
    $lblResume.Left = 12; $lblResume.Top = 230; $lblResume.Width = 536; $lblResume.Height = 20; $lblResume.Anchor = 'Bottom,Left,Right'; $lblResume.ForeColor = $P.Muted
    $majResume = { $lblResume.Text = "$(@(Get-VillesConfigListe).Count) ville(s) dans la liste." }.GetNewClosure()
    & $majResume

    $btnAjouter = New-Object System.Windows.Forms.Button; $btnAjouter.Text = "➕ Ajouter..."; $btnAjouter.Left = 12; $btnAjouter.Top = 256; $btnAjouter.Width = 120; $btnAjouter.Height = 28; $btnAjouter.Anchor = 'Bottom,Left'
    $btnAjouter.Add_Click({
        $dossier = Select-DossierModerne "Choisis le dossier d'une ville (contient les dossiers d'établissements, ou directement les postes)." $null
        if (-not $dossier) { return }
        if (Add-Ville $dossier) { & $remplirListe; & $majResume; Refresh-SourcesApresChangement }
        else { Msg "Cette ville est déjà dans la liste." "Ajouter une ville" 'Information' }
    }.GetNewClosure())
    $btnRetirer = New-Object System.Windows.Forms.Button; $btnRetirer.Text = "🗑 Retirer"; $btnRetirer.Left = 138; $btnRetirer.Top = 256; $btnRetirer.Width = 110; $btnRetirer.Height = 28; $btnRetirer.Anchor = 'Bottom,Left'
    $btnRetirer.Add_Click({
        if ($lb.SelectedIndex -lt 0) { return }
        $chemin = $lb.Items[$lb.SelectedIndex]
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Retirer cette ville de la liste ?`r`n$chemin`r`n`r`n(les fichiers réseau ne sont pas touchés ; les postes de cette ville sont retirés de l'index)", "Retirer une ville", 'YesNo', 'Warning')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Remove-Ville $chemin
        & $remplirListe; & $majResume; Refresh-SourcesApresChangement
    }.GetNewClosure())
    $btnFermer = New-Object System.Windows.Forms.Button; $btnFermer.Text = "✖ Fermer"; $btnFermer.DialogResult = 'OK'; $btnFermer.Left = 448; $btnFermer.Top = 256; $btnFermer.Width = 100; $btnFermer.Height = 28; $btnFermer.Anchor = 'Bottom,Right'
    foreach ($b in @($btnAjouter, $btnRetirer, $btnFermer)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }

    $f.Controls.AddRange(@($lbl, $lb, $lblResume, $btnAjouter, $btnRetirer, $btnFermer))
    $f.AcceptButton = $btnFermer; $f.CancelButton = $btnFermer
    [void]$f.ShowDialog($Owner)
    & $majResume
}

function Select-DossierModerne([string]$titre, [string]$initial) {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = $titre
    $dlg.CheckFileExists = $false; $dlg.CheckPathExists = $true; $dlg.ValidateNames = $false; $dlg.Multiselect = $false
    $dlg.FileName = "Sélectionner ce dossier"
    $dlg.Filter = "Dossiers|*.dossier"
    if ($initial -and (Test-Path $initial)) { $dlg.InitialDirectory = $initial }
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    return [IO.Path]::GetDirectoryName($dlg.FileName)
}

function Export-Fichiers([string[]]$fichiers, [string]$titre) {
    $existants = @($fichiers | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
    if ($existants.Count -eq 0) { Msg "Rien à exporter." $titre 'Warning'; return }
    $dossier = Select-DossierModerne "Choisis le dossier de destination." $null
    if (-not $dossier) { return }
    $collisions = @($existants | Where-Object { Test-Path -LiteralPath (Join-Path $dossier ([IO.Path]::GetFileName($_))) })
    if ($collisions.Count -gt 0) {
        $noms = ($collisions | ForEach-Object { [IO.Path]::GetFileName($_) }) -join "`r`n"
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Ces fichiers existent déjà dans le dossier choisi et seront ÉCRASÉS :`r`n$noms`r`n`r`nContinuer ?", $titre, 'YesNo', 'Warning', 'Button2')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    $copies = @()
    foreach ($src in $existants) {
        try {
            $dest = Join-Path $dossier ([IO.Path]::GetFileName($src))
            Copy-Item -LiteralPath $src -Destination $dest -Force
            $copies += [IO.Path]::GetFileName($dest)
        } catch {}
    }
    if ($copies.Count -eq 0) { Msg "Échec de l'export -- aucun fichier copié." $titre 'Error'; return }
    Msg "Exporté vers :`r`n$dossier`r`n`r`n$($copies -join "`r`n")" $titre 'Information'
}

function Set-FieldsEnabled([bool]$on) {
    foreach ($c in @($script:fMac, $script:fUser, $script:fPass, $script:fSrv1, $script:tbRaw, $script:tbMaster, $script:btnSave)) { if ($c) { $c.Enabled = $on } }
    if ($script:cbPv) {
        $plat = ($script:cbPe.Items.Count -eq 1 -and "$($script:cbPe.Items[0])" -eq '')
        $script:cbPv.Enabled = $on; $script:cbPe.Enabled = ($on -and -not $plat)
        if (-not $on) { $script:destGuard = $true; $script:cbPv.Items.Clear(); $script:cbPe.Items.Clear(); $script:destGuard = $false }
    }
    if (-not $on) { Update-BtnReboot $false }
}

function Set-PosteDestination([string]$ville, [string]$etab) {
    $script:destGuard = $true
    try {
        $script:cbPv.Items.Clear(); foreach ($v in (Get-Villes)) { [void]$script:cbPv.Items.Add($v) }
        $script:cbPv.SelectedIndex = $script:cbPv.Items.IndexOf($ville)
        $script:cbPe.Items.Clear(); foreach ($e in @(Get-Etabs $ville)) { [void]$script:cbPe.Items.Add($e) }
        $script:cbPe.SelectedIndex = $script:cbPe.Items.IndexOf($etab)
    } finally { $script:destGuard = $false }
}

function On-PosteVilleChanged {
    if ($script:destGuard) { return }
    $script:destGuard = $true
    try {
        $script:cbPe.Items.Clear(); foreach ($e in @(Get-Etabs "$($script:cbPv.SelectedItem)")) { [void]$script:cbPe.Items.Add($e) }
        $plat = ($script:cbPe.Items.Count -eq 1 -and "$($script:cbPe.Items[0])" -eq '')
        $script:cbPe.SelectedIndex = if ($plat) { 0 } else { -1 }
        $script:cbPe.Enabled = -not $plat
    } finally { $script:destGuard = $false }
}

# (ville, établissement) choisis dans le groupe Poste s'ils diffèrent de l'emplacement actuel, sinon $null ; lève une erreur si incomplet.
function Get-DestinationChoisie {
    if (-not $script:curPoste -or -not $script:cbPv) { return $null }
    $ve = Get-VilleEtabFromPath $script:curEtabPath
    $v = "$($script:cbPv.SelectedItem)"; $e = "$($script:cbPe.SelectedItem)"
    if ($v -eq $ve.Ville -and $e -eq $ve.Etablissement) { return $null }
    $plat = ($script:cbPe.Items.Count -eq 1 -and "$($script:cbPe.Items[0])" -eq '')
    if (-not $v -or ($e -eq '' -and -not $plat)) { throw "Choisis l'établissement de destination (ou remets l'emplacement d'origine)." }
    [pscustomobject]@{ Ville = $v; Etablissement = $e }
}

# Copie les fichiers du poste dans l'établissement $dst puis supprime ceux de $src (historique conservé).
function Move-PosteCore([object]$p, [string]$src, [string]$dst) {
    if ($src.TrimEnd('\') -ieq $dst.TrimEnd('\')) { throw "Le poste est déjà dans cet établissement." }
    if (-not (Test-Path -LiteralPath $dst -PathType Container)) { throw "Établissement de destination introuvable." }
    $mac = [regex]::Escape($p.Mac)
    $plan = @(Get-ChildItem -LiteralPath $src -File | Where-Object { $_.Name -match "^$mac(-web)?\.cfg$" } | ForEach-Object { [pscustomobject]@{ Source = $_.FullName; Cible = (Join-Path $dst $_.Name) } })
    $racineDst = Get-ExtRoot $dst
    if ($p.Def.Folder -and $p.ExtDir) {
        $dossierDst = Join-Path $racineDst "x$($p.User)"
        if (@(Get-ChildItem -LiteralPath $dossierDst -File -ErrorAction SilentlyContinue).Count) { throw "Le dossier $(Split-Path -Leaf $racineDst)\x$($p.User) existe déjà à destination (un autre poste a ce numéro)." }
        $plan += @(Get-ChildItem -LiteralPath $p.ExtDir -File | Where-Object { $_.Name -like "$($p.Mac)*" } | ForEach-Object { [pscustomobject]@{ Source = $_.FullName; Cible = (Join-Path $dossierDst $_.Name) } })
    }
    $existants = @($plan | Where-Object { Test-Path -LiteralPath $_.Cible } | ForEach-Object { $_.Cible })
    if ($existants.Count) { throw ("Des fichiers existent déjà à destination :`r`n" + ($existants -join "`r`n")) }
    $faits = @()
    try {
        foreach ($f in $plan) {
            [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $f.Cible))
            $nomRacine = Split-Path -Leaf $racineDst
            if ($p.Def.Folder -and $f.Source -ieq $p.Master -and $nomRacine -ine 'extensions') {
                Write-Text $f.Cible ([regex]::Replace((Read-Text $f.Source), '(?i)(extensions|Polycom)/x', ($nomRacine + '/x')))
            } else { Copy-Item -LiteralPath $f.Source -Destination $f.Cible }
            $faits += $f.Cible
        }
    } catch { foreach ($c in $faits) { Remove-Item -LiteralPath $c -Force -ErrorAction SilentlyContinue }; throw }
    foreach ($f in $plan) { Save-Historique $f.Source; Remove-Item -LiteralPath $f.Source -Force }
    if ($p.ExtDir -and (Test-Path -LiteralPath $p.ExtDir) -and -not (Get-ChildItem -LiteralPath $p.ExtDir -Force)) { Remove-Item -LiteralPath $p.ExtDir -Force }
}

# Étiquette qui affiche un résultat (vert = ok, rouge = erreur) puis s'efface seule ; $placer reçoit le texte pour positionner l'étiquette.
function New-MessageTemporaire($label, [scriptblock]$placer) {
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Tag = $label
    $timer.Add_Tick({ param($s, $e) $s.Stop(); $s.Tag.Visible = $false })
    @{ Label = $label; Placer = $placer; Timer = $timer }
}

function Show-MessageTemporaire($m, [string]$texte, [bool]$ok, [int]$duree = 10000) {
    $m.Timer.Stop()
    $l = $m.Label
    $l.Text = $texte
    $l.ForeColor = if ($ok) { [System.Drawing.Color]::FromArgb(26, 127, 55) } else { [System.Drawing.Color]::FromArgb(198, 40, 40) }
    & $m.Placer $texte
    $l.Visible = $true; $l.BringToFront()
    $m.Timer.Interval = $duree; $m.Timer.Start()
}

function Clear-MessageTemporaire($m) { if ($m) { $m.Timer.Stop(); $m.Label.Visible = $false } }

function Get-AncienPosteARedemarrer {
    $p = $script:curPoste
    if (-not $p -or -not $p.Def -or -not $p.Def.Folder) { return $null }
    $macIn = $script:fMac.Text.Trim(); $userIn = $script:fUser.Text.Trim(); $ipIn = $script:fSrv1.Text.Trim(); $ancien = "$($script:curUser)".Trim()
    if (-not ((Test-User $userIn) -and (Test-User $ancien) -and $userIn -ne $ancien -and (Test-PbxIp $ipIn))) { return $null }
    if ($macIn -and (Normalize-Mac $macIn) -ne $p.Mac) { return $null }
    try { if (Get-DestinationChoisie) { return $null } } catch { return $null }
    return $ancien
}

function Update-ChkReboot {
    if (-not $script:chkRebootAncien) { return }
    $a = Get-AncienPosteARedemarrer
    if ($a) { $script:chkRebootAncien.Text = "Redémarrer le téléphone (ancien n° de poste $a) après l'enregistrement"; $script:chkRebootAncien.Visible = $true }
    else { $script:chkRebootAncien.Visible = $false }
}

function Do-Refresh {
    if (-not (Confirm-EnregistrerAvant "rafraîchir" -Poste)) { return }
    Load-PlanNumerotation; Load-PosteIndex; Update-QSearchAvailability
    if (-not $script:curPoste) { Load-Villes; $script:statusLbl.Text = "Villes, plan de numérotation et index des postes rechargés."; return }
    try {
        $np = Find-Poste $script:curEtabPath $script:curPoste.Mac
        if (-not $np) { throw "Poste introuvable à son emplacement." }
        Load-PosteIntoFields $np $script:curEtabPath
        $script:statusLbl.Text = "Poste relu depuis le disque ; plan et index rechargés."
    } catch { Msg "Impossible de relire le poste :`r`n$_" "Rafraîchir" 'Warning' }
}

function Do-Fermer {
    if (-not (Confirm-EnregistrerAvant "fermer" -Poste -Rac)) { return }
    Clear-Fields
    $script:txtSearch.Text = ''
    Clear-Rac
    $script:statusLbl.Text = "Poste et raccourci fermés."
}

function Do-OpenLocation {
    $p = $script:curPoste
    try {
        if ($p -and (Test-Path -LiteralPath $p.Master)) { Start-Process explorer.exe -ArgumentList "/select,`"$($p.Master)`""; return }
        $c = Get-CurPath
        if ($c -and (Test-Path -LiteralPath $c -PathType Container)) { Start-Process explorer.exe -ArgumentList "`"$c`""; return }
    } catch { Msg "Impossible d'ouvrir l'emplacement :`r`n$_" "Ouvrir l'emplacement" 'Error'; return }
    Msg "Charge d'abord un poste, ou choisis un établissement." "Ouvrir l'emplacement" 'Warning'
}

function Do-OpenBasic {
    $p = $script:curPoste
    if ($p -and $p.FieldFile -and $p.FieldFile -ne $p.Master -and (Test-Path -LiteralPath $p.FieldFile)) {
        try { Start-Process explorer.exe -ArgumentList "/select,`"$($p.FieldFile)`"" } catch { Msg "Impossible d'ouvrir l'emplacement :`r`n$_" "Emplacement du basic" 'Error' }
        return
    }
    Msg "Le fichier basic de ce poste est introuvable." "Emplacement du basic" 'Warning'
}

function Clear-Rac {
    $script:RacFichier = $null
    $script:RacTxbMac.Text = ""
    $script:RacGrid.Rows.Clear()
    Set-RacAllColumnsVisible
    Set-RacControlsEnabled $false
    $script:RacUndoStack.Clear()
    Update-RacRowCount
    Set-RacClean
    Set-RacStatus "Raccourci fermé."
}

function Invoke-RacSupprimerFichier {
    $p = $script:curPoste
    $fichier = $script:RacFichier
    if (-not ($fichier -and (Test-Path -LiteralPath $fichier)) -and $p -and $p.ExtDir) { $fichier = Join-Path $p.ExtDir "$($p.Mac)-directory.xml" }
    if (-not ($fichier -and (Test-Path -LiteralPath $fichier))) { Msg "Aucun fichier raccourci ouvert à supprimer." "Supprimer le fichier" 'Warning'; return }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Supprimer le fichier raccourci complet ?`r`n`r`n$fichier`r`n`r`nUne copie est gardée dans l'historique.", "Supprimer le fichier", 'YesNo', 'Warning', 'Button2')
    if ($rep -ne 'Yes') { return }
    try { Save-Historique $fichier; Remove-Item -LiteralPath $fichier -Force } catch { Msg "Suppression impossible :`r`n$_" "Supprimer le fichier" 'Error'; return }
    Write-LogAction "Supprimer raccourci" $fichier
    Clear-Rac
    Set-RacStatus "Fichier supprimé : $([System.IO.Path]::GetFileName($fichier)) (copie dans l'historique)"
}

function Invoke-RacRafraichir {
    if (-not (Confirm-EnregistrerAvant "rafraîchir" -Rac)) { return }
    $p = $script:curPoste
    if ($script:RacFichier -and (Test-Path -LiteralPath $script:RacFichier)) { Open-RacFichier $script:RacFichier }
    elseif ($p -and $p.ExtDir -and (Test-Path -LiteralPath (Join-Path $p.ExtDir "$($p.Mac)-directory.xml"))) { Sync-RacFromPoste $p }
    else { Set-RacStatus "Rien à rafraîchir : aucun fichier ouvert." }
}

function Update-BtnReboot([bool]$visible) {
    Clear-MessageTemporaire $script:msgReboot
    if ($script:btnReboot) { $script:btnReboot.Visible = $visible }
    if ($script:btnOpenBasic) { $script:btnOpenBasic.Visible = $visible }
    Update-ChkReboot
}

function Get-LiveBox { if ($script:curPoste -and $script:curPoste.Def -and $script:curPoste.Def.Folder) { $script:tbRaw } else { $script:tbMaster } }

function Test-PosteModifie {
    $p = $script:curPoste
    if (-not $p) { return $false }
    $macIn = "$($script:fMac.Text)".Trim(); $userIn = "$($script:fUser.Text)".Trim()
    if ($macIn -and (Normalize-Mac $macIn) -ne $p.Mac) { return $true }
    if ($userIn -and $userIn -ne $script:curUser) { return $true }
    if ($script:cbPv -and $script:curEtabPath) { $ve = Get-VilleEtabFromPath $script:curEtabPath; if ("$($script:cbPv.SelectedItem)" -ne $ve.Ville -or "$($script:cbPe.SelectedItem)" -ne $ve.Etablissement) { return $true } }
    $box = Get-LiveBox
    if ($box -and $box.Text -ne $script:curRawText) { return $true }
    return [bool]($p.Def -and $p.Def.Folder -and $script:tbMaster -and $p.Master -ne $p.FieldFile -and $script:tbMaster.Text -ne $script:curMasterText)
}
$script:confirmationFaite = $false

function Confirm-EnregistrerAvant([string]$action, [switch]$Poste, [switch]$Rac) {
    if ($script:confirmationFaite) { return $true }
    $posteMod = $Poste -and (Test-PosteModifie)
    $racMod = $Rac -and [bool]$script:RacModified
    if (-not ($posteMod -or $racMod)) { return $true }
    $quoi = @(); if ($posteMod) { $quoi += "le poste" }; if ($racMod) { $quoi += "le fichier raccourci" }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Des modifications ne sont pas enregistrées ($($quoi -join ' et ')).`r`n`r`nLes enregistrer avant de $action ?", "Modifications non enregistrées", 'YesNoCancel', 'Warning')
    if ($rep -eq [System.Windows.Forms.DialogResult]::Cancel) { return $false }
    if ($rep -eq [System.Windows.Forms.DialogResult]::No) { return $true }
    if ($racMod) { Invoke-RacSauvegarder; if ($script:RacModified) { return $false } }
    if ($posteMod) { Do-Save; if (Test-PosteModifie) { return $false } }
    return $true
}
$script:syncGuard = $false

function Sync-FieldsToBox {
    $box = Get-LiveBox
    if ($script:syncGuard -or -not $script:curPoste -or -not $box) { return }
    $script:syncGuard = $true
    try {
        $def = $script:curPoste.Def; $style = $def.Style; $t = $box.Text
        if ($script:fUser.Text) { foreach ($k in $def.UserKeys) { $t = Set-Field $t $k $script:fUser.Text $style } }
        $t = Set-Field $t $def.PassKey $script:fPass.Text $style
        if ($script:fSrv1.Text) { $t = Set-Field $t $def.SrvKeys[0] $script:fSrv1.Text $style }
        if ($t -ne $box.Text) {
            $pos = $box.SelectionStart
            $box.Text = $t
            $box.SelectionStart = [Math]::Min($pos, $t.Length); $box.SelectionLength = 0
        }
        if ($def.Folder -and $script:tbMaster -and $script:curMasterPathUser -and $script:fUser.Text -and $script:fUser.Text -ne $script:curMasterPathUser) {
            $mt = $script:tbMaster.Text -replace ('(?<d>extensions|Polycom)/x' + [regex]::Escape($script:curMasterPathUser) + '(?=[/"])'), ('${d}/x' + $script:fUser.Text)
            if ($mt -ne $script:tbMaster.Text) { $script:tbMaster.Text = $mt; $script:curMasterPathUser = $script:fUser.Text }
        }
    } finally { $script:syncGuard = $false }
}

function Sync-VersionToMaster {
    if ($script:syncGuard -or -not $script:curPoste -or -not $script:curPoste.Def -or -not $script:curPoste.Def.Folder) { return }
    if (-not $script:tbMaster -or -not $script:cbVersion.Text) { return }
    $nt = Set-PolycomVersion $script:tbMaster.Text $script:cbVersion.Text.Trim()
    if ($nt -ne $script:tbMaster.Text) { $script:tbMaster.Text = $nt }
}

function Sync-CasqueToBox {
    if ($script:syncGuard -or -not $script:curPoste -or -not $script:curPoste.Def -or -not $script:curPoste.Def.Folder) { return }
    $box = Get-LiveBox
    $choix = $script:cbHeadset.SelectedItem
    if (-not $box -or -not $choix) { return }
    $t = Remove-LignesCasque $box.Text
    if ($script:CasquesPolycom.Contains($choix)) { $t = Add-LignesAvantFermeture $t $script:CasquesPolycom[$choix] }
    if ($t -ne $box.Text) {
        $pos = $box.SelectionStart
        $box.Text = $t
        $box.SelectionStart = [Math]::Min($pos, $t.Length); $box.SelectionLength = 0
    }
}

function Sync-BoxToFields {
    $box = Get-LiveBox
    if ($script:syncGuard -or -not $script:curPoste -or -not $box) { return }
    $script:syncGuard = $true
    try {
        $def = $script:curPoste.Def; $style = $def.Style; $t = $box.Text
        $script:fUser.Text = "$(Get-Field $t $def.UserGet $style)"
        $script:fPass.Text = "$(Get-Field $t $def.PassKey $style)"
        $script:fSrv1.Text = "$(Get-Field $t $def.SrvKeys[0] $style)"
    } finally { $script:syncGuard = $false }
}

function Update-RawValidity {
    if (-not $script:lblRawStatus) { return }
    $box = Get-LiveBox
    if (-not $script:curPoste -or -not $box.Text) { $script:lblRawStatus.Text = ""; return }
    $r = Test-PosteConfigText $box.Text $script:curPoste.Def.Style
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    if ($r.Valid) { $script:lblRawStatus.Text = "✓ $($r.Message)"; $script:lblRawStatus.ForeColor = [System.Drawing.Color]::FromArgb(30, 140, 30) }
    else { $script:lblRawStatus.Text = "✗ $($r.Message)"; $script:lblRawStatus.ForeColor = [System.Drawing.Color]::FromArgb(200, 30, 30) }
}

function Clear-Fields {
    $script:curPoste = $null; $script:curEtabPath = $null; $script:curUser = ""; $script:curPass = ""; $script:curSrv1 = ""; $script:curRawText = ""; $script:curMasterText = ""; $script:curMasterPathUser = ""
    $script:syncGuard = $true
    try {
        if ($script:fMac) { $script:fMac.Text = ""; $script:fUser.Text = ""; $script:fPass.Text = ""; $script:fSrv1.Text = "" }
        if ($script:tbRaw) { $script:tbRaw.Text = ""; $script:tbRaw.Enabled = $false }
        if ($script:tbMaster) { $script:tbMaster.Text = ""; $script:tbMaster.ReadOnly = $true }
        if ($script:cbVersion) { $script:cbVersion.Items.Clear(); $script:cbVersion.Text = "" }
        if ($script:cbHeadset) { $script:cbHeadset.SelectedIndex = -1 }
    } finally { $script:syncGuard = $false }
    if ($script:lblBrand) { $script:lblBrand.Text = "Marque : —" }
    Set-IpTelLabel ''
    if ($script:lblVersion) { $script:lblVersion.Visible = $false }
    if ($script:cbVersion) { $script:cbVersion.Visible = $false; $script:cbVersion.Enabled = $false }
    if ($script:lblHeadset) { $script:lblHeadset.Visible = $false }
    if ($script:cbHeadset) { $script:cbHeadset.Visible = $false; $script:cbHeadset.Enabled = $false }
    Set-FieldsEnabled $false
    if ($script:lblCount) { $script:lblCount.Text = "Aucun poste chargé" }
}

function Test-PbxIp([string]$s) { (Test-IPv4 $s) -and ("$s".StartsWith('10.')) }

function Mark-Field($ctrl, [bool]$ok) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    if ($ok) { $ctrl.BackColor = $P.Input; $ctrl.ForeColor = $P.Text }
    else { $ctrl.BackColor = [System.Drawing.Color]::FromArgb(255, 205, 205); $ctrl.ForeColor = [System.Drawing.Color]::FromArgb(120, 0, 0) }
}

# Bouton qui copie le contenu d'un champ dans le presse-papiers.
function New-BoutonCopier($champ, [int]$left, [int]$top) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = "📋"; $b.Left = $left; $b.Top = $top; $b.Width = 26; $b.Height = 25; $b.Font = New-Object System.Drawing.Font("Segoe UI Emoji", 9)
    $b.TabStop = $false
    $script:qsTip.SetToolTip($b, "Copier le contenu du champ")
    $timer = New-Object System.Windows.Forms.Timer; $timer.Interval = 900
    $timer.Add_Tick({ $timer.Stop(); $b.Text = "📋" }.GetNewClosure())
    $b.Add_Click({
        $copie = $true
        if ($champ.Text -ne '') {
            try { [System.Windows.Forms.Clipboard]::SetDataObject($champ.Text, $true, 10, 100) } catch { $copie = $false }
        }
        $b.Text = if ($copie) { "✔" } else { "✖" }; $timer.Stop(); $timer.Start()
    }.GetNewClosure())
    return $b
}
function Validate-MacField { if (-not $script:fMac) { return }; $t = $script:fMac.Text.Trim(); if ($t -eq '') { Mark-Field $script:fMac $true } else { Mark-Field $script:fMac (Test-Mac (Normalize-Mac $t)) } }

function Validate-IpField { if (-not $script:fSrv1) { return }; $t = $script:fSrv1.Text.Trim(); if ($t -eq '') { Mark-Field $script:fSrv1 $true } else { Mark-Field $script:fSrv1 (Test-PbxIp $t) } }

function Validate-UserField { if (-not $script:fUser) { return }; $t = $script:fUser.Text.Trim(); if ($t -eq '') { Mark-Field $script:fUser $true } else { Mark-Field $script:fUser (Test-User $t) } }

function Load-PosteIntoFields([object]$p, [string]$etabPath) {
    $curUser = $p.User; $curPass = ""; $cs1 = ""; $ft = ""
    if (Test-Path $p.FieldFile) {
        $ft = Read-Text $p.FieldFile
        $ru = Get-Field $ft $p.Def.UserGet $p.Def.Style; if ($ru) { $curUser = $ru }
        $curPass = Get-Field $ft $p.Def.PassKey $p.Def.Style
        $cs1 = Get-Field $ft $p.Def.SrvKeys[0] $p.Def.Style
    } else { Msg "Le fichier SIP de ce poste est absent :`r`n$($p.FieldFile)" "Poste" 'Warning' }
    $script:curPoste = $p; $script:curEtabPath = $etabPath
    $veDest = Get-VilleEtabFromPath $etabPath; Set-PosteDestination $veDest.Ville $veDest.Etablissement
    $script:curUser = [string]$curUser; $script:curPass = [string]$curPass; $script:curSrv1 = [string]$cs1; $script:curRawText = $ft
    $script:lblBrand.Text = "Marque : $($p.Brand)"
    $macNorm = Normalize-Mac "$($p.Mac)"
    Set-IpTelLabel $(if ($script:IpTel.ContainsKey($macNorm)) { $script:IpTel[$macNorm] } else { '' })
    $script:syncGuard = $true
    try {
        $script:fMac.Text = $p.Mac; $script:fUser.Text = [string]$curUser; $script:fPass.Text = [string]$curPass; $script:fSrv1.Text = [string]$cs1
        $script:tbRaw.Text = if ($p.Def -and $p.Def.Folder) { $ft } else { "" }
        $script:curMasterText = if (Test-Path $p.Master) { Read-Text $p.Master } else { "" }
        $script:curMasterPathUser = [string]$curUser
        if ($script:tbMaster) { $script:tbMaster.Text = $script:curMasterText }
    } finally { $script:syncGuard = $false }
    Set-FieldsEnabled $true; $script:fMac.Focus()
    $estPolycom = [bool]($p.Def -and $p.Def.Folder)
    Update-BtnReboot $estPolycom
    Update-IpTelephoneDepuisPbx $p
    if ($script:tbRaw) { $script:tbRaw.Enabled = $estPolycom }
    if ($script:lblVersion -and $script:cbVersion) {
        $script:lblVersion.Visible = $estPolycom; $script:cbVersion.Visible = $estPolycom; $script:cbVersion.Enabled = $estPolycom
        if ($estPolycom) {
            $script:syncGuard = $true
            try {
                $script:cbVersion.Items.Clear()
                foreach ($v in (Get-PolycomVersionsDisponibles $etabPath $script:curMasterText)) { $script:cbVersion.Items.Add($v) | Out-Null }
                $script:cbVersion.Text = "$(Get-PolycomVersion $script:curMasterText)"
            } finally { $script:syncGuard = $false }
        }
    }
    if ($script:lblHeadset -and $script:cbHeadset) {
        $script:lblHeadset.Visible = $estPolycom; $script:cbHeadset.Visible = $estPolycom; $script:cbHeadset.Enabled = $estPolycom
        if ($estPolycom) {
            $script:syncGuard = $true
            try { $script:cbHeadset.SelectedItem = Get-CasqueActuel $ft }
            finally { $script:syncGuard = $false }
        }
    }
    if ($script:tbMaster) { $script:tbMaster.ReadOnly = $false }
    $script:statusLbl.Text = "Poste trouvé. Modifie les champs puis Enregistrer."
    if ($script:lblCount) { $script:lblCount.Text = "Poste chargé : n° $curUser — MAC $($p.Mac)" }
    Sync-RacFromPoste $p
}

function Find-PosteFromFile([string]$file) {
    if (-not (Test-Path $file)) { throw "Fichier introuvable." }
    $name = [IO.Path]::GetFileName($file); $dir = [IO.Path]::GetDirectoryName($file)
    if ($name -notmatch '^([0-9a-fA-F]{12})') { throw "Nom de fichier inattendu.`r`nChoisis un fichier <MAC>.cfg ou <MAC>-basic.cfg." }
    $mac = $Matches[1].ToLower(); $etabPath = $dir
    if ([IO.Path]::GetFileName($dir) -match '^x\d+$') {
        $extRoot = [IO.Path]::GetDirectoryName($dir)
        if ([IO.Path]::GetFileName($extRoot) -match '^(extensions|Polycom)$') { $etabPath = [IO.Path]::GetDirectoryName($extRoot) }
    }
    $master = Join-Path $etabPath "$mac.cfg"
    if (-not (Test-Path $master)) { throw "Fichier maître introuvable :`r`n$master" }
    $p = [pscustomobject]@{ Mac = $mac; Brand = ''; User = ''; Pass = ''; Srv1 = ''; Master = $master; ExtDir = $null; FieldFile = $master; Def = $null }
    return @{ Poste = (Resolve-Poste $p $etabPath); EtabPath = $etabPath }
}

function Sync-VilleEtabToPath([string]$etabPath) {
    try {
        $etab = [IO.Path]::GetFileName($etabPath); $ville = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($etabPath))
        if ($script:cbV.Items.Contains($ville)) { $script:suppressEtabEvents = $true; $script:cbV.SelectedItem = $ville; $script:suppressEtabEvents = $false; if ($script:cbE.Items.Contains($etab)) { $script:suppressEtabEvents = $true; $script:cbE.SelectedItem = $etab; $script:suppressEtabEvents = $false } }
    } catch {}
}

function Select-VilleEtab([string]$ville, [string]$etab) {
    $vMatch = @($script:cbV.Items) | Where-Object { $_ -ieq $ville } | Select-Object -First 1
    if (-not $vMatch) { return $false }
    $script:suppressEtabEvents = $true
    $script:cbV.SelectedItem = $vMatch
    $items = @($script:cbE.Items)
    $eMatch = if ($etab) { $items | Where-Object { $_ -ieq $etab } | Select-Object -First 1 } else { $null }
    if ($null -eq $eMatch -and $items.Count -eq 1 -and (-not $etab -or $etab -ieq $ville)) { $eMatch = $items[0] }
    if ($null -ne $eMatch) { $script:cbE.SelectedItem = $eMatch }
    $script:suppressEtabEvents = $false
    return ($null -ne $eMatch)
}

function Position-QuickSearchList {
    $largeur = 420
    $bordDroitLocal = $script:txtQSearch.Left + $script:txtQSearch.Width
    $pt = $script:qsHdrHost.PointToScreen((New-Object System.Drawing.Point($bordDroitLocal, ($script:txtQSearch.Bottom + 2))))
    $pt = $script:lstQSearchParent.PointToClient($pt)
    $gauche = [Math]::Max(8, $pt.X - $largeur)
    $script:lstQSearch.Width = $largeur
    $script:lstQSearch.Location = New-Object System.Drawing.Point($gauche, $pt.Y)
}

function Goto-PosteDepuisIndex([string]$ville, [string]$etab, [string]$recherche) {
    if (-not "$recherche".Trim()) { return }
    if (-not (Confirm-EnregistrerAvant "charger un autre poste" -Poste -Rac)) { return }
    if (-not (Select-VilleEtab $ville $etab)) {
        Msg "« $(Format-VilleEtab $ville $etab) » introuvable dans les sources (déplacé ou supprimé depuis)." "Ouvrir depuis l'index" 'Warning'
        return
    }
    if ($script:tabs -and $script:pageEdit) { $script:tabs.SelectedTab = $script:pageEdit }
    $script:txtSearch.Text = $recherche
    $script:confirmationFaite = $true
    try { Do-Find } finally { $script:confirmationFaite = $false }
}

function Hide-QuickSearchList { $script:lstQSearch.Visible = $false; $script:lstQSearch.Items.Clear() }

function Hide-QuickSearch { Hide-QuickSearchList; $script:txtQSearch.Text = ''; $script:txtQSearch.Visible = $false }

function Toggle-QuickSearch {
    if (-not $script:btnQSearch.Enabled) { return }
    if ($script:txtQSearch.Visible) { Hide-QuickSearch }
    else { $script:txtQSearch.Visible = $true; $script:txtQSearch.Focus(); $script:txtQSearch.SelectAll() }
}

function Find-RealPostesForPrefix([string]$prefix) {
    $out = @()
    if ($prefix.Length -lt 2) { return $out }
    $seenPostes = @{}
    foreach ($n in @($script:PosteIndex.Keys | Where-Object { $_.Contains($prefix) } | Sort-Object { -not $_.StartsWith($prefix) }, { $_ } | Select-Object -First 30)) {
        $e = $script:PosteIndex[$n]
        $out += [pscustomobject]@{ Poste = $n; Ville = $e.Ville; Etablissement = $e.Etablissement }
        $seenPostes[$n] = $true
    }
    if ($out.Count -ge 30) { return $out }
    $villes = @{}
    foreach ($pl in (Find-PlanMatches $prefix)) {
        if (-not $pl.Ville) { continue }
        $vMatch = @($script:cbV.Items) | Where-Object { $_ -ieq $pl.Ville } | Select-Object -First 1
        if ($vMatch) { $villes[$vMatch] = $true }
    }
    foreach ($ville in $villes.Keys) {
        foreach ($etab in (Get-Etabs $ville)) {
            $extDirs = @(Get-ExtRoots (Get-EtabPath $ville $etab))
            foreach ($d in @($extDirs | ForEach-Object { Get-ChildItem $_ -Directory -Filter "x$prefix*" -ErrorAction SilentlyContinue })) {
                $num = $d.Name -replace '^x', ''
                if ($num -match '^\d+$' -and -not $seenPostes.ContainsKey($num)) {
                    $out += [pscustomobject]@{ Poste = $num; Ville = $ville; Etablissement = $etab }
                    $seenPostes[$num] = $true
                    if ($out.Count -ge 30) { return $out }
                }
            }
        }
    }
    return $out
}

function Find-MacMatches([string]$prefix) {
    $p = $prefix.ToLowerInvariant()
    $out = @()
    foreach ($m in @($script:MacIndex.Keys | Where-Object { $_.Contains($p) } | Sort-Object { -not $_.StartsWith($p) }, { $_ } | Select-Object -First 30)) {
        $out += [pscustomobject]@{ Mac = $m; Ville = $script:MacIndex[$m].Ville; Etablissement = $script:MacIndex[$m].Etablissement }
    }
    return $out
}

function Show-QuickSearchNote([string]$texte) {
    $script:lstQSearch.Items.Clear()
    [void]$script:lstQSearch.Items.Add([pscustomobject]@{ Value = $null; Ville = $null; Etablissement = $null; Display = $texte })
    $script:lstQSearch.DisplayMember = 'Display'
    Position-QuickSearchList
    $script:lstQSearch.Visible = $true
}

function Update-QuickSearchList {
    $q = $script:txtQSearch.Text.Trim()
    $script:lstQSearch.Items.Clear()
    if (-not $q -or $q -notmatch '^[0-9a-fA-F]+$') { Hide-QuickSearchList; return }
    if ($q.Length -lt 2) { Show-QuickSearchNote "Tape encore un caractère... (recherche à partir de 2)"; return }
    if ($q.Length -gt 12) { Show-QuickSearchNote "Maximum 12 caractères (longueur d'une MAC)."; return }
    $postes = @()
    if ($q -match '^\d+$') { try { $postes = @(Find-RealPostesForPrefix $q | Sort-Object { -not $_.Poste.StartsWith($q) }, Poste) } catch { $postes = @() } }
    $macs = @()
    try { $macs = @(Find-MacMatches $q | Sort-Object { -not $_.Mac.StartsWith($q.ToLowerInvariant()) }, Mac) } catch { $macs = @() }
    if ($postes.Count -eq 0 -and $macs.Count -eq 0) { Show-QuickSearchNote "Aucune correspondance."; return }
    $avecEntetes = ($postes.Count -gt 0 -and $macs.Count -gt 0)
    if ($postes.Count -gt 0) {
        if ($avecEntetes) { [void]$script:lstQSearch.Items.Add([pscustomobject]@{ Value = $null; Display = "— Postes —" }) }
        foreach ($r in $postes) { [void]$script:lstQSearch.Items.Add([pscustomobject]@{ Value = $r.Poste; Ville = $r.Ville; Etablissement = $r.Etablissement; Display = "$($r.Poste)  ->  $(Format-VilleEtabIp $r.Ville $r.Etablissement)" }) }
    }
    if ($macs.Count -gt 0) {
        if ($avecEntetes) { [void]$script:lstQSearch.Items.Add([pscustomobject]@{ Value = $null; Display = "— MAC —" }) }
        foreach ($m in $macs) { [void]$script:lstQSearch.Items.Add([pscustomobject]@{ Value = $m.Mac; Ville = $m.Ville; Etablissement = $m.Etablissement; Display = "$($m.Mac)  ->  $(Format-VilleEtabIp $m.Ville $m.Etablissement)" }) }
    }
    $script:lstQSearch.DisplayMember = 'Display'
    Position-QuickSearchList
    $script:lstQSearch.Visible = $true
}

function Do-QuickJump {
    $entry = $script:lstQSearch.SelectedItem
    if (-not $entry) { $entry = @($script:lstQSearch.Items | Where-Object { $_.Value }) | Select-Object -First 1 }
    if (-not $entry -or -not $entry.Value) { return }
    Hide-QuickSearch
    if (-not (Confirm-EnregistrerAvant "charger un autre poste" -Poste -Rac)) { return }
    if (-not (Select-VilleEtab $entry.Ville $entry.Etablissement)) {
        Msg "« $(Format-VilleEtab $entry.Ville $entry.Etablissement) » introuvable dans MRC (déplacé ou supprimé depuis)." "Recherche rapide" 'Warning'
        return
    }
    if ($script:tabs -and $script:pageEdit) { $script:tabs.SelectedTab = $script:pageEdit }
    $script:txtSearch.Text = $entry.Value
    $script:confirmationFaite = $true
    try { Do-Find } finally { $script:confirmationFaite = $false }
}

function Do-Open {
    if (-not (Confirm-EnregistrerAvant "ouvrir un autre poste" -Poste -Rac)) { return }
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "Config téléphone (*.cfg)|*.cfg|Tous (*.*)|*.*"
    $ofd.Title = "Ouvrir un poste — choisis le <MAC>.cfg ou le <MAC>-basic.cfg"
    if ($script:RememberOpenDir -and $script:LastOpenDir -and (Test-Path $script:LastOpenDir)) { $ofd.InitialDirectory = $script:LastOpenDir }
    else {
        $start = Join-Path $Base 'MRC'; if (Test-Path $start) { $ofd.InitialDirectory = $start } elseif (Test-Path $Base) { $ofd.InitialDirectory = $Base }
    }
    if ($ofd.ShowDialog() -ne 'OK') { return }
    if ($script:RememberOpenDir) { $script:LastOpenDir = [IO.Path]::GetDirectoryName($ofd.FileName) }
    $script:form.Cursor = 'WaitCursor'
    try { $r = Find-PosteFromFile $ofd.FileName }
    catch { $script:form.Cursor = 'Default'; Msg "$_" "Ouvrir" 'Warning'; return }
    finally { $script:form.Cursor = 'Default' }
    Sync-VilleEtabToPath $r.EtabPath
    $script:txtSearch.Text = $r.Poste.Mac
    Load-PosteIntoFields $r.Poste $r.EtabPath
}

function Confirm-ChangerVilleEtab {
    if ($script:suppressEtabEvents -or -not $script:curPoste) { return $true }
    if (Confirm-EnregistrerAvant "changer d'établissement" -Poste) { return $true }
    $ve = Get-VilleEtabFromPath $script:curEtabPath
    [void](Select-VilleEtab $ve.Ville $ve.Etablissement)
    return $false
}

function On-VilleChanged {
    if (-not (Confirm-ChangerVilleEtab)) { return }
    $script:cbE.Items.Clear()
    foreach ($e in (Get-Etabs $script:cbV.SelectedItem)) { $script:cbE.Items.Add($e) | Out-Null }
    $estPlate = ($script:cbE.Items.Count -eq 1 -and "$($script:cbE.Items[0])" -eq '')
    $script:cbE.Enabled = -not $estPlate
    $script:cbE.SelectedIndex = if ($estPlate) { 0 } else { -1 }
    if ($script:suppressEtabEvents) { return }
    if (-not $estPlate) { Clear-Fields; if ($script:statusLbl) { $script:statusLbl.Text = "Choisis un établissement." } }
}

function On-EtabChanged { if ($script:suppressEtabEvents) { return }; if (-not (Confirm-ChangerVilleEtab)) { return }; Clear-Fields; if ($script:statusLbl) { $script:statusLbl.Text = "Tape un n° de poste ou une MAC, puis Rechercher." } }

function Do-Find {
    $q = $script:txtSearch.Text
    if (-not "$q".Trim()) { Msg "Entre un n° de poste ou une MAC." "Rechercher" 'Warning'; return }
    if (-not (Confirm-EnregistrerAvant "charger un autre poste" -Poste -Rac)) { return }
    $path = Get-CurPath
    if (-not $path) {
        $macNorm = Normalize-Mac $q
        $entree = if ((Test-Mac $macNorm) -and $script:MacIndex.ContainsKey($macNorm)) { $script:MacIndex[$macNorm] } else { $null }
        if (-not $entree -or -not (Select-VilleEtab $entree.Ville $entree.Etablissement)) {
            Msg "Choisis d'abord une ville et un établissement (ou tape une MAC connue de l'index -- menu Édition > Reconstruire les index)." "Rechercher" 'Warning'
            return
        }
        $path = Get-CurPath
    }
    $script:form.Cursor = 'WaitCursor'
    try { $p = Find-Poste $path $q }
    catch { Clear-Fields; $script:statusLbl.Text = "Introuvable."; Msg "$_" "Rechercher" 'Warning'; return }
    finally { $script:form.Cursor = 'Default' }
    if (-not $p) { $script:statusLbl.Text = "Recherche annulée."; return }
    Load-PosteIntoFields $p $path
}

function Do-Save {
    if (-not $script:curPoste) { Msg "Cherche d'abord un poste." "Enregistrer" 'Warning'; return }
    $p = $script:curPoste; $path = $script:curEtabPath
    try {
        $macIn = $script:fMac.Text.Trim(); $userIn = $script:fUser.Text.Trim(); $ipIn = $script:fSrv1.Text.Trim()
        if (-not (Test-Mac (Normalize-Mac $macIn))) { Msg "MAC invalide : « $macIn ».`r`nElle doit contenir 12 caractères hexadécimaux (0-9, a-f)." "Enregistrer" 'Warning'; $script:fMac.Focus(); return }
        if ($userIn -ne '' -and -not (Test-User $userIn)) { Msg "Numéro de poste invalide : « $userIn ».`r`nUniquement des chiffres." "Enregistrer" 'Warning'; $script:fUser.Focus(); return }
        if ($ipIn -ne '' -and -not (Test-PbxIp $ipIn)) { Msg "IP serveur PBX invalide : « $ipIn ».`r`nElle doit être de la forme 10.x.x.x (chaque nombre 0-255)." "Enregistrer" 'Warning'; $script:fSrv1.Focus(); return }
        $liveBox = Get-LiveBox
        $rawChk = Test-PosteConfigText $liveBox.Text $p.Def.Style
        if (-not $rawChk.Valid) {
            $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Le contenu du fichier ne semble pas valide :`r`n$($rawChk.Message)`r`n`r`nLe téléphone risque de rejeter ce fichier. Enregistrer quand même ?", "Enregistrer", 'YesNo', 'Warning', 'Button2')
            if ($rep -ne 'Yes') { return }
        }
        $nm = if ($macIn -and (Normalize-Mac $macIn) -ne $p.Mac) { $macIn } else { "" }
        $nu = if ($userIn -and $userIn -ne $script:curUser) { $userIn } else { "" }
        $rawChanged = ($liveBox.Text -ne $script:curRawText)
        $masterChanged = [bool]($p.Def -and $p.Def.Folder -and $script:tbMaster -and $p.Master -ne $p.FieldFile -and $script:tbMaster.Text -ne $script:curMasterText)
        $dest = Get-DestinationChoisie
        if (-not ($nm -or $nu -or $rawChanged -or $masterChanged -or $dest)) { Msg "Aucun changement." "Enregistrer"; return }
        if ($dest) {
            $ve1 = Get-VilleEtabFromPath $path
            $txtDep = "Déplacer le poste de $(Format-VilleEtab $ve1.Ville $ve1.Etablissement) vers $(Format-VilleEtab $dest.Ville $dest.Etablissement) ?`r`nLes fichiers seront retirés de l'ancien emplacement."
            $ipDst = Get-PbxIp $dest.Ville $dest.Etablissement
            if ($ipDst -and $ipDst -ne $ipIn) { $txtDep += "`r`n`r`nLe PBX de la destination est $ipDst ; l'IP serveur du poste ($(if ($ipIn) { $ipIn } else { 'vide' })) n'est pas modifiée." }
            $rep = [CenteredMessageBox]::Show((Get-AppOwner), $txtDep, "Déplacer", 'YesNo', 'Question', 'Button2')
            if ($rep -ne 'Yes') { return }
        }
        $params = @{ EtabPath = $path; Poste = $p; RawText = $liveBox.Text }
        if ($masterChanged) { $params.MasterText = $script:tbMaster.Text }
        if ($nm) { $params.NewMac = $nm }
        if ($nu) { $params.NewUser = $nu }
        $ancienPoste = if ($script:chkRebootAncien.Checked) { Get-AncienPosteARedemarrer } else { $null }
        $res = Set-PosteCore @params
        if ($nm -or $nu) {
            $ve = Get-VilleEtabFromPath $path
            if ($nm) {
                Remove-MacIndexEntry $p.Mac $false
                Set-MacIndexEntry $res.Mac $ve.Ville $ve.Etablissement $true
            }
            $finalUser = if ($nu) { $nu } else { $p.User }
            if ($finalUser) {
                if ($nu -and $p.User -and $p.User -ne $finalUser) { Remove-PosteIndexEntry $p.User $false }
                Set-PosteIndexEntry $finalUser $res.Mac $ve.Ville $ve.Etablissement $true
            }
        }
        if ($dest) {
            $dstPath = Get-EtabPath $dest.Ville $dest.Etablissement
            Move-PosteCore (Find-Poste $path $res.Mac) $path $dstPath
            Set-MacIndexEntry $res.Mac $dest.Ville $dest.Etablissement $true
            $finalUser2 = if ($nu) { $nu } else { $p.User }
            if ($finalUser2) { Set-PosteIndexEntry $finalUser2 $res.Mac $dest.Ville $dest.Etablissement $true }
            $res.Changes = @($res.Changes) + "déplacé vers $(Format-VilleEtab $dest.Ville $dest.Etablissement)"
            $path = $dstPath
            Sync-VilleEtabToPath $dstPath
        }
        Write-LogAction "Enregistrer" "MAC=$($res.Mac); $($res.Changes -join '; ')"
        Msg ("Enregistré :`r`n - " + ($res.Changes -join "`r`n - ")) "Enregistrer"
        $script:txtSearch.Text = $res.Mac
        try { $np2 = Find-Poste $path $res.Mac; Load-PosteIntoFields $np2 $path } catch { Clear-Fields }
        if ($ancienPoste) { Invoke-RedemarrerTelephone $ipIn $ancienPoste { param($t, $ok, $d) Show-MessageTemporaire $script:msgReboot $t $ok $d } }
    } catch { Msg "Erreur : $_" "Enregistrer" 'Error' }
}

function Invoke-AppliquerIpPlan {
    $path = Get-CurPath
    if (-not $path) { Msg "Choisis d'abord une ville et un établissement (onglet Postes)." "IP du plan" 'Warning'; return }
    if (-not (Confirm-EnregistrerAvant "appliquer l'IP du plan" -Poste)) { return }
    $ve = Get-VilleEtabFromPath $path
    $nom = Format-VilleEtab $ve.Ville $ve.Etablissement
    $ip = Get-PbxIp $ve.Ville $ve.Etablissement
    if (-not $ip) { Msg "Aucune IP PBX pour $nom dans le plan ni dans PBX_IP.json." "IP du plan" 'Warning'; return }
    $aChanger = New-Object System.Collections.Generic.List[object]; $dejaOk = 0; $sans = 0; $total = 0
    $prog = Show-CancelPopup "IP du plan" "Lecture des postes..." (Get-AppOwner)
    try {
        $postes = @(Get-Postes $path); $total = $postes.Count; $i = 0
        foreach ($p0 in $postes) {
            if ($prog.State.Cancelled) { break }
            $i++; $prog.Label.Text = "Lecture ($i / $total)`r`n$($p0.Mac)"; [System.Windows.Forms.Application]::DoEvents()
            try {
                $p = Resolve-Poste $p0 $path
                $txt = Read-Text $p.FieldFile; $cle = $p.Def.SrvKeys[0]
                $actuelle = "$(Get-Field $txt $cle $p.Def.Style)".Trim()
                if ($actuelle -eq $ip) { $dejaOk++; continue }
                $nouveau = Set-Field $txt $cle $ip $p.Def.Style
                if ($nouveau -eq $txt) { $sans++; continue }
                $aChanger.Add([pscustomobject]@{ Mac = $p.Mac; User = $p.User; Fichier = $p.FieldFile; Ancienne = $actuelle; Texte = $nouveau })
            } catch { $sans++ }
        }
        $annule = $prog.State.Cancelled
    } finally { Close-CancelPopup $prog }
    if ($annule) { if ($script:statusLbl) { $script:statusLbl.Text = "Application de l'IP du plan annulée -- rien n'a été modifié." }; return }
    $resume = "$nom -- IP du plan : $ip`r`n$total poste(s) lu(s) : $dejaOk déjà à jour, $($aChanger.Count) à modifier, $sans non modifiable(s) (IP serveur introuvable dans le fichier)."
    if ($aChanger.Count -eq 0) { Msg "$resume`r`n`r`nRien à modifier." "IP du plan"; return }
    $lignes = @($aChanger | Select-Object -First 15 | ForEach-Object { "  $($_.Mac)$(if ($_.User) { " (poste $($_.User))" }) : $(if ($_.Ancienne) { $_.Ancienne } else { '(vide)' }) -> $ip" })
    $suite = if ($aChanger.Count -gt 15) { "`r`n  (+ $($aChanger.Count - 15) autres)" } else { "" }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "$resume`r`n`r`n" + ($lignes -join "`r`n") + $suite + "`r`n`r`nModifier ces $($aChanger.Count) poste(s) ? Chaque fichier est d'abord copié dans l'historique.", "IP du plan", 'YesNo', 'Warning', 'Button2')
    if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $fait = 0; $echecs = 0
    $prog = Show-CancelPopup "IP du plan" "Écriture..." (Get-AppOwner)
    try {
        foreach ($c in $aChanger) {
            if ($prog.State.Cancelled) { break }
            $prog.Label.Text = "Écriture ($($fait + $echecs + 1) / $($aChanger.Count))`r`n$($c.Mac)"; [System.Windows.Forms.Application]::DoEvents()
            try { Save-Historique $c.Fichier; Write-Text $c.Fichier $c.Texte; $fait++ } catch { $echecs++ }
        }
    } finally { Close-CancelPopup $prog }
    Write-LogAction "Appliquer IP du plan" "$nom : $ip -- $fait poste(s) modifié(s), $echecs échec(s)"
    if ($script:curPoste -and ($aChanger | Where-Object { $_.Mac -eq $script:curPoste.Mac })) {
        try { $np2 = Find-Poste $path $script:curPoste.Mac; Load-PosteIntoFields $np2 $path } catch { Clear-Fields }
    }
    if ($script:statusLbl) { $script:statusLbl.Text = "IP du plan appliquée : $fait poste(s) modifié(s) dans $nom." }
    Msg "$fait poste(s) modifié(s) sur $($aChanger.Count).$(if ($echecs) { "`r`n$echecs échec(s) (fichier ouvert ou accès refusé)." })$(if ($fait + $echecs -lt $aChanger.Count) { "`r`nArrêté avant la fin : relance l'action pour les autres." })" "IP du plan" $(if ($echecs) { 'Warning' } else { 'Information' })
}

function Do-Create {
    if (-not (Confirm-EnregistrerAvant "créer un autre poste" -Poste -Rac)) { return }
    $path = Get-CurPath; if (-not $path) { Msg "Choisis d'abord une ville et un établissement." "Créer" 'Warning'; return }
    $bf = New-Object System.Windows.Forms.Form; $bf.Text = "Modèle"; $bf.Width = 260; $bf.Height = 130; $bf.FormBorderStyle = 'FixedDialog'; $bf.StartPosition = 'CenterParent'; $bf.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $cb = New-Object System.Windows.Forms.ComboBox; $cb.Left = 20; $cb.Top = 20; $cb.Width = 200; $cb.DropDownStyle = 'DropDownList'; @('Polycom', 'Yealink', 'FlyingVoice') | ForEach-Object { $cb.Items.Add($_) | Out-Null }; $cb.SelectedIndex = 0
    $okb = New-Object System.Windows.Forms.Button; $okb.Text = "➡ Suivant"; $okb.DialogResult = 'OK'; $okb.Left = 130; $okb.Top = 55; $okb.Width = 90; $bf.Controls.AddRange(@($cb, $okb)); $bf.AcceptButton = $okb
    if ($bf.ShowDialog((Get-AppOwner)) -ne 'OK') { return }
    $brand = $cb.SelectedItem
    $flds = @( @{ Name = 'mac'; Label = "MAC Address"; Value = "" }, @{ Name = 'user'; Label = "Numéro de poste"; Value = "" }, @{ Name = 'pass'; Label = "SIP Secret"; Value = "" }, @{ Name = 'srv1'; Label = "IP serveur PBX"; Value = (Get-PbxIp (Get-VilleEtabFromPath $path).Ville (Get-VilleEtabFromPath $path).Etablissement) } )
    $r = Show-InputForm "Créer un poste $brand" $flds 420
    if (-not $r) { return }
    if (-not (Test-Mac (Normalize-Mac $r.mac))) { Msg "MAC invalide : « $($r.mac) ».`r`n12 caractères hexadécimaux (0-9, a-f)." "Créer" 'Warning'; return }
    if (-not (Test-User "$($r.user)".Trim())) { Msg "Numéro de poste invalide : « $($r.user) ».`r`nUniquement des chiffres." "Créer" 'Warning'; return }
    if ("$($r.srv1)".Trim() -ne '' -and -not (Test-PbxIp "$($r.srv1)".Trim())) { Msg "IP serveur PBX invalide : « $($r.srv1) ».`r`nElle doit être de la forme 10.x.x.x." "Créer" 'Warning'; return }
    $ve = Get-VilleEtabFromPath $path
    $chkPlan = Test-PosteDansPlan "$($r.user)".Trim() $ve.Ville $ve.Etablissement
    if ($chkPlan -and -not $chkPlan.Ok) {
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "$($chkPlan.Message)`r`n`r`nCréer quand même ?", "Créer", 'YesNo', 'Warning', 'Button2')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    try {
        $Mac = Normalize-Mac $r.mac; $def = $script:Brands[$brand]
        $master = Join-Path $path "$Mac.cfg"
        $basic = if ($def.Folder) { Join-Path (Get-ExtRoot $path) "x$($r.user)\$Mac-basic.cfg" } else { $null }
        $extraMaster = ""; $extraBasic = ""
        $anciens = @(Get-OldMacFiles $path $Mac)
        $ancienneMac = Get-AncienPosteMac $path $r.user $Mac
        $ancienFiles = if ($ancienneMac) { @(Get-AncienPosteFiles $path $ancienneMac) } else { @() }
        if ((Test-Path $master) -or $anciens.Count -or $ancienFiles.Count) {
            $lst = @(); if (Test-Path $master) { $lst += $master }; $lst += $anciens
            $txt = ""
            if ($lst.Count) { $txt += "Un poste avec la MAC $Mac existe déjà dans cet établissement.`r`n`r`nCréer le poste va écraser / supprimer :`r`n" + (($lst | ForEach-Object { "  - " + $_.Substring($path.TrimEnd('\').Length).TrimStart('\') }) -join "`r`n") + "`r`n`r`n" }
            if ($ancienFiles.Count) { $txt += "Le poste $($r.user) utilisait l'ancienne MAC $ancienneMac. Ses fichiers seront supprimés (ainsi que son entrée dans l'index) :`r`n" + (($ancienFiles | ForEach-Object { "  - " + $_.Substring($path.TrimEnd('\').Length).TrimStart('\') }) -join "`r`n") + "`r`n`r`n" }
            $txt += "(Les fichiers d'une autre MAC dans extensions\x***** sont conservés ; un dossier vide est supprimé.)`r`n`r`nContinuer ?"
            $rep = [CenteredMessageBox]::Show((Get-AppOwner), $txt, "Créer", 'YesNo', 'Warning', 'Button2')
            if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        }
        if ((Test-Path $master) -or ($basic -and (Test-Path $basic))) {
            $texts = Get-PosteTemplateTexts $def $r.user $r.pass $r.srv1 ""
            if (Test-Path $master) {
                $found = Get-ExtraLines (Read-Text $master) $texts.Master $def.Style
                if ($found) {
                    $extraMaster = Show-ExtraLinesDialog "$Mac.cfg — fichier maître" $found
                    if ($null -eq $extraMaster) { return }
                }
            }
            if ($basic -and (Test-Path $basic)) {
                $found = Get-ExtraLines (Read-Text $basic) $texts.Basic $def.Style
                if ($found) {
                    $extraBasic = Show-ExtraLinesDialog "$Mac-basic.cfg — fichier SIP" $found
                    if ($null -eq $extraBasic) { return }
                }
            }
        }
        $res = New-PosteCore -EtabPath $path -Brand $brand -Mac $r.mac -User $r.user -Pass $r.pass -Srv1 $r.srv1 -ExtraMaster $extraMaster -ExtraBasic $extraBasic
        $ve = Get-VilleEtabFromPath $path
        if ($ancienneMac) { Remove-AncienPoste $path $ancienneMac }
        Set-MacIndexEntry $res.Mac $ve.Ville $ve.Etablissement $true
        Remove-PosteIndexForMac $res.Mac "$($r.user)".Trim() $false
        Set-PosteIndexEntry "$($r.user)".Trim() $res.Mac $ve.Ville $ve.Etablissement $true
        $mm = "Poste créé :`r`n" + ($res.Files -join "`r`n"); if ($res.Archived.Count) { $mm += "`r`nAncien archivé : " + (($res.Archived | ForEach-Object { [IO.Path]::GetFileName($_) }) -join ", ") }
        Write-LogAction "Créer" "MAC=$($res.Mac); N°=$($r.user); $($ve.Ville)/$($ve.Etablissement); Marque=$brand"
        Msg $mm "Créer"; $script:txtSearch.Text = $res.Mac
        try { $np2 = Find-Poste $path $res.Mac; Load-PosteIntoFields $np2 $path } catch {}
    } catch { Msg "Erreur : $_" "Créer" 'Error' }
}

function Do-Delete {
    if (-not $script:curPoste) { Msg "Cherche d'abord un poste à supprimer." "Supprimer" 'Warning'; return }
    $p = $script:curPoste
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Supprimer le poste $($p.Mac) (n° $($p.User)) ?`r`nLes fichiers de config seront supprimés.", "Supprimer", 'YesNo', 'Warning', 'Button2')
    if ($rep -ne 'Yes') { return }
    try {
        $rm = Remove-PosteCore $p
        Remove-MacIndexEntry $p.Mac
        if ($p.User) { Remove-PosteIndexEntry $p.User }
        Write-LogAction "Supprimer" "MAC=$($p.Mac); N°=$($p.User)"
        Msg "$($rm.Count) fichier(s) supprimé(s)." "Supprimer"; Clear-Fields; $script:txtSearch.Text = ""; $script:statusLbl.Text = "Poste supprimé."
    } catch { Msg "Erreur : $_" "Supprimer" 'Error' }
}

function Invoke-RedemarrerTelephone([string]$ip, [string]$poste, [scriptblock]$afficher) {
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Redémarrer le poste $poste via le PBX $ip ?", "Redémarrer", 'YesNo', 'Warning', 'Button2')
    if ($rep -ne 'Yes') { return }
    $mdp = Get-MdpPbx $true
    if (-not $mdp) { return }
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
    try { $res = Invoke-RedemarrerPosteSsh $ip $poste $mdp } finally { [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default }
    Write-LogAction "Redémarrer" "poste $poste via ${ip} : $(if ($res.Code -eq 0) { 'ok' } else { 'échec' })"
    if ($res.Code -ne 0 -and $res.Code -ne -2 -and (Get-MessageEchecSsh $res.Sortie) -eq 'Mot de passe incorrect') { $script:MdpPbx = $null }
    if ($res.Code -eq 0) { & $afficher "✔ Redémarrage du poste $poste demandé" $true 10000 }
    elseif ($res.Code -eq -2) { & $afficher "✖ ssh.exe introuvable. Installer (PowerShell admin) : $script:CmdInstallSsh" $false 30000 }
    else { & $afficher ("✖ " + (Get-MessageEchecSsh $res.Sortie)) $false 10000 }
}

function Do-Reboot {
    $ip = "$($script:fSrv1.Text)".Trim(); $poste = "$($script:fUser.Text)".Trim()
    if (-not $script:curPoste -or -not (Test-PbxIp $ip) -or -not (Test-User $poste)) { Msg "Il faut un n° de poste et une IP de PBX valides." "Redémarrer" 'Warning'; return }
    Invoke-RedemarrerTelephone $ip $poste { param($t, $ok, $d) Show-MessageTemporaire $script:msgReboot $t $ok $d }
}

# Redémarre le téléphone dont la MAC est affichée dans Raccourci (poste et PBX retrouvés par les index).
function Invoke-RacReboot {
    $mac = Normalize-Mac $script:RacTxbMac.Text
    $m = $script:MacIndex[$mac]
    $poste = if ($m) { "$(@($script:PosteIndex.Keys | Where-Object { $script:PosteIndex[$_].Mac -eq $mac } | Select-Object -First 1))" } else { '' }
    $ip = if ($m) { Get-PbxIp $m.Ville $m.Etablissement } else { '' }
    if (-not $m -or -not (Test-User $poste) -or -not (Test-PbxIp $ip)) {
        Msg "Impossible de retrouver le n° de poste ou l'IP du PBX de cette MAC (index des postes / PBX_IP.json).`r`nCharge le poste dans l'onglet Poste et utilise son bouton « Redémarrer »." "Redémarrer" 'Warning'
        return
    }
    Invoke-RedemarrerTelephone $ip $poste { param($t, $ok, $d) Show-MessageTemporaire $script:RacMsgReboot $t $ok $d }
}

# Dossier du poste chargé dans l'onglet Poste si c'est celui du raccourci affiché (son dossier x*****, sinon l'établissement).
function Get-RacDossierPoste {
    $p = $script:curPoste
    if (-not $p -or $p.Mac -ne (Normalize-Mac $script:RacTxbMac.Text)) { return $null }
    foreach ($c in @($p.ExtDir, $script:curEtabPath)) { if ($c -and (Test-Path -LiteralPath $c -PathType Container)) { return $c } }
    $null
}

function Do-ExportPoste {
    if (-not $script:curPoste) { Msg "Aucun poste chargé à exporter." "Exporter" 'Warning'; return }
    $p = $script:curPoste
    $fichiers = @($p.Master)
    if ($p.Def -and $p.Def.Folder -and $p.FieldFile -and $p.FieldFile -ne $p.Master) { $fichiers += $p.FieldFile }
    Export-Fichiers $fichiers "Exporter"
}

function Show-CsvPreview($rows) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Aperçu de l'import — vérifie avant de créer"; $dlg.StartPosition = 'CenterParent'
    $dlg.ShowInTaskbar = $false; $dlg.BackColor = $P.FormBg; $dlg.MinimizeBox = $false
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $dlg.ClientSize = New-Object System.Drawing.Size(940, 520)
    $dlg.MinimumSize = New-Object System.Drawing.Size(620, 360)
    $nNew = @($rows | Where-Object { $_.Valid -and -not $_.Ecrase }).Count
    $nOld = @($rows | Where-Object { $_.Valid -and $_.Ecrase }).Count
    $nBad = @($rows | Where-Object { -not $_.Valid }).Count
    $lbl = New-Object System.Windows.Forms.Label; $lbl.AutoSize = $false; $lbl.Dock = 'Top'; $lbl.Height = 34; $lbl.TextAlign = 'MiddleLeft'; $lbl.Padding = New-Object System.Windows.Forms.Padding(12, 0, 0, 0); $lbl.ForeColor = $P.Text
    $lbl.Text = "$($rows.Count) ligne(s) : $nNew nouveau(x), $nOld écrasement(s), $nBad ignorée(s)."
    $lvp = New-Object System.Windows.Forms.ListView; $lvp.View = 'Details'; $lvp.FullRowSelect = $true; $lvp.GridLines = $true; $lvp.Dock = 'Fill'; $lvp.BackColor = $P.Grid; $lvp.ForeColor = $P.Text
    [void]$lvp.Columns.Add("État", 130); [void]$lvp.Columns.Add("Destination", 240); [void]$lvp.Columns.Add("Modèle", 90); [void]$lvp.Columns.Add("Numéro de poste", 120); [void]$lvp.Columns.Add("MAC Address", 140); [void]$lvp.Columns.Add("SIP Secret", 150); [void]$lvp.Columns.Add("IP serveur PBX", 120)
    foreach ($r in $rows) {
        $etat = if (-not $r.Valid) { "Ignoré — $($r.Note)" } elseif ($r.Ecrase) { "Écrase (ancien poste remplacé)" } else { "Nouveau" }
        $it = New-Object System.Windows.Forms.ListViewItem($etat)
        [void]$it.SubItems.Add([string]$r.Dest); [void]$it.SubItems.Add([string]$r.Brand); [void]$it.SubItems.Add([string]$r.User); [void]$it.SubItems.Add([string]$r.Mac); [void]$it.SubItems.Add([string]$r.Secret); [void]$it.SubItems.Add([string]$r.Pbx)
        if (-not $r.Valid) { $it.ForeColor = $P.Muted } elseif ($r.Ecrase) { $it.ForeColor = $P.Warn }
        [void]$lvp.Items.Add($it)
    }
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel; $bar.Dock = 'Bottom'; $bar.Height = 54; $bar.BackColor = $P.FormBg; $bar.FlowDirection = 'RightToLeft'; $bar.Padding = New-Object System.Windows.Forms.Padding(0, 11, 12, 0)
    $btnCancel = New-Object System.Windows.Forms.Button; $btnCancel.Text = "✖ Annuler"; $btnCancel.DialogResult = 'Cancel'; $btnCancel.Width = 110; $btnCancel.Height = 30; $btnCancel.Margin = New-Object System.Windows.Forms.Padding(6, 0, 0, 0)
    $btnCancel.FlatStyle = 'Flat'; $btnCancel.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $btnCancel; $btnCancel.BackColor = $P.Button; $btnCancel.ForeColor = $P.Text
    $nTot = $nNew + $nOld
    $okText = "✔ Créer $nTot poste(s)"; if ($nOld) { $okText += " (dont $nOld écrasement(s))" }
    $btnOk = New-Object System.Windows.Forms.Button; $btnOk.Text = $okText; $btnOk.DialogResult = 'OK'; $btnOk.Height = 30; $btnOk.AutoSize = $true; $btnOk.AutoSizeMode = 'GrowAndShrink'; $btnOk.Padding = New-Object System.Windows.Forms.Padding(10, 0, 10, 0); $btnOk.Margin = New-Object System.Windows.Forms.Padding(6, 0, 0, 0)
    $btnOk.FlatStyle = 'Flat'; $btnOk.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $btnOk; $btnOk.BackColor = $P.Button; $btnOk.ForeColor = $P.Text
    if ($nTot -eq 0) { $btnOk.Enabled = $false; $btnOk.Text = "✖ Rien à créer" }
    [void]$bar.Controls.Add($btnCancel); [void]$bar.Controls.Add($btnOk)
    [void]$dlg.Controls.Add($lvp); [void]$dlg.Controls.Add($bar); [void]$dlg.Controls.Add($lbl)
    $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCancel
    return ($dlg.ShowDialog((Get-AppOwner)) -eq 'OK')
}

$script:ModelesCsv = @{
    postes = @{ Nom = "modele_import_postes.csv"; Texte = "Création de postes en lot : une ligne = un poste.`r`nColonnes (séparées par « ; ») : dossier ; marque ; secret SIP ; IP PBX ; (inutilisée) ; MAC ; n° de poste."
        Lignes = @("dossier;marque;secret;ip_pbx;inutilisee;mac;poste", '\MRC\Ville\Etablissement;polycom;MotDePasseSIP;10.220.32.31;;0004f2aabbcc;49621', '\MRC\Ville\Etablissement;yealink;MotDePasseSIP;10.220.32.31;;805ec0cf9d84;49622') }
    rac = @{ Nom = "modele_import_raccourci.csv"; Texte = "Raccourcis d'UN poste : les lignes remplacent celles du tableau, dans l'ordre.`r`nEn-têtes reconnus : fn, ln, ct, sd, rt, ol, ad, ar, bw, bb (séparés par « ; »)."
        Lignes = @("fn;ln;ct;sd;rt;ol;ad;ar;bw;bb", "Jean;Tremblay;49621;1;ringerdefault;0;0;0;0;0", "Marie;Roy;49622;2;ringerdefault;0;0;0;0;0") }
    multi = @{ Nom = "modele_import_raccourcis_multi.csv"; Texte = "Raccourcis de PLUSIEURS postes : la colonne « poste » (n° de poste) est obligatoire ; toutes les lignes d'un même poste forment son raccourci.`r`nAutres colonnes facultatives : fn, ln, ct, rt, ol, ad, ar, bw, bb (« sd » est numéroté tout seul)."
        Lignes = @("poste;fn;ln;ct;rt;ol;ad;ar;bw;bb", "49621;Jean;Tremblay;49621;ringerdefault;0;0;0;0;0", "49621;Marie;Roy;49622;ringerdefault;0;0;0;0;0", "49622;Jean;Tremblay;49621;ringerdefault;0;0;0;0;0") }
}

function Invoke-ProposerModeleCsv([string]$kind) {
    $m = $script:ModelesCsv[$kind]
    $r = [CenteredMessageBox]::Show((Get-AppOwner), "$($m.Texte)`r`n`r`nOui = choisir le fichier à importer`r`nNon = enregistrer un fichier modèle (à remplir dans Excel)`r`nAnnuler = fermer", "Import CSV", 'YesNoCancel', 'Question')
    if ($r -eq 'Yes') { return $true }
    if ($r -eq 'No') {
        $sfd = New-Object System.Windows.Forms.SaveFileDialog; $sfd.Title = "Enregistrer le modèle CSV"; $sfd.FileName = $m.Nom; $sfd.Filter = "CSV File (*.csv)|*.csv|Tous les fichiers (*.*)|*.*"
        if ($sfd.ShowDialog((Get-AppOwner)) -eq 'OK') {
            try {
                [System.IO.File]::WriteAllText($sfd.FileName, (($m.Lignes -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
                Msg "Modèle enregistré :`r`n$($sfd.FileName)`r`n`r`nRemplis-le puis relance l'import." "Import CSV"
            } catch { Msg "Échec de l'écriture :`r`n$_" "Import CSV" 'Error' }
        }
    }
    return $false
}

function Do-ImportCsv {
    if (-not (Invoke-ProposerModeleCsv 'postes')) { return }
    $ofd = New-Object System.Windows.Forms.OpenFileDialog; $ofd.Filter = "CSV (*.csv)|*.csv|Tous (*.*)|*.*"; $ofd.Title = "Importer un CSV — création en lot"
    if ($ofd.ShowDialog() -ne 'OK') { return }
    try { $lines = Read-CsvLignes $ofd.FileName "Import CSV" } catch { Msg "Lecture CSV échouée : $_" "Import CSV" 'Error'; return }
    if ($lines.Count -gt 0 -and $lines[0].Split(';')[0].Trim().ToLower() -eq 'dossier') { $lines = @($lines | Select-Object -Skip 1) }
    if ($lines.Count -eq 0) { Msg "CSV vide." "Import CSV" 'Warning'; return }
    $rows = @()
    $popupLecture = Show-CancelPopup "Import CSV" "Lecture du fichier CSV en cours...`r`n0 / $($lines.Count)"
    $lectureAnnulee = $false
    try {
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($i % 5 -eq 0) {
                if ($popupLecture.Label) { $popupLecture.Label.Text = "Lecture du fichier CSV en cours...`r`n$i / $($lines.Count)" }
                [System.Windows.Forms.Application]::DoEvents()
                if ($popupLecture.State.Cancelled) { $lectureAnnulee = $true; break }
            }
            $c = $lines[$i] -split ';'
            if ($c.Count -lt 7) { continue }
            $mac = $c[5].Trim()
            $valid = ((Normalize-Mac $mac) -match '^[0-9a-f]{12}$')
            $dest = $c[0].Trim().TrimStart('\', '/'); if ((Split-Path $Base.TrimEnd('\', '/') -Leaf) -ieq 'MRC') { $dest = $dest -replace '^MRC([\\/]|$)', '' }; $brand = Norm-Brand $c[1].Trim(); $secret = $c[2].Trim(); $pbx = $c[3].Trim(); $user = $c[6].Trim()
            $ecrase = $false
            if ($valid) { try { $ecrase = (Test-Path (Join-Path (Join-Path $Base $dest) "$mac.cfg")) -or [bool](Get-AncienPosteMac (Join-Path $Base $dest) $user $mac) } catch {} }
            $rows += [pscustomobject]@{ Line = $i + 1; Dest = $dest; Brand = $brand; Mac = $mac; User = $user; Secret = $secret; Pbx = $pbx; Valid = $valid; Ecrase = $ecrase; Note = $(if ($valid) { "" } else { "MAC invalide" }) }
        }
    } finally {
        Close-CancelPopup $popupLecture
    }
    if ($lectureAnnulee) { Msg "Import annulé pendant la lecture du CSV." "Import CSV" 'Warning'; return }
    if ($rows.Count -eq 0) { Msg "Aucune ligne exploitable dans le CSV." "Import CSV" 'Warning'; return }
    if (-not (Show-CsvPreview $rows)) { return }
    $ok = 0; $arch = 0; $errs = @(); $script:form.Cursor = 'WaitCursor'
    $aTraiter = @($rows | Where-Object { $_.Valid })
    $popup = Show-CancelPopup "Import CSV" "Importation en cours...`r`n0 / $($aTraiter.Count)"
    $importAnnule = $false
    try {
        $macIndexTouche = $false; $posteIndexTouche = $false
        $n = 0
        foreach ($r in $aTraiter) {
            $n++
            if ($n % 3 -eq 0) {
                [System.Windows.Forms.Application]::DoEvents()
                if ($popup.State.Cancelled) { $importAnnule = $true; break }
            }
            if ($popup.Label) { $popup.Label.Text = "Importation en cours...`r`n$n / $($aTraiter.Count) -- $($r.Mac)" }
            try {
                $etabPath = Join-Path $Base $r.Dest
                $ancienneMac = Get-AncienPosteMac $etabPath $r.User $r.Mac
                $res = New-PosteCore -EtabPath $etabPath -Brand $r.Brand -Mac $r.Mac -User $r.User -Pass $r.Secret -Srv1 $r.Pbx
                $ve = Get-VilleEtabFromPath $etabPath
                if ($ancienneMac) { Remove-AncienPoste $etabPath $ancienneMac; $macIndexTouche = $true }
                Set-MacIndexEntry $res.Mac $ve.Ville $ve.Etablissement $false
                $macIndexTouche = $true
                Remove-PosteIndexForMac $res.Mac "$($r.User)".Trim() $false; $posteIndexTouche = $true
                if ("$($r.User)".Trim()) {
                    Set-PosteIndexEntry "$($r.User)".Trim() $res.Mac $ve.Ville $ve.Etablissement $false
                    $posteIndexTouche = $true
                }
                $ok++; if ($res.Archived.Count) { $arch += $res.Archived.Count }
            } catch { $errs += "Ligne $($r.Line) ($($r.Mac)) : $_" }
        }
        if ($macIndexTouche) { Save-MacIndex }
        if ($posteIndexTouche) { Save-PosteIndex }
    } finally { $script:form.Cursor = 'Default'; Close-CancelPopup $popup }
    $m = "$ok poste(s) créé(s).";    if ($importAnnule) { $m += "`r`n`r`n⚠ Import annulé -- les postes déjà créés avant l'annulation restent créés (rien n'est défait)." }
    if ($errs.Count) { $m += "`r`n`r`n$($errs.Count) erreur(s) :`r`n" + (($errs | Select-Object -First 15) -join "`r`n") }
    Write-LogAction "Import CSV" "$ok créé(s), $($errs.Count) erreur(s)$(if ($importAnnule) { ', annulé' })"
    Msg $m "Import CSV" $(if ($errs.Count -or $importAnnule) { 'Warning' } else { 'Information' }); Load-Villes
}

function Build-MainForm {
    param(
        [System.Windows.Forms.Control]$HeaderContainer = $null,
        [switch]$SuppressMenu,
        [switch]$SuppressQuit
    )
    $script:allPostes = @()
    $script:form = New-Object System.Windows.Forms.Form
    $script:form.Text = $script:APPNAME
    $script:form.ClientSize = New-Object System.Drawing.Size(940, 660)
    $script:form.MinimumSize = New-Object System.Drawing.Size(700, 520)
    $script:form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Point)
    $script:form.StartPosition = 'CenterScreen'; $script:form.KeyPreview = $true
    if (-not $SuppressMenu) {
        $script:menu = New-Object System.Windows.Forms.MenuStrip
        $mFichier = New-MenuItem "Fichier"
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Importer un CSV (création en lot)..." { Do-ImportCsv }))
        [void]$mFichier.DropDownItems.Add((New-Sep))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Régénérer le plan de numérotation (XLSX/CSV)... (Développement en cours)" { Convert-PlanSourceToJson }))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Modifier Plan_numerotation.json (texte)..." {
            if (Test-Path $script:PlanNumerotationFile) { Start-Process notepad.exe $script:PlanNumerotationFile }
            else { Msg "Fichier introuvable :`r`n$script:PlanNumerotationFile" "Modifier le plan" 'Warning' }
        }))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Recharger le plan de numérotation" {
            Load-PlanNumerotation; Update-QSearchAvailability
            if ($script:statusLbl) { $script:statusLbl.Text = "Plan de numérotation rechargé : $($script:PlanNumerotation.Count) plage(s)." }
        }))
        [void]$mFichier.DropDownItems.Add((New-Sep))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Reconstruire l'index des postes..." { Build-Indexes }))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Générer PBX_IP.json depuis les postes..." { Update-PbxIpDepuisPostes }))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Historique du poste / restaurer..." { Invoke-HistoriquePoste }))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Migrer les anciens .bak vers l'historique..." { [void](Move-BakVersHistorique) }))
        [void]$mFichier.DropDownItems.Add((New-Sep))
        [void]$mFichier.DropDownItems.Add((New-MenuItem "Quitter  F12" { $script:form.Close() }))
        $mEdition = New-MenuItem "Édition"
        [void]$mEdition.DropDownItems.Add((New-MenuItem "Enregistrer les modifications" { Do-Save }))
        [void]$mEdition.DropDownItems.Add((New-Sep))
        [void]$mEdition.DropDownItems.Add((New-MenuItem "Créer un poste..." { Do-Create }))
        [void]$mEdition.DropDownItems.Add((New-MenuItem "Trouver un poste libre..." { Show-PosteLibre }))
        [void]$mEdition.DropDownItems.Add((New-MenuItem "Supprimer le poste..." { Do-Delete }))
        $mAffichage = New-MenuItem "Affichage"; $mTheme = New-MenuItem "Thème"
        $script:miAuto = New-MenuItem "Système" { Set-ThemePref 'Auto' }; $script:miLight = New-MenuItem "Clair" { Set-ThemePref 'Light' }; $script:miDark = New-MenuItem "Sombre" { Set-ThemePref 'Dark' }
        [void]$mTheme.DropDownItems.AddRange(@($script:miAuto, $script:miLight, $script:miDark)); [void]$mAffichage.DropDownItems.Add($mTheme)
        [void]$mAffichage.DropDownItems.Add((New-Sep))
        $script:miRememberDir = New-MenuItem "Se souvenir du dernier dossier (Ouvrir...)" { Toggle-RememberOpenDir }
        $script:miRememberDir.Checked = $script:RememberOpenDir
        [void]$mAffichage.DropDownItems.Add($script:miRememberDir)
        $mAide = New-MenuItem "Aide"
        [void]$mAide.DropDownItems.Add((New-MenuItem "Mode d'emploi (instructions)...  F1" { Show-Help }))
        [void]$mAide.DropDownItems.Add((New-Sep))
        [void]$mAide.DropDownItems.Add((New-MenuItem "Vérifier les mises à jour..." { Invoke-UpdateManuel }))
        [void]$mAide.DropDownItems.Add((New-MenuItem "Voir les logs..." { Show-Logs }))
        [void]$mAide.DropDownItems.Add((New-MenuItem "À propos..." { Show-About }))
        [void]$script:menu.Items.AddRange(@($mFichier, $mEdition, $mAffichage, $mAide)); $script:form.MainMenuStrip = $script:menu
    } else {
        $script:miRememberDir = New-Object System.Windows.Forms.ToolStripMenuItem
        $script:miRememberDir.Checked = $script:RememberOpenDir
    }
    $script:status = New-Object System.Windows.Forms.StatusStrip
    $script:statusLbl = New-Object System.Windows.Forms.ToolStripStatusLabel; $script:statusLbl.Text = "Prêt"; $script:statusLbl.Spring = $true; $script:statusLbl.TextAlign = 'MiddleLeft'
    $script:statusInfoLbl = New-Object System.Windows.Forms.ToolStripStatusLabel; $script:statusInfoLbl.Text = "$($script:APPNAME) v$($script:VERSION) $($script:STAGE) — PowerShell Mobile"; $script:statusInfoLbl.TextAlign = 'MiddleRight'
    [void]$script:status.Items.Add($script:statusLbl); [void]$script:status.Items.Add($script:statusInfoLbl)
    Register-UpdateLabel $script:statusInfoLbl
    $tbl = New-Object System.Windows.Forms.TableLayoutPanel; $tbl.Dock = 'Fill'; $tbl.ColumnCount = 1
    [void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
    if (-not $HeaderContainer) { $tbl.RowCount = 3; [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 50))) }
    else { $tbl.RowCount = 2 }
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 58)))
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
    $hdrHost = if ($HeaderContainer) { $HeaderContainer } else {
        $script:hdr = New-Object System.Windows.Forms.Panel; $script:hdr.Dock = 'Fill'; $script:hdrBorder = New-Border; [void]$script:hdr.Controls.Add($script:hdrBorder)
        $script:hdr
    }
    $script:lblCount = New-Object System.Windows.Forms.Label; $script:lblCount.Text = "0 poste"; $script:lblCount.AutoSize = $true; $script:lblCount.Left = 14; $script:lblCount.Top = 17
    $script:btnTheme = New-Object System.Windows.Forms.Button; $script:btnTheme.Text = (Get-ThemeButtonText); $script:btnTheme.Top = 11; $script:btnTheme.Width = 130; $script:btnTheme.Height = 28; $script:btnTheme.Anchor = 'Top,Right'; $script:btnTheme.Add_Click({ Invoke-CycleTheme })
    if ($HeaderContainer) { $script:btnTheme.Visible = $false }
    $script:btnQSearch = New-Object System.Windows.Forms.Button; $script:btnQSearch.Text = ""; $script:btnQSearch.Top = 11; $script:btnQSearch.Width = 34; $script:btnQSearch.Height = 28; $script:btnQSearch.Anchor = 'Top,Right'; $script:btnQSearch.Add_Click({ Toggle-QuickSearch })
    $script:btnQSearch.Add_Paint({
        param($sender, $e)
        $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
        $couleur = if ($sender.Enabled) { $P.Text } else { $P.Muted }
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $pen = New-Object System.Drawing.Pen($couleur, 2.2)
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round; $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        try {
            $cx = 13.0; $cy = 12.0; $rayon = 6.0
            $g.DrawEllipse($pen, [single]($cx - $rayon), [single]($cy - $rayon), [single]($rayon * 2), [single]($rayon * 2))
            $ang = [Math]::PI / 4
            $x1 = $cx + ($rayon * [Math]::Cos($ang)); $y1 = $cy + ($rayon * [Math]::Sin($ang))
            $g.DrawLine($pen, [single]$x1, [single]$y1, [single]($x1 + 6), [single]($y1 + 6))
        } finally { $pen.Dispose() }
    })
    $script:qsTip = New-Object System.Windows.Forms.ToolTip
    Update-QSearchAvailability
    $script:txtQSearch = New-Object System.Windows.Forms.TextBox; $script:txtQSearch.Top = 12; $script:txtQSearch.Width = 220; $script:txtQSearch.Anchor = 'Top,Right'; $script:txtQSearch.Visible = $false
    $script:qsTip.SetToolTip($script:txtQSearch, "N° de poste (Polycom) ou MAC (tous brands)")
    $script:txtQSearch.Add_TextChanged({ Update-QuickSearchList })
    $script:txtQSearch.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { Hide-QuickSearch; $e.Handled = $true }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Down -and $script:lstQSearch.Items.Count -gt 0) { $script:lstQSearch.Focus(); $script:lstQSearch.SelectedIndex = 0; $e.Handled = $true }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { Do-QuickJump; $e.Handled = $true; $e.SuppressKeyPress = $true }
    })
    $script:lstQSearch = New-Object System.Windows.Forms.ListBox; $script:lstQSearch.Visible = $false; $script:lstQSearch.Height = 130; $script:lstQSearch.IntegralHeight = $false
    $script:lstQSearch.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { Do-QuickJump; $e.Handled = $true } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { Hide-QuickSearch; $e.Handled = $true } })
    $script:lstQSearch.Add_DoubleClick({ Do-QuickJump })
    $script:lstQSearchParent = $script:form
    if (-not $HeaderContainer) {
        [void]$script:form.Controls.Add($script:lstQSearch); $script:lstQSearch.BringToFront()
    }
    [void]$hdrHost.Controls.AddRange(@($script:lblCount, $script:btnTheme, $script:btnQSearch, $script:txtQSearch))
    $script:qsHdrHost = $hdrHost
    if (-not ('QsClickFilter' -as [type])) {
        Add-Type -ReferencedAssemblies "System.Windows.Forms" -TypeDefinition @"
using System;
using System.Windows.Forms;

public class QsClickFilter : IMessageFilter {
    public Action<IntPtr> OnClick;
    public bool PreFilterMessage(ref Message m) {
        if ((m.Msg == 0x201 || m.Msg == 0x204 || m.Msg == 0x207 || m.Msg == 0xA1 || m.Msg == 0xA4) && OnClick != null) OnClick(m.HWnd);
        return false;
    }
}
"@
    }
    if (-not $script:qsClickFilter) {
        $script:qsClickFilter = New-Object QsClickFilter
        $script:qsClickFilter.OnClick = [Action[IntPtr]]{
            param($h)
            try {
                if (-not $script:txtQSearch -or -not $script:txtQSearch.Visible) { return }
                $c = [System.Windows.Forms.Control]::FromHandle($h)
                foreach ($k in @($script:txtQSearch, $script:lstQSearch, $script:btnQSearch)) {
                    if ($c -and ($c -eq $k -or $k.Contains($c))) { return }
                }
                Hide-QuickSearch
            } catch {}
        }
        [System.Windows.Forms.Application]::AddMessageFilter($script:qsClickFilter)
    }
    $hdrHostRef = $hdrHost; $enTeteExterne = [bool]$HeaderContainer
    $btnThemeRef = $script:btnTheme; $btnQSearchRef = $script:btnQSearch; $txtQSearchRef = $script:txtQSearch; $lstQSearchRef = $script:lstQSearch
    $fnPositionQSL = Get-Item Function:\Position-QuickSearchList
    $hdrHost.Add_Resize({
        if ($enTeteExterne) { return }
        $btnThemeRef.Left = $hdrHostRef.Width - $btnThemeRef.Width - 12
        $btnQSearchRef.Left = $btnThemeRef.Left - 8 - $btnQSearchRef.Width
        $txtQSearchRef.Left = $btnQSearchRef.Left - $txtQSearchRef.Width - 6
        if ($lstQSearchRef.Visible) { & $fnPositionQSL.ScriptBlock }
    }.GetNewClosure())
    $script:toolbar = New-Object System.Windows.Forms.Panel; $script:toolbar.Dock = 'Fill'; $script:tbBorder = New-Border; [void]$script:toolbar.Controls.Add($script:tbBorder)
    $script:toolbar.AutoScroll = $true
    $script:btnSave = New-Object System.Windows.Forms.Button; $script:btnSave.Text = "💾 Enregistrer"; $script:btnSave.Left = 14; $script:btnSave.Top = 8; $script:btnSave.Width = 126; $script:btnSave.Height = 28; $script:btnSave.Enabled = $false; $script:btnSave.Add_Click({ Do-Save })
    $btnNew = New-Object System.Windows.Forms.Button; $btnNew.Text = "➕ Créer un poste..."; $btnNew.Left = 150; $btnNew.Top = 8; $btnNew.Width = 140; $btnNew.Height = 28; $btnNew.Add_Click({ Do-Create })
    $script:btnOpen = New-Object System.Windows.Forms.Button; $script:btnOpen.Text = "📂 Ouvrir..."; $script:btnOpen.Left = 300; $script:btnOpen.Top = 8; $script:btnOpen.Width = 104; $script:btnOpen.Height = 28; $script:btnOpen.Add_Click({ Do-Open })
    $btnDel = New-Object System.Windows.Forms.Button; $btnDel.Text = "🗑 Supprimer..."; $btnDel.Left = 528; $btnDel.Top = 8; $btnDel.Width = 102; $btnDel.Height = 28; $btnDel.Add_Click({ Do-Delete })
    $btnExportPoste = New-Object System.Windows.Forms.Button; $btnExportPoste.Text = "📤 Exporter..."; $btnExportPoste.Left = 640; $btnExportPoste.Top = 8; $btnExportPoste.Width = 104; $btnExportPoste.Height = 28; $btnExportPoste.Add_Click({ Do-ExportPoste })
    $btnRefreshPoste = New-Object System.Windows.Forms.Button; $btnRefreshPoste.Text = "↻ Rafraîchir"; $btnRefreshPoste.Left = 414; $btnRefreshPoste.Top = 8; $btnRefreshPoste.Width = 104; $btnRefreshPoste.Height = 28; $btnRefreshPoste.Add_Click({ Do-Refresh })
    $script:btnOpenLoc = New-Object System.Windows.Forms.Button; $script:btnOpenLoc.Text = "📁 Ouvrir l'emplacement"; $script:btnOpenLoc.Left = 170; $script:btnOpenLoc.Top = 317; $script:btnOpenLoc.Width = 164; $script:btnOpenLoc.Height = 26; $script:btnOpenLoc.Anchor = 'Top,Left'; $script:btnOpenLoc.Add_Click({ Do-OpenLocation })
    $btnFermer = New-Object System.Windows.Forms.Button; $btnFermer.Text = "✖ Fermer"; $btnFermer.Left = 754; $btnFermer.Top = 8; $btnFermer.Width = 84; $btnFermer.Height = 28; $btnFermer.Add_Click({ Do-Fermer })
    $toolbarCtrls = @($script:btnSave, $btnNew, $script:btnOpen, $btnRefreshPoste, $btnDel, $btnExportPoste, $btnFermer)
    $script:btnOpenBasic = New-Object System.Windows.Forms.Button; $script:btnOpenBasic.Text = "📄 Emplacement du basic"; $script:btnOpenBasic.Left = 510; $script:btnOpenBasic.Top = 317; $script:btnOpenBasic.Width = 170; $script:btnOpenBasic.Height = 26; $script:btnOpenBasic.Anchor = 'Top,Left'; $script:btnOpenBasic.Visible = $false; $script:btnOpenBasic.Add_Click({ Do-OpenBasic })
    $script:btnReboot = New-Object System.Windows.Forms.Button; $script:btnReboot.Text = "🔁 Redémarrer"; $script:btnReboot.Left = 848; $script:btnReboot.Top = 8; $script:btnReboot.Width = 130; $script:btnReboot.Height = 28; $script:btnReboot.Visible = $false; $script:btnReboot.Add_Click({ Do-Reboot })
    $script:lblReboot = New-Object System.Windows.Forms.Label; $script:lblReboot.AutoSize = $true; $script:lblReboot.Visible = $false; $script:lblReboot.Top = 38
    $script:msgReboot = New-MessageTemporaire $script:lblReboot {
        param($texte)
        $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
        $script:lblReboot.BackColor = $P.ToolbarBg
        $script:lblReboot.Left = if ($texte.Length -gt 45) { [Math]::Max(10, $script:toolbar.ClientSize.Width - $script:lblReboot.Width - 14) } else { $script:btnReboot.Left }
        $script:lblReboot.Top = 38
    }
    $toolbarCtrls += @($script:btnReboot, $script:lblReboot)
    if (-not $SuppressQuit) {
        $script:btnQuit = New-Object System.Windows.Forms.Button; $script:btnQuit.Text = "✕ Quitter  F12"; $script:btnQuit.Left = 988; $script:btnQuit.Top = 8; $script:btnQuit.Width = 124; $script:btnQuit.Height = 28; $script:btnQuit.Add_Click({ $script:form.Close() })
        $toolbarCtrls += $script:btnQuit
    }
    [void]$script:toolbar.Controls.AddRange($toolbarCtrls)
    $script:content = New-Object System.Windows.Forms.Panel; $script:content.Dock = 'Fill'
    $script:rech = New-Object System.Windows.Forms.GroupBox; $script:rech.Text = "🔍 Recherche"; $script:rech.Left = 14; $script:rech.Top = 4; $script:rech.Width = 666; $script:rech.Height = 92; $script:rech.Anchor = 'Top,Left,Right'
    $lblV = New-Object System.Windows.Forms.Label; $lblV.Text = "Ville :"; $lblV.Left = 12; $lblV.Top = 26; $lblV.Width = 45
    $script:cbV = New-Object System.Windows.Forms.ComboBox; $script:cbV.Left = 60; $script:cbV.Top = 23; $script:cbV.Width = 200; $script:cbV.DropDownStyle = 'DropDownList'
    $lblE = New-Object System.Windows.Forms.Label; $lblE.Text = "Établissement :"; $lblE.Left = 280; $lblE.Top = 26; $lblE.Width = 95
    $script:cbE = New-Object System.Windows.Forms.ComboBox; $script:cbE.Left = 378; $script:cbE.Top = 23; $script:cbE.Width = 264; $script:cbE.DropDownStyle = 'DropDownList'; $script:cbE.Anchor = 'Top,Left,Right'
    $lblS = New-Object System.Windows.Forms.Label; $lblS.Text = "N° de poste ou MAC :"; $lblS.Left = 12; $lblS.Top = 62; $lblS.Width = 130
    $script:txtSearch = New-Object System.Windows.Forms.TextBox; $script:txtSearch.Left = 146; $script:txtSearch.Top = 59; $script:txtSearch.Width = 300; $script:txtSearch.Anchor = 'Top,Left'
    $script:btnFind = New-Object System.Windows.Forms.Button; $script:btnFind.Text = "➤ Rechercher"; $script:btnFind.Top = 58; $script:btnFind.Width = 120; $script:btnFind.Height = 26; $script:btnFind.Anchor = 'Top,Right'; $script:btnFind.Add_Click({ Do-Find })
    $script:btnLibre = New-Object System.Windows.Forms.Button; $script:btnLibre.Text = "🔎 Poste libre..."; $script:btnLibre.Top = 58; $script:btnLibre.Width = 130; $script:btnLibre.Height = 26; $script:btnLibre.Anchor = 'Top,Right'; $script:btnLibre.Add_Click({ Show-PosteLibre })
    $grp = New-Object System.Windows.Forms.GroupBox; $grp.Text = "☎ Poste"; $grp.Left = 14; $grp.Top = 100; $grp.Width = 666; $grp.Height = 205; $grp.Anchor = 'Top,Left,Right'
    $script:lblBrand = New-Object System.Windows.Forms.Label; $script:lblBrand.Text = "Marque : —"; $script:lblBrand.Left = 16; $script:lblBrand.Top = 32; $script:lblBrand.Width = 220
    $lblIpTel = New-Object System.Windows.Forms.Label; $lblIpTel.Text = "IP téléphone :"; $lblIpTel.Left = 278; $lblIpTel.Top = 32; $lblIpTel.Width = 100; $lblIpTel.TextAlign = 'MiddleRight'
    $script:lnkIpTel = New-Object System.Windows.Forms.LinkLabel; $script:lnkIpTel.Left = 382; $script:lnkIpTel.Top = 32; $script:lnkIpTel.Width = 150; $script:lnkIpTel.TextAlign = 'MiddleLeft'
    $script:lnkIpTel.LinkColor = $(if (Get-EffDark) { $script:Dark.Accent } else { $script:Light.Accent }); $script:lnkIpTel.ActiveLinkColor = $script:lnkIpTel.LinkColor
    $script:lnkIpTel.Add_LinkClicked({ Open-TelephoneWeb $script:lnkIpTel.Text ([bool](-not $script:curPoste -or ($script:curPoste.Def -and $script:curPoste.Def.Folder))) })
    $script:qsTip.SetToolTip($script:lnkIpTel, "Dernière IP connue du téléphone (index) : ouvre https://<IP> (Polycom) ou http://<IP> (Yealink, FlyingVoice) dans le navigateur")
    $script:lblStatutTel = New-Object System.Windows.Forms.Label; $script:lblStatutTel.Left = 536; $script:lblStatutTel.Top = 32; $script:lblStatutTel.Width = 130; $script:lblStatutTel.TextAlign = 'MiddleLeft'
    $script:qsTip.SetToolTip($script:lblStatutTel, "Statut SIP du téléphone d'après le PBX (sip show peer) : en ligne, lent, hors ligne ou inconnu")
    Set-IpTelLabel ''
    $lblU = New-Object System.Windows.Forms.Label; $lblU.Text = "Numéro de poste :"; $lblU.Left = 16; $lblU.Top = 74; $lblU.Width = 130; $lblU.TextAlign = 'MiddleRight'
    $script:fUser = New-Object System.Windows.Forms.TextBox; $script:fUser.Left = 150; $script:fUser.Top = 71; $script:fUser.Width = 100; $script:fUser.Enabled = $false
    $lblM = New-Object System.Windows.Forms.Label; $lblM.Text = "MAC Address :"; $lblM.Left = 278; $lblM.Top = 74; $lblM.Width = 100; $lblM.TextAlign = 'MiddleRight'
    $script:fMac = New-Object System.Windows.Forms.TextBox; $script:fMac.Left = 382; $script:fMac.Top = 71; $script:fMac.Width = 100; $script:fMac.Enabled = $false
    $script:lblVersion = New-Object System.Windows.Forms.Label; $script:lblVersion.Text = "Version :"; $script:lblVersion.Left = 510; $script:lblVersion.Top = 74; $script:lblVersion.Width = 52; $script:lblVersion.TextAlign = 'MiddleRight'; $script:lblVersion.Visible = $false
    $script:cbVersion = New-Object System.Windows.Forms.ComboBox; $script:cbVersion.Left = 566; $script:cbVersion.Top = 71; $script:cbVersion.Width = 97; $script:cbVersion.DropDownStyle = 'DropDown'; $script:cbVersion.Enabled = $false; $script:cbVersion.Visible = $false
    $script:qsTip.SetToolTip($script:cbVersion, "Version du firmware Polycom (dossier modeles\ de l'établissement, ex. 6.4.7)")
    $lblP = New-Object System.Windows.Forms.Label; $lblP.Text = "SIP Secret :"; $lblP.Left = 16; $lblP.Top = 116; $lblP.Width = 130; $lblP.TextAlign = 'MiddleRight'
    $script:fPass = New-Object System.Windows.Forms.TextBox; $script:fPass.Left = 150; $script:fPass.Top = 113; $script:fPass.Width = 100; $script:fPass.Enabled = $false
    $lblSrv = New-Object System.Windows.Forms.LinkLabel; $lblSrv.Text = "IP serveur PBX :"; $lblSrv.Left = 278; $lblSrv.Top = 116; $lblSrv.Width = 100; $lblSrv.TextAlign = 'MiddleRight'
    $lblSrv.LinkBehavior = 'AlwaysUnderline'; $lblSrv.LinkColor = $(if (Get-EffDark) { $script:Dark.Accent } else { $script:Light.Accent }); $lblSrv.ActiveLinkColor = $lblSrv.LinkColor
    $lblSrv.Add_LinkClicked({ Open-PbxWeb $script:fSrv1.Text $script:fUser.Text })
    $script:qsTip.SetToolTip($lblSrv, "Ouvrir http://<IP> dans le navigateur")
    $script:fSrv1 = New-Object System.Windows.Forms.TextBox; $script:fSrv1.Left = 382; $script:fSrv1.Top = 113; $script:fSrv1.Width = 100; $script:fSrv1.Enabled = $false
    $script:lblHeadset = New-Object System.Windows.Forms.Label; $script:lblHeadset.Text = "Casque :"; $script:lblHeadset.Left = 510; $script:lblHeadset.Top = 116; $script:lblHeadset.Width = 52; $script:lblHeadset.TextAlign = 'MiddleRight'; $script:lblHeadset.Visible = $false
    $script:cbHeadset = New-Object System.Windows.Forms.ComboBox; $script:cbHeadset.Left = 566; $script:cbHeadset.Top = 113; $script:cbHeadset.Width = 97; $script:cbHeadset.DropDownStyle = 'DropDownList'; $script:cbHeadset.Enabled = $false; $script:cbHeadset.Visible = $false
    foreach ($nomCasque in $script:CasquesPolycom.Keys) { [void]$script:cbHeadset.Items.Add($nomCasque) }
    $script:qsTip.SetToolTip($script:cbHeadset, "Ajoute/retire les lignes de config du casque dans le fichier SIP (Polycom seulement)")
    $lblPv = New-Object System.Windows.Forms.Label; $lblPv.Text = "Ville :"; $lblPv.Left = 16; $lblPv.Top = 160; $lblPv.Width = 130; $lblPv.TextAlign = 'MiddleRight'
    $script:cbPv = New-Object System.Windows.Forms.ComboBox; $script:cbPv.Left = 150; $script:cbPv.Top = 157; $script:cbPv.Width = 150; $script:cbPv.DropDownStyle = 'DropDownList'; $script:cbPv.Enabled = $false
    $lblPe = New-Object System.Windows.Forms.Label; $lblPe.Text = "Établissement :"; $lblPe.Left = 310; $lblPe.Top = 160; $lblPe.Width = 100; $lblPe.TextAlign = 'MiddleRight'
    $script:cbPe = New-Object System.Windows.Forms.ComboBox; $script:cbPe.Left = 414; $script:cbPe.Top = 157; $script:cbPe.Width = 249; $script:cbPe.DropDownStyle = 'DropDownList'; $script:cbPe.Enabled = $false
    $script:qsTip.SetToolTip($script:cbPv, "Changer la ville ou l'établissement puis Enregistrer = déplacer les fichiers du poste")
    $script:qsTip.SetToolTip($script:cbPe, "Changer la ville ou l'établissement puis Enregistrer = déplacer les fichiers du poste")
    $script:cbPv.Add_SelectedIndexChanged({ On-PosteVilleChanged; Update-ChkReboot })
    $script:cbPe.Add_SelectedIndexChanged({ Update-ChkReboot })
    $btnCopies = @(
        @($script:fUser, 253, 70), @($script:fMac, 485, 70), @($script:fPass, 253, 112), @($script:fSrv1, 485, 112) |
        ForEach-Object { New-BoutonCopier $_[0] $_[1] $_[2] })
    [void]$grp.Controls.AddRange($btnCopies)
    [void]$grp.Controls.AddRange(@($script:lblBrand, $lblIpTel, $script:lnkIpTel, $script:lblStatutTel, $lblU, $script:fUser, $lblM, $script:fMac, $script:lblVersion, $script:cbVersion, $lblP, $script:fPass, $lblSrv, $script:fSrv1, $script:lblHeadset, $script:cbHeadset, $lblPv, $script:cbPv, $lblPe, $script:cbPe))
    $script:chkRebootAncien = New-Object System.Windows.Forms.CheckBox; $script:chkRebootAncien.Left = 16; $script:chkRebootAncien.Top = 182; $script:chkRebootAncien.Width = 640; $script:chkRebootAncien.Height = 20; $script:chkRebootAncien.Checked = $true; $script:chkRebootAncien.Visible = $false
    [void]$grp.Controls.Add($script:chkRebootAncien)
    $script:lblMaster = New-Object System.Windows.Forms.Label; $script:lblMaster.Text = "Fichier maître (<MAC>.cfg) :"
    $script:lblMaster.Left = 14; $script:lblMaster.Top = 320; $script:lblMaster.Width = 320; $script:lblMaster.Anchor = 'Top,Left'
    $script:tbMaster = New-Object System.Windows.Forms.TextBox
    $script:tbMaster.Multiline = $true; $script:tbMaster.ReadOnly = $true; $script:tbMaster.AcceptsReturn = $true; $script:tbMaster.AcceptsTab = $true
    $script:tbMaster.ScrollBars = 'Vertical'; $script:tbMaster.WordWrap = $true; $script:tbMaster.Font = New-Object System.Drawing.Font("Consolas", 9.5)
    $script:tbMaster.Left = 14; $script:tbMaster.Top = 350; $script:tbMaster.Width = 320; $script:tbMaster.Height = 200
    $script:tbMaster.Anchor = 'Top,Left'; $script:tbMaster.Enabled = $false
    $script:tbMaster.Add_TextChanged({ Sync-BoxToFields; Update-RawValidity })
    $script:lblRaw = New-Object System.Windows.Forms.Label; $script:lblRaw.Text = "Fichier SIP (<MAC>-basic.cfg) — synchronisé avec les champs ci-dessus :"
    $script:lblRaw.Left = 344; $script:lblRaw.Top = 320; $script:lblRaw.Width = 336; $script:lblRaw.Anchor = 'Top,Left'
    $script:tbRaw = New-Object System.Windows.Forms.TextBox
    $script:tbRaw.Multiline = $true; $script:tbRaw.AcceptsReturn = $true; $script:tbRaw.AcceptsTab = $true
    $script:tbRaw.ScrollBars = 'Vertical'; $script:tbRaw.WordWrap = $true; $script:tbRaw.Font = New-Object System.Drawing.Font("Consolas", 9.5)
    $script:tbRaw.Left = 344; $script:tbRaw.Top = 350; $script:tbRaw.Width = 336; $script:tbRaw.Height = 200
    $script:tbRaw.Anchor = 'Top,Left'; $script:tbRaw.Enabled = $false
    $script:tbRaw.Add_TextChanged({ Sync-BoxToFields; Update-RawValidity })
    $script:lblRawStatus = New-Object System.Windows.Forms.Label; $script:lblRawStatus.Text = ""
    $script:lblRawStatus.Left = 14; $script:lblRawStatus.Top = 594; $script:lblRawStatus.Width = 666; $script:lblRawStatus.Height = 16
    $script:lblRawStatus.Anchor = 'Left,Right'; $script:lblRawStatus.AutoEllipsis = $true
    $script:placeRawBoxes = {
        if ($script:content.Width -lt 300 -or $script:content.Height -lt 100) { return }
        $avail = $script:content.Width - 14 - 14 - 10
        if ($avail -lt 100) { return }
        $colW = [int]($avail / 2)
        $script:lblMaster.Width = $colW - 170; $script:tbMaster.Width = $colW
        $script:btnOpenLoc.Left = 14 + $colW - $script:btnOpenLoc.Width
        $rightX = 14 + $colW + 10; $rightW = $script:content.Width - $rightX - 14
        $script:lblRaw.Left = $rightX; $script:lblRaw.Width = $rightW - 176
        $script:btnOpenBasic.Left = $rightX + $rightW - $script:btnOpenBasic.Width
        $script:tbRaw.Left = $rightX; $script:tbRaw.Width = $rightW
        $margeBas = 8
        $script:lblRawStatus.Top = $script:content.Height - $script:lblRawStatus.Height - 4
        $hauteur = $script:lblRawStatus.Top - $script:tbMaster.Top - $margeBas
        if ($hauteur -lt 60) { $hauteur = 60 }
        $script:tbMaster.Height = $hauteur
        $script:tbRaw.Height = $hauteur
    }
    $script:content.Add_Resize($script:placeRawBoxes)
    [void]$script:rech.Controls.AddRange(@($lblV, $script:cbV, $lblE, $script:cbE, $lblS, $script:txtSearch, $script:btnFind, $script:btnLibre))
    [void]$script:content.Controls.AddRange(@($script:rech, $grp, $script:lblMaster, $script:tbMaster, $script:lblRaw, $script:tbRaw, $script:lblRawStatus, $script:btnOpenLoc, $script:btnOpenBasic))
    if ($HeaderContainer) { $tbl.Controls.Add($script:toolbar, 0, 0); $tbl.Controls.Add($script:content, 0, 1) }
    else { $tbl.Controls.Add($script:hdr, 0, 0); $tbl.Controls.Add($script:toolbar, 0, 1); $tbl.Controls.Add($script:content, 0, 2) }
    $script:form.Controls.Add($tbl); $script:form.Controls.Add($script:status)
    if (-not $SuppressMenu) { $script:form.Controls.Add($script:menu) }
    $script:placeSearchBtns = { if ($script:content.Width -lt 340) { return }; $script:btnLibre.Left = $script:content.Width - 46 - $script:btnLibre.Width; $script:btnFind.Left = $script:btnLibre.Left - 8 - $script:btnFind.Width; $w = $script:btnFind.Left - $script:txtSearch.Left - 12; if ($w -gt 40) { $script:txtSearch.Width = $w } }
    $script:content.Add_Resize($script:placeSearchBtns)
    $script:cbV.Add_SelectedIndexChanged({ On-VilleChanged }); $script:cbE.Add_SelectedIndexChanged({ On-EtabChanged })
    $script:txtSearch.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; Do-Find } })
    $script:fMac.Add_TextChanged({ Validate-MacField; Update-ChkReboot })
    $script:fUser.Add_TextChanged({ Validate-UserField; Sync-FieldsToBox; Update-ChkReboot })
    $script:fPass.Add_TextChanged({ Sync-FieldsToBox })
    $script:fSrv1.Add_TextChanged({ Validate-IpField; Sync-FieldsToBox; Update-ChkReboot })
    $script:cbVersion.Add_TextChanged({ Sync-VersionToMaster })
    $script:cbHeadset.Add_SelectedIndexChanged({ Sync-CasqueToBox })
    $script:formSuppressQuit = [bool]$SuppressQuit
    $script:form.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F12) {
            if ($script:formSuppressQuit) { if ($script:HubForm) { $script:HubForm.Close() } }
            else { $script:form.Close() }
            $e.Handled = $true
        }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F1) { Show-Help; $e.Handled = $true }
    })
    Write-Log "Build-MainForm : debut Load-Villes (scan des sources -- $($script:Sources.Count) racine(s))"
    Load-Villes
    Write-Log "Build-MainForm : fin Load-Villes ($($script:cbV.Items.Count) ville(s) trouvee(s))"
    if ($script:cbV.Items.Count -eq 0) { Msg "Aucune ville dans la liste (menu Fichier > Villes...)." $script:APPNAME 'Warning' }
    Clear-Fields
    $script:form.Add_Load({
            $Ecrans = [System.Windows.Forms.Screen]::AllScreens
            $EcranCible = if (($Ecran -ge 1) -and ($Ecran -le $Ecrans.Count)) { $Ecrans[$Ecran - 1] } else { [System.Windows.Forms.Screen]::PrimaryScreen }
            $wa = $EcranCible.WorkingArea
            if ($PleinEcran) {
                $script:form.WindowState = [System.Windows.Forms.FormWindowState]::Maximized
                $script:form.Location = $wa.Location
            } else {
                $script:form.Location = New-Object System.Drawing.Point([int]($wa.X + ($wa.Width - $script:form.Width) / 2), [int]($wa.Y + ($wa.Height - $script:form.Height) / 2))
            }
            & $script:placeSearchBtns
            & $script:placeRawBoxes
            $script:statusLbl.Text = "Choisis une ville, un établissement, puis cherche un poste — ou Ouvrir un fichier."
        })
    Apply-Theme
    return $script:form
}
$script:RacSTAGE    = ""
$script:RacAPPNAME  = "Raccourci"
$script:RacAPPTITLE = if ($script:RacSTAGE) { "$($script:RacSTAGE) - $($script:RacAPPNAME)" } else { $script:RacAPPNAME }
$script:RacTypes = @('texte', 'numérique', 'binaire')
$script:RacColsFixes = @('fn', 'ln', 'ct', 'sd')
$script:RacCtrlsOn = $true

function Get-RacDefaut([string]$nom, [string]$type) {
    if ($nom -in 'fn', 'ln', 'ct') { return ' ' }
    if ($nom -eq 'sd') { return '' }
    if ($nom -eq 'rt') { return 'ringerdefault' }
    if ($type -eq 'texte') { '' } else { '0' }
}

function Get-RacLargeur([string]$nom, [string]$type) {
    switch ($nom) { 'fn' { return 220 } 'ln' { return 220 } 'ct' { return 220 } 'rt' { return 180 } }
    if ($type -eq 'texte') { 150 } else { 55 }
}

function Set-RacSpec($spec) {
    $script:RacSpec = @($spec)
    $script:RacCOLS = @($spec | ForEach-Object { $_[0] })
    $script:RacWIDTHS = @($spec | ForEach-Object { Get-RacLargeur $_[0] $_[1] })
    $script:RacDEFS = @($spec | ForEach-Object { Get-RacDefaut $_[0] $_[1] })
}

function Initialize-RacColonnes {
    $spec = @(@('fn', 'texte'), @('ln', 'texte'), @('ct', 'texte'), @('sd', 'numérique'), @('rt', 'texte'), @('ol', 'binaire'), @('ad', 'binaire'),
              @('ar', 'binaire'), @('bw', 'binaire'), @('bb', 'binaire'), @('loc', 'binaire'))
    $f = Join-Path $script:ConfigDir 'RacColonnes.json'
    try {
        if (Test-Path -LiteralPath $f) {
            $lu = @((Read-Text $f | ConvertFrom-Json).Colonnes | ForEach-Object { , @([string]$_[0], [string]$_[1]) })
            $noms = @($lu | ForEach-Object { $_[0] })
            if (@($script:RacColsFixes | Where-Object { $noms -notcontains $_ }).Count -eq 0 -and @($lu | Where-Object { $script:RacTypes -notcontains $_[1] }).Count -eq 0) { $spec = $lu }
        }
    } catch { }
    Set-RacSpec $spec
}
Initialize-RacColonnes
$script:RacLastDir  = ""
$script:RacModified = $false
$script:RacUndoStack = New-Object System.Collections.Generic.List[Object]
$script:RacDragSrc  = -1
$script:RacDragBox  = [System.Drawing.Rectangle]::Empty
$script:RacThemePref = "Light"
$script:RacDarkMode  = $false
$script:RacPalette   = $null
$script:RacThemeBindings   = New-Object System.Collections.Generic.List[Object]
$script:RacThemedButtons   = New-Object System.Collections.Generic.List[Object]
$script:RacThemedTextBoxes = New-Object System.Collections.Generic.List[Object]
$script:RacLightPalette = @{
    FormBg = C 241 243 246; HeaderBg = C 248 249 251; HeaderBorder = C 225 228 232
    ToolbarBg = C 238 241 245; ToolbarBorder = C 225 228 232; Separator = C 225 228 232
    SearchBg = C 248 249 251; SearchBorder = C 210 214 220
    StatusBg = C 243 244 246; StatusText = C 90 98 110
    Text = C 42 47 54; MutedText = C 108 117 130; GroupLabel = C 90 98 110
    ButtonBg = C 251 252 253; ButtonBorder = C 174 184 198; ButtonHover = C 232 241 253; ButtonPressed = C 204 224 244
    ButtonDisabledBg = C 251 252 253; ButtonDisabledText = C 138 147 160
    InputBg = C 251 252 253; InputDisabledBg = C 244 245 247; InputDisabledText = C 160 166 174
    GridBg = C 249 250 252; GridAltRow = C 242 244 247; GridLine = C 224 227 231; GridHeaderBg = C 240 242 245
    GridSelectionBg = C 61 126 191; GridSelectionText = C 255 255 255
    DangerAccent = C 196 43 43
    Accent = C 0 120 212
}
$script:RacDarkPalette = @{
    FormBg = C 32 32 32; HeaderBg = C 32 32 32; HeaderBorder = C 58 58 58
    ToolbarBg = C 38 38 38; ToolbarBorder = C 58 58 58; Separator = C 58 58 58
    SearchBg = C 42 42 42; SearchBorder = C 74 74 74
    StatusBg = C 24 24 24; StatusText = C 170 170 170
    Text = C 232 232 232; MutedText = C 154 154 154; GroupLabel = C 140 140 140
    ButtonBg = C 51 51 51; ButtonBorder = C 115 115 115; ButtonHover = C 62 62 62; ButtonPressed = C 42 42 42
    ButtonDisabledBg = C 51 51 51; ButtonDisabledText = C 140 140 140
    InputBg = C 42 42 42; InputDisabledBg = C 38 38 38; InputDisabledText = C 120 120 120
    GridBg = C 30 30 30; GridAltRow = C 38 38 38; GridLine = C 58 58 58; GridHeaderBg = C 48 48 48
    GridSelectionBg = C 0 120 212; GridSelectionText = C 255 255 255
    DangerAccent = C 255 130 130
}

function Test-RacSystemDarkMode {
    try {
        $val = Get-ItemPropertyValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -ErrorAction Stop
        return ($val -eq 0)
    } catch {
        return $false
    }
}

function Get-RacEffectiveDarkMode {
    switch ($script:RacThemePref) {
        "Dark"  { return $true }
        "Light" { return $false }
        default { return (Test-RacSystemDarkMode) }
    }
}

function Get-RacThemeButtonText {
    $modeLabel = switch ($script:RacThemePref) {
        "Light" { "Clair" }
        "Dark"  { "Sombre" }
        default { "Système" }
    }
    return "Thème : $modeLabel"
}

function Register-RacTheme($ctrl, [string]$prop, [string]$key) {
    [void]$script:RacThemeBindings.Add([PSCustomObject]@{ Control = $ctrl; Prop = $prop; Key = $key })
    $ctrl.$prop = $script:RacPalette[$key]
}

function Update-RacButtonTheme($btn) {
    if ($btn.Enabled) {
        $btn.BackColor = $script:RacPalette['ButtonBg']
        $btn.ForeColor = $script:RacPalette['Text']
    } else {
        $btn.BackColor = $script:RacPalette['ButtonDisabledBg']
        $btn.ForeColor = $script:RacPalette['ButtonDisabledText']
    }
    $btn.FlatAppearance.BorderColor = $script:RacPalette['ButtonBorder']
    $btn.FlatAppearance.MouseOverBackColor = $script:RacPalette['ButtonHover']
    $btn.FlatAppearance.MouseDownBackColor = $script:RacPalette['ButtonPressed']
}

function Register-RacFlatButton($btn) {
    [void]$script:RacThemedButtons.Add($btn)
    Update-RacButtonTheme $btn
    Set-BoutonArrondi $btn
    return $btn
}

function Update-RacTextBoxTheme($txb) {
    $txb.BorderStyle = 'FixedSingle'
    if ($txb.Enabled) {
        $txb.BackColor = $script:RacPalette['InputBg']
        $txb.ForeColor = $script:RacPalette['Text']
    } else {
        $txb.BackColor = $script:RacPalette['InputDisabledBg']
        $txb.ForeColor = $script:RacPalette['InputDisabledText']
    }
}

function Register-RacTextBox($txb) {
    [void]$script:RacThemedTextBoxes.Add($txb)
    Update-RacTextBoxTheme $txb
    return $txb
}

function Build-RacChecks($visibles) {
    $p = $script:RacTbPanel
    foreach ($c in (@($script:RacChecks) + @($script:RacColBtns))) {
        if ($c) { $p.Controls.Remove($c); [void]$script:RacThemedButtons.Remove($c); $c.Dispose() }
    }
    $script:RacChecks = New-Object 'System.Windows.Forms.CheckBox[]' $script:RacCOLS.Count
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) {
        $chk = New-Object System.Windows.Forms.CheckBox
        $chk.Text = $script:RacCOLS[$i]
        $chk.Checked = ($null -eq $visibles) -or ($visibles -contains $script:RacCOLS[$i])
        $chk.Appearance = 'Button'; $chk.FlatStyle = 'Flat'; $chk.FlatAppearance.BorderSize = 1; $chk.TextAlign = 'MiddleCenter'
        $chk.Width = 50; $chk.Height = 26; $chk.Left = 8 + $i * 53; $chk.Top = $script:RacYCol + 16
        $chk.Enabled = $script:RacCtrlsOn
        $chk.Tag = $i
        $chk.Add_CheckedChanged({
            param($sender, $e)
            $col = [int]$sender.Tag
            $script:RacGrid.Columns[$col].Visible = $sender.Checked
            Update-RacCheckboxColors
            Set-RacStatus "Colonne « $($script:RacCOLS[$col]) » $(if ($sender.Checked) { 'affichée' } else { 'masquée' })"
        })
        $script:RacChecks[$i] = $chk
        [void]$p.Controls.Add($chk)
    }
    $x = 8 + $script:RacCOLS.Count * 53 + 6
    $script:RacColBtns = @()
    foreach ($d in @(@('+', 'Invoke-RacAjouterColonne', 'Ajouter une colonne (texte, numérique ou binaire)'), @('−', 'Invoke-RacRetirerColonne', 'Retirer une colonne'))) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $d[0]; $b.Width = 34; $b.Height = 26; $b.Left = $x; $b.Top = $script:RacYCol + 16; $b.Tag = $d[1]
        Register-RacFlatButton $b | Out-Null
        $b.Add_Click({ param($sender, $e) & $sender.Tag })
        if ($script:qsTip) { $script:qsTip.SetToolTip($b, $d[2]) }
        [void]$p.Controls.Add($b)
        $script:RacColBtns += $b
        $x += 39
    }
    Update-RacCheckboxColors
}

function Show-RacColonneDialog([string]$titre, [bool]$avecNom, [string[]]$choix) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $w = 360
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $titre; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterParent'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.BackColor = $P.FormBg
    $y = 15; $tb = $null
    if ($avecNom) {
        $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = "Nom :"; $lbl.Left = 12; $lbl.Top = $y + 3; $lbl.Width = 60; $lbl.ForeColor = $P.Text; $f.Controls.Add($lbl)
        $tb = New-Object System.Windows.Forms.TextBox; $tb.Left = 80; $tb.Top = $y; $tb.Width = 200; $tb.BackColor = $P.Input; $tb.ForeColor = $P.Text; $f.Controls.Add($tb)
        $y += 36
    }
    $radios = New-Object System.Collections.Generic.List[object]
    foreach ($c in $choix) {
        $rb = New-Object System.Windows.Forms.RadioButton
        $rb.Text = $c; $rb.Left = 12; $rb.Top = $y; $rb.Width = $w - 24; $rb.ForeColor = $P.Text; $rb.Checked = ($radios.Count -eq 0)
        $f.Controls.Add($rb); $radios.Add($rb); $y += 26
    }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "✔ OK"; $ok.DialogResult = 'OK'; $ok.Left = $w - 190; $ok.Top = $y + 8; $ok.Width = 80; $ok.Height = 28
    $ca = New-Object System.Windows.Forms.Button; $ca.Text = "✖ Annuler"; $ca.DialogResult = 'Cancel'; $ca.Left = $w - 100; $ca.Top = $y + 8; $ca.Width = 80; $ca.Height = 28
    foreach ($b in @($ok, $ca)) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text; $f.Controls.Add($b) }
    $f.AcceptButton = $ok; $f.CancelButton = $ca
    $f.ClientSize = New-Object System.Drawing.Size($w, ($y + 54))
    if ($f.ShowDialog((Get-AppOwner)) -ne 'OK') { return $null }
    $sel = @($radios | Where-Object { $_.Checked })[0].Text
    return @{ Nom = $(if ($tb) { $tb.Text.Trim().ToLower() } else { '' }); Choix = $sel }
}

function Edit-RacColonnes($newSpec, [string]$message) {
    $anciennes = @($script:RacCOLS)
    $visibles = @(for ($i = 0; $i -lt $anciennes.Count; $i++) { if ($script:RacGrid.Columns[$i].Visible) { $anciennes[$i] } })
    $lignes = @(foreach ($row in $script:RacGrid.Rows) {
        $h = @{}
        for ($i = 0; $i -lt $anciennes.Count; $i++) { $h[$anciennes[$i]] = Get-RacCellText $row $i }
        , $h
    })
    Set-RacSpec $newSpec
    $script:RacGrid.Rows.Clear(); $script:RacGrid.Columns.Clear()
    Add-RacGridColumns
    foreach ($h in $lignes) {
        $vals = [object[]]@(for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { if ($h.ContainsKey($script:RacCOLS[$i])) { $h[$script:RacCOLS[$i]] } else { $script:RacDEFS[$i] } })
        [void]$script:RacGrid.Rows.Add($vals)
    }
    $vis = $visibles + @($script:RacCOLS | Where-Object { $anciennes -notcontains $_ })
    $script:RacUndoStack.Clear()
    Build-RacChecks $vis
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $script:RacGrid.Columns[$i].Visible = ($vis -contains $script:RacCOLS[$i]) }
    try {
        $json = '{"Colonnes": [' + (($script:RacSpec | ForEach-Object { '["' + $_[0] + '", "' + $_[1] + '"]' }) -join ', ') + ']}'
        Write-Text (Join-Path $script:ConfigDir 'RacColonnes.json') $json
    } catch { Msg "Impossible d'enregistrer la liste des colonnes (RacColonnes.json)." "Colonnes" 'Warning' }
    Update-RacFilter
    Update-RacRowCount
    if ($lignes.Count -gt 0) { Set-RacModified }
    Set-RacStatus $message
}

function Invoke-RacAjouterColonne {
    $r = Show-RacColonneDialog "Ajouter une colonne — nom et type" $true $script:RacTypes
    if (-not $r) { return }
    $nom = $r.Nom
    if ($nom -cnotmatch '^[a-z][a-z0-9_]*$') { Msg "Nom invalide : lettres minuscules, chiffres et _ seulement, en commençant par une lettre (c'est le nom de la balise XML)." "Ajouter une colonne" 'Warning'; return }
    if ($script:RacCOLS -contains $nom) { Msg "La colonne « $nom » existe déjà." "Ajouter une colonne" 'Warning'; return }
    Edit-RacColonnes (@($script:RacSpec) + , @($nom, $r.Choix)) "Colonne « $nom » ($($r.Choix)) ajoutée"
}

function Invoke-RacRetirerColonne {
    $r = Show-RacColonneDialog "Retirer une colonne" $false @($script:RacCOLS)
    if (-not $r) { return }
    $nom = $r.Choix
    if ($script:RacColsFixes -contains $nom) { Msg "La colonne « $nom » est obligatoire (le logiciel s'en sert) : elle ne peut pas être retirée." "Retirer une colonne" 'Warning'; return }
    $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Retirer la colonne « $nom » ?`r`nElle ne sera plus lue ni écrite dans les fichiers raccourci.", "Retirer une colonne", 'YesNo', 'Warning', 'Button2')
    if ($rep -ne 'Yes') { return }
    Edit-RacColonnes @($script:RacSpec | Where-Object { $_[0] -ne $nom }) "Colonne « $nom » retirée"
}

function Update-RacCheckboxColors {
    if (-not $script:RacChecks) { return }
    foreach ($chk in $script:RacChecks) {
        if (-not $chk) { continue }
        $chk.BackColor = $script:RacPalette['ButtonBg']
        $chk.FlatAppearance.BorderColor = $script:RacPalette['ButtonBorder']
        $chk.FlatAppearance.CheckedBackColor = $script:RacPalette['ButtonPressed']
        $chk.FlatAppearance.MouseOverBackColor = $script:RacPalette['ButtonHover']
        $chk.ForeColor = if ($chk.Enabled) { $script:RacPalette['Text'] } else { $script:RacPalette['ButtonDisabledText'] }
    }
}

function Apply-RacGridTheme {
    if (-not $script:RacGrid) { return }
    $script:RacGrid.BackgroundColor = $script:RacPalette['GridBg']
    $script:RacGrid.GridColor = $script:RacPalette['GridLine']
    $script:RacGrid.EnableHeadersVisualStyles = $false
    $script:RacGrid.DefaultCellStyle.BackColor = $script:RacPalette['GridBg']
    $script:RacGrid.DefaultCellStyle.ForeColor = $script:RacPalette['Text']
    $script:RacGrid.DefaultCellStyle.SelectionBackColor = $script:RacPalette['GridSelectionBg']
    $script:RacGrid.DefaultCellStyle.SelectionForeColor = $script:RacPalette['GridSelectionText']
    $script:RacGrid.AlternatingRowsDefaultCellStyle.BackColor = $script:RacPalette['GridAltRow']
    $script:RacGrid.AlternatingRowsDefaultCellStyle.ForeColor = $script:RacPalette['Text']
    $script:RacGrid.AlternatingRowsDefaultCellStyle.SelectionBackColor = $script:RacPalette['GridSelectionBg']
    $script:RacGrid.AlternatingRowsDefaultCellStyle.SelectionForeColor = $script:RacPalette['GridSelectionText']
    $script:RacGrid.ColumnHeadersDefaultCellStyle.BackColor = $script:RacPalette['GridHeaderBg']
    $script:RacGrid.ColumnHeadersDefaultCellStyle.ForeColor = $script:RacPalette['Text']
    $script:RacGrid.RowHeadersDefaultCellStyle.BackColor = $script:RacPalette['GridBg']
}

function Sync-RacControlStates {
    foreach ($binding in $script:RacThemeBindings) { $binding.Control.($binding.Prop) = $script:RacPalette[$binding.Key] }
    foreach ($b in $script:RacThemedButtons) { Update-RacButtonTheme $b }
    foreach ($t in $script:RacThemedTextBoxes) { Update-RacTextBoxTheme $t }
    Update-RacCheckboxColors
    Apply-RacGridTheme
    if ($script:RacBtnTheme) { $script:RacBtnTheme.Text = Get-RacThemeButtonText }
}

function Set-RacTheme {
    $script:RacDarkMode = Get-RacEffectiveDarkMode
    $script:RacPalette = if ($script:RacDarkMode) { $script:RacDarkPalette } else { $script:RacLightPalette }
    Sync-RacControlStates
}

function Get-RacColIndex([string]$key) { [Array]::IndexOf($script:RacCOLS, $key) }

function Get-RacCellText($row, [int]$col) {
    $v = $row.Cells[$col].Value
    if ($null -eq $v) { "" } else { $v.ToString() }
}

function New-RacRowValues { [object[]]$script:RacDEFS.Clone() }

function Set-RacStatus([string]$msg) { $script:RacStatusLbl.Text = $msg }

function Set-RacModified {
    if (-not $script:RacModified) {
        $script:RacModified = $true
        $script:RacForm.Text = "$($script:RacAPPTITLE)  ●"
    }
}

function Set-RacClean {
    $script:RacModified = $false
    $script:RacForm.Text = "$script:RacAPPTITLE"
}

function Update-RacRowCount {
    $n = $script:RacGrid.Rows.Count
    $script:RacLblRows.Text = if ($n -eq 1) { "1 entrée" } else { "$n entrées" }
}

function Get-RacManagedControls {
    @($script:RacBtnSave, $script:RacBtnImport, $script:RacBtnInsert, $script:RacBtnDup, $script:RacBtnDel,
      $script:RacBtnCfg, $script:RacBtnExpFichier, $script:RacBtnExp, $script:RacBtnBw1, $script:RacBtnBw0, $script:RacBtnSel1, $script:RacBtnSel0)
}

function Set-RacControlsEnabled([bool]$enabled) {
    foreach ($b in Get-RacManagedControls) { if ($b) { $b.Enabled = $enabled } }
    if ($script:RacTxbMac)    { $script:RacTxbMac.Enabled    = $enabled }
    if ($script:RacTxbSearch) { $script:RacTxbSearch.Enabled = $enabled }
    $script:RacCtrlsOn = $enabled
    if ($script:RacChecks)    { foreach ($c in $script:RacChecks) { if ($c) { $c.Enabled = $enabled } } }
    Sync-RacControlStates
}

function Set-RacColumnWidths {
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $script:RacGrid.Columns[$i].Width = $script:RacWIDTHS[$i] }
}

function Sync-RacColumnChecks($visible) {
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) {
        $vis = $visible.Contains($script:RacCOLS[$i])
        $script:RacGrid.Columns[$i].Visible = $vis
        $script:RacChecks[$i].Checked = $vis
    }
    Update-RacCheckboxColors
}

function Set-RacAllColumnsVisible {
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) {
        $script:RacChecks[$i].Checked = $true
        $script:RacGrid.Columns[$i].Visible = $true
    }
    Update-RacCheckboxColors
}

function Set-RacGridRows($rowsData) {
    $script:RacGrid.Rows.Clear()
    foreach ($vals in $rowsData) { [void]$script:RacGrid.Rows.Add([object[]]$vals) }
}

function Update-RacFilter {
    $text = $script:RacTxbSearch.Text
    if ($null -eq $text) { $text = "" }
    $text = $text.Trim().ToLower()
    $fn = Get-RacColIndex "fn"; $ln = Get-RacColIndex "ln"; $ct = Get-RacColIndex "ct"
    $visible = 0
    foreach ($row in $script:RacGrid.Rows) {
        if ($text.Length -eq 0) {
            $row.Visible = $true
            $visible++
        } else {
            $match = (Get-RacCellText $row $fn).ToLower().Contains($text) -or
                     (Get-RacCellText $row $ln).ToLower().Contains($text) -or
                     (Get-RacCellText $row $ct).ToLower().Contains($text)
            $row.Visible = $match
            if ($match) { $visible++ }
        }
    }
    if ($text.Length -eq 0) {
        $script:RacLblCount.Text = ""
    } else {
        $total  = $script:RacGrid.Rows.Count
        $plural = if ($visible -gt 1) { "s" } else { "" }
        $script:RacLblCount.Text = "$visible / $total résultat$plural"
    }
}

function Sort-RacGridBy([int]$colIndex, [bool]$ascending) {
    $numeric = ($script:RacSpec[$colIndex][1] -eq 'numérique')
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($r in $script:RacGrid.Rows) {
        $vals = New-Object object[] $script:RacCOLS.Count
        for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $vals[$i] = Get-RacCellText $r $i }
        $rows.Add($vals)
    }
    $sb = {
        param($x, $y)
        $sx = $x[$colIndex]; $sy = $y[$colIndex]
        if ($numeric) {
            $ax = 0; $ay = 0
            if ([int]::TryParse($sx, [ref]$ax) -and [int]::TryParse($sy, [ref]$ay)) {
                return $ax.CompareTo($ay)
            }
        }
        return [string]::Compare($sx, $sy, [System.StringComparison]::CurrentCulture)
    }
    $rows.Sort([Comparison[Object]]$sb)
    if (-not $ascending) { $rows.Reverse() }
    Set-RacGridRows $rows
}

# Contenu de la grille Raccourci, pour une étape d'annulation.
function Get-RacSnapshot {
    $snap = New-Object System.Collections.Generic.List[object]
    foreach ($r in $script:RacGrid.Rows) {
        $vals = New-Object object[] $script:RacCOLS.Count
        for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $vals[$i] = Get-RacCellText $r $i }
        $snap.Add($vals)
    }
    , $snap
}

function Invoke-RacSnapshot($snap = $null) {
    if ($null -eq $snap) { $snap = Get-RacSnapshot }
    $script:RacUndoStack.Add($snap)
    if ($script:RacUndoStack.Count -gt 200) { $script:RacUndoStack.RemoveAt(0) }
}

# Copie les lignes sélectionnées, sans les colonnes vides (valeurs séparées par une tabulation).
function Copy-RacLignes {
    $colonnes = @($script:RacGrid.Columns | Where-Object { $_.Visible } | Sort-Object DisplayIndex)
    $lignes = @(foreach ($r in @($script:RacGrid.SelectedRows | Sort-Object Index)) {
            $t = @(foreach ($c in $colonnes) { $v = "$($r.Cells[$c.Index].Value)".Trim(); if ($v) { $v } }) -join "`t"
            if ($t) { $t }
        })
    if (-not $lignes.Count) { return }
    try {
        [System.Windows.Forms.Clipboard]::SetText($lignes -join "`r`n")
        Set-RacStatus $(if ($lignes.Count -eq 1) { "1 ligne copiée" } else { "$($lignes.Count) lignes copiées" })
    } catch { Set-RacStatus "Copie impossible : presse-papiers occupé" }
}

function Invoke-RacUndo {
    if ($script:RacUndoStack.Count -eq 0) { Set-RacStatus "Rien à annuler"; return }
    $snap = $script:RacUndoStack[$script:RacUndoStack.Count - 1]
    $script:RacUndoStack.RemoveAt($script:RacUndoStack.Count - 1)
    foreach ($c in $script:RacGrid.Columns) { $c.HeaderCell.SortGlyphDirection = [System.Windows.Forms.SortOrder]::None }
    Set-RacGridRows $snap
    Update-RacFilter
    Update-RacRowCount
    Set-RacModified
    $n = $script:RacUndoStack.Count
    $plural = if ($n -ne 1) { "s" } else { "" }
    Set-RacStatus "Annulé  —  $n action$plural restante$plural"
}

function Get-RacValidationIssues {
    $issues = New-Object System.Collections.Generic.List[string]
    $sdSeen = @{}
    $fi = Get-RacColIndex "fn"; $li = Get-RacColIndex "ln"; $si = Get-RacColIndex "sd"
    for ($r = 0; $r -lt $script:RacGrid.Rows.Count; $r++) {
        $row = $script:RacGrid.Rows[$r]
        $fn = (Get-RacCellText $row $fi).Trim()
        $ln = (Get-RacCellText $row $li).Trim()
        if ($fn.Length -eq 0 -and $ln.Length -eq 0) {
            $issues.Add("Ligne $($r + 1) : fn et ln sont tous les deux vides")
        }
        $sd = (Get-RacCellText $row $si).Trim()
        if ($sdSeen.ContainsKey($sd)) {
            $issues.Add("SD '$sd' en double  (lignes $($sdSeen[$sd] + 1) et $($r + 1))")
        } else {
            $sdSeen[$sd] = $r
        }
    }
    return $issues
}

function Import-RacDirectoryXml([string]$fname) {
    $doc = New-Object System.Xml.XmlDocument
    $doc.Load($fname)
    $items = $doc.SelectNodes("//item")
    $seen = New-Object System.Collections.Generic.HashSet[string]
    foreach ($item in $items) {
        foreach ($child in $item.ChildNodes) {
            if ((Get-RacColIndex $child.Name) -ge 0) { [void]$seen.Add($child.Name) }
        }
    }
    $script:RacGrid.Rows.Clear()
    foreach ($item in $items) {
        $vals = New-Object object[] $script:RacCOLS.Count
        for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) {
            $node = $item.SelectSingleNode($script:RacCOLS[$i])
            $v = if ($node) { $node.InnerText } else { $null }
            $vals[$i] = if (-not [string]::IsNullOrWhiteSpace($v)) { $v } else { $script:RacDEFS[$i] }
        }
        [void]$script:RacGrid.Rows.Add($vals)
    }
    Sync-RacColumnChecks $seen
    Sort-RacGridBy (Get-RacColIndex "sd") $true
    $script:RacGrid.Columns[(Get-RacColIndex "sd")].HeaderCell.SortGlyphDirection = [System.Windows.Forms.SortOrder]::Ascending
    Update-RacRowCount
}

function Sync-RacFromPoste([object]$p) {
    if (-not $script:RacGrid) { return }
    $fichier = if ($p.ExtDir) { Join-Path $p.ExtDir "$($p.Mac)-directory.xml" } else { $null }
    if ($fichier -and (Test-Path $fichier)) {
        Import-RacDirectoryXml $fichier
        $script:RacLastDir = $p.ExtDir
        $script:RacTxbMac.Text = $p.Mac
        Set-RacColumnWidths
        Set-RacControlsEnabled $true
        $script:RacUndoStack.Clear()
        Set-RacClean
        Set-RacStatus "Synchronisé depuis $($p.Mac).cfg — $($script:RacGrid.Rows.Count) entrées"
    } else {
        $script:RacGrid.Rows.Clear()
        $script:RacTxbMac.Text = $p.Mac
        Set-RacControlsEnabled $true
        $script:RacUndoStack.Clear()
        Set-RacClean
        Update-RacRowCount
        Set-RacStatus "Aucun raccourci pour ce poste."
    }
}

function Invoke-RacNouveau {
    if (-not (Confirm-EnregistrerAvant "créer un nouveau fichier raccourci" -Rac)) { return }
    $script:RacFichier = $null
    $script:RacGrid.Rows.Clear()
    for ($i = 0; $i -lt 5; $i++) {
        $v = New-RacRowValues
        $v[(Get-RacColIndex "sd")] = "$($i + 1)"
        [void]$script:RacGrid.Rows.Add($v)
    }
    Set-RacAllColumnsVisible
    if (-not "$($script:RacTxbMac.Text)".Trim()) { $script:RacTxbMac.Text = "MAC" }
    Set-RacColumnWidths
    Set-RacControlsEnabled $true
    $script:RacUndoStack.Clear()
    Update-RacRowCount
    Set-RacClean
    Set-RacStatus "Nouveau fichier créé — 5 entrées vides"
}

function Open-RacFichier([string]$chemin) {
    Import-RacDirectoryXml $chemin
    $b = [System.IO.Path]::GetFileName($chemin)
    $script:RacTxbMac.Text = if ($b.Contains("-")) { $b.Substring(0, $b.IndexOf("-")) } else { "" }
    Set-RacColumnWidths
    Set-RacControlsEnabled $true
    $script:RacUndoStack.Clear()
    Set-RacClean
    $script:RacFichier = $chemin
    Set-RacStatus "Ouvert : $b  —  $($script:RacGrid.Rows.Count) entrées"
    Sync-PosteFromRacFile $chemin
}

function Invoke-RacOuvrir {
    if (-not (Confirm-EnregistrerAvant "ouvrir un autre fichier raccourci" -Poste -Rac)) { return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Ouvrir"
    if ($script:RememberOpenDir -and $script:RacLastDir -and (Test-Path $script:RacLastDir)) { $dlg.InitialDirectory = $script:RacLastDir }
    else {
        $start = Join-Path $Base 'MRC'; if (Test-Path $start) { $dlg.InitialDirectory = $start } elseif (Test-Path $Base) { $dlg.InitialDirectory = $Base }
    }
    $dlg.Filter = "XML File (*.xml)|*.xml|Tous les fichiers (*.*)|*.*"
    if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    if ($script:RememberOpenDir) { $script:RacLastDir = [System.IO.Path]::GetDirectoryName($dlg.FileName) }
    Open-RacFichier $dlg.FileName
}

function Sync-PosteFromRacFile([string]$fichier) {
    if (-not $script:form) { return }
    try {
        $b = [System.IO.Path]::GetFileName($fichier)
        if (-not $b.Contains("-")) { return }
        $mac = Normalize-Mac ($b.Substring(0, $b.IndexOf("-")))
        if (-not (Test-Mac $mac)) { return }
        $extDir = [System.IO.Path]::GetDirectoryName($fichier)
        $etabPath = Split-Path (Split-Path $extDir -Parent) -Parent
        if (-not (Test-Path $etabPath)) { return }
        $p = Find-Poste $etabPath $mac
        Sync-VilleEtabToPath $etabPath
        $script:txtSearch.Text = $p.Mac
        Load-PosteIntoFields $p $etabPath
    } catch { }
}

function Write-RacDirectoryXml([string]$fname, [string[]]$keys, $rows) {
    $sw = New-Object System.IO.StreamWriter($fname, $false, [System.Text.Encoding]::UTF8)
    try {
        $sw.WriteLine('<?xml version="1.0" standalone="yes"?>')
        $sw.WriteLine('<directory>')
        $sw.WriteLine("`t<item_list>")
        foreach ($row in $rows) {
            $sw.WriteLine("`t`t<item>")
            foreach ($k in $keys) {
                $val = "$($row[(Get-RacColIndex $k)])".Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
                $sw.WriteLine("`t`t`t<$k>$val</$k>")
            }
            $sw.WriteLine("`t`t</item>")
        }
        $sw.WriteLine("`t</item_list>")
        $sw.WriteLine('</directory>')
    } finally {
        $sw.Close()
    }
}

function Invoke-RacSauvegarder {
    $issues = Get-RacValidationIssues
    if ($issues.Count -gt 0) {
        $msg = "$($issues.Count) problème(s) :`n`n$($issues -join "`n")`n`nSauvegarder quand même ?"
        $r = [CenteredMessageBox]::Show($script:RacForm, $msg, "Validation",
            [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning,
            [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = "Sauvegarder"
    $dlg.InitialDirectory = if (Get-RacDossierPoste) { Get-RacDossierPoste } else { $script:RacLastDir }
    $dlg.FileName = "$($script:RacTxbMac.Text)-directory.xml"
    $dlg.Filter = "XML File (*.xml)|*.xml|Tous les fichiers (*.*)|*.*"
    if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $script:RacLastDir = [System.IO.Path]::GetDirectoryName($dlg.FileName)
    $fname = $dlg.FileName
    Save-Historique $fname
    $visKeys = for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { if ($script:RacGrid.Columns[$i].Visible) { $script:RacCOLS[$i] } }
    $rows = @(foreach ($row in $script:RacGrid.Rows) { , [string[]]@(0..($script:RacCOLS.Count - 1) | ForEach-Object { Get-RacCellText $row $_ }) })
    Write-RacDirectoryXml $fname $visKeys $rows
    $script:RacFichier = $fname
    Invoke-RacConfigSd
    Set-RacClean
    Set-RacStatus "Sauvegardé : $([System.IO.Path]::GetFileName($fname))  —  $($script:RacGrid.Rows.Count) entrées"
}

function Invoke-RacInserer {
    Invoke-RacSnapshot
    $row = if ($script:RacGrid.CurrentRow) { $script:RacGrid.CurrentRow.Index } else { $script:RacGrid.Rows.Count }
    if ($row -lt 0) { $row = 0 }
    $script:RacGrid.Rows.Insert($row, (New-RacRowValues))
    $script:RacGrid.ClearSelection()
    $script:RacGrid.Rows[$row].Selected = $true
    Invoke-RacConfigSd
    Update-RacRowCount
    Set-RacModified
    Set-RacStatus "Ligne insérée à la position $($row + 1) — SD renumérotés"
}

function Invoke-RacDupliquer {
    if (-not $script:RacGrid.CurrentRow) { return }
    $row = $script:RacGrid.CurrentRow.Index
    Invoke-RacSnapshot
    $vals = New-Object object[] $script:RacCOLS.Count
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $vals[$i] = $script:RacGrid.Rows[$row].Cells[$i].Value }
    $script:RacGrid.Rows.Insert($row + 1, $vals)
    $script:RacGrid.ClearSelection()
    $script:RacGrid.Rows[$row + 1].Selected = $true
    Invoke-RacConfigSd
    Update-RacRowCount
    Set-RacModified
    Set-RacStatus "Ligne $($row + 1) dupliquée — SD renumérotés"
}

function Invoke-RacSupprimer {
    $rows = @($script:RacGrid.SelectedRows | ForEach-Object { $_.Index } | Sort-Object -Descending)
    if ($rows.Count -eq 0) { return }
    Invoke-RacSnapshot
    foreach ($idx in $rows) { $script:RacGrid.Rows.RemoveAt($idx) }
    $n = $rows.Count
    Update-RacRowCount
    Set-RacModified
    $plural = if ($n -gt 1) { "s" } else { "" }
    Set-RacStatus "$n ligne$plural supprimée$plural"
}

function Invoke-RacConfigSd {
    $sdCol = Get-RacColIndex "sd"
    for ($r = 0; $r -lt $script:RacGrid.Rows.Count; $r++) {
        $script:RacGrid.Rows[$r].Cells[$sdCol].Value = "$($r + 1)"
    }
    Set-RacStatus "SD renumérotés — $($script:RacGrid.Rows.Count) entrées"
}

function Invoke-RacSetBw([string]$val, [bool]$selOnly) {
    $bwCol = Get-RacColIndex "bw"
    if ($bwCol -lt 0) { Set-RacStatus "La colonne bw n'existe pas : ajoute-la avec « + » (binaire)."; return }
    Invoke-RacSnapshot
    if ($selOnly) {
        $rows = @($script:RacGrid.SelectedRows)
        if ($rows.Count -eq 0) { Set-RacStatus "Aucune ligne sélectionnée"; return }
        foreach ($row in $rows) { $row.Cells[$bwCol].Value = $val }
        $n = $rows.Count
        Set-RacModified
        $plural = if ($n -gt 1) { "s" } else { "" }
        Set-RacStatus "BW = $val sur $n ligne$plural sélectionnée$plural"
    } else {
        foreach ($row in $script:RacGrid.Rows) { $row.Cells[$bwCol].Value = $val }
        Set-RacModified
        Set-RacStatus "BW = $val sur toutes les lignes ($($script:RacGrid.Rows.Count) entrées)"
    }
}

function Invoke-RacExporterFichier {
    if (-not $script:RacLastDir -or -not $script:RacTxbMac.Text) { Msg "Aucun fichier chargé/sauvegardé à exporter." "Exporter" 'Warning'; return }
    $fichier = Join-Path $script:RacLastDir "$($script:RacTxbMac.Text)-directory.xml"
    Export-Fichiers @($fichier) "Exporter"
}

function Invoke-RacExportCsv {
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = "Exporter CSV"
    $dlg.InitialDirectory = $script:RacLastDir
    $dlg.FileName = "$($script:RacTxbMac.Text)-directory.csv"
    $dlg.Filter = "CSV File (*.csv)|*.csv|Tous les fichiers (*.*)|*.*"
    if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $script:RacLastDir = [System.IO.Path]::GetDirectoryName($dlg.FileName)
    $visKeys = for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { if ($script:RacGrid.Columns[$i].Visible) { $script:RacCOLS[$i] } }
    $exported = 0
    $sw = New-Object System.IO.StreamWriter($dlg.FileName, $false, [System.Text.Encoding]::UTF8)
    try {
        $sw.WriteLine(($visKeys -join ";"))
        foreach ($row in $script:RacGrid.Rows) {
            if (-not $row.Visible) { continue }
            $vals = $visKeys | ForEach-Object { (Get-RacCellText $row (Get-RacColIndex $_)).Trim() }
            $sw.WriteLine(($vals -join ";"))
            $exported++
        }
    } finally { $sw.Close() }
    $plural = if ($exported -gt 1) { "s" } else { "" }
    Set-RacStatus "Exporté : $([System.IO.Path]::GetFileName($dlg.FileName))  —  $exported entrée$plural"
}

function Get-RacCible([string]$mac) {
    $e = $script:MacIndex[$mac]
    if (-not $e) { return $null }
    $etab = Get-EtabPath $e.Ville $e.Etablissement
    $master = Join-Path $etab "$mac.cfg"
    if (-not (Test-Path -LiteralPath $master)) { return $null }
    try { $p = Resolve-Poste ([pscustomobject]@{ Mac = $mac; Brand = ''; User = ''; Pass = ''; Srv1 = ''; Master = $master; ExtDir = $null; FieldFile = $master; Def = $null }) $etab } catch { return $null }
    if ($p.ExtDir) { $p.ExtDir } else { $etab }
}

function Show-RacCsvMultiPreview($plan) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Aperçu — raccourcis de plusieurs postes"; $dlg.StartPosition = 'CenterParent'
    $dlg.ShowInTaskbar = $false; $dlg.BackColor = $P.FormBg; $dlg.MinimizeBox = $false
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $dlg.ClientSize = New-Object System.Drawing.Size(940, 480)
    $dlg.MinimumSize = New-Object System.Drawing.Size(620, 340)
    $valides = @($plan | Where-Object { $_.Dossier })
    $nOld = @($valides | Where-Object { $_.Ecrase }).Count
    $lbl = New-Object System.Windows.Forms.Label; $lbl.AutoSize = $false; $lbl.Dock = 'Top'; $lbl.Height = 34; $lbl.TextAlign = 'MiddleLeft'; $lbl.Padding = New-Object System.Windows.Forms.Padding(12, 0, 0, 0); $lbl.ForeColor = $P.Text
    $lbl.Text = "$($plan.Count) poste(s) dans le CSV : $($valides.Count - $nOld) nouveau(x) fichier(s), $nOld remplacement(s), $($plan.Count - $valides.Count) ignoré(s)."
    $lv = New-Object System.Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $true; $lv.Dock = 'Fill'; $lv.BackColor = $P.Grid; $lv.ForeColor = $P.Text
    [void]$lv.Columns.Add("État", 210); [void]$lv.Columns.Add("Poste", 90); [void]$lv.Columns.Add("MAC", 130); [void]$lv.Columns.Add("Entrées", 70); [void]$lv.Columns.Add("Fichier", 400)
    $ajusterCol = { $w = $lv.ClientSize.Width - $lv.Columns[0].Width - $lv.Columns[1].Width - $lv.Columns[2].Width - $lv.Columns[3].Width; if ($w -gt 150) { $lv.Columns[4].Width = $w } }.GetNewClosure()
    $lv.Add_Resize($ajusterCol)
    foreach ($r in $plan) {
        $etat = if (-not $r.Dossier) { $r.Note } elseif ($r.Ecrase) { "Remplace le fichier existant" } else { "Nouveau fichier" }
        $it = New-Object System.Windows.Forms.ListViewItem($etat)
        [void]$it.SubItems.Add([string]$r.Poste); [void]$it.SubItems.Add([string]$r.Mac); [void]$it.SubItems.Add([string]$r.Rows.Count); [void]$it.SubItems.Add([string]$r.Fichier)
        if (-not $r.Dossier) { $it.ForeColor = $P.Muted } elseif ($r.Ecrase) { $it.ForeColor = $P.Warn }
        [void]$lv.Items.Add($it)
    }
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel; $bar.Dock = 'Bottom'; $bar.Height = 54; $bar.BackColor = $P.FormBg; $bar.FlowDirection = 'RightToLeft'; $bar.Padding = New-Object System.Windows.Forms.Padding(0, 11, 12, 0)
    $btnCancel = New-Object System.Windows.Forms.Button; $btnCancel.Text = "✖ Annuler"; $btnCancel.DialogResult = 'Cancel'; $btnCancel.Width = 110; $btnCancel.Height = 30
    $btnCancel.FlatStyle = 'Flat'; $btnCancel.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $btnCancel; $btnCancel.BackColor = $P.Button; $btnCancel.ForeColor = $P.Text
    $okText = "✖ Rien à écrire"
    if ($valides.Count -gt 0) { $okText = "✔ Écrire $($valides.Count) fichier(s)"; if ($nOld) { $okText += " (dont $nOld remplacement(s))" } }
    $btnOk = New-Object System.Windows.Forms.Button; $btnOk.Text = $okText; $btnOk.DialogResult = 'OK'; $btnOk.Height = 30; $btnOk.AutoSize = $true; $btnOk.AutoSizeMode = 'GrowAndShrink'
    $btnOk.FlatStyle = 'Flat'; $btnOk.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $btnOk; $btnOk.BackColor = $P.Button; $btnOk.ForeColor = $P.Text
    if ($valides.Count -eq 0) { $btnOk.Enabled = $false }
    [void]$bar.Controls.Add($btnCancel); [void]$bar.Controls.Add($btnOk)
    [void]$dlg.Controls.Add($lv); [void]$dlg.Controls.Add($bar); [void]$dlg.Controls.Add($lbl)
    $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCancel
    return ($dlg.ShowDialog((Get-AppOwner)) -eq 'OK')
}

function Invoke-RacImportCsvMulti {
    if (-not (Invoke-ProposerModeleCsv 'multi')) { return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Importer un CSV — raccourcis de plusieurs postes"
    $dlg.InitialDirectory = $script:RacLastDir
    $dlg.Filter = "CSV File (*.csv)|*.csv|Tous les fichiers (*.*)|*.*"
    if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    try { $lignes = Read-CsvLignes $dlg.FileName "CSV multi-postes" } catch { Msg "Lecture CSV échouée :`r`n$_" "CSV multi-postes" 'Error'; return }
    $entetes = if ($lignes.Count -gt 0) { @($lignes[0].Split(';') | ForEach-Object { $_.Trim().ToLower() }) } else { @() }
    $parPoste = $entetes -contains 'poste'
    $iCle = [Array]::IndexOf($entetes, $(if ($parPoste) { 'poste' } else { 'mac' }))
    if ($iCle -lt 0) {
        Msg ("Le CSV doit avoir une ligne d'en-tête avec une colonne « poste » (n° de poste) ou « mac » (séparateur « ; »).`r`nAutres colonnes possibles : " + (($script:RacCOLS | Where-Object { $_ -ne 'sd' }) -join ", ") + ".") "CSV multi-postes" 'Warning'
        return
    }
    $colMap = @{}
    for ($h = 0; $h -lt $entetes.Count; $h++) {
        $gi = Get-RacColIndex $entetes[$h]
        if ($gi -ge 0 -and $entetes[$h] -ne 'sd') { $colMap[$h] = $gi }
    }
    $groupes = [ordered]@{}
    for ($l = 1; $l -lt $lignes.Count; $l++) {
        $parts = @($lignes[$l].Split(';') | ForEach-Object { $_.Trim() })
        $cle = if ($iCle -lt $parts.Count) { $parts[$iCle] } else { '' }
        $cle = if ($parPoste) { $cle -replace '\D', '' } else { Normalize-Mac $cle }
        $row = New-RacRowValues
        foreach ($h in $colMap.Keys) { if ($h -lt $parts.Count) { $row[$colMap[$h]] = $parts[$h] } }
        if (-not $groupes.Contains($cle)) { $groupes[$cle] = New-Object System.Collections.ArrayList }
        [void]$groupes[$cle].Add($row)
    }
    $sdIdx = Get-RacColIndex 'sd'
    $plan = @(foreach ($cle in $groupes.Keys) {
        $rows = @($groupes[$cle])
        for ($n = 0; $n -lt $rows.Count; $n++) { $rows[$n][$sdIdx] = [string]($n + 1) }
        if ($parPoste) {
            $poste = $cle; $mac = if ($script:PosteIndex.ContainsKey($cle)) { "$($script:PosteIndex[$cle].Mac)" } else { '' }
            $note = if ($cle) { "Poste inconnu de l'index des postes" } else { "N° de poste vide" }
        } else {
            $mac = $cle; $poste = "$(@($script:PosteIndex.Keys | Where-Object { $script:PosteIndex[$_].Mac -eq $mac } | Select-Object -First 1))"
            $note = if (Test-Mac $mac) { "MAC inconnue de l'index des postes" } else { "MAC invalide" }
        }
        $dossier = if (Test-Mac $mac) { Get-RacCible $mac } else { $null }
        $fichier = if ($dossier) { Join-Path $dossier "$mac-directory.xml" } else { '' }
        [pscustomobject]@{ Poste = $(if ($poste) { $poste } else { '—' }); Mac = $(if ($mac) { $mac } else { '—' }); Rows = $rows; Dossier = $dossier; Fichier = $fichier
            Note = $note; Ecrase = [bool]($fichier -and (Test-Path -LiteralPath $fichier)) }
    })
    if ($plan.Count -eq 0) { Set-RacStatus "CSV vide — aucune donnée importée"; return }
    if (-not (Show-RacCsvMultiPreview $plan)) { return }
    $ok = 0; $errs = @()
    foreach ($r in ($plan | Where-Object { $_.Dossier })) {
        try {
            if (-not (Test-Path -LiteralPath $r.Dossier)) { [void](New-Item -ItemType Directory -Path $r.Dossier -Force) }
            Save-Historique $r.Fichier
            Write-RacDirectoryXml $r.Fichier $script:RacCOLS $r.Rows
            $ok++
        } catch { $errs += "$($r.Poste) / $($r.Mac) : $($_.Exception.Message)" }
    }
    Write-LogAction "Import CSV raccourcis" "$ok fichier(s), $($errs.Count) erreur(s)"
    $m = "$ok fichier(s) raccourci écrit(s)."
    if ($errs.Count) { $m += "`r`n`r`n$($errs.Count) erreur(s) :`r`n" + (($errs | Select-Object -First 15) -join "`r`n") }
    Msg $m "CSV multi-postes" $(if ($errs.Count) { 'Warning' } else { 'Information' })
    Set-RacStatus "CSV multi-postes : $ok fichier(s) écrit(s)"
}

function Invoke-RacImportCsv {
    if (-not (Invoke-ProposerModeleCsv 'rac')) { return }
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Importer CSV"
    $dlg.InitialDirectory = $script:RacLastDir
    $dlg.Filter = "CSV File (*.csv)|*.csv|Tous les fichiers (*.*)|*.*"
    if ($dlg.ShowDialog($script:RacForm) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $script:RacLastDir = [System.IO.Path]::GetDirectoryName($dlg.FileName)
    $lines = Read-CsvLignes $dlg.FileName "Importer CSV"
    if ($lines.Count -eq 0) { Set-RacStatus "CSV vide — aucune donnée importée"; return }
    $headers = @($lines[0].Split(';') | ForEach-Object { $_.Trim() })
    $colMap = @{}
    for ($h = 0; $h -lt $headers.Count; $h++) {
        $gi = Get-RacColIndex $headers[$h]
        if ($gi -ge 0) { $colMap[$h] = $gi }
    }
    if ($colMap.Count -eq 0) { Set-RacStatus "CSV — aucune colonne reconnue dans l'en-tête"; return }
    Invoke-RacSnapshot
    $added = 0
    for ($i = 0; $i -lt $lines.Count - 1; $i++) {
        $parts = $lines[$i + 1].Split(';')
        if ($i -ge $script:RacGrid.Rows.Count) {
            [void]$script:RacGrid.Rows.Add((New-RacRowValues))
            $added++
        }
        foreach ($key in $colMap.Keys) {
            if ($key -lt $parts.Count) {
                $script:RacGrid.Rows[$i].Cells[$colMap[$key]].Value = $parts[$key].Trim()
            }
        }
    }
    Update-RacRowCount
    Set-RacModified
    $reconnues = ($headers | Where-Object { (Get-RacColIndex $_) -ge 0 }) -join ", "
    $addedText = if ($added -gt 0) { "  ($added ajoutée(s))" } else { "" }
    Set-RacStatus "CSV importé  —  $($lines.Count - 1) ligne(s)$addedText  —  colonnes : $reconnues"
}

function Get-RacPrefsPath { Join-Path (Join-Path $env:APPDATA "CISSSBSL") "Raccourci.ini" }

function Read-RacThemePrefEarly {
    $path = Get-RacPrefsPath
    if (-not (Test-Path -LiteralPath $path)) { return }
    foreach ($line in Get-Content -LiteralPath $path) {
        $kv = $line.Split('=', 2)
        if ($kv.Count -eq 2 -and $kv[0].Trim() -eq "Theme" -and $kv[1].Trim() -in @("Auto", "Light", "Dark")) {
            $script:RacThemePref = $kv[1].Trim()
        }
    }
}

function Import-RacPrefs {
    $path = Get-RacPrefsPath
    if (-not (Test-Path -LiteralPath $path)) { return }
    foreach ($line in Get-Content -LiteralPath $path) {
        $kv = $line.Split('=', 2)
        if ($kv.Count -ne 2) { continue }
        $key = $kv[0].Trim(); $val = $kv[1].Trim()
        switch ($key) {
            "LastDir" { $script:RacLastDir = $val }
            "Theme"   { if ($val -in @("Auto", "Light", "Dark")) { $script:RacThemePref = $val } }
            "Left"    { if ($val -match '^-?\d+$') { $script:RacForm.Left   = [int]$val } }
            "Top"     { if ($val -match '^-?\d+$') { $script:RacForm.Top    = [int]$val } }
            "Width"   { if ($val -match '^\d+$')   { $script:RacForm.Width  = [int]$val } }
            "Height"  { if ($val -match '^\d+$')   { $script:RacForm.Height = [int]$val } }
        }
    }
}

function Export-RacPrefs {
    try {
        $dir = Split-Path (Get-RacPrefsPath) -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        @(
            "LastDir=$($script:RacLastDir)"
            "Theme=$($script:RacThemePref)"
            "Left=$($script:RacForm.Left)"
            "Top=$($script:RacForm.Top)"
            "Width=$($script:RacForm.Width)"
            "Height=$($script:RacForm.Height)"
        ) | Set-Content -LiteralPath (Get-RacPrefsPath) -Encoding UTF8
    } catch {}
}

function New-RacGroupLabel([string]$text, [int]$x, [int]$y) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.AutoSize = $true; $l.Left = $x; $l.Top = $y
    $l.Font = New-Object System.Drawing.Font("Segoe UI", 7, [System.Drawing.FontStyle]::Bold)
    Register-RacTheme $l 'ForeColor' 'GroupLabel'
    return $l
}

function Add-RacButtonRow($panel, [System.Windows.Forms.Button[]]$btns, [int]$x, [int]$y) {
    $curX = $x
    foreach ($b in $btns) {
        $b.Left = $curX; $b.Top = $y
        $curX += $b.Width + 3
        [void]$panel.Controls.Add($b)
    }
}

function New-RacSeparatorPanel([int]$x, [int]$y) {
    $sep = New-Object System.Windows.Forms.Panel
    $sep.Left = $x; $sep.Top = $y + 2; $sep.Width = 1; $sep.Height = 78
    Register-RacTheme $sep 'BackColor' 'Separator'
    return $sep
}

function New-RacHeaderPanel {
    $p = New-Object System.Windows.Forms.Panel
    Register-RacTheme $p 'BackColor' 'HeaderBg'
    $bord = New-Object System.Windows.Forms.Panel
    $bord.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $bord.Height = 2
    Register-RacTheme $bord 'BackColor' 'HeaderBorder'
    [void]$p.Controls.Add($bord)
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "MAC :"; $lbl.AutoSize = $true; $lbl.Left = 14; $lbl.Top = 19
    Register-RacTheme $lbl 'ForeColor' 'Text'
    $script:RacTxbMac = New-Object System.Windows.Forms.TextBox
    $script:RacTxbMac.Left = 60; $script:RacTxbMac.Top = 15; $script:RacTxbMac.Width = 160
    Register-RacTextBox $script:RacTxbMac | Out-Null
    $script:RacLblRows = New-Object System.Windows.Forms.Label
    $script:RacLblRows.Text = "0 entrée"; $script:RacLblRows.AutoSize = $true; $script:RacLblRows.Top = 19
    $script:RacLblRows.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    Register-RacTheme $script:RacLblRows 'ForeColor' 'Text'
    [void]$p.Controls.AddRange(@($lbl, $script:RacTxbMac, $script:RacLblRows))
    $p.Add_Resize({
        param($sender, $e)
        $script:RacLblRows.Left = $sender.Width - $script:RacLblRows.Width - 14
    })
    return $p
}

function New-RacSearchPanel {
    $p = New-Object System.Windows.Forms.Panel
    Register-RacTheme $p 'BackColor' 'SearchBg'
    $bord = New-Object System.Windows.Forms.Panel
    $bord.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $bord.Height = 1
    Register-RacTheme $bord 'BackColor' 'SearchBorder'
    [void]$p.Controls.Add($bord)
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Recherche :"; $lbl.AutoSize = $true; $lbl.Left = 12; $lbl.Top = 15
    Register-RacTheme $lbl 'ForeColor' 'Text'
    $script:RacTxbSearch = New-Object System.Windows.Forms.TextBox
    $script:RacTxbSearch.Left = 96; $script:RacTxbSearch.Top = 12; $script:RacTxbSearch.Width = 230
    $script:RacTxbSearch.Add_TextChanged({ param($sender, $e) Update-RacFilter })
    Register-RacTextBox $script:RacTxbSearch | Out-Null
    $btnX = New-Object System.Windows.Forms.Button
    $btnX.Text = "x"; $btnX.Left = 331; $btnX.Top = 9; $btnX.Width = 26; $btnX.Height = 27
    $btnX.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    $btnX.Add_Click({ param($sender, $e) $script:RacTxbSearch.Clear() })
    Register-RacFlatButton $btnX | Out-Null
    $script:RacLblCount = New-Object System.Windows.Forms.Label
    $script:RacLblCount.Text = ""; $script:RacLblCount.AutoSize = $true
    $script:RacLblCount.Left = 362; $script:RacLblCount.Top = 15
    Register-RacTheme $script:RacLblCount 'ForeColor' 'MutedText'
    [void]$p.Controls.AddRange(@($lbl, $script:RacTxbSearch, $btnX, $script:RacLblCount))
    return $p
}

function New-RacToolbarPanel {
    $p = New-Object System.Windows.Forms.Panel
    $p.AutoScroll = $true
    Register-RacTheme $p 'BackColor' 'ToolbarBg'
    $bord = New-Object System.Windows.Forms.Panel
    $bord.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $bord.Height = 1
    Register-RacTheme $bord 'BackColor' 'ToolbarBorder'
    [void]$p.Controls.Add($bord)
    $bw = 112; $bh = 28; $y = 8; $r1 = 26; $r2 = 57

    function New-ToolButton([string]$t) {
        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = $t; $btn.Width = $bw; $btn.Height = $bh
        Register-RacFlatButton $btn | Out-Null
        return $btn
    }
    $btnNew  = New-ToolButton "🆕 Nouveau"
    $btnOpen = New-ToolButton "📂 Ouvrir  F9"
    $script:RacBtnSave   = New-ToolButton "💾 Sauvegarder"
    $script:RacBtnImport = New-ToolButton "📥 Import CSV"
    $script:RacBtnImportMulti = New-ToolButton "📥 Import multi"
    $script:RacBtnRefresh = New-ToolButton "↻ Rafraîchir"
    $script:RacBtnDelFichier = New-ToolButton "🗑 Suppr. fichier"
    $script:RacBtnInsert = New-ToolButton "➕ Insérer"
    $script:RacBtnDup    = New-ToolButton "📑 Dupliquer"
    $script:RacBtnDel    = New-ToolButton "🗑 Supprimer"
    $btnUndo = New-ToolButton "↩ Annuler  ^Z"
    $script:RacBtnCfg    = New-ToolButton "⚙ Config SD"
    $script:RacBtnExpFichier = New-ToolButton "📤 Export fichier"
    $script:RacBtnExp    = New-ToolButton "📤 Export CSV"
    $script:RacBtnReboot = New-ToolButton "🔁 Redémarrer"
    $script:RacBtnBw1    = New-ToolButton "✅ BW = 1"
    $script:RacBtnBw0    = New-ToolButton "⬜ BW = 0"
    $script:RacBtnSel1   = New-ToolButton "✅ Sél. = 1"
    $script:RacBtnSel0   = New-ToolButton "⬜ Sél. = 0"
    $script:RacBtnQuit   = New-ToolButton "✕ Quitter  F12"
    $btnNew.Add_Click({ param($sender, $e) Invoke-RacNouveau })
    $btnOpen.Add_Click({ param($sender, $e) Invoke-RacOuvrir })
    $script:RacBtnSave.Add_Click({ param($sender, $e) Invoke-RacSauvegarder })
    $script:RacBtnImport.Add_Click({ param($sender, $e) Invoke-RacImportCsv })
    $script:RacBtnImportMulti.Add_Click({ param($sender, $e) Invoke-RacImportCsvMulti })
    $script:RacBtnRefresh.Add_Click({ param($sender, $e) Invoke-RacRafraichir })
    $script:RacBtnDelFichier.Add_Click({ param($sender, $e) Invoke-RacSupprimerFichier })
    $script:RacBtnInsert.Add_Click({ param($sender, $e) Invoke-RacInserer })
    $script:RacBtnDup.Add_Click({ param($sender, $e) Invoke-RacDupliquer })
    $script:RacBtnDel.Add_Click({ param($sender, $e) Invoke-RacSupprimer })
    $btnUndo.Add_Click({ param($sender, $e) Invoke-RacUndo })
    $script:RacBtnCfg.Add_Click({ param($sender, $e) Invoke-RacConfigSd })
    $script:RacBtnExpFichier.Add_Click({ param($sender, $e) Invoke-RacExporterFichier })
    $script:RacBtnExp.Add_Click({ param($sender, $e) Invoke-RacExportCsv })
    $script:RacBtnReboot.Add_Click({ param($sender, $e) Invoke-RacReboot })
    $script:RacBtnBw1.Add_Click({ param($sender, $e) Invoke-RacSetBw "1" $false })
    $script:RacBtnBw0.Add_Click({ param($sender, $e) Invoke-RacSetBw "0" $false })
    $script:RacBtnSel1.Add_Click({ param($sender, $e) Invoke-RacSetBw "1" $true })
    $script:RacBtnSel0.Add_Click({ param($sender, $e) Invoke-RacSetBw "0" $true })
    $script:RacBtnQuit.Add_Click({ param($sender, $e) $script:RacForm.Close() })
    $script:Rac_tbX = 8

    function Add-ToolbarGroup([string]$title, [System.Windows.Forms.Button[]]$row1, [System.Windows.Forms.Button[]]$row2) {
        [void]$p.Controls.Add((New-RacGroupLabel $title $script:Rac_tbX $y))
        Add-RacButtonRow $p $row1 $script:Rac_tbX $r1
        if ($row2) { Add-RacButtonRow $p $row2 $script:Rac_tbX $r2 }
        $gw = $row1.Count * ($bw + 3) - 3
        if ($row2) { $gw = [Math]::Max($gw, $row2.Count * ($bw + 3) - 3) }
        $script:Rac_tbX += $gw + 20
        [void]$p.Controls.Add((New-RacSeparatorPanel ($script:Rac_tbX - 10) $y))
        $script:Rac_tbX += 10
    }
    Add-ToolbarGroup "FICHIER" @($btnNew, $btnOpen, $script:RacBtnRefresh, $script:RacBtnDelFichier) @($script:RacBtnSave, $script:RacBtnImport, $script:RacBtnImportMulti)
    Add-ToolbarGroup "ÉDITION" @($script:RacBtnInsert, $script:RacBtnDup) @($script:RacBtnDel, $btnUndo)
    Add-ToolbarGroup "OUTILS" @($script:RacBtnCfg, $script:RacBtnExpFichier) @($script:RacBtnExp, $script:RacBtnReboot)
    $script:RacLblReboot = New-Object System.Windows.Forms.Label; $script:RacLblReboot.AutoSize = $true; $script:RacLblReboot.Visible = $false
    [void]$p.Controls.Add($script:RacLblReboot)
    $script:RacMsgReboot = New-MessageTemporaire $script:RacLblReboot {
        param($texte)
        $script:RacLblReboot.BackColor = $script:RacBtnReboot.Parent.BackColor
        $script:RacLblReboot.Left = $script:RacBtnReboot.Left; $script:RacLblReboot.Top = $script:RacBtnReboot.Bottom + 2
    }
    Add-ToolbarGroup "BW" @($script:RacBtnBw1, $script:RacBtnSel1) @($script:RacBtnBw0, $script:RacBtnSel0)
    $yCol = $r2 + $bh + 14
    [void]$p.Controls.Add((New-RacGroupLabel "COLONNES" 8 $yCol))
    $script:RacTbPanel = $p; $script:RacYCol = $yCol
    Build-RacChecks $null
    $script:RacBtnQuit.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    $script:RacBtnQuit.Top = $r2
    [void]$p.Controls.Add($script:RacBtnQuit)
    $p.Add_Resize({
        param($sender, $e)
        $bwLocal = 122
        $script:RacBtnQuit.Left = $sender.Width - $bwLocal - 8
    })
    return $p
}

function Add-RacGridColumns {
    for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) {
        $col = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
        $col.Name = $script:RacCOLS[$i]
        $col.HeaderText = $script:RacCOLS[$i]
        $col.Width = $script:RacWIDTHS[$i]
        $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::Programmatic
        [void]$script:RacGrid.Columns.Add($col)
    }
}

function New-RacGridControl {
    $script:RacGrid = New-Object System.Windows.Forms.DataGridView
    $script:RacGrid.AllowUserToAddRows = $false
    $script:RacGrid.AllowUserToDeleteRows = $false
    $script:RacGrid.AllowUserToResizeRows = $false
    $script:RacGrid.MultiSelect = $true
    $script:RacGrid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $script:RacGrid.RowHeadersVisible = $false
    $script:RacGrid.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::None
    $script:RacGrid.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $script:RacGrid.AllowDrop = $true
    $script:RacGrid.ColumnHeadersHeightSizeMode = [System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::DisableResizing
    $script:RacGrid.ColumnHeadersHeight = 30
    $script:RacGrid.RowTemplate.Height = 28
    Add-RacGridColumns
    $script:RacGrid.Add_ColumnHeaderMouseClick({
        param($sender, $e)
        $col = $script:RacGrid.Columns[$e.ColumnIndex]
        $wasAsc = $col.HeaderCell.SortGlyphDirection -eq [System.Windows.Forms.SortOrder]::Ascending
        $ascending = -not $wasAsc
        foreach ($c in $script:RacGrid.Columns) { $c.HeaderCell.SortGlyphDirection = [System.Windows.Forms.SortOrder]::None }
        Sort-RacGridBy $e.ColumnIndex $ascending
        Update-RacFilter
        $col.HeaderCell.SortGlyphDirection = if ($ascending) { [System.Windows.Forms.SortOrder]::Ascending } else { [System.Windows.Forms.SortOrder]::Descending }
        $dirText = if ($ascending) { "A -> Z" } else { "Z -> A" }
        Set-RacStatus "Trié par $($script:RacCOLS[$e.ColumnIndex])  $dirText"
    })
    $script:RacGrid.Add_MouseDown({
        param($sender, $e)
        $hit = $script:RacGrid.HitTest($e.X, $e.Y)
        if ($hit.RowIndex -ge 0) {
            $script:RacDragSrc = $hit.RowIndex
            $sz = [System.Windows.Forms.SystemInformation]::DragSize
            $script:RacDragBox = New-Object System.Drawing.Rectangle([int]($e.X - $sz.Width / 2), [int]($e.Y - $sz.Height / 2), $sz.Width, $sz.Height)
        } else {
            $script:RacDragSrc = -1
            $script:RacDragBox = [System.Drawing.Rectangle]::Empty
        }
    })
    $script:RacGrid.Add_MouseMove({
        param($sender, $e)
        if (($e.Button -band [System.Windows.Forms.MouseButtons]::Left) -eq 0) { return }
        if ($script:RacDragBox -eq [System.Drawing.Rectangle]::Empty -or $script:RacDragBox.Contains($e.X, $e.Y)) { return }
        if ($script:RacDragSrc -lt 0 -or $script:RacGrid.SelectedRows.Count -ne 1) { return }
        Invoke-RacSnapshot
        $script:RacGrid.DoDragDrop($script:RacDragSrc, [System.Windows.Forms.DragDropEffects]::Move)
    })
    $script:RacGrid.Add_DragOver({
        param($sender, $e)
        $e.Effect = [System.Windows.Forms.DragDropEffects]::Move
    })
    $script:RacGrid.Add_DragDrop({
        param($sender, $e)
        if (-not $e.Data.GetDataPresent([int])) { return }
        $src = [int]$e.Data.GetData([int])
        $pt = $script:RacGrid.PointToClient((New-Object System.Drawing.Point([int]$e.X, [int]$e.Y)))
        $hit = $script:RacGrid.HitTest($pt.X, $pt.Y)
        if ($hit.RowIndex -ge 0) {
            $rowRect = $script:RacGrid.GetRowDisplayRectangle($hit.RowIndex, $true)
            $dst = $hit.RowIndex
            if ($pt.Y -gt ($rowRect.Top + $rowRect.Height / 2)) { $dst++ }
        } else {
            $dst = $script:RacGrid.Rows.Count
        }
        if ($dst -eq $src -or $dst -eq ($src + 1)) { return }
        $vals = New-Object object[] $script:RacCOLS.Count
        for ($i = 0; $i -lt $script:RacCOLS.Count; $i++) { $vals[$i] = $script:RacGrid.Rows[$src].Cells[$i].Value }
        $script:RacGrid.Rows.RemoveAt($src)
        if ($dst -gt $src) { $dst-- }
        $script:RacGrid.Rows.Insert($dst, $vals)
        $script:RacGrid.ClearSelection()
        $script:RacGrid.Rows[$dst].Selected = $true
        Invoke-RacConfigSd
        Set-RacModified
        Set-RacStatus "Ligne déplacée — SD renumérotés"
    })
    $script:RacGrid.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Delete) {
            Invoke-RacSupprimer
            $e.Handled = $true
        }
        elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Z -and -not $script:RacGrid.IsCurrentCellInEditMode) {
            Invoke-RacUndo
            $e.Handled = $true
        }
        elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::C -and -not $script:RacGrid.IsCurrentCellInEditMode) {
            Copy-RacLignes
            $e.Handled = $true; $e.SuppressKeyPress = $true
        }
    })
    $script:RacGrid.Add_CellBeginEdit({
        param($sender, $e)
        $script:RacSaisie = @{ Avant = (Get-RacSnapshot); Valeur = "$($script:RacGrid.Rows[$e.RowIndex].Cells[$e.ColumnIndex].Value)" }
    })
    $script:RacGrid.Add_CellEndEdit({
        param($sender, $e)
        if ($script:RacSaisie -and "$($script:RacGrid.Rows[$e.RowIndex].Cells[$e.ColumnIndex].Value)" -cne $script:RacSaisie.Valeur) { Invoke-RacSnapshot $script:RacSaisie.Avant }
        $script:RacSaisie = $null
    })
    if (-not $script:RacEditUndoHookedCtrls) { $script:RacEditUndoHookedCtrls = New-Object 'System.Collections.Generic.List[object]' }
    $script:RacGrid.Add_EditingControlShowing({
        param($sender, $e)
        $ctrl = $e.Control
        if ($ctrl -and -not $script:RacEditUndoHookedCtrls.Contains($ctrl)) {
            $script:RacEditUndoHookedCtrls.Add($ctrl)
            $ctrl.Add_KeyDown({
                param($s2, $e2)
                if ($e2.Control -and $e2.KeyCode -eq [System.Windows.Forms.Keys]::Z) { $e2.Handled = $true; $e2.SuppressKeyPress = $true; if ($s2 -is [System.Windows.Forms.TextBoxBase]) { try { $s2.Undo() } catch {} } }
            })
        }
    })
    Apply-RacGridTheme
}
$script:RacThemeMenuItems = New-Object System.Collections.Generic.List[Object]

function New-RacMenuItem([string]$text, [scriptblock]$onClick) {
    $item = New-Object System.Windows.Forms.ToolStripMenuItem
    $item.Text = $text
    if ($onClick) { $item.Add_Click($onClick) }
    Register-RacTheme $item 'BackColor' 'ToolbarBg'
    Register-RacTheme $item 'ForeColor' 'Text'
    return $item
}

function New-RacMenuSeparator {
    New-Object System.Windows.Forms.ToolStripSeparator
}

function Update-RacThemeMenuChecks {
    foreach ($entry in $script:RacThemeMenuItems) {
        $entry.Item.Checked = ($script:RacThemePref -eq $entry.Pref)
    }
}

function New-RacMainMenuStrip {
    $menu = New-Object System.Windows.Forms.MenuStrip
    Register-RacTheme $menu 'BackColor' 'ToolbarBg'
    Register-RacTheme $menu 'ForeColor' 'Text'
    $mFichier = New-RacMenuItem "Fichier"
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Nouveau"        { Invoke-RacNouveau }))
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Ouvrir... F9"  { Invoke-RacOuvrir }))
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Sauvegarder..." { Invoke-RacSauvegarder }))
    [void]$mFichier.DropDownItems.Add((New-RacMenuSeparator))
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Importer CSV..." { Invoke-RacImportCsv }))
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Exporter CSV..." { Invoke-RacExportCsv }))
    [void]$mFichier.DropDownItems.Add((New-RacMenuSeparator))
    [void]$mFichier.DropDownItems.Add((New-RacMenuItem "Quitter F12"   { $script:RacForm.Close() }))
    $mEdition = New-RacMenuItem "Édition"
    [void]$mEdition.DropDownItems.Add((New-RacMenuItem "Insérer"           { Invoke-RacInserer }))
    [void]$mEdition.DropDownItems.Add((New-RacMenuItem "Dupliquer"         { Invoke-RacDupliquer }))
    [void]$mEdition.DropDownItems.Add((New-RacMenuItem "Supprimer Suppr" { Invoke-RacSupprimer }))
    [void]$mEdition.DropDownItems.Add((New-RacMenuSeparator))
    [void]$mEdition.DropDownItems.Add((New-RacMenuItem "Annuler Ctrl+Z"  { Invoke-RacUndo }))
    $mOutils = New-RacMenuItem "Outils"
    [void]$mOutils.DropDownItems.Add((New-RacMenuItem "Config SD" { Invoke-RacConfigSd }))
    [void]$mOutils.DropDownItems.Add((New-RacMenuSeparator))
    [void]$mOutils.DropDownItems.Add((New-RacMenuItem "BW = 1 (toutes les lignes)"       { Invoke-RacSetBw "1" $false }))
    [void]$mOutils.DropDownItems.Add((New-RacMenuItem "BW = 0 (toutes les lignes)"       { Invoke-RacSetBw "0" $false }))
    [void]$mOutils.DropDownItems.Add((New-RacMenuItem "BW = 1 (lignes sélectionnées)"    { Invoke-RacSetBw "1" $true }))
    [void]$mOutils.DropDownItems.Add((New-RacMenuItem "BW = 0 (lignes sélectionnées)"    { Invoke-RacSetBw "0" $true }))
    $mAffichage = New-RacMenuItem "Affichage"
    $mTheme = New-RacMenuItem "Thème"
    foreach ($pref in @(@("Système", "Auto"), @("Clair", "Light"), @("Sombre", "Dark"))) {
        $label = $pref[0]; $value = $pref[1]
        $item = New-RacMenuItem $label $null
        $item.Tag = $value
        $item.Add_Click({ param($sender, $e) $script:RacThemePref = $sender.Tag; Set-RacTheme; Update-RacThemeMenuChecks })
        [void]$script:RacThemeMenuItems.Add([PSCustomObject]@{ Item = $item; Pref = $value })
        [void]$mTheme.DropDownItems.Add($item)
    }
    [void]$mAffichage.DropDownItems.Add($mTheme)
    Update-RacThemeMenuChecks
    $mAide = New-RacMenuItem "Aide"
    [void]$mAide.DropDownItems.Add((New-RacMenuItem "Mode d'emploi (instructions)..." { Show-RacHelpDialog }))
    [void]$mAide.DropDownItems.Add((New-RacMenuSeparator))
    [void]$mAide.DropDownItems.Add((New-RacMenuItem "Vérifier les mises à jour..." { Invoke-UpdateManuel }))
    [void]$mAide.DropDownItems.Add((New-RacMenuItem "Voir les logs..." { Show-Logs }))
    [void]$mAide.DropDownItems.Add((New-RacMenuItem "À propos de Raccourci..." { Show-RacAboutDialog }))
    [void]$menu.Items.AddRange(@($mFichier, $mEdition, $mOutils, $mAffichage, $mAide))
    return $menu
}

function Add-RacAboutLine($dlg, [string]$text, [bool]$bold, [single]$size) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.AutoSize = $false
    $l.Left = 20; $l.Top = $script:Rac_aboutY; $l.Width = 320; $l.Height = 20
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font("Segoe UI", $size, $style)
    $l.ForeColor = $script:RacPalette['Text']
    [void]$dlg.Controls.Add($l)
    $script:Rac_aboutY += $l.Height
}

function Show-RacAboutDialog {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "À propos de Raccourci"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.ClientSize = New-Object System.Drawing.Size(360, 400)
    $dlg.AutoScroll = $true
    $dlg.BackColor = $script:RacPalette['FormBg']
    if ($script:RacForm.Icon) { $dlg.Icon = $script:RacForm.Icon }
    $script:Rac_aboutY = 20
    Add-RacAboutLine $dlg "$script:RacAPPTITLE" $true 14
    $script:Rac_aboutY += 2
    Add-RacAboutLine $dlg "Éditeur de fichier XML" $false 9
    $script:Rac_aboutY += 8
    Add-RacAboutLine $dlg "Version : 4.9.3 (PS1 — PowerShell)" $false 9
    Add-RacAboutLine $dlg "Créé par : Simon Roy" $false 9
    Add-RacAboutLine $dlg "Organisation : CISSSSBSL · DRI" $false 9
    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = "✔ OK"; $btnOk.Width = 90; $btnOk.Height = 28
    $btnOk.Left = (360 - $btnOk.Width) / 2; $btnOk.Top = $script:Rac_aboutY + 16
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    Register-RacFlatButton $btnOk | Out-Null
    [void]$dlg.Controls.Add($btnOk)
    $dlg.AcceptButton = $btnOk
    $dlg.ClientSize = New-Object System.Drawing.Size(360, ($btnOk.Top + $btnOk.Height + 20))
    [void]$dlg.ShowDialog($script:RacForm)
    $dlg.Dispose()
}

function Show-RacHelpDialog {
    param([switch]$NoShow)
    $P = $script:RacPalette
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Mode d'emploi"
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.ShowInTaskbar = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $P['FormBg']; $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $dlg.ClientSize = New-Object System.Drawing.Size(720, 600); $dlg.MinimumSize = New-Object System.Drawing.Size(540, 440)
    if ($script:RacForm.Icon) { $dlg.Icon = $script:RacForm.Icon }
    $fTitle = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
    $fSub = New-Object System.Drawing.Font("Segoe UI", 10)
    $fHead = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $fBody = New-Object System.Drawing.Font("Segoe UI", 10.5)
    $fTip = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $tk = @()
    $tk += @{ t = "Raccourci`n"; f = $fTitle; c = $P['Text'] }
    $tk += @{ t = "Éditeur d'annuaire XML - mode d'emploi`n`n`n"; f = $fSub; c = $P['MutedText'] }
    $tk += @{ t = "Ce logiciel ouvre, modifie et enregistre le fichier d'annuaire XML`ndes téléphones, sous forme de tableau facile à éditer.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "1.  Ouvrir un fichier`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     -  « Ouvrir » (ou touche F9) : ouvre un fichier XML existant.`n     -  « Nouveau » : repart d'un tableau vide.`n     -  « ↻ Rafraîchir » : relit le fichier ouvert depuis le disque.`n     -  « 🗑 Suppr. fichier » : supprime le fichier raccourci COMPLET (confirmation ;`n         copie gardée dans l'historique) et vide le tableau.`n     -  « Import CSV » : construit le tableau à partir d'un fichier CSV.`n     -  « Import multi » : écrit les raccourcis de PLUSIEURS postes d'un coup`n         (voir 1.1).`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "1.1  CSV multi-postes`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     Fichier CSV, séparateur « ; », première ligne = en-têtes. La colonne`n     « poste » (n° de poste) est obligatoire ; les autres sont facultatives : fn, ln, ct, rt,`n     ol, ad, ar, bw, bb. Une ligne = un raccourci ; toutes les lignes d'un`n     même poste forment son raccourci. « sd » est numéroté tout seul.`n     Exemple :`n         poste;fn;ln;ct`n         49621;Jean;Tremblay;49621`n         49621;Marie;Roy;49622`n         49622;Jean;Tremblay;49621`n     (Une colonne « mac » à la place de « poste » est aussi acceptée.)`n     Chaque poste doit être dans l'index des postes ; le fichier`n     <MAC>-directory.xml s'écrit dans le dossier du poste (son x*****, sinon`n     l'établissement). Un aperçu indique les fichiers nouveaux, ceux qui`n     seront REMPLACÉS (l'ancienne version va dans l'historique) et les postes`n     ignorés ; rien n'est écrit avant ta confirmation.`n     Chaque « Import CSV » (Postes, Raccourci) propose d'abord d'enregistrer un`n     fichier modèle à remplir.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "2.  Modifier le tableau`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     -  Clique dans une cellule pour changer sa valeur directement.`n     -  Ctrl+Z pendant la saisie : annule le texte de la cellule ; sinon :`n          annule la dernière action (une cellule saisie à la fois).`n     -  Ctrl+C : copie la ou les lignes choisies, sans les colonnes vides.`n     -  « Insérer » : ajoute une ligne.  « Dupliquer » : copie la ligne.`n     -  « Supprimer » (ou touche Suppr) : efface la/les ligne(s) choisie(s).`n     -  Glisse une ligne avec la souris pour la déplacer dans le tableau.`n     -  « Annuler » (ou Ctrl+Z) : revient en arrière.`n     -  Les boutons COLONNES (enfoncé = colonne visible) affichent / masquent des colonnes.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "3.  Outils`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     -  « Config SD » : outil de configuration de la colonne SD.`n     -  « BW = 1 » / « BW = 0 » : met la colonne BW à 1 ou 0 pour TOUTES`n         les lignes.`n     -  « Sél. = 1 » / « Sél. = 0 » : idem, mais seulement pour les lignes`n         sélectionnées.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "4.  Enregistrer`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     -  « Sauvegarder » : écrit le fichier XML. L'ancienne version est`n         gardée dans l'historique (plus de fichier .bak).`n     -  « Export CSV » : enregistre le tableau au format CSV.`n     -  « 🔁 Redémarrer » (OUTILS) : redémarre le téléphone dont la MAC est`n         affichée, via le PBX (comme dans l'onglet Poste, section 8.1 ;`n         le n° de poste et l'IP du PBX viennent des index).`n     -  « Sauvegarder » s'ouvre dans le dossier du poste chargé (onglet Poste).`n     -  « 🕘 Historique / restaurer... » (menu Raccourci) : liste les`n         versions du fichier ouvert, avec aperçu, et remet l'ancienne que`n         tu choisis (la version actuelle est sauvegardée avant). Durée de`n         conservation : menu Fichier -> « Durée de l'historique ».`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "     Changements non enregistrés ?`n"; f = $fTip; c = $P['DangerAccent'] }
    $tk += @{ t = "     Si tu quittes le logiciel, fais « Nouveau » / « Ouvrir », ou charges`n     un autre poste dans l'onglet Postes (ce qui charge aussi son`n     raccourci) sans avoir sauvegardé, une question te le rappelle :`n     Oui = sauvegarder puis continuer, Non = continuer sans`n     sauvegarder, Annuler = rester. Changer d'onglet ne la pose PAS.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "5.  Apparence (thème)`n`n"; f = $fHead; c = $P['Text'] }
    $tk += @{ t = "     Retiré pour l'instant (toujours en Clair) — sera remis plus tard.`n`n`n"; f = $fBody; c = $P['Text'] }
    $tk += @{ t = "Raccourcis clavier`n"; f = $fTip; c = $P['Text'] }
    $tk += @{ t = "     F9 = Ouvrir     F12 = Quitter     Suppr = Supprimer     Ctrl+Z = Annuler     Ctrl+C = Copier"; f = $fBody; c = $P['Text'] }
    $wrap = New-Object System.Windows.Forms.Panel; $wrap.Dock = 'Fill'; $wrap.Padding = New-Object System.Windows.Forms.Padding(20, 18, 12, 6); $wrap.BackColor = $P['InputBg']
    $rtb = New-Object System.Windows.Forms.RichTextBox
    $rtb.ReadOnly = $true; $rtb.BorderStyle = 'None'; $rtb.Dock = 'Fill'; $rtb.ScrollBars = 'Vertical'; $rtb.WordWrap = $true; $rtb.TabStop = $false
    $rtb.BackColor = $P['InputBg']; $rtb.ForeColor = $P['Text']
    [void]$wrap.Controls.Add($rtb)
    $bar = New-Object System.Windows.Forms.FlowLayoutPanel; $bar.Dock = 'Bottom'; $bar.Height = 54; $bar.FlowDirection = 'RightToLeft'; $bar.BackColor = $P['FormBg']; $bar.Padding = New-Object System.Windows.Forms.Padding(0, 11, 14, 0)
    $close = New-Object System.Windows.Forms.Button; $close.Text = "✖ Fermer"; $close.Width = 110; $close.Height = 30; $close.DialogResult = [System.Windows.Forms.DialogResult]::OK
    Register-RacFlatButton $close | Out-Null
    [void]$bar.Controls.Add($close)
    [void]$dlg.Controls.Add($wrap); [void]$dlg.Controls.Add($bar)
    $dlg.AcceptButton = $close; $dlg.CancelButton = $close
    $rtb.CreateControl()
    foreach ($b in $tk) { $rtb.SelectionFont = $b.f; $rtb.SelectionColor = $b.c; $rtb.AppendText($b.t) }
    $rtb.SelectionStart = 0; $rtb.SelectionLength = 0
    $dlg.Add_Shown({ $rtb.SelectionStart = 0; $rtb.ScrollToCaret() }.GetNewClosure())
    if ($NoShow) { $bar.Visible = $false; return $dlg }
    [void]$dlg.ShowDialog($script:RacForm)
    $dlg.Dispose()
}

function Build-RacMainForm {
    param([switch]$SuppressMenu)
    $script:RacForm = New-Object System.Windows.Forms.Form
    $script:RacForm.Text = "$script:RacAPPTITLE"
    $script:RacForm.ClientSize = New-Object System.Drawing.Size(1280, 720)
    $script:RacForm.MinimumSize = New-Object System.Drawing.Size(900, 500)
    $script:RacForm.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Point)
    Register-RacTheme $script:RacForm 'BackColor' 'FormBg'
    $script:RacForm.KeyPreview = $true
	$script:RacForm.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $icoPath = Join-Path $PSScriptRoot "telm.ico"
    if (Test-Path -LiteralPath $icoPath) {
        try { $script:RacForm.Icon = New-Object System.Drawing.Icon($icoPath) } catch {}
    }
    $status = New-Object System.Windows.Forms.StatusStrip
    Register-RacTheme $status 'BackColor' 'StatusBg'
    $script:RacStatusLbl = New-Object System.Windows.Forms.ToolStripStatusLabel
    $script:RacStatusLbl.Text = "Prêt"
    $script:RacStatusLbl.Spring = $true
    $script:RacStatusLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    Register-RacTheme $script:RacStatusLbl 'ForeColor' 'StatusText'
    [void]$status.Items.Add($script:RacStatusLbl)
    $script:RacStatusInfoLbl = New-Object System.Windows.Forms.ToolStripStatusLabel
    $script:RacStatusInfoLbl.Text = "$($script:APPNAME) v$($script:VERSION) $($script:STAGE) — PowerShell Mobile"
    $script:RacStatusInfoLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    Register-RacTheme $script:RacStatusInfoLbl 'ForeColor' 'MutedText'
    [void]$status.Items.Add($script:RacStatusInfoLbl)
    Register-UpdateLabel $script:RacStatusInfoLbl
    $tbl = New-Object System.Windows.Forms.TableLayoutPanel
    $tbl.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tbl.RowCount = 4
    $tbl.ColumnCount = 1
    $tbl.Margin = [System.Windows.Forms.Padding]::Empty
    $tbl.Padding = [System.Windows.Forms.Padding]::Empty
    [void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 54)))
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 160)))
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 46)))
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    $hdr = New-RacHeaderPanel
    $hdr.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tb = New-RacToolbarPanel
    $tb.Dock = [System.Windows.Forms.DockStyle]::Fill
    if ($SuppressMenu -and $script:RacBtnQuit) { $script:RacBtnQuit.Visible = $false }
    $srch = New-RacSearchPanel
    $srch.Dock = [System.Windows.Forms.DockStyle]::Fill
    New-RacGridControl
    $script:RacGrid.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tbl.Controls.Add($hdr, 0, 0)
    $tbl.Controls.Add($tb, 0, 1)
    $tbl.Controls.Add($srch, 0, 2)
    $tbl.Controls.Add($script:RacGrid, 0, 3)
    [void]$script:RacForm.Controls.Add($tbl)
    [void]$script:RacForm.Controls.Add($status)
    if (-not $SuppressMenu) {
        $menu = New-RacMainMenuStrip
        [void]$script:RacForm.Controls.Add($menu)
        $script:RacForm.MainMenuStrip = $menu
    }
    $script:racSuppressMenu = [bool]$SuppressMenu
    $script:RacForm.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F9) { Invoke-RacOuvrir; $e.Handled = $true }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F12) {
            if ($script:racSuppressMenu) { if ($script:HubForm) { $script:HubForm.Close() } }
            else { $script:RacForm.Close() }
            $e.Handled = $true
        }
        elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::Z -and -not $script:RacGrid.IsCurrentCellInEditMode -and $sender.ActiveControl -isnot [System.Windows.Forms.TextBoxBase]) { Invoke-RacUndo; $e.Handled = $true }
    })
    $script:RacForm.Add_FormClosing({
        param($sender, $e)
        if ($script:RacModified) {
            $r = [CenteredMessageBox]::Show($script:RacForm,
                "Des modifications n'ont pas été sauvegardées.`nQuitter quand même ?",
                "Modifications non sauvegardées",
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning,
                [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { $e.Cancel = $true; return }
        }
        Export-RacPrefs
    })
    return $script:RacForm
}
try {
    Add-Type -Namespace Native -Name UxTheme -MemberDefinition '[System.Runtime.InteropServices.DllImport("uxtheme.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetWindowTheme(System.IntPtr hWnd, string pszSubAppName, string pszSubIdList);' -ErrorAction SilentlyContinue
} catch {}

function Set-ScrollbarSombre([System.Windows.Forms.Control]$ctrl) {
    if (-not $ctrl) { return }
    try {
        $nom = if (Get-EffDark) { "DarkMode_Explorer" } else { "Explorer" }
        [void][Native.UxTheme]::SetWindowTheme($ctrl.Handle, $nom, $null)
    } catch {}
}

function Add-EmbeddedForm([System.Windows.Forms.TabPage]$page, [System.Windows.Forms.Form]$childForm) {
    $childForm.TopLevel = $false
    $childForm.FormBorderStyle = 'None'
    $childForm.Dock = 'Fill'
    $page.Controls.Add($childForm)
    $childForm.Show()
}

function Show-CombinedHelpDialog {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Mode d'emploi -- Postes + Raccourci"; $dlg.StartPosition = 'CenterParent'; $dlg.ShowInTaskbar = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $P.FormBg; $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $dlg.ClientSize = New-Object System.Drawing.Size(760, 640); $dlg.MinimumSize = New-Object System.Drawing.Size(560, 460)
    $tabsAide = New-Object System.Windows.Forms.TabControl; $tabsAide.Dock = 'Fill'
    $pgEdit = New-Object System.Windows.Forms.TabPage; $pgEdit.Text = "Postes"
    $pgRac = New-Object System.Windows.Forms.TabPage; $pgRac.Text = "Raccourci"
    $tabsAide.Controls.AddRange(@($pgEdit, $pgRac))
    Add-EmbeddedForm $pgEdit (Show-Help -NoShow)
    Add-EmbeddedForm $pgRac (Show-RacHelpDialog -NoShow)
    $barAide = New-Object System.Windows.Forms.FlowLayoutPanel; $barAide.Dock = 'Bottom'; $barAide.Height = 54; $barAide.FlowDirection = 'RightToLeft'; $barAide.BackColor = $P.FormBg; $barAide.Padding = New-Object System.Windows.Forms.Padding(0, 11, 14, 0)
    $closeAide = New-Object System.Windows.Forms.Button; $closeAide.Text = "✖ Fermer"; $closeAide.DialogResult = 'OK'; $closeAide.Width = 110; $closeAide.Height = 30
    $closeAide.FlatStyle = 'Flat'; $closeAide.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $closeAide; $closeAide.BackColor = $P.Button; $closeAide.ForeColor = $P.Text
    [void]$barAide.Controls.Add($closeAide)
    $dlg.AcceptButton = $closeAide; $dlg.CancelButton = $closeAide
    [void]$dlg.Controls.Add($tabsAide)
    [void]$dlg.Controls.Add($barAide)
    [void]$dlg.ShowDialog($script:HubForm)
}

function Test-JsonObjetTable($valeur) {
    if ($null -eq $valeur) { return $false }
    if ($valeur -is [string] -or $valeur -is [System.ValueType] -or $valeur -is [object[]]) { return $false }
    return ($valeur -is [System.Management.Automation.PSCustomObject] -or $valeur -is [System.Collections.IDictionary])
}

function Format-JsonCellule($valeur) {
    if ($null -eq $valeur) { return '' }
    if ($valeur -is [string]) {
        if ($valeur.IndexOf('.') -ge 0 -and $valeur -match '^-?\d+\.0+$') { return ($valeur -replace '\.0+$', '') }
        return $valeur
    }
    if ($valeur -is [bool]) { return $(if ($valeur) { 'true' } else { 'false' }) }
    if ($valeur -is [object[]] -or (Test-JsonObjetTable $valeur)) {
        try { return ($valeur | ConvertTo-Json -Depth 6 -Compress) } catch { return "$valeur" }
    }
    $s = "$valeur"
    if ($s -match '^-?\d+\.0+$') { $s = $s -replace '\.0+$', '' }
    return $s
}

function Update-JsonTypeColonne($types, [string]$col, $valeur) {
    if ($types[$col] -eq 'txt') { return }
    if ($null -eq $valeur) { return }
    if ($valeur -is [string]) { if ("$valeur".Trim()) { $types[$col] = 'txt' }; return }
    if ($valeur -is [bool]) { $types[$col] = 'txt'; return }
    if ($valeur -is [System.ValueType]) { $types[$col] = 'num'; return }
    $types[$col] = 'txt'
}

function Add-JsonColonne($modele, $types, [string]$nomReel) {
    $aff = if ([string]::IsNullOrWhiteSpace($nomReel)) { '(sans nom)' } else { "$nomReel" }
    if ($modele.NomsReels.ContainsKey($aff) -and $modele.NomsReels[$aff] -ne $nomReel) {
        $i = 2
        while ($modele.NomsReels.ContainsKey(($aff + '_' + $i))) { $i++ }
        $aff = $aff + '_' + $i
    }
    if (-not $modele.NomsReels.ContainsKey($aff)) {
        $modele.NomsReels[$aff] = $nomReel
        $modele.Colonnes.Add($aff)
        $types[$aff] = $null
    }
    return $aff
}

function Get-JsonTableModele([string]$chemin) {
    $m = [pscustomobject]@{
        Forme       = 'vide'
        NomTableau  = $null
        Colonnes    = (New-Object System.Collections.Generic.List[string])
        Cles        = @()
        NomsReels   = @{}
        ColonnesNum = @{}
        Lignes      = (New-Object System.Collections.Generic.List[object])
        Meta        = [ordered]@{}
        Erreur      = $null
        Resume      = ''
    }
    $types = @{}
    if (-not (Test-Path -LiteralPath $chemin)) { $m.Forme = 'inconnu'; $m.Erreur = "Fichier introuvable : $chemin"; return $m }
    try { $texte = [IO.File]::ReadAllText($chemin) } catch { $m.Forme = 'inconnu'; $m.Erreur = "Erreur de lecture : $($_.Exception.Message)"; return $m }
    if (-not "$texte".Trim()) { $m.Forme = 'vide'; $m.Resume = "Fichier vide."; return $m }
    try { $racine = ConvertFrom-JsonTolerant $texte }
    catch { $m.Forme = 'inconnu'; $m.Erreur = "JSON invalide : $($_.Exception.Message)"; return $m }
    $entrees = $null
    if ($racine -is [object[]]) {
        $m.Forme = 'tableau'; $entrees = @($racine)
    }
    elseif (Test-JsonObjetTable $racine) {
        foreach ($p in (Get-JsonProprietes $racine)) {
            if ($p.Valeur -is [object[]] -and (@($p.Valeur) | Where-Object { Test-JsonObjetTable $_ }).Count -gt 0) {
                $m.Forme = 'enveloppe'; $m.NomTableau = $p.Nom; $entrees = @($p.Valeur)
                break
            }
        }
        if ($m.Forme -eq 'enveloppe') {
            foreach ($p in (Get-JsonProprietes $racine)) {
                if ($p.Nom -eq $m.NomTableau) { continue }
                $m.Meta[$p.Nom] = $p.Valeur
            }
        }
        else {
            $ok = $false
            foreach ($p in (Get-JsonProprietes $racine)) { if ($p.Valeur -is [object[]] -or (Test-JsonObjetTable $p.Valeur)) { $ok = $true; break } }
            if (-not $ok) { $m.Forme = 'inconnu'; $m.Erreur = "Structure JSON non reconnue (ni tableau d'objets, ni arbre Ville/Établissement)."; return $m }
            $m.Forme = 'plan'
            $m.Cles = @('Ville', 'Etablissement')
            [void](Add-JsonColonne $m $types 'Ville'); $types['Ville'] = 'txt'
            [void](Add-JsonColonne $m $types 'Etablissement'); $types['Etablissement'] = 'txt'
            $nbVilles = 0
            foreach ($pv in (Get-JsonProprietes $racine)) {
                $nbVilles++
                $groupes = New-Object System.Collections.Generic.List[object]
                if ($pv.Valeur -is [object[]]) {
                    $groupes.Add([pscustomobject]@{ Nom = ''; Entrees = @($pv.Valeur) })
                }
                elseif (Test-JsonObjetTable $pv.Valeur) {
                    foreach ($pe in (Get-JsonProprietes $pv.Valeur)) {
                        if ($pe.Valeur -is [object[]]) { $groupes.Add([pscustomobject]@{ Nom = $pe.Nom; Entrees = @($pe.Valeur) }) }
                        elseif (Test-JsonObjetTable $pe.Valeur) { $groupes.Add([pscustomobject]@{ Nom = $pe.Nom; Entrees = @($pe.Valeur) }) }
                    }
                }
                foreach ($g in $groupes) {
                    foreach ($e in $g.Entrees) {
                        $ligne = [ordered]@{ Ville = "$($pv.Nom)"; Etablissement = "$($g.Nom)" }
                        if (Test-JsonObjetTable $e) {
                            foreach ($pp in (Get-JsonProprietes $e)) {
                                $aff = Add-JsonColonne $m $types $pp.Nom
                                Update-JsonTypeColonne $types $aff $pp.Valeur
                                $ligne[$aff] = Format-JsonCellule $pp.Valeur
                            }
                        }
                        else {
                            $aff = Add-JsonColonne $m $types 'Valeur'
                            Update-JsonTypeColonne $types $aff $e
                            $ligne[$aff] = Format-JsonCellule $e
                        }
                        $m.Lignes.Add($ligne)
                    }
                }
            }
            foreach ($c in $m.Colonnes) { $m.ColonnesNum[$c] = ($types[$c] -eq 'num') }
            $m.Resume = "$($m.Lignes.Count) plage(s) · $nbVilles ville(s)"
            return $m
        }
    }
    else {
        $m.Forme = 'inconnu'; $m.Erreur = "Structure JSON non reconnue (valeur simple à la racine)."; return $m
    }
    $colCache = @{}
    $typeLocked = @{}
    foreach ($e in @($entrees)) {
        $ligne = [ordered]@{}
        if ($e -is [System.Collections.IDictionary]) {
            foreach ($k in $e.Keys) {
                $val = $e[$k]
                $aff = $colCache[$k]
                if (-not $aff) { $aff = Add-JsonColonne $m $types "$k"; $colCache[$k] = $aff }
                if (-not $typeLocked[$aff]) {
                    if ($null -ne $val) {
                        if ($val -is [string]) { if ("$val".Trim()) { $types[$aff] = 'txt'; $typeLocked[$aff] = $true } }
                        elseif ($val -is [bool]) { $types[$aff] = 'txt'; $typeLocked[$aff] = $true }
                        elseif ($val -is [System.ValueType]) { $types[$aff] = 'num' }
                        else { $types[$aff] = 'txt'; $typeLocked[$aff] = $true }
                    }
                }
                $ligne[$aff] = Format-JsonCellule $val
            }
        }
        elseif (Test-JsonObjetTable $e) {
            foreach ($pp in (Get-JsonProprietes $e)) {
                $aff = Add-JsonColonne $m $types $pp.Nom
                Update-JsonTypeColonne $types $aff $pp.Valeur
                $ligne[$aff] = Format-JsonCellule $pp.Valeur
            }
        }
        else {
            $aff = Add-JsonColonne $m $types 'Valeur'
            Update-JsonTypeColonne $types $aff $e
            $ligne[$aff] = Format-JsonCellule $e
        }
        $m.Lignes.Add($ligne)
    }
    foreach ($c in $m.Colonnes) { $m.ColonnesNum[$c] = ($types[$c] -eq 'num') }
    $detail = @(foreach ($k in $m.Meta.Keys) { if ($m.Meta[$k] -is [object[]] -or (Test-JsonObjetTable $m.Meta[$k])) { continue }; "$k = $($m.Meta[$k])" })
    $m.Resume = "$($m.Lignes.Count) ligne(s)" + $(if ($detail.Count) { " · " + ($detail -join ' · ') } else { '' })
    return $m
}

function ConvertTo-JsonValeurTable($texte, [bool]$numerique) {
    $t = "$texte"
    if (-not $numerique) { return $t }
    $n = $t.Trim()
    if ($n -match '^-?\d+$') { try { return [int64]$n } catch { return $t } }
    if ($n -match '^-?\d+\.\d+$') { try { return [double]$n } catch { return $t } }
    return $t
}

function ConvertTo-JsonLisible($obj, [int]$profondeur = 12) {
    $json = $obj | ConvertTo-Json -Depth $profondeur
    $ev = [System.Text.RegularExpressions.MatchEvaluator] {
        param($mm)
        $code = [int]("0x" + $mm.Groups[2].Value)
        if ($code -lt 0x20) { return $mm.Value }
        return $mm.Groups[1].Value + [string][char]$code
    }
    try { return [System.Text.RegularExpressions.Regex]::Replace($json, '(?<!\\)((?:\\\\)*)\\u([0-9a-fA-F]{4})', $ev) } catch { return $json }
}

function New-JsonDepuisTable($modele, $lignes) {
    $nr = $modele.NomsReels
    switch ($modele.Forme) {
        'plan' {
            $arbre = [ordered]@{}
            $colsEntree = @($modele.Colonnes | Where-Object { $modele.Cles -notcontains $_ })
            foreach ($l in $lignes) {
                $ville = "$($l['Ville'])".Trim()
                $etab = "$($l['Etablissement'])".Trim()
                if (-not $arbre.Contains($ville)) { $arbre[$ville] = [ordered]@{} }
                if (-not $arbre[$ville].Contains($etab)) { $arbre[$ville][$etab] = (New-Object System.Collections.Generic.List[object]) }
                $e = [ordered]@{}
                foreach ($c in $colsEntree) { $e[$nr[$c]] = (ConvertTo-JsonValeurTable $l[$c] $modele.ColonnesNum[$c]) }
                $arbre[$ville][$etab].Add([pscustomobject]$e)
            }
            return $arbre
        }
        'enveloppe' {
            $arr = @(foreach ($l in $lignes) {
                    $e = [ordered]@{}
                    foreach ($c in $modele.Colonnes) { $e[$nr[$c]] = (ConvertTo-JsonValeurTable $l[$c] $modele.ColonnesNum[$c]) }
                    [pscustomobject]$e
                })
            $obj = [ordered]@{}
            foreach ($k in $modele.Meta.Keys) { $obj[$k] = $modele.Meta[$k] }
            if ($obj.Contains('Genere')) { $obj['Genere'] = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss') }
            foreach ($k in @('NombrePostes', 'NombrePlages', 'Nombre')) { if ($obj.Contains($k)) { $obj[$k] = $arr.Count } }
            $obj[$modele.NomTableau] = @($arr)
            return $obj
        }
        default {
            return @(foreach ($l in $lignes) {
                    $e = [ordered]@{}
                    foreach ($c in $modele.Colonnes) { $e[$nr[$c]] = (ConvertTo-JsonValeurTable $l[$c] $modele.ColonnesNum[$c]) }
                    [pscustomobject]$e
                })
        }
    }
}

# Couleur des liens (IP cliquables) ; une fonction, car $script:Dark/Light sont vides dans une fermeture (GetNewClosure).
function Get-CouleurLien { if (Get-EffDark) { $script:Dark.Accent } else { $script:Light.Accent } }

function New-JsonTableTabContent([System.Windows.Forms.TabPage]$page, [string]$cheminFichier, [scriptblock]$ApresSauvegarde, [scriptblock]$OnDoubleClickRow = $null) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $page.BackColor = $P.FormBg
    $nomFichier = Split-Path -Leaf $cheminFichier
    $barre = New-Object System.Windows.Forms.Panel; $barre.Dock = 'Top'; $barre.Height = 46; $barre.BackColor = $P.ToolbarBg
    $btnRafraichir = New-Object System.Windows.Forms.Button; $btnRafraichir.Text = "↻ Rafraîchir"; $btnRafraichir.Left = 12; $btnRafraichir.Top = 8; $btnRafraichir.Width = 118; $btnRafraichir.Height = 32
    $btnSave = New-Object System.Windows.Forms.Button; $btnSave.Text = "💾 Sauvegarder"; $btnSave.Left = 136; $btnSave.Top = 8; $btnSave.Width = 130; $btnSave.Height = 32
    $btnExportTxt = New-Object System.Windows.Forms.Button; $btnExportTxt.Text = "📄 Texte"; $btnExportTxt.Left = 272; $btnExportTxt.Top = 8; $btnExportTxt.Width = 96; $btnExportTxt.Height = 32
    $btnExportCsv = New-Object System.Windows.Forms.Button; $btnExportCsv.Text = "📄 CSV"; $btnExportCsv.Left = 374; $btnExportCsv.Top = 8; $btnExportCsv.Width = 88; $btnExportCsv.Height = 32
    $btnTexte = New-Object System.Windows.Forms.Button; $btnTexte.Text = "📝 Éditer"; $btnTexte.Left = 468; $btnTexte.Top = 8; $btnTexte.Width = 88; $btnTexte.Height = 32
    $boutons = @($btnRafraichir, $btnSave, $btnExportTxt, $btnExportCsv, $btnTexte)
    foreach ($b in $boutons) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P.Button; $b.ForeColor = $P.Text }
    $tip = New-Object System.Windows.Forms.ToolTip
    $tip.SetToolTip($btnRafraichir, "Relire $nomFichier depuis le disque")
    $tip.SetToolTip($btnSave, "Réécrire $nomFichier à partir de la table (le JSON est régénéré)")
    $tip.SetToolTip($btnExportTxt, "Exporter la table en texte aligné (.txt)")
    $tip.SetToolTip($btnExportCsv, "Exporter la table en .csv (ouvrable dans Excel)")
    $tip.SetToolTip($btnTexte, "Ouvrir le JSON brut dans le Bloc-notes")
    $panFiltre = New-Object System.Windows.Forms.Panel; $panFiltre.Dock = 'Right'; $panFiltre.Width = 212; $panFiltre.BackColor = $P.ToolbarBg
    $lblFiltre = New-Object System.Windows.Forms.Label; $lblFiltre.Text = "🔎 Filtre :"; $lblFiltre.AutoSize = $true; $lblFiltre.Left = 2; $lblFiltre.Top = 16; $lblFiltre.ForeColor = $P.Text
    $txtFiltre = New-Object System.Windows.Forms.TextBox; $txtFiltre.Left = 78; $txtFiltre.Top = 10; $txtFiltre.Width = 104; $txtFiltre.Height = 28
    $txtFiltre.BackColor = $P.Input; $txtFiltre.ForeColor = $P.Text; $txtFiltre.BorderStyle = 'FixedSingle'
    $tip.SetToolTip($txtFiltre, "Affiche seulement les lignes contenant ce texte (toutes colonnes)")
    $btnClearFiltre = New-Object System.Windows.Forms.Button; $btnClearFiltre.Text = "✖"; $btnClearFiltre.Top = 10; $btnClearFiltre.Width = 22; $btnClearFiltre.Height = 28
    $btnClearFiltre.FlatStyle = 'Flat'; $btnClearFiltre.FlatAppearance.BorderColor = $P.ButtonBorder; Set-BoutonArrondi $btnClearFiltre; $btnClearFiltre.BackColor = $P.Button; $btnClearFiltre.ForeColor = $P.Text
    $btnClearFiltre.Left = $txtFiltre.Left + $txtFiltre.Width + 4
    $tip.SetToolTip($btnClearFiltre, "Effacer le filtre")
    $btnClearFiltre.Add_Click({ $txtFiltre.Clear() }.GetNewClosure())
    [void]$panFiltre.Controls.AddRange(@($lblFiltre, $txtFiltre, $btnClearFiltre))
    $statusJson = New-Object System.Windows.Forms.StatusStrip; $statusJson.Dock = 'Bottom'; $statusJson.BackColor = $P.StatusBg
    $lbl = New-Object System.Windows.Forms.ToolStripStatusLabel; $lbl.Text = "Prêt"; $lbl.Spring = $true; $lbl.TextAlign = 'MiddleLeft'
    $lbl.ForeColor = $P.StatusText
    [void]$statusJson.Items.Add($lbl)
    $lblInfo = New-Object System.Windows.Forms.ToolStripStatusLabel; $lblInfo.Text = "$($script:APPNAME) v$($script:VERSION) $($script:STAGE) — PowerShell Mobile"; $lblInfo.TextAlign = 'MiddleRight'
    $lblInfo.ForeColor = $P.Muted
    [void]$statusJson.Items.Add($lblInfo)
    Register-UpdateLabel $lblInfo
    $grille = New-Object System.Windows.Forms.DataGridView
    $grille.Dock = 'Fill'
    $grille.AllowUserToAddRows = $true
    $grille.AllowUserToDeleteRows = $true
    $grille.AllowUserToOrderColumns = $true
    $grille.AllowUserToResizeRows = $false
    $grille.RowHeadersWidth = 28
    $grille.BorderStyle = 'None'
    $grille.BackgroundColor = $P.Grid
    $grille.EnableHeadersVisualStyles = $false
    $grille.SelectionMode = 'CellSelect'
    $grille.MultiSelect = $true
    $grille.AutoGenerateColumns = $true
    $grille.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $grille.ColumnHeadersHeightSizeMode = 'AutoSize'
    $menuGrille = New-Object System.Windows.Forms.ContextMenuStrip
    $miSupprimer = New-Object System.Windows.Forms.ToolStripMenuItem
    $miSupprimer.Text = "🗑 Supprimer la ou les lignes sélectionnées"
    [void]$menuGrille.Items.Add($miSupprimer)
    $grille.ContextMenuStrip = $menuGrille
    $colsIp = @('ip', 'IP PBX')
    $policeLien = New-Object System.Drawing.Font($grille.Font, [System.Drawing.FontStyle]::Underline)
    $ipDeCellule = {
        param($g, $r, $c)
        if ($r -lt 0 -or $c -lt 0 -or $colsIp -notcontains $g.Columns[$c].Name) { return $null }
        $v = "$($g.Rows[$r].Cells[$c].Value)".Trim()
        if (Test-PbxIp $v) { $v } else { $null }
    }.GetNewClosure()
    $grille.Add_CellFormatting({
        param($s, $e)
        if (& $ipDeCellule $s $e.RowIndex $e.ColumnIndex) { $e.CellStyle.Font = $policeLien; $e.CellStyle.ForeColor = Get-CouleurLien }
    }.GetNewClosure())
    $grille.Add_CellClick({ param($s, $e) $ip = & $ipDeCellule $s $e.RowIndex $e.ColumnIndex; if ($ip) { $poste = if ($s.Columns.Contains('Poste')) { "$($s.Rows[$e.RowIndex].Cells['Poste'].Value)" } else { '' }; Open-PbxWeb $ip $poste } }.GetNewClosure())
    $grille.Add_CellMouseEnter({ param($s, $e) $s.Cursor = $(if (& $ipDeCellule $s $e.RowIndex $e.ColumnIndex) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }) }.GetNewClosure())
    $grille.Add_MouseLeave({ param($s, $e) $s.Cursor = [System.Windows.Forms.Cursors]::Default })
    $etat = [pscustomobject]@{ Modele = $null; Table = $null; Vue = $null; Modifie = $false; DerniereEcriture = $null; ColCalc = @() }
    $appliquerTheme = {
        param($P2)
        $page.BackColor = $P2.FormBg
        $barre.BackColor = $P2.ToolbarBg
        $panFiltre.BackColor = $P2.ToolbarBg
        $lblFiltre.ForeColor = $P2.Text
        $txtFiltre.BackColor = $P2.Input; $txtFiltre.ForeColor = $P2.Text
        $btnClearFiltre.FlatAppearance.BorderColor = $P2.ButtonBorder; Set-BoutonArrondi $btnClearFiltre; $btnClearFiltre.BackColor = $P2.Button; $btnClearFiltre.ForeColor = $P2.Text
        $statusJson.BackColor = $P2.StatusBg
        $lbl.ForeColor = $P2.StatusText
        $lblInfo.ForeColor = $P2.Muted
        foreach ($b in $boutons) { $b.FlatAppearance.BorderColor = $P2.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P2.Button; $b.ForeColor = $P2.Text }
        $grille.BackgroundColor = $P2.Grid
        $grille.GridColor = $P2.Border
        $grille.DefaultCellStyle.BackColor = $P2.Grid
        $grille.DefaultCellStyle.ForeColor = $P2.Text
        $grille.DefaultCellStyle.SelectionBackColor = $P2.Hover
        $grille.DefaultCellStyle.SelectionForeColor = $P2.Text
        $grille.AlternatingRowsDefaultCellStyle.BackColor = $P2.FormBg
        $grille.AlternatingRowsDefaultCellStyle.ForeColor = $P2.Text
        $grille.AlternatingRowsDefaultCellStyle.SelectionBackColor = $P2.Hover
        $grille.AlternatingRowsDefaultCellStyle.SelectionForeColor = $P2.Text
        $grille.ColumnHeadersDefaultCellStyle.BackColor = $P2.ToolbarBg
        $grille.ColumnHeadersDefaultCellStyle.ForeColor = $P2.Text
        $grille.ColumnHeadersDefaultCellStyle.SelectionBackColor = $P2.ToolbarBg
        $grille.ColumnHeadersDefaultCellStyle.SelectionForeColor = $P2.Text
        $grille.RowHeadersDefaultCellStyle.BackColor = $P2.ToolbarBg
        $grille.RowHeadersDefaultCellStyle.ForeColor = $P2.Text
        $menuGrille.BackColor = $P2.Button; $menuGrille.ForeColor = $P2.Text
        foreach ($sc in $grille.Controls) { Set-ScrollbarSombre $sc }
    }.GetNewClosure()
    if (-not $script:JsonTabThemeAppliers) { $script:JsonTabThemeAppliers = New-Object System.Collections.Generic.List[scriptblock] }
    $script:JsonTabThemeAppliers.Add($appliquerTheme)
    if (-not $script:JsonTabScrollables) { $script:JsonTabScrollables = New-Object System.Collections.Generic.List[System.Windows.Forms.Control] }
    $script:JsonTabScrollables.Add($grille)
    $marquerModifie = {
        $etat.Modifie = $true
        if ($lbl.Text -notlike "*(modifié*") { $lbl.Text = "$nomFichier — $($etat.Modele.Resume)  (modifié, non enregistré)" }
    }.GetNewClosure()
    $dimensionner = {
        if ($grille.Columns.Count -eq 0) { return }
        try {
            $grille.AutoResizeColumns([System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::DisplayedCells)
            $total = 0
            foreach ($c in $grille.Columns) {
                $c.AutoSizeMode = 'None'
                $c.Width = [Math]::Max(70, [Math]::Min(260, $c.Width + 14))
                $c.SortMode = 'Automatic'
                $total += $c.Width
            }
            $dispo = $grille.ClientSize.Width - $grille.RowHeadersWidth - 22
            if ($total -lt $dispo) { $grille.Columns[$grille.Columns.Count - 1].AutoSizeMode = 'Fill' }
        }
        catch {}
    }.GetNewClosure()
    $appliquerFiltre = {
        if (-not $etat.Table) { return }
        $q = "$($txtFiltre.Text)".Trim()
        $expr = ""
        if ($q) {
            $esc = $q -replace "'", "''"
            $esc = $esc -replace '\[', '[[]'
            $esc = $esc -replace '%', '[%]'
            $esc = $esc -replace '\*', '[*]'
            $clauses = @(foreach ($c in (@($etat.Modele.Colonnes) + @($etat.ColCalc))) { "[$c] LIKE '%$esc%'" })
            if ($clauses.Count) { $expr = ($clauses -join ' OR ') }
        }
        try {
            $nouvelleVue = New-Object System.Data.DataView($etat.Table, $expr, "", [System.Data.DataViewRowState]::CurrentRows)
        } catch {
            $nouvelleVue = New-Object System.Data.DataView($etat.Table)
        }
        $etat.Vue = $nouvelleVue
        $grille.DataSource = $etat.Vue
        & $dimensionner
    }.GetNewClosure()
    $charger = {
        $modele = Get-JsonTableModele $cheminFichier
        $etat.Modele = $modele
        $etat.Modifie = $false
        $grille.DataSource = $null
        $grille.Columns.Clear()
        $table = New-Object System.Data.DataTable
        foreach ($c in $modele.Colonnes) { [void]$table.Columns.Add($c, [string]) }
        foreach ($l in $modele.Lignes) {
            $r = $table.NewRow()
            foreach ($c in $modele.Colonnes) { $r[$c] = [string]$l[$c] }
            $table.Rows.Add($r)
        }
        $etat.ColCalc = @()
        if ($nomFichier -ieq 'Poste_Index.json' -and $table.Columns.Contains('Ville') -and $table.Columns.Contains('Etablissement')) {
            Load-PbxIp
            [void]$table.Columns.Add('IP PBX', [string])
            foreach ($r in $table.Rows) { $r['IP PBX'] = Get-PbxIp "$($r['Ville'])" "$($r['Etablissement'])" }
            $table.Columns['IP PBX'].ReadOnly = $true
            $etat.ColCalc = @('IP PBX')
        }
        $table.AcceptChanges()
        $vue = New-Object System.Data.DataView($table)
        $etat.Table = $table; $etat.Vue = $vue
        try { $etat.DerniereEcriture = (Get-Item -LiteralPath $cheminFichier -ErrorAction Stop).LastWriteTimeUtc } catch { $etat.DerniereEcriture = $null }
        $grille.DataSource = $vue
        & $dimensionner
        & $appliquerFiltre
        $peutEditer = @('plan', 'enveloppe', 'tableau') -contains $modele.Forme
        $grille.ReadOnly = -not $peutEditer
        $grille.AllowUserToAddRows = $peutEditer
        $grille.AllowUserToDeleteRows = $peutEditer
        $btnSave.Enabled = $peutEditer
        if ($modele.Erreur) { $lbl.Text = "$nomFichier — $($modele.Erreur)   (« 📝 » pour corriger le JSON à la main)" }
        else { $lbl.Text = "$nomFichier — $($modele.Resume)" }
    }.GetNewClosure()
    $fnMsg = Get-Item Function:\Msg
    $chargerAvecPopup = {
        $prog = Show-ProgressPopup "Chargement" "Chargement de $nomFichier..." (Get-AppOwner)
        try { & $charger }
        finally { Close-ProgressPopup $prog }
    }.GetNewClosure()
    $rafraichir = {
        if ($etat.Modifie) {
            $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Des modifications ne sont pas enregistrées. Les abandonner et relire le fichier ?", "Rafraîchir", 'YesNo', 'Warning')
            if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        }
        & $chargerAvecPopup
    }.GetNewClosure()
    $rechargerSiChange = {
        if ($etat.Modifie) { return }
        $ecrit = $null
        try { $ecrit = (Get-Item -LiteralPath $cheminFichier -ErrorAction Stop).LastWriteTimeUtc } catch {}
        if ($ecrit -and $etat.DerniereEcriture -and $ecrit -eq $etat.DerniereEcriture) { return }
        & $chargerAvecPopup
    }.GetNewClosure()
    $lireLignes = {
        try { [void]$grille.EndEdit() } catch {}
        try { $cm = $grille.BindingContext[$etat.Vue]; if ($cm) { $cm.EndCurrentEdit() } } catch {}
        $out = New-Object System.Collections.Generic.List[object]
        foreach ($r in $etat.Table.Rows) {
            if ($r.RowState -eq [System.Data.DataRowState]::Deleted) { continue }
            $vals = [ordered]@{}
            $vide = $true
            foreach ($c in $etat.Modele.Colonnes) {
                $v = [string]$r[$c]
                $vals[$c] = $v
                if ($v.Trim()) { $vide = $false }
            }
            if ($vide) { continue }
            $out.Add($vals)
        }
        return , $out
    }.GetNewClosure()
    $sauvegarder = {
        if (-not $etat.Table -or -not $etat.Modele) { return }
        if ($etat.Modele.Erreur) { & $fnMsg.ScriptBlock "Impossible de réécrire ce fichier : il n'a pas pu être lu comme une table.`r`n`r`n$($etat.Modele.Erreur)" "Sauvegarder" 'Warning'; return }
        $lignes = & $lireLignes
        if ($etat.Modele.Forme -eq 'plan') {
            $sansVille = @($lignes | Where-Object { -not "$($_['Ville'])".Trim() })
            if ($sansVille.Count -gt 0) { & $fnMsg.ScriptBlock "$($sansVille.Count) ligne(s) sans « Ville » -- chaque plage doit appartenir à une ville. Corrige avant de sauvegarder." "Sauvegarder" 'Warning'; return }
        }
        try {
            $objet = New-JsonDepuisTable $etat.Modele $lignes
            $json = ConvertTo-JsonLisible $objet
            [void](ConvertFrom-JsonTolerant $json)
            $tmp = "$cheminFichier.tmp"
            [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
            Move-Item -LiteralPath $tmp -Destination $cheminFichier -Force
        }
        catch {
            & $fnMsg.ScriptBlock "Échec de la sauvegarde :`r`n$($_.Exception.Message)" "Sauvegarder" 'Error'
            return
        }
        $n = $lignes.Count
        & $chargerAvecPopup
        if ($ApresSauvegarde) { try { & $ApresSauvegarde } catch {} }
        $lbl.Text = "$nomFichier — sauvegardé ($n ligne(s)). $($etat.Modele.Resume)"
    }.GetNewClosure()
    $exporter = {
        param([string]$ext)
        if (-not $etat.Vue -or $etat.Modele.Colonnes.Count -eq 0) { & $fnMsg.ScriptBlock "Rien à exporter." "Exporter" 'Warning'; return }
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.FileName = [IO.Path]::GetFileNameWithoutExtension($cheminFichier) + ".$ext"
        $dlg.Filter = "Fichier .$ext (*.$ext)|*.$ext|Tous les fichiers (*.*)|*.*"
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $cols = @($etat.Modele.Colonnes) + @($etat.ColCalc)
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($vr in $etat.Vue) {
            $vals = @(foreach ($c in $cols) { [string]$vr[$c] })
            $lignes.Add($vals)
        }
        try {
            if ($ext -eq 'csv') {
                $objs = @(foreach ($vals in $lignes) {
                        $o = [ordered]@{}
                        for ($i = 0; $i -lt $cols.Count; $i++) { $o[$cols[$i]] = $vals[$i] }
                        [pscustomobject]$o
                    })
                $csv = if ($objs.Count) { ($objs | ConvertTo-Csv -NoTypeInformation) -join "`r`n" } else { (@($cols | ForEach-Object { '"' + $_ + '"' })) -join ',' }
                [IO.File]::WriteAllText($dlg.FileName, $csv + "`r`n", [Text.UTF8Encoding]::new($true))
            }
            else {
                $larg = @(for ($i = 0; $i -lt $cols.Count; $i++) {
                        $w = $cols[$i].Length
                        foreach ($vals in $lignes) { if ($vals[$i].Length -gt $w) { $w = $vals[$i].Length } }
                        [Math]::Min($w, 60)
                    })
                $sb = New-Object System.Text.StringBuilder
                [void]$sb.AppendLine("$nomFichier -- $($etat.Modele.Resume)")
                [void]$sb.AppendLine("Exporté le $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
                [void]$sb.AppendLine("")
                [void]$sb.AppendLine((@(for ($i = 0; $i -lt $cols.Count; $i++) { $cols[$i].PadRight($larg[$i]) }) -join '  ').TrimEnd())
                [void]$sb.AppendLine((@(for ($i = 0; $i -lt $cols.Count; $i++) { '-' * $larg[$i] }) -join '  '))
                foreach ($vals in $lignes) {
                    $cellules = @(for ($i = 0; $i -lt $cols.Count; $i++) {
                            $v = $vals[$i]
                            if ($v.Length -gt $larg[$i]) { $v = $v.Substring(0, [Math]::Max(1, $larg[$i] - 1)) + '…' }
                            $v.PadRight($larg[$i])
                        })
                    [void]$sb.AppendLine(($cellules -join '  ').TrimEnd())
                }
                [IO.File]::WriteAllText($dlg.FileName, $sb.ToString(), [Text.UTF8Encoding]::new($false))
            }
            $lbl.Text = "Exporté ($($lignes.Count) ligne(s) affichée(s)) : $($dlg.FileName)"
        }
        catch { & $fnMsg.ScriptBlock "Échec de l'export :`r`n$($_.Exception.Message)" "Exporter" 'Error' }
    }.GetNewClosure()
    $supprimerLignes = {
        if ($grille.ReadOnly) { return }
        $aSupprimer = New-Object System.Collections.Generic.List[object]
        foreach ($c in $grille.SelectedCells) { if (-not $c.OwningRow.IsNewRow -and -not $aSupprimer.Contains($c.OwningRow)) { $aSupprimer.Add($c.OwningRow) } }
        foreach ($r in $grille.SelectedRows) { if (-not $r.IsNewRow -and -not $aSupprimer.Contains($r)) { $aSupprimer.Add($r) } }
        if ($aSupprimer.Count -eq 0) { return }
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Supprimer $($aSupprimer.Count) ligne(s) de la table ?`r`n(rien n'est écrit sur le disque avant « Sauvegarder »)", "Supprimer", 'YesNo', 'Warning')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        foreach ($r in $aSupprimer) { try { $grille.Rows.Remove($r) } catch {} }
        & $marquerModifie
    }.GetNewClosure()
    $btnRafraichir.Add_Click($rafraichir)
    $btnSave.Add_Click($sauvegarder)
    $btnExportTxt.Add_Click({ & $exporter "txt" }.GetNewClosure())
    $btnExportCsv.Add_Click({ & $exporter "csv" }.GetNewClosure())
    $btnTexte.Add_Click({
            if (Test-Path -LiteralPath $cheminFichier) { Start-Process notepad.exe $cheminFichier }
            else { & $fnMsg.ScriptBlock "Fichier introuvable :`r`n$cheminFichier" "Ouvrir" 'Warning' }
        }.GetNewClosure())
    $miSupprimer.Add_Click($supprimerLignes)
    $txtFiltre.Add_TextChanged($appliquerFiltre)
    $grille.Add_CellValueChanged({ & $marquerModifie }.GetNewClosure())
    $grille.Add_UserDeletedRow({ & $marquerModifie }.GetNewClosure())
    $grille.Add_UserAddedRow({ & $marquerModifie }.GetNewClosure())
    $grille.Add_DataError({ param($sender, $e) $e.ThrowException = $false; $lbl.Text = "Valeur refusée : $($e.Exception.Message)" }.GetNewClosure())
    if ($OnDoubleClickRow) {
        $grille.Add_CellDoubleClick({
                param($sender, $e)
                if ($e.RowIndex -lt 0) { return }
                $ligne = $sender.Rows[$e.RowIndex]
                if ($ligne.IsNewRow) { return }
                $valeurs = @{}
                foreach ($c in $sender.Columns) { $valeurs[$c.Name] = [string]$ligne.Cells[$c.Index].Value }
                & $OnDoubleClickRow $valeurs
            }.GetNewClosure())
    }
    $grille.Add_Resize($dimensionner)
    $panFiltre.Add_Resize({ $txtFiltre.Width = [Math]::Max(60, $panFiltre.Width - 116); $btnClearFiltre.Left = $txtFiltre.Left + $txtFiltre.Width + 4 }.GetNewClosure())
    & $appliquerTheme $P
    [void]$barre.Controls.AddRange($boutons)
    [void]$barre.Controls.Add($panFiltre)
    $page.Controls.Add($grille); $page.Controls.Add($barre); $page.Controls.Add($statusJson)
    if (-not $script:JsonTabRefreshers) { $script:JsonTabRefreshers = @{} }
    $script:JsonTabRefreshers[$page] = $rechargerSiChange
}

function Get-FirmwareLignes([string]$dossier, [scriptblock]$Progression, [scriptblock]$Annule) {
    $base = $dossier.TrimEnd('\')
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $file = New-Object System.Collections.Generic.Queue[object]
    $file.Enqueue((Get-Item -LiteralPath $dossier))
    $lignes = New-Object System.Collections.Generic.List[object]
    $script:FirmwareVides = New-Object System.Collections.Generic.List[object]
    $i = 0
    while ($file.Count -gt 0) {
        if ($Annule -and (& $Annule)) { return $null }
        $d = $file.Dequeue(); $i++
        if ($Progression) { & $Progression $i $file.Count $d.Name }
        $relD = $d.FullName.Substring($base.Length).TrimStart('\')
        try {
            $sousDossiers = @(Get-ChildItem -LiteralPath $d.FullName -Directory -ErrorAction Stop)
            $fichiers = @(Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction Stop)
        } catch {
            if ($relD) { $script:FirmwareVides.Add([pscustomobject]@{ Dossier = $relD; Note = "illisible : $($_.Exception.Message)" }) }
            continue
        }
        if ($relD -and $sousDossiers.Count -eq 0 -and $fichiers.Count -eq 0) { $script:FirmwareVides.Add([pscustomobject]@{ Dossier = $relD; Note = 'vide' }) }
        foreach ($sd in $sousDossiers) { $file.Enqueue($sd) }
        foreach ($f in $fichiers) {
            $rel = $f.DirectoryName.Substring($base.Length).TrimStart('\')
            $version = @($rel -split '\\' | Where-Object { $_ -match '\d+\.\d+' })[0]
            $lignes.Add([pscustomobject]@{ Version = "$version"; Dossier = $rel; Fichier = $f.Name; Octets = $f.Length; Taille = [string]::Format($inv, '{0:0.00}', $f.Length / 1MB); Modifie = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm') })
        }
    }
    @($lignes | Sort-Object { (@($_.Version -split '\D+' | Where-Object { $_ } | ForEach-Object { '{0:D6}' -f [int]$_ }) -join '.') }, Dossier, Fichier)
}

# Trie les enfants d'un noeud : dossiers d'abord (versions en ordre numérique), puis fichiers.
function Sort-NoeudsArbre($noeud) {
    $enfants = @($noeud.Nodes | ForEach-Object { $_ })
    if ($enfants.Count -gt 1) {
        $tries = @($enfants | Sort-Object @{ Expression = { if ($_.Tag -eq 'dossier') { 0 } else { 1 } } }, @{ Expression = { if ($_.Name -match '\d+\.\d+') { (@($_.Name -split '\D+' | Where-Object { $_ } | ForEach-Object { '{0:D6}' -f [int]$_ }) -join '.') } else { '' } } }, Name)
        $noeud.Nodes.Clear()
        foreach ($e in $tries) { [void]$noeud.Nodes.Add($e) }
    }
    foreach ($e in $noeud.Nodes) { if ($e.Tag -eq 'dossier') { Sort-NoeudsArbre $e } }
}

function New-TabChrome([System.Windows.Forms.TabPage]$page, $defs) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $barre = New-Object System.Windows.Forms.Panel; $barre.Dock = 'Top'; $barre.Height = 46
    $tip = New-Object System.Windows.Forms.ToolTip
    $boutons = @(); $x = 12
    foreach ($d in $defs) {
        $b = New-Object System.Windows.Forms.Button; $b.Text = $d.Text; $b.Left = $x; $b.Top = 8; $b.Width = $d.Width; $b.Height = 32
        $tip.SetToolTip($b, $d.Tip); $x += $d.Width + 6; $boutons += $b
    }
    $panFiltre = New-Object System.Windows.Forms.Panel; $panFiltre.Dock = 'Right'; $panFiltre.Width = 212
    $lblFiltre = New-Object System.Windows.Forms.Label; $lblFiltre.Text = "🔎 Filtre :"; $lblFiltre.AutoSize = $true; $lblFiltre.Left = 2; $lblFiltre.Top = 16
    $txtFiltre = New-Object System.Windows.Forms.TextBox; $txtFiltre.Left = 78; $txtFiltre.Top = 10; $txtFiltre.Width = 104; $txtFiltre.BorderStyle = 'FixedSingle'
    $btnClearFiltre = New-Object System.Windows.Forms.Button; $btnClearFiltre.Text = "✖"; $btnClearFiltre.Top = 10; $btnClearFiltre.Width = 22; $btnClearFiltre.Height = 28; $btnClearFiltre.Left = $txtFiltre.Left + $txtFiltre.Width + 4
    $tip.SetToolTip($txtFiltre, "Affiche seulement les lignes contenant ce texte")
    $tip.SetToolTip($btnClearFiltre, "Effacer le filtre")
    $btnClearFiltre.Add_Click({ $txtFiltre.Clear() }.GetNewClosure())
    $panFiltre.Add_Resize({ $txtFiltre.Width = [Math]::Max(60, $panFiltre.Width - 116); $btnClearFiltre.Left = $txtFiltre.Left + $txtFiltre.Width + 4 }.GetNewClosure())
    [void]$panFiltre.Controls.AddRange(@($lblFiltre, $txtFiltre, $btnClearFiltre))
    $status = New-Object System.Windows.Forms.StatusStrip; $status.Dock = 'Bottom'
    $lbl = New-Object System.Windows.Forms.ToolStripStatusLabel; $lbl.Text = "Prêt"; $lbl.Spring = $true; $lbl.TextAlign = 'MiddleLeft'
    $lblInfo = New-Object System.Windows.Forms.ToolStripStatusLabel; $lblInfo.Text = "$($script:APPNAME) v$($script:VERSION) $($script:STAGE) — PowerShell Mobile"; $lblInfo.TextAlign = 'MiddleRight'
    [void]$status.Items.Add($lbl); [void]$status.Items.Add($lblInfo)
    Register-UpdateLabel $lblInfo
    [void]$barre.Controls.AddRange($boutons); [void]$barre.Controls.Add($panFiltre)
    $applique = {
        param($P2)
        $page.BackColor = $P2.FormBg
        $barre.BackColor = $P2.ToolbarBg; $panFiltre.BackColor = $P2.ToolbarBg
        $lblFiltre.ForeColor = $P2.Text
        $txtFiltre.BackColor = $P2.Input; $txtFiltre.ForeColor = $P2.Text
        $btnClearFiltre.FlatStyle = 'Flat'; $btnClearFiltre.FlatAppearance.BorderColor = $P2.ButtonBorder; Set-BoutonArrondi $btnClearFiltre; $btnClearFiltre.BackColor = $P2.Button; $btnClearFiltre.ForeColor = $P2.Text
        $status.BackColor = $P2.StatusBg; $lbl.ForeColor = $P2.StatusText; $lblInfo.ForeColor = $P2.Muted
        foreach ($b in $boutons) { $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $P2.ButtonBorder; Set-BoutonArrondi $b; $b.BackColor = $P2.Button; $b.ForeColor = $P2.Text }
    }.GetNewClosure()
    if (-not $script:JsonTabThemeAppliers) { $script:JsonTabThemeAppliers = New-Object System.Collections.Generic.List[scriptblock] }
    $script:JsonTabThemeAppliers.Add($applique)
    & $applique $P
    [pscustomobject]@{ Barre = $barre; Boutons = $boutons; Filtre = $txtFiltre; Status = $status; Lbl = $lbl }
}

function Add-TabBody([System.Windows.Forms.TabPage]$page, $chrome, [System.Windows.Forms.Control]$corps, [scriptblock]$ThemeCorps) {
    $P = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $page.Controls.Add($corps); $page.Controls.Add($chrome.Barre); $page.Controls.Add($chrome.Status)
    $script:JsonTabThemeAppliers.Add($ThemeCorps)
    if (-not $script:JsonTabScrollables) { $script:JsonTabScrollables = New-Object System.Collections.Generic.List[System.Windows.Forms.Control] }
    $script:JsonTabScrollables.Add($corps)
    & $ThemeCorps $P
}

function Set-GrilleTheme($grille, $P2) {
    $grille.BackgroundColor = $P2.Grid; $grille.GridColor = $P2.Border
    $grille.DefaultCellStyle.BackColor = $P2.Grid; $grille.DefaultCellStyle.ForeColor = $P2.Text
    $grille.DefaultCellStyle.SelectionBackColor = $P2.Hover; $grille.DefaultCellStyle.SelectionForeColor = $P2.Text
    $grille.AlternatingRowsDefaultCellStyle.BackColor = $P2.FormBg; $grille.AlternatingRowsDefaultCellStyle.ForeColor = $P2.Text
    $grille.AlternatingRowsDefaultCellStyle.SelectionBackColor = $P2.Hover; $grille.AlternatingRowsDefaultCellStyle.SelectionForeColor = $P2.Text
    $grille.ColumnHeadersDefaultCellStyle.BackColor = $P2.ToolbarBg; $grille.ColumnHeadersDefaultCellStyle.ForeColor = $P2.Text
    $grille.ColumnHeadersDefaultCellStyle.SelectionBackColor = $P2.ToolbarBg; $grille.ColumnHeadersDefaultCellStyle.SelectionForeColor = $P2.Text
    $grille.RowHeadersDefaultCellStyle.BackColor = $P2.ToolbarBg; $grille.RowHeadersDefaultCellStyle.ForeColor = $P2.Text
    foreach ($sc in $grille.Controls) { Set-ScrollbarSombre $sc }
}

function New-FirmwareTabContent([System.Windows.Forms.TabPage]$page) {
    $dossier = $script:ModelesDir
    $chrome = New-TabChrome $page @(
        @{ Text = "↻ Rafraîchir"; Width = 118; Tip = "Relire le dossier $dossier" },
        @{ Text = "⊞ Tout ouvrir"; Width = 122; Tip = "Déplier tous les dossiers" },
        @{ Text = "⊟ Tout fermer"; Width = 122; Tip = "Replier tous les dossiers" },
        @{ Text = "📄 CSV"; Width = 88; Tip = "Exporter la liste affichée en .csv (ouvrable dans Excel)" })
    $btnRaf, $btnOuvrir, $btnFermer, $btnCsv = $chrome.Boutons
    $lbl = $chrome.Lbl
    $arbre = New-Object System.Windows.Forms.TreeView
    $arbre.Dock = 'Fill'; $arbre.BorderStyle = 'None'; $arbre.Font = New-Object System.Drawing.Font("Segoe UI", 10); $arbre.ShowLines = $true; $arbre.HideSelection = $false; $arbre.ItemHeight = 24
    $etat = [pscustomobject]@{ Lignes = @(); Charge = [datetime]::MinValue }
    $themeCorps = { param($P2) $arbre.BackColor = $P2.Grid; $arbre.ForeColor = $P2.Text; $arbre.LineColor = $P2.Border }.GetNewClosure()
    Add-TabBody $page $chrome $arbre $themeCorps
    $filtrer = {
        $q = "$($chrome.Filtre.Text)".Trim()
        @($etat.Lignes | Where-Object { -not $q -or "$($_.Dossier) $($_.Fichier) $($_.Version)".IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    }.GetNewClosure()
    $construire = {
        $lignes = & $filtrer
        $arbre.BeginUpdate()
        try {
            $arbre.Nodes.Clear()
            $racine = New-Object System.Windows.Forms.TreeNode; $racine.Name = ''; $racine.Tag = 'dossier'
            $noeuds = @{ '' = $racine }; $totaux = @{ '' = [pscustomobject]@{ N = 0; Octets = 0 } }
            foreach ($l in $lignes) {
                $parent = $racine; $chemin = ''
                $parties = @(); if ($l.Dossier) { $parties = @($l.Dossier -split '\\') }
                $parent = $racine; $totaux[''].N++; $totaux[''].Octets += $l.Octets
                foreach ($seg in $parties) {
                    $chemin = if ($chemin) { "$chemin\$seg" } else { $seg }
                    if (-not $noeuds.ContainsKey($chemin)) {
                        $n = New-Object System.Windows.Forms.TreeNode; $n.Name = $seg; $n.Tag = 'dossier'
                        [void]$parent.Nodes.Add($n); $noeuds[$chemin] = $n; $totaux[$chemin] = [pscustomobject]@{ N = 0; Octets = 0 }
                    }
                    $totaux[$chemin].N++; $totaux[$chemin].Octets += $l.Octets
                    $parent = $noeuds[$chemin]
                }
                $f = New-Object System.Windows.Forms.TreeNode; $f.Name = $l.Fichier; $f.Tag = 'fichier'
                $f.Text = "📄 $($l.Fichier)      $($l.Taille) Mo      $($l.Modifie)"
                [void]$parent.Nodes.Add($f)
            }
            $notes = @{}; $qv = "$($chrome.Filtre.Text)".Trim()
            foreach ($v in @($script:FirmwareVides)) {
                if ($qv -and $v.Dossier.IndexOf($qv, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                $chemin = ''; $parent = $racine
                foreach ($seg in @($v.Dossier -split '\\')) {
                    $chemin = if ($chemin) { "$chemin\$seg" } else { $seg }
                    if (-not $noeuds.ContainsKey($chemin)) {
                        $n = New-Object System.Windows.Forms.TreeNode; $n.Name = $seg; $n.Tag = 'dossier'
                        [void]$parent.Nodes.Add($n); $noeuds[$chemin] = $n; $totaux[$chemin] = [pscustomobject]@{ N = 0; Octets = 0 }
                    }
                    $parent = $noeuds[$chemin]
                }
                $notes[$chemin] = $v.Note
            }
            foreach ($cle in $noeuds.Keys) {
                $n = $noeuds[$cle]; $t = $totaux[$cle]
                $nom = if ($cle) { $n.Name } else { Split-Path -Leaf $dossier }
                $icone = if ($nom -match '\d+\.\d+') { "📦" } else { "📁" }
                $note = if ($notes[$cle]) { "  —  $($notes[$cle])" } else { '' }
                $n.Text = "$icone $nom      ($($t.N) fichier(s), $([Math]::Round($t.Octets / 1MB, 1)) Mo)$note"
            }
            Sort-NoeudsArbre $racine
            [void]$arbre.Nodes.Add($racine)
            $racine.Expand()
            if ("$($chrome.Filtre.Text)".Trim()) { $arbre.ExpandAll() }
        } finally { $arbre.EndUpdate() }
    }.GetNewClosure()
    $charger = {
        param($prog)
        $progression = if ($prog) { { param($i, $n, $nom) $prog.Label.Text = "Lecture des dossiers ($i lus, $n en attente)`r`n$nom"; [System.Windows.Forms.Application]::DoEvents() }.GetNewClosure() }
        $annule = if ($prog) { { $prog.State.Cancelled }.GetNewClosure() }
        $lues = Get-FirmwareLignes $dossier $progression $annule
        if ($null -eq $lues) { $lbl.Text = "Chargement annulé -- $dossier"; $etat.Charge = Get-Date; return }
        $etat.Lignes = @($lues)
        & $construire
        $etat.Charge = Get-Date
        $octets = ($etat.Lignes | Measure-Object Octets -Sum).Sum
        $nbVersions = @($etat.Lignes | Where-Object { $_.Version } | Select-Object -ExpandProperty Version -Unique).Count
        $lbl.Text = "$($etat.Lignes.Count) fichier(s), $nbVersions version(s), $([Math]::Round($octets / 1MB, 1)) Mo — $dossier"
    }.GetNewClosure()
    $chargerAvecPopup = {
        $prog = Show-CancelPopup "Chargement" "Recherche de $dossier..." (Get-AppOwner)
        try {
            if (-not (Test-CheminAccessible $dossier 5000)) { $lbl.Text = "Dossier introuvable ou serveur indisponible : $dossier"; $etat.Charge = Get-Date; return }
            & $charger $prog
        } finally { Close-CancelPopup $prog }
    }.GetNewClosure()
    $rechargerSiVieux = { if (((Get-Date) - $etat.Charge).TotalSeconds -gt 30) { & $chargerAvecPopup } }.GetNewClosure()
    $exporterCsv = {
        $lignes = & $filtrer
        if (-not $lignes.Count) { return }
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.FileName = "Firmware.csv"; $dlg.Filter = "Fichier .csv (*.csv)|*.csv|Tous les fichiers (*.*)|*.*"
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        try {
            $objs = $lignes | ForEach-Object { [pscustomobject][ordered]@{ Version = $_.Version; Dossier = $_.Dossier; Fichier = $_.Fichier; 'Taille (Mo)' = $_.Taille; 'Modifié' = $_.Modifie } }
            [IO.File]::WriteAllText($dlg.FileName, (($objs | ConvertTo-Csv -NoTypeInformation) -join "`r`n") + "`r`n", [Text.UTF8Encoding]::new($true))
            $lbl.Text = "Exporté ($($lignes.Count) ligne(s)) : $($dlg.FileName)"
        } catch { Msg "Échec de l'export :`r`n$($_.Exception.Message)" "Exporter" 'Error' }
    }.GetNewClosure()
    $btnRaf.Add_Click($chargerAvecPopup)
    $btnOuvrir.Add_Click({ $arbre.ExpandAll() }.GetNewClosure())
    $btnFermer.Add_Click({ $arbre.CollapseAll(); if ($arbre.Nodes.Count) { $arbre.Nodes[0].Expand() } }.GetNewClosure())
    $btnCsv.Add_Click($exporterCsv)
    $chrome.Filtre.Add_TextChanged({ & $construire }.GetNewClosure())
    if (-not $script:JsonTabRefreshers) { $script:JsonTabRefreshers = @{} }
    $script:JsonTabRefreshers[$page] = $rechargerSiVieux
}

function Get-BakFichiers($prog) {
    $n = 0
    :racines foreach ($root in @(Get-VillesRootsActifs)) {
        foreach ($f in (Get-ChildItem -LiteralPath $root.Racine -Recurse -Depth 3 -File -Filter '*.bak*' -ErrorAction SilentlyContinue)) {
            if ((++$n % 100) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
            if ($prog -and $prog.State.Cancelled) { break racines }
            if ($f.Name -match '\.bak\d*$' -and $f.FullName -notmatch '\\modeles\\') { $f }
        }
    }
}

# Supprime les fichiers avec une barre de progression ; retourne le nombre de succès, d'échecs et les chemins supprimés.
function Remove-FichiersAvecPopup([string[]]$chemins, [string]$titre) {
    $prog = Show-ProgressPopup $titre "Suppression..." (Get-AppOwner)
    $supprimes = New-Object System.Collections.Generic.HashSet[string]; $echecs = 0; $i = 0
    try {
        foreach ($c in $chemins) {
            if (($i % 5) -eq 0) { Set-ProgressPopupValue $prog $i $chemins.Count "Suppression ($i / $($chemins.Count))`r`n$(Split-Path -Leaf $c)" }
            $i++
            try { Remove-Item -LiteralPath $c -Force -ErrorAction Stop; [void]$supprimes.Add($c) } catch { $echecs++ }
        }
    } finally { Close-ProgressPopup $prog }
    [pscustomobject]@{ Ok = $supprimes.Count; Echecs = $echecs; Supprimes = $supprimes }
}

# N° de poste et serveur lus dans le contenu d'une version (vides si le fichier n'en contient pas) ; mis en cache car une version ne change jamais.
function Get-HistoriqueInfo([string]$chemin, [string]$fichier) {
    if ($script:HistoriqueInfoCache.ContainsKey($chemin)) { return $script:HistoriqueInfoCache[$chemin] }
    $poste = ''; $serveur = ''
    if ($fichier -match '\.cfg$') {
        try {
            $txt = Read-Text $chemin
            $brand = Detect-Brand $txt
            if (-not $brand -and $txt -match 'reg\.1\.address="') { $brand = 'Polycom' }
            if ($brand) {
                $def = $script:Brands[$brand]
                $poste = "$(Get-Field $txt $def.UserGet $def.Style)"
                $serveur = "$(Get-Field $txt $def.SrvKeys[0] $def.Style)"
                if (-not $poste -and $txt -match '(?:extensions|Polycom)/x(\d+)/') { $poste = $Matches[1] }
            }
        } catch {}
    }
    $info = [pscustomobject]@{ Poste = $poste; Serveur = $serveur }
    $script:HistoriqueInfoCache[$chemin] = $info
    $info
}

function Get-PosteParMac {
    $r = @{}
    foreach ($n in $script:PosteIndex.Keys) { $r["$($script:PosteIndex[$n].Mac)".ToLower()] = "$n" }
    $r
}

function Get-HistoriqueOriginal([string]$rel, [string]$base, $map) {
    $parties = @($rel -split '\\')
    $reste = (@($parties | Select-Object -Skip 1)) -join '\'
    $tete = $parties[0]
    $dir = if ($map.ContainsKey($tete)) { Join-Path $map[$tete] $reste }
    elseif ($tete -ceq 'UNC') { '\\' + $reste }
    elseif ($tete -match '^[A-Za-z]$') { "${tete}:\$reste" }
    else { $null }
    if ($dir) { Join-Path $dir $base }
}

function Get-HistoriqueEntrees {
    $sortie = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $script:HistoriqueRoot)) { return @() }
    $map = Get-VilleDossierMap
    $base = (Get-Item -LiteralPath $script:HistoriqueRoot).FullName.TrimEnd('\')
    foreach ($f in (Get-ChildItem -LiteralPath $script:HistoriqueRoot -Recurse -File)) {
        if ($f.Name -match $script:HistoriqueNomRx) {
            $rel = $f.DirectoryName.Substring($base.Length).TrimStart('\')
            $sortie.Add([pscustomobject]@{ Fichier = $Matches['base']; Date = [datetime]::ParseExact($Matches['d'], 'yyyyMMdd-HHmmss', $null); Octets = $f.Length; Dossier = $rel; Chemin = $f.FullName; Original = (Get-HistoriqueOriginal $rel $Matches['base'] $map) })
        }
    }
    $sortie.ToArray()
}

function New-HistoriqueTabContent([System.Windows.Forms.TabPage]$page) {
    $colonnes = @('Fichier', 'Poste', 'Serveur', 'Date', 'Taille (Ko)', 'Statut', 'Dossier', 'Chemin', 'Original')
    $chrome = New-TabChrome $page @(
        @{ Text = "↻ Rafraîchir"; Width = 118; Tip = "Relire l'historique" },
        @{ Text = "↩ Restaurer"; Width = 112; Tip = "Remettre la version sélectionnée à son emplacement d'origine (la version actuelle est sauvegardée avant)" },
        @{ Text = "☑ Périmés"; Width = 104; Tip = "Sélectionner les versions périmées (la plus récente de chaque fichier est exclue)" },
        @{ Text = "🗑 Supprimer"; Width = 118; Tip = "Supprimer les lignes sélectionnées" },
        @{ Text = "📥 Migrer les .bak"; Width = 150; Tip = "Déplacer les anciens fichiers .bak (cherchés dans toutes les villes) vers l'historique" })
    $btnRaf, $btnRest, $btnPerimes, $btnSupp, $btnMig = $chrome.Boutons
    $lbl = $chrome.Lbl
    $grille = New-Object System.Windows.Forms.DataGridView
    $grille.Dock = 'Fill'; $grille.ReadOnly = $true; $grille.AllowUserToAddRows = $false; $grille.AllowUserToDeleteRows = $false; $grille.AllowUserToResizeRows = $false
    $grille.RowHeadersWidth = 28; $grille.BorderStyle = 'None'; $grille.EnableHeadersVisualStyles = $false; $grille.SelectionMode = 'FullRowSelect'; $grille.MultiSelect = $true
    $grille.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $grille.ColumnHeadersHeightSizeMode = 'AutoSize'
    $etat = [pscustomobject]@{ Table = $null; Vue = $null; Charge = [datetime]::MinValue }
    $themeCorps = { param($P2) Set-GrilleTheme $grille $P2 }.GetNewClosure()
    Add-TabBody $page $chrome $grille $themeCorps
    $note = New-Object System.Windows.Forms.Label; $note.Dock = 'Top'; $note.Height = 28; $note.TextAlign = 'MiddleLeft'; $note.Padding = New-Object System.Windows.Forms.Padding(12, 0, 0, 0)
    $note.Text = "Historique des $(Get-HistoriqueJours) derniers jours est conservé. Tous les fichiers plus anciens sont supprimés pour conserver l'espace du disque dur (la version la plus récente de chaque fichier est toujours gardée)."
    $page.Controls.Add($note); $page.Controls.SetChildIndex($note, 1)
    $script:JsonTabThemeAppliers.Add({ param($P2) $note.BackColor = $P2.FormBg; $note.ForeColor = $P2.Text }.GetNewClosure())
    $dimensionner = {
        if ($grille.Columns.Count -eq 0) { return }
        try {
            $grille.AutoResizeColumns([System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::DisplayedCells)
            foreach ($c in $grille.Columns) { $c.AutoSizeMode = 'None'; $c.Width = [Math]::Max(70, [Math]::Min(420, $c.Width + 14)); $c.SortMode = 'Automatic' }
            $grille.Columns['Dossier'].AutoSizeMode = 'Fill'
        } catch {}
    }.GetNewClosure()
    $statut = {
        $n = if ($etat.Table) { $etat.Table.Rows.Count } else { 0 }
        $perimes = if ($etat.Table) { @($etat.Table.Rows | Where-Object { $_['Statut'] -eq 'Périmé' }).Count } else { 0 }
        $lbl.Text = "$n entrée(s) dont $perimes périmée(s)"
        $note.Text = "Historique des $(Get-HistoriqueJours) derniers jours est conservé. Tous les fichiers plus anciens sont supprimés pour conserver l'espace du disque dur (la version la plus récente de chaque fichier est toujours gardée)."
    }.GetNewClosure()
    $appliquerFiltre = {
        if (-not $etat.Vue) { return }
        $q = "$($chrome.Filtre.Text)".Trim()
        $expr = ""
        if ($q) {
            $esc = $q -replace "'", "''" -replace '\[', '[[]' -replace '%', '[%]' -replace '\*', '[*]'
            $expr = (@(foreach ($c in @('Fichier', 'Poste', 'Serveur', 'Date', 'Statut', 'Dossier')) { "[$c] LIKE '%$esc%'" })) -join ' OR '
        }
        try { $etat.Vue.RowFilter = $expr } catch { $etat.Vue.RowFilter = "" }
    }.GetNewClosure()
    $charger = {
        Load-HistoriqueConfig
        $prog = Show-ProgressPopup "Historique" "Lecture de l'historique..." (Get-AppOwner)
        try {
            $limite = (Get-Date).AddDays(-(Get-HistoriqueJours))
            $table = New-Object System.Data.DataTable
            foreach ($c in $colonnes) { [void]$table.Columns.Add($c, [string]) }
            $hist = @(Get-HistoriqueEntrees)
            $recent = @{}
            foreach ($e in $hist) { $k = "$($e.Dossier)|$($e.Fichier)"; if (-not $recent.ContainsKey($k) -or $e.Date -gt $recent[$k].Date) { $recent[$k] = $e } }
            $parMac = Get-PosteParMac
            $tries = @($hist | Sort-Object Date -Descending)
            $i = 0
            foreach ($e in $tries) {
                if (($i % 10) -eq 0) { Set-ProgressPopupValue $prog $i $tries.Count "Lecture des versions ($i / $($tries.Count))" }
                $i++
                $st = if ($recent["$($e.Dossier)|$($e.Fichier)"].Chemin -eq $e.Chemin) { 'Dernière version (gardée)' } elseif ($e.Date -lt $limite) { 'Périmé' } else { '—' }
                $info = Get-HistoriqueInfo $e.Chemin $e.Fichier
                $poste = if ($info.Poste) { $info.Poste } elseif ($e.Fichier -match '^([0-9a-fA-F]{12})') { [string]$parMac[$Matches[1].ToLower()] } else { '' }
                [void]$table.Rows.Add($e.Fichier, $poste, $info.Serveur, $e.Date.ToString('yyyy-MM-dd HH:mm:ss'), [string][Math]::Max(1, [Math]::Round($e.Octets / 1KB)), $st, $e.Dossier, $e.Chemin, [string]$e.Original)
            }
        } finally { Close-ProgressPopup $prog }
        $table.AcceptChanges()
        $etat.Table = $table; $etat.Vue = New-Object System.Data.DataView($table)
        $grille.DataSource = $etat.Vue
        $grille.Columns['Chemin'].Visible = $false; $grille.Columns['Original'].Visible = $false
        & $dimensionner
        & $appliquerFiltre
        $etat.Charge = Get-Date
        & $statut
    }.GetNewClosure()
    $rechargerSiVieux = { if (((Get-Date) - $etat.Charge).TotalSeconds -gt 30) { & $charger } }.GetNewClosure()
    $lignesSelection = { @($grille.SelectedRows | ForEach-Object { $_ }) }.GetNewClosure()
    $selectionnerPerimes = {
        $grille.ClearSelection()
        $n = 0
        foreach ($r in $grille.Rows) { if ([string]$r.Cells['Statut'].Value -eq 'Périmé') { $r.Selected = $true; $n++ } }
        $lbl.Text = "$n ligne(s) périmée(s) sélectionnée(s) -- « 🗑 Supprimer » pour les retirer."
    }.GetNewClosure()
    $supprimer = {
        $chemins = @(& $lignesSelection | ForEach-Object { [string]$_.Cells['Chemin'].Value })
        if (-not $chemins.Count) { Msg "Sélectionne d'abord une ou plusieurs lignes." "Historique" 'Warning'; return }
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Supprimer définitivement $($chemins.Count) fichier(s) ?", "Historique", 'YesNo', 'Warning')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $res = Remove-FichiersAvecPopup $chemins "Suppression"
        foreach ($row in @($etat.Table.Rows)) { if ($res.Supprimes.Contains([string]$row['Chemin'])) { $row.Delete() } }
        $etat.Table.AcceptChanges()
        Write-LogAction "Historique : suppression" "$($res.Ok) supprimé(s), $($res.Echecs) échec(s)"
        & $statut
        if ($res.Echecs) { Msg "$($res.Ok) supprimé(s). $($res.Echecs) n'ont pas pu l'être (fichier ouvert ou accès refusé)." "Historique" 'Warning' }
    }.GetNewClosure()
    $restaurer = {
        $sel = @(& $lignesSelection)
        if ($sel.Count -ne 1) { Msg "Sélectionne une seule version à restaurer." "Restaurer" 'Warning'; return }
        $r = $sel[0]; $original = [string]$r.Cells['Original'].Value
        if (-not $original) { Msg "L'emplacement d'origine de cette version est inconnu : elle ne peut pas être restaurée d'ici." "Restaurer" 'Warning'; return }
        $date = [string]$r.Cells['Date'].Value
        $rep = [CenteredMessageBox]::Show((Get-AppOwner), "Restaurer la version du $date vers :`r`n$original`r`n`r`nLa version actuelle sera d'abord sauvegardée dans l'historique.", "Restaurer", 'YesNo', 'Question')
        if ($rep -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        if (-not (Confirm-EnregistrerAvant "restaurer ce fichier" -Poste -Rac)) { return }
        try {
            Save-Historique $original
            Copy-Item -LiteralPath ([string]$r.Cells['Chemin'].Value) -Destination $original -Force -ErrorAction Stop
            Write-LogAction "Restaurer historique" "$original <- version du $date"
            & $charger
            $lbl.Text = "Restauré : $original"
            Open-FichierRestaure $original
        } catch { Msg "Échec de la restauration :`r`n$($_.Exception.Message)" "Restaurer" 'Error' }
    }.GetNewClosure()
    $btnRaf.Add_Click($charger)
    $btnRest.Add_Click($restaurer)
    $btnPerimes.Add_Click($selectionnerPerimes)
    $btnSupp.Add_Click($supprimer)
    $btnMig.Add_Click({ if ((Move-BakVersHistorique) -gt 0) { & $charger } }.GetNewClosure())
    $chrome.Filtre.Add_TextChanged($appliquerFiltre)
    $grille.Add_Resize($dimensionner)
    if (-not $script:JsonTabRefreshers) { $script:JsonTabRefreshers = @{} }
    $script:JsonTabRefreshers[$page] = $rechargerSiVieux
}

function Set-GlobalThemePref([string]$pref) {
    Set-ThemePref $pref
    $script:RacThemePref = $pref
    Set-RacTheme
    if ($script:btnThemeGlobal) { $script:btnThemeGlobal.Text = Get-ThemeButtonText }
    Update-GlobalThemeMenuChecks
    if ($script:JsonTabThemeAppliers) {
        $Pjson = if (Get-EffDark) { $script:Dark } else { $script:Light }
        foreach ($applique in $script:JsonTabThemeAppliers) { & $applique $Pjson }
    }
    Update-HubChromeTheme
}

function Update-HubChromeTheme {
    if (-not $script:HubForm) { return }
    $Pchrome = if (Get-EffDark) { $script:Dark } else { $script:Light }
    $script:HubForm.BackColor = $Pchrome.FormBg
    $script:HubHeader.BackColor = $Pchrome.HeaderBg
    if ($script:HubHeaderBorder) { $script:HubHeaderBorder.BackColor = $Pchrome.HeaderBorder }
    $script:HubMenu.BackColor = $Pchrome.ToolbarBg; $script:HubMenu.ForeColor = $Pchrome.Text
    if ($script:tabs) { $script:tabs.BackColor = $Pchrome.FormBg; $script:tabs.Invalidate() }
    if ($script:lblCount) { $script:lblCount.ForeColor = $Pchrome.Text }
    if ($script:txtQSearch) { $script:txtQSearch.BackColor = $Pchrome.Input; $script:txtQSearch.ForeColor = $Pchrome.Text }
    if ($script:lstQSearch) { $script:lstQSearch.BackColor = $Pchrome.Grid; $script:lstQSearch.ForeColor = $Pchrome.Text }
    foreach ($b in @($script:btnThemeGlobal, $script:btnQuitGlobal, $script:btnRestartGlobal)) {
        if (-not $b) { continue }
        $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = $Pchrome.Border; $b.BackColor = $Pchrome.Button; $b.ForeColor = $Pchrome.Text
    }
    foreach ($c in @($script:tbMaster, $script:tbRaw, $script:RacGrid)) { Set-ScrollbarSombre $c }
    if ($script:JsonTabScrollables) { foreach ($c in $script:JsonTabScrollables) { Set-ScrollbarSombre $c } }
}

function Invoke-GlobalCycleTheme {
    $suivant = switch ($script:ThemePref) { 'Auto' { 'Light' } 'Light' { 'Dark' } default { 'Auto' } }
    Set-GlobalThemePref $suivant
}

function Update-GlobalThemeMenuChecks {
    if (-not $script:miGlobalAuto) { return }
    $script:miGlobalAuto.Checked = ($script:ThemePref -eq 'Auto'); $script:miGlobalLight.Checked = ($script:ThemePref -eq 'Light'); $script:miGlobalDark.Checked = ($script:ThemePref -eq 'Dark')
}

function Build-TabbedForm {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $script:APPNAME + " " + $script:VERSION + " " + $script:STAGE + " Mobile " + $script:ORG
    $ecransHub = [System.Windows.Forms.Screen]::AllScreens
    $cibleHub = if (($Ecran -ge 1) -and ($Ecran -le $ecransHub.Count)) { $ecransHub[$Ecran - 1] } else { [System.Windows.Forms.Screen]::PrimaryScreen }
    $f.StartPosition = 'Manual'; $f.Location = $cibleHub.WorkingArea.Location; $f.WindowState = [System.Windows.Forms.FormWindowState]::Maximized
    $f.ClientSize = New-Object System.Drawing.Size(1270, 640); $f.MinimumSize = New-Object System.Drawing.Size(1270, 640)
    $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5); $f.KeyPreview = $true
    $icoPathMain = Join-Path $PSScriptRoot "telm.ico"
    if (Test-Path -LiteralPath $icoPathMain) { try { $f.Icon = New-Object System.Drawing.Icon($icoPathMain) } catch {} }
    $hdr = New-Object System.Windows.Forms.Panel; $hdr.Dock = 'Top'; $hdr.Height = 50
    $hdrBorder = New-Object System.Windows.Forms.Panel; $hdrBorder.Height = 1; $hdrBorder.Dock = 'Bottom'; [void]$hdr.Controls.Add($hdrBorder)
    $script:btnThemeGlobal = New-Object System.Windows.Forms.Button; $script:btnThemeGlobal.Top = 11; $script:btnThemeGlobal.Width = 130; $script:btnThemeGlobal.Height = 28; $script:btnThemeGlobal.Anchor = 'Top,Right'
    $script:btnThemeGlobal.Add_Click({ Invoke-GlobalCycleTheme })
    $btnQuitGlobal = New-Object System.Windows.Forms.Button; $btnQuitGlobal.Text = "✕ Quitter  F12"; $btnQuitGlobal.Top = 11; $btnQuitGlobal.Width = 124; $btnQuitGlobal.Height = 28; $btnQuitGlobal.Anchor = 'Top,Right'
    $script:btnQuitGlobal = $btnQuitGlobal
    $btnQuitGlobal.Add_Click({ $f.Close() }.GetNewClosure())
    [void]$hdr.Controls.Add($btnQuitGlobal)
    $btnRestartGlobal = New-Object System.Windows.Forms.Button; $btnRestartGlobal.Text = "↻ Redémarrer"; $btnRestartGlobal.Top = 11; $btnRestartGlobal.Width = 124; $btnRestartGlobal.Height = 28; $btnRestartGlobal.Anchor = 'Top,Right'
    $script:btnRestartGlobal = $btnRestartGlobal
    $btnRestartGlobal.Add_Click({ $script:RestartRequested = $true; $f.Close() }.GetNewClosure())
    [void]$hdr.Controls.Add($btnRestartGlobal)
    $hdr.Add_Resize({
        $btnRestartGlobal.Left = $hdr.Width - $btnRestartGlobal.Width - 12
        $btnQuitGlobal.Left = $btnRestartGlobal.Left - 8 - $btnQuitGlobal.Width
    }.GetNewClosure())
    $script:tabs = New-Object System.Windows.Forms.TabControl
    $script:tabs.Dock = 'Fill'
    $script:tabs.Alignment = 'Left'
    $script:tabs.SizeMode = 'Fixed'
    $script:tabs.ItemSize = New-Object System.Drawing.Size(46, 190)
    $script:tabs.Font = New-Object System.Drawing.Font("Segoe UI", 11)
    $script:tabs.DrawMode = 'OwnerDrawFixed'
    $script:tabs.Add_DrawItem({
        param($sender, $e)
        $Pt = if (Get-EffDark) { $script:Dark } else { $script:Light }
        $page = $sender.TabPages[$e.Index]
        $estActif = ($e.Index -eq $sender.SelectedIndex)
        $fond = if ($estActif) { $Pt.Hover } else { $Pt.ToolbarBg }
        $brosseFond = New-Object System.Drawing.SolidBrush($fond)
        $e.Graphics.FillRectangle($brosseFond, $e.Bounds)
        $brosseFond.Dispose()
        if ($estActif) {
            $brosseAccent = New-Object System.Drawing.SolidBrush($Pt.Accent)
            $e.Graphics.FillRectangle($brosseAccent, $e.Bounds.X, $e.Bounds.Y, 3, $e.Bounds.Height)
            $brosseAccent.Dispose()
        }
        $ix = $e.Bounds.X + 6
        $tx = $e.Bounds.X + 50
        $tw = $e.Bounds.Width - 56
        $zoneIcone = New-Object System.Drawing.Rectangle
        $zoneIcone.X = $ix; $zoneIcone.Y = $e.Bounds.Y; $zoneIcone.Width = 40; $zoneIcone.Height = $e.Bounds.Height
        $zoneTexte = New-Object System.Drawing.Rectangle
        $zoneTexte.X = $tx; $zoneTexte.Y = $e.Bounds.Y; $zoneTexte.Width = $tw; $zoneTexte.Height = $e.Bounds.Height
        $flagsIcone = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter
        $flagsIcone = $flagsIcone -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
        $flagsIcone = $flagsIcone -bor [System.Windows.Forms.TextFormatFlags]::SingleLine
        $flagsTexte = [System.Windows.Forms.TextFormatFlags]::VerticalCenter
        $flagsTexte = $flagsTexte -bor [System.Windows.Forms.TextFormatFlags]::SingleLine
        $flagsTexte = $flagsTexte -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
        $texteIcone = [string]$page.Tag
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $texteIcone, $script:navIconFont, $zoneIcone, $Pt.Text, $flagsIcone)
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $page.Text, $script:navLabelFont, $zoneTexte, $Pt.Text, $flagsTexte)
    })
    $script:navIconFont = New-Object System.Drawing.Font("Segoe UI", 18)
    $script:navLabelFont = New-Object System.Drawing.Font("Segoe UI", 13)
    $script:pageEdit = New-Object System.Windows.Forms.TabPage; $script:pageEdit.Text = "Postes"; $script:pageEdit.Tag = "📞"
    $script:pageRac = New-Object System.Windows.Forms.TabPage; $script:pageRac.Text = "Raccourci"; $script:pageRac.Tag = "📇"
    $pagePlan = New-Object System.Windows.Forms.TabPage; $pagePlan.Text = "Plan numéros"; $pagePlan.Tag = "🔢"
    $pagePoste = New-Object System.Windows.Forms.TabPage; $pagePoste.Text = "Index Poste"; $pagePoste.Tag = "#️⃣"
    $pageHistorique = New-Object System.Windows.Forms.TabPage; $pageHistorique.Text = "Historique"; $pageHistorique.Tag = "🕘"
    $pageFirmware = New-Object System.Windows.Forms.TabPage; $pageFirmware.Text = "Firmware"; $pageFirmware.Tag = "📦"
    $script:tabs.Controls.AddRange(@($script:pageEdit, $script:pageRac, $pagePlan, $pagePoste, $pageHistorique, $pageFirmware))
    Write-Log "Build-TabbedForm : debut Load-Prefs"
    Load-Prefs
    Write-Log "Build-TabbedForm : debut Load-Sources (source de donnees : $script:DataRoot)"
    Load-Sources
    Load-VillesConfig
    Write-Log "Build-TabbedForm : $($script:Sources.Count) source(s) -- debut Load-PlanNumerotation"
    Load-PlanNumerotation
    Write-Log "Build-TabbedForm : debut Load-PosteIndex"
    Load-PosteIndex
    Clear-Historique
    Write-Log "Build-TabbedForm : fin des chargements -- debut Build-MainForm (onglet Postes)"
    $script:ThemePref = 'Light'
    $script:form = Build-MainForm -HeaderContainer $hdr -SuppressMenu -SuppressQuit
    Write-Log "Build-TabbedForm : fin Build-MainForm"
    $btnQSearchRef2 = $script:btnQSearch; $txtQSearchRef2 = $script:txtQSearch; $lstQSearchRef2 = $script:lstQSearch
    $fnPositionQSL2 = Get-Item Function:\Position-QuickSearchList
    $hdr.Add_Resize({
        $btnQSearchRef2.Left = $btnQuitGlobal.Left - 8 - $btnQSearchRef2.Width
        $txtQSearchRef2.Left = $btnQSearchRef2.Left - $txtQSearchRef2.Width - 6
        if ($lstQSearchRef2.Visible) { & $fnPositionQSL2.ScriptBlock }
    }.GetNewClosure())
    $script:lstQSearchParent = $f
    [void]$f.Controls.Add($script:lstQSearch); $script:lstQSearch.BringToFront()
    Add-EmbeddedForm $script:pageEdit $script:form
    Write-Log "Build-TabbedForm : debut Build-RacMainForm (onglet Raccourci, construit meme cache)"
    Read-RacThemePrefEarly
    $script:RacThemePref = 'Light'
    Set-RacTheme
    $script:RacForm = Build-RacMainForm -SuppressMenu
    Write-Log "Build-TabbedForm : fin Build-RacMainForm"
    Set-RacControlsEnabled $false
    Import-RacPrefs
    Add-EmbeddedForm $script:pageRac $script:RacForm
    Write-Log "Build-TabbedForm : debut onglet Plan numeros"
    New-JsonTableTabContent $pagePlan $script:PlanNumerotationFile { Load-PlanNumerotation; Update-QSearchAvailability }
    Write-Log "Build-TabbedForm : debut onglet Index Poste"
    New-JsonTableTabContent $pagePoste $script:PosteIndexFile { Load-PosteIndex; Update-QSearchAvailability } { param($ligne) Goto-PosteDepuisIndex $ligne['Ville'] $ligne['Etablissement'] $(if ($ligne['Poste']) { $ligne['Poste'] } else { $ligne['Mac'] }) }
    Write-Log "Build-TabbedForm : debut onglet Firmware"
    New-HistoriqueTabContent $pageHistorique
    New-FirmwareTabContent $pageFirmware
    Write-Log "Build-TabbedForm : fin des onglets JSON"
    $script:tabs.Add_SelectedIndexChanged({
        $pageSel = $script:tabs.SelectedTab
        if ($pageSel -and $script:JsonTabRefreshers -and $script:JsonTabRefreshers.ContainsKey($pageSel)) { & $script:JsonTabRefreshers[$pageSel] }
    })
    $menuGlobal = New-Object System.Windows.Forms.MenuStrip
    $mFichier = New-MenuItem "Fichier"
    [void]$mFichier.DropDownItems.Add((New-MenuItem "📂 Ouvrir..." {
        if ($script:tabs.SelectedTab -eq $script:pageEdit) { Do-Open }
        elseif ($script:tabs.SelectedTab -eq $script:pageRac) { Invoke-RacOuvrir }
        else { Msg "Choisis d'abord l'onglet Postes ou Raccourci." "Ouvrir" 'Warning' }
    }))
    [void]$mFichier.DropDownItems.Add((New-Sep))
    $script:miRememberDirGlobal = New-MenuItem "Se souvenir du dernier dossier (Ouvrir...)" { Toggle-RememberOpenDir; $script:miRememberDirGlobal.Checked = $script:RememberOpenDir }
    $script:miRememberDirGlobal.Checked = $script:RememberOpenDir
    [void]$mFichier.DropDownItems.Add($script:miRememberDirGlobal)
    [void]$mFichier.DropDownItems.Add((New-MenuItem "🕘 Durée de l'historique (jours)..." { Set-HistoriqueJours }))
    [void]$mFichier.DropDownItems.Add((New-Sep))
    [void]$mFichier.DropDownItems.Add((New-MenuItem "🌐 Villes..." { Invoke-SourcesDialog $f }.GetNewClosure()))
    [void]$mFichier.DropDownItems.Add((New-Sep))
    [void]$mFichier.DropDownItems.Add((New-MenuItem "✕ Quitter  F12" { $f.Close() }.GetNewClosure()))
    $mEdition = New-MenuItem "Édition"
    [void]$mEdition.DropDownItems.Add((New-MenuItem "💾 Enregistrer les modifications" { Do-Save }))
    [void]$mEdition.DropDownItems.Add((New-Sep))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "➕ Créer un poste..." { Do-Create }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🔎 Trouver un poste libre..." { Show-PosteLibre }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🗑 Supprimer le poste..." { Do-Delete }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "📤 Exporter le poste..." { Do-ExportPoste }))
    [void]$mEdition.DropDownItems.Add((New-Sep))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "📋 Importer un CSV (création en lot)..." { Do-ImportCsv }))
    [void]$mEdition.DropDownItems.Add((New-Sep))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🔄 Régénérer le plan de numérotation (XLSX/CSV)... (Développement en cours)"{ Convert-PlanSourceToJson }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "📝 Modifier Plan_numerotation.json (texte)..." {
        if (Test-Path $script:PlanNumerotationFile) { Start-Process notepad.exe $script:PlanNumerotationFile }
        else { Msg "Fichier introuvable :`r`n$script:PlanNumerotationFile" "Modifier le plan" 'Warning' }
    }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🔄 Recharger le plan de numérotation" {
        Load-PlanNumerotation; Update-QSearchAvailability
        if ($script:statusLbl) { $script:statusLbl.Text = "Plan de numérotation rechargé : $($script:PlanNumerotation.Count) plage(s)." }
    }))
    [void]$mEdition.DropDownItems.Add((New-Sep))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🗂 Reconstruire l'index des postes..." { Build-Indexes }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🔑 Oublier le mot de passe des PBX" { $script:MdpPbx = $null }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🌐 Générer PBX_IP.json depuis les postes..." { Update-PbxIpDepuisPostes }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🌐 Appliquer l'IP du plan aux postes de l'établissement..." { Invoke-AppliquerIpPlan }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "🕘 Historique du poste / restaurer..." { Invoke-HistoriquePoste }))
    [void]$mEdition.DropDownItems.Add((New-MenuItem "📥 Migrer les anciens .bak vers l'historique..." { [void](Move-BakVersHistorique) }))
    $mRaccourci = New-MenuItem "Raccourci"
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "🆕 Nouveau" { Invoke-RacNouveau }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "💾 Sauvegarder..." { Invoke-RacSauvegarder }))
    [void]$mRaccourci.DropDownItems.Add((New-Sep))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "📥 Importer CSV..." { Invoke-RacImportCsv }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "📤 Exporter le fichier..." { Invoke-RacExporterFichier }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "📤 Exporter CSV..." { Invoke-RacExportCsv }))
    [void]$mRaccourci.DropDownItems.Add((New-Sep))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "➕ Insérer" { Invoke-RacInserer }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "📑 Dupliquer" { Invoke-RacDupliquer }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "🗑 Supprimer  Suppr" { Invoke-RacSupprimer }))
    [void]$mRaccourci.DropDownItems.Add((New-Sep))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "↩ Annuler  Ctrl+Z" { Invoke-RacUndo }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "🕘 Historique / restaurer..." { Invoke-HistoriqueRac }))
    [void]$mRaccourci.DropDownItems.Add((New-Sep))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "⚙ Config SD" { Invoke-RacConfigSd }))
    [void]$mRaccourci.DropDownItems.Add((New-Sep))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "BW = 1 (toutes les lignes)" { Invoke-RacSetBw "1" $false }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "BW = 0 (toutes les lignes)" { Invoke-RacSetBw "0" $false }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "BW = 1 (lignes sélectionnées)" { Invoke-RacSetBw "1" $true }))
    [void]$mRaccourci.DropDownItems.Add((New-MenuItem "BW = 0 (lignes sélectionnées)" { Invoke-RacSetBw "0" $true }))
    $mEdition.DropDown.Add_ItemClicked({ $script:tabs.SelectedTab = $script:pageEdit })
    $mRaccourci.DropDown.Add_ItemClicked({ $script:tabs.SelectedTab = $script:pageRac })
    $script:miGlobalAuto = New-MenuItem "Système" { Set-GlobalThemePref 'Auto' }
    $script:miGlobalLight = New-MenuItem "Clair" { Set-GlobalThemePref 'Light' }
    $script:miGlobalDark = New-MenuItem "Sombre" { Set-GlobalThemePref 'Dark' }
    $mAide = New-MenuItem "Aide"
    [void]$mAide.DropDownItems.Add((New-MenuItem "❓ Mode d'emploi  F1" { Show-CombinedHelpDialog }))
    [void]$mAide.DropDownItems.Add((New-MenuItem "❓ Mode d'emploi -- Postes..." { Show-Help }))
    [void]$mAide.DropDownItems.Add((New-MenuItem "❓ Mode d'emploi -- Raccourci..." { Show-RacHelpDialog }))
    [void]$mAide.DropDownItems.Add((New-Sep))
    [void]$mAide.DropDownItems.Add((New-MenuItem "🔄 Vérifier les mises à jour..." { Invoke-UpdateManuel }))
    [void]$mAide.DropDownItems.Add((New-MenuItem "📋 Voir les logs..." { Show-Logs }))
    [void]$mAide.DropDownItems.Add((New-MenuItem "ℹ️ À propos..." { Show-About }))
    [void]$menuGlobal.Items.AddRange(@($mFichier, $mEdition, $mRaccourci, $mAide))
    $f.MainMenuStrip = $menuGlobal
    $f.Controls.Add($script:tabs); $f.Controls.Add($hdr); $f.Controls.Add($menuGlobal)
    $script:lstQSearch.BringToFront()
    Update-GlobalThemeMenuChecks
    $script:btnThemeGlobal.Text = Get-ThemeButtonText
    $fnShowCombinedHelp = Get-Item Function:\Show-CombinedHelpDialog
    $f.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F12) { $f.Close(); $e.Handled = $true }
        elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F1) { & $fnShowCombinedHelp.ScriptBlock; $e.Handled = $true }
    }.GetNewClosure())
    $f.Add_FormClosing({
        param($sender, $e)
        if (-not (Confirm-EnregistrerAvant $(if ($script:RestartRequested) { "redémarrer" } else { "quitter" }) -Poste -Rac)) { $e.Cancel = $true; $script:RestartRequested = $false; return }
        $script:RacModified = $false
        if ($script:RestartRequested) { $script:RestartRequested = $false; Restart-Tcm }
    })
    Enable-TextUndoTree $f
    $script:HubForm = $f; $script:HubHeader = $hdr; $script:HubHeaderBorder = $hdrBorder; $script:HubMenu = $menuGlobal
    Update-HubChromeTheme
    return $f
}
if ($IndexSeul) {
    try {
        $bilan = Invoke-IndexAutomatique $Forcer.IsPresent
        Write-LogAction "Index automatique" $bilan
        Write-Host "Index reconstruit : $bilan"
        exit 0
    } catch {
        Write-LogAction "Index automatique ÉCHEC" "$($_.Exception.Message)"
        Write-LogErreur "Index automatique" $_
        Write-Host "ÉCHEC : $($_.Exception.Message)"
        exit 1
    }
}
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($s, $e)
        Write-LogErreur "Erreur interface" $e.Exception
        if ($script:statusLbl) { $script:statusLbl.Text = "Erreur interne -- détails dans $script:LogNetDir (Erreurs_ps1_$env:USERNAME.log)" }
    })
} catch { Write-Log "Hook des erreurs d'interface impossible : $($_.Exception.Message)" }
Write-Log "Debut Show-SplashScreen"
$script:Splash = Show-SplashScreen
Write-Log "Fin Show-SplashScreen -- debut Build-TabbedForm"
$script:MainForm = Build-TabbedForm
Write-Log "Fin Build-TabbedForm -- fermeture du splash, affichage de la fenetre"
Close-SplashScreen $script:Splash
Write-Log "Demarrage termine -- Application.Run"
Start-UpdateTimer
[System.Windows.Forms.Application]::Run($script:MainForm)
