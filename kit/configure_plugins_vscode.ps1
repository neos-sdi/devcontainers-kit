# Prepare la connexion VS Code a une boite : dossier ouvert et extensions installees DANS la boite.
# Lance par create_box.ps1 et agents.ps1 ; peut etre relance a volonte.
# Ecrit la configuration d'attache de Dev Containers pour l'image <projet>-dev:local.
# A lancer depuis le dossier de la boite ; -Name est facultatif.
param([string]$Name = '')
. "$PSScriptRoot\lib\common.ps1"
$Name = Resolve-ProjectName $Name

$project = Get-ProjectPath $Name
$compose = @((Get-EnvValue (Join-Path $project '.env') 'COMPOSE_FILE') -split ';')

# Extensions gerees par le kit. Claude Code seulement si l'agent est installe dans la boite.
$base = @('ms-dotnettools.csharp', 'angular.ng-template')
$claude = 'anthropic.claude-code'
$managed = $base + $claude
$wanted = $base
if ($compose -contains 'agents/claude-code.yaml') { $wanted += $claude }

$dir = Join-Path (Get-VsCodeUserDir) 'globalStorage\ms-vscode-remote.remote-containers\imageConfigs'
$file = Join-Path $dir "$Name-dev%3alocal.json"

$config = $null
if (Test-Path $file) {
    try { $config = Read-Text $file | ConvertFrom-Json } catch {
        $backup = "$file.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item $file $backup
        Write-Host "Ancien fichier illisible, copie gardee : $backup"
    }
}
if (-not $config) { $config = New-Object psobject }

# Les extensions ajoutees a la main sont gardees.
$extras = @()
if ($config.PSObject.Properties['extensions']) { $extras = @($config.extensions | Where-Object { $managed -notcontains $_ }) }
$extensions = @($wanted + $extras)

# Reglages de la boite (fichier Machine de VS Code dans la boite), les autres sont gardes.
# git.terminalAuthentication = false : Git demande le jeton dans le terminal, pas dans une
# petite fenetre de VS Code facile a manquer (le clone parait alors bloque).
$settings = New-Object psobject
if ($config.PSObject.Properties['settings'] -and $config.settings -is [psobject]) { $settings = $config.settings }
$settings | Add-Member -Force -NotePropertyName 'git.terminalAuthentication' -NotePropertyValue $false

$config | Add-Member -Force -NotePropertyName workspaceFolder -NotePropertyValue '/workspace'
$config | Add-Member -Force -NotePropertyName extensions -NotePropertyValue $extensions
$config | Add-Member -Force -NotePropertyName settings -NotePropertyValue $settings
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Write-Lf $file (($config | ConvertTo-Json -Depth 5) + "`n")

Write-Host "OK   VS Code : a la connexion a $Name-dev-dev-1, ouverture de /workspace et installation dans la boite de :"
foreach ($e in $extensions) { Write-Host "       $e" }
Write-Host '     Git demandera ses jetons dans le terminal (git.terminalAuthentication = false).'
Write-Host '     Fenetre deja connectee a la boite : fermez-la et reconnectez-vous pour en tenir compte.'
