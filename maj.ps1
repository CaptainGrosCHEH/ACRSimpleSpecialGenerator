# Met à jour ACR Simple Special Generator : prend la dernière version sur GitHub, ferme l'appli, l'installe et rouvre l'appli.
# Ouvert par le bouton « Mettre à jour » de l'appli. N'accepte aucune consigne : la source est toujours la même.
$ErrorActionPreference = "Stop"; $ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$depot = "CaptainGrosCHEH/ACRSimpleSpecialGenerator"
$annonce = "https://raw.githubusercontent.com/$depot/main/nouveautes.json"; $zip = "https://codeload.github.com/$depot/zip/refs/heads/main"
if ($env:ACR_SSG_ESSAI) { $annonce = "$env:ACR_SSG_ESSAI/nouveautes.json"; $zip = "$env:ACR_SSG_ESSAI/pack.zip" }   # les essais
$pieces = @("installer.ps1", "rapide.js", "bosses.ps1", "lignes.ps1", "maisons.ps1", "foret.ps1", "bord.ps1", "paysage.ps1", "talus.ps1", "details.ps1", "facades/grange.dds", "partage.ps1", "maj.ps1", "version.txt", "fr/app.json", "officiel.ps1", "officiel.json")
$temp = Join-Path ([IO.Path]::GetTempPath()) ("acrssg-" + [Guid]::NewGuid().ToString("N"))
$exe = $null; $code = 0
function Lire([string]$f) { if (Test-Path -LiteralPath $f) { ([IO.File]::ReadAllText($f)).Trim() } else { "" } }
try {
    Write-Host "Mise à jour d'ACR Simple Special Generator`n"
    $ici = Lire (Join-Path $PSScriptRoot "version.txt"); if ($ici -notmatch '^\d+\.\d+(\.\d+)?$') { $ici = "0.0" }
    $dossier = Lire (Join-Path $PSScriptRoot "dossier.txt")
    if (-not $dossier -or -not (Test-Path -LiteralPath $dossier)) { throw "Le dossier d'ACR Map Generator est introuvable : relancez Installer.cmd, depuis le zip de GitHub." }
    # le texte, puis le JSON : PowerShell 5.1 lirait mal les accents
    $client = New-Object Net.WebClient; $client.Encoding = [Text.Encoding]::UTF8
    $n = $client.DownloadString($annonce) | ConvertFrom-Json
    if ("$($n.version)" -notmatch '^\d+\.\d+(\.\d+)?$') { throw "La réponse de GitHub est illisible : réessayez plus tard." }
    if ([Version]$n.version -le [Version]$ici) { Write-Host "Vous avez déjà la dernière version ($ici)." -ForegroundColor Green }
    else {
        Write-Host "Téléchargement de la version $($n.version)..."
        New-Item -ItemType Directory $temp | Out-Null
        $f = Join-Path $temp "pack.zip"; $client.DownloadFile($zip, $f)
        # tout est vérifié avant de toucher à l'appli
        $pack = Join-Path $temp "pack"; $fond = [IO.Path]::GetFullPath($pack) + [IO.Path]::DirectorySeparatorChar; $octets = 0
        $a = [IO.Compression.ZipFile]::OpenRead($f)
        try {
            foreach ($e in $a.Entries) {
                $r = $e.FullName.Replace("\", "/"); $i = $r.IndexOf("/"); if ($i -lt 0 -or $r.EndsWith("/")) { continue }   # le dossier que GitHub ajoute autour
                $vers = [IO.Path]::GetFullPath((Join-Path $pack $r.Substring($i + 1))); $octets += $e.Length
                if (-not $vers.StartsWith($fond, [StringComparison]::Ordinal) -or $octets -gt 150MB) { throw "Le fichier reçu n'est pas le bon." }
                [void][IO.Directory]::CreateDirectory((Split-Path $vers)); [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $vers, $false)
            }
        } finally { $a.Dispose() }
        foreach ($p in $pieces) { if (-not (Test-Path -LiteralPath (Join-Path $pack $p))) { throw "La nouvelle version est incomplète ($p) : réessayez dans quelques minutes." } }
        if ([Version](Lire (Join-Path $pack "version.txt")) -le [Version]$ici) { throw "GitHub n'a pas encore la nouvelle version : réessayez dans quelques minutes." }
        # l'appli se ferme par sa propre fenêtre : elle demande quoi faire de ce qui n'est pas enregistré
        $t = [Diagnostics.Stopwatch]::StartNew(); $dit = $false
        foreach ($p in @(Get-Process -Name "ACRMapGenerator" -ErrorAction SilentlyContinue)) { [void]$p.CloseMainWindow() }
        while (Get-Process -Name "ACRMapGenerator" -ErrorAction SilentlyContinue) {
            if (-not $dit -and $t.Elapsed.TotalSeconds -gt 8) { $dit = $true; Write-Host "`nEnregistrez et fermez ACR Simple Special Generator : la mise à jour continuera toute seule." -ForegroundColor Yellow }
            if ($t.Elapsed.TotalMinutes -gt 20) { throw "L'appli est restée ouverte : rien n'a été changé." }
            Start-Sleep -Milliseconds 500
        }
        Write-Host "Installation..."
        $exe = Join-Path $dossier "ACRMapGenerator.exe"
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pack "installer.ps1") -Dossier $dossier
        if ($LASTEXITCODE) { throw "L'installation n'a pas abouti : la raison est au-dessus." }
        Write-Host "`nC'est fait : version $($n.version)." -ForegroundColor Green
    }
}
catch {
    $m = if ($_.Exception.GetBaseException() -is [Net.WebException] -or $_.Exception.InnerException -is [Net.WebException]) { "GitHub ne répond pas : vérifiez votre connexion, puis réessayez." } else { $_.Exception.Message }
    Write-Host "`nÉchec : $m" -ForegroundColor Red; $code = 1
}
finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue } }
if ($exe -and (Test-Path -LiteralPath $exe) -and $env:OS -eq "Windows_NT") { Start-Process $exe }   # réussie ou non, l'appli revient
if ($env:ACR_SSG_ESSAI) { exit $code }
if ($code) { [void](Read-Host "`nAppuyez sur Entrée pour fermer") } else { Start-Sleep 3 }
exit $code
