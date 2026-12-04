[← Retour au README](../README.md)

# Gérer les secrets de l'application

En dev, une API .NET lit ses secrets (clés d'API, mots de passe de services, identifiants d'application) dans les **user-secrets**, un fichier JSON rangé en dehors du dépôt :

| | Emplacement |
|---|---|
| Windows (Visual Studio) | `%APPDATA%\Microsoft\UserSecrets\<UserSecretsId>\secrets.json` |
| Boîte | `/home/dev/.microsoft/usersecrets/<UserSecretsId>/secrets.json` |

`<UserSecretsId>` est dans le `.csproj` de l'API (balise `<UserSecretsId>`). Le `.csproj` est versionné, donc l'identifiant est le même sur Windows et dans la boîte. Dans la boîte, le fichier est dans le volume `<boîte>-home` : il reste après un redémarrage ou une reconstruction, et il n'est jamais commité.

## Recopier les secrets de Visual Studio

Si les secrets existent déjà sur Windows, envoyez-les d'un coup dans la boîte. Dans PowerShell sur Windows, depuis `C:\dev\monprojet` :

```powershell
$OutputEncoding = New-Object Text.UTF8Encoding($false)
$id = '<UserSecretsId>'
$api = '/workspace/<depot>/<ProjetApi>'
Get-Content "$env:APPDATA\Microsoft\UserSecrets\$id\secrets.json" -Raw | docker compose exec -T dev bash -c "cd '$api' && dotnet user-secrets set"
```

Message attendu : `Successfully saved N secrets to the secret store.`

- La première ligne garde les caractères accentués intacts. Sans elle, Windows PowerShell les remplace par des `?`.
- Le JSON passe par l'entrée standard : il n'apparaît dans aucune ligne de commande et ne laisse aucun fichier temporaire dans la boîte.
- Les clés imbriquées sont aplaties (`"A": { "B": "x" }` devient `A:B`). Les clés déjà présentes dans la boîte sont remplacées, les autres sont gardées.

## Ajouter un secret à la main

Dans un terminal de la boîte :

```bash
cd /workspace/<depot>/<ProjetApi>
dotnet user-secrets init        # seulement si le .csproj n'a pas encore de UserSecretsId
read -rs v && dotnet user-secrets set "MaSection:MaCle" "$v"; unset v
```

`read -rs` attend la valeur sans l'afficher : collez-la, puis Entrée. Ne tapez jamais `dotnet user-secrets set "X" "valeur"` en clair, car la valeur resterait dans `~/.bash_history`.

## Vérifier, modifier, supprimer

| Action | Commande, depuis le dossier du projet API |
|---|---|
| Lister les clés, sans les valeurs | `dotnet user-secrets list \| cut -d= -f1` |
| Remplacer une valeur | la même commande `read -rs ...` que pour l'ajout |
| Supprimer une clé | `dotnet user-secrets remove "MaSection:MaCle"` |
| Tout supprimer | `dotnet user-secrets clear` |

Les user-secrets ne sont lus que si `ASPNETCORE_ENVIRONMENT=Development`. C'est le cas avec `dotnet run`, avec le profil `http` du `launchSettings.json` standard et avec la configuration F5 du kit. Dans le code, rien ne change : `builder.Configuration["MaSection:MaCle"]`.

## Ce qu'il faut savoir

- **Les agents de la boîte peuvent lire ces secrets.** La passerelle les empêche de les envoyer ailleurs que vers les domaines ouverts, mais ne les leur cache pas. N'utilisez que des secrets **de dev**, aux droits limités et à durée courte, jamais ceux de production. Si l'un d'eux fuit, révoquez-le.
- **Les accès aux services partagés sont déjà fournis.** Une boîte reliée par `attach_box.ps1` reçoit ses chaînes de connexion et ses identifiants (SQL, Postgres, Keycloak, OpenBao, SonarQube) en variables d'environnement. Elles passent avant les user-secrets : inutile de les y mettre.
- **Un secret qui sert à appeler un service externe** (Key Vault, Graph, une API) ne suffit pas : ouvrez aussi le domaine du service (voir [« Ouvrir un site à la boîte »](reseau.md#ouvrir-un-site-à-la-boîte)).
- **Pas de secret dans le front Angular.** Tout ce qui est dans le bundle est visible dans le navigateur. Faites passer l'appel par l'API.
- **Les autres jetons** ont leur place ailleurs : jeton Git, voir [« Cloner le dépôt »](boites.md#cloner-le-dépôt) ; jeton de flux de paquets, voir [« Utiliser un flux de paquets privé »](reseau.md#utiliser-un-flux-de-paquets-privé) ; jeton Copilot, dans le `.env` de la boîte via `agents.ps1`.
