# Exporter un rallye ou une spéciale, ou en importer (ACR Simple Special Generator).
# Exporter : un zip, avec ou sans les données déjà téléchargées. Importer : le zip est vérifié, puis rangé dans les projets
# de l'appli. Rien n'est envoyé sur Internet, et rien n'est lancé depuis le zip.
[CmdletBinding(PositionalBinding = $false)]
param([ValidateSet("Exporter", "Importer")][string]$Action = "Exporter", [string]$Zip = "", [string]$Rallye = "", [string]$Speciale = "", [string]$Donnees = "", [string]$Conflit = "",
    [switch]$Oui, [switch]$SansOuvrir, [switch]$DepuisAppli, [Parameter(ValueFromRemainingArguments = $true)]$Reste)
if ($DepuisAppli) { $Zip = $Rallye = $Speciale = $Donnees = $Conflit = ""; $Oui = $SansOuvrir = $false }   # ouvert par un lien : tout se demande ici
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$Interdits = @(".exe", ".dll", ".com", ".scr", ".pif", ".bat", ".cmd", ".ps1", ".psm1", ".psd1", ".vbs", ".vbe", ".js", ".jse", ".wsf", ".wsh", ".hta", ".lnk", ".url", ".msi", ".msp", ".reg", ".jar", ".cpl", ".inf", ".chm", ".pak", ".ucas", ".utoc")

function Dossier-Projets {
    if ($env:ACRMG_HOME) { $reglages = Join-Path $env:ACRMG_HOME "data/settings.json" }
    else { $reglages = Join-Path $env:LOCALAPPDATA "ACRMapGenerator\settings.json" }
    $travail = $null
    if (Test-Path -LiteralPath $reglages) {
        $s = [IO.File]::ReadAllText($reglages) | ConvertFrom-Json
        if ($s.work_dir) { $travail = $s.work_dir } elseif ($s.projects_dir) { $travail = $s.projects_dir }
        $script:Ailleurs = @($s.projects | Where-Object { $_ })
    }
    if (-not $travail) { $travail = Join-Path $env:USERPROFILE "ACR Map Generator" }
    return (Join-Path $travail "Projects")
}
function Est-Projet([string]$d) { Test-Path -LiteralPath (Join-Path $d ((Split-Path $d -Leaf) + ".acrmg")) }
function Taille([double]$o) { if ($o -ge 1GB) { "{0:0.0} Go" -f ($o / 1GB) } elseif ($o -ge 1MB) { "{0:0} Mo" -f ($o / 1MB) } else { "{0:0} Ko" -f [Math]::Max(1, $o / 1KB) } }
function Demander([string]$question) { if ($Oui) { return $true }; return ((Read-Host "$question (o/n)").Trim() -match '^(o|y)') }
function Est-Lien($f) { [bool]($f.Attributes -band [IO.FileAttributes]::ReparsePoint) }

# ce qui part dans le zip : @{ Chemin; Nom }. Sans les données : comme « Export this project » dans l'appli
function Fichiers-Du-Rallye([string]$projet, [bool]$avec, [string]$seule) {
    $sortie = New-Object System.Collections.Generic.List[object]
    $id = Split-Path $projet -Leaf
    $pile = New-Object System.Collections.Generic.Stack[object]
    $pile.Push(@($projet, ""))
    while ($pile.Count) {
        $d, $rel = $pile.Pop()
        foreach ($f in Get-ChildItem -LiteralPath $d -Force) {
            if (Est-Lien $f) { continue }
            $r = if ($rel) { "$rel/$($f.Name)" } else { $f.Name }
            $p = $r.Split("/")
            if ($f.PSIsContainer) {
                if ($p.Count -eq 1 -and $seule -and $f.Name -ne $seule) { continue }
                if ($p.Count -eq 1 -and $f.Name.StartsWith("_")) { continue }                       # le cache brut : très gros
                if ($p.Count -eq 2 -and -not $avec -and @("build", "stage_ir") -contains $f.Name) { continue }
                if ($p.Count -eq 3 -and $p[1] -eq "build" -and $f.Name -eq "viewer") { continue }   # l'appli le redessine
                $pile.Push(@($f.FullName, $r)); continue
            }
            if ($f.Name -like "*.bak*" -or $f.Name -like "*.part" -or $f.Name -like "*.tmp") { continue }
            if ($p.Count -le 2 -and $f.Name -match '\.pacenotes\..+\.json$') { continue }          # brouillons
            if ($p.Count -eq 1 -and $f.Name -eq ".manifest.json" -and -not $avec) { continue }
            if ($Interdits -contains $f.Extension.ToLower()) { continue }
            $sortie.Add([pscustomobject]@{ Chemin = $f.FullName; Nom = "$id/$r"; Octets = $f.Length })
        }
    }
    return , $sortie
}

