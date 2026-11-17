## Tests et vérifications

**Fin de tâche : `scripts/verifier.sh [{{CIBLES}}]`** (sans cible : tout). Il rejoue les contrôles
de la CI, une ligne par étape, et **ne relance pas une étape dont les fichiers n'ont pas changé**
depuis son dernier succès. `--corriger` applique d'abord les formateurs (en worktree seulement) ;
`--force` ignore le cache. Une étape marquée « sur demande » (build Docker des images : plusieurs
minutes, la CI la rejoue) n'est jouée que si sa cible est nommée ; une ligne `–` le rappelle.
**Lire la dernière ligne** : `✔` tout a été joué (hors étapes sur demande) ; `⚠` vert mais quelque
chose reste à faire (étape non jouée, fichier régénéré à commiter, constat d'un contrôle :
dépendances installées en retard — la commande est donnée —, vulnérabilité que la CI refusera).
Un échec affiche la fin de son journal et le chemin du journal complet : le lire, ne pas relancer
pour voir la sortie. Ne pas lancer de suite complète à la main.

En itération, seulement le(s) fichier(s) concerné(s) :
{{ITERATION}}

## Travail en parallèle

Méthode du plugin `methode` (dépôt claude-outils) : `docs/convention.md` du plugin la détaille.

- **Toute tâche qui modifie du code se fait dans un worktree créé depuis `main`** : `EnterWorktree`
  (outil différé : `ToolSearch`), puis `scripts/preparer-worktree.sh` (relie les dépendances
  installées au checkout principal ; un `package-lock.json` modifié reçoit du script des
  `node_modules` propres au worktree, quand le dépôt en déclare l'installation). Ne pas créer un
  worktree depuis une branche non fusionnée (seuls les sous-agents partent de la branche de leur
  session). Lecture, diagnostic, audit sans correction : sur `main`,
  rien à commiter.
- **Un worktree part du dernier commit** : il ne voit pas les modifications non commitées de `main`.
  Si la tâche en dépend, demander à {{RESPONSABLE}} de les commiter avant de commencer.
- **Fin de tâche, sans attendre qu'on le demande** : `scripts/verifier.sh` vert, puis une relecture
  (outil Skill) **à la mesure du risque** :
  - **risque faible** — diff petit (≤ 150 lignes hors tests et fichiers générés) **sans changement
    de contrat** : UI, textes, styles, documentation, tests seuls → un seul passage,
    `/code-review low` ;
  - **sinon** — route, schéma exposé ou contrat d'API, migration, action destructrice ou
    irréversible, intégration externe, auth et droits, ou diff plus gros → `/simplify` puis
    `/code-review medium` ;
  - dans le doute, le circuit complet. Les réponses ne disent ni le niveau retenu ni pourquoi.

  Corrections appliquées et revérifiées, commit sur sa branche (`git add <ses fichiers>`). Puis
  **demander à {{RESPONSABLE}} : « Fusionner `<branche>` dans main ? »**, avec le résumé et la
  dernière ligne de `verifier.sh`.
- **Sur son accord, fusionner en squash** : `ExitWorktree` (garder le worktree), puis sur `main`
  `git merge --squash <branche>` — un seul commit par tâche sur `main`, pas de commits
  intermédiaires ni de commit de fusion. Résoudre les conflits (documents compris),
  `scripts/verifier.sh` une fois, puis `git commit` : titre ≤ 72 caractères qui dit la tâche,
  corps qui résume ses commits (`git log --oneline main..<branche>`). Enfin `git worktree remove
  <chemin>` et `git branch -D <branche>` (`-D` : après un squash, git ne voit pas la branche comme
  fusionnée). **Pas de push** : c'est {{RESPONSABLE}} qui pousse.
- **Sous-agents** qui modifient du code : `subagent_type: "methode:implementeur"` (son worktree
  part du HEAD de la session) ; un audit sans correction : `general-purpose`, consigne de ne rien
  modifier et de rendre des constats vérifiés (`fichier:ligne`, preuve, gravité). La session fusionne chaque branche d'agent dans la sienne dès son rapport, lance `verifier.sh`,
  puis supprime aussitôt le worktree et la branche de l'agent (une commande git simple par appel) ;
  les correctifs se font dans sa propre branche. Puis fin de tâche comme ci-dessus.
- **Modèle d'un sous-agent** : `implementeur` et `navigateur` sont sur Sonnet par
  défaut. Leur passer `model: "opus"` quand la tâche demande du jugement, même critère que la
  relecture (route, schéma ou contrat, migration, action destructrice, intégration externe, auth
  et droits). `Explore` et `general-purpose` prennent sinon le modèle de la session : leur passer
  `model: "sonnet"` pour une recherche ou une tâche mécanique. Le rapport de la session dit le
  modèle retenu pour chaque agent.
- **Navigateur** : seulement par le sous-agent `subagent_type: "navigateur"` (portée utilisateur,
  installé par `/methode:installer-navigateur`), pas de MCP Playwright dans la session. Contrôle
  final d'une fonctionnalité terminée (après `verifier.sh` vert, avant la relecture), tous les
  contrôles dans un même passage. Ses captures sont sous `.playwright-mcp/`, que la session
  supprime après les avoir lues.
- **Garde-fous** (hooks du plugin) : sur le checkout principal, arbre partagé, ils refusent toute
  modification d'un fichier suivi hors d'une fusion en cours (Edit/Write, cp/mv/rm, stash,
  reset --hard, restauration de l'arbre, clean, changement de branche, merge hors squash, pull,
  rebase, commit hors squash) ; partout, `git add -A`, `commit -a`, une installation en
  worktree, l'écriture d'un fichier du dépôt par le shell et un test tronqué par `| tail` ; ils
  demandent l'accord pour tout push et tout `gh pr merge`. Lire leur motif, ne pas les contourner.
- **Session isolée dans un worktree** : le harnais refuse les commandes trop complexes pour être
  vérifiées (variables, boucles, `$(…)`, heredoc, arithmétique) et les commandes git qui visent
  un autre dossier. Une commande simple par appel ; un fichier temporaire s'écrit avec Write dans
  le scratchpad.

## Conduite

- **Fin de tour** : d'abord, en une ligne, ce qu'on attend de {{RESPONSABLE}} — rien (terminé),
  un accord (« Fusionner `<branche>` dans main ? »), une information, une décision (options et
  recommandation), ou le feu vert pour continuer (ce qui reste). Ensuite, court : ce qui change
  pour lui, ce qui n'est pas fait, comment reprendre. Ni récit du travail ni du circuit de
  vérification ; un détail technique seulement s'il sert sa réponse.
- **Reprise** : après une interruption, relire `git status` et `git log` avant d'agir. Sessions
  disparues après un redémarrage (restées dans leur worktree) : `/methode:reprendre-sessions`,
  ou `scripts/reprendre-sessions.sh` depuis un terminal.
- **Ne pas élargir la demande** : ne jamais assouplir une validation, retirer une explication ou un
  garde-fou existant sans l'avoir proposé à {{RESPONSABLE}}.
- **Modifier le code avec Edit/Write**, pas par script : le suivi des fichiers et `/rewind` ne
  voient que les premiers (redirections, `tee` et `sed -i` sont refusés par hook).
- **Une commande à faire lancer par {{RESPONSABLE}}** dit où (poste, serveur, conteneur,
  interface), ce qu'elle fait et le résultat attendu.
- **Secrets** : jamais recopiés dans une réponse, un fichier ou une consigne d'agent ; si
  {{RESPONSABLE}} en colle un, le signaler pour qu'il soit renouvelé.
