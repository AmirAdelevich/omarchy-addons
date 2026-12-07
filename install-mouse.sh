#!/usr/bin/env bash
set -euo pipefail

config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/input.lua"
settings='hl.config({ input = { sensitivity = 0, accel_profile = "flat" } })'
comment='-- Mouse speed and acceleration.'

usage() {
  cat <<'EOF'
Использование:
  bash install-mouse.sh            чувствительность 0, без ускорения
  bash install-mouse.sh --remove   вернуть значения Omarchy
EOF
}

case "${1:-}" in
  --remove|--uninstall)
    [[ -f $config ]] || { printf 'Файл Omarchy не найден: %s\n' "$config" >&2; exit 1; }
    if ! grep -Fqx -- "$settings" "$config"; then
      printf 'Настройка мыши уже не задана: %s\n' "$config"
      exit 0
    fi
    backup="$(mktemp "$config.bak.XXXXXXXX")"
    cp -p -- "$config" "$backup"
    python3 - "$config" "$settings" "$comment" <<'PY'
import sys

path, setting, comment = sys.argv[1:]
lines = open(path, encoding="utf-8").read().splitlines()
kept = [line for line in lines if line != setting and line != comment]
while kept and not kept[-1].strip():
    kept.pop()
open(path, "w", encoding="utf-8").write("\n".join(kept) + "\n")
PY
    if hyprctl reload && [[ -z $(hyprctl configerrors) ]]; then
      printf 'Настройка мыши убрана. Резервная копия: %s\n' "$backup"
      exit 0
    fi
    cp -p -- "$backup" "$config"
    hyprctl reload || true
    printf 'Ошибка конфигурации Hyprland: настройка возвращена.\n' >&2
    exit 1
    ;;
  -h|--help) usage; exit 0 ;;
esac

if [[ ! -f "$config" ]]; then
  printf 'Файл Omarchy не найден: %s\n' "$config" >&2
  exit 1
fi

backup=
if [[ $(tail -n 1 -- "$config") != "$settings" ]]; then
  backup=$(mktemp "$config.bak.XXXXXXXX")
  cp -p -- "$config" "$backup"
  printf '\n%s\n%s\n' "$comment" "$settings" >> "$config"
fi

if hyprctl reload && errors=$(hyprctl configerrors) && [[ -z "$errors" ]]; then
  if [[ -n "$backup" ]]; then
    printf 'Резервная копия: %s\n' "$backup"
  fi
  printf 'Чувствительность мыши: 0. Ускорение отключено.\n'
else
  if [[ -n "$backup" ]]; then
    cp -p -- "$backup" "$config"
    hyprctl reload || true
  fi
  printf 'Ошибка конфигурации Hyprland.\n%s\n' "${errors:-}" >&2
  exit 1
fi
