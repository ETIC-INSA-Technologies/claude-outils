# Scripts

| Script | Où il vit | Lancé par |
|---|---|---|
| `verifier.sh` | `scripts/` de chaque dépôt (gabarit : `modeles/`) | sessions, `implementeur`, CLAUDE.md, l'utilisateur |
| `preparer-worktree.sh` | `scripts/` de chaque dépôt (gabarit : `modeles/`) | `verifier.sh`, `implementeur` |
| `nettoyer-playwright.sh` | `~/.claude/scripts/` (installé par `/methode:installer-navigateur`) | agent `navigateur` en fin de tâche |
| `reprendre-sessions.sh` | dans le plugin (`skills/reprendre-sessions/`), copié tel quel dans `scripts/` de chaque dépôt | `/methode:reprendre-sessions`, l'utilisateur depuis un terminal |

Les deux premiers et la copie du troisième sont **copiés** dans chaque dépôt, pas appelés depuis
le plugin : ils doivent marcher hors de Claude (terminal, autre poste sans le plugin), où le
chemin du plugin n'est pas connu (`${CLAUDE_PLUGIN_ROOT}` n'est substitué que dans les fichiers
du plugin, pas dans le shell). Pour reporter une amélioration du moteur ou de la copie :
`/methode:initialiser-methode mise-a-jour`.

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
| `--sur-demande` | jouée seulement si sa cible est nommée (`verifier.sh images`), ni par `tout` ni par `--force` ; sinon une ligne `– … non demandée`, sans avertissement. Pour une étape de plusieurs minutes que la CI rejoue à chaque push et au passage planifié (build Docker des images) |
| `--si <test> <raison>` | n'est jouée que si `<test>` réussit (ex. `docker info`) ; sinon `⚠ non jouée` |
| `--ecrit <chemin>` | générateur dont la sortie (`<chemin>`, aussi parmi les `<lus>`) est commitée : si elle change, l'état laissé est mis en cache et `⚠ … à commiter` ; un autre fichier lu, modifié pendant l'étape, empêche la mise en cache |
| `--couverte-par <id> <commande>` | sous-ensemble d'une autre étape : un succès de celle-ci vaut succès |

**Des tests qui lisent les sources d'une autre cible** (un test backend qui vérifie le contrat
du front, ses libellés…) : les marquer (marqueur pytest, tag) et en faire une **étape à part**
dont les `<lus>` comprennent ces sources, plutôt que d'ajouter ces sources aux `<lus>` de toute
la suite — sinon chaque modification du front relance toute la suite backend. L'étape des autres
tests exclut le marqueur ; l'étape marquée borne sa collecte aux fichiers qui le portent (une
collecte complète pour garder quelques tests coûte plus que ces tests), et un test de garde
échoue si un test lit ces sources sans le marqueur, faute de quoi le cache mentirait :

```bash
etape --lourd backend-tests "backend : pytest" '[0-9]+ (passed|failed)' \
  ".venv/bin/python -m pytest -m 'not croise'" -- src tests pyproject.toml @venv
etape backend-croises "backend : tests croisés" '[0-9]+ (passed|failed)' \
  ".venv/bin/python -m pytest -m croise \$(grep -l 'mark\.croise' tests/test_*.py)" \
  -- src tests pyproject.toml front/src @venv
```

La CI garde sa commande unique : le découpage ne sert qu'au cache local.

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
| `cycles_images` | les `✘` et `⚠` de `.github/scripts/cycles-images.sh` sans argument (brique images) ; code 2 du script → contrôle impossible |

Le contrôle d'un audit reprend le niveau et les options du job de CI : le `⚠` annonce ce qui la
rendra rouge.

### Contrôles du moteur

Trois contrôles que le moteur déclare lui-même, sans ligne dans le bloc PROJET. Ils ne tournent
que pour une vérification complète (`tout`, celle de fin de tâche : une cible demandée par un
agent ne les affiche pas), et chacun seulement si le dépôt a les fichiers qu'il lit (suivis ou
non suivis non ignorés, hors `node_modules`). Sans réseau, quelques millisecondes : rejoués à
chaque exécution, sans cache — une échéance dépend du jour. Lecture ligne à ligne en `python3`
standard (pas de PyYAML) : les formes courantes de YAML, pas les ancres ni `extends`. Leurs
constats sont des `⚠`, comme les autres contrôles.

