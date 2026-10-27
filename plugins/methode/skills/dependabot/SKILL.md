---
name: dependabot
description: Passe en revue les PR Dependabot ouvertes du dépôt courant — lit les notes de version des paquets mis à jour, diagnostique les CI rouges, rejoue les vérifications du projet dans un worktree isolé, corrige le code si la mise à jour l'exige, rend un verdict par PR (fusionnable / à corriger / à reporter), tient les reports dans dependabot.yml (ignores datés, jamais par commentaire ; échéances relevées), puis propose d'exécuter lui-même les actions qui en découlent (push, commentaires, squash and merge, fermetures) après accord. À utiliser dès qu'on parle de PR Dependabot, de mises à jour de dépendances en attente ou d'une CI rouge sur un bump.
argument-hint: "[n° de PR…]"
---

# Revue des PR Dependabot

Objectif : pour chaque PR Dependabot ouverte (ou seulement celles passées en argument),
comprendre ce qui change, pourquoi la CI est rouge le cas échéant, corriger si c'est à notre
portée, et rendre un verdict argumenté. Fonctionne sur n'importe quel dépôt GitHub : rien ici
n'est propre à un projet, les commandes de vérification se découvrent dans le dépôt.

**Règle d'or : rien ne sort de la machine sans accord explicite.** Push, commentaire sur une
PR (`@dependabot rebase`, etc.), relance de CI, création de label, fusion, fermeture : on les
**propose** dans le rapport final, puis on **demande** à l'utilisateur s'il veut que Claude les
exécute toutes, une partie, ou aucune (§ 7). On n'exécute que ce qui a été accepté. Lire GitHub
et committer en local dans un worktree, en revanche, se font librement.

**Pas d'accès = on demande, on ne contourne pas.** Si une action acceptée est refusée en cours
de route (refus de permission de Claude Code, classifieur du mode auto, `403` de GitHub,
protection de branche), s'arrêter tout de suite et demander à l'utilisateur quoi faire (§ 7) :
ne jamais retenter la même action par un autre outil, une autre commande ou un sous-agent.

**Un report se lit dans le dépôt, jamais seulement dans un commentaire.** Ne jamais proposer ni
poster `@dependabot ignore …` : la condition est stockée chez GitHub, invisible dans le dépôt,
et s'oublie (la majeure reportée ne revient jamais, même devenue nécessaire pour une faille). Une
majeure (ou une version) reportée devient une entrée `ignore` de `.github/dependabot.yml`, dans
l'entrée de son écosystème et de son répertoire, avec l'`update-types` le plus étroit possible
(`version-update:semver-major` plutôt que toute la dépendance), précédée **juste au-dessus** d'un
commentaire d'échéance au format exact (tiret cadratin « — ») :

```yaml
    ignore:
      # échéance : 2027-01-31 — @hubspot/ui-extensions compatible avec React 19
      - dependency-name: react
        update-types: ["version-update:semver-major"]
```

Ce commentaire est ce que vérifie le contrôle `dependabot-echeances` de `scripts/verifier.sh`
(échéance absente ou dépassée → `⚠`). L'entrée passe par un commit relu sur la base ; la PR
n'est fermée qu'ensuite, avec un commentaire qui renvoie à l'entrée (§ 7). Raison de plus : sur
une PR qui met à jour plusieurs dépendances, `@dependabot ignore <dépendance> major version` est
refusé (« only available on single-dependency pull requests », constaté).

## 0. Prérequis

```bash
gh auth status                       # sinon : s'arrêter et indiquer `gh auth login`
git rev-parse --show-toplevel        # doit être un dépôt git
gh repo view --json nameWithOwner -q .nameWithOwner   # dépôt réel (suit les redirections/transferts)
```

Noter `OWNER/REPO` tel que renvoyé par `gh repo view` : c'est lui qu'il faut utiliser dans les
appels `gh api` (le remote local peut pointer un ancien nom).

Relever aussi, dès maintenant, ce que le compte `gh` a le droit de faire et comment le dépôt
fusionne — ça conditionne les actions qu'on pourra proposer d'exécuter au § 7 :

```bash
gh api repos/OWNER/REPO --jq '{perm: .permissions, squash: .allow_squash_merge, merge: .allow_merge_commit, rebase: .allow_rebase_merge}'
gh api repos/OWNER/REPO/branches/<base>/protection 2>&1 | head -5   # 404 = pas de protection ; 403 = droits insuffisants pour la lire
```

