[← Retour au README](../README.md)

# Les boîtes

## Créer une boîte

Depuis le dossier du kit :

```powershell
powershell -ExecutionPolicy Bypass -File create_box.ps1 -Name monprojet -Path C:\dev -Git github
```

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Name` | (obligatoire) | Nom de la boîte : dossier, conteneurs, volumes. 2 à 30 minuscules ou chiffres, en commençant par une lettre. |
| `-Path` | le dossier courant | Dossier parent où créer `<nom>\`. |
| `-Git` | `none` | Domaine Git à ouvrir pour cloner : `github` (github.com), `ghe` (GitHub Enterprise, `*.ghe.com`), `azure` (dev.azure.com), `gitlab` (gitlab.com) ou `none`. |
| `-GitHost` | | Avec `-Git ghe` : `mon-entreprise.ghe.com` (obligatoire), repris aussi pour Copilot (`GITHUB_HOST`). Avec `-Git gitlab` : domaine d'un GitLab auto-hébergé, `gitlab.com` par défaut. |
| `-UiPort` | premier libre à partir de 4200 | Port de l'interface Angular sur Windows, visé par le proxy par nom. Dans la boîte, c'est toujours 4200. |
| `-ApiPort` | premier libre à partir de 5075 | Port de l'API sur Windows, visé par le proxy par nom. Dans la boîte, c'est toujours 5075. |
| `-ApiProject` | `MonProjet.Api` | Dossier et nom du projet API, pour `vscode\launch.json`. |
| `-UiFolder` | `mon-ui` | Dossier Angular, pour `vscode\launch.json`. |

Ce que fait le script :

1. **Vérifie** que le dossier et les noms Docker sont libres et que les ports sont disponibles.
2. **Crée `C:\dev\monprojet`** à partir du modèle, avec ses scripts et son `.env` (ports, jetons).
3. **Construit et démarre la boîte et sa passerelle.** La première fois, cela prend plusieurs minutes. Publie ensuite la boîte sous `http://monprojet.localhost` (voir [« Lancer l'application »](application.md#lancer-lapplication)).
4. **Contrôle l'isolation** (22 points).
5. **Prépare la connexion VS Code** avec `configure_plugins_vscode.ps1`, puis affiche les adresses.

Si le script s'arrête sur « Le réseau Docker dev-monprojet existe déjà, sans conteneur » : c'est le reste d'une ancienne boîte du même nom, reliée aux services partagés puis supprimée sans `docker network rm` (voir [« Supprimer une boîte »](#supprimer-une-boîte)). Si cette boîte n'existe plus, lancez `docker network rm dev-monprojet`, puis relancez `create_box.ps1`.

Le dossier créé :

```
monprojet\
  LISEZMOI.md               mode d'emploi de la boîte
  compose.yaml  Dockerfile  la boîte et son réseau interne sans Internet
  gateway\                  passerelle : allowed-domains.txt, squid.conf
  agents\                   Claude Code, GitHub Copilot (activés par agents.ps1)
  vscode\                   launch.json, tasks.json à copier dans le dépôt
  .env  .gitignore          ports et jetons : secret, ignoré par Git
  check.ps1  agents.ps1  proxy.ps1  configure_vscode.ps1  configure_plugins_vscode.ps1  lib\
  shared.yaml               accès aux services partagés (ajouté par attach_box.ps1)
```

La boîte contient :

- .NET 10 SDK et `dotnet-ef` ;
- Node 24 et npm ;
- Chromium pour Playwright ;
- Git, GitHub CLI et Azure CLI.

