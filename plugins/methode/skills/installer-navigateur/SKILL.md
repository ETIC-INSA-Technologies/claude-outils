---
name: installer-navigateur
description: Installe ou met à jour, au niveau de l'utilisateur, l'agent `navigateur` (Chromium headless par MCP Playwright, démarré pour l'agent seul) et son script de nettoyage. À lancer une fois par poste, puis après chaque mise à jour du plugin methode qui touche au navigateur.
disable-model-invocation: true
model: sonnet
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
3. Prérequis : `node` et `npx` dans le PATH (sous WSL, ceux de Linux, pas ceux de Windows) ;
   sinon, s'arrêter et le dire.
4. Chromium : l'agent lance la dernière version de `@playwright/mcp`, qui attend une révision
   précise de Chromium. L'installer si elle manque, avec le Playwright de ce même paquet :
   `npx -y -p @playwright/mcp@latest playwright-core install chromium` (sans effet si elle est
   déjà là). L'agent refait ce contrôle à chaque lancement, une nouvelle version du MCP ne le
   laisse donc pas sans navigateur.
5. Anciennes révisions : l'installation de l'étape 4 supprime d'elle-même les navigateurs
   qu'aucun Playwright installé ne référence plus. Il en reste une seule par version, sauf si
   une entrée du cache npx (`~/.npm/_npx/*/package.json`) ou un paquet global
   (`npm ls -g --depth=0`) fixe encore une ancienne version de `@playwright/mcp` ou de
   `playwright` : les signaler, avec la révision qu'ils retiennent, sans rien supprimer d'office.
6. Rapport : fichiers créés, mis à jour ou laissés, révision de Chromium, et rappel qu'un agent
   installé n'est visible qu'à la session suivante (ou après `/agents`).

Les agents de navigateur propres à un projet (connexion enregistrée à un service, par exemple)
restent dans ce projet ou dans `~/.claude/agents/`, sur le même modèle.
