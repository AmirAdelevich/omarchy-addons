#!/usr/bin/env bash
# Устанавливает и сразу открывает плагины Omarchy из собственных репозиториев
# AmirAdelevich. Источник берётся из plugins.tsv: имя, id и URL. Чужой код
# по-прежнему ставится из снимка desktop/ по закреплённой ревизии.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config="${XDG_CONFIG_HOME:-$HOME/.config}"
plugins="$config/omarchy/plugins"
table="$repo/plugins.tsv"
fan_helper=/usr/local/libexec/omarchy-fan
old_fans=msi.katana-fans

usage() {
  cat <<'EOF'
Использование:
  bash install-plugin.sh fans      MSI Katana Fan, helper и driver MSI EC
  bash install-plugin.sh pulse     Pulse: CPU, память, GPU, температуры
  bash install-plugin.sh hiddify   панель Hiddify для управления VPN
  bash install-plugin.sh list      список плагинов

Плагины ставятся из main собственных репозиториев через omarchy plugin add,
включаются и открываются панелью. Повторный запуск обновляет плагин.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null || die "Требуется $cmd"
  done
}

# name — строка plugins.tsv: имя, id, url.
lookup() {
  [[ -f $table ]] || die "Нет таблицы плагинов: $table"
  awk -F'\t' -v name="$1" '$1 == name { print $2 "\t" $3; found = 1 } END { exit found ? 0 : 1 }' "$table"
}

plugin_installed() {
  [[ -d $plugins/$1 ]]
}

plugin_enabled() {
  omarchy plugin list --json 2>/dev/null |
    jq -e --arg id "$1" 'any(.[]; .id == $id and .enabled)' >/dev/null 2>&1
}

# Ставит плагин из main или обновляет уже установленный.
plugin_sync() {
  local id=$1 url=$2
  if plugin_installed "$id"; then
    printf 'Плагин %s уже установлен, обновляю из main.\n' "$id"
    omarchy plugin update "$id" --yes
  else
    omarchy plugin add "$url" --yes --enable
  fi
}

enable_plugin() {
  local id=$1
  omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  if plugin_enabled "$id"; then
    printf 'Плагин %s уже включён.\n' "$id"
    return 0
  fi
  omarchy plugin enable "$id"
}

# Панель поднимается не сразу после включения плагина: ждём ответа IPC.
launch_plugin() {
  local id=$1 attempt
  for attempt in $(seq 1 50); do
    if omarchy-shell "$id" open >/dev/null 2>&1; then
      printf 'Панель %s открыта.\n' "$id"
      return 0
    fi
    sleep 0.1
  done
  printf 'Плагин %s включён, но панель не ответила: открой её кликом по значку в баре.\n' "$id" >&2
  return 1
}

install_one() {
  local name=$1 id url
  { read -r id url; } < <(lookup "$name") || die "Нет плагина $name в plugins.tsv"
  [[ -n $id && -n $url ]] || die "Строка $name в plugins.tsv неполная"
  plugin_sync "$id" "$url"
  enable_plugin "$id"
  launch_plugin "$id"
}

# Драйвер MSI EC собирается через DKMS, поэтому dkms и заголовки ядра нужны до
# сборки модуля, иначе установка обрывается на проверке Kbuild.
ensure_fan_deps() {
  local failed=0
  if ! command -v dkms >/dev/null; then
    sudo pacman -S --needed --noconfirm dkms || failed=1
  fi
  # Внешний модуль собирается через Kbuild: нужны make и компилятор.
  if ! command -v make >/dev/null || ! command -v gcc >/dev/null; then
    sudo pacman -S --needed --noconfirm base-devel || failed=1
  fi
  if [[ ! -f /usr/lib/modules/$(uname -r)/build/Makefile ]]; then
    case $(uname -r) in
      *-omarchy) sudo pacman -S --needed --noconfirm linux-omarchy-headers || failed=1 ;;
      *)
        printf 'Нет заголовков ядра %s: установи пакет заголовков для своего ядра.\n' "$(uname -r)" >&2
        failed=1
        ;;
    esac
  fi
  return $failed
}

