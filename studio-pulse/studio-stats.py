#!/usr/bin/env python3
"""One-shot snapshot of the running Unsloth Studio for the bar widget.

Prints a single JSON object on stdout. Never raises: an unreachable Studio
becomes {"ok": false} so the widget just dims instead of logging errors.
Reads the Hermes-created API key; the llama-server key file next to it.
"""
import glob
import json
import os
import re
import subprocess
import urllib.request

BASE = "http://127.0.0.1:8888"
HOME = os.path.expanduser("~")
HERMES = os.environ.get("HERMES_HOME") or os.path.join(HOME, ".hermes")


def api_key():
    try:
        with open(os.path.join(HERMES, ".env"), encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if line.startswith("STUDIO_API_KEY="):
                    return line.split("=", 1)[1].strip()
    except OSError:
        pass
    return ""


def get(url, key=None, timeout=2.0):
    req = urllib.request.Request(url)
    if key:
        req.add_header("Authorization", f"Bearer {key}")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8", "replace"))


def llama_port():
    try:
        out = subprocess.run(["ss", "-ltnp"], capture_output=True, text=True, timeout=2).stdout
    except Exception:
        return None
    for line in out.splitlines():
        if "llama-server" in line:
            m = re.search(r"127\.0\.0\.1:(\d+)", line)
            if m:
                return m.group(1)
    return None


def llama_key():
    files = glob.glob(os.path.join(HOME, ".unsloth/studio/auth/llama_api_key_*"))
    if not files:
        return None
    newest = max(files, key=os.path.getmtime)
    try:
        return open(newest, encoding="utf-8").read().strip()
    except OSError:
        return None


def metric(text, name):
    m = re.search(rf"^llamacpp:{name}\s+([0-9.eE+-]+)$", text, re.M)
    return float(m.group(1)) if m else None


def metrics_text(port, key, timeout=2.0):
    req = urllib.request.Request(f"http://127.0.0.1:{port}/metrics")
    if key:
        req.add_header("Authorization", f"Bearer {key}")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", "replace")


def short_model(raw):
    if not raw:
        return ""
    base, _, variant = raw.partition(":")
    base = base.rstrip("/").rsplit("/", 1)[-1]
    base = re.sub(r"-GGUF$", "", base, flags=re.IGNORECASE)
    return f"{base} · {variant}" if variant else base


def gpu_snapshot():
    try:
        out = subprocess.run(
            ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total,"
             "temperature.gpu,power.draw,clocks.gr,power.limit",
             "--format=csv,noheader,nounits"],
            capture_output=True, text=True, timeout=2,
        ).stdout.strip()
        if not out:
            return None
        parts = [p.strip() for p in out.splitlines()[0].split(",")]
        def num(i):
            try:
                return float(parts[i])
            except (ValueError, IndexError):
                return None
        return {
            "util": num(0),
            "used": num(1),
            "total": num(2),
            "temp": num(3),
            "watts": num(4),
            "clock": num(5),
            "limit": num(6),
        }
    except Exception:
        return None


def hermes_compactions():
    """How many times the Hermes chat compacted its own context.

    Counts the "[CONTEXT COMPACTION — REFERENCE ONLY] Earlier turns were
    compacted" summary rows of the most recently active session: that is the
    event behind the model suddenly seeing a short prompt again.
    """
    db = os.path.join(HERMES, "state.db")
    if not os.path.exists(db):
        return None
    try:
        import sqlite3
        conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True, timeout=1.0)
        try:
            row = conn.execute(
                "select session_id from messages order by timestamp desc limit 1"
            ).fetchone()
            if not row:
                return None
            count = conn.execute(
                "select count(*) from messages where session_id = ? "
                "and content like '%Earlier turns were compacted%'",
                (row[0],),
            ).fetchone()[0]
            return {"session": row[0], "count": int(count)}
        finally:
            conn.close()
    except Exception:
        return None


def main():
    key = api_key()
    if not key:
        print(json.dumps({"ok": False, "state": "offline"}))
        return

    try:
        monitor = get(f"{BASE}/api/inference/monitor", key)
    except Exception:
        print(json.dumps({"ok": False, "state": "offline"}))
        return

    entries = monitor.get("entries") or []
    last = entries[0] if entries else {}
    state = str(monitor.get("status") or "idle")
    context_length = int(monitor.get("context_length") or 0)
    queue = monitor.get("queue") or {}
    progress = last.get("prompt_progress") or {}

    out = {
        "ok": True,
        "state": state,
        "compacting": bool(
            last.get("status") == "running"
            and "creating a context checkpoint" in str(last.get("prompt_preview") or "")
        ),
        "compactions": hermes_compactions(),
        "model": short_model(monitor.get("active_model") or ""),
        "active_model": monitor.get("active_model") or "",
        "ctx_total": context_length,
        "ctx_used": 0,
        "active": int(monitor.get("active_requests") or 0),
        "queued": int(queue.get("queued") or 0),
        "queue_capacity": int(queue.get("capacity") or 0),
        "last_tps": last.get("tok_per_sec"),
        "last_pp": last.get("prompt_tok_per_sec"),
        "ttft_ms": last.get("ttft_ms"),
        "prefill": {
            "percent": progress.get("percent"),
            "processed": progress.get("processed"),
            "total": progress.get("total"),
            "time_ms": progress.get("time_ms"),
            "cached": progress.get("cached"),
        },
        "pred_total": None,
        "pred_sec": None,
        "pp_total": None,
        "pp_sec": None,
        "tokens_max": None,
        "draft_total": None,
        "draft_accepted": None,
        "remain": None,
        "models": [],
        "gpu": gpu_snapshot(),
    }

    port = llama_port()
    lkey = llama_key()
    if port:
        try:
            slots = get(f"http://127.0.0.1:{port}/slots", lkey)
            if slots:
                slot = slots[0]
                prompt = int(slot.get("n_prompt_tokens") or 0)
                next_tokens = slot.get("next_token") or []
                decoded = int(next_tokens[0].get("n_decoded") or 0) if next_tokens else 0
                total = int(slot.get("n_ctx") or context_length or 0)
                out["ctx_used"] = min(total, prompt + decoded) if total else prompt + decoded
                out["ctx_total"] = total or context_length
                if next_tokens:
                    out["remain"] = next_tokens[0].get("n_remain")
        except Exception:
            pass
        try:
            text = metrics_text(port, lkey)
            out["pred_total"] = metric(text, "tokens_predicted_total")
            out["pred_sec"] = metric(text, "tokens_predicted_seconds_total")
            out["pp_total"] = metric(text, "prompt_tokens_total")
            out["pp_sec"] = metric(text, "prompt_seconds_total")
            out["tokens_max"] = metric(text, "n_tokens_max")
            out["draft_total"] = metric(text, "spec_decode_num_draft_tokens_total")
            out["draft_accepted"] = metric(text, "spec_decode_num_accepted_tokens_total")
        except Exception:
            pass

    if not out["ctx_used"] and context_length:
        tokens = last.get("prompt_tokens") or 0
        completion = last.get("completion_tokens") or 0
        out["ctx_used"] = min(context_length, tokens + completion) if tokens else 0

    try:
        models = get(f"{BASE}/v1/models", key)
        for m in models.get("data") or []:
            mid = m.get("id")
            if not mid:
                continue
            out["models"].append({
                "id": mid,
                "short": short_model(mid),
                "loaded": bool(m.get("loaded")),
                "quant": m.get("quant") or "",
            })
    except Exception:
        pass

    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
