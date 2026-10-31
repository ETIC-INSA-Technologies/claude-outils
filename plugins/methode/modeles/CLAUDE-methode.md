## Tests et vérifications

**Fin de tâche : `scripts/verifier.sh [{{CIBLES}}]`** (sans cible : tout). Il rejoue les contrôles
de la CI, une ligne par étape, et **ne relance pas une étape dont les fichiers n'ont pas changé**
depuis son dernier succès. `--corriger` applique d'abord les formateurs (en worktree seulement) ;
`--force` ignore le cache. **Lire la dernière ligne** : `✔` tout a été joué ; `⚠` vert mais quelque
chose reste à faire (étape non jouée, fichier régénéré à commiter, constat d'un contrôle :
dépendances installées en retard — la commande est donnée —, vulnérabilité que la CI refusera).
Un échec affiche la fin de son journal et le chemin du journal complet : le lire, ne pas relancer
pour voir la sortie. Ne pas lancer de suite complète à la main.

En itération, seulement le(s) fichier(s) concerné(s) :
{{ITERATION}}
Jamais de `| tail` sur un test : il masque le code de retour et le nom du test fautif.

## Travail en parallèle

Méthode du plugin `methode` (dépôt claude-outils) : `docs/convention.md` du plugin la détaille.

- **Toute tâche qui modifie du code se fait dans un worktree créé depuis `main`** : `EnterWorktree`
  (outil différé : `ToolSearch`), puis `scripts/preparer-worktree.sh` (relie les dépendances
  installées au checkout principal — ne jamais y lancer d'installation, elle écrirait dans celles
  de `main` ; un `package-lock.json` modifié reçoit du script des `node_modules` propres au
  worktree, quand le dépôt en déclare l'installation). Ne pas créer un worktree depuis une branche non fusionnée (seuls les sous-agents
  partent de la branche de leur session). Lecture, diagnostic, audit sans correction : sur `main`,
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
  - **aspect sensible pour la sécurité** — authentification, sessions, droits et contrôle d'accès ;
    secrets, clés, chiffrement ; entrée non fiable qui atteint une requête SQL, une commande
    shell, un chemin de fichier, du HTML ou une désérialisation ; upload, redirection, requête
    sortante vers une URL fournie ; cookies, CORS, CSP et en-têtes de sécurité ; exposition
    réseau, permissions, secrets ou droits de la CI et du déploiement → `/simplify`,
    `/code-review medium`, puis `/security-review` en dernier, sur le diff final ;
  - dans le doute, le circuit complet (avec `/security-review` si le doute porte sur la
    sécurité) ; le niveau retenu est dit dans la question de fusion.

  Corrections appliquées et revérifiées, commit sur sa branche (`git add <ses fichiers>`). Puis
  **demander à {{RESPONSABLE}} : « Fusionner `<branche>` dans main ? »**, avec le résumé et la
  dernière ligne de `verifier.sh`.
- **Sur son accord, fusionner en squash** : `ExitWorktree` (garder le worktree), puis sur `main`
  `git merge --squash <branche>` — un seul commit par tâche sur `main`, pas de commits
  intermédiaires ni de commit de fusion. Résoudre les conflits (documents compris),
  `scripts/verifier.sh` une fois, puis `git commit` : titre ≤ 72 caractères qui dit la tâche,
  corps qui résume ses commits (`git log --oneline main..<branche>`). Enfin `git worktree remove
  <chemin>` et `git branch -D <branche>` (`-D` : après un squash, git ne voit pas la branche comme
  fusionnée). **Jamais de push** : c'est {{RESPONSABLE}} qui pousse.
- **Sous-agents** qui modifient du code : `subagent_type: "methode:implementeur"` (son worktree
  part du HEAD de la session) ; un audit en lecture seule : `subagent_type: "methode:auditeur"`.
  La session fusionne chaque branche d'agent dans la sienne dès son rapport, lance `verifier.sh`,
  puis supprime aussitôt le worktree et la branche de l'agent (une commande git simple par appel) ;
  les correctifs se font dans sa propre branche. Puis fin de tâche comme ci-dessus.
- **Modèle d'un sous-agent, à la mesure de sa tâche** (paramètre `model` de l'outil Agent, même
  critère que la relecture) : tâche bornée et mécanique sans changement de contrat →
  `model: "sonnet"` ; sinon pas de `model`, l'agent garde celui de la session. Dans le doute, le
  modèle de la session. Le rapport de la session dit le modèle retenu pour chaque agent.
- **Navigateur** : seulement par le sous-agent `subagent_type: "navigateur"` (portée utilisateur,
  installé par `/methode:installer-navigateur`), pas de MCP Playwright dans la session. Contrôle
  final d'une fonctionnalité terminée (après `verifier.sh` vert, avant la relecture), tous les
  contrôles dans un même passage. Ses captures sont sous `.playwright-mcp/`, que la session
  supprime après les avoir lues.
- **Sur `main`, arbre partagé** : jamais de `git stash`, `reset`, `checkout -- .`, `add -A` ni
  `verifier.sh --corriger` (il refuse) ; ne lister que ses propres fichiers.

## Conduite

- **Fin de tour** : dire ce qui est fait, ce qui ne l'est pas, et comment reprendre. Après une
  interruption ou une reprise, relire `git status` et `git log` avant d'agir. Sessions disparues
  après un redémarrage (restées dans leur worktree) : `/methode:reprendre-sessions`, ou
  `scripts/reprendre-sessions.sh` depuis un terminal.
- **Ne pas élargir la demande** : ne jamais assouplir une validation, retirer une explication ou un
  garde-fou existant sans l'avoir proposé à {{RESPONSABLE}}.
- **Modifier le code avec Edit/Write**, pas par heredoc ou script : le suivi des fichiers et
  `/rewind` ne voient que les premiers.
- **Une commande à faire lancer par {{RESPONSABLE}}** dit où (poste, serveur, conteneur,
  interface), ce qu'elle fait et le résultat attendu.
- **Secrets** : jamais recopiés dans une réponse, un fichier ou une consigne d'agent ; si
  {{RESPONSABLE}} en colle un, le signaler pour qu'il soit renouvelé.