# Плагину нужен только модуль msi-ec: helper приходит из плагина, а служба и
# профиль из снимка (пункт 41) для панели не требуются.
install_fan_driver() {
  local kernel
  kernel=$(uname -r)
  if [[ $(</sys/class/dmi/id/product_name) != 'Katana 17 B12VFK' ]]; then
    printf 'Драйвер рассчитан на MSI Katana 17 B12VFK, здесь %s.\n' "$(</sys/class/dmi/id/product_name)" >&2
    return 1
  fi
  if [[ -r /sys/devices/platform/msi-ec/fan_mode ]] && modinfo -k "$kernel" msi-ec >/dev/null 2>&1; then
    printf 'Драйвер msi-ec уже собран для ядра %s и загружен.\n' "$kernel"
    return 0
  fi
  ensure_fan_deps || return 1

  # Исходники берём из снимка в репозитории, а не из сети.
  sudo install -d -o root -g root -m 0755 "/usr/src/msi-ec-0.18.katana1"
  sudo install -o root -g root -m 0644 "$repo/desktop/hardware/msi-ec/"* "/usr/src/msi-ec-0.18.katana1/"
  if ! sudo dkms install -m msi-ec -v 0.18.katana1 -k "$kernel" --force; then
    printf 'Сборка модуля не прошла. Последние строки журнала:\n' >&2
    sudo tail -n 20 /var/lib/dkms/msi-ec/0.18.katana1/build/make.log >&2 2>/dev/null || true
    return 1
  fi
  sudo depmod -a "$kernel" || return 1
  # Модуль должен подниматься сам после перезагрузки.
  printf 'msi-ec\n' | sudo tee /etc/modules-load.d/msi-ec.conf >/dev/null || return 1
  sudo modprobe -r msi-ec 2>/dev/null || true
  sudo modprobe msi-ec || return 1
  if [[ -r /sys/devices/platform/msi-ec/fan_mode ]]; then
    printf 'Драйвер msi-ec загружен: режимы %s.\n' \
      "$(tr '\n' ' ' < /sys/devices/platform/msi-ec/available_fan_modes)"
    return 0
  fi
  printf 'Модуль собрался, но sysfs msi-ec не появился: проверь dmesg | grep msi.\n' >&2
  return 1
}

install_fans() {
  local name=fans id url failed=0
  require omarchy omarchy-shell jq awk sudo
  { read -r id url; } < <(lookup "$name") || die "Нет плагина $name в plugins.tsv"

  plugin_sync "$id" "$url"
  enable_plugin "$id"

  # Helper управляет режимами охлаждения через pkexec, поэтому лежит в /usr/local.
  if [[ -f $plugins/$id/fan ]]; then
    if [[ -f $fan_helper ]] && cmp -s "$plugins/$id/fan" "$fan_helper"; then
      printf 'Helper %s уже установлен.\n' "$fan_helper"
    else
      if ! sudo install -D -o root -g root -m 0755 "$plugins/$id/fan" "$fan_helper"; then
        printf 'Не удалось установить helper %s. Режимы и кривые в панели не заработают.\n' "$fan_helper" >&2
        failed=1
      fi
    fi
  else
    printf 'В плагине %s нет файла fan: helper не установлен.\n' "$id" >&2
    failed=1
  fi

  # Панель берёт обороты из sysfs, а режимы меняет helper через pkexec: нужны
  # модуль msi-ec и helper в /usr/local/libexec.
  install_fan_driver || failed=1

  # Старый виджет из снимка показывает те же датчики, поэтому убираем его.
  if plugin_installed "$old_fans"; then
    if plugin_enabled "$old_fans"; then
      omarchy plugin disable "$old_fans" >/dev/null 2>&1 || true
      printf 'Старый плагин %s выключен: его заменил %s.\n' "$old_fans" "$id"
    fi
  fi

  launch_plugin "$id" || failed=1
  return $failed
}

install_pulse() {
  require omarchy omarchy-shell jq awk sudo
  local id url failed=0
  { read -r id url; } < <(lookup pulse) || die 'Нет плагина pulse в plugins.tsv'

  plugin_sync "$id" "$url"

  # Ватты CPU (счётчики RAPL) и кнопка «Прочитать SMART» требуют пакет и
  # правило sudo — их ставит setup.sh самого плагина. Повторный запуск
  # проверяет состояние без пароля.
  if [[ -x $plugins/$id/setup.sh ]]; then
    bash "$plugins/$id/setup.sh" || failed=1
  else
    printf 'В плагине Pulse нет setup.sh: ватты CPU и SMART останутся без настройки.\n' >&2
    failed=1
  fi

  enable_plugin "$id"
  launch_plugin "$id" || failed=1
  return $failed
}

install_hiddify() {
  require omarchy omarchy-shell jq awk
  if ! pacman -Q hiddify >/dev/null 2>&1 && ! pacman -Q hiddify-app-bin >/dev/null 2>&1; then
    printf 'Hiddify не установлен: поставь его пунктом 19, панель покажет только установку.\n' >&2
  fi
  install_one hiddify
}

case "${1:-}" in
  fans) install_fans ;;
  pulse) install_pulse ;;
  hiddify) install_hiddify ;;
  list)
    while IFS=$'\t' read -r name id url; do
      [[ -n $name ]] || continue
      printf '%-8s %-32s %s\n' "$name" "$id" "$url"
    done < "$table"
    ;;
  -h|--help|'') usage; [[ -n ${1:-} ]] || exit 2 ;;
  *) usage >&2; die "Неизвестный плагин: $1" ;;
esac