`permissions.push` faux → pas de push, de fusion ni de fermeture possibles avec ce compte : le
dire dans le rapport au lieu de le découvrir au moment d'agir.

`gh pr edit` échoue sur les gh anciens (< 2.50 environ : erreur GraphQL « Projects (classic) is
being deprecated »). Pour les actions validées qui modifient une PR, passer par l'API REST :
labels → `gh api -X POST repos/OWNER/REPO/issues/N/labels -f 'labels[]=nom'` ; commentaire
(`@dependabot rebase`…) → `gh api -X POST repos/OWNER/REPO/issues/N/comments -f body='…'`.

## 1. Inventaire

Arguments reçus : `$ARGUMENTS`

- **Aucun argument** → traiter **toutes** les PR Dependabot ouvertes (liste ci-dessous).
- **Un ou plusieurs numéros** (`/dependabot 15`, `/dependabot 7 8 15`, `#15`, `7,8` : accepter
  espaces, virgules et `#`) → ne traiter que ces PR. Pour chacune, vérifier avec
  `gh pr view N --json state,author` qu'elle est ouverte et créée par `app/dependabot` ; sinon
  le signaler dans le rapport et passer à la suivante, sans interrompre les autres.

Sans argument :

```bash
gh pr list --state open --limit 100 \
  --json number,title,author,headRefName,mergeable,createdAt \
  --jq '[.[] | select(.author.login == "app/dependabot")]'
```

(`--author app/dependabot` et `--search author:…` ne renvoient rien avec certaines versions de
gh : filtrer en jq comme ci-dessus.)

Puis, pour chaque PR retenue :

```bash
gh pr view N --json title,body,headRefName,baseRefName,mergeable,statusCheckRollup,files,commits
```

En tirer :
- **écosystème** (préfixe de branche : `dependabot/npm_and_yarn/…`, `dependabot/pip/…`,
  `dependabot/github_actions/…`, `dependabot/docker/…`…) et **répertoire** concerné ;
- **paquets** et versions `from → to` (tableau en tête du corps de la PR pour les groupes) ;
  marquer chaque **saut de version majeure** — c'est là que se concentre le risque ;
- **état CI** (`statusCheckRollup` : nom, conclusion, `detailsUrl`) et **mergeable**
  (`CONFLICTING` → la PR a besoin d'un `@dependabot rebase` avant tout le reste).

Repérer aussi les **PR qui se recoupent** (ex. un groupe qui contient déjà un paquet ayant sa
propre PR majeure, ou plusieurs PR GitHub Actions qui touchent le même workflow) : les traiter
ensemble dans le verdict.

### Reports en place

À chaque passage, même avec des numéros de PR en argument :

1. **Ignores posés par commentaire** (hors dépôt) :

   ```bash
   gh api "repos/OWNER/REPO/issues/comments?per_page=100" --paginate \
     --jq '.[]|select(.user.login!="dependabot[bot]")|select(.body|test("@dependabot ignore"))
           |{pr: (.issue_url|split("/")|last), date: .created_at, auteur: .user.login, body}'
   ```

   Pour chacun : la PR d'origine (`gh pr view <pr> --json title,body,state`) donne la dépendance
   et la version. Proposer de le reporter dans `dependabot.yml` comme ci-dessus (échéance et
   condition de levée à faire valider par l'utilisateur), commit dans un worktree. **Une fois ce
   commit poussé sur la base par l'utilisateur**, et seulement alors (sinon Dependabot rouvrirait
   aussitôt la mise à jour), proposer de retirer la condition stockée chez GitHub par un
   commentaire sur la PR d'origine. Syntaxe de la documentation GitHub (« Dependabot pull request
   comment commands ») :
   - `@dependabot show <dependency name> ignore conditions` — liste les conditions stockées
     (tableau en commentaire) : à lancer d'abord, pour lever la bonne ;
   - `@dependabot unignore <dependency name>` — retire toutes les conditions de la dépendance ;
   - `@dependabot unignore <dependency name> <ignore condition>` — n'en retire qu'une (ex.
     `@dependabot unignore express [< 1.9, > 1.8.0]`) ;
   - `@dependabot unignore *` — toutes celles du groupe.

   GitHub précise qu'un `unignore` ferme la PR courante et en ouvre une nouvelle avec les mises à
   jour désormais permises : l'entrée de `dependabot.yml` doit donc déjà couvrir la version
   reportée. Ces commentaires sont des actions sortantes : proposées au § 6, exécutées au § 7
   sur accord.
