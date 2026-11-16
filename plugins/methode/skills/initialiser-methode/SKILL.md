---
name: initialiser-methode
description: Installe la méthode de travail du plugin methode dans le dépôt courant — scripts/verifier.sh et scripts/preparer-worktree.sh adaptés à sa stack et à sa CI, scripts/reprendre-sessions.sh, sections « Tests et vérifications », « Travail en parallèle » et « Conduite » du CLAUDE.md, .claude/settings.json qui déclare le plugin. Aussi pour mettre à jour le moteur de ces scripts et ces sections du CLAUDE.md dans un dépôt déjà initialisé.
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
- Les images : `git ls-files | grep -E '(^|/)(Dockerfile[^/]*|[^/]+\.[Dd]ockerfile)$'`, les fichiers
  compose, `.github/dependabot.yml`, `.github/scripts/scanner-images.sh`,
  `.github/scripts/cycles-images.sh`, `.github/trivy/Dockerfile`. Au moins un Dockerfile :
  étape 2 quater.

`$ARGUMENTS` = `mise-a-jour` : ne faire que les étapes 2 bis, 2 ter et 2 quater (pour cette
dernière : les scripts de la brique seulement, si le dépôt l'a déjà), 3 (en mise à jour), puis 5.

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
- `CONTROLES_EXCLUS` : vide d'ordinaire. Les contrôles du moteur (`dependabot-couverture`,
  `dependabot-echeances`, `deploiement-sans-cache` : `docs/scripts.md` § Contrôles du moteur)
  ne se déclarent pas ; n'en écarter un qu'avec sa raison en commentaire, après accord de
  l'utilisateur. Leurs constats au premier passage vont au compte rendu (§ 5), pas dans une
  correction de ce skill.

Ne pas reprendre ce qui exige des secrets (déploiement, images poussées vers un registre) : le
noter en tête du script (« Non couverts »). La construction et le scan des images, qui n'en
demandent pas, relèvent de l'étape 2 quater.

## 2 bis. Mise à jour du moteur (dépôt déjà initialisé)

Dans chacun des deux scripts, garder le bloc PROJET du dépôt et remplacer le reste par celui du
gabarit. Montrer le diff (`git diff`) : une adaptation locale du moteur serait perdue, la
signaler avant d'écrire. Puis mettre le bloc PROJET au niveau du gabarit : ce qu'il attend et
que le bloc n'a pas (`controles_projet` dans `verifier.sh`, `INSTALLATION` dans
`preparer-worktree.sh`) s'ajoute comme aux étapes 1 et 2 ; un marqueur npm
`cat <dossier>/node_modules/.package-lock.json` devient `npm_versions <dossier>` ; l'étape Docker
des images reçoit `--sur-demande` (§ 2 quater, point 5) et perd toute condition écrite à la main
qui faisait la même chose. Un choix inverse du dépôt (étape Docker jouée par défaut) se garde :
le demander plutôt que l'écraser. Contrôle final : la partie qui suit le bloc PROJET est identique au gabarit (`diff` des deux à
partir de la ligne « Moteur commun » pour `verifier.sh`, de la fin du bloc PROJET pour
`preparer-worktree.sh`).

## 2 ter. `scripts/reprendre-sessions.sh`

Copier tel quel `${CLAUDE_PLUGIN_ROOT}/skills/reprendre-sessions/reprendre-sessions.sh` (pas de
bloc PROJET), `chmod +x`. Il rend `/methode:reprendre-sessions` lançable depuis un terminal,
sans session ouverte. En mise à jour, s'il existe déjà : montrer le diff avec la version du
plugin, signaler une adaptation locale avant de l'écraser, puis le remplacer en entier.

## 2 quater. Brique images (au moins un Dockerfile)

Le pourquoi : `docs/convention.md` § « Brique images » et § « Déploiement : la prod suit la
CI ». Gabarits : `${CLAUDE_PLUGIN_ROOT}/modeles/images/`. Ce qui touche la CI, les Dockerfile ou
le compose se montre et se valide avec l'utilisateur avant d'écrire : c'est ce qui part en
production.

1. **Scripts** : copier tels quels `scanner-images.sh` et `cycles-images.sh` dans
   `.github/scripts/` (`chmod +x`), `trivy.Dockerfile` en `.github/trivy/Dockerfile`. En mise à
   jour : comme 2 ter (diff, adaptation locale signalée, remplacement) pour les deux scripts ;
   `.github/trivy/Dockerfile` garde sa ligne FROM si elle est plus récente (Dependabot la monte).
   Version de Trivy : la dernière publiée **depuis plus de deux semaines** (`gh release list -R
   aquasecurity/trivy`), digest lu par `docker buildx imagetools inspect aquasec/trivy:<v>`
   (ligne `Digest:` de l'index) ; ligne `FROM aquasec/trivy:<v>@sha256:<digest>`. Jamais
   `aquasecurity/trivy-action`.
2. **Étage système** dans chaque Dockerfile, sur l'image de base de l'étage final (les étages de
   build ne partent pas en production), l'étage final en hérite :

   ```dockerfile
   # Correctifs de la distribution publiés depuis la dernière reconstruction de l'image de base :
   # sans eux, le scan Trivy reste rouge tant que l'amont n'a pas republié. Étage à part, pour
   # qu'un build local le rejoue seul (`docker build --pull --no-cache-filter systeme`).
   FROM nginx:1.31-alpine AS systeme
   RUN apk upgrade --no-cache

   FROM systeme AS runtime
   ```

   Debian ou Ubuntu : `RUN apt-get update && apt-get upgrade --yes --no-install-recommends &&
   rm -rf /var/lib/apt/lists/*`. Ce que l'étage final faisait déjà avant (utilisateur, `RUN` de
   nettoyage) reste dans l'étage final.
