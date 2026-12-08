#!/usr/bin/env python3
"""Load, unload or reload a model in the running Unsloth Studio.

Called by the bar widget; prints one JSON line. The API key is the same one
Hermes uses, so nothing is stored here.
"""
import json
import os
import sys
import urllib.error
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


def post(path, payload, key, timeout=600):
    req = urllib.request.Request(f"{BASE}{path}", data=json.dumps(payload).encode(),
                                 headers={"Content-Type": "application/json"})
    req.add_header("Authorization", f"Bearer {key}")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = resp.read().decode("utf-8", "replace")
            try:
                return True, json.loads(body)
            except json.JSONDecodeError:
                return True, {"raw": body[:200]}
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")[:300]
        return False, {"error": f"HTTP {exc.code}: {detail}"}
    except Exception as exc:  # noqa: BLE001 — the widget only needs a message
        return False, {"error": str(exc)}


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "usage: load|unload|reload <model>"}))
        return
    action = sys.argv[1]
    model = sys.argv[2] if len(sys.argv) > 2 else ""
    key = api_key()
    if not key:
        print(json.dumps({"ok": False, "error": "нет STUDIO_API_KEY в ~/.hermes/.env"}))
        return

    if action == "unload":
        if not model:
            print(json.dumps({"ok": False, "error": "нужна модель"}))
            return
        ok, data = post("/api/inference/unload", {"model_path": model}, key, timeout=60)
    elif action in ("load", "reload"):
        if not model:
            print(json.dumps({"ok": False, "error": "нужна модель"}))
            return
        if action == "reload":
            post("/api/inference/unload", {"model_path": model}, key, timeout=60)
        ok, data = post("/api/inference/load",
                        {"model_path": model, "use_saved_settings": True, "force_reload": True}, key)
    else:
        print(json.dumps({"ok": False, "error": f"неизвестное действие {action}"}))
        return

    result = {"ok": bool(ok), "action": action, "model": model}
    if not ok:
        result["error"] = data.get("error", "не удалось")
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
