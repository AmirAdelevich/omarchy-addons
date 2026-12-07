#!/usr/bin/env bash
# Installs the application bundle. Running it with no arguments keeps the old
# behaviour; each component can also be installed on its own by name, which is
# what the add-ons menu does.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

components=(chrome code telegram tailscale libreoffice papers webapps cryptopro hiddify autoscroll default-browser microscope printer hex packages imager)

usage() {
  cat <<'EOF'
Использование:
  bash install-all.sh                 установить всё
  bash install-all.sh <компонент>...  установить выбранные компоненты
  bash install-all.sh --remove <компонент>...
                                      удалить выбранные компоненты

Компоненты:
  chrome           Google Chrome (AUR)
  code             Visual Studio Code (AUR)
  telegram         Telegram Desktop
  tailscale        Tailscale и служба tailscaled
  libreoffice      LibreOffice Fresh, если нет Still
  papers           Papers для PDF
  webapps          Веб-приложения Google Фото, Диск, Сообщения
  cryptopro        КриптоПро CSP, CAdES и JaCarta
  hiddify          Hiddify
  autoscroll       Прокрутка колёсиком в Chrome
  default-browser  Google Chrome браузером по умолчанию
  microscope       Микроскоп H1600: просмотр, запись, фото
  printer          Печать и сканирование (CUPS, sane-airscan, Simple Scan)
  hex              Hex: диктовка на русском (GigaAM v3)
  packages         Пакеты .deb, .rpm и AppImage правой кнопкой (Folio)
  imager           Raspberry Pi Imager: запись SD-карт
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null || die "Требуется $cmd"
  done
}

tmp=
cleanup() { if [[ -n $tmp ]]; then rm -rf -- "$tmp"; fi; }
trap cleanup EXIT

ensure_bundle() {
  [[ -n $tmp ]] && return 0
  require curl unzip sha256sum
  tmp=$(mktemp -d)
  curl --fail --location --retry 3 --output "$tmp/arch-crypto-setup.zip" \
    https://github.com/AmirAdelevich/omarchy-addons/releases/download/crypto-bundle-v1/arch-crypto-setup.zip
  (
    cd "$tmp"
    echo '753ade4004c9ae9067567140d584f756acddb36ced9a19ed7aa539248f814efd  arch-crypto-setup.zip' | sha256sum -c -
    unzip -q arch-crypto-setup.zip
    cd arch-crypto-setup
    sha256sum -c SHA256SUMS
  )
}

install_chrome() { require omarchy yay; omarchy pkg aur add google-chrome; }

install_code() { require omarchy yay; omarchy pkg aur add visual-studio-code-bin; }

install_telegram() {
  if pacman -Q telegram-desktop >/dev/null 2>&1; then
    echo 'Telegram Desktop уже установлен.'
    return 0
  fi
  require omarchy yay
  omarchy pkg aur add telegram-desktop-bin
}

install_tailscale() {
  require sudo pacman systemctl
  sudo pacman -S --needed --noconfirm tailscale </dev/null
  sudo systemctl enable --now tailscaled.service
}

install_libreoffice() {
  require sudo pacman
  if pacman -Q libreoffice-fresh >/dev/null 2>&1 || pacman -Q libreoffice-still >/dev/null 2>&1; then
    echo 'LibreOffice уже установлен.'
    return 0
  fi
  sudo pacman -S --needed --noconfirm libreoffice-fresh </dev/null
}

install_papers() { require sudo pacman; sudo pacman -S --needed --noconfirm papers </dev/null; }

install_webapps() {
  local apps name
  apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  mkdir -p "$apps"
  for name in 'Google Photos' 'Google Drive' 'Google Messages'; do
    if [[ ! -e "$apps/$name.desktop" && ! -L "$apps/$name.desktop" ]]; then
      install -m 644 "$repo_dir/desktop/applications/$name.desktop" "$apps/$name.desktop"
      printf 'Добавлено: %s\n' "$name"
    fi
  done
  return 0
}

install_cryptopro() {
  require sudo pacman systemctl
  ensure_bundle
  # --noconfirm и < /dev/null: из пункта 113 установщик идёт в цикле, и вопрос
  # pacman «Приступить к установке?» выхватывал следующую строку списка пунктов.
  # Уже стоящая версия может быть новее бандла: откат pacman не делает — это
  # нормально, ниже печатаем, что осталось.
  sudo pacman -U --needed --noconfirm </dev/null \
    "$tmp/arch-crypto-setup/packages/jacartauc-3.3.6.3921-1-x86_64.pkg.tar.zst" \
    "$tmp/arch-crypto-setup/packages/cryptopro-csp-k1-5.0.13600-2-x86_64.pkg.tar.zst"
  pacman -Q jacartauc cryptopro-csp-k1 2>/dev/null | sed 's/^/   оставлено: /'
  sudo systemctl enable --now pcscd.socket
  sudo install -D -m 644 "$tmp/arch-crypto-setup/cryptopro-cades-chrome.json" \
    /etc/opt/chrome/policies/managed/cryptopro-cades.json
}

