[← Retour au README](../README.md)

# Agents de code

## Ajouter ou retirer un agent de code

Deux agents sont prévus : **Claude Code** (Anthropic) et **GitHub Copilot CLI**. Ils sont installés dans la boîte, jamais sur Windows. Avant la première session d'un agent, lisez [« Avant de confier une boîte à un agent »](#avant-de-confier-une-boîte-à-un-agent).

### Le script agents.ps1

Depuis le dossier de la boîte, qui doit tourner :

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents claude
```

| Paramètre | Rôle |
|---|---|
| `-Agents` | `claude`, `copilot`, `both` ou `none`. La valeur donne l'état voulu : un agent absent de la liste est retiré. |

Ce que fait le script :

1. **Contrôle la boîte** avant tout changement.
2. **Règle la boîte.** Il ouvre les domaines de l'agent dans la passerelle et ferme ceux des agents retirés. Pour Copilot, il demande le jeton s'il manque dans `.env`.
3. **Reconstruit la boîte.** Le code et les connexions sont gardés ; les programmes en cours sont arrêtés.
4. **Vérifie que chaque agent est présent ou absent**, selon la demande, et affiche sa version.
5. **Contrôle l'isolation**, puis met à jour les extensions VS Code de la boîte : l'extension Claude Code est ajoutée ou retirée avec l'agent.

Le script installe l'agent ; il ne le connecte pas à votre compte. La connexion se fait ensuite, une fois, comme décrit ci-dessous.

### Claude Code

**Ce qu'il faut avant**

Un des comptes suivants :

| Compte | Facturation | Connexion choisie dans `claude` |
|---|---|---|
| Abonnement Claude Pro, Max, Team ou Enterprise | compris dans l'abonnement, avec ses limites d'usage | *Claude account with subscription* |
| Compte Claude Console (API) | à l'usage, sur le compte de l'organisation Console | *Anthropic Console account* |

Avec Team ou Enterprise, l'administrateur de l'organisation doit avoir donné l'accès à Claude Code.

**Installer**

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents claude
```

Le script ouvre les domaines de la section `CLAUDE CODE` de `gateway\allowed-domains.txt` (`api.anthropic.com`, `claude.ai`, `platform.claude.com`…). La mise à jour automatique, la télémétrie et les rapports d'erreur sont coupés (`agents\claude-code.yaml`) : la version est fixée par le kit.

**Se connecter, une fois par boîte**

La boîte n'a pas de navigateur. La connexion se fait donc par un lien à ouvrir dans le navigateur Windows, puis un code à recopier dans la boîte.

1. Ouvrez un terminal dans la boîte : dans VS Code connecté à la boîte (*Terminal > New Terminal*), ou depuis le dossier de la boîte :

   ```powershell
   docker compose exec dev bash
   ```

2. Lancez l'agent :

   ```bash
   claude
   ```

3. Choisissez le thème, puis la méthode de connexion selon votre compte (tableau ci-dessus).
4. Claude affiche une adresse `https://claude.ai/...` (ou `https://platform.claude.com/...` pour la Console). Copiez-la dans le navigateur Windows et connectez-vous au compte voulu. Prenez un profil de navigateur où c'est le bon compte qui est connecté.
5. Cliquez sur **Authorize**. La page affiche un code : copiez-le, collez-le dans le terminal de la boîte, puis Entrée.
6. Claude confirme la connexion. Acceptez ensuite la confiance dans le dossier `/workspace` quand il le demande.

La connexion est gardée dans `~/.claude` de la boîte, donc dans le volume `<boîte>-home`. Elle survit aux reconstructions et à `agents.ps1`. Elle n'est partagée ni avec Windows, ni avec les autres boîtes : chaque boîte se connecte une fois.

**Dans VS Code**

Une fois VS Code connecté à la boîte, l'extension Claude Code (installée dans la boîte) apparaît dans la barre latérale. Elle utilise la même connexion que le terminal. Si elle demande de se connecter et que la page de connexion n'aboutit pas, connectez-vous une fois avec `claude` dans un terminal de la boîte comme ci-dessus, puis rechargez la fenêtre (*Developer: Reload Window*).

**Vérifier, changer de compte, se déconnecter**

| Action | Dans `claude`, dans la boîte |
|---|---|
| Voir le compte et la méthode de connexion | `/status` |
| Changer de compte | `/login` |
| Se déconnecter | `/logout` |