Pour travailler dans la boîte, voir [« Se connecter avec VS Code »](ides.md#se-connecter-avec-vs-code).

### Versionner le dossier d'une boîte

Les fichiers de la boîte méritent d'être versionnés : surtout `gateway\allowed-domains.txt`, et vos ajouts au `compose.yaml` ou au `Dockerfile`. Cela permet de voir ce qui a été ouvert à une boîte, et quand.

- Le `.gitignore` de la boîte garde `.env` hors de Git. Si le dossier est créé dans un dépôt Git qui ne l'ignorerait pas, `create_box.ps1` s'arrête avant d'écrire.
- `check.ps1` ajoute alors un point : `.env` ne doit être ni suivi par Git, ni pouvoir l'être. Un `.env` ajouté avec `git add -f` est signalé.
- **Un dépôt privé seulement** : `allowed-domains.txt` peut révéler des noms internes (GitHub Enterprise, SonarQube, flux de paquets).
- **Jamais cloné dans une boîte** : un agent ne doit pas pouvoir proposer de changement à ses propres barrières.

## Cloner le dépôt

Le domaine Git doit être ouvert : `-Git github`, `ghe`, `azure` ou `gitlab` à la création, sinon voir [« Ouvrir un site à la boîte »](reseau.md#ouvrir-un-site-à-la-boîte).

Dans un terminal de la boîte (VS Code, ou `docker compose exec dev bash` depuis `C:\dev\monprojet`) :

```bash
git config --global user.name "Prénom Nom"
git config --global user.email "vous@exemple.com"
git config --global credential.helper store
cd /workspace
git clone https://github.com/proprietaire/depot.git
```

Au premier accès, Git demande un identifiant et un mot de passe :

| Hôte | Identifiant | Mot de passe |
|---|---|---|
| GitHub | votre identifiant GitHub | jeton *fine-grained* limité à ce dépôt, *Contents: Read and write*, expiration courte |
| GitHub Enterprise (`*.ghe.com`) | votre identifiant sur l'entreprise | jeton *fine-grained* comme pour GitHub, créé sur `mon-entreprise.ghe.com` |
| Azure DevOps | n'importe quel texte | jeton (PAT) *Code: Read & write*, limité à l'organisation, expiration courte |
| GitLab | votre identifiant GitLab | jeton d'accès de projet (*Project access token*), rôle *Developer*, portées `read_repository` et `write_repository`, expiration courte |

Ne donnez jamais votre vrai mot de passe. Un jeton Azure DevOps ouvre tous les dépôts de l'organisation.

La question est posée dans le terminal : le kit règle la boîte avec `git.terminalAuthentication` à `false`. Sans ce réglage, VS Code pose la question dans une petite barre en haut de sa fenêtre, facile à manquer, et le clone semble bloqué sur `Cloning into...`. Si c'est le cas, faites Ctrl+C puis relancez avec `GIT_ASKPASS= git clone ...`.

Le jeton est enregistré dans `/home/dev/.git-credentials`, dans le volume `<boîte>-home`. Il reste après un redémarrage ou une reconstruction, et ne se retape qu'à son expiration.

Protégez `main` côté serveur, pour qu'un agent ne puisse pas y pousser directement :

- sur GitHub et GitHub Enterprise, avec une règle de protection de branche ;
- sur Azure DevOps, avec une stratégie de branche ;
- sur GitLab, avec une branche protégée (*Allowed to push and merge* : *No one*).

Ensuite : [« Gérer les secrets de l'application »](secrets.md#gérer-les-secrets-de-lapplication), puis [« Lancer l'application »](application.md#lancer-lapplication).

## Supprimer une boîte

Irréversible : le code non poussé est perdu. Depuis le dossier de la boîte :

1. **Poussez le code** : dans la boîte, `git status` et `git log --branches --not --remotes` ne doivent rien montrer à garder.
2. **Si la boîte est reliée aux services partagés**, détachez-la d'abord, dans l'ordre donné par `shared\LISEZMOI.md` (réseau, puis comptes).
3. **Supprimez la boîte, ses volumes et ses images :**

   ```powershell
   powershell -ExecutionPolicy Bypass -File proxy.ps1 -Remove
   docker compose down --volumes --rmi local
   ```

4. Si la boîte était reliée : `docker network rm dev-monprojet`.
5. **Supprimez le dossier** de la boîte.
