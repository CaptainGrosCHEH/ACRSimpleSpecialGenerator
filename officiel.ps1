# Installe ou met à jour ACR Map Generator, l'appli officielle d'icq4ever, à la version pour laquelle cet ajout est fait (officiel.json).
# Appelé par installer.ps1. Le fichier vient de la page officielle et n'est lancé que s'il est exactement celui attendu.
# Rend le dossier de l'appli ; s'arrête sans rien changer si l'accord n'est pas donné ou si le téléchargement échoue.

# la version installée : le dossier que chaque version pose à côté du programme ("" : pas installée ou inconnue)
function Version-Officielle([string]$base) {
    $d = @(Get-ChildItem -Path (Join-Path $base "_internal") -Directory -Filter "acr_map_generator-*.dist-info" -ErrorAction SilentlyContinue)
    foreach ($x in $d) { if ($x.Name -match '^acr_map_generator-(\d+\.\d+\.\d+)') { return $Matches[1] } }
    return ""
}

function Fermer-Appli {
    $t = [Diagnostics.Stopwatch]::StartNew(); $dit = $false
    foreach ($p in @(Get-Process -Name "ACRMapGenerator" -ErrorAction SilentlyContinue)) { [void]$p.CloseMainWindow() }
    while (Get-Process -Name "ACRMapGenerator" -ErrorAction SilentlyContinue) {
        if (-not $dit -and $t.Elapsed.TotalSeconds -gt 8) { $dit = $true; Write-Host "Enregistrez et fermez l'appli : la suite se fera toute seule." -ForegroundColor Yellow }
        if ($t.Elapsed.TotalMinutes -gt 20) { throw "L'appli est restée ouverte : rien n'a été changé." }
        Start-Sleep -Milliseconds 500
    }
}

# le fichier, par morceaux : une connexion coupée reprend où elle en était
function Telecharger([string]$url, [string]$vers, [long]$octets) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $essais = 0; $dit = -1
    while ($true) {
        $la = [long]0; if (Test-Path -LiteralPath $vers) { $la = (Get-Item -LiteralPath $vers).Length }
        if ($la -ge $octets) { break }
        $reponse = $null; $flux = $null; $f = $null
        try {
            $q = [Net.HttpWebRequest][Net.WebRequest]::Create($url); $q.UserAgent = "ACRSimpleSpecialGenerator"; $q.Timeout = 30000; $q.ReadWriteTimeout = 30000
            if ($la -gt 0) { $q.AddRange($la) }
            $reponse = $q.GetResponse()
            $suite = ($la -gt 0 -and [int]$reponse.StatusCode -eq 206)   # le serveur reprend ; sinon, depuis le début
            if (-not $suite) { $la = [long]0 }
            $mode = [IO.FileMode]::Create; if ($suite) { $mode = [IO.FileMode]::Append }
            $flux = $reponse.GetResponseStream(); $f = New-Object IO.FileStream($vers, $mode)
            $bloc = New-Object byte[] 262144
            while (($n = $flux.Read($bloc, 0, $bloc.Length)) -gt 0) {
                $f.Write($bloc, 0, $n); $la += $n; $essais = 0
                if ($la -gt $octets) { throw "Le fichier reçu n'est pas le bon." }
                $pc = [int][Math]::Floor(100 * $la / $octets)
                if ($pc -ne $dit) { $dit = $pc; Write-Host -NoNewline "`r  $pc %  " }
            }
            if ($la -lt $octets) { throw (New-Object IO.IOException("coupé")) }
        }
        catch {
            if ("$($_.Exception.Message)" -like "Le fichier reçu*") { throw }
            $essais++
            if ($essais -ge 6) { Write-Host ""; throw "Le téléchargement d'ACR Map Generator n'aboutit pas : vérifiez votre connexion, puis réessayez. Rien n'a été changé." }
            Start-Sleep -Seconds ([Math]::Min(20, 2 * $essais))
        }
        finally { if ($f) { $f.Dispose() }; if ($flux) { $flux.Dispose() }; if ($reponse) { $reponse.Dispose() } }
    }
    Write-Host ""
}

