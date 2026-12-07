[← Retour au README](../README.md)

# Développer une application Electron dans une boîte

Le kit n'installe pas Electron. Vous créez une boîte normale, puis vous l'adaptez : vous choisissez ainsi la version d'Electron et l'outillage.

> Les recettes de cette page n'ont pas été essayées dans une boîte. Adaptez-les à votre projet.

La boîte est sous Linux et n'a pas d'écran. Elle permet de développer et de tester, pas de vérifier le comportement sous Windows (barre des tâches, notifications, registre, DPAPI).

| Votre application | Où la tester | Voir |
|---|---|---|
| Electron ne fait qu'habiller une application web | la partie web, dans le navigateur Windows | [Tester la partie web](#tester-la-partie-web) |
| Elle a du code propre à Electron (processus principal, IPC, fichiers) | Electron sous Linux, dans la boîte | [Lancer Electron sous Linux](#lancer-electron-sous-linux) |

## Tester la partie web

Lancez le serveur de développement web sur le port 4200, avec `--host 0.0.0.0`, comme pour toute application : voir [« Lancer l'application »](application.md#lancer-lapplication).

Il reste à empêcher `npm install` de télécharger Electron, ce qui échouerait derrière la passerelle :

| Version d'Electron | À faire |
|---|---|
| 42 ou plus | Rien : le téléchargement n'a lieu qu'au premier lancement d'Electron. |
| Avant 42 | Dans la boîte : `ELECTRON_SKIP_BINARY_DOWNLOAD=1 npm install` |

## Lancer Electron sous Linux

### N'ouvrez pas GitHub pour cela

Electron se télécharge depuis GitHub. Ouvrir à la boîte les domaines nécessaires donnerait à un agent une voie de sortie de plus. Mettez plutôt Electron **dans l'image** : sa construction ne passe pas par la passerelle.

### Adapter le Dockerfile de la boîte

Modifiez le `Dockerfile` **du dossier de la boîte** (`C:\dev\monprojet`), pas celui du kit. Ajoutez ce bloc avant `USER dev`, avec la version exacte de votre `package.json` à la place de `42.0.0` :

```dockerfile
# Electron : meme version que votre package.json
RUN apt-get update \
    && apt-get install -y --no-install-recommends libgtk-3-0t64 xvfb xauth \
    && rm -rf /var/lib/apt/lists/*

ENV electron_config_cache=/opt/electron-cache \
    ELECTRON_DISABLE_SANDBOX=1

RUN mkdir /tmp/electron && cd /tmp/electron \
    && npm install electron@42.0.0 \
    && npx --no install-electron \
    && chmod -R a+rX /opt/electron-cache \
    && rm -rf /tmp/electron /root/.npm
```

Avant la version 42, retirez la ligne `npx --no install-electron` : `npm install` télécharge déjà Electron.

D'autres bibliothèques système peuvent manquer selon vos modules. Ajoutez-les à la ligne `apt-get install`.

Puis, depuis le dossier de la boîte :

```powershell
docker compose up -d --build
```

```powershell
powershell -ExecutionPolicy Bypass -File check.ps1
```

La boîte est recréée : le code et les connexions sont gardés, les programmes en cours sont arrêtés.

### Lancer et tester

Dans la boîte, depuis le dossier du projet, `xvfb-run` fournit un écran virtuel :

```bash
npm install
xvfb-run -a npx electron .
```

Un agent peut ainsi lancer des tests, par exemple avec Playwright (`_electron.launch`), et prendre des captures d'écran. Vous ne voyez pas la fenêtre : cette recette n'installe pas d'accès graphique à distance.

### Le bac à sable de Chromium est coupé

La boîte retire tous les privilèges Linux, et le bac à sable de Chromium ne peut normalement pas y démarrer. `ELECTRON_DISABLE_SANDBOX=1` le coupe. La boîte protège toujours votre poste, mais une page affichée par l'application n'est plus séparée du reste de la boîte (code, jetons). N'y chargez que votre application.

Ne réglez pas le problème en ajoutant `privileged` ou des privilèges au `compose.yaml`.

## Fabriquer les installateurs

Faites-le sur Windows ou dans votre intégration continue, pas dans la boîte. `electron-builder` et les outils du même genre téléchargent leurs propres binaires, et la signature du code demande un certificat qui n'a rien à faire dans une boîte.
