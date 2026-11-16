#!/usr/bin/env python3
"""Garde-fous de la méthode : hook PreToolUse (Bash, Edit, Write, NotebookEdit).

Lit l'appel d'outil sur stdin et refuse ce que la convention interdit, au lieu de le laisser à la
discipline du modèle. Partout : tout `git push` et tout `gh pr merge` demandent l'accord de
l'utilisateur (un push sur main part souvent en production). Dans un dépôt qui suit la convention
(il a `scripts/verifier.sh`) :

- sur le checkout principal, arbre partagé, hors d'une fusion en cours : pas de modification de
  fichier suivi (Edit, Write, cp, mv, rm…), ni stash, reset --hard, restauration de tout l'arbre,
  clean, changement de branche, merge autre que `--squash`, pull, rebase, cherry-pick, apply, ni
  commit hors du squash ;
- pas de `git add -A|.|-u`, ni de `git commit -a` ;
- dans un worktree : pas d'installation de dépendances (elles sont reliées à celles de main) ;
- pas de `| tail` ni `| head` derrière un test ou `verifier.sh` ;
- pas d'écriture de fichier suivi par le shell (redirection, tee, sed -i) : Edit ou Write.

Les fichiers ignorés par git restent libres. C'est une analyse du texte de la commande, pas un
interpréteur : un chemin en variable (`git -C "$X"`) n'est pas suivi. Appelé à chaque commande de
chaque session : le dépôt se lit dans `.git`, et git n'est lancé qu'avant un refus, pour écarter
un fichier ignoré. Une panne interne laisse passer l'appel et s'écrit sur stderr.
"""

import functools
import itertools
import json
import os
import re
import subprocess
import sys

OPTIONS_GIT = r"(?:\s+(?:-[Cc]\s+\S+|--?[\w-]+(?:=\S+)?))*"
GIT = r"\bgit\b" + OPTIONS_GIT + r"\s+"
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1[^\n]*\n.*?^\s*\2\s*$", re.DOTALL | re.MULTILINE)
# Un mot simple entre guillemets (un chemin) garde son texte ; le reste est vidé.
MOT_ENTRE_GUILLEMETS = re.compile(r"'([^'\s$`]*)'|\"([^\"\s$`\\]*)\"")
GUILLEMETS = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
EXPRESSIONS = re.compile(r"\(\(.*?\)\)|\[\[.*?\]\]", re.DOTALL)
COMMANDES = re.compile(r"&&|\|\||;|\n|(?<![&>|<0-9])&(?![&>])")
TUBE = re.compile(r"(?<![|>])\|&?")
# Sans aucun de ces mots, aucune règle ne peut s'appliquer : sortie sans lire de dépôt.
PERTINENT = re.compile(
    r"\b(git|gh|pip3?|uv|npm|pnpm|yarn|tee|sed|perl|cp|mv|rm|touch|ln|mkdir|install)\b|>|\|"
)
PUSH = re.compile(GIT + r"push\b")
FUSION_GITHUB = re.compile(r"\bgh\s+pr\s+merge\b")
INSTALLATION = re.compile(
    r"\b(pip3?\s+install|uv\s+pip\s+install|uv\s+(sync|add|remove)"
    r"|npm\s+(install|i|ci|add|uninstall|update)|pnpm\s+(install|i|add)|yarn\s+(install|add))\b"
)
LANCEMENT_TEST = re.compile(
    r"^\(?\s*(?:\w+=\S*\s+|timeout\s+\S+\s+|bash\s+|env\s+|uv\s+run\s+|npx\s+)*"
    r"(\S*verifier\.sh|\S*pytest|\S*python3?\s+(?:-\w+\s+)*-m\s+pytest|vitest"
    r"|npm\s+(?:run\s+)?test)\b"
)
REDIRECTION = re.compile(r"(?<![<>])[\d&]?>>?\|?\s*([^\s;&|<>()]+)")
TEE = re.compile(r"\btee((?:\s+-[-\w]+)*)\s+([^\s;&|<>()]+)")
EDITION_EN_PLACE = re.compile(r"\b(sed|perl)\b(?=.*\s(-[a-zA-Z]*i|--in-place)\b)")
COMMANDE_FICHIERS = re.compile(r"^(?:\w+=\S*\s+)*(cp|mv|rm|touch|ln|mkdir|install)\b")
INTERDITS_PRINCIPAL = [
    (re.compile(GIT + r"stash\b(?!\s+(list|show)\b)"), "`git stash`"),
    (re.compile(GIT + r"reset\b.*--(hard|merge|keep)\b"), "`git reset --hard`"),
    (re.compile(GIT + r"(checkout|restore)\b.*\s(\.|:/)(\s|$)"), "restaurer tout l'arbre"),
    (re.compile(GIT + r"clean\b"), "`git clean`"),
    (re.compile(GIT + r"(switch|checkout\s+-[bB])\b"), "changer de branche"),
    (re.compile(GIT + r"merge\b(?!.*--(squash|abort|continue|quit)\b)"), "`git merge` hors squash"),
    (re.compile(GIT + r"(pull|rebase|cherry-pick|am|apply)\b"), "`git pull/rebase/apply`"),
]


