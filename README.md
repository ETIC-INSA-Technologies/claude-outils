# claude-outils

Marketplace Claude Code qui livre le plugin `methode` : une méthode de travail avec Claude Code,
réutilisable dans n'importe quel dépôt.

- **Un worktree par tâche** : chaque tâche, et chaque sous-agent, travaille sur sa propre branche,
  sans gêner les autres sessions.
- **Vérification locale avec cache** : `scripts/verifier.sh` rejoue les contrôles de la CI et ne
  relance que ce qui a changé.
- **Relecture selon le risque** : `/code-review low` pour un petit diff sans changement de
  contrat, sinon `/simplify` puis `/code-review medium`, suivis de `/security-review` quand le
  diff touche la sécurité (auth, secrets, entrées non fiables, exposition, CI et déploiement).
- **Fusion en squash sur accord** : Claude demande « Fusionner `<branche>` dans main ? », fusionne
  en un seul commit, et ne pousse jamais. C'est vous qui poussez.

Le détail est dans la [convention](plugins/methode/docs/convention.md).

## Adopter la méthode dans un dépôt

### Prérequis

- **Claude Code** installé.
- **Linux ou WSL** : les scripts utilisent bash 4+, `flock` et `sha256sum`.
- **Accès en lecture à ce dépôt GitHub**, et git capable de s'y identifier : `gh auth login` puis
  `gh auth setup-git`, ou une clé SSH chargée dans `ssh-agent`. Claude Code clone la marketplace
  avec ces identifiants ; sans eux, l'installation échoue.
- **De préférence, une CI** (`.github/workflows/`) : `verifier.sh` en reprend les commandes. Sans
  CI, il faudra dire à Claude quels contrôles lancer.

### 1. Installer le plugin sur votre poste (une seule fois)

Dans Claude Code, n'importe où :

```
/plugin marketplace add ETIC-INSA-Technologies/claude-outils
/plugin install methode@claude-outils
```

Le plugin est alors disponible dans tous vos dépôts, y compris ceux qui n'utilisent pas encore la
méthode. `/plugin` > Installed permet de le vérifier.

### 2. Initialiser le dépôt

Ouvrir Claude Code à la racine du dépôt, sur `main`, avec un arbre propre (rien de non commité),
puis lancer :

```
/methode:initialiser-methode
```

Le skill lit la stack et la CI du dépôt, puis prépare :

| Fichier | Contenu |
|---|---|
| `scripts/verifier.sh` | une étape par commande de la CI, avec la liste de ce qu'elle lit |
| `scripts/preparer-worktree.sh` | relie aux dépendances installées sur `main` (venv, `node_modules`) |
| `CLAUDE.md` | sections « Tests et vérifications », « Travail en parallèle », « Conduite » ; un `CLAUDE.md` existant est complété, pas remplacé |
| `.claude/settings.json` | déclaration du plugin, réglage des worktrees, permissions de fusion |

Il demande le prénom de la personne qui valide les fusions, lance `verifier.sh` deux fois (la
seconde doit tout montrer « inchangé »), puis rend compte. **Il ne commite rien.**

Si le dépôt a un Dockerfile, il propose aussi la **brique images** : scan Trivy des images dans
la CI, contrôle des cycles de vie des images de base (ce que Trivy ne voit pas, comme nginx),
passage planifié un matin sur deux, et réglage du compose pour que la production soit construite
comme la CI ([convention](plugins/methode/docs/convention.md) § « Brique images »).

### 3. Relire et commiter

- Relire le diff, en particulier les étapes de `scripts/verifier.sh` : chacune doit correspondre
  à une commande de la CI.
- Vérifier que `scripts/verifier.sh` finit par `✔ Tout est vert` (ou `⚠` avec une raison
  comprise).
- Commiter les quatre fichiers et pousser.

### 4. Optionnel : l'agent navigateur

Si le projet a une interface web, sur chaque poste et une seule fois :

```
/methode:installer-navigateur
```

Il installe l'agent `navigateur` (Chromium headless par Playwright) dans `~/.claude/agents/`.
Il faut `node` et `npx` dans le PATH (sous WSL, ceux de Linux, pas ceux de Windows). Le skill
installe le Chromium de la dernière version de Playwright s'il manque (l'agent le revérifie à
chaque lancement). L'agent n'est visible qu'à la session suivante.

> Pourquoi un skill et pas directement dans le plugin : un agent livré par un plugin ne peut pas
> déclarer son propre serveur MCP. Installé dans `~/.claude/`, `navigateur` démarre Playwright
> pour lui seul, au lieu de le lancer avec chaque session.

### 5. Les autres personnes du dépôt

