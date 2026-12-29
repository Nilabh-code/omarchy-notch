#!/usr/bin/env python3
"""notch-agent — agent router for the Omarchy notch pill.

Usage:
  notch-agent "<full prompt text>"          parse a leading "hey <target> ..." and route
  notch-agent --target <name> "<prompt>"    run a resolved target directly (sticky mode)

Targets:
  hey hermes / hey default        -> hermes default profile
  hey <profile name>              -> hermes profile (orchestrator, design3d, uiux, ...)
  hey opencode / hey oc           -> hand back to the notch's OpenCode session flow
  hey claude                      -> claude -p (print mode)
  hey codex                       -> codex exec

Exit codes:
  0  success (response on stdout; bare "hey <target>" writes sticky state + confirms)
  1  error (message on stdout, prefixed with ⚠)
  3  OpenCode handoff (extracted prompt on stdout, QML routes it to the session flow)

Writes the resolved target to ~/.config/omarchy/notch-state/last-target on success
so the pill can show/route a sticky target.
"""
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HOME = Path(os.environ.get("HOME", str(Path.home())))
STATE_DIR = HOME / ".config" / "omarchy" / "notch-state"
LAST_TARGET = STATE_DIR / "last-target"
TIMEOUT_S = 120
MAX_TARGET_WORDS = 6

PROFILES_DIR = HOME / ".hermes" / "profiles"

BACKENDS = {
    "hermes": ("hermes", None),
    "default": ("hermes", None),
    "h": ("hermes", None),
    "hermesagent": ("hermes", None),
    "opencode": ("opencode", None),
    "oc": ("opencode", None),
    "claude": ("claude", None),
    "claudecode": ("claude", None),
    "cc": ("claude", None),
    "claudebot": ("claude", None),
    "codex": ("codex", None),
    "gpt": ("codex", None),
    "codexbot": ("codex", None),
    # local Cyber-Frost-35B (basalt/rhyolite on 127.0.0.1:8080) — instant, offline
    "frost": ("local", None),
    "local": ("local", None),
    "cyber": ("local", None),
    "cyberfrost": ("local", None),
}

LOCAL_URL = "http://127.0.0.1:8080/v1/chat/completions"
LOCAL_MODEL = "Cyber-Frost-35B"
LOCAL_KEY_PATHS = ("/mnt/data/rhyolite/api.key", str(HOME / ".basalt-api-key"))


def local_key() -> str:
    for p in LOCAL_KEY_PATHS:
        try:
            k = Path(p).read_text().strip()
            if k:
                return k
        except OSError:
            continue
    return ""


def execute_local(prompt: str):
    """Quick-answer backend: local Cyber-Frost via the OpenAI-compatible API."""
    import urllib.request
    import urllib.error

    key = local_key()
    if not key:
        return None, "⚠ no local API key found (rhyolite/basalt not set up?)"
    body = json.dumps({
        "model": LOCAL_MODEL,
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": 1200,
        "temperature": 0.7,
    }).encode()
    req = urllib.request.Request(
        LOCAL_URL, data=body,
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {key}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=90) as r:
            data = json.loads(r.read())
        return data["choices"][0]["message"]["content"].strip(), None
    except urllib.error.URLError as e:
        return None, f"⚠ local model unreachable (is rhyolite serving on :8080?): {e.reason}"
    except Exception as e:
        return None, f"⚠ local model failed: {e}"


def norm(s: str) -> str:
    return re.sub(r"[^a-z0-9]", "", s.lower())


def profiles():
    try:
        return sorted(p.name for p in PROFILES_DIR.iterdir() if (p / "config.yaml").exists())
    except OSError:
        return []


SUFFIX_TOKENS = ("bot", "agent", "ai", "bro")


def lookup(cand: str):
    """Resolve a candidate target string to (backend, profile|None) or None.

    Exact matches only (plus one suffix-token strip like 'design3dbot' ->
    'design3d') — never arbitrary prefix matches, which would swallow the
    prompt words ('opencode fix the build' must not resolve as target).
    """
    c = norm(cand)
    if not c:
        return None
    if c in BACKENDS:
        return BACKENDS[c]
    for p in profiles():
        if c == norm(p):
            return ("hermes", p)
    # one suffix-token strip: "hermesbot" -> "hermes", "design3dbot" -> design3d
    for tok in SUFFIX_TOKENS:
        if c.endswith(tok) and len(c) > len(tok):
            base = c[: -len(tok)]
            if base in BACKENDS:
                return BACKENDS[base]
            for p in profiles():
                if base == norm(p):
                    return ("hermes", p)
            break
    return None


