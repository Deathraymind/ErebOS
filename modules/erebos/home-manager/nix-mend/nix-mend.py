#!/usr/bin/env python3
"""nix-mend: find and fix NixOS evaluation warnings, one at a time.

  nix-mend check [HOST...]            list problems, change nothing
  nix-mend fix   [HOST...]            fix them one by one on a new git branch
  nix-mend bump  [XX.YY] [--force]    fix everything, then move to a new release
  nix-mend step  [HOST...]            one step of a fix, for use inside opencode
  nix-mend merge                      merge the finished steps into your branch
  nix-mend stop                       cancel the steps and go back to your branch
  nix-mend status                     show the report from the last/current run
  nix-mend wait                       follow a --bg run live, with diffs, until it ends

The script owns the loop: evaluate, search, retry, revert, commit. The model gets
one warning per call, in a fresh session, with every line that uses the old name
already found for it. It can only edit .nix files.
fix and bump edit a separate git worktree. step edits your checkout, on a new branch,
so opencode can show the edits.
"""

import argparse
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ATTEMPTS = 3
MAX_ISSUES = 200  # safety stop, not a target
MAX_HITS = 20  # search results given to the model
VERSION = r"\d\d\.(?:05|11)"
WARN = re.compile(r"^(?:trace: )?(?:evaluation )?warning: ")
NOISE = re.compile(
    r"^(warning|trace|error|evaluation warning|building|copying|"
    r"fetching|unpacking|downloading|these|this) ?|^/nix/store|^\s*$"
)


def run(cmd, cwd, **kw):
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, **kw)


def git(cwd, *args):
    p = run(["git", *args], cwd)
    if p.returncode:
        sys.exit(f"git {' '.join(args)} failed:\n{p.stderr}")
    return p.stdout.strip()


def short(text, n=170):
    text = " ".join(text.split())
    return text if len(text) <= n else text[: n - 1] + "…"


# ---------------------------------------------------------------- evaluating


class Issue:
    def __init__(self, kind, text):
        self.kind, self.text, self.hosts = kind, text, []
        lines = text.splitlines() or [""]
        first = lines[0] if len(lines[0]) > 30 else " ".join(lines[:2])
        # Line numbers shift when files are edited, so they can't be identity.
        self.key = (
            kind,
            re.sub(r":\d+(:\d+)?", "", first if kind == "warning" else text),
        )