Elles n'ont rien à initialiser : le `.claude/settings.json` commité déclare le plugin.

1. Remplir les prérequis ci-dessus (accès à ce dépôt, identifiants git).
2. Cloner le dépôt, ouvrir Claude Code dedans, accepter la confiance du dossier : Claude Code
   propose d'installer la marketplace et le plugin.
3. Si Claude Code signale le plugin comme « enabled in project settings but isn't installed » :

   ```bash
   claude plugin install methode@claude-outils --scope project
   ```

## Au quotidien

Demander une tâche à Claude comme d'habitude. Le `CLAUDE.md` lui fait suivre le cycle :

1. il crée un worktree et y travaille, seul ou avec des sous-agents `methode:implementeur` ;
2. il lance `scripts/verifier.sh`, puis la relecture adaptée au risque ;
3. il commite sur sa branche et demande « Fusionner `<branche>` dans main ? », avec un résumé ;
4. sur votre accord, il fusionne en squash et supprime le worktree. **Vous poussez.**

Ce que livre le plugin :

| Élément | Nom à l'usage | Rôle |
|---|---|---|
| Agent | `methode:implementeur` | tâche de code bornée dans son worktree, vérifiée et commitée sur sa branche |
| Agent | `methode:auditeur` | audit en lecture seule, rapport de constats vérifiés |
| Skill | `/methode:initialiser-methode` | met un dépôt en conformité ; `mise-a-jour` pour reporter un nouveau moteur de scripts |
| Skill | `/methode:simplify-review` | `/simplify` puis `/code-review`, sur le diff courant ou une branche |
| Skill | `/methode:dependabot` | revue des PR Dependabot, verdict et actions sur accord |
| Skill | `/methode:installer-navigateur` | installe l'agent `navigateur` (Playwright) dans `~/.claude/` |
| Skill | `/methode:reprendre-sessions` | rouvre, après un redémarrage, les sessions restées dans des worktrees (WSL et Windows Terminal) |

Claude Code préfixe par `methode:` tout ce que livre le plugin : dans un `CLAUDE.md`, écrire
`subagent_type: "methode:implementeur"`.

## Mettre à jour

`plugin.json` ne fixe **pas** de `version` : la version est le commit, et chaque commit poussé ici
est livré. (Une `version` fixée bloquerait les mises à jour tant qu'on ne la change pas.)

- **Le plugin** : `/plugin marketplace update claude-outils`, ou activer « Enable auto-update »
  pour cette marketplace dans `/plugin` > Marketplaces (désactivé par défaut pour une marketplace
  tierce).
- **Les scripts d'un dépôt** : `verifier.sh`, `preparer-worktree.sh` et `reprendre-sessions.sh`
  sont copiés dans chaque dépôt, pas appelés depuis le plugin. Pour reporter un changement, lancer
  `/methode:initialiser-methode mise-a-jour` dans le dépôt : il garde le bloc PROJET des deux
  premiers et remplace le reste.
- **L'agent navigateur** : relancer `/methode:installer-navigateur`.

## Développer le plugin

```bash
claude --plugin-dir ~/claude-outils/plugins/methode   # charge la copie de travail
claude plugin validate ~/claude-outils                # manifestes et structure
```

`--plugin-dir` remplace, pour la session, la version installée du même plugin : on teste sans
pousser. Gabarits de scripts : les essayer dans un dépôt jetable (cache, worktree, échec, codes
de sortie) avant de pousser.

Documentation :
- [Convention](plugins/methode/docs/convention.md) : le cycle d'une tâche et ce que chaque dépôt
  doit fournir.
- [Scripts](plugins/methode/docs/scripts.md) : fonctionnement et interface de chaque script, bloc
  PROJET de `verifier.sh`.

```
.claude-plugin/marketplace.json   la marketplace (un plugin, source ./plugins/methode)
plugins/methode/
  .claude-plugin/plugin.json
  agents/        implementeur.md, auditeur.md
  skills/        initialiser-methode, simplify-review, dependabot,
                 installer-navigateur (+ fichiers/), reprendre-sessions (+ script)
  modeles/       verifier.sh, preparer-worktree.sh, CLAUDE-methode.md, settings.json,
                 images/ (scanner-images.sh, cycles-images.sh, trivy.Dockerfile)
  docs/          convention.md, scripts.md
```

## Ce qui n'est pas ici

- **Outils propres à un projet** (déploiement, démo locale, agent connecté à un service) : dans le
  `.claude/` de ce projet, versionnés avec lui.
- **Skills hors développement** (relecture de documents, facturation) : skills du compte
  claude.ai.
- **Skills de tiers** (`find-skills`, `web-design-guidelines`) : installés depuis leur source.
