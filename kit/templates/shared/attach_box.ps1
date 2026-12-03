# Relie une boite autonome (create_box.ps1) aux services partages de ce dossier.
# Pour chaque service : un compte limite a la boite (services\<service>\attach.ps1), ses identifiants dans le .env de la boite.
# Peut etre relance, pour ajouter un service ou reparer. Detacher un service n'est pas gere (voir LISEZMOI.md).
param(
    # Dossier de la boite (celui qui contient son .env et .dev-box).
    [Parameter(Mandatory = $true)][string]$Box,
    # Services a relier. Par defaut : tous ceux de ce dossier accessibles aux boites.
    [string[]]$Services = @()
)
. "$PSScriptRoot\lib\common.ps1"
. "$PSScriptRoot\lib\shared.ps1"

$shared = $Root
$sharedEnv = Join-Path $shared '.env'
$servicesDir = Join-Path $shared 'services'
$Box = [IO.Path]::GetFullPath($Box)
$boxEnv = Join-Path $Box '.env'

Write-Host '1/6 Prerequis'
if (-not (Test-Path (Join-Path $Box '.dev-box')) -or -not (Test-Path $boxEnv)) { throw "$Box n est pas une boite creee par create_box.ps1." }
$Name = Get-EnvValue $boxEnv 'PROJECT'
Assert-ProjectName $Name
$infos = @{}
foreach ($s in Get-SharedServices $shared) { $infos[$s] = Get-ServiceInfo $servicesDir $s }
# Ordre stable, celui du dossier partage ; les outils d'administration (sans Box) ne sont jamais relies.
$available = @(Get-SharedServices $shared | Where-Object { $infos[$_].Box })
$Services = @($Services | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
if ($Services.Count -eq 0) { $Services = $available }
foreach ($s in $Services) {
    if ($infos.ContainsKey($s) -and -not $infos[$s].Box) { throw "$s est un outil d administration : il n est pas accessible aux boites." }
    if ($available -notcontains $s) { throw "Service $s absent de ce dossier : depuis le kit, create_shared.ps1 -Add $s." }
}
$otherShared = Get-EnvValue $boxEnv 'SHARED_DIR'
if ($otherShared -and ([IO.Path]::GetFullPath($otherShared) -ne $shared)) { throw "La boite $Name est deja reliee a $otherShared." }
$before = @((Get-EnvValue $boxEnv 'SHARED_SERVICES') -split ',' | Where-Object { $_ })
foreach ($s in $before) { if ($Services -notcontains $s) { throw "La boite utilise deja $s : detacher un service n est pas gere. Gardez-le dans -Services." } }
$Services = @($available | Where-Object { $Services -contains $_ })
Assert-Docker
$credFile = Join-Path $shared "boxes\$Name.env"
Write-Host "OK   boite $Name, services : $($Services -join ', ')"

Write-Host '2/6 Reseau interne de la boite, cree hors des deux compose'
# Cree par la boite (create_box.ps1), il ne survivrait pas a son arret : il devient externe.
$composeFile = Join-Path $Box 'compose.yaml'
$compose = Read-Text $composeFile
$owned = '(?m)^(    name: dev-\$\{PROJECT\}\r?\n    )internal: true'
if ($compose -match $owned) {
    if (@(docker ps -aq --filter "label=com.docker.compose.project=$Name-dev").Count -gt 0) {
        Write-Host '     arret de la boite (code et connexions gardes)'
        Invoke-Checked $Box { docker compose down } 'Arret de la boite impossible.'
    }
    Write-Lf $composeFile (($compose -replace $owned, '$1external: true') -replace '(?m)^  # Reseau interne de la boite.*$', '  # Reseau interne de la boite, sans Internet, cree par attach_box.ps1 (docker network create --internal).')
}
if (@(docker network ls --format '{{.Name}}') -notcontains "dev-$Name") {
    docker network create --internal "dev-$Name" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Creation du reseau dev-$Name impossible." }
}
if ((docker network inspect "dev-$Name" --format '{{.Internal}}') -ne 'true') { throw "Le reseau dev-$Name existe mais n est pas interne : supprimez-le, puis relancez." }
Write-Host "OK   reseau dev-$Name (interne)"

Write-Host '3/6 Services partages branches sur le reseau de la boite (coupure de quelques secondes)'
$netFile = Join-Path $shared "networks\$Name.yaml"
$lines = @("# Reseau interne de la boite $Name, sans Internet. Ecrit par attach_box.ps1.", 'services:')
foreach ($s in $Services) { $lines += "  ${s}:", '    networks:', "      p_${Name}:", "        aliases: [$s]" }
$lines += 'networks:', "  p_${Name}:", "    name: dev-$Name", '    external: true'
New-Item -ItemType Directory -Force -Path (Split-Path $netFile) | Out-Null
$oldNet = if (Test-Path $netFile) { Read-Text $netFile } else { $null }
$oldEnv = Read-Text $sharedEnv
Write-Lf $netFile (($lines -join "`n") + "`n")
$files = @((Get-EnvValue $sharedEnv 'COMPOSE_FILE') -split ';' | Where-Object { $_ })
if ($files -notcontains "networks/$Name.yaml") { Write-Lf $sharedEnv (Set-EnvValue $oldEnv 'COMPOSE_FILE' (($files + "networks/$Name.yaml") -join ';')) }
try {
    Invoke-Checked $shared { docker compose config --quiet } 'Configuration refusee par Docker.'
} catch {
    Write-Lf $sharedEnv $oldEnv
    if ($null -eq $oldNet) { Remove-Item $netFile } else { Write-Lf $netFile $oldNet }
    throw "$($_.Exception.Message) Les fichiers partages sont remis comme avant."
}
Invoke-Checked $shared { docker compose up -d --wait --wait-timeout 900 } 'Les services partages ne redemarrent pas. Details : docker compose logs   (depuis le dossier partage)'
Start-SharedHooks $shared
Write-Host "OK   $($Services -join ', ') joignables depuis dev-$Name"

Write-Host '4/6 Comptes limites a la boite'
# Identifiants gardes dans boxes\<boite>.env : une relance reprend les memes.
New-Item -ItemType Directory -Force -Path (Split-Path $credFile) | Out-Null
if (-not (Test-Path $credFile)) { Write-Lf $credFile "# Ecrit par attach_box.ps1 : identifiants de la boite $Name. Ne jamais versionner.`n" }
$hookArgs = @{ Shared = $shared; Name = $Name; CredFile = $credFile }
$boxValues = [ordered]@{ SHARED_DIR = $shared; SHARED_SERVICES = ($Services -join ',') }
$envLines = @()
foreach ($s in $Services) {
    $result = @(Invoke-ServiceHook $shared $s 'attach' $hookArgs) | Where-Object { $_ -is [hashtable] } | Select-Object -Last 1
    if (-not $result) { Write-Host "OK   $($infos[$s].Label) : aucun compte a creer"; continue }
    foreach ($key in $result.Env.Keys) { $boxValues[$key] = $result.Env[$key] }
    $envLines += @($result.Yaml | ForEach-Object { "      $_" })
}

Write-Host '5/6 Boite'
# Scripts de la boite mis a jour (ils savent controler les services partages).
foreach ($script in 'check.ps1', 'agents.ps1', 'configure_vscode.ps1', 'configure_plugins_vscode.ps1') { Copy-Item -Force (Join-Path $shared "lib\box\$script") $Box }
foreach ($file in 'common.ps1', 'check.sh') { Copy-Item -Force (Join-Path $shared "lib\box\$file") (Join-Path $Box 'lib') }

# Services joints sans passer par le proxy de la boite.
$noProxy = (@('localhost', '127.0.0.1', 'dev') + $Services) -join ','
$envLines = @("      NO_PROXY: $noProxy", "      no_proxy: $noProxy") + $envLines
$sharedYaml = Join-Path $Box 'shared.yaml'
$oldYaml = if (Test-Path $sharedYaml) { Read-Text $sharedYaml } else { $null }
$oldBoxEnv = Read-Text $boxEnv
$yamlLines = @("# Acces aux services partages ($shared). Ecrit par attach_box.ps1 ; les secrets sont dans .env.", 'services:', '  dev:', '    environment:') + $envLines
Write-Lf $sharedYaml (($yamlLines -join "`n") + "`n")
$text = $oldBoxEnv
foreach ($key in $boxValues.Keys) { $text = Set-EnvValue $text $key $boxValues[$key] }
$files = @((Get-EnvValue $boxEnv 'COMPOSE_FILE') -split ';' | Where-Object { $_ })
if ($files -notcontains 'shared.yaml') { $text = Set-EnvValue $text 'COMPOSE_FILE' (($files + 'shared.yaml') -join ';') }
Write-Lf $boxEnv $text
Remove-Variable text, oldBoxEnv, boxValues -ErrorAction SilentlyContinue
try {
    Invoke-Checked $Box { docker compose config --quiet } 'Configuration de la boite refusee par Docker.'
} catch {
    if ($null -eq $oldYaml) { Remove-Item $sharedYaml } else { Write-Lf $sharedYaml $oldYaml }
    throw "$($_.Exception.Message) Voir $Box\shared.yaml et .env."
}
Invoke-Checked $Box { docker compose up -d --build } 'La boite ne demarre pas. Corrigez, puis relancez la meme commande.'
Write-Host "OK   boite $Name redemarree avec ses identifiants"

Write-Host '6/6 Cloisonnement'
$failures = 0
foreach ($s in $Services) {
    try {
        $label = Invoke-ServiceHook $shared $s 'verify' $hookArgs
        if ($label) { Write-Host "OK   $label" }
    } catch {
        Write-Host "KO   $($_.Exception.Message)" -ForegroundColor Red
        $failures++
    }
}
& (Join-Path $Box 'check.ps1')
if ($LASTEXITCODE -ne 0) { $failures++ }
if ($failures) { throw "Controle en echec. Arretez la boite : docker compose stop   (depuis $Box)" }

Write-Host ''
Write-Host "Boite $Name reliee : $($Services -join ', ')"
Write-Host "  Variables dans la boite : voir $Box\shared.yaml"