class Repo:
    def __init__(self, path, jobs):
        self.path, self.jobs = Path(path), jobs

    def nix(self, *args):
        return run(
            ["nix", "--extra-experimental-features", "nix-command flakes", *args],
            self.path,
        )

    def hosts(self):
        p = self.nix(
            "eval",
            "--raw",
            ".#nixosConfigurations",
            "--apply",
            'c: builtins.concatStringsSep "\\n" (builtins.attrNames c)',
        )
        if p.returncode:
            sys.exit("Can't list nixosConfigurations:\n" + p.stderr[-2000:])
        return p.stdout.split()

    def prefixes(self):
        """How Nix names this repo's own files in its messages."""
        p = self.nix(
            "eval",
            "--raw",
            "--impure",
            "--expr",
            f'toString (builtins.getFlake "git+file://{self.path}")',
        )
        return [x for x in (p.stdout.strip(), str(self.path)) if x]

    def clean(self, text):
        for pre in self.own:
            text = text.replace(pre + "/", "")
        # Traces show this repo as «git+file:///path?...»/file.nix
        return re.sub(
            r"«git\+file://" + re.escape(str(self.path)) + r"[^»]*»/", "", text
        )

    def raw(self, host, *extra):
        # The eval cache swallows warnings on repeat runs, so it must be off.
        return self.nix(
            "eval",
            "--raw",
            "--no-eval-cache",
            *extra,
            f'.#nixosConfigurations."{host}".config.system.build.toplevel.drvPath',
        )

    def eval_host(self, host):
        p = self.raw(host)
        issues, cur = [], None
        for line in self.clean(p.stderr).splitlines():
            if (
                WARN.match(line)
                and "evaluation warning:" in line
                or line.startswith("trace: warning:")
            ):
                cur = [WARN.sub("", line)]
                issues.append(cur)
            elif cur is not None and not NOISE.match(line):
                cur.append(line)
            else:
                cur = None
        found = [Issue("warning", "\n".join(i)) for i in issues]
        if p.returncode:
            err = re.split(r"error:\s", self.clean(p.stderr))[-1].strip()
            found.insert(0, Issue("error", err))
        return {"issues": found, "drv": p.stdout.strip()}

    def eval(self, hosts):
        self.own = self.prefixes()
        with ThreadPoolExecutor(self.jobs) as pool:
            return dict(zip(hosts, pool.map(self.eval_host, hosts)))

    def locate(self, issue):
        """Files in this repo that the message or its stack trace points at."""
        spots = re.findall(r"([\w./+-]+\.nix)(?::(\d+))?", issue.text)
        extra = ["--show-trace"]
        if issue.kind == "warning":
            extra += ["--option", "abort-on-warn", "true"]
        trace = self.clean(self.raw(issue.hosts[0], *extra).stderr)
        # abort-on-warn stops at the FIRST warning; only trust it if that's ours.
        if issue.kind == "error" or issue.key[1][:80] in re.sub(
            r":\d+(:\d+)?", "", trace
        ):
            spots += reversed(re.findall(r"at ([\w./+-]+\.nix):(\d+)", trace))
        seen = {}
        for f, n in spots:
            if not f.startswith("/") and (self.path / f).is_file():
                seen.setdefault(f"{f}:{n}" if n else f)
        return list(seen)[:6]

    def grep(self, *words, files=()):
        """Lines in this repo's .nix files with any of these words: [(file, line, code)]"""
        p = run(
            [
                "git",
                "grep",
                "-nwF",
                *[x for w in words for x in ("-e", w)],
                "--",
                *(files or ["*.nix"]),
            ],
            self.path,
        )
        hits = [x.split(":", 2) for x in p.stdout.splitlines()]
        return [
            (f, n, code.strip())
            for f, n, code in hits
            if not code.strip().startswith("#")
        ]

    def search(self, issue):
        """Every place that uses the old name: (lines found, names not set anywhere)."""
        found, absent = {}, []
        for name in old_names(issue.text):
            parts = name.split(".")
            here = [p for p in parts if self.grep(p)]
            if len(parts) > 1 and parts[-1] not in here:
                absent.append(name)
            if not here:
                continue
            if len(parts) == 1:
                hits = self.grep(name)
                if len(hits) > MAX_HITS:  # a common word, such as "system"
                    hits = [h for h in hits if re.search(r"\bpkgs\b", h[2])] or hits
            else:
                # Nix splits a.b.c over several lines, so find the files that have
                # all the parts, then the lines with the last and the rarest part.
                files = []
                while here and not files:
                    sets = [{h[0] for h in self.grep(p)} for p in here[-3:]]
                    files = sorted(set.intersection(*sets))
                    if not files:
                        here = here[1:]
                per = {p: self.grep(p, files=files) for p in here[-3:]}
                hits = min(reversed(per.values()), key=len)  # ties: the deepest part
                last = per[here[-1]]
                hits = hits + (last if len(last) <= MAX_HITS // 2 else [])
            for h in hits:
                found.setdefault(h)
        lines = sorted(found, key=lambda h: (h[0], int(h[1])))
        return [f"{f}:{n}: {code[:140]}" for f, n, code in lines], absent


def old_names(text):
    """The names a message complains about, without the ones it recommends."""
    parts = re.split(r"\n\s*- ", text)
    if text.startswith("Failed assertions") and len(parts) > 2:  # several in one
        return list(dict.fromkeys(n for p in parts[1:] for n in old_names(p)))[:8]
    text = re.sub(r"/[\w./+-]+|[\w./+-]+\.nix\b", " ", text)  # file paths
    head = re.split(
        r"renamed to|replaced by|\b[Uu]se\s|has changed|[Dd]eclare |instead", text
    )[0]
    names = re.findall(r"[`'\"]([A-Za-z][\w.-]*)['\"`]", head)
    names = names or re.findall(r"\b[A-Za-z][\w-]*(?:\.[\w-]+)+", head)
    out = []
    for n in names:
        n = re.sub(r"^home-manager\.users\.[\w-]+\.|^config\.", "", n).strip(".")
        if n and n not in out and n not in ("true", "false", "null"):
            out.append(n)
    return out[:5]


def group(state):
    """Same problem on several hosts = one issue. Errors come first."""
    out = {}
    for host, res in state.items():
        for i in res["issues"]:
            i = out.setdefault(i.key, i)
            if host not in i.hosts:
                i.hosts = [*i.hosts, host]
    return sorted(out.values(), key=lambda i: i.kind != "error")


# -------------------------------------------------------------------- fixing


def prompt(issue, attempt, spots, hits, absent, history):
    msg = [f"Fix this NixOS evaluation {issue.kind}:", "", issue.text[:2000]]
    if spots:
        msg += ["", "Nix points at: " + ", ".join(spots)]
    if hits:
        msg += [
            "",
            "Every line in this repo that may use the old name. Check each one "
            "and fix all that apply:",
            *hits[:MAX_HITS],
        ]
        if len(hits) > MAX_HITS:
            msg.append(f"({len(hits) - MAX_HITS} more, grep for them)")
    if absent:
        msg += [
            "",
            "Not set anywhere in this repo: " + ", ".join(absent) + ". If the "
            "message wants it set, add it next to the related lines above.",
        ]
    for n, why in enumerate(history, 1):
        msg += ["", f"Attempt {n} was undone. Result: {why[:1200]}"]
    if attempt == ATTEMPTS:
        msg += [
            "",
            "Two attempts failed. Before editing, search the web for the exact "
            "message plus 'nixos', and read what replaced it.",
        ]
    return "\n".join(msg)


def ask_model(repo, issue, attempt, spots, hits, absent, history, opts):
    text = prompt(issue, attempt, spots, hits, absent, history)
    cmd = ["opencode", "run", "--agent", "nix-fixer"]  # works in cwd, set below
    if opts.model:
        cmd += ["--model", opts.model]
    env = {
        **os.environ,
        "PWD": str(repo.path),
        "OPENCODE_ENABLE_EXA": "1",
    }  # turns on websearch
    if opts.thinking:
        cmd.append("--thinking")
    print(f"--- nix-fixer, attempt {attempt} of {ATTEMPTS} " + "-" * 40, flush=True)
    # stderr has the tool calls and stdout the reply. Show both as they happen.
    p = subprocess.Popen(
        [*cmd, text],
        cwd=repo.path,
        env=env,
        text=True,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    late = threading.Event()
    timer = threading.Timer(opts.timeout * 60, lambda: (late.set(), p.kill()))
    timer.start()
    out = []
    try:
        for line in p.stdout:
            line = re.sub(r"\x1b\[[0-9;]*m", "", line)
            out.append(line)
            print("  | " + line, end="", flush=True)
        p.wait()
    finally:
        timer.cancel()
        p.kill()
    if late.is_set():
        return f"model hit the {opts.timeout} minute limit"
    said = "".join(out).strip()[-600:]
    return "opencode failed: " + short(said, 400) if p.returncode else said


def undo(repo):
    # Safe: this is the throwaway worktree, never the user's checkout.
    git(repo.path, "reset", "-q", "--hard")
    git(repo.path, "clean", "-fdq")


def judge(repo, issue, before):
    """Returns (why it failed or None, new state, files changed)."""
    git(repo.path, "add", "-A")
    files = git(repo.path, "diff", "--cached", "--name-only").splitlines()
    if not files:
        return "no files were changed", {}, []
    bad = [f for f in files if not f.endswith(".nix")]
    if bad:
        return "only .nix files may change, but these did: " + ", ".join(bad), {}, files
    diff = git(repo.path, "diff", "--cached", "-U0")
    if re.search(r"^[+-](?![+-]).*\bstateVersion\b", diff, re.M):
        return "stateVersion must never be changed", {}, files
    after = repo.eval(issue.hosts)
    for host, res in after.items():
        for i in res["issues"]:
            if i.key == issue.key:
                return f"still there on {host}", after, files
            if i.kind != "error":
                continue
            # When fixing an error, reaching a different one is progress,
            # unless the new one points at a file that was just edited.
            i.hosts = i.hosts or [host]
            if (
                issue.kind == "warning"
                or any(f in i.text for f in files)
                or {s.split(":")[0] for s in repo.locate(i)} & set(files)
            ):
                return f"{host} now fails: {i.text}", after, files
    return None, after, files


def fix_all(repo, hosts, report, opts):
    state = repo.eval(hosts)
    done, skipped = set(), {}
    for _ in range(MAX_ISSUES):
        todo = []
        for i in group(state):
            if i.key in done and i.key not in skipped:
                skipped[i.key] = i
                report.add("FAILED", i, "came back after a later fix")
            if i.key not in skipped:
                todo.append(i)
        if not todo:
            break
        issue, history = todo[0], []
        report.now(f"{len(todo)} left. Working on: {short(issue.text)}")
        spots = repo.locate(issue)
        hits, absent = repo.search(issue)
        if not spots and not hits and issue.kind == "warning":
            skipped[issue.key] = issue
            report.add(
                "UPSTREAM", issue, "comes from a flake input, nothing here to edit"
            )
            continue
        for attempt in range(1, ATTEMPTS + 1):
            said = ask_model(repo, issue, attempt, spots, hits, absent, history, opts)
            git(repo.path, "add", "-A")
            print(git(repo.path, "diff", "--cached", "-U1") or "(no edits)", flush=True)
            print(".. checking the edit", flush=True)
            why, after, files = judge(repo, issue, state)
            if why is None:
                same = all(
                    after[h]["drv"] and after[h]["drv"] == state[h]["drv"]
                    for h in issue.hosts
                )
                note = (
                    "system is byte-identical"
                    if same
                    else (
                        "fixes an error, so review it"
                        if issue.kind == "error"
                        else "REVIEW: this changes the built system"
                    )
                )
                git(
                    repo.path,
                    "commit",
                    "-qm",
                    f"nix-mend: {short(issue.text, 60)}\n\n{issue.text}\n\n"
                    f"Hosts: {', '.join(issue.hosts)}\nResult: {note}",
                )
                done.add(issue.key)
                state.update(after)
                report.add("FIXED", issue, f"{', '.join(files)} ({note})")
                break
            if why.startswith("still there"):
                left_over = repo.search(issue)[0]
                why += (
                    f" after you edited {', '.join(files)}. Lines that still matched:\n"
                    + "\n".join(left_over[:MAX_HITS])
                )
            print(f"UNDONE attempt {attempt}: {short(why, 400)}\n", flush=True)
            undo(repo)
            if said.startswith("opencode failed"):
                sys.exit(report.now(said) or said)  # broken setup, not a hard warning
            history.append(f"{why}. You said: {short(said, 300)}" if not files else why)
        else:
            skipped[issue.key] = issue
            report.add("FAILED", issue, short(history[-1], 300))
    return state, group(state)


# -------------------------------------------------- one step at a time (opencode)


def drop_edits(repo, folder):
    """Undo in the user's own checkout, but keep a copy of what was undone."""
    git(repo.path, "add", "-A")
    p = run(["git", "diff", "--cached", "--binary"], repo.path)
    if p.stdout:
        (folder / time.strftime("undone-%H%M%S.patch")).write_text(p.stdout)
        git(repo.path, "reset", "-q", "--hard")


def finish(repo, folder, st):
    commits = git(repo.path, "rev-list", "--count", f"{st['base']}..HEAD")
    (folder / "state.json").unlink(
        missing_ok=True
    )  # not there if nothing needed fixing
    if commits == "0":
        git(repo.path, "switch", "-q", st["home"])
        git(repo.path, "branch", "-D", st["branch"])
        print(f"No fixes were kept. Back on {st['home']}.")
    else:
        (folder / "finished.json").write_text(
            json.dumps({k: st[k] for k in ("home", "branch")})
        )
        print(
            f"MERGE? {commits} fix(es) on branch {st['branch']}, not in {st['home']} yet.\n"
            f"  review: git log -p {st['home']}..{st['branch']}\n"
            f"  keep:   nix-mend merge\n"
            f"  drop:   git switch {st['home']} && git branch -D {st['branch']}"
        )


def merge(top, folder):
    note = folder / "finished.json"
    if (folder / "state.json").exists():
        sys.exit("STOP: still fixing. Finish the steps or run nix-mend stop first.")
    if not note.exists():
        sys.exit("STOP: nothing to merge.")
    if git(top, "status", "--porcelain"):
        sys.exit("STOP: there are uncommitted changes. Commit or undo them first.")
    st = json.loads(note.read_text())
    git(top, "switch", "-q", st["home"])
    p = run(["git", "merge", "--no-edit", st["branch"]], top)
    if p.returncode:
        run(["git", "merge", "--abort"], top)
        sys.exit(
            f"STOP: merging into {st['home']} failed, nothing was changed:\n{p.stdout}{p.stderr}"
        )
    git(top, "branch", "-d", st["branch"])
    note.unlink()
    print(f"MERGED {st['branch']} into {st['home']}. Not pushed yet.")


def step(top, opts):
    folder = Path(git(top, "rev-parse", "--absolute-git-dir")) / "nix-mend"
    folder.mkdir(exist_ok=True)
    saved, repo = folder / "state.json", Repo(top, opts.jobs)
    st = json.loads(saved.read_text()) if saved.exists() else None
    if opts.command == "merge":
        return merge(top, folder)
    here = git(top, "branch", "--show-current")
    if st and here != st["branch"] and opts.command == "stop":
        saved.unlink()
        print(
            f"Stopped. You are on {here}, so your files were left alone. Any fixes already "
            f"kept are on {st['branch']}."
        )
        return
    if st and here != st["branch"]:
        sys.exit(
            f"The steps belong to branch {st['branch']}. You are on {here}. "
            "To forget them, run nix-mend stop."
        )
    if opts.command == "stop":
        if not st:
            sys.exit("Nothing to stop.")
        drop_edits(repo, folder)
        return finish(repo, folder, st)
    if st and opts.args and sorted(pick(repo, opts.args)) != sorted(st["hosts"]):
        sys.exit(
            f"Already fixing {', '.join(st['hosts'])}. Finish that, or run nix-mend stop."
        )
    if not st:
        if git(top, "status", "--porcelain"):
            sys.exit("STOP: commit your changes first, then try again.")
        home = here or sys.exit("STOP: not on a branch.")
        if home.startswith("nix-mend/"):
            sys.exit(
                f"STOP: {home} holds earlier fixes. Run nix-mend merge first, or "
                "switch to your main branch."
            )
        st = {
            "hosts": pick(repo, opts.args),
            "home": home,
            "cur": None,
            "skipped": [],
            "branch": time.strftime("nix-mend/%Y%m%d-%H%M%S"),
            "base": git(top, "rev-parse", "HEAD"),
        }
        git(top, "switch", "-q", "-c", st["branch"])
    cur = st["cur"]
    if cur:
        issue = Issue(cur["kind"], cur["text"])
        issue.hosts = cur["hosts"]
        why, _, files = judge(repo, issue, None)
        if why is None:
            git(
                top,
                "commit",
                "-qm",
                f"nix-mend: {short(issue.text, 60)}\n\n{issue.text}",
            )
            print(f"FIXED {short(issue.text)}\n      {', '.join(files)}")
            cur = None
        else:
            if why.startswith("still there"):
                why += ". Lines that still matched:\n" + "\n".join(
                    repo.search(issue)[0][:MAX_HITS]
                )
            print(f"UNDONE attempt {cur['attempt']}: {short(why, 300)}")
            drop_edits(repo, folder)
            cur["history"].append(why)
            cur["attempt"] += 1
            if cur["attempt"] > ATTEMPTS:
                print(f"FAILED {short(issue.text)}")
                st["skipped"].append(list(issue.key))
                cur = None
    while not cur:
        todo = [
            i for i in group(repo.eval(st["hosts"])) if list(i.key) not in st["skipped"]
        ]
        if not todo:
            print(f"DONE. {len(st['skipped'])} problem(s) could not be fixed.")
            return finish(repo, folder, st)
        issue = todo[0]
        spots, (hits, absent) = repo.locate(issue), repo.search(issue)
        if not spots and not hits and issue.kind == "warning":
            print(f"UPSTREAM {short(issue.text)}\n      comes from a flake input")
            st["skipped"].append(list(issue.key))
            continue
        print(f"{len(todo)} left. Next: {short(issue.text)}")
        cur = {
            "kind": issue.kind,
            "text": issue.text,
            "hosts": issue.hosts,
            "attempt": 1,
            "history": [],
            "spots": spots,
            "hits": hits,
            "absent": absent,
        }
    (folder / "task.md").write_text(
        prompt(
            issue,
            cur["attempt"],
            cur["spots"],
            cur["hits"],
            cur["absent"],
            cur["history"],
        )
        + "\n"
    )
    st["cur"] = cur
    saved.write_text(json.dumps(st))
    print(
        f"NEXT: call nix-fixer (attempt {cur['attempt']} of {ATTEMPTS}), then run nix-mend step"
    )


# ----------------------------------------------------------------- releasing


def newest_release():
    p = run(
        ["git", "ls-remote", "--heads", "https://github.com/NixOS/nixpkgs", "nixos-*"],
        "/",
    )
    found = re.findall(rf"refs/heads/nixos-({VERSION})$", p.stdout, re.M)
    if not found:
        sys.exit(
            "Couldn't look up the newest release. Pass it, e.g. nix-mend bump 26.11"
        )
    return max(found)


def bump_inputs(repo, target):
    flake = repo.path / "flake.nix"
    text, missing, changed = flake.read_text(), [], []

    def swap(m):
        old, new = m[0], m[1] + target
        if m[2] >= target:
            return old
        line = text[text.rfind("\n", 0, m.start()) + 1 : text.find("\n", m.end())]
        gh = re.search(
            r"github:([\w.-]+/[\w.-]+)/" + re.escape(old) + r"(-[\w]+)?", line
        )
        if gh:
            branch = new + (gh[2] or "")
            if not run(
                [
                    "git",
                    "ls-remote",
                    "--heads",
                    f"https://github.com/{gh[1]}",
                    f"refs/heads/{branch}",
                ],
                "/",
            ).stdout:
                missing.append(f"{gh[1]} has no {branch} branch")
        changed.append(f"{old} -> {new}")
        return new

    # Matches nixos-26.05, release-26.05 and so on. "unstable" never matches,
    # and neither does stateVersion, which has no "name-" in front.
    new = re.sub(rf"\b((?:nixos|nixpkgs|release|nix-darwin)-)({VERSION})\b", swap, text)
    if missing:
        sys.exit("Not bumping: " + "; ".join(missing))
    if not changed:
        return []
    flake.write_text(new)
    p = repo.nix("flake", "lock")  # relocks only inputs whose URL changed
    if p.returncode:
        sys.exit("nix flake lock failed:\n" + p.stderr[-1500:])
    git(repo.path, "commit", "-qam", f"nix-mend: move to {target}")
    return changed


# ----------------------------------------------------------------- reporting


class Report:
    def __init__(self, path):
        self.path, self.lines, self.current = path, [], "starting"
        self.save()

    def save(self):
        self.path.write_text("\n".join([f"Now: {self.current}", *self.lines]) + "\n")

    def now(self, text):
        self.current = text
        print("..", text, flush=True)
        self.save()

    def say(self, text):
        self.lines.append(text)
        print(text, flush=True)
        self.save()

    def add(self, verdict, issue, note):
        self.say(
            f"{verdict} [{', '.join(issue.hosts)}] {short(issue.text)}\n       {note}"
        )


def show(issues, total):
    if not issues:
        print(f"Clean: {total} host(s), no errors or warnings.")
    for n, i in enumerate(issues, 1):
        print(f"{n}. {i.kind.upper()} [{', '.join(i.hosts)}]\n   {short(i.text, 300)}")


def follow(log, lock):
    """Print the log as it grows, until the run lets go of the lock."""
    with open(log) as f:
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                ended = True
            except OSError:
                ended = False
            print(
                f.read(), end="", flush=True
            )  # after the check, so the end isn't missed
            if ended:
                return
            time.sleep(1)


def pick(repo, wanted):
    known = repo.hosts()
    plain = {re.sub(r"[^a-z0-9]", "", h.lower()): h for h in known}
    joined = plain.get(
        re.sub(r"[^a-z0-9]", "", "".join(wanted).lower())
    )  # "node 1" is node1
    wanted = (
        [joined]
        if joined
        else [plain.get(re.sub(r"[^a-z0-9]", "", w.lower()), w) for w in wanted]
    )
    unknown = set(wanted) - set(known)
    if unknown:
        sys.exit(f"No such host: {', '.join(unknown)}. Hosts: {', '.join(known)}")
    return wanted or known


def main():
    a = argparse.ArgumentParser(
        prog="nix-mend",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    a.add_argument(
        "command",
        choices=["check", "fix", "bump", "status", "wait", "step", "stop", "merge"],
    )
    a.add_argument("args", nargs="*", help="hosts, or the release for bump")
    a.add_argument(
        "--repo", default=".", help="flake repo (default: current directory)"
    )
    a.add_argument(
        "--jobs",
        "-j",
        type=int,
        default=3,
        help="parallel evals (about 1-3 GB RAM each)",
    )
    a.add_argument("--model", "-m", help="provider/model, else the agent's own")
    a.add_argument(
        "--thinking", action="store_true", help="also show the model's thinking"
    )
    a.add_argument("--timeout", type=int, default=15, help="minutes per attempt")
    a.add_argument("--force", action="store_true", help="bump even if warnings remain")
    a.add_argument(
        "--bg", action="store_true", help="run in the background, then use status"
    )
    o = a.parse_intermixed_args()

    top = Path(git(o.repo, "rev-parse", "--show-toplevel"))
    data = (
        Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
        / "nix-mend"
        / top.name
    )
    data.mkdir(parents=True, exist_ok=True)
    report_file, log = data / "report.txt", data / "log.txt"

    lock = open(data / "lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        busy = False
    except OSError:
        busy = True

    if o.command == "wait":
        time.sleep(3)  # let a run that was just started take the lock
        if log.exists():
            follow(log, lock)
            return
        fcntl.flock(lock, fcntl.LOCK_EX)
        busy = False
    if o.command in ("status", "wait"):
        print("RUNNING" if busy else "NOT RUNNING")
        print(report_file.read_text() if report_file.exists() else "No runs yet.")
        return
    if o.command == "check":
        repo = Repo(top, o.jobs)
        hosts = pick(repo, o.args)
        issues = group(repo.eval(hosts))
        show(issues, len(hosts))
        sys.exit(1 if issues else 0)
    if busy:
        sys.exit("Already running. See: nix-mend status")
    if o.command in ("step", "stop", "merge"):
        return step(top, o)
    if not shutil.which("opencode"):
        sys.exit("opencode is not on PATH")
    if o.bg:
        lock.close()
        subprocess.Popen(
            [sys.argv[0], *[x for x in sys.argv[1:] if x != "--bg"]],
            stdin=subprocess.DEVNULL,
            stdout=open(log, "w"),
            stderr=subprocess.STDOUT,
            start_new_session=True,
            env={**os.environ, "NIX_MEND_BG": "1"},
        )
        print("Started. Progress: nix-mend status. Block until done: nix-mend wait")
        return

    if not os.environ.get("NIX_MEND_BG"):
        log.unlink(missing_ok=True)  # a foreground run prints to the terminal instead
    target = None
    if o.command == "bump":
        target = o.args[0] if o.args else newest_release()
        if not re.fullmatch(VERSION, target):
            sys.exit(f"{target!r} doesn't look like a release (XX.05 or XX.11)")

    branch = time.strftime("nix-mend/%Y%m%d-%H%M%S")
    tree = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / branch
    base = git(top, "rev-parse", "HEAD")
    report = Report(report_file)
    if git(top, "status", "--porcelain"):
        report.say(
            "NOTE: uncommitted changes in your checkout are NOT included in this run."
        )
    git(top, "worktree", "add", "-q", "-b", branch, str(tree), "HEAD")
    try:
        repo = Repo(tree, o.jobs)
        every = pick(repo, [])
        hosts = every if target else pick(repo, o.args)
        state, left = fix_all(repo, hosts, report, o)
        if target:
            if left and not o.force:
                report.say(
                    f"BLOCKED: not moving to {target}, {len(left)} problem(s) left. "
                    "Fix them, or rerun with --force."
                )
            else:
                changed = bump_inputs(repo, target)
                report.say(
                    "BUMPED " + (", ".join(changed) or f"nothing, already on {target}")
                )
                if changed:
                    state, left = fix_all(repo, hosts, report, o)
        # A shared module may be used by hosts that weren't part of this run.
        rest = [h for h in every if h not in hosts]
        if rest and git(tree, "rev-parse", "HEAD") != base:
            report.now(
                "checking the other hosts still evaluate"
            )  # may predate this run
            for i in group(repo.eval(rest)):
                if i.kind == "error":
                    report.say(
                        f"BROKEN (maybe already before this run) [{', '.join(i.hosts)}] {short(i.text, 300)}"
                    )
        for h in hosts:
            n = len(state[h]["issues"])
            report.say(f"{'ok  ' if not n else 'LEFT'} {h}" + (f" ({n})" if n else ""))
        commits = git(tree, "rev-list", "--count", f"{base}..HEAD")
        if commits != "0":
            report.say(
                f"{commits} commit(s) on {branch}\n  review: git log -p {base[:8]}..{branch}"
                f"\n  keep:   git merge {branch}\n  drop:   git branch -D {branch}"
            )
        report.now(f"finished, {len(left)} problem(s) left")
    except SystemExit as e:
        report.now(f"stopped: {e}")
        raise
    finally:
        run(["git", "worktree", "remove", "--force", str(tree)], top)
        if run(["git", "rev-parse", branch], top).stdout.strip() == base:
            run(["git", "branch", "-D", branch], top)
    sys.exit(1 if left else 0)


if __name__ == "__main__":
    main()
