#!/usr/bin/env bash
# =============================================================================
# Prépare un worktree git pour les tests et les vérifications.
# =============================================================================
# Gabarit du plugin `methode` (dépôt claude-outils). Seul le bloc PROJET est propre à ce dépôt.
#
# Un worktree ne contient que les fichiers suivis : ni venv, ni `node_modules`. Plutôt que de
# tout réinstaller (plusieurs minutes et des centaines de Mo par worktree), ce script les relie
# par lien symbolique à ceux du checkout principal. Sans effet dans le checkout principal ;
# idempotent ailleurs.
#
# Un lien partage les dépendances avec main : on n'installe jamais rien à travers lui (un
# `pip install` ou un `npm install` dans le worktree écrirait dans les dépendances de main).
# À chaque exécution, les déclarations de dépendances du worktree sont comparées à celles de
# main. Un `package-lock.json` différent (mise à jour, correctif d'audit) : le lien est retiré
# et `npm ci` installe des node_modules propres au worktree, en quelques secondes. Toute autre
# divergence rend la vérification impossible avec les dépendances partagées : le script échoue.
# `scripts/verifier.sh` l'appelle à chaque démarrage.
#
# Code de sortie : 0 si tout est relié ou installé et conforme, 1 sinon.
# Usage : scripts/preparer-worktree.sh [--silencieux]
set -euo pipefail

# ┌─ PROJET ───────────────────────────────────────────────────────────────────────────────
# Répertoire relié (relatif à la racine) → fichier de déclaration dont une divergence avec
# main interdit le partage.
declare -A DEPENDANCES=(
  # [".venv"]="pyproject.toml"
  # ["node_modules"]="package-lock.json"
  # ["front/node_modules"]="front/package-lock.json"
)
# └─ fin du bloc PROJET ─────────────────────────────────────────────────────────────────

silencieux=0
[[ "${1:-}" == "--silencieux" ]] && silencieux=1
dire() { ((silencieux)) || echo "$@"; }

racine=$(git rev-parse --show-toplevel)
# Le premier worktree listé est toujours le checkout principal.
principal=$(git worktree list --porcelain | awk 'NR == 1 { print $2 }')

if [[ "$racine" == "$principal" ]]; then
  dire "Checkout principal : rien à préparer."
  exit 0
fi

# Ce qui, dans un fichier de déclaration, détermine ce qui est installé. Pour pyproject.toml,
# seule la table `[project]` (dépendances, extras, version de Python) compte : une règle ruff
# ou pytest modifiée dans le worktree ne change pas le venv. Sans Python 3.11 (tomllib), le
# fichier entier.
declarations() {
  local fichier=$1
  if [[ "$fichier" == *pyproject.toml ]] && python3 -I -c 'import tomllib' 2> /dev/null; then
    python3 -I - "$fichier" << 'EOF'
import json, sys, tomllib

projet = tomllib.load(open(sys.argv[1], "rb")).get("project", {})
cles = ("requires-python", "dependencies", "optional-dependencies")
print(json.dumps({cle: projet.get(cle) for cle in cles}, sort_keys=True))
EOF
  else
    cat "$fichier"
  fi
}

code=0
for chemin in "${!DEPENDANCES[@]}"; do
  cible="$racine/$chemin"
  source="$principal/$chemin"
  verrou="${DEPENDANCES[$chemin]}"
  if [[ -L "$cible" && ! -e "$cible" ]]; then
    echo "✘ $chemin : lien cassé (cible absente : $(readlink "$cible"))" >&2
    code=1
    continue
  elif [[ -e "$cible" ]]; then
    dire "✔ $chemin déjà présent"
  elif [[ -d "$source" ]]; then
    if ! ln -s "$source" "$cible"; then
      echo "✘ $chemin : lien vers $source impossible à créer" >&2
      code=1
      continue
    fi
    dire "✔ $chemin → lien vers le checkout principal"
  else
    echo "✘ $chemin absent du checkout principal : à installer d'abord dans $principal" >&2
    code=1
    continue
  fi
  # Une vraie installation locale (pas un lien) a le droit de différer de main.
  [[ -L "$cible" ]] || continue
  cmp -s <(declarations "$racine/$verrou") <(declarations "$principal/$verrou") && continue
  if [[ "$verrou" == */package-lock.json || "$verrou" == package-lock.json ]] &&
    [[ "$(dirname "$verrou")" == "$(dirname "$chemin")" ]]; then
    # Affiché même en --silencieux : c'est une action, pas un état.
    echo "… $verrou différent de main : $chemin propre au worktree (npm ci)"
    unlink "$cible"
    journal=$(mktemp)
    if (cd "$(dirname "$cible")" && npm ci --no-audit --no-fund) > "$journal" 2>&1; then
      echo "✔ $chemin installé dans le worktree"
    else
      # Une installation partielle passerait ensuite pour « déjà présente ».
      [[ -L "$cible" ]] || rm -rf "$cible"
      echo "✘ $chemin : npm ci en échec" >&2
      tail -n 15 "$journal" | sed 's/^/    /' >&2
      code=1
    fi
    rm -f "$journal"
  else
    echo "✘ $verrou : dépendances différentes de main." >&2
    echo "  Impossible de vérifier avec $chemin partagé (lien vers main) ;" >&2
    echo "  ne rien installer dans le worktree : demander à l'utilisateur." >&2
    code=1
  fi
done
exit "$code"
