# ACR Simple Special Generator : installe ou met à jour ACR Map Generator (l'appli officielle), puis lui ajoute le mode simple.
# Copie les textes français et rapide.js dans l'appli, et les déclare dans i18n.js et index.html. Ne touche ni au jeu ni aux projets.
param([string]$Dossier = "")
$ErrorActionPreference = "Stop"

function Trouver-Web([string]$base) {
    foreach ($p in @("_internal/acr_map_generator/gui/web", "src/acr_map_generator/gui/web")) {
        $w = Join-Path $base $p
        if (Test-Path (Join-Path $w "i18n.js")) { return $w }
    }
    return $null
}

try {
    $source = Join-Path $PSScriptRoot "fr"
    if (-not (Test-Path (Join-Path $source "app.json")) -or -not (Test-Path (Join-Path $PSScriptRoot "rapide.js")) -or -not (Test-Path (Join-Path $PSScriptRoot "bosses.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "maisons.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "foret.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "bord.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "paysage.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "talus.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "details.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "facades/grange.dds")) -or -not (Test-Path (Join-Path $PSScriptRoot "lignes.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "partage.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "maj.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "officiel.ps1")) -or -not (Test-Path (Join-Path $PSScriptRoot "officiel.json")) -or -not (Test-Path (Join-Path $PSScriptRoot "version.txt"))) {
        throw "Il manque des fichiers du pack. Décompressez d'abord tout le zip, puis relancez."
    }

    if (-not $Dossier) {
        $Dossier = Join-Path $env:LOCALAPPDATA "Programs\ACR Map Generator"
        # installée ailleurs : Windows sait où
        $la = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ACRMapGenerator" -ErrorAction SilentlyContinue).InstallLocation
        if ($la -and (Test-Path -LiteralPath (Join-Path $la "ACRMapGenerator.exe"))) { $Dossier = $la }
    }
    . (Join-Path $PSScriptRoot "officiel.ps1")
    Preparer-Officiel $Dossier
    Fermer-Appli
    $web = Trouver-Web $Dossier
    if (-not $web) { throw "ACR Map Generator est introuvable dans : $Dossier. Installez-le depuis https://github.com/icq4ever/ACRMapGenerator/releases, puis relancez." }

    $js = Join-Path $web "i18n.js"
    $cible = Join-Path $web "locales/fr"
    $marque = Join-Path $cible "pack-francais.txt"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $texte = [IO.File]::ReadAllText($js, $utf8)
    $dejaListe = $texte -match 'const LANGUAGES = \{[^}]*\bfr:'

    $page = Join-Path $web "index.html"
    $html = [IO.File]::ReadAllText($page, $utf8)
    $balise = '<script src="rapide.js"></script>'
    $repere = '<script src="boxes.js"></script>'

    # tout est vérifié avant la première écriture
    $dejaOfficiel = $dejaListe -and -not (Test-Path $marque)
    $nouveau = $texte
    if (-not $dejaListe) {
        $nouveau = [regex]::Replace($texte, 'const LANGUAGES = \{ ', 'const LANGUAGES = { fr: "Français", ')
        if ($nouveau -eq $texte) { throw "Cette version de l'appli range ses langues autrement : le pack doit être adapté. Rien n'a été modifié." }
    }
    $nouvelHtml = $html
    if (-not $html.Contains($balise)) {
        $nouvelHtml = $html.Replace($repere, "$repere`n$balise")
        if ($nouvelHtml -eq $html) { throw "La page de cette version de l'appli a changé : le pack doit être adapté. Rien n'a été modifié." }
    }

    # les dos d'âne et les lignes peintes : deux appels dans le script qui prépare la fabrication du mod
    $racine = Split-Path (Split-Path (Split-Path $web))
    $scripts = Join-Path $racine "builder/scripts"
    if (-not (Test-Path $scripts)) { $scripts = Join-Path (Split-Path $racine) "builder/scripts" }
    $gen = Join-Path $scripts "gen-ir-spec.ps1"
    if (-not (Test-Path $gen)) { throw "Le script de fabrication est introuvable : le pack doit être adapté à cette version. Rien n'a été modifié." }
    $prep = [IO.File]::ReadAllText($gen, $utf8)
    $appel = "& (Join-Path `$PSScriptRoot 'bosses.ps1') -Ir `$irDir   # pack français : dos d'âne et bosses"
    $avant = '$irJson = Get-Content $stageJson -Raw'
    $nouveauPrep = $prep
    if (-not $prep.Contains("'bosses.ps1'")) {
        $nouveauPrep = $prep.Replace($avant, "$appel`n$avant")
        if ($nouveauPrep -eq $prep) { throw "Le script de fabrication de cette version a changé : le pack doit être adapté. Rien n'a été modifié." }
    }

    if (-not $prep.Contains("'lignes.ps1'")) {
        $appelLignes = "& (Join-Path `$PSScriptRoot 'lignes.ps1') -Ir `$irDir   # pack français : lignes peintes par portion"
        $sans = $nouveauPrep
        $nouveauPrep = $sans.Replace("& (Join-Path `$PSScriptRoot 'bosses.ps1')", "$appelLignes`n& (Join-Path `$PSScriptRoot 'bosses.ps1')")
        if ($nouveauPrep -eq $sans) { throw "Le script de fabrication de cette version a changé : le pack doit être adapté. Rien n'a été modifié." }
    }

    if (-not $dejaOfficiel) {
        New-Item -ItemType Directory -Force $cible | Out-Null
        Copy-Item (Join-Path $source "*.json") $cible -Force
        [IO.File]::WriteAllText($marque, "Pack français ajouté à la main", $utf8)
        if ($nouveau -ne $texte) { [IO.File]::WriteAllText($js, $nouveau, $utf8) }
    }
    Copy-Item (Join-Path $PSScriptRoot "rapide.js") $web -Force
    Copy-Item (Join-Path $PSScriptRoot "bosses.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "lignes.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "maisons.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "foret.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "bord.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "paysage.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "talus.ps1") $scripts -Force
    Copy-Item (Join-Path $PSScriptRoot "details.ps1") $scripts -Force
    New-Item -ItemType Directory -Force (Join-Path $scripts "facades") | Out-Null
    Copy-Item (Join-Path $PSScriptRoot "facades/*.dds") (Join-Path $scripts "facades") -Force
    if ($nouveauPrep -ne $prep) { [IO.File]::WriteAllText($gen, $nouveauPrep, $utf8) }
    if ($nouvelHtml -ne $html) { [IO.File]::WriteAllText($page, $nouvelHtml, $utf8) }

    # un raccourci au nouveau nom, sur le bureau et dans le menu Démarrer ; l'appli officielle garde le sien
    $exe = Join-Path $Dossier "ACRMapGenerator.exe"
    if ($env:OS -eq "Windows_NT" -and (Test-Path -LiteralPath $exe)) {
        foreach ($lieu in @("Desktop", "Programs")) {
            try {
                $ancien = Join-Path ([Environment]::GetFolderPath($lieu)) "ACR Map Generator Simplified.lnk"   # le nom d'avant
                if (Test-Path -LiteralPath $ancien) { Remove-Item -LiteralPath $ancien }
                $r = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath($lieu)) "ACR Simple Special Generator.lnk"))
                $r.TargetPath = $exe; $r.WorkingDirectory = $Dossier; $r.Save()
            } catch { Write-Host "Raccourci non créé ($lieu) : $($_.Exception.Message)" }
        }
    }

    # Importer, Exporter et Mettre à jour, ouverts par les boutons de l'appli : trois liens à elle (compte Windows en cours seulement), qui
    # n'acceptent aucune consigne : tout se choisit dans la fenêtre
    if ($env:OS -eq "Windows_NT") {
        try {
            $outil = Join-Path $env:LOCALAPPDATA "ACR Simple Special Generator"
            New-Item -ItemType Directory -Force $outil | Out-Null
            foreach ($f in @("partage.ps1", "maj.ps1", "version.txt")) { Copy-Item (Join-Path $PSScriptRoot $f) $outil -Force }
            [IO.File]::WriteAllText((Join-Path $outil "dossier.txt"), [IO.Path]::GetFullPath($Dossier), $utf8)   # où la mise à jour s'installera
            foreach ($quoi in @("Importer", "Exporter", "Maj")) {
                $cle = "HKCU:\Software\Classes\acr-ssg-$($quoi.ToLower())"
                New-Item -Path "$cle\shell\open\command" -Force | Out-Null
                Set-ItemProperty -Path $cle -Name "(default)" -Value "URL:ACR Simple Special Generator, $quoi"
                Set-ItemProperty -Path $cle -Name "URL Protocol" -Value ""
                Set-ItemProperty -Path "$cle\shell\open\command" -Name "(default)" -Value $(if ($quoi -eq "Maj") { "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$outil\maj.ps1`"" } else { "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$outil\partage.ps1`" -DepuisAppli -Action $quoi" })
            }
        } catch { Write-Host "Boutons Importer, Exporter et Mettre à jour non reliés ($($_.Exception.Message)) : utilisez Importer-un-rallye.cmd et Exporter-un-rallye.cmd." }
    }

    Write-Host "ACR Simple Special Generator est installé." -ForegroundColor Green
    Write-Host "Ouvrez l'appli avec le raccourci « ACR Simple Special Generator » : elle s'ouvre en mode simple."
    Write-Host "Pour le français partout : Settings (en haut à droite) > Language > Français."
}
catch {
    Write-Host "Échec : $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