class Depot:
    """Dépôt git lu dans son `.git`, sans lancer git."""

    def __init__(self, racine):
        self.racine = racine
        point_git = os.path.join(racine, ".git")
        self.principal = os.path.isdir(point_git)
        self.git_dir = point_git
        if not self.principal:
            with open(point_git, encoding="utf-8") as f:
                lien = f.read().strip().removeprefix("gitdir:").strip()
            self.git_dir = os.path.normpath(os.path.join(racine, lien))
        self.convention = os.path.isfile(os.path.join(racine, "scripts", "verifier.sh"))

    def sur_main(self):
        with open(os.path.join(self.git_dir, "HEAD"), encoding="utf-8") as f:
            return f.read().strip() in ("ref: refs/heads/main", "ref: refs/heads/master")

    def fusion_en_cours(self):
        return any(
            os.path.exists(os.path.join(self.git_dir, f)) for f in ("SQUASH_MSG", "MERGE_HEAD")
        )

    def contient(self, chemin):
        """Vrai pour un fichier de l'arbre que git suit ou suivrait (ni `.git/`, ni ignoré)."""
        if not chemin.startswith(self.racine + os.sep):
            return False
        if chemin.startswith(os.path.join(self.racine, ".git") + os.sep):
            return False
        # `dossier/` : sans la barre, un motif d'ignore de dossier ne s'applique pas.
        nom = chemin + os.sep if os.path.isdir(chemin) else chemin
        r = subprocess.run(
            ["git", "-C", self.racine, "check-ignore", "-q", "--no-index", nom],
            capture_output=True,
            timeout=5,
            check=False,
        )
        return r.returncode != 0


@functools.lru_cache
def depot_de(chemin):
    """Dépôt qui contient le chemin (le `.git` le plus proche en remontant), ou None."""
    dossier = chemin
    while True:
        if os.path.exists(os.path.join(dossier, ".git")):
            return Depot(dossier)
        parent = os.path.dirname(dossier)
        if parent == dossier:
            return None
        dossier = parent


def resoudre(chemin, cwd):
    chemin = os.path.expanduser(chemin)
    return os.path.normpath(chemin if os.path.isabs(chemin) else os.path.join(cwd, chemin))


def verifier_ecriture(chemin):
    """Refus d'une modification de fichier sur le checkout principal (Edit, Write)."""
    d = depot_de(os.path.dirname(chemin))
    if d and d.convention and d.principal and not d.fusion_en_cours() and d.contient(chemin):
        return (
            f"{chemin} est sur le checkout principal de {d.racine}, arbre partagé : toute "
            "modification se fait dans un worktree (EnterWorktree, puis "
            "scripts/preparer-worktree.sh). Seule exception : résoudre les conflits d'un "
            "`git merge --squash` en cours."
        )
    return None


def mots_apres(segment, commande):
    """Arguments d'une commande (sans les options), à partir du mot `commande`."""
    mots = segment.split()
    debut = next(i for i, m in enumerate(mots) if os.path.basename(m) == commande)
    return [m for m in mots[debut + 1 :] if not m.startswith("-") and m != "''" and "$" not in m]


def cibles_shell(segment, cwd):
    """Fichiers qu'un segment de commande écrit : redirections, tee, sed -i, perl -i."""
    cibles = [c for c in REDIRECTION.findall(segment) if "$" not in c]
    cibles += [m.group(2) for m in TEE.finditer(segment) if "$" not in m.group(2)]
    m = EDITION_EN_PLACE.search(segment)
    if m:
        fichiers = mots_apres(segment, m.group(1))
        # Sans -e ni -f, le premier argument de sed est son script, pas un fichier.
        if m.group(1) == "sed" and not re.search(r"\s(-e|-f|--expression|--file)\b", segment):
            fichiers = fichiers[1:]
        cibles += fichiers
    return [resoudre(c, cwd) for c in cibles if not c.startswith(("/dev/", "''"))]


def preparer(commande):
    """Texte analysable : heredocs, expressions et chaînes entre guillemets neutralisés."""
    texte = HEREDOC.sub(lambda m: m.group(0).split("\n", 1)[0], commande)
    texte = MOT_ENTRE_GUILLEMETS.sub(lambda m: m.group(1) or m.group(2) or "''", texte)
    return EXPRESSIONS.sub("''", GUILLEMETS.sub("''", texte))