| Contrôle | Constat |
|---|---|
| `dependabot-couverture` | un manifeste sans entrée `package-ecosystem` + `directory`/`directories` (globs `*` et `**` compris) qui le couvre dans `.github/dependabot.yml` ; le constat donne l'entrée à ajouter. Sans `dependabot.yml`, tous les manifestes |
| `dependabot-echeances` | une entrée `ignore` (`- dependency-name: …`) sans la ligne `# échéance : AAAA-MM-JJ — <condition de levée>` juste au-dessus (tiret cadratin), ou dont l'échéance est passée |
| `deploiement-sans-cache` | un service de `docker-compose.y(a)ml` ou `compose.y(a)ml` (racine) dont le `build:` n'a pas `pull: true` et `no_cache: true` (une forme courte `build: ./dossier` non plus) |

Manifestes et écosystème attendu :

| Fichier | `package-ecosystem` | `directory` |
|---|---|---|
| `package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml` | `npm` | son dossier |
| `uv.lock` (le `pyproject.toml` voisin est couvert avec lui) | `uv` | son dossier |
| `requirements*.txt`, `pyproject.toml` sans `uv.lock` | `pip` ou `uv` | son dossier |
| `poetry.lock`, `Pipfile.lock` | `pip` | son dossier |
| `Dockerfile*`, `*.Dockerfile` (hors `.dockerignore`) | `docker` | son dossier |
| `docker-compose*.yml`, `compose*.yml` qui ont un `image:` | `docker-compose` | son dossier |
| `.github/workflows/*.yml` | `github-actions` | `/` (ou `/.github/workflows`) |
| `.github/actions/<nom>/action.yml` | `github-actions` | `/.github/actions/<nom>` |

Pourquoi `pull` et `no_cache`, leur coût et leur limite : [convention.md](convention.md) §
« Déploiement : la prod suit la CI ». Le même compose sert en local : `docker compose up --build`
y reconstruit aussi tout.

Un dépôt qui n'en veut pas un (compose de développement seulement, rien de déployé) l'écarte
dans le bloc PROJET, raison en commentaire. `CONTROLES_EXCLUS` est lu par `controle` lui-même :
il écarte aussi bien un contrôle du projet, par son identifiant.

```bash
CONTROLES_EXCLUS=(
  deploiement-sans-cache   # compose de développement seulement, rien n'est déployé
)
```

### Ce qu'il ne fait pas

