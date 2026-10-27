---
name: installer-navigateur
description: Installe ou met à jour, au niveau de l'utilisateur, l'agent `navigateur` (Chromium headless par MCP Playwright, démarré pour l'agent seul) et son script de nettoyage. À lancer une fois par poste, puis après chaque mise à jour du plugin methode qui touche au navigateur.
disable-model-invocation: true
---

# Installer l'agent navigateur

Un agent livré par un plugin ne peut pas déclarer son propre serveur MCP (`mcpServers` y est
ignoré). Or l'intérêt de `navigateur` est que Playwright ne démarre **que** pour lui : un
`.mcp.json` de plugin le lancerait avec chaque session (~200 Mo chacune). L'agent s'installe
donc dans `~/.claude/`, où son frontmatter est lu en entier.

Fichiers source : `${CLAUDE_SKILL_DIR}/fichiers/`.

| Source | Destination |
|---|---|
| `navigateur.md` | `~/.claude/agents/navigateur.md` |
| `nettoyer-playwright.sh` | `~/.claude/scripts/nettoyer-playwright.sh` (exécutable) |

## Étapes

1. Pour chaque fichier : si la destination n'existe pas, la créer (`mkdir -p` du dossier, copie,
   `chmod +x` pour le script).
2. Si elle existe et diffère (`diff -u <destination> <source>`), montrer le diff et demander
   avant d'écraser : une version locale a pu être adaptée à la main. Identique : rien à faire.
3. Prérequis à vérifier sans rien installer : `node` et `npx` dans le PATH (sous WSL, pas ceux de
   Windows) ; Chromium de Playwright présent (`ls ~/.cache/ms-playwright/`). S'il manque, donner
   la commande : `npx -y playwright@latest install chromium` — à lancer par l'utilisateur.
4. Rapport : fichiers créés, mis à jour ou laissés, et rappel qu'un agent installé n'est visible
   qu'à la session suivante (ou après `/agents`).

Les agents de navigateur propres à un projet (connexion enregistrée à un service, par exemple)
restent dans ce projet ou dans `~/.claude/agents/`, sur le même modèle.
