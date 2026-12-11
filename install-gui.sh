#!/usr/bin/env bash
# Собирает графическую оболочку аддонов и ставит её в ~/.local: двоичный файл,
# ярлык в меню приложений и иконку. Пакет не нужен — только cmake и Qt 6.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
gui_dir="$repo_dir/gui"
build_dir="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-addons/gui-build"
prefix="$HOME/.local"

usage() {
  cat <<'EOF'
Использование:
  bash install-gui.sh            собрать и поставить графическое приложение
  bash install-gui.sh --remove   убрать приложение и ярлык
  bash install-gui.sh --status   показать, установлено ли оно

Нужны cmake, компилятор C++ и Qt 6 (qt6-base, qt6-declarative). Если их нет,
установщик поставит их через omarchy pkg add.
EOF
}

say() { printf '%s\n' "$*"; }

installed_binary="$HOME/.local/bin/omarchy-addons"
installed_app="$HOME/.local/bin/omarchy-addons.bin"
hypr_config="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua"
rule_comment='-- Окно аддонов: компактное, по центру, поверх плиточных окон.'
rule_line='o.window("^omarchy-addons$", { float = true, center = true, size = { 540, 420 } })'

ensure_window_rule() {
  [[ -f $hypr_config ]] || { say "Нет $hypr_config — правило плавающего окна пропущено." >&2; return 0; }
  if grep -Fqx -- "$rule_line" "$hypr_config"; then
    say 'Правило плавающего окна уже есть.'
    return 0
  fi
  local backup="$hypr_config.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a -- "$hypr_config" "$backup"
  # Старое правило (другой размер) заменяется, а не дублируется.
  python3 - "$hypr_config" <<'PY'
import sys

path = sys.argv[1]
lines = open(path, encoding="utf-8").read().splitlines()
kept = []
for line in lines:
    if line.startswith('o.window("^omarchy-addons$"'):
        continue
    if line.strip().startswith("-- Окно аддонов: компактное"):
        continue
    kept.append(line)
open(path, "w", encoding="utf-8").write("\n".join(kept) + "\n")
PY
  printf '\n%s\n%s\n' "$rule_comment" "$rule_line" >> "$hypr_config"
  say "Правило плавающего окна добавлено в $hypr_config (копия: $backup)."
  command -v hyprctl >/dev/null 2>&1 && hyprctl reload >/dev/null 2>&1 || true
}

remove_window_rule() {
  [[ -f $hypr_config ]] || return 0
  grep -Fq -- 'o.window("^omarchy-addons$"' "$hypr_config" || return 0
  local backup="$hypr_config.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a -- "$hypr_config" "$backup"
  python3 - "$hypr_config" <<'PY'
import sys

path = sys.argv[1]
lines = open(path, encoding="utf-8").read().splitlines()
kept = []
for line in lines:
    if line.startswith('o.window("^omarchy-addons$"'):
        continue
    if line.strip().startswith("-- Окно аддонов: компактное"):
        continue
    kept.append(line)
open(path, "w", encoding="utf-8").write("\n".join(kept) + "\n")
PY
  say "Правило плавающего окна убрано (копия: $backup)."
  command -v hyprctl >/dev/null 2>&1 && hyprctl reload >/dev/null 2>&1 || true
}