def analyser_bash(commande, cwd):
    refus, accords = [], []
    # Sur le texte brut : un push dans `bash -c '…'` ou un heredoc compte aussi.
    if PUSH.search(commande):
        accords.append("`git push` : un push sur main part souvent en production.")
    if FUSION_GITHUB.search(commande):
        accords.append("`gh pr merge` fusionne sur GitHub, souvent en production.")

    texte = preparer(commande)
    if not PERTINENT.search(texte):
        return refus, accords
    for commande_simple in COMMANDES.split(texte):
        elements = [e.strip() for e in TUBE.split(commande_simple)]
        for segment, suivant in itertools.zip_longest(elements, elements[1:], fillvalue=""):
            m = re.match(r"cd\s+([^\s;&|]+)$", segment)
            if m:
                cwd = resoudre(m.group(1), cwd)
                continue
            refus += ecritures_shell(segment, cwd)
            m = re.search(r"\bgit\b" + OPTIONS_GIT + r"\s+-C\s+(\S+)", segment)
            if m and ("$" in m.group(1) or m.group(1) == "''"):
                continue
            ici = resoudre(m.group(1), cwd) if m else cwd
            d = depot_de(ici)
            if d and d.convention:
                refus += regles_du_depot(segment, suivant, cwd, d)
    return refus, accords


def ecritures_shell(segment, cwd):
    """Refus des fichiers suivis d'un dépôt sous convention qu'un segment écrit par le shell."""
    refus = []
    for cible in cibles_shell(segment, cwd):
        dc = depot_de(os.path.dirname(cible))
        if dc and dc.convention and dc.contient(cible):
            refus.append(
                f"écriture de {cible} par le shell : modifier un fichier du dépôt avec Edit "
                "ou Write (suivis par /rewind) ; un fichier temporaire va dans le scratchpad."
            )
    return refus


def regles_du_depot(segment, suivant, cwd, d):
    """Refus d'un segment de commande qui vise un dépôt sous convention (cwd : celui du shell)."""
    refus = []
    if LANCEMENT_TEST.match(segment) and re.match(r"(tail|head)\b", suivant):
        refus.append(
            "`| tail` ou `| head` derrière un test ou verifier.sh masque le code de retour "
            "et le nom du test fautif : lancer sans, ou lire le journal indiqué."
        )
    if re.search(GIT + r"add\b(?:.*\s)?(-A|--all|\.|:/|-u|--update)(\s|$)", segment):
        refus.append("`git add` de tout l'arbre : lister ses propres fichiers.")
    if re.search(GIT + r"commit\b(?:.*\s)?(-a\w*|--all)(\s|$)", segment):
        refus.append("`git commit -a` : ajouter ses propres fichiers par `git add <fichiers>`.")

    if d.principal and not d.fusion_en_cours():
        partage = (
            f"sur le checkout principal de {d.racine} : arbre partagé avec d'autres sessions ; "
            "travailler dans un worktree, main ne reçoit que `git merge --squash <branche>`."
        )
        refus += [f"{nom} {partage}" for motif, nom in INTERDITS_PRINCIPAL if motif.search(segment)]
        if re.search(GIT + r"commit\b", segment) and d.sur_main():
            refus.append(f"commit hors d'une fusion {partage}")
        m = COMMANDE_FICHIERS.match(segment)
        if m and any(d.contient(resoudre(f, cwd)) for f in mots_apres(segment, m.group(1))):
            refus.append(f"`{m.group(1)}` d'un fichier du dépôt {partage}")
    elif not d.principal and INSTALLATION.search(segment) and "--dry-run" not in segment:
        refus.append(
            "installation de dépendances dans un worktree : elles sont reliées à celles de "
            "main et y écriraient. Relancer scripts/preparer-worktree.sh ; une dépendance "
            "nouvelle se signale au responsable."
        )
    return refus


def decision(evenement):
    outil = evenement.get("tool_name")
    entree = evenement.get("tool_input") or {}
    cwd = evenement.get("cwd") or os.getcwd()
    if outil == "Bash":
        return analyser_bash(entree.get("command", ""), cwd)
    chemin = entree.get("file_path") or entree.get("notebook_path")
    if outil in ("Edit", "Write", "NotebookEdit") and chemin:
        motif = verifier_ecriture(resoudre(chemin, cwd))
        return ([motif] if motif else []), []
    return [], []


def main():
    try:
        refus, accords = decision(json.load(sys.stdin))
    except Exception as e:  # noqa: BLE001 — un garde-fou en panne ne bloque pas le travail
        print(f"garde_fous.py en panne, appel laissé passer : {e!r}", file=sys.stderr)
        return
    if refus:
        choix, motifs = "deny", list(dict.fromkeys(refus))
    elif accords:
        choix, motifs = "ask", accords
    else:
        return
    print(
        json.dumps(
            {
                "hookSpecificOutput": {
                    "hookEventName": "PreToolUse",
                    "permissionDecision": choix,
                    "permissionDecisionReason": "Méthode : " + " ".join(motifs),
                }
            },
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