3. **CI**, dans le job qui construit les images (le créer s'il n'existe pas : `runs-on:
   ubuntu-latest`, `timeout-minutes: 15`, un `docker build` par Dockerfile sur le contexte du
   compose) :

   ```yaml
         - name: docker build — <service>
           id: build-<service>
           if: ${{ !cancelled() }}
           run: docker build --file <contexte>/Dockerfile --tag <projet>-<service>:ci <contexte>

         # Les audits de dépendances ne voient que les lockfiles, pas ce que l'image de base
         # apporte. Règles et version de Trivy : `.github/scripts/scanner-images.sh`.
         - name: Scan Trivy — <service>
           if: ${{ !cancelled() && steps.build-<service>.outcome == 'success' }}
           run: bash .github/scripts/scanner-images.sh <projet>-<service>:ci

         # Ce que Trivy ne juge pas (nginx des images officielles) : une image de base sur un
         # cycle en fin de vie échoue. endoflife.date injoignable n'est qu'un avertissement : une
         # fin de vie s'annonce des mois à l'avance (⚠ à 90 jours), une panne ne bloque pas.
         - name: Cycles de vie des images
           if: ${{ !cancelled() }}
           run: |
             code=0
             bash .github/scripts/cycles-images.sh || code=$?
             if ((code == 2)); then
               echo "::warning::cycles de vie non vérifiés : endoflife.date injoignable"
               exit 0
             fi
             exit "$code"
   ```

   (sans argument ni Docker : il lit les étiquettes des Dockerfile et des compose et ne dépend
   d'aucun build ; pas de `run: >-` coupé sur des lignes plus indentées : en YAML plié, elles
   gardent leur saut de ligne et deviennent des commandes à part). Déclencheur du workflow :

   ```yaml
     schedule:
       # Un matin sur deux (les jours impairs : le 31 puis le 1, deux passages de suite) : une
       # faille ou une fin de vie publiée entre deux commits se voit sans attendre le prochain
       # push. Le runner n'a aucun cache : images de base du jour.
       - cron: "23 4 */2 * *"
   ```

   Au passage planifié ne tournent que le job des images et celui des audits de dépendances :
   `if: github.event_name != 'schedule'` sur les autres (tests, lint, build du front).
4. **Dependabot** (`.github/dependabot.yml`, à créer s'il manque) : une entrée `docker` dont les
   `directories` listent le dossier de chaque Dockerfile **et** `/.github/trivy`, `interval:
   monthly` ou plus court, préfixe de commit `deps(docker)`. Un dossier oublié : signalé par le
   contrôle `dependabot-couverture` du moteur de `verifier.sh`.
5. **`verifier.sh`, bloc PROJET**, cible des images (`images`) :
   - un contrôle à chaque exécution (sans `--quotidien` : une fin de vie publiée depuis la veille
     est vue, une panne réseau signalée), par l'aide `cycles_images` du moteur, dans
     `controles_projet` :

     ```bash
     if veut images; then
       controle --conseil "Monter l'image (ligne FROM ou image:) sur un cycle maintenu" \
         images-cycles "images : cycles de vie des images de base" cycles_images \
         -- <chaque Dockerfile> <chaque compose>
     fi
     ```
   - l'étape Docker (`--lourd --sur-demande --si 'docker info' 'Docker indisponible'`) qui construit chaque
     image comme le serveur de production, sans cache de base ni d'étage système (`docker build
     --pull --no-cache-filter systeme …`), puis lance `scanner-images.sh <images>` (les cycles
     de vie restent au contrôle `images-cycles`, sans Docker) ; un script de test des images
     existant (`scripts/tester-images.sh`…) le reçoit plutôt qu'une nouvelle étape. Ses `<lus>` :
     les contextes Docker, `.github/scripts/scanner-images.sh`, `.github/trivy`. **Sur demande
     seulement** (`--sur-demande`) : plusieurs minutes, jouées par `verifier.sh images`, jamais
     par une vérification complète ni par `--force` ; le test complet des images est celui de la
     CI, à chaque push et au passage planifié. En cache par contenu : une faille publiée depuis
     son dernier succès ne la relance pas (la CI planifiée la voit).
6. **Compose du déploiement** : `pull: true` et `no_cache: true` sous `build:` de chaque service
   construit (`docs/convention.md` § « Déploiement ») ; le dire à l'utilisateur, avec le coût
   (déploiement plus long), avant de l'écrire. C'est ce que vérifie le contrôle
   `deploiement-sans-cache` du moteur ; un compose de développement seulement (rien de déployé)
   l'écarte plutôt : `CONTROLES_EXCLUS` du bloc PROJET, raison en commentaire.

Contrôle : `bash .github/scripts/cycles-images.sh` (sans Docker) puis l'étape Docker de
`verifier.sh` (`scripts/verifier.sh images`) ; montrer leurs verdicts dans le compte rendu. Un problème trouvé (cycle en fin de
vie, faille) se signale, il ne se corrige pas dans ce skill.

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

En mise à jour : comparer, puce par puce, les trois sections du `CLAUDE.md` au gabarit actuel
(`{{…}}` remplis comme ci-dessus). Une règle du gabarit absente ou périmée dans le dépôt (agent
retiré, règle désormais imposée par un hook, formulation changée) se reporte ; ce que le dépôt a
en propre (commandes, cibles, documents, règles de son domaine) se garde ; une contradiction se
montre et se tranche avec l'utilisateur. Montrer le diff du `CLAUDE.md` dans le compte rendu.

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
