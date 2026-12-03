# Cree un dossier autonome <Path>\<Name> de services partages entre boites, choisis dans le catalogue
# du kit (kit\templates\shared\catalog : SQL Server, Postgres, Keycloak, OpenBao, SonarQube...).
# Les boites s'y relient ensuite avec attach_box.ps1, copie dans ce dossier.
# A lancer depuis le dossier du kit. Peut etre relance : secrets et donnees gardes ; -Add ajoute des services.
param(
    # Nom du dossier et prefixe des noms Docker (projet Compose, volumes, reseau d'administration).
    [string]$Name = 'shared',
    # Dossier parent. Par defaut : le dossier courant.
    [string]$Path = (Get-Location).Path,
    # Services du catalogue, ou all. Sans -Services ni -Add : le catalogue est affiche et le choix demande.
    [string[]]$Services = @(),
    # Services a ajouter a un dossier existant (meme effet que -Services lors d'une relance).
    [string[]]$Add = @(),
    # Ports d'administration sur Windows (127.0.0.1), par service : sql=14333,keycloak=18080. Par defaut : premier port libre.
    [string[]]$Ports = @()
)
. "$PSScriptRoot\kit\lib\common.ps1"
. "$PSScriptRoot\kit\templates\shared\lib\shared.ps1"
$kit = Join-Path $PSScriptRoot 'kit'
$template = Join-Path $kit 'templates\shared'
$catalogDir = Join-Path $template 'catalog'

# Accepte aussi bien -Services a,b que -Services "a,b" (powershell -File ne decoupe pas les listes).
function Split-List([string[]]$Values) { return @($Values | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ }) }

Assert-ProjectName $Name
$Path = [IO.Path]::GetFullPath($Path)
$dir = Join-Path $Path $Name
$envFile = Join-Path $dir '.env'
$catalog = Get-ServiceCatalog $catalogDir
$byName = @{}
foreach ($c in $catalog) { $byName[$c.Name] = $c }

Write-Host '1/5 Prerequis'
if (-not (Test-Path $Path -PathType Container)) { throw "Le dossier parent n existe pas : $Path" }
$resume = (Test-Path $envFile) -and (Test-Path (Join-Path $dir '.dev-shared'))
if (-not $resume -and (Test-Path $dir)) { throw "Le dossier $dir existe deja : choisissez un autre -Name ou -Path." }
$current = @()
if ($resume) {
    $Name = Get-EnvValue $envFile 'SHARED_NAME'
    $current = Get-SharedServices $dir
}
$wanted = Split-List ($Services + $Add)
if ($wanted -contains 'all') { $wanted = @($catalog | ForEach-Object { $_.Name }) }
if (-not $resume -and $wanted.Count -eq 0) {
    Write-Host 'Services disponibles :'
    for ($i = 0; $i -lt $catalog.Count; $i++) { Write-Host ('  {0}. {1,-10} {2}' -f ($i + 1), $catalog[$i].Name, $catalog[$i].Description) }
    $answer = Read-Host 'Numeros ou noms, separes par des virgules (Entree : tous)'
    $wanted = @(Split-List @($answer) | ForEach-Object {
            if ($_ -match '^\d+$') {
                if ([int]$_ -lt 1 -or [int]$_ -gt $catalog.Count) { throw "Numero hors liste : $_" }
                $catalog[[int]$_ - 1].Name
            } else { $_ }
        })
    if ($wanted.Count -eq 0) { $wanted = @($catalog | ForEach-Object { $_.Name }) }
}
foreach ($s in $wanted) { if (-not $byName.ContainsKey($s)) { throw "Service absent du catalogue : $s. Disponibles : $(($catalog | ForEach-Object { $_.Name }) -join ', ')." } }
# Dependances (Requires), ajoutees d'office.
$queue = [Collections.Generic.Queue[string]]::new()
foreach ($s in $wanted) { $queue.Enqueue($s) }
$chosen = @{}
foreach ($s in $current) { $chosen[$s] = $true }
while ($queue.Count) {
    $s = $queue.Dequeue()
    if ($chosen[$s] -and $current -contains $s) { continue }
    $chosen[$s] = $true
    foreach ($r in $byName[$s].Requires) {
        if (-not $byName.ContainsKey($r)) { throw "Service $s : dependance $r absente du catalogue." }
        if (-not $chosen[$r]) { $queue.Enqueue($r) }
    }
}
$all = @($catalog | Where-Object { $chosen[$_.Name] } | ForEach-Object { $_.Name })
# Un service actif retire du catalogue du kit reste gere tel qu'il est dans le dossier.
$all += @($current | Where-Object { $all -notcontains $_ })
$new = @($all | Where-Object { $current -notcontains $_ })
if ($resume) { Write-Host "Reprise : $dir\.env existe, ses secrets et ports sont gardes." }
if ($resume -and $new.Count -eq 0) { Write-Host 'Aucun service a ajouter : redemarrage et controles seulement.' }