install_hiddify() {
  require sudo pacman
  local failed=0
  if pacman -Q hiddify >/dev/null 2>&1 || pacman -Q hiddify-app-bin >/dev/null 2>&1; then
    echo 'Hiddify уже установлен.'
  else
    ensure_bundle
    if ! sudo pacman -U --needed --noconfirm </dev/null "$tmp/arch-crypto-setup/packages/hiddify-5.5.5-1-x86_64.pkg.tar.zst"; then
      echo 'Приложение Hiddify не установлено, панель поставим без него.' >&2
      failed=1
    fi
  fi
  # Вместе с приложением ставим и открываем панель Hiddify в баре.
  bash "$repo_dir/install-plugin.sh" hiddify || failed=1
  return $failed
}

install_autoscroll() {
  require python3
  python3 "$repo_dir/enable-chrome-autoscroll.py"
}

install_microscope() {
  bash "$repo_dir/microscope/install.sh"
}

install_printer() {
  # В общем наборе принтер может быть выключен: ставим пакеты и не валим установку.
  bash "$repo_dir/printer/install.sh" --if-found
}

install_hex() {
  bash "$repo_dir/install-hex.sh"
}

install_packages() {
  bash "$repo_dir/install-packages.sh"
}

install_imager() {
  bash "$repo_dir/install-imager.sh"
}

install_default_browser() {
  require xdg-settings
  if ! env -u BROWSER xdg-settings set default-web-browser google-chrome.desktop ||
    [[ $(env -u BROWSER xdg-settings get default-web-browser) != google-chrome.desktop ]]; then
    echo 'Не удалось назначить Google Chrome браузером по умолчанию. Сделай это в настройках системы.' >&2
  fi
}

# Удаление ставит только то, что этот же компонент поставил. Настройки
# пользователя, ключи и модели не трогаются.
remove_package() {
  local pkg
  for pkg in "$@"; do
    if pacman -Q "$pkg" >/dev/null 2>&1; then
      sudo pacman -Rns --noconfirm "$pkg"
    else
      echo "$pkg не установлен."
    fi
  done
}

remove_chrome() { remove_package google-chrome; }

remove_code() { remove_package visual-studio-code-bin; }

remove_telegram() {
  if pacman -Q telegram-desktop-bin >/dev/null 2>&1; then
    remove_package telegram-desktop-bin
  else
    remove_package telegram-desktop
  fi
}

remove_tailscale() {
  require sudo systemctl
  sudo systemctl disable --now tailscaled.service >/dev/null 2>&1 || true
  remove_package tailscale
}

remove_libreoffice() {
  require sudo pacman
  if pacman -Q libreoffice-fresh >/dev/null 2>&1; then
    remove_package libreoffice-fresh
  else
    remove_package libreoffice-still
  fi
}

remove_papers() { remove_package papers; }

remove_webapps() {
  local apps name
  apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  for name in 'Google Photos' 'Google Drive' 'Google Messages'; do
    rm -f -- "$apps/$name.desktop"
    printf 'Убрано: %s\n' "$name"
  done
}

remove_cryptopro() {
  require sudo pacman
  remove_package jacartauc cryptopro-csp-k1
  sudo rm -f /etc/opt/chrome/policies/managed/cryptopro-cades.json
}

remove_hiddify() {
  require sudo pacman
  if pacman -Q hiddify >/dev/null 2>&1; then
    remove_package hiddify
  else
    remove_package hiddify-app-bin
  fi
  bash "$repo_dir/install-plugin.sh" --remove hiddify || true
}

remove_autoscroll() {
  require python3
  python3 "$repo_dir/enable-chrome-autoscroll.py" --remove
}

remove_microscope() { bash "$repo_dir/microscope/uninstall.sh"; }

remove_printer() { bash "$repo_dir/printer/install.sh" --remove; }

remove_hex() { bash "$repo_dir/install-hex.sh" --remove; }

remove_packages() { bash "$repo_dir/install-packages.sh" --remove; }

remove_imager() { bash "$repo_dir/install-imager.sh" --remove; }

remove_default_browser() {
  echo 'Браузер по умолчанию не откатывается: выбери другой в настройках системы.'
  return 2
}

[[ $(uname -m) == x86_64 ]] || die 'Скрипт рассчитан на Omarchy x86-64.'
[[ $EUID != 0 ]] || die 'Запусти скрипт от обычного пользователя.'

action=install
if [[ ${1:-} == --remove ]]; then
  action=remove
  shift
fi

selected=("$@")
run_all=false
if (( ${#selected[@]} == 0 )); then
  (( action == install )) || die 'С --remove нужны компоненты.'
  selected=("${components[@]}")
  run_all=true
fi

for component in "${selected[@]}"; do
  case $component in
    -h|--help) usage; exit 0 ;;
    chrome|code|telegram|tailscale|libreoffice|papers|webapps|cryptopro|hiddify|autoscroll|default-browser|microscope|printer|hex|packages|imager) ;;
    *) usage >&2; die "Неизвестный компонент: $component" ;;
  esac
done

for component in "${selected[@]}"; do
  printf '\n== %s ==\n' "$component"
  if [[ $action == remove ]]; then
    "remove_${component//-/_}"
  else
    "install_${component//-/_}"
  fi
done

if $run_all; then
  bash "$repo_dir/install-no-gaps.sh"
  echo 'Перезапусти Google Chrome, чтобы применить настройки.'
fi
