# Convention de la méthode

Ce qu'un dépôt doit fournir pour que les agents et skills du plugin `methode` y fonctionnent, et
le cycle de travail qu'ils supposent. `/methode:initialiser-methode` met un dépôt en conformité.

## Le cycle d'une tâche

1. **Worktree depuis `main`.** Toute tâche qui modifie du code se fait dans un worktree git, sur
   sa propre branche. Plusieurs sessions et sous-agents travaillent ainsi en même temps sans se
   marcher dessus ; `main` reste un arbre partagé où l'on ne fait que lire, fusionner et commiter
   des squashs.
2. **Dépendances partagées.** `scripts/preparer-worktree.sh` relie au checkout principal les
   dépendances installées (venv, `node_modules`) au lieu de les réinstaller. Rien ne s'installe
   jamais à la main depuis un worktree : ce serait dans celles de `main`. Seule exception, faite
   par le script : une déclaration modifiée par la tâche (un `package-lock.json`) reçoit une
   copie propre au worktree, si le bloc PROJET en donne la commande (`npm ci`).
3. **Vérification locale.** `scripts/verifier.sh` rejoue la CI, étape par étape, et ne relance
   que ce dont les entrées ont changé. On lit sa **dernière ligne**.
4. **Relecture selon le risque.** Diff petit sans changement de contrat → `/code-review low`.
   Sinon (route, schéma, contrat, migration, action irréversible, intégration externe, auth, gros
   diff) → `/simplify` puis `/code-review medium`. Dans le doute, le circuit complet. Les
   réponses ne disent ni le niveau retenu ni pourquoi.
5. **Commit sur la branche**, fichiers listés un par un (`git add <fichiers>`, jamais `-A`).
6. **Question de fusion** au responsable : « Fusionner `<branche>` dans main ? », avec le résumé
   et la dernière ligne de `verifier.sh`.
7. **Fusion en squash sur accord** : un seul commit par tâche sur `main`, `verifier.sh` une fois
   après la fusion, puis suppression du worktree et de la branche (`git branch -D`).
8. **Jamais de push.** Un push sur `main` peut partir en production ; c'est le responsable qui
   pousse.

Sous-agents : `methode:implementeur` pour modifier du code (il travaille dans son propre worktree
et commite sur sa branche), sur Sonnet sauf `model: "opus"` passé à l'appel ; `general-purpose`
pour un audit sans correction (consigne de ne rien modifier, constats vérifiés). La session fusionne la branche de chaque agent dans la sienne
dès son rapport, revérifie, supprime le worktree de l'agent, puis termine la tâche comme ci-dessus.

**Ce qui s'impose sans être écrit** : le hook `PreToolUse` du plugin (`hooks/garde_fous.py`,
détail dans le README du dépôt) refuse ce que les étapes 1, 2, 5 et le checkout principal
partagé interdisent, et soumet tout push ou `gh pr merge` à l'accord du responsable (étape 8).
Une règle qu'un hook peut contrôler s'y ajoute plutôt qu'au `CLAUDE.md`.

## Ce que le dépôt fournit

### `scripts/verifier.sh`

Interface sur laquelle comptent les agents, la relecture et la fusion :

