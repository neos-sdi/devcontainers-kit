# Regle VS Code (profil Default, sur Windows) pour qu'il ne prete pas vos identifiants aux boites.
# Une fois par poste. Ajoute ou corrige seulement les cles du kit ; vos autres reglages et commentaires sont gardes.
param(
    # Affiche l'etat sans rien modifier. Code de sortie 1 s'il manque quelque chose.
    [switch]$Check
)
. "$PSScriptRoot\lib\common.ps1"

$dir = Get-VsCodeUserDir
$file = Join-Path $dir 'settings.json'
$required = Get-VsCodeRequiredSettings
Write-Host "Reglages VS Code : $file"

if (-not (Test-Path $file)) {
    if ($Check) {
        Write-Host 'KO   fichier absent : lancez configure_vscode.ps1' -ForegroundColor Red
        exit 1
    }
    if (-not (Test-Path $dir)) { throw "Dossier VS Code introuvable : $dir. VS Code est-il installe et lance au moins une fois ?" }
    $body = ($required | ForEach-Object { "`t`"$($_.Key)`": $($_.Value)" }) -join ",`r`n"
    [IO.File]::WriteAllText($file, "{`r`n$body`r`n}`r`n", (New-Object Text.UTF8Encoding($false)))
    Write-Host "OK   fichier cree avec $($required.Count) reglages"
    exit 0
}

$text = [IO.File]::ReadAllText($file)
$issues = @(Get-VsCodeSettingsIssues $text)
if ($issues.Count -eq 0) {
    Write-Host "OK   les $($required.Count) reglages sont deja en place, rien a changer"
    exit 0
}
foreach ($i in $issues) { Write-Host ("A FAIRE  {0} : {1} -> {2}" -f $i.Key, $i.State, $i.Value) }
if ($Check) { exit 1 }

$unreadable = @($issues | Where-Object { $_.State -eq 'illisible' })
if ($unreadable.Count) {
    throw "Cle presente plusieurs fois ou sur une ligne partagee : $($unreadable.Key -join ', '). Corrigez a la main (Ctrl+Shift+P > Preferences: Open User Settings (JSON)), puis relancez."
}

$backup = "$file.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
Copy-Item $file $backup
$nl = "`n"
if ($text.Contains("`r`n")) { $nl = "`r`n" }
$new = $text
foreach ($i in @($issues | Where-Object { $_.State -eq 'different' })) {
    $pattern = '(?m)^([ \t]*"' + [regex]::Escape($i.Key) + '"\s*:\s*)(true|false|"[^"\r\n]*")'
    $new = [regex]::Replace($new, $pattern, { param($m) $m.Groups[1].Value + $i.Value })
}
$missing = @($issues | Where-Object { $_.State -eq 'absent' })
if ($missing.Count) {
    # Insertion juste apres la premiere accolade ouvrante (hors ligne de commentaire).
    $open = [regex]::Match($new, '(?m)^(?![ \t]*//)[^{\r\n]*\{')
    if (-not $open.Success) { throw "Accolade ouvrante introuvable dans $file : rien n a ete change." }
    # Meme indentation que la premiere cle du fichier (tabulation par defaut).
    $indent = "`t"
    $first = [regex]::Match($new, '(?m)^([ \t]+)"')
    if ($first.Success) { $indent = $first.Groups[1].Value }
    $lines = ($missing | ForEach-Object { "$nl$indent`"$($_.Key)`": $($_.Value)," }) -join ''
    $at = $open.Index + $open.Length
    $new = $new.Substring(0, $at) + $lines + $new.Substring($at)
}
[IO.File]::WriteAllText($file, $new, (New-Object Text.UTF8Encoding($false)))

$left = @(Get-VsCodeSettingsIssues ([IO.File]::ReadAllText($file)))
if ($left.Count) {
    Copy-Item -Force $backup $file
    throw "Verification en echec ($($left.Key -join ', ')) : l ancien fichier est remis."
}
Write-Host "OK   $($issues.Count) reglage(s) corrige(s). Copie de l ancien fichier : $backup"
Write-Host 'VS Code relit ce fichier tout seul. Reconnectez les fenetres deja attachees a une boite.'
