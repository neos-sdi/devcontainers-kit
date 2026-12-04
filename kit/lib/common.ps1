# Fonctions communes aux scripts du kit (Windows PowerShell 5.1 ou plus recent).
$ErrorActionPreference = 'Stop'
# Dossier racine : celui de la boite (ou du kit, pour create_box.ps1 et create_shared.ps1). Ce fichier est dans <racine>\lib.
$Root = Split-Path -Parent $PSScriptRoot
$OutputEncoding = New-Object System.Text.ASCIIEncoding

function Write-Lf([string]$Path, [string]$Text) {
    # UTF-8 sans BOM, fins de ligne Linux.
    $clean = $Text -replace "`r`n", "`n"
    [IO.File]::WriteAllText($Path, $clean, (New-Object Text.UTF8Encoding($false)))
}

function Read-Text([string]$Path) {
    [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}

function New-Secret([int]$Length = 28) {
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        do {
            $chars = New-Object System.Text.StringBuilder
            $buffer = New-Object byte[] 1
            while ($chars.Length -lt $Length) {
                $rng.GetBytes($buffer)
                # Rejet des valeurs qui biaiseraient le tirage.
                if ($buffer[0] -lt (256 - (256 % $alphabet.Length))) {
                    [void]$chars.Append($alphabet[$buffer[0] % $alphabet.Length])
                }
            }
            $secret = $chars.ToString()
        } until ($secret -cmatch '[A-Z]' -and $secret -cmatch '[a-z]' -and $secret -match '[0-9]')
        return $secret
    } finally {
        $rng.Dispose()
    }
}

function Get-EnvValue([string]$Path, [string]$Key) {
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -cmatch "^$Key=(.*)$") { return $Matches[1].Trim().Trim("'") }
    }
    return ''
}

function Set-EnvValue([string]$Text, [string]$Key, [string]$Value) {
    $found = $false
    $lines = @(foreach ($line in ($Text.TrimEnd() -split "`r?`n")) {
        if ($line -cmatch "^$Key=") { $found = $true; "$Key=$Value" } else { $line }
    })
    if (-not $found) { $lines += "$Key=$Value" }
    return (($lines -join "`n") + "`n")
}

function Assert-Docker {
    $os = docker info --format '{{.OSType}}'
    if ($LASTEXITCODE -ne 0) { throw 'Docker ne repond pas : ouvrez Docker Desktop.' }
    if ($os -ne 'linux') { throw 'Docker Desktop doit etre en mode conteneurs Linux (WSL 2).' }
}

function Get-ReservedPorts {
    # Ports ecoutes sur Windows, ports de tous les conteneurs (meme arretes) et des projets du kit.
    $ports = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.LocalPort })
    $ids = @(docker ps -aq)
    if ($ids.Count -gt 0) {
        $found = docker inspect --format '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{.HostPort}} {{end}}{{end}}' $ids
        $ports += @(($found -join ' ') -split '\s+' | Where-Object { $_ -match '^[0-9]+$' } | ForEach-Object { [int]$_ })
    }
    foreach ($file in @(Get-ChildItem (Join-Path $Root '*\.env') -Force -ErrorAction SilentlyContinue)) {
        foreach ($key in 'SQL_PORT', 'UI_PORT', 'API_PORT') {
            $value = Get-EnvValue $file.FullName $key
            if ($value -match '^[0-9]+$') { $ports += [int]$value }
        }
    }
    return @($ports | Sort-Object -Unique)
}

function Assert-PortFree([int]$Port) {
    if ((Get-ReservedPorts) -contains $Port) { throw "Le port $Port est deja utilise ou reserve sur ce poste." }
}

function Get-FreePort([int]$From) {
    $reserved = Get-ReservedPorts
    for ($port = $From; $port -lt $From + 100; $port++) {
        if ($reserved -notcontains $port) { return $port }
    }
    throw "Aucun port libre entre $From et $($From + 99)."
}

function Assert-ProjectName([string]$Name) {
    if ($Name -cnotmatch '^[a-z][a-z0-9]{1,29}$') {
        throw 'Le nom doit contenir 2 a 30 minuscules ou chiffres et commencer par une lettre.'
    }
}

# Boite (create_box.ps1) : les scripts sont dans le dossier de la boite, a cote de son .env et de .dev-box.
function Test-StandaloneBox {
    return (Test-Path (Join-Path $Root '.dev-box'))
}

