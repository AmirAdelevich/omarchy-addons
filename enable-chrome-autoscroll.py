#!/usr/bin/env python3
import os
from pathlib import Path
import re
import shutil
import sys
import time

config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "chrome-flags.conf"
original = config.read_text() if config.exists() else ""
lines = original.splitlines(keepends=True)
feature = "MiddleClickAutoscroll"
legacy = re.compile(r"(?<!\S)--enable-blink-features=([^\s]+)")

def remove_legacy_feature(match):
    remaining = [name for name in match[1].split(",") if name != feature]
    return "--enable-blink-features=" + ",".join(remaining) if remaining else ""

lines = [legacy.sub(remove_legacy_feature, line) if not line.lstrip().startswith("#") else line
         for line in lines]

# --remove убирает функцию из chrome-flags.conf, не трогая чужие флаги.
if "--remove" in sys.argv[1:]:
    enable = re.compile(r"(?<!\S)--enable-features=([^\s]+)")

    def drop_feature(match):
        remaining = [name for name in match.group(1).split(",") if name != feature]
        return "--enable-features=" + ",".join(remaining) if remaining else ""

    updated = "".join(enable.sub(drop_feature, line) for line in lines)
    updated = re.sub(r"(?m)^\s*--enable-features=\s*\n", "", updated)
    if updated == original:
        print("Прокрутка колёсиком уже выключена.")
        raise SystemExit(0)
    config.parent.mkdir(parents=True, exist_ok=True)
    if config.exists():
        shutil.copy2(config, config.with_name(f"{config.name}.bak.{time.time_ns()}"))
    config.write_text(updated)
    print(config)
    raise SystemExit(0)

pattern = re.compile(r"(?<!\S)--enable-features=([^\s]+)")
matches = [(i, match) for i, line in enumerate(lines) if not line.lstrip().startswith("#")
           for match in pattern.finditer(line)]
if matches:
    index, match = matches[-1]
    if feature not in match[1].split(","):
        lines[index] = lines[index][:match.end()] + "," + feature + lines[index][match.end():]
    updated = "".join(lines)
else:
    updated = "".join(lines)
    if updated and not updated.endswith("\n"):
        updated += "\n"
    updated += f"--enable-features={feature}\n"
if updated == original:
    print(config)
    raise SystemExit
config.parent.mkdir(parents=True, exist_ok=True)
if config.exists():
    shutil.copy2(config, config.with_name(f"{config.name}.bak.{time.time_ns()}"))
config.write_text(updated)
print(config)
