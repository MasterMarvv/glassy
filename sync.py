"""Keeps the issues of this repository in step with issues.json. Issues are recognised by their title."""
import json, os, subprocess

REPO = os.environ["GITHUB_REPOSITORY"]


def api(path, method="GET", **fields):
    command = ["gh", "api", f"repos/{REPO}/{path}".rstrip("/"), "--method", method]
    if method == "GET":
        command += ["--paginate", "--slurp"]
    else:
        command += ["--input", "-"]
    run = subprocess.run(command, input=json.dumps(fields) if fields else None, capture_output=True, text=True)
    if run.returncode:
        raise SystemExit(f"{method} {path}: {run.stderr.strip()} {run.stdout.strip()}")
    return json.loads(run.stdout) if run.stdout.strip() else None


def pages(path, key=None):
    return [item for page in api(path) for item in (page[key] if key else page)]


def sync(wanted):
    milestones = {m["title"]: m for m in pages("milestones?state=all&per_page=100")}
    for m in wanted["milestones"]:
        have = milestones.get(m["title"])
        if not have:
            have = api("milestones", "POST", title=m["title"], description=m["description"])
        if have["state"] != m["state"]:
            have = api(f"milestones/{have['number']}", "PATCH", state=m["state"])
        milestones[m["title"]] = have
    issues = {i["title"]: i for i in pages("issues?state=all&per_page=100") if "pull_request" not in i}
    for i in wanted["issues"]:
        have = issues.get(i["title"])
        if not have:
            have = api("issues", "POST", title=i["title"], body=i["body"], labels=i["labels"])
        change = {}
        number = milestones[i["milestone"]]["number"] if i["milestone"] else None
        if (have["milestone"] or {}).get("number") != number:
            change["milestone"] = number
        if have["state"] != i["state"]:
            change["state"] = i["state"]
        if change:
            api(f"issues/{have['number']}", "PATCH", **change)
        if i.get("comment") and i["comment"] not in [c["body"] for c in pages(f"issues/{have['number']}/comments?per_page=100")]:
            api(f"issues/{have['number']}/comments", "POST", body=i["comment"])


def status():
    issues = [{"number": i["number"], "title": i["title"], "state": i["state"], "by": i["user"]["login"],
               "labels": [l["name"] for l in i["labels"]], "milestone": (i["milestone"] or {}).get("title"), "body": i["body"],
               "comments": [{"by": c["user"]["login"], "body": c["body"]} for c in pages(f"issues/{i['number']}/comments?per_page=100")] if i["comments"] else []}
              for i in pages("issues?state=all&per_page=100") if "pull_request" not in i]
    runs = [{"id": r["id"], "name": r["name"], "ref": r["head_branch"], "sha": r["head_sha"][:7], "status": r["status"], "conclusion": r["conclusion"]}
            for r in api("actions/runs?per_page=15")[0]["workflow_runs"]]
    for r in runs:
        if r["conclusion"] == "failure" and r["name"] != "Issues":
            log = subprocess.run(["gh", "run", "view", str(r["id"]), "--log-failed", "--repo", REPO], capture_output=True, text=True)
            r["log"] = (log.stdout or log.stderr).splitlines()[-150:]
            break
    releases = [{"tag": r["tag_name"], "draft": r["draft"], "files": [{"name": a["name"], "digest": a.get("digest")} for a in r["assets"]], "notes": r["body"]}
                for r in pages("releases?per_page=100")]
    return {"private": api("")[0]["private"], "issues": sorted(issues, key=lambda i: i["number"]), "runs": runs, "releases": releases}


state, errors = {}, []
for step in (lambda: sync(json.load(open("issues.json", encoding="utf-8"))), lambda: state.update(status())):
    try:
        step()
    except (Exception, SystemExit) as e:
        errors.append(f"{type(e).__name__}: {e}")
state["errors"] = errors
with open("status.json", "w", encoding="utf-8") as f:
    json.dump(state, f, ensure_ascii=False, indent=1)
raise SystemExit("\n".join(errors) or 0)
