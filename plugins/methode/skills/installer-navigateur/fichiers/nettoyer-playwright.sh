#!/usr/bin/env bash
# Nettoie ce que le MCP Playwright laisse derrière lui, sans toucher à ce qu'un navigateur encore
# vivant utilise (autre session, autre agent `navigateur` en parallèle). Appelé par l'agent
# `navigateur` (~/.claude/agents/navigateur.md) en fin de tâche ; relançable à la main.
#
#   - processus orphelins                 serveur MCP Playwright (npx, node) ou Chromium dont plus
#                                         aucun processus Claude n'est l'ancêtre (agent mort sans
#                                         browser_close) : arrêtés. Une fenêtre ouverte à la main
#                                         par `playwright-core open` (enregistrement d'une
#                                         session de connexion, sans Claude) est épargnée ;
#   - ~/.cache/ms-playwright/b/browser@*  fiche d'un navigateur lancé, jamais retirée quand le
#                                         processus meurt : supprimée si son socket n'existe plus ;
#   - ~/.cache/ms-playwright-mcp/mcp-*    profils de navigateur : supprimés si aucun processus ne
#                                         les a dans sa ligne de commande ;
#   - /tmp/pw-*, /tmp/playwright*         sockets et artefacts temporaires des navigateurs morts.
#
# Les captures de `.playwright-mcp/` restent : c'est la session qui les a demandées qui les lit,
# puis supprime le dossier. Les navigateurs eux-mêmes (~/.cache/ms-playwright/chromium*) restent.
set -uo pipefail

supprimes=0

# 2> avant < : un processus fini pendant le parcours ferait échouer la redirection d'entrée,
# dont bash écrit l'erreur avant d'appliquer une redirection placée après.
cmdline() { tr '\0' ' ' 2> /dev/null < "/proc/$1/cmdline"; }

# Vrai si un ancêtre de $1 (lui compris) est une session Claude, ou la fenêtre de connexion.
rattache() {
  local p=$1 cmd
  while [[ -n "$p" && "$p" -gt 1 ]]; do
    cmd=$(cmdline "$p")
    [[ "$cmd" == *native-binary/claude* || "$cmd" == claude\ * || "$cmd" == */bin/claude\ * ]] &&
      return 0
    [[ "$cmd" == *"playwright-core open"* ]] && return 0
    p=$(ps -o ppid= -p "$p" 2> /dev/null | tr -d ' ')
  done
  return 1
}

orphelins=()
for d in /proc/[0-9]*; do
  pid=${d#/proc/}
  cmd=$(cmdline "$pid")
  case "$cmd" in
    *@playwright/mcp* | *playwright-mcp* | *ms-playwright/chromium* | *ms-playwright/chromium_headless_shell*)
      [[ "$pid" == "$$" ]] && continue
      rattache "$pid" || orphelins+=("$pid")
      ;;
  esac
done
if ((${#orphelins[@]})); then
  kill -TERM "${orphelins[@]}" 2> /dev/null || true
  sleep 1
  kill -KILL "${orphelins[@]}" 2> /dev/null || true
  supprimes=$((supprimes + ${#orphelins[@]}))
fi

cmdlines=$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ')
# Un fichier de socket survit au processus tué : seul un socket en écoute prouve un navigateur
# vivant.
ecoute=$(ss -xlH 2> /dev/null | awk '{print $5}')

for fiche in "$HOME"/.cache/ms-playwright/b/browser@*; do
  [[ -f "$fiche" ]] || continue
  socket=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("endpoint",""))' \
    "$fiche" 2> /dev/null)
  if [[ -z "$socket" ]] || ! grep -qxF -- "$socket" <<< "$ecoute"; then
    rm -f -- "$fiche" && ((supprimes++))
  fi
done

for profil in "$HOME"/.cache/ms-playwright-mcp/mcp-*; do
  [[ -d "$profil" ]] || continue
  if [[ "$cmdlines" != *"$profil"* ]]; then
    rm -rf -- "$profil" && ((supprimes++))
  fi
done

for tmp in /tmp/pw-* /tmp/playwright*; do
  [[ -e "$tmp" ]] || continue
  if [[ "$cmdlines" != *"$tmp"* ]] && ! grep -qF -- "$tmp/" <<< "$ecoute"; then
    rm -rf -- "$tmp" && ((supprimes++))
  fi
done

echo "Playwright : $supprimes élément(s) obsolète(s) supprimé(s)"
