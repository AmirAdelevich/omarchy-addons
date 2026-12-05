#!/usr/bin/env bash
# Raspberry Pi Imager: ставит закреплённый AppImage с ярлыком в меню и
# обёрткой, которая сохраняет Wayland-сессию, когда приложение поднимает
# права до root для записи на SD-карту.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
bin_dir=$HOME/.local/bin
slug=imager_2.0.12_amd64
image=$bin_dir/$slug.AppImage
real=$image.real
desktop=$data_home/applications/$slug.desktop
uri_desktop=$data_home/applications/com.raspberrypi.rpi-imager-uri-handler.desktop
icon=$data_home/icons/hicolor/scalable/apps/$slug.svg
src_image=$repo_dir/imager/$slug.AppImage
src_launcher=$repo_dir/imager/launcher.sh
src_icon=$repo_dir/imager/$slug.svg

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Использование:
  bash install-imager.sh           поставить Raspberry Pi Imager 2.0.12
  bash install-imager.sh --remove  убрать образ, ярлык и иконку

Что делает:
  • кладёт образ из imager/ в ~/.local/bin как imager_2.0.12_amd64.AppImage.real;
  • рядом кладёт обёртку imager_2.0.12_amd64.AppImage: она поднимает права
    через pkexec и передаёт root-процессу сокет Wayland, иначе Qt выбирает
    xcb и приложение падает;
  • добавляет ярлык в меню приложений и иконку.

Root для установки не нужен. Пароль спросит первый запуск: без прав root
Imager не может писать на SD-карту. Настройки в ~/.config/Raspberry Pi
остаются при удалении.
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

write_desktop() {
  cat >"$desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Raspberry Pi Imager
Comment=Запись образов SD-карт для Raspberry Pi
Exec="$image" %u
Icon=$slug
Categories=Utility;
Path=$HOME
StartupNotify=true
StartupWMClass=rpi-imager
X-Addons-Source=$image
EOF
  chmod 644 -- "$desktop"
}

# «Уже установлен» = образ, обёртка и ярлык на месте и совпадают с репозиторием.
up_to_date() {
  [[ -x $image && -f $real && -f $desktop && -f $icon ]] || return 1
  cmp -s -- "$src_image" "$real" || return 1
  cmp -s -- "$src_launcher" "$image" || return 1
  cmp -s -- "$src_icon" "$icon" || return 1
}

install_imager() {
  [[ -f $src_image ]] || die "Нет образа: $src_image"
  [[ -f $src_launcher ]] || die "Нет обёртки: $src_launcher"
  [[ -f $src_icon ]] || die "Нет иконки: $src_icon"

  if up_to_date; then
    say "Raspberry Pi Imager уже установлен: $image"
    return 0
  fi

  install -d -- "$bin_dir" "${desktop%/*}" "${icon%/*}"

  # Старая установка fpkg держит образ прямо под именем ярлыка: переносим его
  # в .real, чтобы не копировать 35 МБ и не оставить сырой AppImage без обёртки.
  if [[ -f $image && ! -f $real ]] && cmp -s -- "$src_image" "$image"; then
    mv -f -- "$image" "$real"
  fi

  install -m755 -- "$src_image" "$real"
  install -m755 -- "$src_launcher" "$image"
  install -m644 -- "$src_icon" "$icon"
  write_desktop
  refresh_menus

  say "Raspberry Pi Imager установлен: $image"
  say "Ярлык — в меню приложений. Запуск спросит пароль: Imager пишет на карту от root."
}

remove_imager() {
  local p removed=0
  for p in "$image" "$real" "$desktop" "$icon"; do
    if [[ -e $p || -L $p ]]; then
      rm -f -- "$p"
      removed=1
    fi
  done
  # Обработчик ссылок rpi-imager: приложения пишут его сами при первом запуске.
  if [[ -f $uri_desktop ]] && grep -qF -- "$image" "$uri_desktop"; then
    rm -f -- "$uri_desktop"
    removed=1
  fi
  refresh_menus
  if ((removed)); then
    say "Raspberry Pi Imager удалён."
  else
    say "Raspberry Pi Imager не установлен."
  fi
  say "Настройки и скачанные образы в ~/.config/Raspberry Pi остались."
}

case ${1:-} in
  -h | --help)
    usage
    exit 0
    ;;
  --remove)
    remove_imager
    exit 0
    ;;
  '')
    install_imager
    ;;
  *)
    usage >&2
    die "Неизвестный аргумент: $1"
    ;;
esac
