#!/usr/bin/env bash
# Конверт C5 (konvert): ставит приложение «бланк C6 → лист A4» в ~/.local.
# Исходники лежат в этом каталоге и копируются, ничего не собирается:
# приложению нужны только python и python-pymupdf из репозитория Arch.
# sudo — только на системные пакеты, всё остальное делает обычный пользователь.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
bin_dir=$HOME/.local/bin
app_dir=$data_home/konvert
launcher=$bin_dir/konvert
desktop=$data_home/applications/konvert.desktop
icon=$data_home/icons/hicolor/scalable/apps/konvert.svg
python=/usr/bin/python3

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Использование:
  bash konvert/install.sh          поставить или обновить приложение
  bash konvert/install.sh --status что стоит и чего не хватает
  bash konvert/install.sh --test   прогнать тесты ядра (без дисплея)
  bash konvert/install.sh --remove убрать приложение

Что делает:
  • доставляет пакеты python, python-pymupdf, python-gobject, gtk4 и libadwaita
    (только отсутствующие, через sudo);
  • копирует приложение и тесты в ~/.local/share/konvert;
  • ставит пусковую оболочку ~/.local/bin/konvert, ярлык в меню приложений
    и иконку;
  • повторный запуск ничего не ломает: файлы перезаписываются теми же.

Приложение открывается из меню («Конверт C5») или из терминала:
  konvert                 окно;
  konvert blank.pdf       сохранить результат рядом с файлом и выйти;
  konvert blank.pdf --out DIR --json   то же с отчётом для скриптов.

Результат печати: A4, альбомная, масштаб 100 %, резать по меткам углов.
EOF
}

refresh_menus() {
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$data_home/applications" >/dev/null 2>&1 || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$data_home/icons/hicolor" >/dev/null 2>&1 || true
  fi
}

# Приложению нужны PyMuPDF и GTK 4 с libadwaita. Проверяем именно импорт:
# пакет может стоять, а модуль для текущего python — нет.
missing_modules() {
  "$python" - <<'PY' 2>/dev/null || return 1
import sys
try:
    import pymupdf  # noqa: F401
except Exception:
    print("python-pymupdf")
try:
    import gi
    gi.require_version("Gtk", "4.0")
    gi.require_version("Adw", "1")
    from gi.repository import Gtk, Adw  # noqa: F401
except Exception:
    print("python-gobject gtk4 libadwaita")
PY
}

ensure_packages() {
  local need
  need=$(missing_modules || true)
  [[ -n $need ]] || return 0
  local packages=(python)
  # shellcheck disable=SC2206
  packages+=($need)
  say "Ставлю пакеты: ${packages[*]}"
  sudo pacman -S --needed --noconfirm "${packages[@]}" </dev/null
  missing_modules >/dev/null &&
    die "Пакеты стоят, но модули не видны $python — проверь python-pymupdf и python-gobject."
  return 0
}

write_launcher() {
  mkdir -p -- "$bin_dir"
  cat >"$launcher" <<'EOF'
#!/bin/sh
# Запуск приложения «Конверт C5» из пункта меню и из терминала.
exec /usr/bin/python3 "$HOME/.local/share/konvert/konvert.py" "$@"
EOF
  chmod 755 -- "$launcher"
}

install_app() {
  local changed=0 f
  ensure_packages

  mkdir -p -- "$app_dir" "$data_home/applications" "$(dirname -- "$icon")"
  for f in core.py konvert.py test_core.py; do
    if ! cmp -s "$here/$f" "$app_dir/$f"; then
      install -m 644 -- "$here/$f" "$app_dir/$f"
      changed=1
    fi
  done
  install -m 644 -- "$here/konvert.desktop" "$desktop"
  install -m 644 -- "$here/konvert.svg" "$icon"
  write_launcher
  refresh_menus

  say "Конверт C5 установлен: $launcher"
  say "Приложение: $app_dir/konvert.py"
  say "Ярлык — в меню приложений («Конверт C5»), а также в «Открыть с помощью» для PDF."
  if (( changed )); then
    say "Файлы приложения обновлены — открытое окно надо закрыть и открыть заново."
  fi
  say "Печать результата: A4, альбомная, 100 % — иначе размер уедет."
}

show_status() {
  local miss
  if [[ -x $launcher && -f $app_dir/konvert.py && -f $desktop ]]; then
    say "Приложение: $launcher (файлы в $app_dir)"
  else
    say "Приложение не установлено."
  fi
  [[ -f $icon ]] || say "Иконки нет: $icon"
  miss=$(missing_modules || true)
  if [[ -n $miss ]]; then
    say "Не хватает пакетов: $miss"
  else
    say "PyMuPDF и GTK 4 с libadwaita: на месте."
  fi
  if cmp -s "$here/core.py" "$app_dir/core.py" 2>/dev/null &&
     cmp -s "$here/konvert.py" "$app_dir/konvert.py" 2>/dev/null; then
    say "Установленные файлы совпадают с исходниками аддона."
  else
    say "Установленные файлы отличаются от исходников — запусти установщик заново."
  fi
}

run_tests() {
  ensure_packages
  "$python" -m unittest discover -s "$here" -p 'test_*.py' -v
}

remove_app() {
  local p removed=0
  for p in "$launcher" "$desktop" "$icon" "$app_dir"; do
    if [[ -e $p || -L $p ]]; then
      rm -rf -- "$p"
      removed=1
    fi
  done
  refresh_menus
  if (( removed )); then
    say "Конверт C5 удалён. Готовые PDF в «Загрузках» остались."
  else
    say "Конверт C5 не установлен."
  fi
}

case ${1:-} in
  -h | --help) usage ;;
  --status) show_status ;;
  --test) run_tests ;;
  --remove) remove_app ;;
  '') install_app ;;
  *) usage >&2; die "Неизвестный аргумент: $1" ;;
esac
