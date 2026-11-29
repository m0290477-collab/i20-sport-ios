#!/usr/bin/env python3
"""Runs one workflow of codemagic.yaml on a plain macOS runner (GitHub Actions), so both CIs share one script.
Usage: run_cm_workflow.py <workflow-id>. Env vars from the workflow's `environment.vars` are exported; secrets
must already be in the environment. Each script runs in bash; a non-zero exit fails the run."""
import os, subprocess, sys, tempfile, yaml

wf_id = sys.argv[1]
cfg = yaml.safe_load(open("codemagic.yaml"))
wf = cfg["workflows"][wf_id]
env = dict(os.environ)
env.setdefault("CM_BUILD_DIR", os.getcwd())
for k, v in ((wf.get("environment") or {}).get("vars") or {}).items():
    env.setdefault(k, str(v))
for s in wf["scripts"]:
    name = s.get("name", "script") if isinstance(s, dict) else "script"
    body = s["script"] if isinstance(s, dict) else s
    print(f"::group::{name}", flush=True)
    with tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False) as f:
        f.write(body)
    rc = subprocess.call(["bash", f.name], env=env)
    print("::endgroup::", flush=True)
    if rc != 0:
        print(f"::error::step '{name}' failed with exit code {rc}", flush=True)
        sys.exit(rc)
print("all steps ok")
