[← Retour au README](../README.md)

# Réseau : sites autorisés et isolation

## Ouvrir un site à la boîte

1. Éditez `gateway\allowed-domains.txt` dans le dossier de la boîte. Retirez le `#` devant une ligne, ou ajoutez un domaine. Un point initial (`.exemple.com`) inclut les sous-domaines.
2. Depuis le dossier de la boîte, lancez :

   ```powershell
   docker compose up -d --build gateway
   ```

N'ouvrez que le nécessaire : chaque domaine ouvert est un endroit où un agent peut envoyer des données.

**Trouver le domaine qui manque.** Quand une commande échoue ou reste bloquée (restauration, appel d'API, extension), la passerelle note chaque refus. Depuis le dossier de la boîte :

```powershell
docker compose logs gateway | Select-String DENIED
```

Chaque ligne `TCP_DENIED/403 ... CONNECT domaine:443` donne un domaine refusé. Ouvrez seulement ceux dont vous avez besoin.

## Utiliser un flux de paquets privé

Cas d'un dépôt dont `nuget.config` ou `.npmrc` cite un flux privé, par exemple Azure Artifacts : `https://pkgs.dev.azure.com/<organisation>/...`. Il faut deux choses : ouvrir le domaine, puis donner un jeton à NuGet ou à npm.

### 1. Ouvrir le domaine

Dans `gateway\allowed-domains.txt`, puis `docker compose up -d --build gateway` (voir [« Ouvrir un site à la boîte »](#ouvrir-un-site-à-la-boîte)) :

| Flux | Domaine |
|---|---|
| Azure Artifacts, adresse `pkgs.dev.azure.com` | retirer le `#` devant `pkgs.dev.azure.com` |
| Azure Artifacts, ancienne adresse `<organisation>.pkgs.visualstudio.com` | ajouter `<organisation>.pkgs.visualstudio.com` |
| Autre flux (Nexus, Artifactory…) | remplacer `#paquets.exemple.com` par son domaine |

Si la restauration échoue encore, regardez les refus de la passerelle : un flux peut renvoyer le téléchargement vers un domaine de stockage. N'ouvrez pas `.blob.core.windows.net` en entier, car il donne accès à tous les stockages Azure, pas seulement au vôtre.

### 2. Créer un jeton

Pour Azure DevOps : un PAT avec la seule permission **Packaging: Read**, limité à l'organisation, avec une expiration courte. Les agents de la boîte peuvent lire ce jeton. Il ne doit donc servir qu'à lire des paquets.

### 3. Donner le jeton à NuGet (.NET)

Dans un terminal de la boîte. `<NomDuFlux>` est le nom de la source dans le `nuget.config` du dépôt (attribut `key`), et `<url>` son adresse :

```bash
read -rs v && dotnet nuget add source "<url>" --name "<NomDuFlux>" \
  --username az --password "$v" --store-password-in-clear-text; unset v
dotnet restore
```

Le jeton est écrit dans `~/.nuget/NuGet/NuGet.Config`, dans le volume `home`, en dehors du dépôt. NuGet l'utilise pour la source du même nom. Sous Linux, NuGet ne sait pas chiffrer le mot de passe, d'où `--store-password-in-clear-text`. Pour changer de jeton : `dotnet nuget remove source "<NomDuFlux>"`, puis la même commande.

### 4. Donner le jeton à npm (Angular)

L'adresse du flux est dans le `.npmrc` du dépôt (ligne `registry=`). Remplacez-la ci-dessous, sans `https:`, avec la barre finale :

```bash
FEED=//pkgs.dev.azure.com/<organisation>/_packaging/<flux>/npm/registry/
read -rs v && b=$(printf %s "$v" | base64 -w0) && unset v
for p in "$FEED" "${FEED%registry/}"; do
  npm config set "$p:username" az
  npm config set "$p:_password" "$b"
  npm config set "$p:email" npm@exemple.com
done
unset b
npm ci
```

Le jeton est écrit, encodé en base64 (ce n'est pas un chiffrement), dans `~/.npmrc`, dans le volume `home`. Le `.npmrc` du dépôt n'est pas touché. L'adresse e-mail n'est pas utilisée, mais npm l'exige. Si le flux appartient à un projet, son adresse contient le projet : `//pkgs.dev.azure.com/<organisation>/<projet>/_packaging/<flux>/npm/registry/`.

Ne tapez jamais le jeton directement dans une commande : il finirait dans l'historique (`~/.bash_history`). C'est le rôle de `read -rs`.

## Contrôler l'isolation

Depuis le dossier de la boîte :

```powershell
powershell -ExecutionPolicy Bypass -File check.ps1
```

Ce que fait le script : il vérifie 22 points, vus de Windows et de l'intérieur de la boîte, plus un par service du dossier partagé si la boîte y est reliée, et un de plus si la boîte est dans un dépôt Git (`.env` ni suivi, ni pouvant l'être).

- aucun dossier Windows partagé ;
- aucun privilège ;
- réseau interne sans Internet ;
- ports limités à `127.0.0.1` ;
- Docker Desktop 4.44.3 ou plus récent, API Docker ni exposée sur `localhost:2375`, ni joignable depuis la boîte ou la passerelle ;
- compte SQL limité à sa base (« boîte sans base SQL » si SQL Server n'est pas relié) ;
- utilisateur ordinaire, sans `sudo` ni Docker ;
- pas d'accès direct à Internet, ni de résolution DNS externe ;
- Windows injoignable ;
- site non autorisé refusé ;
- NuGet et npm joignables ;
- chaque service partagé joignable s'il est relié à la boîte, injoignable sinon (liste lue dans `services\*\service.psd1` du dossier partagé). Les services HTTP (Keycloak, OpenBao, SonarQube) sont testés à travers le proxy de la boîte, ce qui vérifie aussi `NO_PROXY` ; OpenBao doit être descellé.

Le code de sortie vaut 0 si tout est conforme. À lancer après toute modification faite à la main.

Il vérifie aussi les réglages VS Code sur Windows. S'il en manque, il affiche un avertissement en jaune, sans le compter comme une erreur de la boîte.
