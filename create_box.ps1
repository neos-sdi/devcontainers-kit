# Cree une boite isolee .NET + Node dans un dossier autonome <Path>\<Name>.
# Services partages (SQL Server, Postgres, Keycloak, OpenBao) : create_shared.ps1, puis attach_box.ps1.
# Le dossier contient tout ce qu'il faut pour la faire tourner : compose, Dockerfile, passerelle, .env et scripts.
# A lancer depuis le dossier du kit. Peut etre relance : un dossier deja complet est repris tel quel.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    # Dossier parent de la boite. Par defaut : le dossier courant.
    [string]$Path = (Get-Location).Path,
    # Domaine Git a ouvrir pour cloner a la main : none, github (github.com), ghe (GitHub Enterprise, *.ghe.com),
    # azure (dev.azure.com) ou gitlab (gitlab.com).
    [ValidateSet('none', 'github', 'ghe', 'azure', 'gitlab')][string]$Git = 'none',
    # ghe : mon-entreprise.ghe.com (obligatoire). gitlab : domaine d'un GitLab auto-heberge (defaut gitlab.com).
    [string]$GitHost = '',
    # Ports sur Windows (127.0.0.1), vises par le proxy par nom. 0 : premier port libre a partir de 4200 et 5075.
    # Dans la boite, l application ecoute toujours sur 4200 et 5075.
    [int]$UiPort = 0,
    [int]$ApiPort = 0,
    # Pour vscode\launch.json et tasks.json, a copier dans le depot apres le clone.
    [string]$ApiProject = 'MonProjet.Api',
    [string]$UiFolder = 'mon-ui'
)
. "$PSScriptRoot\kit\lib\common.ps1"
$kit = Join-Path $PSScriptRoot 'kit'