Rien qui demande des secrets (déploiement, registre d'images) : la CI reste l'arbitre. Le réseau,
seulement en contrôle (`--quotidien`, ou à chaque exécution quand le verdict doit refléter la
CI du jour : cycles de vie des images), jamais en étape — sauf les images de base et la base de
failles que tire une étape Docker. Pas d'installation de dépendances (sauf, par
`preparer-worktree.sh`, la copie propre au worktree d'une déclaration modifiée).

## `preparer-worktree.sh`

Bloc PROJET : `DEPENDANCES[<répertoire installé>]=<fichier de déclaration>`, et pour les
installations rapides `INSTALLATION[<répertoire installé>]=<commande>` (`npm ci --no-audit
--no-fund`, lancée dans le dossier parent du répertoire).

D'abord, partout (checkout principal compris, puisque `verifier.sh` l'appelle à chaque
démarrage) : sous WSL, dans un dépôt qui suit un `package.json`, `node`, `npm` et `npx` doivent
être ceux de Linux. L'un d'eux absent ou résolu sous `/mnt/` (Windows) → `✘` et sortie en
code 1 (`verifier.sh` en code 2) : le npm de Windows installerait des `node_modules`
inutilisables (binaires `.cmd`, sans bit d'exécution). Cause habituelle : un alias `default` de
nvm qui ne désigne aucune version installée (`nvm alias default` affiche `N/A`).

Puis, pour chaque entrée, dans un worktree :

- absent → lien symbolique vers celui du checkout principal (absent là aussi → `✘`, à installer
  d'abord dans main) ;
- lien cassé → `✘` ;
- copie propre au worktree installée par le script (marque `.preparer-worktree`, hash de la
  déclaration installée) → réinstallée si la déclaration change encore, reliée de nouveau à main
  si elle y revient ;
- autre installation locale (pas un lien, sans marque) → laissée telle quelle ;
- lien, déclaration différente de main (mise à jour, correctif d'audit) et commande
  d'`INSTALLATION` → lien retiré, copie propre au worktree installée (action affichée même en
  `--silencieux`) ; une installation en échec ne laisse pas de copie partielle → `✘` ;
- lien, déclaration différente de main, sans commande → `✘` : le worktree change les
  dépendances, il ne peut pas être vérifié avec celles de main. Pour `pyproject.toml`, seule la
  table `[project]` compte (une règle ruff ou pytest modifiée ne change pas le venv).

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

La skill lance la version du plugin ; `scripts/reprendre-sessions.sh`, copie sans bloc PROJET,
sert après un redémarrage, depuis un terminal, avant d'avoir rouvert une session.

## Brique images : `scanner-images.sh`, `cycles-images.sh`

Gabarits dans `modeles/images/`, copiés tels quels (sans bloc PROJET) dans `.github/scripts/`
des dépôts qui ont un Dockerfile, avec `trivy.Dockerfile` en `.github/trivy/Dockerfile`. Lancés
depuis la racine du dépôt, par la CI, par l'étape Docker et un contrôle de `verifier.sh`. Le
pourquoi : [convention.md](convention.md) § « Brique images ».

| Script | Arguments | Codes |
|---|---|---|
| `scanner-images.sh` | `<image>…` (images locales) | `0` sain ; `1` faille HIGH/CRITICAL corrigible ; `2` scan non abouti |
| `cycles-images.sh` | aucun | `0` rien à corriger (avertissements compris) ; `1` problème ; `2` vérification non aboutie, sans problème trouvé |

`scanner-images.sh` lit la version de Trivy sur la ligne `FROM aquasec/trivy:<v>@sha256:…` de
`.github/trivy/Dockerfile`, passe chaque image en archive (`docker save`) au conteneur de Trivy
(`--input`, sans socket Docker), garde la base de failles dans le volume
`trivy-cache-<dépôt>` : `<dépôt>`, le nom du dossier du checkout principal (parent de `git
rev-parse --git-common-dir`), en minuscules, hors `[a-z0-9_.-]` remplacé par `-` — un volume
par dépôt, partagé par ses worktrees (sérialisés par le verrou `--lourd`), pour que deux scans
simultanés de dépôts différents ne se disputent pas le verrou de la base. Hors d'un dépôt git :
le nom du dossier courant. Le supprimer (`docker volume rm trivy-cache-<dépôt>`, `docker volume
ls` pour le nom) libère la place ; le prochain scan retélécharge la base. `--ignore-unfixed` : une
faille sans correctif ne rougit pas.

`cycles-images.sh` :

- **Sans argument ni Docker** : chaque FROM des Dockerfile présents, suivis ou non suivis (ARG
  globaux substitués, étages nommés ignorés, `scratch` ignoré) et chaque `image:` des fichiers
  compose (`${VAR:-défaut}` : la valeur par défaut). Image officielle → produit et cycle d'après
  une table (`nginx` 1.31, `python` 3.12, `node` → `nodejs` 24, `postgres` → `postgresql` 18,
  `alpine`, `debian`, `ubuntu`, `redis`, `golang`…), distribution d'après les suffixes de
  l'étiquette (`-alpine3.22`, `-bookworm`, `-jammy`). Verdict de
  `https://endoflife.date/api/v1/products/<produit>/` : fin de vie → `✘`, sous 90 jours → `⚠`,
  sinon `✔`. Image d'éditeur ou d'un autre registre, produit hors table, étiquette sans cycle
  (`latest`, `mainline`), variable non résolue : `·`, ignorée.
- La version **dans** le cycle n'est pas contrôlée : une étiquette de cycle
  (`nginx:1.31-alpine`) désigne toujours la dernière version publiée, et une image construite
  avec `--pull` la reçoit dès que l'image officielle est republiée ; l'exiger plus tôt rendait
  la CI rouge sans correction possible.
- Dans GitHub Actions (`GITHUB_ACTIONS=true`), `::error::` et `::warning::` remplacent `✘` et
  `⚠` (annotations du run). Les pannes vont sur la sortie d'erreur ; l'étape de CI change le
  code 2 en avertissement.
- Dépend de `curl` et `python3` (lecture du JSON).

Ajouter un produit : une ligne dans `produit()` (nom d'image → produit de endoflife.date, 1 ou 2
chiffres de cycle).