Assert-Docker
$taken = @(docker volume ls --format '{{.Name}}')
foreach ($s in $new) { if ($taken -contains "$Name-$s-data") { throw "Le volume $Name-$s-data existe deja dans Docker : choisissez un autre -Name." } }
if (-not $resume) {
    if (@(docker network ls --format '{{.Name}}') -contains "$Name-admin") { throw "Le reseau $Name-admin existe deja dans Docker : choisissez un autre -Name." }
    if (@(docker ps -aq --filter "label=com.docker.compose.project=$Name").Count -gt 0) { throw "Des conteneurs du projet Docker $Name existent deja : choisissez un autre -Name." }
}
$portWanted = @{}
foreach ($p in (Split-List $Ports)) {
    if ($p -notmatch '^([a-z][a-z0-9-]*)=(\d{4,5})$') { throw "-Ports : service=port attendu, pas $p." }
    if ($all -notcontains $Matches[1]) { throw "-Ports : $($Matches[1]) n est pas dans les services choisis." }
    $portWanted[$Matches[1]] = [int]$Matches[2]
}
$portOf = @{}
foreach ($s in $new) {
    $info = $byName[$s]
    if (-not $info.Port) { continue }
    if ($portWanted[$s]) { Assert-PortFree $portWanted[$s]; $portOf[$s] = $portWanted[$s] } else {
        $from = [int]$info.Port.From
        do {
            $port = Get-FreePort $from
            $from = $port + 1
        } while ($portOf.Values -contains $port)
        $portOf[$s] = $port
    }
    foreach ($o in $portOf.Keys) { if ($o -ne $s -and $portOf[$o] -eq $portOf[$s]) { throw "Port $($portOf[$s]) demande deux fois." } }
}
Write-Host "OK   services : $($all -join ', ')$(if ($new.Count -and $resume) { "   (ajout : $($new -join ', '))" })"

Write-Host '2/5 Dossier'
if (-not $resume) {
    New-Item -ItemType Directory -Path $dir | Out-Null
    Copy-Item (Join-Path $template 'compose.yaml') $dir
    New-Item -ItemType Directory -Path (Join-Path $dir 'networks'), (Join-Path $dir 'boxes'), (Join-Path $dir 'services') | Out-Null
    Write-Lf (Join-Path $dir '.gitignore') "# Secrets : jamais dans Git.`n.env`n*.env`n"
    Write-Lf (Join-Path $dir '.dev-shared') "Services partages crees par create_shared.ps1. Ne pas supprimer.`n"
}
# Dossier de chaque service : compose.yaml seulement s'il manque (vos modifications sont gardees), le reste rafraichi.
foreach ($s in $all) {
    $source = Join-Path $catalogDir $s
    if (-not (Test-Path $source)) { continue }
    $target = Join-Path $dir "services\$s"
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach ($file in Get-ChildItem -File -Path $source) {
        $to = Join-Path $target $file.Name
        if ($file.Name -ne 'compose.yaml' -or -not (Test-Path $to)) { Copy-Item -Force $file.FullName $to }
    }
}
# Scripts : toujours rafraichis depuis le kit.
New-Item -ItemType Directory -Force -Path (Join-Path $dir 'lib\box') | Out-Null
Copy-Item -Force (Join-Path $template 'attach_box.ps1'), (Join-Path $template 'unseal.ps1') $dir
Copy-Item -Force (Join-Path $kit 'lib\common.ps1'), (Join-Path $template 'lib\shared.ps1') (Join-Path $dir 'lib')
# Scripts des boites, mis a jour dans chaque boite par attach_box.ps1.
foreach ($f in 'check.ps1', 'agents.ps1', 'configure_vscode.ps1', 'configure_plugins_vscode.ps1', 'lib\common.ps1', 'lib\check.sh') {
    Copy-Item -Force (Join-Path $kit $f) (Join-Path $dir 'lib\box')
}
$infos = @($all | ForEach-Object { Get-ServiceInfo (Join-Path $dir 'services') $_ })