function Est-Speciale([string]$d) { $n = Split-Path $d -Leaf; (Test-Path -LiteralPath (Join-Path $d "$n.toml")) -or (Test-Path -LiteralPath (Join-Path $d "$n.route.geojson")) }
function Choisir([string]$question, [int]$min, [int]$max) {
    $n = $min - 1
    while ($n -lt $min -or $n -gt $max) { if (-not [int]::TryParse((Read-Host $question), [ref]$n)) { $n = $min - 1 } }
    return $n
}
function Exporter {
    $projets = Dossier-Projets
    $liste = @()
    if (Test-Path -LiteralPath $projets) { $liste += @(Get-ChildItem -LiteralPath $projets -Directory | ForEach-Object { $_.FullName }) }
    $liste = @(($liste + $script:Ailleurs) | Where-Object { $_ -and (Test-Path -LiteralPath $_) -and (Est-Projet $_) } | Select-Object -Unique)
    if (-not $liste.Count) { throw "Aucun rallye trouvé dans $projets" }
    $projet = $null
    if ($Rallye) { $projet = $liste | Where-Object { (Split-Path $_ -Leaf) -eq $Rallye } | Select-Object -First 1; if (-not $projet) { throw "Rallye introuvable : $Rallye" } }
    else {
        Write-Host "Quel rallye exporter ? (enregistrez-le d'abord dans l'appli)`n"
        for ($i = 0; $i -lt $liste.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), (Split-Path $liste[$i] -Leaf)) }
        $projet = $liste[(Choisir "`nSon numéro" 1 $liste.Count) - 1]
    }
    $speciales = @(Get-ChildItem -LiteralPath $projet -Directory | Where-Object { -not $_.Name.StartsWith("_") -and (Est-Speciale $_.FullName) } | ForEach-Object { $_.Name })
    $seule = $Speciale
    if ($seule -and $speciales -notcontains $seule) { throw "Spéciale introuvable : $seule" }
    if (-not $seule -and -not $Donnees -and $speciales.Count -gt 1) {
        Write-Host "`n  0. Tout le rallye"
        for ($i = 0; $i -lt $speciales.Count; $i++) { Write-Host ("  {0}. Seulement {1}" -f ($i + 1), $speciales[$i].ToUpper()) }
        $n = Choisir "`nQue faut-il exporter" 0 $speciales.Count
        if ($n) { $seule = $speciales[$n - 1] }
    }
    $leger = Fichiers-Du-Rallye $projet $false $seule
    $complet = Fichiers-Du-Rallye $projet $true $seule
    $avec = $false
    if ($Donnees) { $avec = $Donnees -eq "avec" }
    elseif (@($complet | Where-Object { $_.Nom -match '^[^/]+/[^/]+/build/' }).Count) {
        Write-Host "`n  1. Léger ($(Taille (($leger | Measure-Object Octets -Sum).Sum))) : le relief sera retéléchargé sur l'autre PC"
        Write-Host "  2. Avec les données ($(Taille (($complet | Measure-Object Octets -Sum).Sum)) au plus) : le relief n'est pas à retélécharger. Idéal sur une clé USB."
        $avec = (Choisir "`n1 ou 2" 1 2) -eq 2
    }
    $fichiers = if ($avec) { $complet } else { $leger }
    $id = Split-Path $projet -Leaf
    if ($Zip) { $sortie = $Zip } else {
        $bureau = [Environment]::GetFolderPath("Desktop"); if (-not $bureau) { $bureau = [Environment]::GetFolderPath("UserProfile") }
        $sortie = Join-Path $bureau ("$id" + $(if ($seule) { "-$seule" } else { "" }) + $(if ($avec) { "-avec-donnees" } else { "" }) + ".zip")
    }
    if ((Test-Path -LiteralPath $sortie) -and -not (Demander "$sortie existe déjà. Le remplacer ?")) { return }
    $tmp = "$sortie.part"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }
    try {
        $flux = [IO.File]::Open($tmp, [IO.FileMode]::CreateNew)
        $archive = New-Object IO.Compression.ZipArchive($flux, [IO.Compression.ZipArchiveMode]::Create)
        try {
            $k = 0; $clock = [Diagnostics.Stopwatch]::StartNew()
            foreach ($f in $fichiers) {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.Chemin, $f.Nom, [IO.Compression.CompressionLevel]::Fastest)
                $k++
                if ($clock.ElapsedMilliseconds -gt 500) { Write-Progress -Activity "Préparation du zip" -Status "$k / $($fichiers.Count)" -PercentComplete (100 * $k / $fichiers.Count); $clock.Restart() }
            }
        } finally { $archive.Dispose(); $flux.Dispose() }
        Move-Item -LiteralPath $tmp $sortie -Force
    } catch { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }; throw }
    Write-Progress -Activity "Préparation du zip" -Completed
    Write-Host "`nC'est prêt : $sortie ($(Taille (Get-Item -LiteralPath $sortie).Length))" -ForegroundColor Green
    Write-Host "Sur l'autre PC : ACR Simple Special Generator, bouton « Importer un rallye ou une spéciale »."
    if (-not $SansOuvrir) { try { Start-Process explorer.exe "/select,`"$sortie`"" } catch { } }
}

function Importer {
    if (-not $Zip) {
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.OpenFileDialog
        $d.Title = "Le zip du rallye"; $d.Filter = "Rallye (*.zip)|*.zip"
        if ($d.ShowDialog() -ne "OK") { return }
        $script:Zip = $d.FileName
    }
    if (-not (Test-Path -LiteralPath $Zip)) { throw "Zip introuvable : $Zip" }
    $projets = Dossier-Projets
    [void][IO.Directory]::CreateDirectory($projets)
    $travail = Split-Path $projets
    $temp = Join-Path $travail ("_reception_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
    try { $archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Zip).ProviderPath) } catch { throw "Ce fichier n'est pas un zip lisible (téléchargement incomplet ?)" }
    try {
        # tout est vérifié avant d'écrire : un seul dossier, un projet de l'appli, pas de programme, rien hors du dossier
        $id = $null; $avec = $false; $octets = 0.0
        foreach ($e in $archive.Entries) {
            $n = $e.FullName.Replace("\", "/"); $p = $n.TrimEnd("/").Split("/")
            if (-not $id) { $id = $p[0] }
            if ($p[0] -cne $id -or $id -cnotmatch '^[a-z0-9][a-z0-9_]*$') { throw "Ce zip n'est pas un rallye exporté depuis l'appli." }
            foreach ($m in $p) { if ($m -eq "" -or $m -eq "." -or $m -eq ".." -or $m -match '[:*?"<>|\x00-\x1f]' -or $m -match '[. ]$') { throw "Zip refusé : nom de fichier anormal ($n)" } }
            if ($Interdits -contains [IO.Path]::GetExtension($n).ToLower()) { throw "Zip refusé : il contient un programme ($n)" }
            if ($p.Count -gt 3 -and $p[2] -eq "build") { $avec = $true }
            $octets += $e.Length
        }
        if (-not $id -or -not ($archive.Entries | Where-Object { $_.FullName.Replace("\", "/") -ceq "$id/$id.acrmg" })) { throw "Ce zip n'est pas un rallye exporté depuis l'appli." }
        try { $place = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($projets)))).AvailableFreeSpace } catch { $place = [double]::MaxValue }
        if ($octets * 1.05 -gt $place) { throw "Pas assez de place sur le disque : il faut $(Taille $octets)." }
        $cible = Join-Path $projets $id
        $deja = Test-Path -LiteralPath $cible
        if ($deja) {
            $dedans = @($archive.Entries | ForEach-Object { $q = $_.FullName.Replace("\", "/").Split("/"); if ($q.Count -gt 2 -and -not $q[1].StartsWith("_")) { $q[1] } } | Sort-Object -Unique)
            $memes = @($dedans | Where-Object { Test-Path -LiteralPath (Join-Path $cible $_) })
            Write-Host "Vous avez déjà un rallye « $id ».`n"
            Write-Host "  1. Y ajouter les spéciales du zip ($(($dedans | ForEach-Object { $_.ToUpper() }) -join ', '))"
            if ($memes.Count) { Write-Host "     Déjà là, elles seront remplacées : $(($memes | ForEach-Object { $_.ToUpper() }) -join ', ')" }
            Write-Host "  2. Remplacer tout le rallye"
            Write-Host "  3. Ne rien faire"
            Write-Host "`nCe qui est remplacé est gardé dans « Anciens rallyes », et ce qui est déjà téléchargé resservira."
            $mode = if ($Conflit) { $Conflit } else { @("ajouter", "remplacer", "annuler")[(Choisir "`n1, 2 ou 3" 1 3) - 1] }
            if ($mode -eq "annuler") { Write-Host "Rien n'a été changé."; return }
            # l'appli ouverte sur ce rallye réécrirait l'ancien par-dessus
            while (Get-Process -Name "ACRMapGenerator" -ErrorAction SilentlyContinue) { [void](Read-Host "`nL'appli est ouverte : enregistrez, fermez-la, puis appuyez sur Entrée") }
        }
        Write-Host "Copie du rallye « $id » ($(Taille $octets))..."
        $k = 0; $clock = [Diagnostics.Stopwatch]::StartNew()
        foreach ($e in $archive.Entries) {
            $n = $e.FullName.Replace("\", "/")
            if ($n.EndsWith("/")) { continue }
            $f = Join-Path $temp $n
            [void][IO.Directory]::CreateDirectory((Split-Path $f))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $f, $false)
            $k++
            if ($clock.ElapsedMilliseconds -gt 500) { Write-Progress -Activity "Copie" -Status "$k / $($archive.Entries.Count)" -PercentComplete (100 * $k / $archive.Entries.Count); $clock.Restart() }
        }
        Write-Progress -Activity "Copie" -Completed
        $neuf = Join-Path $temp $id
        if ($deja) {
            $anciens = Join-Path $travail "Anciens rallyes"
            $vieux = Join-Path $anciens ("{0}_{1:yyyy-MM-dd_HHmmss}" -f $id, (Get-Date))
            # nouveau, place, ancien, et ce qui est téléchargé, à reprendre de l'ancien
            $poses = New-Object System.Collections.Generic.List[object]
            if ($mode -eq "remplacer") {
                [void][IO.Directory]::CreateDirectory($anciens)
                $retour = @("_cache")
                if (-not $avec) { $retour += ".manifest.json"; $retour += @(Get-ChildItem -LiteralPath $neuf -Directory | ForEach-Object { "$($_.Name)/build"; "$($_.Name)/stage_ir" }) }
                $poses.Add([pscustomobject]@{ Neuf = $neuf; Place = $cible; Ancien = $vieux; Retour = $retour })
            } else {
                if ($memes.Count) { [void][IO.Directory]::CreateDirectory($vieux) }
                foreach ($x in $dedans) { $poses.Add([pscustomobject]@{ Neuf = (Join-Path $neuf $x); Place = (Join-Path $cible $x); Ancien = (Join-Path $vieux $x); Retour = $(if ($avec) { @() } else { @("build", "stage_ir") }) }) }
                $m = Join-Path $neuf ".manifest.json"
                if ((Test-Path -LiteralPath $m) -and -not (Test-Path -LiteralPath (Join-Path $cible ".manifest.json"))) { [IO.File]::Move($m, (Join-Path $cible ".manifest.json")) }
            }
            foreach ($q in $poses) {
                $avant = Test-Path -LiteralPath $q.Place
                if ($avant) { try { [IO.Directory]::Move($q.Place, $q.Ancien) } catch { throw "« $(Split-Path $q.Place -Leaf) » est utilisé par un programme : fermez-le, puis recommencez." } }
                try { [IO.Directory]::Move($q.Neuf, $q.Place) } catch { if ($avant) { [IO.Directory]::Move($q.Ancien, $q.Place) }; throw }
                if (-not $avant) { continue }
                foreach ($r in $q.Retour) {   # ce qui est téléchargé suit, là où le zip ne l'apporte pas
                    $a = Join-Path $q.Ancien $r; $b = Join-Path $q.Place $r
                    if ((Test-Path -LiteralPath $a) -and -not (Test-Path -LiteralPath $b)) {
                        try { if (Test-Path -LiteralPath $a -PathType Container) { [IO.Directory]::Move($a, $b) } else { [IO.File]::Move($a, $b) } }
                        catch { Write-Host "Données non reprises ($r) : elles seront retéléchargées." }
                    }
                }
            }
        } else { [IO.Directory]::Move($neuf, $cible) }
    } finally {
        $archive.Dispose()
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
    Write-Host "`nLe rallye « $id » est dans l'appli." -ForegroundColor Green
    Write-Host "Il s'ouvre dans l'appli : cliquez sur « Installer dans le jeu » sous sa spéciale."
    if (-not $avec) { Write-Host "Zip léger : l'appli téléchargera d'abord le relief qui manque." }
    if (-not $SansOuvrir) { try { Start-Process (Join-Path $cible "$id.acrmg") } catch { Write-Host "Dans l'appli : « Ouvrir un rallye existant… », dossier $cible" } }
}

$script:Ailleurs = @()
$code = 0
try { if ($Action -eq "Importer") { Importer } else { Exporter } }
catch { Write-Host "`nÉchec : $($_.Exception.Message)" -ForegroundColor Red; $code = 1 }
if ($DepuisAppli) { [void](Read-Host "`nAppuyez sur Entrée pour fermer") }
exit $code
