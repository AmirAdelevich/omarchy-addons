#!/usr/bin/env bash
# Ставит fpkg и плагин Folio: .deb, .rpm, AppImage, архивы с пакетами
# и архивы, внутри которых сама программа (Postman)
# устанавливаются правой
# кнопкой из файлового менеджера. Если Folio нет, он ставится и становится
# файловым менеджером по умолчанию.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
bin_dir=$HOME/.local/bin
fpkg_path=$bin_dir/fpkg
plugin_src=$repo_dir/packages/foreign-packages
plugin_dir=$data_home/folio/plugins/foreign-packages

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Использование:
  bash install-packages.sh           поставить fpkg и плагин Folio
  bash install-packages.sh --remove  убрать их

Что делает:
  • ставит Folio, если его нет, и делает его файловым менеджером по умолчанию;
  • кладёт fpkg в ~/.local/bin;
  • ставит плагин foreign-packages в ~/.local/share/folio/plugins.

После этого правый клик по .deb, .rpm, AppImage или архиву с пакетами
(а также по архиву с программой, например postman-linux-x64.tar.gz)
(.tgz, .tar.gz, .tar.xz — так распространяют целые дистрибутивы) даёт пункт
«Установить».
Пакеты .deb и .rpm ставятся как настоящие pacman-пакеты (удаляются через
pacman -R), AppImage — в ~/.local/bin с ярлыком в меню (удаляется через
fpkg remove). Подробности: fpkg --help.
EOF
}

require_tools() {
  local c
  local -a missing=()
  for c in bsdtar zstd readelf pacman; do
    command -v "$c" >/dev/null || missing+=("$c")
  done
  if (( ${#missing[@]} > 0 )); then
    die "Не хватает программ: ${missing[*]}. Поставь: sudo pacman -S libarchive zstd binutils"
  fi
}

ensure_folio() {
  if pacman -Qq folio >/dev/null 2>&1; then
    say "Folio уже установлен."
  else
    say "Folio не найден, ставлю…"
    sudo pacman -S --needed --noconfirm folio || die "Folio не установился"
  fi

  local current mime_file backup
  current=$(xdg-mime query default inode/directory 2>/dev/null || true)
  if [[ $current == folio.desktop ]]; then
    say "Folio уже открывает папки по умолчанию."
    return 0
  fi

  mime_file=$HOME/.config/mimeapps.list
  if [[ -f $mime_file ]]; then
    backup=$mime_file.bak.$(date +%Y%m%d-%H%M%S)
    cp -- "$mime_file" "$backup"
    say "Резервная копия mimeapps.list: $backup"
  fi
  xdg-mime default folio.desktop inode/directory
  say "Folio назначен файловым менеджером по умолчанию."
}

install_fpkg() {
  install -d -- "$bin_dir"
  if [[ -f $fpkg_path ]] && cmp -s "$repo_dir/packages/fpkg" "$fpkg_path"; then
    say "fpkg: уже последняя версия."
    return 0
  fi
  install -m755 -- "$repo_dir/packages/fpkg" "$fpkg_path"
  say "fpkg установлен: $fpkg_path"
}

install_plugin() {
  local f
  install -d -- "$plugin_dir/i18n"
  install -m644 -- "$plugin_src/manifest.json" "$plugin_dir/manifest.json"
  install -m644 -- "$plugin_src/package.svg" "$plugin_dir/package.svg"
  install -m755 -- "$plugin_src/install" "$plugin_dir/install"
  for f in "$plugin_src"/i18n/*.json; do
    install -m644 -- "$f" "$plugin_dir/i18n/$(basename -- "$f")"
  done
  say "Плагин Folio установлен: $plugin_dir"
}

remove_everything() {
  rm -rf -- "$plugin_dir"
  rm -f -- "$fpkg_path"
  say "fpkg и плагин удалены."
  say "Пакеты, поставленные ими, остаются в системе: удаляй их через pacman -R."
  say "Поставленные AppImage удаляются командой fpkg remove Имя.AppImage."
}

case ${1:-} in
  -h | --help)
    usage
    exit 0
    ;;
  --remove)
    remove_everything
    exit 0
    ;;
  '')
    ;;
  *)
    die "Неизвестный аргумент: $1 (см. --help)"
    ;;
esac

require_tools
ensure_folio
install_fpkg
install_plugin

say ""
say "Готово: правый клик по .deb, .rpm, AppImage или архиву → «Установить»."
say "Folio читает плагины при запуске — открой его заново или нажми F5."
