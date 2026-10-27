#!/usr/bin/env bash
# =============================================================================
# Rejoue localement les contrôles de la CI, sans refaire ce qui n'a pas changé.
# =============================================================================
# Gabarit du plugin `methode` (dépôt claude-outils). Seul le bloc PROJET ci-dessous est propre
# à ce dépôt ; le moteur qui le suit est commun à tous les projets : pour le mettre à jour,
# recopier le moteur du gabarit plutôt que le modifier ici.
#
# Chaque étape déclare ce qu'elle lit : des chemins de l'arbre de travail (fichiers suivis,
# modifiés ou non suivis) et des marqueurs de dépendances installées (`@nom`, voir MARQUEURS).
# Son empreinte couvre ce contenu et le texte de sa commande : une étape passée au vert sur la
# même empreinte n'est pas relancée.
#
# Les succès sont mis en cache sous le répertoire git commun (`git rev-parse --git-common-dir`) :
# la clé étant un hash de contenu, un worktree profite des succès d'un autre (rien n'est rejoué
# après fusion d'un code déjà vérifié). Les étapes lourdes prennent un verrou commun à tous les
# worktrees, pour que des agents parallèles ne saturent pas la machine. Deux vérifications dans
# le même worktree s'attendent.
#
# Un échec laisse son journal complet dans le répertoire git du worktree — `.git/verifier/` sur
# le checkout principal, `.git/worktrees/<nom>/verifier/` ailleurs ; le chemin exact est
# affiché : le lire plutôt que relancer l'étape pour voir la sortie.
#
# Des contrôles complètent les étapes : ce qui ne fait pas échouer la CI aujourd'hui mais la
# fera mentir ou rougir — dépendances installées en retard sur leur déclaration, vulnérabilité
# publiée depuis le dernier push. Leurs constats sont des avertissements. Un contrôle
# `--quotidien` (réseau) tourne en arrière-plan pendant les étapes, au plus une fois par jour et
# par état de ce qu'il lit.
#
# Dernière ligne et code de sortie :
#   ✔ Tout est vert : …    0
#   ⚠ Vert, mais : …       0 — une étape n'a pas pu être jouée, des fichiers régénérés sont à
#                          commiter, ou un contrôle a des constats ; 3 si l'étape non jouée
#                          relève d'une cible demandée explicitement (pas `tout`)
#   ✘ … en échec …         1
#   usage, préparation du worktree (dépendances différentes de main) : 2
#
# Usage : scripts/verifier.sh [cible…] [--force] [--corriger]
#   cibles      celles du projet (--help les liste) ; `tout` (défaut) les joue toutes
#   --force     ignore les résultats en cache
#   --corriger  applique d'abord les correcteurs (formateurs) des cibles demandées ;
#               refusé sur le checkout principal (worktrees seulement)
set -uo pipefail

# ┌─ PROJET ───────────────────────────────────────────────────────────────────────────────
# Cibles, dans l'ordre d'exécution : « nom  description » (la description sert à --help).
# Noms sans tiret. L'identifiant de chaque étape commence par le nom de sa cible (`tests`,
# `tests-unitaires`…) : c'est ainsi qu'une étape non jouée est rattachée à sa cible.
CIBLES=(
  "exemple  à remplacer par les cibles du projet"
)

# Marqueurs de dépendances installées : une commande, lancée depuis la racine, dont la sortie
# entre dans l'empreinte des étapes qui citent le marqueur (une mise à jour des dépendances
# invalide leur cache). Évaluée une fois par exécution ; elle peut appeler les aides du moteur
# (`npm_versions`…). Une sortie vide est une erreur : le cache ne reposerait sur rien.
declare -A MARQUEURS=(
  # [@venv]=".venv/bin/python -m pip freeze --all --exclude-editable"
  # [@node]="npm_versions front"
)

# Correcteurs appliqués par --corriger, avant toute empreinte, pour les cibles demandées.
corriger_projet() {
  # veut lint && .venv/bin/ruff check --fix --quiet . && .venv/bin/ruff format --quiet .
  :
}