Pour couper l'accès sans passer par la boîte, par exemple si la boîte est suspecte : avec un abonnement, déconnectez les sessions depuis les réglages du compte sur claude.ai ; avec un compte Console, révoquez dans *API keys* la clé que Claude Code a créée à la connexion. Supprimer le volume `<boîte>-home` efface aussi la connexion côté boîte (voir « En cas de doute sur une boîte »).

**Si la connexion échoue**

- *Erreur réseau, délai dépassé* : la section `CLAUDE CODE` de `gateway\allowed-domains.txt` est restée commentée. Relancez `agents.ps1 -Agents claude` (ou `both`).
- *Le code est refusé* : il expire vite et ne sert qu'une fois. Recommencez avec `/login`.
- *Pas d'accès à Claude Code* (Team, Enterprise) : demandez l'accès à l'administrateur de l'organisation.

### GitHub Copilot CLI

**Ce qu'il faut avant**

- Un abonnement Copilot : Pro, Pro+, Business ou Enterprise. Avec Business ou Enterprise, l'organisation doit autoriser Copilot CLI dans ses stratégies Copilot.
- Le bon GitHub dans `GITHUB_HOST` du `.env` de la boîte : `github.com` par défaut, ou `mon-entreprise.ghe.com` si la boîte a été créée avec `-Git ghe`.

**Créer le jeton**

Copilot CLI ne se connecte pas par navigateur dans la boîte : il lit un jeton dans la variable `COPILOT_GITHUB_TOKEN`. Ce jeton ne donne que le droit d'utiliser Copilot, pas d'accéder à vos dépôts.

1. Sur GitHub (github.com, ou votre `mon-entreprise.ghe.com`) : photo de profil > **Settings** > **Developer settings** > **Personal access tokens** > **Fine-grained tokens** > **Generate new token**.
2. Remplissez :

   | Champ | Valeur |
   |---|---|
   | *Token name* | `copilot-<boîte>`, pour le retrouver |
   | *Resource owner* | votre compte personnel, pas une organisation |
   | *Expiration* | courte, par exemple 30 jours |
   | *Repository access* | *Public repositories* : aucun dépôt privé |
   | *Permissions* > *Account* | **Copilot Requests** : *Read-only*. Rien d'autre. |

3. **Generate token**, puis copiez le jeton `github_pat_...`. Il ne sera plus affiché.

Un jeton par boîte : vous pourrez révoquer celui d'une boîte sans toucher aux autres.

**Installer et donner le jeton**

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents copilot
```

Le script demande `Jeton (github_pat_...)` : collez-le, puis Entrée. La saisie est masquée et rien ne s'écrit dans l'historique de PowerShell. Le script refuse tout ce qui ne commence pas par `github_pat_` (un jeton *classic* `ghp_...` n'est pas accepté). Le jeton est rangé dans `COPILOT_GITHUB_TOKEN` du `.env` de la boîte, qui n'est jamais versionné, puis donné à la boîte au démarrage.

Le script ouvre aussi les domaines de Copilot : sections `GITHUB.COM` et `GITHUB COPILOT avec GitHub.com` de `gateway\allowed-domains.txt`, ou votre domaine `.mon-entreprise.ghe.com`.

**Utiliser**

Dans un terminal de la boîte :

```bash
copilot
```

Il n'y a pas d'étape de connexion : le jeton suffit. Copilot demande s'il peut faire confiance au dossier `/workspace` la première fois. Il est utilisable dans le terminal intégré de VS Code ; le kit n'installe pas d'extension VS Code pour Copilot.

**Changer ou renouveler le jeton**

Le script ne redemande pas un jeton déjà présent. Pour le remplacer, avant son expiration ou après une révocation :

1. créez un nouveau jeton comme ci-dessus ;
2. dans le `.env` de la boîte, remplacez la valeur : `COPILOT_GITHUB_TOKEN='github_pat_...'` ;
3. depuis le dossier de la boîte, `docker compose up -d` : la boîte est recréée avec le nouveau jeton ;
4. sur GitHub, supprimez l'ancien jeton (*Fine-grained tokens* > *Delete*).

Pour forcer le script à redemander le jeton, videz la valeur (`COPILOT_GITHUB_TOKEN=''`) puis relancez `agents.ps1 -Agents copilot`.

**Retirer Copilot**

`agents.ps1 -Agents claude` (ou `none`) retire Copilot de la boîte, mais laisse le jeton dans `.env` et le signale. S'il ne sert plus : supprimez-le sur GitHub, puis videz la valeur dans `.env`.

**Si Copilot refuse de démarrer**

- *Erreur d'authentification* : jeton expiré, révoqué, ou sans la permission *Copilot Requests*. Recréez-le, puis suivez « Changer ou renouveler le jeton ».
- *Pas d'accès à Copilot* : pas d'abonnement, ou Copilot CLI non autorisé par l'organisation.
- *Erreur réseau* : `GITHUB_HOST` ne correspond pas au GitHub du jeton, ou les domaines Copilot sont commentés. Relancez `agents.ps1 -Agents copilot`.

### Les deux agents

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents both
```