if ($resume) { $text = Read-Text $envFile } else {
    $text = "# Genere par create_shared.ps1 : secrets d'administration. Ne jamais versionner ce fichier.`nCOMPOSE_PATH_SEPARATOR=;`nSHARED_NAME=$Name`n"
}
foreach ($info in $infos) {
    if ($portOf[$info.Name]) { $text = Set-EnvValue $text $info.Port.Key "$($portOf[$info.Name])" }
    # Secrets : generes s'ils manquent, jamais remplaces.
    foreach ($key in $info.Secrets) {
        if ($text -notmatch "(?m)^$key=.") { $text = Set-EnvValue $text $key "'$(New-Secret)'" }
    }
}
# Reseaux des boites deja reliees : gardes.
$networks = @()
if ($resume) { $networks = @((Get-EnvValue $envFile 'COMPOSE_FILE') -split ';' | Where-Object { $_ -like 'networks/*' }) }
$text = Set-EnvValue $text 'SERVICES' ($all -join ',')
$text = Set-EnvValue $text 'COMPOSE_FILE' ((@('compose.yaml') + @($all | ForEach-Object { "services/$_/compose.yaml" }) + $networks) -join ';')
$exposed = @(Get-GitExposedFiles (Get-GitRoot $dir) @($envFile))
if ($exposed.Count) { throw "Le depot Git qui contient $dir n ignorerait pas .env : rien n est ecrit. Choisissez un autre -Path." }
Write-Lf $envFile $text
Remove-Variable text
Write-Host "OK   $dir"

Write-Host '3/5 Demarrage (premiere fois : telechargement des images, plusieurs minutes)'
Invoke-Checked $dir { docker compose config --quiet } 'Configuration refusee par Docker.'
Invoke-Checked $dir { docker compose up -d --wait --wait-timeout 900 } "Les services ne demarrent pas. Details : docker compose logs   (depuis $dir). Puis relancez."
Start-SharedHooks $dir
Write-Host 'OK   demarres'

Write-Host '4/5 Initialisation'
$initialized = 0
foreach ($info in $infos) {
    if (Test-Path (Join-Path $dir "services\$($info.Name)\init.ps1")) {
        Invoke-ServiceHook $dir $info.Name 'init' @{ Dir = $dir } | Out-Null
        $initialized++
    }
}
if (-not $initialized) { Write-Host 'OK   rien a faire' }

