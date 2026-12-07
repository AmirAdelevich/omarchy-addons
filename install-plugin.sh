#!/usr/bin/env bash
# Устанавливает и сразу открывает плагины Omarchy из собственных репозиториев
# AmirAdelevich. Источник берётся из plugins.tsv: имя, id и URL. Чужой код
# по-прежнему ставится из снимка desktop/ по закреплённой ревизии.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config="${XDG_CONFIG_HOME:-$HOME/.config}"
plugins="$config/omarchy/plugins"
table="$repo/plugins.tsv"
old_fans=msi.katana-fans

usage() {
  cat <<'EOF'
Использование:
  bash install-plugin.sh fans      MSI Katana Fan, helper и driver MSI EC
  bash install-plugin.sh pulse     Pulse: CPU, память, GPU, температуры
  bash install-plugin.sh hiddify   панель Hiddify для управления VPN
  bash install-plugin.sh hyprmoncfg
                                   профили раскладки экранов (маркетплейс)
  bash install-plugin.sh plugin-manager
                                   менеджер плагинов из бара (маркетплейс)
  bash install-plugin.sh links     сайты в браузере по умолчанию
  bash install-plugin.sh github    GitHub: уведомления, PR и Issues в баре
  bash install-plugin.sh list      список плагинов
  bash install-plugin.sh --remove fans|pulse|hiddify|hyprmoncfg|plugin-manager|links|github
                                   удалить плагин

Плагины ставятся из собственных репозиториев и из маркетплейса через
omarchy plugin add, включаются и открываются панелью. Повторный запуск
обновляет плагин.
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
# Некоторые плагины (например hyprmoncfg) IPC не регистрируют и открываются
# только значком в баре — для них это не ошибка установки.
launch_plugin() {
  local id=$1 attempt out
  for attempt in $(seq 1 50); do
    out=$(omarchy-shell "$id" open 2>&1) || true
    case $out in
      *"Target not found"*)
        printf 'Плагин %s включён; панель открывается значком в баре (IPC не поддерживает).\n' "$id"
        return 0
        ;;
    esac
    if [[ -z $out ]]; then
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

install_fans() {
  local name=fans id url
  require omarchy omarchy-shell jq awk
  { read -r id url; } < <(lookup "$name") || die "Нет плагина $name в plugins.tsv"

  # Аддон только ставит плагин: драйвер msi-ec, helper и ec_sys для кривых
  # Fan настраивает сам — кнопкой «Настроить» в панели или своим setup.sh.
  plugin_sync "$id" "$url"
  enable_plugin "$id"

  # Старый виджет из снимка показывает те же датчики, поэтому убираем его.
  if plugin_installed "$old_fans"; then
    if plugin_enabled "$old_fans"; then
      omarchy plugin disable "$old_fans" >/dev/null 2>&1 || true
      printf 'Старый плагин %s выключен: его заменил %s.\n' "$old_fans" "$id"
    fi
  fi

  launch_plugin "$id"
}

install_pulse() {
  require omarchy omarchy-shell jq awk
  local id url
  { read -r id url; } < <(lookup pulse) || die 'Нет плагина pulse в plugins.tsv'

  # Аддон только ставит плагин: свои зависимости (smartmontools, правило
  # sudoers для ватт CPU) Pulse настраивает сам — кнопкой «Настроить» в панели
  # или `bash setup.sh` в каталоге плагина.
  plugin_sync "$id" "$url"
  enable_plugin "$id"
  launch_plugin "$id"
}

install_hiddify() {
  require omarchy omarchy-shell jq awk
  if ! pacman -Q hiddify >/dev/null 2>&1 && ! pacman -Q hiddify-app-bin >/dev/null 2>&1; then
    printf 'Hiddify не установлен: поставь его пунктом 19, панель покажет только установку.\n' >&2
  fi
  install_one hiddify
}

# Хоткей панели: SUPER + CTRL + G. Правка ~/.config/hypr/bindings.lua — с
# копией файла, путь печатается; повторный запуск второй строки не добавит.
ensure_github_hotkey() {
  local file="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/bindings.lua"
  local line='o.bind("SUPER + CTRL + G", "GitHub: панель", { panel = "robzolkos.github" })'
  if [[ ! -f $file ]]; then
    printf 'Нет %s: хоткей не добавлен, привяжи панель вручную.\n' "$file" >&2
    return 0
  fi
  if grep -q 'robzolkos.github' "$file"; then
    printf 'Хоткей SUPER + CTRL + G уже привязан.\n'
    return 0
  fi
  local backup="$file.bak.$(date +%Y%m%d-%H%M%S)"
  cp "$file" "$backup"
  {
    printf '\n-- GitHub: панель уведомлений, PR и Issues в баре (плагин robzolkos.github, пункт 26 аддонов)\n'
    printf '%s\n' "$line"
  } >> "$file"
  printf 'Хоткей SUPER + CTRL + G добавлен в %s (копия: %s).\n' "$file" "$backup"
  if command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
  fi
}

# GitHub-панель читает данные через gh, поэтому нужен не только сам gh, но и
# доступ к уведомлениям: без scope notifications раздел просто пустой.
install_github() {
  require omarchy omarchy-shell jq awk gh
  local id url
  { read -r id url; } < <(lookup github) || die 'Нет плагина github в plugins.tsv'

  plugin_sync "$id" "$url"
  enable_plugin "$id"
  ensure_github_hotkey

  if ! gh auth status 2>&1 | grep -q "'notifications'"; then
    printf '\nПлагину нужен доступ к уведомлениям, иначе их список будет пустым.\n' >&2
    printf 'Выдай доступ один раз: gh auth refresh -h github.com -s notifications -s repo\n' >&2
  fi

  launch_plugin "$id"
}

remove_one() {
  local name=$1 line id
  line=$(lookup "$name") || die "Нет плагина $name в plugins.tsv"
  id=${line%%$'\t'*}
  [[ -n $id ]] || die "Строка $name в plugins.tsv неполная"
  if ! plugin_installed "$id"; then
    printf 'Плагин %s не установлен.\n' "$id"
    return 0
  fi
  omarchy plugin remove "$id" --yes
  printf 'Плагин %s удалён.\n' "$id"
}

case "${1:-}" in
  --remove|--uninstall)
    shift
    [[ -n ${1:-} ]] || { usage >&2; die 'Нужно имя плагина: --remove fans'; }
    require omarchy
    remove_one "$1"
    exit 0
    ;;
esac

case "${1:-}" in
  fans) install_fans ;;
  pulse) install_pulse ;;
  hiddify) install_hiddify ;;
  github) install_github ;;
  hyprmoncfg|plugin-manager|links)
    require omarchy omarchy-shell jq awk
    install_one "$1"
    ;;
  list)
    while IFS=$'\t' read -r name id url; do
      [[ -n $name ]] || continue
      printf '%-8s %-32s %s\n' "$name" "$id" "$url"
    done < "$table"
    ;;
  -h|--help|'') usage; [[ -n ${1:-} ]] || exit 2 ;;
  *) usage >&2; die "Неизвестный плагин: $1" ;;
esac
