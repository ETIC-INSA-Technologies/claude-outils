"""Tests du hook garde_fous.py : `python3 -m unittest discover -s plugins/methode/hooks`."""

import json
import os
import subprocess
import sys
import tempfile
import unittest

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "garde_fous.py")


def git(dossier, *args):
    subprocess.run(["git", "-C", dossier, *args], check=True, capture_output=True)


class GardeFous(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.main = os.path.join(cls.tmp.name, "depot")
        os.makedirs(os.path.join(cls.main, "scripts"))
        open(os.path.join(cls.main, "scripts", "verifier.sh"), "w").close()
        open(os.path.join(cls.main, "a.py"), "w").close()
        with open(os.path.join(cls.main, ".gitignore"), "w") as f:
            f.write("ignore/\n")
        git(cls.main, "init", "-q", "-b", "main")
        identite = ("-c", "user.name=t", "-c", "user.email=t@t")
        git(cls.main, *identite, "add", "scripts", "a.py", ".gitignore")
        git(cls.main, *identite, "commit", "-qm", "init")
        cls.wt = os.path.join(cls.tmp.name, "wt")
        git(cls.main, "worktree", "add", "-q", "-b", "tache", cls.wt)
        cls.hors = os.path.join(cls.tmp.name, "hors")
        os.makedirs(cls.hors)
        git(cls.hors, "init", "-q", "-b", "main")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def appel(self, outil, entree, cwd):
        r = subprocess.run(
            [sys.executable, "-I", HOOK],
            input=json.dumps({"tool_name": outil, "tool_input": entree, "cwd": cwd}),
            capture_output=True,
            text=True,
            check=True,
        )
        if not r.stdout.strip():
            return None
        return json.loads(r.stdout)["hookSpecificOutput"]["permissionDecision"]

    def bash(self, commande, cwd):
        return self.appel("Bash", {"command": commande}, cwd)

    def test_push_et_fusion_github_sur_accord_partout(self):
        for cwd in (self.main, self.wt, self.hors):
            self.assertEqual(self.bash("git push origin HEAD:main", cwd), "ask")
        for commande in (
            "git --no-pager push",
            "git -P push",
            "bash -c 'git push origin main'",
            "bash <<EOF\ngit push\nEOF",
        ):
            self.assertEqual(self.bash(commande, self.hors), "ask", commande)
        self.assertEqual(self.bash("cd x && gh pr merge 3 --squash", self.hors), "ask")
        self.assertIsNone(self.bash("git log --oneline origin/main..main", self.main))
        self.assertIsNone(self.bash('git commit -m "push x"', self.wt))

    def test_chemin_entre_guillemets_et_cwd_du_shell(self):
        self.assertEqual(self.bash(f'git -C "{self.main}" stash', self.hors), "deny")
        self.assertIsNone(self.bash(f"git -C {self.main} diff > diff.txt", self.hors))
        self.assertEqual(self.bash(f"git -C {self.hors} log > a.py", self.wt), "deny")
        self.assertIsNone(self.bash("(( n > 0 )) && echo ok", self.wt))
        self.assertIsNone(self.bash("[[ a > b ]] && echo ok", self.wt))

    def test_checkout_principal(self):
        for commande in (
            "git stash",
            "git reset --hard HEAD",
            "git checkout -- .",
            "git restore .",
            "git clean -fd",
            "git commit -m x",
            f"git -C {self.main} stash",
            "git merge tache",
            "git pull",
            "git switch tache",
            "git checkout -b autre",
            "git cherry-pick abc",
            "cp /tmp/x a.py",
            "rm a.py",
        ):
            self.assertEqual(self.bash(commande, self.main), "deny", commande)
        self.assertIsNone(self.bash("git merge --abort", self.main))
        self.assertIsNone(self.bash("rm -rf ignore/captures", self.main))
        os.makedirs(os.path.join(self.main, "ignore"), exist_ok=True)
        self.assertIsNone(self.bash(f"rm -rf {self.main}/ignore", self.main))
        self.assertIsNone(self.bash("S=/tmp/s; mkdir -p $S/plug", self.main))
        self.assertIsNone(self.bash("rm /tmp/x", self.main))
        self.assertIsNone(self.bash("git stash list", self.main))
        self.assertIsNone(self.bash("git checkout -- a.py", self.main))
        self.assertIsNone(self.bash("git merge --squash tache", self.main))
        self.assertIsNone(self.bash("git stash", self.wt))
        self.assertIsNone(self.bash("git commit -m x", self.wt))

    def test_commit_du_squash_permis(self):
        squash = os.path.join(self.main, ".git", "SQUASH_MSG")
        open(squash, "w").close()
        try:
            self.assertIsNone(self.bash("git commit -m tache", self.main))
            self.assertIsNone(self.appel("Edit", {"file_path": f"{self.main}/a.py"}, self.main))
        finally:
            os.remove(squash)

    def test_ajout_de_tout_l_arbre(self):
        for commande in ("git add -A", "git add .", "git add -u", "git commit -am x"):
            self.assertEqual(self.bash(commande, self.wt), "deny", commande)
        self.assertIsNone(self.bash("git add a.py scripts/verifier.sh", self.wt))

    def test_installation_en_worktree(self):
        for commande in ("npm ci", "cd frontend && npm install", "pip install x", "uv sync"):
            self.assertEqual(self.bash(commande, self.wt), "deny", commande)
        self.assertIsNone(self.bash("uv sync --locked --dry-run", self.wt))
        self.assertIsNone(self.bash("npm info react", self.wt))
        self.assertIsNone(self.bash("npm ci", self.hors))

    def test_test_tronque(self):
        self.assertEqual(self.bash(".venv/bin/python -m pytest t.py | tail -5", self.wt), "deny")
        self.assertEqual(self.bash("scripts/verifier.sh 2>&1 | tail -1", self.wt), "deny")
        self.assertIsNone(self.bash(".venv/bin/python -m pytest t.py", self.wt))
        vitest = "cd x; timeout 60 npx vitest run a.test.tsx | tail"
        self.assertEqual(self.bash(vitest, self.wt), "deny")
        self.assertEqual(self.bash("scripts/verifier.sh |& tail -1", self.wt), "deny")
        self.assertEqual(self.bash("uv run pytest | tail", self.wt), "deny")
        self.assertIsNone(self.bash("git log | head -3", self.wt))
        self.assertIsNone(self.bash("grep -n node scripts/verifier.sh | head -20", self.wt))
        self.assertIsNone(self.bash("S=/tmp/s; pytest t.py > $S/out.txt", self.wt))

    def test_ecriture_par_le_shell(self):
        for commande in (
            "cat >> a.py <<'EOF'\nx = 1 > 0\nEOF",
            "echo x > b.txt",
            "sed -i 's/a/b/' a.py",
            "printf x | tee -a a.py",
            "echo x 2> a.py",
            "echo x &> a.py",
            "sed --in-place s/a/b/ a.py",
            "printf x | tee --append a.py",
        ):
            self.assertEqual(self.bash(commande, self.wt), "deny", commande)
        for commande in (
            "cat > /tmp/x.py <<'EOF'\nprint(1 > 0)\nEOF",
            "pytest t.py > /dev/null 2>&1",
            "python3 -c 'print(1 > 0)'",
            "echo x > /tmp/y",
            "echo x > .git/notes.txt",
            "LC_ALL=C sed -i s/a/b/ /tmp/f",
            "echo x > ignore/journal.txt",
        ):
            self.assertIsNone(self.bash(commande, self.wt), commande)

    def test_edition_sur_le_checkout_principal(self):
        self.assertEqual(self.appel("Write", {"file_path": f"{self.main}/n.py"}, self.main), "deny")
        self.assertIsNone(self.appel("Edit", {"file_path": f"{self.wt}/a.py"}, self.main))
        self.assertIsNone(self.appel("Write", {"file_path": "/tmp/z.md"}, self.main))
        self.assertIsNone(
            self.appel("Write", {"file_path": f"{self.main}/ignore/local.json"}, self.main)
        )
        self.assertIsNone(self.appel("Write", {"file_path": f"{self.hors}/n.py"}, self.hors))


if __name__ == "__main__":
    unittest.main()