# Étapes : etape [options] <id> <libellé> <motif du résumé> <commande> -- <lus…>
#   <motif>  regex étendue : la dernière ligne du journal qui y répond sert de résumé
#   <lus>    chemins (fichiers ou dossiers) et marqueurs `@…` que la commande lit
#   --lourd                 prend le verrou commun à tous les worktrees pendant l'exécution
#   --si <test> <raison>    jouée seulement si la commande <test> réussit ; sinon ⚠, sauf si
#                           un succès est déjà en cache pour la même empreinte
#   --ecrit <chemin>        la commande régénère ce chemin suivi, qu'elle lit aussi (code
#                           généré) : s'il change, c'est l'état qu'elle laisse qui est mis en
#                           cache, et il est signalé (à commiter)
#   --couverte-par <id> <commande>
#                           étape incluse dans une autre, qui lit les mêmes entrées : un succès
#                           de celle-ci pour la même empreinte vaut succès
# Contrôles : controle [options] <id> <libellé> <commande> -- <lus…>
#   <commande>  chaque ligne de sa sortie est un constat, aucune = rien à signaler ; un code non
#               nul = contrôle impossible. Évaluée dans le script : elle peut appeler les aides
#               du moteur. Sa sortie d'erreur va au journal `<id>.log`.
#   <lus>       comme pour une étape ; n'entrent que dans la clé d'un contrôle `--quotidien`
#   --quotidien  au plus une fois par jour et par empreinte de <lus> (commande réseau) ; un
#                échec est silencieux et retenu une heure. Sans cette option, joué à chaque
#                exécution, et un échec est signalé.
#   --conseil <texte>  affiché sous les constats (la commande qui y remédie)
# Aides du moteur (voir « Aides ») : npm_versions <dossier>, npm_retard <dossier>,
# npm_audit <dossier> [niveau], pip_audit <python>.
controles_projet() {
  :
  # Exemples :
  # if veut front; then
  #   controle --conseil "cd front && npm ci" front-node "front : node_modules" \
  #     "npm_retard front" -- front/package-lock.json @node
  #   controle --quotidien --conseil "cd front && npm audit fix --package-lock-only" \
  #     front-audit "front : npm audit" "npm_audit front high" -- front/package-lock.json
  # fi
  # if veut tests; then
  #   controle --quotidien tests-audit "python : pip-audit" "pip_audit .venv/bin/python" \
  #     -- pyproject.toml @venv
  # fi
}

etapes_projet() {
  echo "✘ scripts/verifier.sh : étapes du projet à définir (bloc PROJET)" >&2
  exit 2
  # Exemples :
  # if veut lint; then
  #   etape lint "lint : ruff" 'All checks passed|would be|error' \
  #     ".venv/bin/ruff check . && .venv/bin/ruff format --check ." \
  #     -- src tests pyproject.toml @venv
  # fi
  # if veut tests; then
  #   etape --lourd tests "tests : pytest" '[0-9]+ (passed|failed|error)' \
  #     ".venv/bin/python -m pytest" -- src tests pyproject.toml @venv
  # fi
  # if veut front; then
  #   etape --ecrit front/src/types front-types "front : types générés" '.' \
  #     "cd front && npm run -s gen:types" -- src front/src/types front/scripts @node
  #   etape --lourd front-tests "front : vitest" '^ +Tests ' \
  #     "cd front && npm test" -- front @node
  # fi
  # if veut migrations; then
  #   etape --lourd --si 'docker info' 'Docker indisponible' \
  #     migrations "migrations : PostgreSQL" '✔|✘' scripts/tester-migration.sh \
  #     -- migrations @venv
  # fi
}
# └─ fin du bloc PROJET ─────────────────────────────────────────────────────────────────

# ═══ Moteur commun (gabarit methode) ═════════════════════════════════════════════════════

racine=$(git rev-parse --show-toplevel) || exit 2
# Le premier worktree listé est toujours le checkout principal.
principal=$(git worktree list --porcelain | awk 'NR == 1 { print $2 }')

