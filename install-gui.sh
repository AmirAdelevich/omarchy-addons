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
    rm -f -- "$installed_binary" "$HOME/.local/share/applications/omarchy-addons.desktop" \
      "$HOME/.local/share/icons/hicolor/scalable/apps/omarchy-addons.svg"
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
    if [[ -x $installed_binary ]]; then
      say "Установлено: $installed_binary"
      [[ -x $build_dir/omarchy-addons ]] && say "Сборка: $build_dir"
    else
      say 'Графическое приложение не установлено.'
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
# Кэш помнит исходный каталог: сборка из установленного плагина и из рабочей
# копии — разные пути, и cmake без этого отказывается переиспользовать каталог.
if [[ -f $build_dir/CMakeCache.txt ]]; then
  cached=$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$build_dir/CMakeCache.txt" | head -n 1)
  if [[ -n $cached && $cached != "$gui_dir" ]]; then
    rm -rf -- "$build_dir"
  fi
fi
cmake -S "$gui_dir" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release
cmake --build "$build_dir" -j"$(nproc)"

say "Ставлю в $prefix"
cmake --install "$build_dir" --prefix "$prefix"

command -v update-desktop-database >/dev/null 2>&1 &&
  update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

say
say "Готово: $installed_binary"
say 'Значок аддонов в баре открывает это окно. Пункт 115 обновляет его после обновления аддона.'