Assert-ProjectName $Name
foreach ($value in $ApiProject, $UiFolder) {
    if ($value -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { throw "Valeur non autorisee : $value" }
}
$GitHost = $GitHost.Trim().ToLowerInvariant()
switch ($Git) {
    'ghe' {
        if (-not $GitHost) { throw '-Git ghe demande -GitHost mon-entreprise.ghe.com.' }
        if ($GitHost -notmatch '\.') { $GitHost = "$GitHost.ghe.com" }
        if ($GitHost -cnotmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?\.ghe\.com$') { throw "-GitHost : mon-entreprise.ghe.com attendu, pas $GitHost." }
    }
    'gitlab' {
        if (-not $GitHost) { $GitHost = 'gitlab.com' }
        if ($GitHost -cnotmatch '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$') { throw "-GitHost : domaine attendu (gitlab.com ou gitlab.mon-entreprise.fr), pas $GitHost." }
    }
    default { if ($GitHost) { throw '-GitHost ne sert qu avec -Git ghe ou -Git gitlab.' } }
}
$Path = [IO.Path]::GetFullPath($Path)
$box = Join-Path $Path $Name
$envFile = Join-Path $box '.env'

Write-Host '1/5 Prerequis'
if (-not (Test-Path $Path -PathType Container)) { throw "Le dossier parent n existe pas : $Path" }
Assert-Docker
$resume = (Test-Path $envFile) -and (Test-Path (Join-Path $box '.dev-box'))
if ($resume) {
    Write-Host "Reprise : $box\.env existe, ses reglages sont gardes (-Git, ports et noms ignores)."
} else {
    if (Test-Path $box) { throw "Le dossier $box existe deja : choisissez un autre nom ou un autre -Path." }
    $volumes = @(docker volume ls --format '{{.Name}}')
    foreach ($item in "$Name-code", "$Name-home", "$Name-outside") {
        if ($volumes -contains $item) { throw "Le volume Docker $item existe deja (autre boite du meme nom ?) : choisissez un autre nom." }
    }
    # Reseau dev-<nom> : cree hors compose par attach_box.ps1, il reste apres la suppression d'une boite si on oublie docker network rm.
    if (@(docker network ls --format '{{.Name}}') -contains "dev-$Name") {
        $users = "$(docker network inspect "dev-$Name" --format '{{range .Containers}}{{.Name}} {{end}}')".Trim()
        if ($users) { throw "Le reseau Docker dev-$Name est utilise par : $users. Choisissez un autre nom." }
        throw "Le reseau Docker dev-$Name existe deja, sans conteneur : reste d'une ancienne boite $Name reliee aux services partages. Si cette boite n'existe plus : docker network rm dev-$Name, puis relancez. (Si un dossier partage a encore networks\$Name.yaml, detachez-la d'abord : voir son LISEZMOI.md.)"
    }
    if (@(docker ps -aq --filter "label=com.docker.compose.project=$Name-dev").Count -gt 0) {
        throw "Des conteneurs du projet Docker $Name-dev existent deja : choisissez un autre nom."
    }
    if ($UiPort -eq 0) { $UiPort = Get-FreePort 4200 } else { Assert-PortFree $UiPort }
    if ($ApiPort -eq 0) { $ApiPort = Get-FreePort 5075 } else { Assert-PortFree $ApiPort }
    if ($UiPort -eq $ApiPort) { throw 'UiPort et ApiPort doivent etre differents.' }
    Write-Host "OK   ports $UiPort (interface) et $ApiPort (API)"
}

Write-Host '2/5 Dossier de la boite'
if ($resume) {
    Write-Host "OK   garde ($box)"
} else {
    Copy-Item -Recurse -Path (Join-Path $kit 'templates\app') -Destination $box
    # Scripts pour faire vivre la boite depuis son dossier.
    foreach ($script in 'check.ps1', 'agents.ps1', 'proxy.ps1', 'configure_vscode.ps1', 'configure_plugins_vscode.ps1') {
        Copy-Item (Join-Path $kit $script) $box
    }
    New-Item -ItemType Directory -Path (Join-Path $box 'lib') | Out-Null
    foreach ($file in 'common.ps1', 'check.sh') { Copy-Item (Join-Path $kit "lib\$file") (Join-Path $box 'lib') }

    $text = (Read-Text (Join-Path $box '.env.example')).
        Replace('__PROJECT__', $Name).
        Replace('__UI_PORT__', "$UiPort").
        Replace('__API_PORT__', "$ApiPort")
    $text = $text -replace '(?m)^# Modele.*\r?\n', "# Genere par create_box.ps1. Ne jamais versionner ce fichier.`n"
    Remove-Item (Join-Path $box '.env.example')

    $domains = Join-Path $box 'gateway\allowed-domains.txt'
    $list = Read-Text $domains
    if ($Git -eq 'github') { $list = $list -replace '(?m)^#(github\.com|api\.github\.com)(\r?)$', '$1$2' }
    if ($Git -eq 'azure') { $list = $list -replace '(?m)^#(dev\.azure\.com)(\r?)$', '$1$2' }
    if ($Git -eq 'ghe') {
        # Meme domaine que Copilot sur GitHub Enterprise : GITHUB_HOST le reprend pour agents.ps1.
        $list = $list -replace '(?m)^#\.mon-entreprise\.ghe\.com(\r?)$', ".$GitHost`$1"
        $text = Set-EnvValue $text 'GITHUB_HOST' $GitHost
    }
    if ($Git -eq 'gitlab') { $list = $list -replace '(?m)^#gitlab\.com(\r?)$', "$GitHost`$1" }
    $opened = @{ none = $null; github = 'github.com'; ghe = ".$GitHost"; azure = 'dev.azure.com'; gitlab = $GitHost }[$Git]
    if ($opened -and @($list -split "`r?`n" | ForEach-Object { $_.Trim() }) -notcontains $opened) {
        throw "Domaine $opened non ouvert : gateway\allowed-domains.txt du modele inattendu."
    }
    Write-Lf $domains $list

    foreach ($file in 'vscode\launch.json', 'vscode\tasks.json') {
        $p = Join-Path $box $file
        Write-Lf $p ((Read-Text $p).
            Replace('__API_FOLDER__', $ApiProject).
            Replace('__API_PROJECT__', $ApiProject).
            Replace('__UI_FOLDER__', $UiFolder))
    }

    Write-Lf (Join-Path $box '.gitignore') "# Secrets de la boite : jamais dans Git.`n.env`n*.env`n"
    Write-Lf (Join-Path $box 'LISEZMOI.md') @"
# Boite $Name

Boite isolee .NET + Node, creee par create_box.ps1. Tout se lance depuis ce dossier, dans PowerShell.

| Action | Commande |
|---|---|
| Demarrer | ``docker compose up -d`` |
| Arreter | ``docker compose stop`` |
| Terminal dans la boite | ``docker compose exec dev bash`` |
| Controler l'isolation | ``powershell -ExecutionPolicy Bypass -File check.ps1`` |
| Agents de code | ``powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents claude`` (ou copilot, both, none) |
| Regler VS Code (une fois par poste) | ``powershell -ExecutionPolicy Bypass -File configure_vscode.ps1`` |
| Adresses par nom (a relancer si besoin) | ``powershell -ExecutionPolicy Bypass -File proxy.ps1`` |
| Supprimer la boite | ``proxy.ps1 -Remove``, ``docker compose down --volumes --rmi local``, puis supprimer ce dossier. Si elle etait reliee aux services partages : d'abord la detacher (LISEZMOI.md du dossier partage), et apres le down : ``docker network rm dev-$Name`` |

- Dans la boite, l'application ecoute toujours sur 4200 (Angular) et 5075 (API), avec ``--host 0.0.0.0`` / ``--urls http://0.0.0.0:5075``.
- Sur Windows : http://$Name.localhost (interface) et http://api.$Name.localhost (API). En secours : UI_PORT et API_PORT du ``.env``.
- VS Code : Dev Containers: Attach to Running Container > $Name-dev-dev-1.
- Sites ouverts a la boite : ``gateway\allowed-domains.txt``, puis ``docker compose up -d --build``.
- ``.env`` contient des secrets : ne le versionnez pas.
- Supprimer la boite efface le code non pousse (volume $Name-code).
"@
    Write-Lf (Join-Path $box '.dev-box') "Boite autonome creee par create_box.ps1. Ne pas supprimer.`n"
    # .env en dernier : sa presence signifie que le dossier est complet.
    $exposed = @(Get-GitExposedFiles (Get-GitRoot $box) @($envFile))
    if ($exposed.Count) { throw "Le depot Git qui contient $box n ignorerait pas .env : rien n est ecrit. Choisissez un autre -Path." }
    Write-Lf $envFile $text
    Write-Host "OK   $box"
}

Write-Host '3/5 Boite et passerelle (plusieurs minutes la premiere fois)'
Invoke-Checked $box { docker compose up -d --build } 'La boite ne demarre pas. Corrigez, puis relancez la meme commande.'
$named = Register-BoxProxy $Name ([int](Get-EnvValue $envFile 'UI_PORT')) ([int](Get-EnvValue $envFile 'API_PORT'))
if ($named) { Write-Host "OK   http://$Name.localhost et http://api.$Name.localhost" }

Write-Host '4/5 Controle de l isolation'
& (Join-Path $box 'check.ps1')
if ($LASTEXITCODE -ne 0) { throw "Controle en echec : ne mettez ni code ni jeton dans la boite. Arretez-la : docker compose stop   (depuis $box)" }

Write-Host '5/5 VS Code'
& (Join-Path $box 'configure_plugins_vscode.ps1')
$ui = Get-EnvValue $envFile 'UI_PORT'
$api = Get-EnvValue $envFile 'API_PORT'
Write-Host ''
if ($named) {
    Write-Host "Boite prete : $box   (interface http://$Name.localhost, API http://api.$Name.localhost ; ou ports $ui et $api)"
} else {
    Write-Host "Boite prete : $box   (interface http://localhost:$ui, API http://localhost:$api)"
}
Write-Host "  Dans la boite : ng serve --host 0.0.0.0 --port 4200   et   dotnet run --urls http://0.0.0.0:5075"
Write-Host "  Mode d emploi : $box\LISEZMOI.md"
Write-Host "  VS Code       : Dev Containers: Attach to Running Container > $Name-dev-dev-1   (une fois par poste avant : configure_vscode.ps1)"
Write-Host "  Agents        : agents.ps1 -Agents claude   (depuis $box)"
