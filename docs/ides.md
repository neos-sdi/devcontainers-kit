[← Retour au README](../README.md)

# Se connecter à la boîte

## Se connecter avec VS Code

C'est la façon prévue de travailler. La fenêtre VS Code reste sur Windows, mais l'éditeur de code, le terminal, la compilation, le débogage et les extensions de code tournent **dans la boîte**, grâce à l'extension Dev Containers.

### Régler VS Code, une fois par poste

Depuis le dossier de n'importe quelle boîte :

```powershell
powershell -ExecutionPolicy Bypass -File configure_vscode.ps1
```

| Paramètre | Rôle |
|---|---|
| `-Check` | Affiche l'état sans rien modifier. Le code de sortie vaut 1 s'il manque un réglage. |

Ce que fait le script : il ajoute ou corrige 8 réglages dans le `settings.json` du profil **Default** de VS Code (`%APPDATA%\Code\User`). Ces réglages :

- empêchent VS Code de **partager vos identifiants Git Windows** avec la boîte ;
- empêchent aussi le partage de votre configuration Git et de Docker, de votre connexion GitHub CLI et de vos services WSL ;
- coupent l'ouverture automatique de ports ;
- font télécharger les extensions par Windows, puis les copient dans la boîte. La boîte n'a donc pas besoin d'accéder à la boutique d'extensions.

Les règles d'écriture :

- **Vos autres réglages et vos commentaires sont gardés.** Les lignes ajoutées reprennent l'indentation du fichier.
- **Une copie datée** (`settings.json.bak-…`) est faite avant toute écriture.
- **Le résultat est relu.** En cas d'écart, l'ancien fichier est remis.
- **Une clé présente deux fois, ou partageant sa ligne avec une autre, est refusée** : le script demande de la corriger à la main.
- **Relancé, il ne change rien** si tout est déjà en place.

La liste des réglages est dans `vscode\settings-windows.json` du dossier de la boîte. Pour VS Code Insiders, définissez d'abord `$env:DEVINFRA_VSCODE_USER = "$env:APPDATA\Code - Insiders\User"`.

### Extensions de la boîte

```powershell
powershell -ExecutionPolicy Bypass -File configure_plugins_vscode.ps1
```

`create_box.ps1` et `agents.ps1` lancent ce script eux-mêmes, depuis le dossier de la boîte. Il sert seulement à remettre la configuration en place.

Ce que fait le script : il écrit la configuration d'attache de Dev Containers pour l'image `monprojet-dev:local`, dans le dossier `globalStorage\ms-vscode-remote.remote-containers\imageConfigs` de VS Code. À la connexion, VS Code ouvre alors `/workspace` et installe **dans la boîte** :

