# claude-outils

Marketplace Claude Code personnelle : la méthode de travail mise au point sur ETIC Docs (worktree
par tâche, vérification locale avec cache, relecture selon le risque, fusion en squash sur
accord), sous forme d'un plugin réutilisable dans tous les projets.

## Contenu

Un plugin, `methode` (`plugins/methode/`) :

| Élément | Nom à l'usage | Rôle |
|---|---|---|
| Agent | `methode:implementeur` | tâche de code bornée dans son worktree, vérifiée et commitée sur sa branche |
| Agent | `methode:auditeur` | audit en lecture seule, rapport de constats vérifiés |
| Skill | `/methode:initialiser-methode` | met un dépôt en conformité : scripts, CLAUDE.md, settings.json |
| Skill | `/methode:simplify-review` | `/simplify` puis `/code-review`, sur le diff courant ou une branche |
| Skill | `/methode:dependabot` | revue des PR Dependabot, verdict et actions sur accord |
| Skill | `/methode:installer-navigateur` | installe l'agent `navigateur` (Playwright) dans `~/.claude/` |
| Skill | `/methode:reprendre-sessions` | rouvre les sessions restées dans des worktrees (WSL) |
| Gabarits | `modeles/` | `verifier.sh`, `preparer-worktree.sh`, sections CLAUDE.md, settings.json |

Documentation :
- [Convention](plugins/methode/docs/convention.md) — le cycle d'une tâche et ce que chaque dépôt
  doit fournir (scripts, CLAUDE.md, settings.json).
- [Scripts](plugins/methode/docs/scripts.md) — fonctionnement et interface de chaque script, bloc
  PROJET de `verifier.sh`.

Le préfixe `methode:` est ajouté par Claude Code à tout ce que livre un plugin : dans un
`CLAUDE.md`, écrire `subagent_type: "methode:implementeur"`.

## Installer

### Pour un dépôt (recommandé)

Déclarer le plugin dans le `.claude/settings.json` **versionné** du dépôt
(`/methode:initialiser-methode` le fait) :

```json
"extraKnownMarketplaces": {
  "claude-outils": { "source": { "source": "github", "repo": "<compte>/claude-outils" } }
},
"enabledPlugins": { "methode@claude-outils": true }
```

Quiconque clone le dépôt et accepte la confiance du dossier à l'ouverture de Claude Code reçoit la
marketplace. Si Claude Code signale ensuite le plugin comme « enabled in project settings but
isn't installed » :

```bash
claude plugin install methode@claude-outils --scope project
```

### Pour soi, sur un poste

```
/plugin marketplace add <compte>/claude-outils
/plugin install methode@claude-outils
```

### Dépôt privé

Claude Code clone la marketplace avec les identifiants git du poste : clé SSH chargée dans
`ssh-agent`, ou en HTTPS `gh auth login` puis `gh auth setup-git`. Un collaborateur doit avoir
accès en lecture au dépôt GitHub, sinon l'installation échoue.

### Agent navigateur

Un agent livré par un plugin ne peut pas déclarer de serveur MCP. Or `navigateur` démarre son
propre Playwright, pour lui seul (un MCP de plugin démarrerait avec chaque session). Il
s'installe donc dans `~/.claude/agents/`, une fois par poste : `/methode:installer-navigateur`.

## Mettre à jour

`plugin.json` ne fixe **pas** de `version` : la version est alors le commit, et chaque commit
poussé est livré. (Une `version` fixée bloquerait les mises à jour tant qu'on ne la change pas.)

- Récupérer la dernière version : `/plugin marketplace update claude-outils`, ou activer
  « Enable auto-update » pour cette marketplace dans `/plugin` > Marketplaces (désactivé par
  défaut pour une marketplace tierce).
- Les scripts `verifier.sh` et `preparer-worktree.sh` sont copiés dans chaque dépôt : un
  changement de leur moteur se reporte par `/methode:initialiser-methode mise-a-jour`, dépôt par
  dépôt.
- Un changement de `navigateur.md` ou de `nettoyer-playwright.sh` : relancer
  `/methode:installer-navigateur`.

## Développer

```bash
claude --plugin-dir ~/claude-outils/plugins/methode   # charge la copie de travail
claude plugin validate ~/claude-outils                # manifestes et structure
```

`--plugin-dir` remplace, pour la session, la version installée du même plugin : on teste sans
pousser. Gabarits de scripts : les essayer dans un dépôt jetable (cache, worktree, échec, codes
de sortie) avant de pousser.

Ce que contient le dépôt :

```
.claude-plugin/marketplace.json   la marketplace (un plugin, source ./plugins/methode)
plugins/methode/
  .claude-plugin/plugin.json
  agents/        implementeur.md, auditeur.md
  skills/        initialiser-methode, simplify-review, dependabot,
                 installer-navigateur (+ fichiers/), reprendre-sessions (+ script)
  modeles/       verifier.sh, preparer-worktree.sh, CLAUDE-methode.md, settings.json
  docs/          convention.md, scripts.md
```

## Ce qui n'est pas ici

- **Outils propres à un projet** (déploiement, démo locale, agent connecté à un service) : dans
  le `.claude/` de ce projet, versionnés avec lui.
- **Skills personnels hors développement** (relecture de documents, facturation) : skills du
  compte claude.ai, synchronisés sur chaque poste et disponibles aussi sur claude.ai.
- **Skills de tiers** (`find-skills`, `web-design-guidelines`) : installés depuis leur source.

## Migrer ETIC Docs

À faire après avoir poussé ce dépôt et installé le plugin :

1. Dans `etic_docs` : `.claude/settings.json` déclare le plugin ; `CLAUDE.md` passe à
   `methode:implementeur` / `methode:auditeur` ; supprimer `.claude/agents/implementeur.md` et
   `auditeur.md`.
2. Dans `~/.claude/skills/` : supprimer `simplify-review` et `dependabot` (doublons du plugin).
3. `scripts/verifier.sh` et `preparer-worktree.sh` d'ETIC Docs restent tels quels : ils sont
   l'origine des gabarits et portent des particularités (dérive du venv, tests croisés) que le
   moteur commun n'a pas.
