# Le jeton de la boite ecrit sous secret/<boite>/, rien d'autre.
param([string]$Shared, [string]$Name, [string]$CredFile)

$token = Get-EnvValue $CredFile 'BAO_TOKEN'
Invoke-InService $Shared 'openbao' 'sh' @"
export BAO_TOKEN='$token'
bao kv put -mount=secret $Name/kit-controle ok=1 >/dev/null 2>&1 || exit 3
bao kv metadata delete -mount=secret $Name/kit-controle >/dev/null 2>&1 || exit 4
bao kv get -mount=secret autre-boite-kit/controle 2>&1 | grep -q 'permission denied' || exit 5
bao secrets list >/dev/null 2>&1 && exit 6
exit 0
"@ | Out-Null
if ($LASTEXITCODE -ne 0) { throw "OpenBao : controle du jeton (code $LASTEXITCODE)" }
return "OpenBao : le jeton n ouvre que secret/$Name/*"