function Preparer-Officiel([string]$dossier) {
    $o = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "officiel.json")) | ConvertFrom-Json
    $la = Test-Path -LiteralPath (Join-Path $dossier "_internal")
    $ici = Version-Officielle $dossier
    if ($la -and -not $ici) { return }   # une version qui ne dit pas son numéro : installer.ps1 vérifie ses fichiers
    if ($ici -and [Version]$ici -ge [Version]$o.version) {
        if ([Version]$ici -gt [Version]$o.version) { Write-Host "ACR Map Generator $ici est plus récent que la version prévue ($($o.version))." -ForegroundColor Yellow }
        return
    }

    $mo = [int][Math]::Round($o.octets / 1MB)
    Write-Host ""
    if ($ici) { Write-Host "ACR Map Generator, l'appli officielle d'icq4ever, passe aussi de la $ici à la $($o.version) ($mo Mo à télécharger)." }
    else { Write-Host "ACR Map Generator $($o.version), l'appli officielle d'icq4ever, sera installée ($mo Mo à télécharger)." }
    Write-Host "Vos rallyes et vos réglages ne bougent pas."
    Write-Host ""
    Write-Host "Ses conditions d'utilisation :" -ForegroundColor Cyan
    Write-Host "  - gardez la mention « Made with ACR Map Generator », avec son lien, quand vous partagez une spéciale ou sa vidéo ;"
    Write-Host "  - ne partagez pas les fichiers du jeu (.pak, .ucas, .utoc), même ceux de vos spéciales : partagez le rallye exporté ;"
    Write-Host "  - pour vendre une spéciale, il faut l'accord d'icq4ever."
    Write-Host "  Texte complet : $($o.conditions)"
    Write-Host ""
    $r = ""; for ($k = 0; $k -lt 5 -and $r -notmatch '^\s*[onyON]'; $k++) { $r = [string](Read-Host "Vous les acceptez et on continue ? Tapez O (oui) ou N (non), puis Entrée") }
    if ($r -notmatch '^\s*[oOyY]') { throw "Mise à jour arrêtée : rien n'a été changé." }

    # l'installateur vide d'abord l'ancienne version : la place est vérifiée avant
    try {
        $libre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($dossier)))).AvailableFreeSpace
        $manque = ($libre -lt 1200MB)
    } catch { $manque = $false }
    if ($manque) { throw "Il faut 1,2 Go de libre sur le disque de l'appli. Rien n'a été changé." }

    $temp = Join-Path ([IO.Path]::GetTempPath()) ("acrssg-officiel-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory $temp | Out-Null
    try {
        Write-Host "Téléchargement d'ACR Map Generator $($o.version)..."
        $setup = Join-Path $temp "setup.exe"
        Telecharger $o.url $setup ([long]$o.octets)
        $sha = [Security.Cryptography.SHA256]::Create(); $f = [IO.File]::OpenRead($setup)
        try { $h = ([BitConverter]::ToString($sha.ComputeHash($f))).Replace("-", "").ToLower() } finally { $f.Dispose(); $sha.Dispose() }
        if ($h -ne $o.sha256) { throw "Le fichier reçu n'est pas celui d'icq4ever : il n'a pas été lancé. Rien n'a été changé." }
        Fermer-Appli
        Write-Host "Installation d'ACR Map Generator $($o.version) (une minute environ)..."
        $complet = [IO.Path]::GetFullPath($dossier).TrimEnd('\', '/')
        # /D en dernier et sans guillemets, même avec des espaces : la règle de cet installateur
        $p = Start-Process -FilePath $setup -ArgumentList "/S /D=$complet" -PassThru; $null = $p.Handle; $p.WaitForExit()
        if ($p.ExitCode -ne 0 -or (Version-Officielle $dossier) -ne $o.version) {
            Write-Host "L'installateur officiel va s'ouvrir : suivez-le, sans changer le dossier. À la fin, décochez « Run »." -ForegroundColor Yellow
            $p = Start-Process -FilePath $setup -ArgumentList "/D=$complet" -PassThru; $null = $p.Handle; $p.WaitForExit()
            Fermer-Appli
            if ((Version-Officielle $dossier) -ne $o.version) { throw "ACR Map Generator n'a pas pu être installé. Installez-le depuis https://github.com/icq4ever/ACRMapGenerator/releases, puis relancez Installer.cmd du zip de GitHub." }
        }
        Write-Host "ACR Map Generator $($o.version) est installé." -ForegroundColor Green
    }
    finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
