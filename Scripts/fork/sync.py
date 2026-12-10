"""Fast-forward the mirror, then merge main into fork-ci through checked PRs."""
import json
import os
import subprocess
import sys

FORK = "ageha734/Crest"
UPSTREAM = "crest-browser/Crest"
BASE = f"repos/{FORK}"


def api(path, *, method="GET", data=None):
    args = ["gh", "api", "--method", method, path]
    if data is not None:
        args += ["--input", "-"]
    result = subprocess.run(args, input=json.dumps(data) if data is not None else None,
                            check=True, text=True, stdout=subprocess.PIPE)
    return json.loads(result.stdout)


def tip(repo, branch):
    return api(f"repos/{repo}/git/ref/heads/{branch}")["object"]["sha"]


def relation(base, head):
    if base == head:
        return "identical"
    return api(f"{BASE}/compare/{base}...{head}?per_page=1")["status"]


def report(message):
    print(message)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(message, file=summary)


def sync(mode):
    if mode not in ("plan", "apply"):
        raise SystemExit("Expected plan or apply")
    source = tip(UPSTREAM, "main")
    mirror = tip(FORK, "main")
    integration = tip(FORK, "fork-ci")
    mirror_status = relation(mirror, source)
    if mirror_status not in ("identical", "ahead"):
        raise SystemExit(f"Fork main has its own commits ({mirror_status}); no references updated.")
    pending = mirror != source or relation(integration, source) in ("ahead", "diverged")
    if mode == "plan":
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print(f"pending={str(pending).lower()}", file=output)
        report(f"Upstream {source[:12]}, fork main {mirror[:12]}, fork-ci {integration[:12]}. "
               + ("Synchronization pending." if pending else "Both branches include upstream main."))
        return
    if mirror != source:
        api(f"{BASE}/git/refs/heads/main", method="PATCH", data={"sha": source, "force": False})
        report(f"Fast-forwarded fork main to {source}.")
    if tip(FORK, "main") != source:
        raise SystemExit("Fork main moved during synchronization; retry on the next run.")
    if relation(tip(FORK, "fork-ci"), source) in ("behind", "identical"):
        report("fork-ci already includes upstream main.")
        return
    pulls = api(f"{BASE}/pulls?state=open&base=fork-ci&head=ageha734%3Amain")
    if not pulls:
        body = ("Bring the protected upstream mirror into fork-ci.\n\n## AI usage\n\n"
                "- [ ] AI tools helped produce this change.\n"
                "- [ ] I ran the `crest-contribution` skill for this change.")
        pull = api(f"{BASE}/pulls", method="POST", data={"base": "fork-ci", "head": "main",
                   "title": "Sync fork-ci with upstream main", "body": body})
        report(f"Opened {pull['html_url']}. A later run will merge it after checks pass.")
        return
    pull = api(f"{BASE}/pulls/{pulls[0]['number']}")
    if (pull["head"]["repo"]["full_name"] != FORK or pull["head"]["ref"] != "main"
            or pull["head"]["sha"] != source or pull["base"]["ref"] != "fork-ci"):
        raise SystemExit("Synchronization PR no longer matches the mirror.")
    if pull["mergeable"] is False:
        raise SystemExit(f"Resolve the integration conflict on fork-ci, keeping main clean: {pull['html_url']}")
    if pull["mergeable_state"] != "clean" or pull["draft"]:
        report(f"Waiting for merge requirements on {pull['html_url']}.")
        return
    result = api(f"{BASE}/pulls/{pull['number']}/merge", method="PUT",
                 data={"sha": source, "merge_method": "merge"})
    if not result["merged"]:
        raise SystemExit(result["message"])
    report(f"Merged {pull['html_url']} into fork-ci.")


if __name__ == "__main__":
    sync(sys.argv[1])