- `ms-dotnettools.csharp` (C#) ;
- `angular.ng-template` (Angular Language Service) ;
- `anthropic.claude-code`, seulement si l'agent Claude est installé dans la boîte.

Le script règle aussi la boîte avec `git.terminalAuthentication` à `false` : Git demande ses jetons dans le terminal plutôt que dans une barre de VS Code. Pour une fenêtre déjà connectée, fermez-la et reconnectez-vous.

Les extensions et les réglages que vous ajoutez à ce fichier sont gardés. Une extension déjà installée n'est jamais désinstallée.

C# Dev Kit n'est pas installé d'office : sa licence passe par un compte Microsoft (Visual Studio), à connecter dans VS Code, et cette connexion peut être transmise à la boîte. Si vous en avez besoin, ajoutez-le dans la boîte avec **Install in Container**.

### Se connecter

1. Vérifiez que la boîte tourne : Docker Desktop lancé, conteneur `monprojet-dev-dev-1` démarré.
2. `Ctrl+Shift+P` › **Dev Containers: Attach to Running Container** › `monprojet-dev-dev-1`.
3. VS Code ouvre `/workspace`. Ouvrez le dossier du dépôt une fois cloné (**File › Open Folder**).

En bas à gauche, VS Code affiche alors `Container monprojet-dev-dev-1`. Dans la vue Extensions, les extensions de code doivent apparaître sous « Container … - Installed », jamais sous « Local ». Une extension ajoutée à la main se met toujours avec **Install in Container**.

**Lancement.** Copiez `vscode\launch.json` et `tasks.json` dans le `.vscode\` du dépôt. **F5** › « API + Angular » lance l'API et l'interface dans la boîte, sur les bons ports. Ouvrez ensuite `http://monprojet.localhost` dans votre navigateur Windows. Si rien ne répond, voir [« Lancer l'application »](application.md#lancer-lapplication).

Vous pouvez ouvrir plusieurs fenêtres VS Code sur la même boîte. Chacune peut avoir sa propre session Claude Code.

**Limites :**

| Limite | Explication |
|---|---|
| **La fenêtre VS Code est sur Windows** | Les extensions d'interface (thèmes, raccourcis) et le presse-papiers sont sur Windows. Une extension installée en *Local* travaille sur Windows, pas dans la boîte. |
| **Connexions transmises par VS Code** | Si vous vous connectez à un compte dans VS Code, par exemple GitHub pour Copilot Chat, VS Code peut transmettre ce jeton aux extensions de la boîte. N'y connectez que des comptes aux droits limités. |
| **Sites des extensions** | Une extension qui appelle un service (Copilot, Claude, SonarQube…) passe par la passerelle. Il faut ouvrir son domaine (voir [« Ouvrir un site à la boîte »](reseau.md#ouvrir-un-site-à-la-boîte)). Sinon, elle échoue sans toujours dire pourquoi. |
| **Fichiers du dépôt écrits par un agent** | Un agent peut modifier `.vscode/tasks.json` ou `launch.json`. Ces tâches s'exécutent dans la boîte, pas sur Windows, mais relisez-les avant de lancer F5 ou une tâche. Gardez la confiance de l'espace de travail (*Workspace Trust*) activée. |
| **Ports** | Seuls l'interface (4200) et l'API (5075) arrivent jusqu'à Windows, par la passerelle. Un autre port de la boîte demande un transfert manuel (vue *Ports*), qui reste limité à votre poste. |
| **Reconstruction** | `agents.ps1` et `docker compose up -d --build` recréent la boîte. VS Code se déconnecte et demande de recharger la fenêtre. Le code et les extensions sont gardés dans les volumes. |
| **Le code n'est pas sur Windows** | Il est dans le volume `<boîte>-code`. On le récupère par Git (push) ou par `docker compose cp`. Pas d'explorateur Windows ni d'outil Windows directement sur les fichiers. |

## Se connecter avec Visual Studio

Visual Studio (Windows) **ne sait pas travailler dans la boîte**. Il n'a pas d'équivalent de Dev Containers : il ouvre des solutions situées sur Windows, et compile et exécute sur Windows. Ses outils conteneurs (*Container Tools*) font l'inverse : ils construisent un conteneur à partir d'un code qui est sur Windows, et y montent ce code.

Ce qui fonctionne sans casser l'isolation :

| Usage | Comment |
|---|---|
| **Base de données** | *Affichage › Explorateur d'objets SQL Server* › *Ajouter SQL Server* : serveur `127.0.0.1,<SQL_PORT>` des services partagés, authentification SQL Server, puis cocher *Faire confiance au certificat du serveur*. Utilisez le compte `<boîte>_app` (mot de passe : `APP_SQL_PASSWORD` du `.env` de la boîte) plutôt que `sa`. |
| **Appeler l'API** | Un fichier `.http`, ou le navigateur, sur `http://api.<boîte>.localhost`, qui passe par la passerelle. |
| **Relire le code** | Sur le site du dépôt (pull request GitHub ou Azure DevOps), pas dans Visual Studio : voir ci-dessous. |

À éviter, parce que cela casse l'isolation :

- **Ouvrir dans Visual Studio sur Windows le code écrit dans la boîte**, que ce soit un clone ou le volume lu à travers `\\wsl.localhost\docker-desktop…`. Il suffit d'ouvrir la solution : Visual Studio lance aussitôt la restauration NuGet et une compilation en arrière-plan. Celles-ci exécutent les cibles MSBuild du dépôt, puis la compilation, les tests et les scripts `npm` (`postinstall`) font de même, sur Windows et avec vos droits. Un agent pourrait y avoir glissé du code, et ce code s'exécuterait hors de la boîte.
- **Activer *Container Tools* ou *Docker Compose* de Visual Studio sur ce code.** Ils montent un dossier Windows dans un conteneur, et ce conteneur n'est ni la boîte ni derrière sa passerelle.

**Déboguer la boîte depuis Visual Studio** (*Déboguer › Attacher au processus*, type de connexion *Docker (Linux Container)*) est possible en théorie, mais **non testé ici**. Le débogueur doit être installé dans la boîte, alors qu'elle n'accède pas à Internet. Les sources ne sont pas sur Windows, ce qui empêche le pas à pas. Et la boîte n'a aucun privilège système. Pour déboguer, utilisez VS Code.

En résumé : VS Code pour écrire, compiler et déboguer dans la boîte ; Visual Studio seulement pour la base de données et les appels d'API ; la relecture du code sur le site du dépôt.