# Nom de la boite, lu dans son .env. -Name, s'il est donne, doit correspondre.
function Resolve-ProjectName([string]$Name) {
    if (-not (Test-StandaloneBox)) { throw "A lancer depuis le dossier d une boite creee par create_box.ps1 ($Root n en est pas une)." }
    $own = Get-EnvValue (Join-Path $Root '.env') 'PROJECT'
    if (-not $own) { throw 'PROJECT absent du .env de la boite.' }
    if ($Name -and $Name -cne $own) { throw "Ce dossier est la boite $own, pas $Name." }
    return $own
}

function Get-ProjectPath([string]$Name) {
    Assert-ProjectName $Name
    return $Root
}

# Dossier utilisateur de VS Code. DEVINFRA_VSCODE_USER permet de viser une autre installation
# (VS Code Insiders : %APPDATA%\Code - Insiders\User) ou un dossier d'essai.
function Get-VsCodeUserDir {
    if ($env:DEVINFRA_VSCODE_USER) { return $env:DEVINFRA_VSCODE_USER }
    return (Join-Path $env:APPDATA 'Code\User')
}

# Reglages VS Code requis cote Windows : ceux de templates\app\vscode\settings-windows.json.
function Get-VsCodeRequiredSettings {
    $json = Read-Text (Join-Path $Root 'vscode\settings-windows.json') | ConvertFrom-Json
    $list = @()
    foreach ($p in $json.PSObject.Properties) {
        if ($p.Value -is [bool]) { $text = "$($p.Value)".ToLowerInvariant() } else { $text = '"' + $p.Value + '"' }
        $list += [pscustomobject]@{ Key = $p.Name; Value = $text }
    }
    return $list
}

# Compare un settings.json (JSON avec commentaires) aux reglages requis.
# Seules les cles en debut de ligne sont lues ; une cle commentee (//) compte comme absente.
function Get-VsCodeSettingsIssues([string]$Text) {
    $issues = @()
    foreach ($s in Get-VsCodeRequiredSettings) {
        $pattern = '(?m)^[ \t]*"' + [regex]::Escape($s.Key) + '"\s*:\s*(true|false|"[^"\r\n]*")'
        $found = @([regex]::Matches($Text, $pattern))
        $loose = @([regex]::Matches($Text, '(?m)^(?![ \t]*//).*"' + [regex]::Escape($s.Key) + '"\s*:'))
        if ($loose.Count -gt 1 -or $loose.Count -ne $found.Count) { $state = 'illisible' }
        elseif ($found.Count -eq 0) { $state = 'absent' }
        elseif ($found[0].Groups[1].Value -cne $s.Value) { $state = 'different' }
        else { continue }
        $issues += [pscustomobject]@{ Key = $s.Key; Value = $s.Value; State = $state }
    }
    return $issues
}

# Depot Git qui contient $Path (lui-meme ou un dossier parent), ou '' s'il n'y en a pas.
function Get-GitRoot([string]$Path) {
    for ($dir = [IO.Path]::GetFullPath($Path); $dir; $dir = Split-Path -Parent $dir) {
        if (Test-Path (Join-Path $dir '.git')) { return $dir }
    }
    return ''
}

# Chemins qui doivent rester hors de Git : $Files (chemins complets, existants ou non) qui ne sont pas
# ignores par le depot, ou deja suivis. Liste vide : tout est ignore, ou il n'y a pas de depot.
function Get-GitExposedFiles([string]$GitRoot, [string[]]$Files) {
    if (-not $GitRoot) { return @() }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "$GitRoot est un depot Git et git est introuvable : impossible de verifier que les secrets y sont ignores."
    }
    $exposed = @()
    $rootFull = [IO.Path]::GetFullPath($GitRoot).TrimEnd('\') + '\'
    foreach ($file in $Files) {
        $rel = ([IO.Path]::GetFullPath($file)).Substring($rootFull.Length) -replace '\\', '/'
        # Code 0 : ignore. 1 : non ignore, ou deja suivi (un fichier suivi n'est jamais ignore).
        git -C $GitRoot check-ignore -q -- $rel
        if ($LASTEXITCODE -eq 1) { $exposed += $rel }
        elseif ($LASTEXITCODE -ne 0) { throw "git check-ignore a echoue dans $GitRoot (code $LASTEXITCODE)." }
    }
    return $exposed
}

# Secrets d'une boite ou d'un dossier partage : ils doivent etre ignores s'il est dans un depot Git.
function Get-SecretFiles([string]$Dir) {
    return @(@(Join-Path $Dir '.env') + @(Get-ChildItem (Join-Path $Dir 'boxes\*.env') -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }))
}

