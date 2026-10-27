---
name: simplify-review
description: Enchaîne /simplify puis /code-review — d'abord le nettoyage qualité (réutilisation, simplification, efficacité) appliqué au code, ensuite la revue de correction sur le diff résultant. Sans cible, porte sur les modifications en cours ; avec une branche en cible, porte sur cette branche depuis n'importe quel checkout, sans changer de branche. Les autres arguments sont transmis tels quels à /code-review.
argument-hint: "[low|medium|high|max] [--fix] [branche|cible]"
disable-model-invocation: true
---

# Simplify puis Code review

Exécute les deux revues intégrées l'une après l'autre, dans cet ordre.

## Étape 0 — Cible

Dans `$ARGUMENTS`, repère une éventuelle cible : le premier argument qui n'est ni un niveau
(`low`, `medium`, `high`, `xhigh`, `max`, `ultra`) ni une option (`--…`).

- **Pas de cible, ou un chemin de fichier** : mode courant — les étapes 1 et 2 portent sur le
  répertoire de travail, comme `/simplify` et `/code-review` le font d'eux-mêmes.
- **Une branche** (`git rev-parse --verify --quiet <cible>` réussit, ou `<base>...<branche>`) :
  mode branche.
  - Branche de base : celle de la forme `<base>...<branche>`, sinon `main`.
  - Dossier de la branche : la ligne `worktree` qui précède `branch refs/heads/<branche>` dans
    `git worktree list --porcelain`. Si la branche n'est extraite dans aucun worktree, en créer un
    temporaire dans le scratchpad : `git worktree add <scratchpad>/simplify-<branche> <branche>`.
  - Si `git -C <dossier> status --porcelain` montre des fichiers suivis modifiés ou des fichiers
    non suivis (hors liens `.venv` et `node_modules`), **s'arrêter** : la branche a du travail non
    commité, sa session n'a pas fini. Le dire, avec la liste.

## Étape 1 — Simplify

**Mode courant** : invoque la compétence `simplify` et **laisse-la aller jusqu'au bout**, y compris
l'application de ses corrections au répertoire de travail. Ne pré-visualise pas ses changements et
ne les réécris pas à la main : c'est elle qui les applique.

**Mode branche** : invoque la compétence `simplify` en lui précisant que :
- le code à nettoyer est le diff `git diff <base>...<branche>`, pas l'arbre courant ;
- les fichiers à lire et à modifier sont ceux du dossier de la branche (chemins absolus sous
  `<dossier>/`), jamais ceux du checkout courant.

Ses corrections appliquées, si elle a modifié des fichiers : vérifie-les avec
`scripts/verifier.sh` lancé depuis `<dossier>` s'il existe, puis commite-les sur la branche,
depuis ce dossier : `git -C <dossier> add <fichiers modifiés>` puis
`git -C <dossier> commit -m "Simplify : <résumé>"`. Jamais de push.

## Étape 2 — Code review

Une fois les modifications de l'étape 1 écrites (et, en mode branche, commitées), invoque la
compétence `code-review` en lui passant `$ARGUMENTS` tels quels (niveau d'effort, `--fix`…), la
cible remplacée en mode branche par `<base>...<branche>` pour que le commit de l'étape 1 soit relu.
Si aucun niveau n'est fourni, ne rien inventer : `code-review` reprend d'elle-même le dernier niveau
utilisé. En mode branche avec `--fix`, les corrections se font dans `<dossier>` et se commitent sur
la branche comme à l'étape 1.

**L'ordre compte** : `code-review` passe en second pour relire le diff *après* nettoyage
et attraper ce que `simplify` aurait pu casser au passage.

## Étape 3 — Compte rendu

Termine par un seul message qui rapporte les deux passes :

1. la cible (mode courant, ou branche, base et dossier) ;
2. ce que `simplify` a effectivement modifié, et le commit créé en mode branche ;
3. les constats de `code-review` (et, si `--fix` était demandé, ce qui a été corrigé).

Si un worktree temporaire a été créé, le retirer : `git worktree remove <dossier>`.