Write-Host '5/5 Controles'
Push-Location $dir
try {
    foreach ($info in $infos | Where-Object { $_.Port }) {
        $bindings = @(docker compose port $info.Name $info.Port.Inner)
        if ($LASTEXITCODE -ne 0 -or $bindings.Count -eq 0) { throw "Port de $($info.Name) introuvable." }
        foreach ($b in $bindings) { if ($b -notmatch '^127\.0\.0\.1:') { throw "Port de $($info.Name) ouvert au-dela de ce poste : $b. Arretez : docker compose stop   (depuis $dir)" } }
    }
    # Aucun service ne doit publier de port hors de 127.0.0.1, meme ceux sans port declare.
    foreach ($line in @(docker compose ps --format '{{.Name}} {{.Ports}}')) {
        if ($line -match '(^|[ ,])(0\.0\.0\.0|\[::\]|:::)') { throw "Port ouvert au-dela de ce poste : $line" }
    }
} finally {
    Pop-Location
}
Write-Host 'OK   ports limites a 127.0.0.1'

$readme = @("# Services partages $Name", '', 'Crees par create_shared.ps1. Tout se lance depuis ce dossier, dans PowerShell.', '',
    '| Service | Depuis Windows | Depuis une boite reliee | Administration |', '|---|---|---|---|')
foreach ($info in $infos) {
    $port = if ($info.Port) { Get-EnvValue $envFile $info.Port.Key } else { '' }
    $windows = if ($info.Windows) { '`' + $info.Windows.Replace('{port}', $port) + '`' } else { '' }
    $fromBox = if ($info.Box -and $info.FromBox) { '`' + $info.FromBox + '`' } elseif ($info.Box) { '' } else { 'non (outil d administration)' }
    $readme += "| $($info.Label) | $windows | $fromBox | $($info.Admin) |"
}
$accounts = @($infos | Where-Object { $_.Box -and $_.Accounts } | ForEach-Object { $_.Accounts })
$readme += @"

## Commandes

| Action | Commande |
|---|---|
| Relier une boite | ``powershell -ExecutionPolicy Bypass -File attach_box.ps1 -Box C:\dev\monprojet`` (option ``-Services sql,keycloak``) |
| Redemarrer et desceller OpenBao (apres un redemarrage du PC) | ``powershell -ExecutionPolicy Bypass -File unseal.ps1`` |
| Ajouter un service du catalogue | depuis le dossier du kit : ``powershell -ExecutionPolicy Bypass -File create_shared.ps1 -Name $Name -Path $Path -Add sonarqube`` |
| Arreter | ``docker compose stop`` |
| Journaux | ``docker compose logs <service>`` |

## Ce que fait attach_box.ps1

- cree le reseau interne ``dev-<boite>`` hors des deux compose, et y branche les services choisis ;
- cree des comptes limites a la boite : $($accounts -join ' ; ') ;
- ecrit ``shared.yaml`` et les identifiants dans le ``.env`` de la boite, ajoute les services a ``NO_PROXY``, redemarre la boite et controle le cloisonnement.

Identifiants de chaque boite : ``boxes\<boite>.env``. Une relance reprend les memes (les jetons sont remplaces).

## Detacher ou supprimer une boite (a la main, dans cet ordre)

1. Retirer ``networks/<boite>.yaml`` de COMPOSE_FILE dans ``.env``, supprimer le fichier, puis ``unseal.ps1``.
2. Dans la boite : ``docker compose down --volumes --rmi local``, puis ``docker network rm dev-<boite>``.
3. Supprimer ses comptes ($($accounts -join ' ; ')), puis ``boxes\<boite>.env``.

## A savoir

- ``.env`` et ``boxes\*.env`` contiennent des secrets d'administration : jamais dans Git, jamais dans une boite.
- ``services\<service>\compose.yaml`` peut etre modifie : create_shared.ps1 ne le remplace pas. Les autres fichiers de ``services\`` sont rafraichis depuis le kit.
"@ -split "`n"
foreach ($info in $infos) { foreach ($note in $info.Notes) { $readme += "- $note" } }
Write-Lf (Join-Path $dir 'LISEZMOI.md') (($readme -join "`n").TrimEnd() + "`n")

Write-Host ''
Write-Host "Services partages prets : $dir"
Write-Host "  Mode d emploi : $dir\LISEZMOI.md"
Write-Host "  Relier une boite : attach_box.ps1 -Box <dossier de la boite>   (depuis $dir)"
