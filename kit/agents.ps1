# Installe ou retire les agents de code d'une boite : Claude Code, GitHub Copilot CLI, les deux ou aucun.
# A lancer depuis le dossier de la boite, qui doit tourner (create_box.ps1). Peut etre relance a volonte.
param(
    # Facultatif : le nom vient du .env de la boite.
    [string]$Name = '',
    [Parameter(Mandatory = $true)][ValidateSet('claude', 'copilot', 'both', 'none')][string]$Agents
)
. "$PSScriptRoot\lib\common.ps1"
$Name = Resolve-ProjectName $Name

$claudeFile = 'agents/claude-code.yaml'
$copilotFile = 'agents/github-copilot.yaml'

$project = Get-ProjectPath $Name
$envFile = Join-Path $project '.env'
$domainsFile = Join-Path $project 'gateway\allowed-domains.txt'
$withClaude = @('claude', 'both') -contains $Agents
$withCopilot = @('copilot', 'both') -contains $Agents

Assert-Docker
if (@(docker ps --format '{{.Names}}') -notcontains "$Name-dev-dev-1") {
    throw "La boite ne tourne pas. Demarrez-la : docker compose up -d   (depuis $Name)"
}

# Active ou desactive les domaines d'une section ; les commentaires libres ne sont pas touches.
function Set-Section([string]$Text, [string]$Title, [bool]$Active) {
    $inside = $false
    $found = $false
    $lines = foreach ($line in ($Text -split "`r?`n")) {
        if ($line -cmatch '^# =====') {
            $inside = $line.StartsWith("# ===== $Title", [StringComparison]::Ordinal)
            if ($inside) { $found = $true }
        } elseif ($inside -and $line -cmatch '^#?\s*(\.?[a-z0-9-]+(\.[a-z0-9-]+)+)\s*$') {
            if ($Active) { $line = $Matches[1] } else { $line = '#' + $Matches[1] }
        }
        $line
    }
    if (-not $found) { throw "Section absente de allowed-domains.txt : $Title" }
    return ($lines -join "`n")
}

Write-Host '1/5 Controle de la boite avant tout changement'
& "$PSScriptRoot\check.ps1" -Name $Name
if ($LASTEXITCODE -ne 0) { throw 'Controle en echec : aucun agent n a ete change.' }

Write-Host '2/5 Reglages'
$oldEnv = Read-Text $envFile
$oldDomains = Read-Text $domainsFile
$newEnv = $oldEnv
$newDomains = $oldDomains
$gitHubHost = Get-EnvValue $envFile 'GITHUB_HOST'
if ($gitHubHost -cnotmatch '^(github\.com|[a-z0-9]([a-z0-9-]*[a-z0-9])?\.ghe\.com)$') { throw 'GITHUB_HOST dans .env : github.com ou mon-entreprise.ghe.com.' }

