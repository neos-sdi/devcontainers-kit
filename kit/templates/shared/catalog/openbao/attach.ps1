# OpenBao : policy box-<boite> limitee a secret/<boite>/* et jeton periodique.
param([string]$Shared, [string]$Name, [string]$CredFile)

$policy = @"
path "secret/data/$Name/*" { capabilities = ["create", "read", "update", "patch", "delete", "list"] }
path "secret/metadata/$Name/*" { capabilities = ["read", "list", "delete"] }
path "secret/metadata/$Name" { capabilities = ["list"] }
"@
# Jeton periodique : valable tant qu'il est renouvele au moins tous les 32 jours (relancer attach_box.ps1 sinon).
$old = Get-EnvValue $CredFile 'BAO_TOKEN'
$out = Invoke-BaoRoot $Shared @"
cat > /tmp/policy.hcl <<'POLICY'
$policy
POLICY
bao policy write box-$Name /tmp/policy.hcl >/dev/null || exit 3
rm -f /tmp/policy.hcl
bao token create -orphan -policy=box-$Name -period=768h -display-name=box-$Name -field=token || exit 4
$(if ($old) { "bao token revoke '$old' >/dev/null 2>&1 || true" })
"@ 'Creation du jeton OpenBao en echec. Corrigez, puis relancez.'
$token = "$(@($out | Where-Object { "$_".Trim() })[0])".Trim()
if ($token -cnotmatch '^[A-Za-z0-9._-]{20,}$') { throw 'Jeton OpenBao illisible.' }
Write-Lf $CredFile (Set-EnvValue (Read-Text $CredFile) 'BAO_TOKEN' "'$token'")
Write-Host "OK   OpenBao : policy box-$Name (secret/$Name/*), jeton periodique"
return @{
    Env  = [ordered]@{ BAO_TOKEN = "'$token'" }
    Yaml = @('BAO_ADDR: http://openbao:8200', 'BAO_TOKEN: ${BAO_TOKEN}')
}
