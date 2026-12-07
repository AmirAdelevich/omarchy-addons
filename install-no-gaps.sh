#!/usr/bin/env bash
set -euo pipefail

config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/looknfeel.lua"
settings=$(cat <<'LUA'
hl.config({
  general = {
    gaps_in = 0,
    gaps_out = 0,
  },
})
LUA
)

usage() {
  cat <<'EOF'
Использование:
  bash install-no-gaps.sh            убрать отступы окон
  bash install-no-gaps.sh --remove   вернуть отступы Omarchy
EOF
}

case "${1:-}" in
  --remove|--uninstall)
    [[ -f $config ]] || { printf 'Файл Omarchy не найден: %s\n' "$config" >&2; exit 1; }
    if [[ $(cat "$config") != *"$settings"* ]]; then
      printf 'Настройка отступов уже не задана: %s\n' "$config"
      exit 0
    fi
    backup="$(mktemp "$config.bak.XXXXXXXX")"
    cp -p -- "$config" "$backup"
    python3 - "$config" <<'PY'
import sys

path = sys.argv[1]
block = """hl.config({
  general = {
    gaps_in = 0,
    gaps_out = 0,
  },
})"""
text = open(path, encoding="utf-8").read()
text = text.replace("\n" + block + "\n", "\n").replace(block + "\n", "").replace(block, "")
text = text.rstrip("\n") + "\n"
open(path, "w", encoding="utf-8").write(text)
PY
    if hyprctl reload; then
      errors=$(hyprctl configerrors)
      if [[ -z "$errors" ]]; then
        printf 'Отступы окон возвращены. Резервная копия: %s\n' "$backup"
        exit 0
      fi
      printf '%s\n' "$errors" >&2
    fi
    cp -p -- "$backup" "$config"
    hyprctl reload || true
    printf 'Не удалось применить конфиг: настройка возвращена.\n' >&2
    exit 1
    ;;
  -h|--help) usage; exit 0 ;;
esac

if [[ ! -f "$config" ]]; then
  printf 'Файл Omarchy не найден: %s\n' "$config" >&2
  exit 1
fi

if [[ $(cat "$config") != *"$settings"* ]]; then
  backup=$(mktemp "$config.bak.XXXXXXXX")
  cp -p -- "$config" "$backup"
  printf '\n%s\n' "$settings" >> "$config"
  printf 'Резервная копия: %s\n' "$backup"
fi

if hyprctl reload; then
  errors=$(hyprctl configerrors)
  if [[ -n "$errors" ]]; then
    printf '%s\n' "$errors" >&2
    exit 1
  fi
  printf 'Настройка отступов применена.\n'
else
  printf 'Настройка записана. Проверь её после запуска Hyprland.\n'
fi