$current = @((Get-EnvValue $envFile 'COMPOSE_FILE') -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($current.Count -eq 0 -or $current[0] -ne 'compose.yaml') { throw 'COMPOSE_FILE doit commencer par compose.yaml dans .env.' }

# Jeton Copilot : saisi ici s'il manque, il n'apparait ni a l'ecran ni dans l'historique.
if ($withCopilot -and -not (Get-EnvValue $envFile 'COPILOT_GITHUB_TOKEN')) {
    Write-Host 'Jeton Copilot : fine-grained, proprietaire = votre compte, seule permission "Copilot Requests".'
    $token = (New-Object Net.NetworkCredential('', (Read-Host 'Jeton (github_pat_...)' -AsSecureString))).Password.Trim()
    if ($token -cnotmatch '^github_pat_[A-Za-z0-9_]+$') { throw 'Jeton refuse : il doit commencer par github_pat_. Rien n a ete change.' }
    $newEnv = Set-EnvValue $newEnv 'COPILOT_GITHUB_TOKEN' "'$token'"
    Remove-Variable token
}

# Fichiers Compose : les outils ajoutes a la main sont conserves.
$managed = @($claudeFile, $copilotFile)
$files = @('compose.yaml')
if ($withCopilot) { $files += $copilotFile }
if ($withClaude) { $files += $claudeFile }
$files += @($current | Select-Object -Skip 1 | Where-Object { $managed -notcontains $_ })
$newEnv = Set-EnvValue $newEnv 'COMPOSE_FILE' ($files -join ';')

# Domaines : GITHUB.COM et GHE peuvent aussi servir a Git, ils ne sont jamais retires.
$newDomains = Set-Section $newDomains 'CLAUDE CODE' $withClaude
if ($gitHubHost -eq 'github.com') {
    if ($withCopilot) { $newDomains = Set-Section $newDomains 'GITHUB.COM' $true }
    $newDomains = Set-Section $newDomains 'GITHUB COPILOT avec GitHub.com' $withCopilot
} elseif ($withCopilot) {
    $ghe = ".$gitHubHost"
    if (@($newDomains -split "`r?`n" | ForEach-Object { $_.Trim() }) -notcontains $ghe) {
        $newDomains = $newDomains -replace '(?m)^#\.mon-entreprise\.ghe\.com\s*$', $ghe
    }
    if (@($newDomains -split "`r?`n" | ForEach-Object { $_.Trim() }) -notcontains $ghe) {
        throw "Le domaine $ghe est absent de gateway\allowed-domains.txt. Rien n a ete change."
    }
}

Write-Lf $envFile $newEnv
Write-Lf $domainsFile $newDomains
try {
    Invoke-Checked $project { docker compose config --quiet } 'Configuration refusee par Docker.'
} catch {
    Write-Lf $envFile $oldEnv
    Write-Lf $domainsFile $oldDomains
    throw "$($_.Exception.Message) Les anciens reglages sont remis."
}
Remove-Variable oldEnv, newEnv

Write-Host '3/5 Reconstruction (la boite est recreee : code et connexions gardes, programmes en cours arretes)'
Invoke-Checked $project { docker compose up -d --build } 'La reconstruction a echoue. Corrigez, puis relancez la meme commande.'

Write-Host '4/5 Presence des agents'
Push-Location $project
try {
    foreach ($agent in @(@('claude', $withClaude), @('copilot', $withCopilot))) {
        $path = docker compose exec -T dev bash -c "command -v $($agent[0]) || true"
        if ($LASTEXITCODE -ne 0) { throw 'La boite ne repond pas.' }
        if ([bool]$path -ne $agent[1]) { throw "Etat inattendu pour $($agent[0])." }
        if ($agent[1]) {
            $version = docker compose exec -T dev $agent[0] --version
            if ($LASTEXITCODE -ne 0) { throw "$($agent[0]) ne demarre pas." }
            Write-Host "OK   $($agent[0]) : $(@($version)[0])"
        } else {
            Write-Host "OK   $($agent[0]) : absent"
        }
    }
} finally {
    Pop-Location
}

Write-Host '5/5 Controle de l isolation'
& "$PSScriptRoot\check.ps1" -Name $Name
if ($LASTEXITCODE -ne 0) { throw "Controle en echec. Arretez la boite : docker compose stop   (depuis $Name)" }

& "$PSScriptRoot\configure_plugins_vscode.ps1" -Name $Name
if (-not $withCopilot -and (Get-EnvValue $envFile 'COPILOT_GITHUB_TOKEN')) {
    Write-Host 'Copilot est absent mais son jeton reste dans .env : revoquez-le s il ne sert plus.'
}
Write-Host ''
if ($withClaude) { Write-Host 'Claude  : dans VS Code (extension Claude Code installee dans la boite) ou dans un terminal : claude. Connexion la premiere fois.' }
if ($withCopilot) { Write-Host 'Copilot : dans un terminal de la boite : copilot. Le jeton vient de .env.' }
if (-not $withClaude) { Write-Host 'Si Claude a deja servi, sa connexion reste dans le volume home.' }