2. **Ignores de `dependabot.yml`** : relever chaque entrée `ignore` et son commentaire
   d'échéance. Proposer de **lever** (retirer l'entrée, commit relu) celles dont l'échéance est
   dépassée ou dont la condition de levée est remplie — vérifier la condition plutôt que
   l'attendre : la dépendance bloquante a-t-elle publié une version compatible (`gh release
   list`, `npm view <paquet> peerDependencies`, notes de version) ? Une entrée sans commentaire
   d'échéance : en proposer un. Une échéance dépassée dont la condition n'est pas remplie : la
   reporter, avec une nouvelle date et la raison, plutôt que la laisser expirer en silence.

Avec plus de 2 PR à analyser en profondeur, déléguer chaque PR à un sous-agent
(`general-purpose`) avec les étapes 2 à 5 ci-dessous et le contexte de l'étape 1, puis agréger.
Les PR sans CI rouge ni saut majeur peuvent rester dans le fil principal.

## 2. Notes de version

Source principale : le corps de la PR — Dependabot y embarque, dans des `<details>`, les
release notes, le changelog et les commits de chaque paquet. Si c'est tronqué ou absent
(fréquent sur les gros groupes) et qu'il y a un saut majeur ou une CI rouge, aller chercher
la source :

```bash
gh release list -R org/paquet --limit 30
gh release view vX.Y.Z -R org/paquet
gh api repos/org/paquet/contents/CHANGELOG.md -q .content | base64 -d | sed -n '1,200p'
```

(L'URL du dépôt amont est dans le lien du paquet, dans le tableau de la PR.)

Chercher, entre `from` exclu et `to` inclus :
- **breaking changes**, APIs supprimées ou renommées, comportements par défaut modifiés ;
- **version minimale de runtime** (Node, Python, navigateur, runner GitHub) ;
- **dépréciations** qui produiront des warnings ;
- **correctifs de sécurité** (un argument pour fusionner vite) ;
- pour les **GitHub Actions** : inputs/outputs renommés, nouveau runtime (`node24`…), version
  minimale du runner, changement de comportement par défaut (cache, credentials persistés…).

Résumer en 1–3 lignes par paquet ; ne détailler que ce qui touche réellement le code du
dépôt (vérifier par `grep` que l'API concernée est utilisée avant de la signaler).

## 3. Diagnostic de la CI rouge

Pour chaque check en échec, récupérer le log. `gh run view RUN --log-failed` renvoie un
résultat vide sur certaines versions de gh ; la voie fiable est l'API des jobs (l'ID du job
est le dernier segment de `detailsUrl` : `…/actions/runs/RUN/job/JOB`) :

```bash
gh run view RUN                      # quelles étapes ont échoué
gh api repos/OWNER/REPO/actions/jobs/JOB/logs > "$SCRATCH/job-JOB.log"
grep -nE '##\[error\]|FAIL|Error|error:|✗|×|AssertionError|Traceback' "$SCRATCH/job-JOB.log" | head -60
```

(Écrire les logs dans le répertoire scratchpad de la session, puis lire autour des lignes
trouvées.) Classer la cause — c'est le cœur du verdict :

| Cause | Comment la reconnaître | Suite |
|---|---|---|
| **Régression due au bump** | échoue sur la PR, passe sur la base ; l'erreur touche un paquet mis à jour | reproduire puis corriger (§ 4–5) |
| **Déjà rouge sur la base** | le dernier run de la branche de base échoue pareil (`gh run list -b main -L 5`) | pas la faute de la PR ; le signaler, corriger sur la base séparément |
| **Flaky / infra** | timeout réseau, runner, rate-limit, test non déterministe qui passe en relance | proposer une relance (`gh run rerun RUN --failed`) |
| **Audit de sécurité** | `npm audit` / `pip-audit` / équivalent signale une CVE | la PR l'a-t-elle introduite, ou existait-elle déjà ? une autre PR la corrige-t-elle ? |
| **Conflit / base périmée** | `mergeable: CONFLICTING`, ou la base a changé le fichier depuis | proposer `@dependabot rebase` |
| **Contrat / fichier généré** | un contrôle « fichier généré à jour » échoue (types OpenAPI, lockfile, snapshot) | régénérer avec la commande du projet |

Pour trancher « régression vs déjà rouge », comparer avec le dernier run de la base :
`gh run list -b <base> -w <workflow> -L 5 --json databaseId,conclusion,headSha`.

## 4. Vérifications locales (worktree isolé)

Ne **jamais** basculer le répertoire de travail de l'utilisateur sur la branche de la PR : il
peut contenir des modifications en cours, et réinstaller les dépendances en place casserait son
environnement. Travailler dans un worktree jetable, dans le scratchpad de la session :

```bash
git fetch origin <headRefName>
git worktree add "$SCRATCH/dependabot-prN" origin/<headRefName>   # HEAD détaché, c'est voulu
```

### Découvrir les vérifications du projet

Dans cet ordre, s'arrêter dès qu'on a une liste fiable :
1. `CLAUDE.md` / `AGENTS.md` (racine et sous-dossiers touchés) — sections tests, lint,
   vérifications « si une dépendance a changé ». **Elles font foi**, y compris les contrôles
   conditionnels (audit de dépendances, régénération de types…).
2. Un script qui rejoue la CI (`scripts/test-all.sh`, `make ci`, `just ci`, `task ci`…).
3. Les workflows CI (`.github/workflows/*.yml`) — reproduire les étapes du job concerné.
4. À défaut : scripts `package.json` (`lint`, `test`, `build`, typecheck), `pyproject.toml`
   (pytest, ruff/mypy…), `Makefile`.

Ne lancer que ce qui concerne l'écosystème de la PR (un bump npm du frontend → vérifications
frontend), plus tout contrôle transverse que les instructions du projet imposent sur un
changement de dépendance.

### Installer dans le worktree

Les dépendances doivent être celles de la PR, installées **dans le worktree** :
- npm : `npm ci` dans le répertoire concerné (pnpm/yarn : `--frozen-lockfile`). Charger nvm si
  présent (`. ~/.nvm/nvm.sh`) — sous WSL, éviter le `node.exe` Windows. Si le dépôt a
  `scripts/preparer-worktree.sh` et que son bloc PROJET déclare l'`INSTALLATION` de ce
  `node_modules`, il le fait de lui-même pour un lockfile différent de main ; sinon, un
  `node_modules` qui est un lien vers main se retire d'abord (`unlink`, jamais `rm -r`) : `npm ci`
  à travers le lien réinstallerait celles de main.
- Python : venv neuf dans le worktree (`python -m venv .venv && .venv/bin/pip install -e ".[dev]"`
  ou `uv sync`, selon le projet). Ne pas réutiliser un venv du dépôt principal installé en
  `-e` : il importerait le code du dépôt principal, pas celui du worktree.
- Si le script de CI du projet cherche un venv/outil à un emplacement précis, le créer là
  (relatif au worktree).

### GitHub Actions

Une mise à jour d'action ne se teste pas en local : la CI de la PR **est** le test. Vérifier en
plus, dans les workflows, les inputs utilisés contre les notes de version (inputs supprimés ou
renommés, nouveaux défauts), et la cohérence entre les PR d'actions ouvertes en parallèle.

### Lancer et consigner

Lancer les vérifications, consigner chaque résultat (commande, vert/rouge, extrait d'erreur).
Si la CI était rouge, **reproduire d'abord l'échec en local** avant toute correction ; un échec
non reproductible oriente vers flaky/infra ou un écart d'environnement (version de Node/Python
de la CI vs locale : la vérifier dans le workflow).

## 5. Correction

Corriger quand la cause est une régression due au bump et que le correctif est raisonnable
(adaptation à une API renommée, typage plus strict, test qui reposait sur un détail
d'implémentation, config d'outil à migrer…).

- **Comprendre avant de corriger** : relier l'échec à une ligne précise des notes de version
  ou du diff du paquet. Pas de correctif « qui fait passer » sans explication.
- **Ne pas affaiblir les contrôles** pour obtenir du vert : pas de test désactivé/skippé, pas
  d'assertion relâchée, pas de règle de lint coupée, pas d'`ignore` d'audit, pas d'épinglage à
  l'ancienne version présenté comme une correction. Si c'est la seule issue, c'est un verdict
  **à reporter**, pas une correction.
- Respecter les conventions du projet (style, format, commentaires) et relancer **toutes** les
  vérifications de l'étape 4, pas seulement celle qui échouait.
- Committer en local dans le worktree (message clair : quoi, et quel changement amont
  l'impose), avec l'attribution de commit prévue par la session.

**Où le correctif doit atterrir** — à préciser dans le rapport :
- correctif **compatible avec l'ancienne et la nouvelle version** → mieux vaut le passer sur la
  branche de base (PR ou commit séparé), puis `@dependabot rebase` : Dependabot continue de
  gérer sa PR ;
- correctif **qui exige la nouvelle version** → commit poussé sur la branche Dependabot. À
  savoir : dès qu'un commit tiers est poussé, Dependabot **cesse de rebaser/mettre à jour**
  cette PR ; c'est acceptable si on fusionne rapidement.

Le push lui-même attend l'accord de l'utilisateur (règle d'or, § 7).

## 6. Verdict et rapport

Un verdict par PR :
- **Fusionnable** : CI verte (ou rouge pour une cause étrangère à la PR et démontrée), vérifs
  locales vertes, pas de breaking change qui touche le code.
- **À corriger** : régression comprise ; correctif prêt dans le worktree (ou décrit
  précisément s'il dépasse le raisonnable sans validation). Indiquer où il doit atterrir.
- **À reporter** : breaking change qui demande un vrai chantier, version amont trop fraîche ou
  connue comme buggée, incompatibilité avec une autre contrainte du projet (runtime, paquet
  tiers pas encore compatible). Proposer la suite : laisser ouverte, ou reporter — entrée
  `ignore` dans `dependabot.yml` avec son commentaire d'échéance (voir la règle en tête),
  commitée dans un worktree, puis fermeture de la PR — appliqué seulement au § 7, s'il est
  accepté. Jamais `@dependabot ignore …`.

Format du rapport final (en français, concis) :

1. Tableau récapitulatif : `PR | Paquets (majeures en gras) | CI | Vérifs locales | Verdict`,
   puis les reports en place (§ 1) : ignores par commentaire à reprendre, ignores de
   `dependabot.yml` à lever ou à reporter.
2. Par PR, quelques lignes : ce qui change d'important, cause de la CI rouge le cas échéant
   (avec la ligne d'erreur clé), correctif fait (fichiers, chemin du worktree, hash du commit
   local) ou à faire, raison du verdict.
3. **Actions proposées**, numérotées, dans l'ordre d'exécution : push du correctif,
   `@dependabot rebase`, relance de CI, squash and merge (dans quel ordre si les PR se
   recoupent), ajout ou levée d'`ignore` dans `dependabot.yml` (commit à pousser par
   l'utilisateur), fermeture avec son commentaire, `@dependabot unignore` des reports repris
   dans `dependabot.yml` (§ 1), création de labels manquants signalés par Dependabot… Pour
   chaque commentaire, donner le texte exact qui sera posté.
   Signaler les actions que le compte `gh` ne peut pas faire (§ 0).

Puis passer au § 7 sans attendre une relance de l'utilisateur.

## 7. Exécution des actions

### Demander

Juste après le rapport, poser la question avec l'outil de question à choix
(`AskUserQuestion`) — pas une simple phrase en fin de rapport :

- **Tout exécuter** — Claude enchaîne toutes les actions proposées, dans l'ordre du rapport ;
- **Choisir les actions** — seconde question à choix multiples listant les actions (au-delà
  de 4, les regrouper par type : « fusions », « fermetures », « commentaires », « push ») ;
- **Rien, je m'en occupe** — on s'arrête là ; le rapport contient déjà les commandes et les
  textes de commentaire à reprendre.

S'il n'y a aucune action proposée, ne pas poser la question.

### Exécuter

- **Revérifier l'état avant chaque action** (`gh pr view N --json state,mergeable,headRefOid,statusCheckRollup`) :
  la situation bouge pendant l'exécution. En particulier, un push sur la base qui modifie
  `.github/dependabot.yml` relance Dependabot, qui peut **fermer, remplacer ou ouvrir** des PR
  (une PR de groupe fermée « updatable in another way » et recréée sous un nouveau numéro,
  une PR fermée parce que le paquet est désormais ignoré). Après un tel push, relister les PR
  Dependabot ouvertes ; une PR remplaçante n'a pas été auditée : comparer son tableau de
  paquets avec celui de l'ancienne et passer les paquets nouveaux par les § 2 à 4 avant de la
  fusionner, ou demander à l'utilisateur si l'écart n'est pas trivial.
- **Fusion** : seulement si la CI de la PR est verte sur son dernier commit (attendre la fin
  des checks avec `gh pr checks N --watch`, en tâche de fond si c'est long, après un rebase ou
  un push). Méthode : squash and merge si le dépôt l'autorise (§ 0) — `gh pr merge N --squash` ;
  sinon la méthode autorisée, en le signalant. Jamais `--admin` ni rien qui contourne une
  protection de branche.
- **Rebase** : commenter `@dependabot rebase`, puis attendre que Dependabot pousse et que la CI
  repasse avant de fusionner. Une PR périmée de plus de 30 jours n'est plus rebasée
  automatiquement mais l'est toujours sur commentaire.
- **Fermeture** : avec un commentaire qui en donne la raison. Verdict « à reporter » : d'abord
  l'entrée `ignore` (avec son échéance) commitée et poussée sur la base, puis fermeture avec un
  commentaire qui y renvoie, sans commande Dependabot — ex. « Reporté : entrée `ignore` de
  `react` (majeure) dans `.github/dependabot.yml`, échéance 2027-01-31, levée quand
  `@hubspot/ui-extensions` accepte React 19 (commit abc1234). » (Un nom de paquet à `@` va
  entre backticks : nu, GitHub notifierait le compte du même nom.) Jamais `@dependabot ignore …`
  (règle en tête). Si l'entrée n'est pas encore poussée, laisser la PR ouverte : la fermer
  seule ne reporte rien, Dependabot la recrée à la prochaine version.
- **Unignore** : seulement une fois l'entrée correspondante présente sur la base ; commencer par
  `@dependabot show <dependency name> ignore conditions`, puis `@dependabot unignore …` (§ 1).
  Dependabot ferme la PR où le commentaire est posté et en ouvre une autre si une mise à jour
  est permise : la relister et l'auditer comme une PR remplaçante.
- **Push sur la base** : avance rapide depuis le worktree (`git push origin HEAD:<base>`),
  jamais `--force`. Ne pas toucher au répertoire de travail ni à la branche locale de
  l'utilisateur.
- En cas d'échec d'une action (CI rouge après rebase, conflit, nouvelle PR qui diffère), ne pas
  improviser : marquer l'action « non faite », continuer les actions indépendantes, et
  revenir vers l'utilisateur à la fin.

### Si l'accès manque

Dès qu'une action est refusée — refus de permission de Claude Code ou du classifieur du mode
auto, `403`/`Resource not accessible` de GitHub, push rejeté par une protection de branche —
**s'arrêter** (y compris pour les lectures qui ne servent qu'à poursuivre cette action) et
demander à l'utilisateur quoi faire avec `AskUserQuestion`, en nommant l'action bloquée et la
cause exacte du refus :

- **J'autorise** — l'utilisateur ajoute une règle de permission (ex. `Bash(gh pr:*)`,
  `Bash(gh api:*)`), sort du mode auto ou approuve la prochaine demande ; reprendre alors là
  où on s'était arrêté, en revérifiant l'état ;
- **Je le fais moi-même** — donner la liste exacte des actions restantes (commandes `gh` prêtes
  à copier, textes de commentaire, ordre) ;
- **Abandonner le reste** — s'arrêter, et le noter dans le bilan.

Ne jamais contourner un refus : pas de reformulation de la commande, pas d'autre outil ou
interpréteur, pas de sous-agent pour faire la même chose.

### Bilan

Terminer par un bilan court : action par action, **faite** (lien, hash ou numéro) / **non faite**
(raison) / **changée en route** (ex. PR remplacée par Dependabot), et ce qui reste à faire.

## 8. Nettoyage

Une fois les actions exécutées (ou abandonnées), supprimer les worktrees
(`git worktree remove "$SCRATCH/dependabot-prN"` ; `git worktree prune`) et les branches
locales temporaires déjà poussées. Garder un worktree tant qu'il contient un correctif non
poussé, et le dire dans le bilan. Le scratchpad peut être vidé entre deux tours : si un
worktree a disparu, `git worktree prune` puis le recréer depuis sa branche locale.
