---
name: reprendre-sessions
description: Rouvre, un onglet Windows Terminal chacune, les sessions Claude Code restées dans un worktree du dépôt courant après un redémarrage (poste éteint, VS Code fermé). Poste WSL seulement.
argument-hint: "[--liste]"
disable-model-invocation: true
model: sonnet
---

# Reprendre les sessions des worktrees

Lance, depuis la racine du dépôt courant :

```bash
bash "${CLAUDE_SKILL_DIR}/reprendre-sessions.sh" $ARGUMENTS
```

`--liste` montre les sessions sans rien ouvrir. Le script ignore les worktrees des sous-agents
(`agent-*`) et les sessions déjà ouvertes ailleurs ; chaque session rouverte attend un message,
rien ne repart seul.

Rapporte sa sortie telle quelle. S'il répond « wt.exe introuvable » (hors WSL), donne pour chaque
session listée la commande à lancer dans son worktree : `claude --resume <id>`.
