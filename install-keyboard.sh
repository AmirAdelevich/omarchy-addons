#!/usr/bin/env bash
# Переключение раскладки только Left Alt + Left Shift.
#
# Omarchy ставит grp:alts_toggle (Both Alts) в default/hypr/input.lua, а система
# ещё держит grp:shifts_toggle в X11-опциях. Здесь kb_options задаётся целиком
# одной строкой в пользовательском ~/.config/hypr/input.lua, который читается
# после defaults, поэтому остаются только Left Alt + Left Shift.
set -euo pipefail

config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/input.lua"
options="omarchy:shift_caps_compose,grp:lalt_lshift_toggle"
config_line="hl.config({ input = { kb_options = \"$options\" } })"
comment_line='-- Переключение раскладки: только Left Alt + Left Shift (перекрывает grp:alts_toggle из defaults).'

usage() {
  cat <<'EOF'
Использование:
  bash install-keyboard.sh            переключение раскладки Left Alt + Left Shift
  bash install-keyboard.sh --remove   вернуть переключение Both Alts из Omarchy
  bash install-keyboard.sh status     показать текущие раскладки и клавиши

Строка задаёт kb_options целиком, поэтому Both Alts и Both Shifts перестают
переключать раскладку. Побочный эффект: ALT + SHIFT + TAB тоже меняет
раскладку — Left Alt и Left Shift нажаты, а XKB переключает группу до того,
как придёт Tab.
EOF
}

if [[ ! -f "$config" ]]; then
  printf 'Файл Omarchy не найден: %s\n' "$config" >&2
  exit 1
fi

has_setting() {
  grep -Fqx -- "$config_line" "$config"
}

# Печатает конфиг без строк настройки и без пустых строк в конце, чтобы
# включение и выключение можно было повторять без накопления пустоты.
strip_setting() {
  awk -v line="$config_line" -v comment="$comment_line" '
    { buf[NR] = $0 }
    END {
      n = NR
      while (n > 0 && buf[n] ~ /^[[:space:]]*$/) n--
      for (i = 1; i <= n; i++) {
        if (buf[i] == line || buf[i] == comment) continue
        print buf[i]
      }
    }
  ' "$config"
}

show_status() {
  local layout opts
  layout=$(hyprctl getoption input:kb_layout 2>/dev/null | sed -n 's/^str: //p')
  opts=$(hyprctl getoption input:kb_options 2>/dev/null | sed -n 's/^str: //p')
  printf 'Раскладки: %s\n' "${layout:-неизвестно (Hyprland не отвечает)}"
  printf 'Опции XKB: %s\n' "${opts:-нет}"
  case ",$opts," in
    *,grp:lalt_lshift_toggle,*) printf 'Переключение: Left Alt + Left Shift.\n' ;;
    *,grp:alts_toggle,*) printf 'Переключение: Both Alts (по умолчанию Omarchy).\n' ;;
    *,grp:alt_shift_toggle,*) printf 'Переключение: Alt + Shift.\n' ;;
    *) printf 'Переключение: клавишами не задано.\n' ;;
  esac
}

# Перезапускает Hyprland и откатывает файл, если конфиг не приняли.
reload_or_rollback() {
  local backup=$1 errors=
  if hyprctl reload >/dev/null 2>&1; then
    errors=$(hyprctl configerrors 2>/dev/null || true)
    [[ -z $errors ]] && return 0
  else
    errors='hyprctl reload не сработал'
  fi
  if [[ -n $backup ]]; then
    cp -p -- "$backup" "$config"
    hyprctl reload >/dev/null 2>&1 || true
    printf 'Файл восстановлен из резервной копии: %s\n' "$backup" >&2
  fi
  printf 'Ошибка конфигурации Hyprland:\n%s\n' "$errors" >&2
  return 1
}

enable() {
  if has_setting; then
    printf 'Уже включено: раскладка переключается Left Alt + Left Shift.\n'
    show_status
    return 0
  fi
  backup=$(mktemp "$config.bak.XXXXXXXX")
  cp -p -- "$config" "$backup"
  tmp=$(mktemp "$config.XXXXXX")
  strip_setting > "$tmp"
  printf '\n%s\n%s\n' "$comment_line" "$config_line" >> "$tmp"
  cat -- "$tmp" > "$config"
  rm -f -- "$tmp"
  if ! reload_or_rollback "$backup"; then
    exit 1
  fi
  printf 'Резервная копия: %s\n' "$backup"
  printf 'Раскладка переключается только Left Alt + Left Shift.\n'
  show_status
}

remove() {
  if ! has_setting && ! grep -Fqx -- "$comment_line" "$config"; then
    printf 'Уже выключено: строки настройки в %s нет.\n' "$config"
    show_status
    return 0
  fi
  backup=$(mktemp "$config.bak.XXXXXXXX")
  cp -p -- "$config" "$backup"
  tmp=$(mktemp "$config.XXXXXX")
  strip_setting > "$tmp"
  cat -- "$tmp" > "$config"
  rm -f -- "$tmp"
  if ! reload_or_rollback "$backup"; then
    exit 1
  fi
  printf 'Резервная копия: %s\n' "$backup"
  printf 'Строка убрана: вернулось переключение Both Alts из Omarchy.\n'
  show_status
}

case "${1:-}" in
  '') enable ;;
  --remove|remove) remove ;;
  status) show_status ;;
  -h|--help) usage ;;
  *)
    printf 'Неизвестный параметр: %s\n\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac
