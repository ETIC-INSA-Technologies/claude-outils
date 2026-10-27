# Scripts

| Script | Où il vit | Lancé par |
|---|---|---|
| `verifier.sh` | `scripts/` de chaque dépôt (gabarit : `modeles/`) | sessions, `implementeur`, CLAUDE.md, l'utilisateur |
| `preparer-worktree.sh` | `scripts/` de chaque dépôt (gabarit : `modeles/`) | `verifier.sh`, `implementeur` |
| `nettoyer-playwright.sh` | `~/.claude/scripts/` (installé par `/methode:installer-navigateur`) | agent `navigateur` en fin de tâche |
| `reprendre-sessions.sh` | dans le plugin (`skills/reprendre-sessions/`) | `/methode:reprendre-sessions` |

Les deux premiers sont **copiés** dans chaque dépôt, pas appelés depuis le plugin : ils doivent
marcher hors de Claude (terminal, autre poste sans le plugin), où le chemin du plugin n'est pas
connu (`${CLAUDE_PLUGIN_ROOT}` n'est substitué que dans les fichiers du plugin, pas dans le
shell). Pour reporter une amélioration du moteur : `/methode:initialiser-methode mise-a-jour`.

## `verifier.sh`

### Principe

Chaque étape déclare la commande qu'elle lance et ce qu'elle lit. Son **empreinte** est le hash
du texte de la commande, de la liste des fichiers lus (suivis, modifiés ou non suivis non
ignorés, hors `node_modules`), de leur contenu, et de l'état des dépendances citées. Un succès
est enregistré sous cette empreinte ; la même empreinte plus tard → « inchangé », rien n'est
relancé.

- Le cache est dans le répertoire git **commun** (`.git/verifier/ok/`) : un worktree profite des
  succès d'un autre, et rien n'est rejoué après fusion d'un code déjà vérifié. Un succès de plus
  de 14 jours est oublié.
- Un fichier modifié **pendant** l'étape (autre session) : le succès n'est pas mis en cache.
- Verrou par worktree : deux vérifications du même worktree s'attendent. Verrou commun pour les
  étapes `--lourd` : des agents parallèles ne lancent pas leurs suites de tests en même temps.
- Journaux des étapes : `.git/verifier/<id>.log` (checkout principal) ou
  `.git/worktrees/<nom>/verifier/<id>.log` ; en échec, les 30 dernières lignes sont affichées.

### Bloc PROJET

```bash
CIBLES=(                       # « nom  description », dans l'ordre ; noms sans tiret
  "backend  ruff, pytest"
  "front    lint, vitest, build"
)
declare -A MARQUEURS=(         # dépendances installées : commande dont la sortie entre
  [@venv]=".venv/bin/python -m pip freeze --all --exclude-editable"   # dans l'empreinte
  [@node]="npm_versions front"                                       # (vide : erreur)
)
corriger_projet() {            # formateurs de --corriger
  veut backend && .venv/bin/ruff format --quiet .
}
controles_projet() {           # avertissements : dépendances en retard, vulnérabilités
  if veut front; then
    controle --conseil "cd front && npm ci" front-node "front : node_modules" \
      "npm_retard front" -- front/package-lock.json @node
    controle --quotidien front-audit "front : npm audit" "npm_audit front high" \
      -- front/package-lock.json
  fi
}
etapes_projet() {
  if veut backend; then
    etape --lourd backend-tests "backend : pytest" '[0-9]+ (passed|failed)' \
      ".venv/bin/python -m pytest" -- src tests pyproject.toml @venv
  fi
}
```

`etape [options] <id> <libellé> <motif> <commande> -- <lus…>`

| Paramètre | Rôle |
|---|---|
| `<id>` | commence par le nom de sa cible (`backend-tests`) ; nomme le journal et le cache |
| `<motif>` | regex étendue ; la dernière ligne du journal qui y répond devient le résumé |
| `<lus…>` | chemins et marqueurs `@…` ; **tout** ce que la commande lit, sinon le cache ment |
| `--lourd` | verrou commun à tous les worktrees |
| `--si <test> <raison>` | n'est jouée que si `<test>` réussit (ex. `docker info`) ; sinon `⚠ non jouée` |
| `--ecrit` | générateur dont la sortie est commitée : l'état laissé est mis en cache, un fichier régénéré donne `⚠ … à commiter` |
| `--couverte-par <id> <commande>` | sous-ensemble d'une autre étape : un succès de celle-ci vaut succès |