| Élément | Contrat |
|---|---|
| Arguments | `[cible…]` (défaut `tout`), `--force` (ignore le cache), `--corriger` (formateurs d'abord ; refusé sur le checkout principal) |
| Dernière ligne | `✔ Tout est vert : …`, `⚠ Vert, mais : <réserves>`, ou `✘ <n> étape(s) en échec …` |
| Code de sortie | `0` vert (même avec `⚠`) ; `1` échec ; `2` usage ou dépendances divergentes de main ; `3` étape non jouée d'une cible demandée explicitement |
| Journaux | un par étape en échec, chemin affiché, sous le répertoire git du worktree |
| Effets | aucun hors du dépôt ; une étape `--ecrit` peut régénérer des fichiers suivis (signalé par `⚠`) |

Partir du gabarit du plugin : le moteur (cache, verrous, bilan) est commun, seul le bloc PROJET
change d'un dépôt à l'autre. Détail : [scripts.md](scripts.md).

### `scripts/preparer-worktree.sh`

`[--silencieux]` ; code `0` si tout est relié (ou installé, pour une déclaration modifiée dont
le bloc PROJET donne la commande) et conforme, `1` sinon. Sans effet sur le checkout principal. Appelé par `verifier.sh` à chaque démarrage et par `implementeur` au sien. Un dépôt
sans dépendances installées garde le gabarit avec un tableau vide.

### `scripts/reprendre-sessions.sh`

`[--liste]`, depuis la racine du dépôt. Copie telle quelle du script de
`/methode:reprendre-sessions`, pour rouvrir depuis un terminal les sessions restées dans des
worktrees. Remplacé en entier par `/methode:initialiser-methode mise-a-jour`.

### `CLAUDE.md`

Trois sections tirées de `modeles/CLAUDE-methode.md` :

- **Tests et vérifications** : les cibles de `verifier.sh`, et pour chaque écosystème la commande
  qui teste **un seul fichier** (dossier, interpréteur) — c'est ce que lisent les agents pour
  itérer.
- **Travail en parallèle** : le cycle ci-dessus ; la personne qui valide et pousse y est
  « l'utilisateur », jamais nommée.
- **Conduite** : fin de tour (l'attendu du responsable d'abord), reprise, ne pas élargir la demande, Edit/Write plutôt que scripts, secrets.

Le reste du `CLAUDE.md` (documents de référence, pièges de la stack, exploitation) est propre au
projet. S'il demande de tenir des documents à jour « dans le même commit », `implementeur` le fait.

### `.claude/settings.json` (versionné)

- `worktree.baseRef: "head"` : un worktree de sous-agent part du HEAD de la session qui le lance
  (sa branche de tâche), pas de `origin/main`.
- Permissions `git merge`, `git worktree list`, `git worktree remove`, `git branch -D` : la fusion
  et le nettoyage sans demande à chaque commande.
- `extraKnownMarketplaces` + `enabledPlugins` : déclarent le plugin, pour que quiconque clone le
  dépôt l'obtienne (voir le README du dépôt claude-outils).

## Dépendances surveillées, reports datés

Objectif : une CI verte sur le dernier push vaut une prod sans faille connue, qui tourne les
versions testées. Trois règles, que `scripts/verifier.sh` contrôle lors d'une vérification
complète (contrôles du moteur, [scripts.md](scripts.md#contrôles-du-moteur)) :

- **Tout manifeste est surveillé par Dependabot.** Lockfiles, Dockerfiles, compose, workflows :
  chacun a son entrée `package-ecosystem` + `directory` dans `.github/dependabot.yml`. Un
  Dockerfile oublié laisse une image de base sur une branche morte sans que rien ne le dise
  (celui de Trivy, `.github/trivy/Dockerfile`, compris : § « Brique images »).
- **Un report est une entrée datée du dépôt.** Jamais `@dependabot ignore …` en commentaire de
  PR : la condition reste chez GitHub, invisible, et s'oublie. Une version reportée = une entrée
  `ignore` de `dependabot.yml`, `update-types` le plus étroit possible, précédée de
  `# échéance : AAAA-MM-JJ — <condition de levée>`, dans un commit relu. `/methode:dependabot`
  relève à chaque passage les ignores par commentaire à reprendre et les échéances passées ou
  dont la condition est remplie.
- **La prod se reconstruit sans cache.** Chaque service `build:` du compose déployé a
  `pull: true` et `no_cache: true` : ni image de base périmée, ni couche de mise à jour du
  système en cache (pourquoi, coût et limite : § « Déploiement : la prod suit la CI »).

## Brique images (dépôt qui a un ou plusieurs Dockerfile)

Objectif : **une CI verte sur le dernier push dit que les images ne portent aucune faille connue
corrigée**. Les audits de dépendances (`npm audit`, `pip-audit`) ne voient que les lockfiles ;
ce que l'image de base apporte (paquets Debian ou Alpine, nginx, Python, Node) leur échappe.
`/methode:initialiser-methode` installe la brique (gabarits : `modeles/images/`) :

| Fichier du dépôt | Rôle |
|---|---|
| `.github/scripts/scanner-images.sh` | scan Trivy des images construites : failles HIGH/CRITICAL qui ont un correctif ; codes 0, 1 faille, 2 panne |
| `.github/trivy/Dockerfile` | la version de Trivy, épinglée **par digest** sur une ligne FROM que Dependabot met à jour |
| `.github/scripts/cycles-images.sh` | cycles de vie des images de base (endoflife.date), lus sur les étiquettes, sans Docker ; codes 0, 1 problème, 2 panne |

- **Trivy en conteneur, par digest**, l'image passée en archive (`docker save`, `--input`) :
  pas de socket Docker dans le conteneur. En mars 2026, des étiquettes de l'image Trivy ont été
  remplacées par un voleur d'identifiants ; une image référencée par digest n'était pas touchée.
  **Jamais `aquasecurity/trivy-action`**, qui télécharge Trivy par étiquette.
- **L'angle mort de Trivy** : il ne juge que les paquets que la distribution rattache à sa base.
  nginx des images officielles `nginx:*-alpine` vient de nginx.org : `nginx:1.27-alpine` (1.27.5,
  branche morte, vulnérable) ne remonte que des failles de bibliothèques, aucune de nginx.
  `cycles-images.sh` juge le logiciel lui-même : cycle en fin de vie → échec, fin de vie sous
  90 jours → avertissement. La version **dans** le cycle n'est pas contrôlée : une étiquette de
  cycle (`nginx:1.31-alpine`) désigne toujours la dernière version publiée, et une image
  construite avec `--pull` la reçoit dès que l'image officielle est republiée. Exiger plus tôt
  la dernière version rendait la CI rouge sans correction possible.
- **Étage système** dans chaque Dockerfile (étage final) : `apt-get upgrade` ou `apk upgrade`,
  dans un étage nommé `systeme` dont hérite l'étage final. Les correctifs de la distribution
  publiés depuis la dernière reconstruction de l'image de base entrent dans l'image ; sans eux,
  le scan reste rouge tant que l'amont n'a pas republié. Étage à part pour qu'un build local le
  rejoue seul (`docker build --pull --no-cache-filter systeme`).
- **CI** : dans le job qui construit les images, un scan Trivy par image puis le contrôle des
  cycles (endoflife.date injoignable : avertissement seulement, une fin de vie s'annonçant 90
  jours à l'avance) ; ce job et les audits tournent aussi **un matin sur deux** (`schedule`,
  `*/2` : les jours impairs, le 31 puis le 1 deux passages de suite), pour qu'une faille ou une
  fin de vie publiée entre deux commits se voie sous deux jours. Le runner n'a aucun cache : il
  construit sur les images de base du jour.
- **`verifier.sh`** : le contrôle des cycles (réseau, quelques secondes, sans Docker) joué à
  chaque exécution, sans `--quotidien` : une fin de vie publiée depuis la veille est vue, une
  panne réseau signalée ; le scan dans l'étape Docker qui construit les images, **sur demande
  seulement** (`verifier.sh images`, option `--sur-demande`) : plusieurs minutes, que ni une
  vérification complète ni `--force` ne paient. Le test complet des images à jour est celui de
  la CI, à chaque push et au passage planifié.
- **Dependabot** : une entrée `docker` couvre le dossier de chaque Dockerfile et
  `/.github/trivy` ; le contrôle `dependabot-couverture` du moteur signale celui qui manque
  (§ « Dépendances surveillées, reports datés »).

## Déploiement : la prod suit la CI

La CI construit sans cache, sur les images de base du jour. Le serveur qui reconstruit le compose
(Dokploy : `docker compose up --build` à chaque déploiement) garde, lui, son cache : l'étiquette
`nginx:1.31-alpine` y désigne l'image tirée la première fois, et la couche `apk upgrade` est
reprise telle quelle tant que la ligne du Dockerfile ne change pas. La CI juge alors une image
que la prod n'a pas : verte, elle ne dit rien de ce qui tourne.

Chaque service **construit** du `docker-compose.yml` déclare donc :

```yaml
services:
  front:
    build:
      context: ./front
      pull: true       # image de base du jour, comme le runner de la CI
      no_cache: true   # étage système rejoué : correctifs Debian/Alpine du jour
```

Le contrôle `deploiement-sans-cache` du moteur de `verifier.sh` signale un service qui ne le fait
pas ; un dépôt dont le compose ne sert qu'au développement l'écarte (`CONTROLES_EXCLUS`,
[scripts.md](scripts.md#contrôles-du-moteur)).

- **Coût** : chaque déploiement reconstruit toutes les couches (installation des dépendances,
  build du front) — quelques minutes de plus, et du téléchargement. C'est le prix d'une image
  identique à celle que la CI a jugée.
- **Limite** : la prod n'a que l'image de son dernier déploiement. Un correctif publié depuis
  entre dans la CI planifiée (qui reste verte), pas dans la prod tant qu'on ne redéploie pas :
  redéployer sans commit (« Redeploy » dans Dokploy) après un passage planifié rouge puis
  corrigé, et à un intervalle régulier choisi par le responsable. Pas de déploiement déclenché
  par la CI.
- **Vérification sur le serveur**, depuis le clone du dépôt que le déploiement utilise, sur les
  images en service (`docker ps` pour leurs noms) :
  - `docker image inspect --format '{{.Created}}' <image>` : date de construction ;
  - `bash .github/scripts/cycles-images.sh` : cycles de vie des images de base, même verdict
    que la CI ;
  - `bash .github/scripts/scanner-images.sh <image>` : le scan Trivy de la CI, sur l'image
    réellement en service.

## Ce qui reste propre à chaque projet

- Les skills et agents qui ne servent qu'à lui (démo locale, déploiement, agent de navigateur
  connecté à un service) : dans son `.claude/skills/` et `.claude/agents/`, versionnés.
- Les scripts métier (tests de migration, démo) que `verifier.sh` appelle.
- `.claude/settings.local.json` (non versionné) : chemins propres au poste.
