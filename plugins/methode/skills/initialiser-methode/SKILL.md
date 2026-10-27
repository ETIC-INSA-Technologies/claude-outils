---
name: initialiser-methode
description: Installe la méthode de travail du plugin methode dans le dépôt courant — scripts/verifier.sh et scripts/preparer-worktree.sh adaptés à sa stack et à sa CI, scripts/reprendre-sessions.sh, sections « Tests et vérifications », « Travail en parallèle » et « Conduite » du CLAUDE.md, .claude/settings.json qui déclare le plugin. Aussi pour mettre à jour le moteur de ces scripts dans un dépôt déjà initialisé.
argument-hint: "[mise-a-jour]"
---

# Initialiser la méthode dans un dépôt

La convention à respecter est décrite dans `${CLAUDE_PLUGIN_ROOT}/docs/convention.md`, les
scripts dans `${CLAUDE_PLUGIN_ROOT}/docs/scripts.md` : les lire d'abord. Gabarits :
`${CLAUDE_PLUGIN_ROOT}/modeles/`.

Rien n'est commité ni poussé par ce skill : il prépare les fichiers, les vérifie et les montre.

## 0. État des lieux

- `git rev-parse --show-toplevel` (sinon s'arrêter : pas un dépôt git), branche par défaut
  (`main` attendu ; si c'est une autre, l'utiliser partout à la place de `main` et le dire).
- Arbre propre (`git status --porcelain`) ; sinon demander s'il faut continuer.
- Ce qui existe déjà : `CLAUDE.md`, `.claude/settings.json`, `scripts/verifier.sh`,
  `scripts/preparer-worktree.sh`, `scripts/reprendre-sessions.sh`, `.claude/agents/`,
  `.claude/skills/`.
- La stack et la CI : `.github/workflows/*.yml` (ou autre CI), `package.json`, `pyproject.toml`,
  `Makefile`, lockfiles ; où sont installées les dépendances (`.venv`, `node_modules` à la racine
  ou dans des sous-dossiers) — elles doivent être ignorées par git.

`$ARGUMENTS` = `mise-a-jour` : ne faire que les étapes 2 bis et 2 ter, puis 5.

## 1. `scripts/preparer-worktree.sh`

Copier le gabarit, puis remplir le bloc PROJET : une entrée `DEPENDANCES` par répertoire de
dépendances installé, associé au fichier qui déclare ces dépendances (`pyproject.toml`,
`package-lock.json`, `uv.lock`…). Un projet sans dépendances installées garde un tableau vide.
`INSTALLATION` : pour chaque `node_modules` (installation de quelques secondes), `npm ci
--no-audit --no-fund` (pnpm, yarn : leur installation `--frozen-lockfile`) ; pas de venv (trop
lent, et un venv éditable importerait le code de main). `chmod +x`.

## 2. `scripts/verifier.sh`

Copier le gabarit, puis remplir le bloc PROJET **à partir de la CI** (c'est elle qui fait foi) :

- une cible par job ou groupe cohérent de la CI (`backend`, `front`, `migrations`…), noms sans
  tiret ;
- `MARQUEURS` : un par environnement installé (venv : `pip freeze --all --exclude-editable` ;
  npm : `npm_versions <dossier>`) ;
- `corriger_projet` : les formateurs que la CI vérifie (ruff format, prettier…), par cible ;
- `etapes_projet` : une `etape` par commande de la CI, en reprenant ses commandes exactes, avec
  la liste **complète** de ce qu'elle lit (un chemin oublié = un cache faux) ; `--lourd` pour les
  suites de tests et les builds ; `--si` pour ce qui dépend d'un service local (Docker) ;
  `--ecrit <chemin>` pour un générateur dont la sortie est commitée (une mise à jour du moteur
  depuis l'ancien `--ecrit` sans argument : y ajouter le chemin généré). Des tests qui lisent
  les sources d'une autre cible : marqués et joués dans une étape à part, avec test de garde
  (`docs/scripts.md` § Bloc PROJET), pour qu'une modification de l'autre cible ne relance pas
  toute la suite. Retirer le `exit 2` du gabarit.
- `controles_projet` : par environnement npm, `npm_retard` (sans réseau) ; et, pour chaque audit
  de dépendances de la CI, un `controle --quotidien` qui en reprend le niveau (`npm_audit`,
  `pip_audit`, ou la commande de la CI). Un audit ne devient jamais une étape : un avis publié
  bloquerait toutes les vérifications du jour.

Ne pas reprendre ce qui exige des secrets (images, déploiement) : le noter en tête du script
(« Non couverts »).

## 2 bis. Mise à jour du moteur (dépôt déjà initialisé)

Dans chacun des deux scripts, garder le bloc PROJET du dépôt et remplacer le reste par celui du
gabarit. Montrer le diff (`git diff`) : une adaptation locale du moteur serait perdue, la
signaler avant d'écrire. Puis mettre le bloc PROJET au niveau du gabarit : ce qu'il attend et
que le bloc n'a pas (`controles_projet` dans `verifier.sh`, `INSTALLATION` dans
`preparer-worktree.sh`) s'ajoute comme aux étapes 1 et 2 ; un marqueur npm
`cat <dossier>/node_modules/.package-lock.json` devient `npm_versions <dossier>`.
Contrôle final : la partie qui suit le bloc PROJET est identique au gabarit (`diff` des deux à
partir de la ligne « Moteur commun » pour `verifier.sh`, de la fin du bloc PROJET pour
`preparer-worktree.sh`).

## 2 ter. `scripts/reprendre-sessions.sh`

Copier tel quel `${CLAUDE_PLUGIN_ROOT}/skills/reprendre-sessions/reprendre-sessions.sh` (pas de
bloc PROJET), `chmod +x`. Il rend `/methode:reprendre-sessions` lançable depuis un terminal,
sans session ouverte. En mise à jour, s'il existe déjà : montrer le diff avec la version du
plugin, signaler une adaptation locale avant de l'écraser, puis le remplacer en entier.

## 3. `CLAUDE.md`

Partir de `modeles/CLAUDE-methode.md` :
- `{{CIBLES}}` : les cibles du verifier séparées par `|` ;
- `{{ITERATION}}` : une ligne par écosystème, la commande pour tester un seul fichier, depuis
  quel dossier, avec quel interpréteur ;
- `{{RESPONSABLE}}` : le prénom de la personne qui valide les fusions et pousse
  (`git config user.name` par défaut, à confirmer).

Si le `CLAUDE.md` existe : y ajouter ces trois sections, ou fusionner avec les sections
équivalentes déjà présentes, **sans supprimer** une règle existante ; une contradiction se montre
et se tranche avec l'utilisateur. S'il n'existe pas : un titre, deux lignes sur le projet, puis
les sections.

## 4. `.claude/settings.json`

Fusionner `modeles/settings.json` dans l'existant (garder les clés et permissions présentes).
`{{DEPOT_GITHUB}}` : le dépôt de la marketplace, `ETIC-INSA-Technologies/claude-outils` (à
confirmer avec `claude plugin marketplace list`).

## 5. Vérification et compte rendu

- `bash -n` sur les trois scripts, puis `scripts/verifier.sh` : il doit finir en `✔` ou en `⚠`
  expliqué ; un second lancement doit tout montrer « inchangé ».
- Compte rendu : fichiers créés ou modifiés, cibles et étapes retenues (avec le job de CI de
  chacune), ce qui n'est pas couvert, dernière ligne de `verifier.sh`, puis proposer le commit.
- Rappeler, si la machine n'a pas encore l'agent `navigateur` (`~/.claude/agents/navigateur.md`)
  et que le projet a une interface web : `/methode:installer-navigateur`.