function Invoke-Checked([string]$Directory, [scriptblock]$Command, [string]$Failure) {
    Push-Location $Directory
    try {
        & $Command
        if ($LASTEXITCODE -ne 0) { throw $Failure }
    } finally {
        Pop-Location
    }
}

function Send-ToCommand([string]$Text, [scriptblock]$Command) {
    # Sans ceci, PowerShell 5.1 peut ajouter un BOM au debut de l'entree standard.
    $previous = $null
    try {
        $previous = [Console]::InputEncoding
        [Console]::InputEncoding = New-Object Text.UTF8Encoding($false)
    } catch { $previous = $null }
    try {
        $Text | & $Command
    } finally {
        if ($previous) { try { [Console]::InputEncoding = $previous } catch { } }
    }
}

# Proxy par nom, partage par toutes les boites du poste : http://<boite>.localhost (interface) et
# http://api.<boite>.localhost (API), sur 127.0.0.1:80. Il relaie vers les ports Windows de la boite.
# Navigateurs : *.localhost pointe deja vers 127.0.0.1, sans fichier hosts.
$ProxyContainer = 'devkit-proxy'
$ProxyImage = 'caddy:2.11.4-alpine'

function Copy-ToProxy([string]$Text, [string]$Target) {
    $tmp = [IO.Path]::GetTempFileName()
    try {
        Write-Lf $tmp $Text
        docker cp $tmp "${ProxyContainer}:$Target" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Copie vers le proxy impossible ($Target)." }
    } finally {
        Remove-Item $tmp -ErrorAction SilentlyContinue
    }
}

# Configuration commune : les boites sont dans sites/*.caddy ; un nom inconnu recoit une explication.
function Write-ProxyConfig {
    Copy-ToProxy @"
{
	http_port 8080
	auto_https off
}

import /etc/caddy/sites/*.caddy

:8080 {
	respond "Aucune boite publiee sous ce nom. Depuis le dossier de la boite : powershell -ExecutionPolicy Bypass -File proxy.ps1" 404
}
"@ '/etc/caddy/Caddyfile'
}

# Demarre le proxy, ou le cree s'il n'existe pas. $false si le port 80 est pris par autre chose.
function Start-NameProxy {
    $state = "$(docker ps -a --filter "name=^$ProxyContainer$" --format '{{.State}}')"
    if ($state -eq 'running') { return $true }
    if ($state) {
        docker start $ProxyContainer | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Le proxy $ProxyContainer ne demarre pas : docker logs $ProxyContainer" }
        return $true
    }
    if ((Get-ReservedPorts) -contains 80) {
        Write-Host "ATTENTION port 80 deja pris sur ce poste : pas d'adresse par nom, utilisez les ports du .env." -ForegroundColor Yellow
        return $false
    }
    docker create --name $ProxyContainer --restart unless-stopped -p 127.0.0.1:80:8080 `
        --cap-drop ALL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true --memory 128m `
        -v devkit-proxy-sites:/etc/caddy/sites -v devkit-proxy-data:/data $ProxyImage | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Creation du proxy $ProxyContainer impossible." }
    Write-ProxyConfig
    docker start $ProxyContainer | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Le proxy $ProxyContainer ne demarre pas : docker logs $ProxyContainer" }
    return $true
}

function Update-NameProxy {
    # Caddy ecrit son journal sur stderr : sans ceci, PowerShell 5.1 le prendrait pour une erreur.
    $ErrorActionPreference = 'Continue'
    docker exec $ProxyContainer caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile 2>$null
    if ($LASTEXITCODE -ne 0) { throw "Le proxy refuse sa configuration : docker logs $ProxyContainer" }
}

# Publie la boite sous son nom. $false si le proxy n'a pas pu demarrer.
function Register-BoxProxy([string]$Name, [int]$UiPort, [int]$ApiPort) {
    Assert-ProjectName $Name
    if (-not (Start-NameProxy)) { return $false }
    Write-ProxyConfig
    Copy-ToProxy @"
# Boite $Name (proxy.ps1)
http://$Name.localhost {
	reverse_proxy host.docker.internal:$UiPort
}
http://api.$Name.localhost {
	reverse_proxy host.docker.internal:$ApiPort
}
"@ "/etc/caddy/sites/$Name.caddy"
    Update-NameProxy
    return $true
}

function Unregister-BoxProxy([string]$Name) {
    Assert-ProjectName $Name
    if ("$(docker ps --filter "name=^$ProxyContainer$" --format '{{.State}}')" -ne 'running') { return }
    docker exec $ProxyContainer rm -f "/etc/caddy/sites/$Name.caddy"
    Update-NameProxy
}
