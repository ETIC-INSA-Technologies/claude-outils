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
# Dernière ligne et code de sortie :
#   ✔ Tout est vert : …    0
#   ⚠ Vert, mais : …       0 — une étape n'a pas pu être jouée, ou des fichiers régénérés sont
#                          à commiter ; 3 si l'étape non jouée relève d'une cible demandée
#                          explicitement (pas `tout`)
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
# invalide leur cache). Évaluée une fois par exécution.
declare -A MARQUEURS=(
  # [@venv]=".venv/bin/python -m pip freeze --all --exclude-editable"
  # [@node]="cat node_modules/.package-lock.json"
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
#   --ecrit                 la commande régénère des fichiers suivis qu'elle lit (code généré) :
#                           c'est l'état qu'elle laisse qui est mis en cache, et un fichier
#                           régénéré est signalé (à commiter)
#   --couverte-par <id> <commande>
#                           étape incluse dans une autre, qui lit les mêmes entrées : un succès
#                           de celle-ci pour la même empreinte vaut succès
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
  #   etape --ecrit front-types "front : types générés" '.' \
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
mkdir -p "$etat" "$commun/ok"

# Dans un worktree : relier les dépendances installées de main, et refuser des dépendances
# déclarées différentes de celles de main (le script le dit sur la sortie d'erreur).
if [[ -x scripts/preparer-worktree.sh ]]; then
  scripts/preparer-worktree.sh --silencieux || exit 2
fi

# Une seule vérification à la fois par worktree.
exec 9> "$etat/verrou"
if ! flock -n 9; then
  echo "… une autre vérification tourne dans ce worktree : attente de sa fin"
  flock 9
fi

# Les succès de plus de deux semaines ne servent plus : on les oublie.
find "$commun/ok" -type f -mtime +14 -delete 2> /dev/null

declare -a avertissements=()

# État des dépendances installées, une fois par exécution.
declare -A etat_marqueurs=()
for m in "${!MARQUEURS[@]}"; do
  etat_marqueurs[$m]=$(bash -c "${MARQUEURS[$m]}" 2> /dev/null 8>&- 9>&-)
done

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
  local lourd=0 ecrit=0 si="" raison="" id_large="" commande_large=""
  while [[ "$1" == --* ]]; do
    case "$1" in
      --lourd) lourd=1 && shift ;;
      --ecrit) ecrit=1 && shift ;;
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
  for a in "$@"; do
    if [[ "$a" == @* && ! -v "MARQUEURS[$a]" ]]; then
      echo "✘ etape $id : marqueur $a absent de MARQUEURS" >&2
      exit 2
    fi
  done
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
  local debut=${EPOCHREALTIME%.*} journal="$etat/$id.log" code
  bash -c "$commande" > "$journal" 2>&1 8>&- 9>&-
  code=$?
  ((lourd)) && exec 8>&-
  executees+=1
  local duree=$((${EPOCHREALTIME%.*} - debut)) resume apres note=""
  resume=$(grep -E -- "$motif" "$journal" | tail -1 |
    sed -E 's/\x1b\[[0-9;]*m//g; s/^[[:space:]=]+//; s/[[:space:]=]+$//')
  [[ -n "$resume" ]] || resume="ok"
  if ((code == 0)); then
    apres=$(empreinte "$commande" "$@")
    if ((ecrit)); then
      # L'étape écrit les fichiers qu'elle vérifie : c'est l'état qu'elle laisse qui est vert.
      succes="$commun/ok/$id.$apres"
      if [[ "$apres" != "$avant" ]]; then
        note=" (fichiers régénérés : à inclure dans le diff)"
        avertissements+=("$libelle : fichiers régénérés, à commiter")
      fi
    fi
    # Pour les autres, un fichier modifié pendant l'exécution (autre session, autre agent)
    # rend le résultat douteux : il n'est pas mis en cache.
    if ((ecrit)) || [[ "$apres" == "$avant" ]]; then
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

# --- Exécution ------------------------------------------------------------------------------
((corriger)) && corriger_projet
etapes_projet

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