noms=()
for c in "${CIBLES[@]}"; do noms+=("${c%% *}"); done

force=0
corriger=0
cibles=()
for argument in "$@"; do
  case "$argument" in
    --force) force=1 ;;
    --corriger) corriger=1 ;;
    -h | --help)
      sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
      echo
      echo "Cibles de ce projet :"
      printf '  %s\n' "${CIBLES[@]}" "tout  toutes les cibles (défaut)"
      exit 0
      ;;
    *)
      if [[ "$argument" == tout || " ${noms[*]} " == *" $argument "* ]]; then
        cibles+=("$argument")
      else
        echo "Argument inconnu : $argument (voir --help)" >&2
        exit 2
      fi
      ;;
  esac
done

# Les correcteurs réécrivent des arborescences entières : sur le checkout principal, partagé
# entre sessions, ils toucheraient aussi le chantier des autres. Refus avant toute action.
if ((corriger)) && [[ "$racine" == "$principal" ]]; then
  echo "✘ --corriger réécrit des arborescences entières, y compris les fichiers d'autres" >&2
  echo "  sessions : réservé aux worktrees. Sur le checkout principal, corriger ses propres" >&2
  echo "  fichiers un par un." >&2
  exit 2
fi

((${#cibles[@]})) || cibles=(tout)
veut() { [[ " ${cibles[*]} " == *" $1 "* || " ${cibles[*]} " == *" tout "* ]]; }

cd "$racine" || exit 2
# Journaux et verrou du worktree ; cache des succès et verrou lourd : communs.
etat="$(git rev-parse --absolute-git-dir)/verifier"
commun="$(git rev-parse --path-format=absolute --git-common-dir)/verifier"
mkdir -p "$etat" "$commun/ok" "$commun/controles"

# Une seule vérification à la fois par worktree.
exec 9> "$etat/verrou"
if ! flock -n 9; then
  echo "… une autre vérification tourne dans ce worktree : attente de sa fin"
  flock 9
fi

# Dans un worktree : relier les dépendances installées de main, et refuser des dépendances
# déclarées différentes de celles de main (le script le dit sur la sortie d'erreur). Sous le
# verrou : le script peut installer une copie propre au worktree, deux à la fois la casseraient.
if [[ -x scripts/preparer-worktree.sh ]]; then
  scripts/preparer-worktree.sh --silencieux 9>&- || exit 2
fi

# Les succès de plus de deux semaines ne servent plus, ni les contrôles de plus de deux jours.
find "$commun/ok" -type f -mtime +14 -delete 2> /dev/null
find "$commun/controles" -type f -mtime +2 -delete 2> /dev/null

declare -a avertissements=()

# --- Aides ---------------------------------------------------------------------------------
# Pour les marqueurs et les contrôles du bloc PROJET.

# npm_versions <dossier> : chaque paquet de <dossier>/package-lock.json et sa version installée,
# lue dans son package.json (« absent » sinon). Pas node_modules/.package-lock.json : npm peut
# le laisser annoncer une version que node_modules n'a pas (constaté : vitest 5 annoncé, 4
# installé), et un cache fondé sur lui ne verrait pas une réinstallation.
# npm_retard <dossier> : les paquets dont la version installée n'est pas celle du lockfile,
# dépendances directes d'abord ; un optionnel absent n'est pas un écart (npm n'installe que
# ceux de la plateforme).
npm_versions() { _npm_installes "$1" versions; }
npm_retard() { _npm_installes "$1" retard; }
_npm_installes() {
  node -e '
const fs = require("fs"), path = require("path");
const [dossier, mode] = process.argv.slice(1);
// Pas de node_modules : aucune version (le marqueur vide arrête le script), un seul constat.
if (!fs.existsSync(path.join(dossier, "node_modules"))) {
  if (mode !== "versions") console.log("node_modules absent");
  process.exit(0);
}
const paquets = JSON.parse(fs.readFileSync(path.join(dossier, "package-lock.json"))).packages;
const racine = paquets[""] || {};
const directs = new Set(["dependencies", "devDependencies", "optionalDependencies"]
  .flatMap((cle) => Object.keys(racine[cle] || {})).map((nom) => "node_modules/" + nom));
const ecarts = [];
for (const [chemin, paquet] of Object.entries(paquets)) {
  if (!chemin || paquet.link) continue;
  let installe;
  try {
    installe = JSON.parse(fs.readFileSync(path.join(dossier, chemin, "package.json"))).version;
  } catch (erreur) {
    if (erreur.code !== "ENOENT") throw erreur;
    installe = "absent";
  }
  if (mode === "versions") console.log(chemin, installe);
  else if (installe !== paquet.version && !(installe === "absent" && paquet.optional))
    ecarts.push([directs.has(chemin) ? 0 : 1, chemin.replace(/^node_modules\//, ""),
      `${installe} → ${paquet.version}`]);
}
ecarts.sort((a, b) => a[0] - b[0] || a[1].localeCompare(b[1]));
for (const [, nom, versions] of ecarts) console.log(nom, versions);
' "$1" "$2"
}

# npm_audit <dossier> [niveau] : `npm audit --package-lock-only` du lockfile, un paquet
# vulnérable par ligne, au niveau donné (défaut high, celui de `--audit-level`) et au-dessus.
# Code 1 si l'audit n'a pas abouti (réseau) ; npm, lui, sort en 1 dès qu'il trouve.
npm_audit() {
  local rapport
  rapport=$(cd "$1" && timeout 60 npm audit --package-lock-only --json 2> /dev/null)
  node -e '
const niveaux = ["info", "low", "moderate", "high", "critical"];
const seuil = niveaux.indexOf(process.argv[1]);
let rapport;
try { rapport = JSON.parse(require("fs").readFileSync(0, "utf8")); } catch { process.exit(1); }
if (rapport.error || !rapport.vulnerabilities) process.exit(1);
for (const [nom, avis] of Object.entries(rapport.vulnerabilities).sort())
  if (niveaux.indexOf(avis.severity) >= seuil)
    console.log(`${nom} ${avis.range} (${avis.severity})`);
' "${2:-high}" <<< "$rapport"
}

# pip_audit <python> : `pip-audit --strict` de l'environnement figé (`pip freeze
# --exclude-editable` : le paquet du projet, installé en éditable, n'est pas sur PyPI), une
# vulnérabilité par ligne ; pip-audit doit être installé dans cet environnement. Le gel est
# complet : `--no-deps --disable-pip` évite à pip-audit un venv temporaire et une résolution
# (0,4 s au lieu de 8). Code 1 si l'audit n'a pas abouti.
pip_audit() {
  local gel rapport
  gel=$(mktemp)
  "$1" -m pip freeze --exclude-editable > "$gel" 2> /dev/null &&
    rapport=$(timeout 180 "$1" -m pip_audit --strict --progress-spinner off --no-deps \
      --disable-pip -r "$gel" -f json 2> /dev/null)
  rm -f "$gel"
  "$1" -I -c '
import json, sys

try:
    paquets = json.load(sys.stdin)["dependencies"]
except (ValueError, KeyError):
    sys.exit(1)
for paquet in paquets:
    nom, version = paquet["name"], paquet["version"]
    for avis in paquet.get("vulns", []):
        ident, correctif = avis["id"], ", ".join(avis.get("fix_versions", [])) or "aucun"
        print(f"{nom} {version} : {ident} (corrigé en {correctif})")
' <<< "${rapport:-}"
}

# État des dépendances installées : évalué à la première étape ou au premier contrôle qui cite
# le marqueur, puis gardé ; un marqueur qu'aucune cible demandée ne cite ne coûte rien.
declare -A etat_marqueurs=()

# lus_valides <id> <lus…> : chaque marqueur cité existe et a rendu quelque chose.
lus_valides() {
  local id=$1 a
  shift
  for a in "$@"; do
    [[ "$a" == @* ]] || continue
    if [[ ! -v "MARQUEURS[$a]" ]]; then
      echo "✘ $id : marqueur $a absent de MARQUEURS" >&2
      exit 2
    fi
    [[ -v "etat_marqueurs[$a]" ]] ||
      etat_marqueurs[$a]=$(eval "${MARQUEURS[$a]}" 2> /dev/null 8>&- 9>&-)
    if [[ -z "${etat_marqueurs[$a]}" ]]; then
      echo "✘ $id : le marqueur $a ne rend rien (${MARQUEURS[$a]}) — dépendances installées ?" >&2
      exit 2
    fi
  done
}

# --- Empreinte -----------------------------------------------------------------------------
# empreinte <commande> <chemin ou marqueur…>
# Texte de la commande, liste triée des fichiers (suivis + non suivis non ignorés, hors
# node_modules) puis hash de leur contenu courant : une suppression, un ajout ou une
# modification change l'empreinte ; puis l'état des marqueurs cités.
empreinte() {
  local commande=$1 a f
  shift
  local -a chemins=() marqueurs=() fichiers=() presents=()
  for a in "$@"; do
    if [[ "$a" == @* ]]; then marqueurs+=("$a"); else chemins+=("$a"); fi
  done
  # node_modules filtré en sortie, pas par un pathspec `:(exclude)` : avec `-c -o`, git 2.43
  # rend une liste VIDE dès qu'un motif d'exclusion est donné — l'empreinte ne couvrirait
  # plus aucun fichier.
  if ((${#chemins[@]})); then
    mapfile -d '' fichiers < <(git ls-files -z -c -o --exclude-standard -- "${chemins[@]}" |
      grep -zEv '(^|/)node_modules(/|$)' | LC_ALL=C sort -zu)
  fi
  for f in "${fichiers[@]}"; do [[ -f "$f" ]] && presents+=("$f"); done
  {
    printf '%s\n' "$commande"
    printf '%s\n' "${fichiers[@]}"
    ((${#presents[@]})) && printf '%s\n' "${presents[@]}" | git hash-object --stdin-paths
    for a in "${marqueurs[@]}"; do printf '%s\n' "$a" "${etat_marqueurs[$a]}"; done
  } | sha256sum | cut -c1-16
}

# --- Exécution d'une étape ------------------------------------------------------------------
# Options : voir le bloc PROJET.
declare -i en_cache=0 executees=0 echecs=0
declare -a non_jouees=() # identifiants des étapes sautées faute de leur condition --si
etape() {
  local lourd=0 ecrit="" si="" raison="" id_large="" commande_large=""
  while [[ "$1" == --* ]]; do
    case "$1" in
      --lourd) lourd=1 && shift ;;
      --ecrit) ecrit=$2 && shift 2 ;;
      --si) si=$2 raison=$3 && shift 3 ;;
      --couverte-par) id_large=$2 commande_large=$3 && shift 3 ;;
      *)
        echo "✘ etape : option inconnue $1" >&2
        exit 2
        ;;
    esac
  done
  local id=$1 libelle=$2 motif=$3 commande=$4 a
  if [[ "${5:-}" != -- ]]; then
    echo "✘ etape $id : « -- » attendu avant les chemins lus" >&2
    exit 2
  fi
  shift 5
  lus_valides "etape $id" "$@"
  local avant succes large
  # Un succès par empreinte, conservé : revenir à un état déjà vérifié (retrait d'un essai,
  # bascule de branche, fusion) ne relance rien non plus.
  en_cache_pour() {
    avant=$(empreinte "$commande" "$@")
    succes="$commun/ok/$id.$avant"
    ((!force)) || return 1
    [[ -f "$succes" ]] && return 0
    [[ -n "$id_large" ]] || return 1
    large="$commun/ok/$id_large.$(empreinte "$commande_large" "$@")"
    [[ -f "$large" ]] && succes=$large
  }
  afficher_cache() {
    printf '✔ %-26s inchangé, vert à %s — %s\n' "$libelle" \
      "$(sed -n 1p "$succes")" "$(sed -n 2p "$succes")"
    en_cache+=1
  }
  if en_cache_pour "$@"; then
    afficher_cache
    return 0
  fi
  if [[ -n "$si" ]] && ! bash -c "$si" > /dev/null 2>&1 8>&- 9>&-; then
    printf '⚠ %-26s non jouée : %s\n' "$libelle" "$raison"
    avertissements+=("$libelle non jouée ($raison)")
    non_jouees+=("$id")
    return 0
  fi
  if ((lourd)); then
    exec 8> "$commun/verrou-lourd"
    if ! flock -n 8; then
      echo "… $libelle : une étape lourde tourne déjà (autre worktree ou session) —" \
        "attente du verrou commun"
      flock 8
      # L'autre vérification portait peut-être sur le même contenu.
      if en_cache_pour "$@"; then
        exec 8>&-
        afficher_cache
        return 0
      fi
    fi
  fi
  local debut=${EPOCHREALTIME%.*} journal="$etat/$id.log" code genere_avant=""
  [[ -z "$ecrit" ]] || genere_avant=$(empreinte "" "$ecrit")
  bash -c "$commande" > "$journal" 2>&1 8>&- 9>&-
  code=$?
  ((lourd)) && exec 8>&-
  executees+=1
  local duree=$((${EPOCHREALTIME%.*} - debut)) resume apres note="" regenere=0
  resume=$(grep -E -- "$motif" "$journal" | tail -1 |
    sed -E 's/\x1b\[[0-9;]*m//g; s/^[[:space:]=]+//; s/[[:space:]=]+$//')
  [[ -n "$resume" ]] || resume="ok"
  if ((code == 0)); then
    apres=$(empreinte "$commande" "$@")
    if [[ -n "$ecrit" && "$(empreinte "" "$ecrit")" != "$genere_avant" ]]; then
      # L'étape a régénéré ce qu'elle vérifie : c'est l'état qu'elle laisse qui est vert.
      regenere=1
      succes="$commun/ok/$id.$apres"
      note=" (fichiers régénérés : à inclure dans le diff)"
      avertissements+=("$libelle : fichiers régénérés, à commiter")
    fi
    # Un autre fichier lu, modifié pendant l'exécution (autre session, autre agent), rend le
    # résultat douteux : il n'est pas mis en cache.
    if ((regenere)) || [[ "$apres" == "$avant" ]]; then
      printf '%s\n%s\n' "$(date '+%d/%m %H:%M')" "$resume" > "$succes"
      printf '✔ %-26s %3ss — %s%s\n' "$libelle" "$duree" "$resume" "$note"
    else
      printf '✔ %-26s %3ss — %s (fichiers modifiés pendant l’étape : non mis en cache)\n' \
        "$libelle" "$duree" "$resume"
    fi
  else
    echecs+=1
    printf '✘ %-26s %3ss — journal complet : %s\n' "$libelle" "$duree" "$journal"
    tail -n 30 "$journal" | sed -E 's/\x1b\[[0-9;]*m//g; s/^/    /'
  fi
}

# --- Contrôles ------------------------------------------------------------------------------
# Options : voir le bloc PROJET. Tous tournent en arrière-plan pendant les étapes ; leurs
# constats sont affichés après elles, dans l'ordre de déclaration.
# Un contrôle déclaré par élément : identifiant, libellé, conseil, sortie, pid, quotidien,
# séparés par \x1f (aucun champ ne contient de saut de ligne).
declare -a controles=()
controle() {
  local quotidien=0 conseil=""
  while [[ "$1" == --* ]]; do
    case "$1" in
      --quotidien) quotidien=1 && shift ;;
      --conseil) conseil=$2 && shift 2 ;;
      *)
        echo "✘ controle : option inconnue $1" >&2
        exit 2
        ;;
    esac
  done
  local id=$1 libelle=$2 commande=$3 sortie pid=""
  if [[ "${4:-}" != -- ]]; then
    echo "✘ controle $id : « -- » attendu avant les chemins lus" >&2
    exit 2
  fi
  shift 4
  lus_valides "controle $id" "$@"
  if ((quotidien)); then
    sortie="$commun/controles/$id.$(date +%F).$(empreinte "$commande" "$@")"
  else
    sortie="$etat/controle-$id"
    rm -f "$sortie"
  fi
  # Un contrôle quotidien est rejoué faute de résultat du jour et d'échec de moins d'une heure :
  # retenu pour la journée, un échec réseau masquerait un avis publié dans l'après-midi.
  if ((!quotidien || force)) ||
    [[ ! -f "$sortie" && -z $(find "$sortie.echec" -mmin -60 2> /dev/null) ]]; then
    # --force : un échec ne doit pas laisser afficher le résultat d'avant comme s'il était neuf.
    ((force)) && rm -f "$sortie"
    (
      # Un autre lancement (autre worktree, autre agent) fait peut-être le même contrôle :
      # l'attendre, puis reprendre son résultat plutôt que refaire l'audit.
      flock 7
      ((quotidien && !force)) && [[ -f "$sortie" ]] && exit 0
      if eval "$commande" > "$sortie.$BASHPID" 2> "$etat/$id.log"; then
        mv "$sortie.$BASHPID" "$sortie"
      else
        rm -f "$sortie.$BASHPID"
        ((quotidien)) && touch "$sortie.echec"
      fi
    ) 7> "$sortie.lock" 8>&- 9>&- &
    pid=$!
  fi
  local s=$'\x1f'
  controles+=("$id$s$libelle$s$conseil$s$sortie$s$pid$s$quotidien")
}

constats_controles() {
  local c id libelle conseil sortie pid quotidien nombre
  for c in "${controles[@]}"; do
    IFS=$'\x1f' read -r id libelle conseil sortie pid quotidien <<< "$c"
    if [[ -n "$pid" ]]; then
      if ((quotidien)) && kill -0 "$pid" 2> /dev/null; then
        echo "… $libelle : contrôle quotidien en cours (réseau)"
      fi
      wait "$pid"
    fi
    if [[ ! -f "$sortie" ]]; then
      # Un contrôle quotidien échoue faute de réseau : silencieux. Les autres ne doivent pas
      # échouer, et un contrôle muet passerait pour un contrôle sans constat.
      ((quotidien)) && continue
      echo "⚠ $libelle : contrôle impossible — journal : $etat/$id.log"
      avertissements+=("$libelle : contrôle impossible")
      continue
    fi
    [[ -s "$sortie" ]] || continue
    nombre=$(wc -l < "$sortie")
    echo "⚠ $libelle : $nombre constat(s)"
    head -8 "$sortie" | sed 's/^/    /'
    ((nombre > 8)) && echo "    … et $((nombre - 8)) autre(s) : $sortie"
    [[ -z "$conseil" ]] || echo "  $conseil"
    avertissements+=("$libelle : $nombre constat(s)")
  done
}

# --- Exécution ------------------------------------------------------------------------------
# Un bloc PROJET d'avant les contrôles : aucun contrôle.
declare -F controles_projet > /dev/null || controles_projet() { :; }
((corriger)) && corriger_projet
controles_projet
etapes_projet
constats_controles

# --- Bilan ------------------------------------------------------------------------------
total=$((en_cache + executees))
if ((echecs)); then
  echo "✘ $echecs étape(s) en échec sur $total ($en_cache en cache)"
  exit 1
fi
if ((${#avertissements[@]})); then
  liste=$(printf '%s ; ' "${avertissements[@]}")
  echo "⚠ Vert, mais : ${liste% ; } — $total étape(s), dont $en_cache en cache"
  # Une étape sautée d'une cible demandée explicitement (un agent qui a écrit une migration)
  # n'est pas un succès : le code de sortie le dit à qui ne lit que lui.
  for id in "${non_jouees[@]}"; do
    [[ " ${cibles[*]} " == *" ${id%%-*} "* ]] && exit 3
  done
  exit 0
fi
echo "✔ Tout est vert : $total étape(s), dont $en_cache en cache"