case "${1:-}" in
  --remove|--uninstall)
    removed=0
    if [[ -e $installed_binary || -e $HOME/.local/share/applications/omarchy-addons.desktop ]]; then
      removed=1
    fi
    if [[ -f $build_dir/install_manifest.txt ]]; then
      while IFS= read -r file; do
        if [[ -n $file ]]; then
          rm -f -- "$file"
        fi
      done < "$build_dir/install_manifest.txt"
      rm -f -- "$build_dir/install_manifest.txt"
    fi
    rm -f -- "$installed_binary" "$installed_app" "$HOME/.local/share/applications/omarchy-addons.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/omarchy-addons.svg"
    remove_window_rule
    command -v update-desktop-database >/dev/null 2>&1 &&
      update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
    if ((removed)); then
      say 'Графическое приложение удалено.'
    else
      say 'Графическое приложение не было установлено.'
    fi
    exit 0
    ;;
  --status)
    if [[ -x $installed_binary && -x $installed_app ]]; then
      say "Установлено: $installed_binary (обёртка места) и $installed_app"
      [[ -x $build_dir/omarchy-addons ]] && say "Сборка: $build_dir"
      ver=$(sed -n 's/^[[:space:]]*"version": "\([^"]*\)",$/\1/p' "$repo_dir/manifest.json" | head -n 1)
      [[ -n $ver ]] && say "Аддон: $ver"
      # Свежесть сборки: бинарь — не пакет, сам аддон его не обновляет.
      newer=$(find "$gui_dir/src" "$gui_dir/CMakeLists.txt" "$gui_dir/share" \
        -newer "$installed_app" -print -quit 2>/dev/null || true)
      if [[ -n $newer ]]; then
        say "Собрано раньше исходников ($newer) — запусти установку, чтобы обновить."
      else
        say 'Собрано из текущих исходников.'
      fi
      if [[ -s ${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons/window-position ]]; then
        say "Место окна: $(tr -d '\n' <"${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons/window-position")"
      else
        say 'Место окна: ещё не запомнено (первое открытие — по центру).'
      fi
    elif [[ -x $installed_app ]]; then
      say "Установлено без обёртки: $installed_app — запусти установку, чтобы окно помнило место."
    else
      say 'Графическое приложение не установлено.'
      say 'Без него бар открывает терминальное меню (BarWidget проверяет omarchy-addons в PATH).'
    fi
    exit 0
    ;;
  -h|--help) usage; exit 0 ;;
esac

if [[ $EUID == 0 ]]; then
  say 'Запусти установку от обычного пользователя (без sudo).' >&2
  exit 1
fi

[[ -f $gui_dir/CMakeLists.txt ]] || { say "Нет исходников в $gui_dir." >&2; exit 1; }

missing=()
command -v cmake >/dev/null 2>&1 || missing+=(cmake)
command -v g++ >/dev/null 2>&1 || missing+=(gcc)
command -v make >/dev/null 2>&1 || missing+=(make)
command -v qmake6 >/dev/null 2>&1 || missing+=(qt6-base)

if ((${#missing[@]})); then
  say "Ставлю сборку и Qt: ${missing[*]}"
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg add base-devel "${missing[@]}"
  else
    sudo pacman -S --needed --noconfirm base-devel "${missing[@]}"
  fi
fi

say "Собираю в $build_dir"
# Два запуска сразу — пункт 113 и открытое окно, или кнопка в баре и терминал —
# делят один каталог сборки: один перенастраивает его, второй падает на
# «Нет такого файла: …o.d». Поэтому сборка идёт под замком.
mkdir -p "$(dirname -- "$build_dir")"
exec 9>"$build_dir.lock"
if ! flock -w 900 9; then
  say 'Сборку уже держит другой экземпляр установщика — подожди его.' >&2
  exit 1
fi
# Кэш помнит исходный каталог: сборка из установленного плагина и из рабочей
# копии — разные пути, и cmake без этого отказывается переиспользовать каталог.
if [[ -f $build_dir/CMakeCache.txt ]]; then
  cached=$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$build_dir/CMakeCache.txt" | head -n 1)
  if [[ -n $cached && $cached != "$gui_dir" ]]; then
    rm -rf -- "$build_dir"
  fi
fi
cmake -S "$gui_dir" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release
# Только приложение: тесты сюда не входят, а именно на них сборка в 12 потоков
# периодически падает (moc/autogen гоняется с компиляцией), и обновление молча
# остаётся без нового бинарника. Если и приложение не собралось — повторяем
# последовательно, это детерминированно работает.
if ! cmake --build "$build_dir" --target omarchy-addons -j"$(nproc)"; then
  say 'Параллельная сборка сорвалась, повторяю по одному файлу.'
  cmake --build "$build_dir" --target omarchy-addons -j1
fi

say "Ставлю в $prefix"
cmake --install "$build_dir" --prefix "$prefix"

# Бинарь уезжает под именем omarchy-addons.bin, а по имени omarchy-addons
# встаёт обёртка: Wayland не даёт приложению ставить себя по координатам,
# поэтому место окна запоминает именно она.
mv -f -- "$installed_binary" "$installed_app"
install -m 0755 "$gui_dir/launcher.sh" "$installed_binary"

command -v update-desktop-database >/dev/null 2>&1 &&
  update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

ensure_window_rule

# Реестр пункта 113: установка руками (bash install-gui.sh) тоже должна попадать
# в список обновляемого, иначе графическая оболочка остаётся на своей версии.
bash "$repo_dir/addons-menu.sh" --adopt >/dev/null 2>&1 || true

say
say "Готово: $installed_binary"
say 'Окно открывается по центру поверх других, 540×420, и помнит место: сдвинул — там и откроется в следующий раз.'
say 'Пункт 113 пересобирает его вместе с аддоном.'