def parse_hey(text: str):
    """Return (target_tuple, rest, raw_candidate) or (None, None, None)."""
    m = re.match(r"^hey[\s,]+(.+)$", text, re.I | re.S)
    if not m:
        return None, None, None
    words = m.group(1).split()
    if not words:
        return None, None, None
    for n in range(min(len(words), MAX_TARGET_WORDS), 0, -1):
        cand = " ".join(words[:n])
        t = lookup(cand)
        if t:
            return t, " ".join(words[n:]), cand
    return None, None, None


def clean_hermes(out: str) -> str:
    lines = [l for l in out.splitlines() if not re.match(r"^session_id:\s", l)]
    return "\n".join(lines).strip()


def run(cmd, timeout=TIMEOUT_S):
    t0 = time.time()
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout,
            cwd=str(HOME),
            env={**os.environ, "HERMES_QUIET": "1"},
        )
    except FileNotFoundError:
        return None, f"⚠ `{cmd[0]}` not found on PATH", 127
    except subprocess.TimeoutExpired as e:
        partial = (e.stdout or b"").decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
        return partial, f"⚠ timed out after {timeout}s", 124
    dt = round(time.time() - t0, 1)
    return proc.stdout, proc.stderr, proc.returncode, dt


def execute(backend: str, profile, prompt: str) -> int:
    if backend == "opencode":
        # QML handles the session flow; hand the prompt back.
        sys.stdout.write(prompt)
        return 3

    if backend == "local":
        out, err = execute_local(prompt)
        if err:
            print(err)
            return 1
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            LAST_TARGET.write_text("frost\n")
        except OSError:
            pass
        sys.stdout.write(out + "\n")
        return 0

    if backend == "hermes":
        cmd = ["hermes"]
        if profile:
            cmd += ["-p", profile]
        cmd += ["chat", "-Q", "-q", prompt, "--max-turns", "5"]
    elif backend == "claude":
        cmd = ["claude", "-p", prompt]
    elif backend == "codex":
        cmd = ["codex", "exec", "--skip-git-repo-check", prompt]
    else:
        print(f"⚠ unknown backend {backend}")
        return 1

    res = run(cmd)
    if len(res) == 3:
        out, err, code = res
        dt = None
    else:
        out, err, code, dt = res

    if backend == "hermes":
        out = clean_hermes(out or "")

    label = profile if backend == "hermes" and profile else backend

    if code == 0 and (out or "").strip():
        # record sticky target for the pill
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            LAST_TARGET.write_text(label + "\n")
        except OSError:
            pass
        sys.stdout.write(out.strip() + "\n")
        return 0

    # failure: prefer stderr tail for diagnosis
    err_tail = (err or "").strip().splitlines()
    msg = err_tail[-1][:200] if err_tail else f"exit {code}"
    partial = (out or "").strip()
    if partial:
        print(partial[:2000])
        print(f"⚠ {label} failed: {msg}")
    else:
        print(f"⚠ {label} failed: {msg}")
    return 1


def main():
    args = sys.argv[1:]
    if not args:
        print("⚠ usage: notch-agent [\"<prompt>\" | --target <name> \"<prompt>\" | --list]")
        return 1

    if args[0] == "--list":
        print("backends: hermes (default profile), claude, codex, opencode, frost (local Cyber-Frost-35B)")
        print("hermes profiles:")
        for p in profiles():
            print(f"  - {p}")
        return 0

    if args[0] == "--target":
        if len(args) < 3:
            print("⚠ --target needs a name and a prompt")
            return 1
        name, prompt = args[1], " ".join(args[2:])
        t = lookup(name)
        if not t:
            print(f"⚠ unknown target `{name}`")
            return 1
        backend, profile = t
        if backend == "opencode":
            sys.stdout.write(prompt)
            return 3
        return execute(backend, profile, prompt)

    text = " ".join(args)
    target, rest, cand = parse_hey(text)
    if target is None:
        if re.match(r"^hey[\s,]", text, re.I):
            print("⚠ couldn't resolve the agent after `hey` — try `hey hermes`, `hey frost`, `hey claude`, `hey opencode`, or a profile name (`notch-agent --list`)")
            return 1
        # no hey prefix: not our problem (QML routes plain prompts to OpenCode)
        print("⚠ no `hey <target>` prefix found")
        return 1

    backend, profile = target
    if not rest:
        # bare "hey <target>" → set sticky target, confirm
        label = profile if backend == "hermes" and profile else backend
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            LAST_TARGET.write_text(label + "\n")
        except OSError:
            pass
        print(f"📌 routing prompts to {label} — send a prompt, or `hey opencode` to go back")
        return 0

    return execute(backend, profile, rest)


if __name__ == "__main__":
    sys.exit(main())