Les deux connexions sont indépendantes : suivez les deux parties ci-dessus. Le jeton Copilot n'est demandé que s'il manque.

## Avant de confier une boîte à un agent

Dans sa boîte, l'agent peut tout faire : c'est voulu. Les vrais risques sont ailleurs : ce qu'il peut casser ou emporter **en dehors** de la boîte, par erreur ou parce qu'il a lu une instruction piégée (README, issue, paquet). Ces réglages se font une fois et ne gênent pas le travail.

**Une fois par dépôt**

- [ ] **Protéger `main`** : pas de push direct, pas de force-push, pas de suppression. Sur GitHub, avec une règle de protection de branche (ou un *ruleset*). Sur Azure DevOps, avec une stratégie de branche. Sur GitLab, avec une branche protégée, sans *force push*. Les autres branches peuvent rester libres.
- [ ] **Jeton Git minimal** : limité à ce dépôt, *Contents: Read and write*, expiration courte. Sur GitHub, **jamais la permission *Workflows*** : sans elle, l'agent ne peut pas pousser une modification de `.github/workflows`.
- [ ] **CI sans secrets sur les branches de l'agent.** Une branche poussée par l'agent peut lancer le pipeline, donc son code, avec les secrets du pipeline.
  - Azure Pipelines : un YAML **sans `trigger:` se déclenche sur toutes les branches**. Écrivez `trigger: { branches: { include: [ main ] } }`. Mettez une approbation (*Approvals and checks*) sur les environnements, les connexions de service et les groupes de variables sensibles.
  - GitHub Actions : limitez `on: push` à `main`. Rangez les secrets de déploiement dans un *environment* protégé, avec une règle qui n'accepte que `main`.
  - GitLab CI : une pipeline se lance sur toute branche poussée. Marquez les variables sensibles *Protected* : elles ne sont alors données qu'aux branches protégées.

**Une fois par poste**

- [ ] **Docker Desktop à jour**, et le réglage *Expose daemon on tcp://localhost:2375 without TLS* **désactivé**. `check.ps1` vérifie les deux.
- [ ] **Un profil de navigateur dédié** pour `*.localhost` et `localhost:<port>`, sans vos comptes connectés. Le front écrit par l'agent s'exécute dans votre navigateur Windows. Les adresses par nom séparent les cookies d'une boîte à l'autre ; ceux de `localhost:<port>` restent communs à tous les ports, donc à toutes les boîtes.

**À chaque session VS Code dans la boîte**

- [ ] **Pas d'agent SSH transmis.** VS Code transmet à la boîte l'agent SSH de Windows. Dans un terminal VS Code de la boîte :

  ```bash
  ssh-add -l
  ```

  La réponse attendue est `Could not open a connection to your authentication agent` ou `The agent has no identities`. Si des clés s'affichent, l'agent peut s'en servir avec tous vos droits : videz l'agent SSH de Windows (`ssh-add -D`), ou arrêtez le service *OpenSSH Authentication Agent*.
- [ ] **Pas de mot de passe dans le presse-papiers** pendant qu'un agent tourne : les extensions de la boîte peuvent le lire.

**Secrets dans la boîte**

Tout ce qui est dans la boîte peut en sortir par un domaine ouvert : jeton Git, jetons Claude et Copilot, user-secrets, jeton de flux de paquets, identifiants des services partagés. N'y mettez que des secrets **de dev**, aux droits minimaux, à expiration courte, et révocables.

**En cas de doute sur une boîte**

Une reconstruction ne suffit pas : le volume `<boîte>-home` garde `.bashrc`, `.npmrc`, `.vscode-server` et les connexions. Depuis le dossier de la boîte :

1. poussez ce qui doit l'être, puis `docker compose down` ;
2. `docker volume rm monprojet-home` ;
3. révoquez les jetons qui étaient dans la boîte (Git, Copilot, flux de paquets) et déconnectez Claude (voir [« Claude Code »](#claude-code)) ;
4. `docker compose up -d`, puis `check.ps1`. Les agents restent installés (ils sont dans l'image) : il faut seulement se reconnecter.
