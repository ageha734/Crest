"""Preview or create an upstream draft from the feature branch of a fork PR."""
import os
import subprocess
import sys
import tempfile
from urllib.parse import quote, urlencode

from sync import BASE, FORK, UPSTREAM, api, report, tip

# The first fork-only CI commit is a permanent ancestry marker, including
# when the feature has already been merged into fork-ci.
FORK_CI_COMMIT = "68957dcf5023eb1db253c39275bc86af2e3fbb6c"
FORK_PATHS = (".github/workflows/fork-", "Scripts/fork/", "Documentation/ForkWorkflow.md")


def check_files(base, head):
    with tempfile.TemporaryDirectory() as repo:
        def git(*args):
            return subprocess.check_output(["git", "-C", repo, *args])

        git("init", "--bare", "--quiet")
        git("fetch", "--quiet", "--no-tags", "--depth=1", "--filter=blob:none",
            f"https://github.com/{FORK}.git", base, head)
        paths = [os.fsdecode(p) for p in git("diff", "--no-renames", "--name-only", "-z",
                                             base, head).split(b"\0") if p]
        if not paths or any(p.startswith(FORK_PATHS) for p in paths):
            raise SystemExit("The feature is empty or includes fork-only files.")
        if any(p.startswith(".github/workflows/") for p in paths):
            patch = git("diff", "--no-ext-diff", "--no-renames", "-U0", base, head,
                        "--", ".github/workflows")
            if any(line.startswith(b"+") and b"ageha734/Crest" in line for line in patch.splitlines()):
                raise SystemExit("The feature adds fork-specific workflow conditions.")
        return len(paths)


def prepare(publish):
    number = os.environ["FORK_PR"]
    if not number.isascii() or not number.isdecimal() or int(number) < 1:
        raise SystemExit("Specify the numeric fork PR number.")
    if not os.environ.get("GH_TOKEN"):
        raise SystemExit("Set UPSTREAM_PR_TOKEN in the upstream-pr environment to publish.")
    pr = api(f"{BASE}/pulls/{number}")
    head = pr["head"]
    branch = head["ref"]
    if (pr["base"]["ref"] != "fork-ci" or not head["repo"] or head["repo"]["full_name"] != FORK
            or branch in ("main", "fork-ci")):
        raise SystemExit("Use a feature PR from this fork into fork-ci; main and fork-ci are excluded.")
    if tip(FORK, quote(branch, safe="/")) != head["sha"]:
        raise SystemExit("The feature branch moved; retry with its latest revision.")
    marker = api(f"{BASE}/compare/{FORK_CI_COMMIT}...{head['sha']}?per_page=1")
    if marker["status"] in ("ahead", "identical"):
        raise SystemExit("The branch includes fork-ci history. Start a clean branch at upstream/main.")
    upstream = tip(UPSTREAM, "main")
    diff = api(f"{BASE}/compare/{upstream}...{head['sha']}?per_page=1")
    files = check_files(diff["merge_base_commit"]["sha"], head["sha"])
    source = f"ageha734:{branch}"
    query = urlencode({"state": "open", "base": "main", "head": source})
    existing = api(f"repos/{UPSTREAM}/pulls?{query}")
    if existing:
        report("Existing upstream PR: " + existing[0]["html_url"])
        return
    compare = f"https://github.com/{UPSTREAM}/compare/main...ageha734:Crest:{quote(branch, safe='/')}?expand=1"
    report(f"Verified {files} changed files at {head['sha']}. [Review comparison]({compare}).")
    if publish:
        if tip(FORK, quote(branch, safe="/")) != head["sha"]:
            raise SystemExit("The feature branch moved during validation; retry.")
        created = api(f"repos/{UPSTREAM}/pulls", method="POST", data={
            "head": source, "base": "main", "draft": True, "title": pr["title"], "body": pr["body"] or ""})
        report("Upstream draft PR: " + created["html_url"])


if __name__ == "__main__":
    prepare(sys.argv[1:] == ["--publish"])