### Contrôles

`controle [options] <id> <libellé> <commande> -- <lus…>` : ce qui ne fait pas échouer la CI
aujourd'hui mais la fera mentir ou rougir. Chaque ligne de la sortie de `<commande>` est un
constat, affiché en `⚠` après les étapes avec `--conseil <texte>` (la commande qui y remédie) ;
aucune ligne, rien à signaler. Un code non nul : contrôle impossible, signalé (`⚠ … contrôle
impossible`, journal `<id>.log`). La commande est évaluée dans le script : elle peut appeler les
aides du moteur.

`--quotidien` : pour une commande réseau (audit). Au plus une fois par jour et par empreinte de
`<lus>`, en arrière-plan pendant les étapes ; un échec est silencieux et retenu une heure, puis
retenté. `--force` l'ignore aussi.

| Aide | Sortie |
|---|---|
| `npm_versions <dossier>` | chaque paquet du `package-lock.json` et sa version **installée**, lue dans son `package.json` — pour un marqueur. Pas `node_modules/.package-lock.json`, qui peut annoncer une version absente |
| `npm_retard <dossier>` | les paquets installés dans une autre version que celle du lockfile, dépendances directes d'abord |
| `npm_audit <dossier> [niveau]` | `npm audit --package-lock-only`, un paquet par ligne, au niveau donné (défaut `high`) et au-dessus |
| `pip_audit <python>` | `pip-audit --strict` de l'environnement figé (`pip freeze --exclude-editable`) ; pip-audit doit y être installé |

Le contrôle d'un audit reprend le niveau et les options du job de CI : le `⚠` annonce ce qui la
rendra rouge.

### Ce qu'il ne fait pas

Rien qui demande des secrets (images, déploiement) : la CI reste l'arbitre. Le réseau, seulement
en contrôle `--quotidien`, jamais en étape. Pas d'installation de dépendances (sauf `npm ci` d'un
lockfile modifié, par `preparer-worktree.sh`).

## `preparer-worktree.sh`

Bloc PROJET : `DEPENDANCES[<répertoire installé>]=<fichier de déclaration>`. Pour chaque entrée,
dans un worktree :

- absent → lien symbolique vers celui du checkout principal (absent là aussi → `✘`, à installer
  d'abord dans main) ;
- lien cassé → `✘` ;
- vraie installation locale (pas un lien) → laissée telle quelle ;
- lien, mais `package-lock.json` différent de main (mise à jour, correctif d'audit) → lien
  retiré, `npm ci` installe des `node_modules` propres au worktree (action affichée même en
  `--silencieux`) ; un `npm ci` en échec ne laisse pas d'installation partielle → `✘` ;
- lien, mais autre déclaration différente de main → `✘` : le worktree change les dépendances, il
  ne peut pas être vérifié avec celles de main. Pour `pyproject.toml`, seule la table `[project]`
  compte (une règle ruff ou pytest modifiée ne change pas le venv).

## `nettoyer-playwright.sh`

Retire ce que le MCP Playwright laisse quand un agent meurt sans fermer son navigateur :
processus orphelins (plus aucun processus Claude parmi leurs ancêtres), fiches de navigateurs
morts dans `~/.cache/ms-playwright/b/`, profils `~/.cache/ms-playwright-mcp/mcp-*` inutilisés,
temporaires `/tmp/pw-*`. Ne touche à rien qu'un navigateur vivant utilise (autre session, autre
agent), ni aux captures de `.playwright-mcp/`, ni aux navigateurs installés. Linux seulement
(`/proc`, `ss`).

## `reprendre-sessions.sh`

Une session entrée dans un worktree y range sa transcription ; arrêtée avant d'en sortir, elle
disparaît de la liste des sessions du checkout principal. Le script retrouve, pour chaque
worktree du dépôt (hors `agent-*`), la transcription la plus récente qui n'est pas déjà ouverte,
et ouvre une fenêtre Windows Terminal avec un onglet par session (`claude --resume <id>`).
`--liste` : sans rien ouvrir. **WSL seulement** (`wt.exe`) ; ailleurs, il liste les sessions et
dit de les reprendre à la main.
