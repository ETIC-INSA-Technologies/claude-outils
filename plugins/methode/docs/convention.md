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
   diff) → `/simplify` puis `/code-review medium`. Dans le doute, le circuit complet.
5. **Commit sur la branche**, fichiers listés un par un (`git add <fichiers>`, jamais `-A`).
6. **Question de fusion** au responsable : « Fusionner `<branche>` dans main ? », avec le résumé,
   le niveau de relecture et la dernière ligne de `verifier.sh`.
7. **Fusion en squash sur accord** : un seul commit par tâche sur `main`, `verifier.sh` une fois
   après la fusion, puis suppression du worktree et de la branche (`git branch -D`).
8. **Jamais de push.** Un push sur `main` peut partir en production ; c'est le responsable qui
   pousse.

Sous-agents : `methode:implementeur` pour modifier du code (il travaille dans son propre worktree
et commite sur sa branche), `methode:auditeur` pour un audit en lecture seule. La session fusionne
la branche de chaque agent dans la sienne dès son rapport, revérifie, supprime le worktree de
l'agent, puis termine la tâche comme ci-dessus.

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
- **Travail en parallèle** : le cycle ci-dessus, avec le prénom du responsable.
- **Conduite** : fin de tour, ne pas élargir la demande, Edit/Write plutôt que scripts, secrets.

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
  Dockerfile oublié laisse une image de base sur une branche morte sans que rien ne le dise.
- **Un report est une entrée datée du dépôt.** Jamais `@dependabot ignore …` en commentaire de
  PR : la condition reste chez GitHub, invisible, et s'oublie. Une version reportée = une entrée
  `ignore` de `dependabot.yml`, `update-types` le plus étroit possible, précédée de
  `# échéance : AAAA-MM-JJ — <condition de levée>`, dans un commit relu. `/methode:dependabot`
  relève à chaque passage les ignores par commentaire à reprendre et les échéances passées ou
  dont la condition est remplie.
- **La prod se reconstruit sans cache.** Chaque service `build:` du compose déployé a
  `pull: true` et `no_cache: true` : ni image de base périmée, ni couche de mise à jour du
  système en cache.

## Ce qui reste propre à chaque projet

- Les skills et agents qui ne servent qu'à lui (démo locale, déploiement, agent de navigateur
  connecté à un service) : dans son `.claude/skills/` et `.claude/agents/`, versionnés.
- Les scripts métier (tests de migration, démo) que `verifier.sh` appelle.
- `.claude/settings.local.json` (non versionné) : chemins propres au poste.
