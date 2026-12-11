#!/usr/bin/env bash
# Add-ons menu: features are grouped into numbered blocks, and each item has
# its own number inside its block. The answer may list several numbers
# separated by spaces, for example "1.3 2.1 3.2".
#
# Besides the interactive menu the same numbers drive the graphical shell:
#   --json       список пунктов, их состояние и что с ними можно сделать;
#   --install    поставить выбранные пункты (пакетно);
#   --remove     удалить выбранные пункты (пакетно);
#   --installed  пункты, поставленные отсюда и всё ещё стоящие;
#   --adopt      занести в реестр то, что уже стоит на машине.
set -uo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
version=$(sed -n 's/^[[:space:]]*"version": "\([^"]*\)",$/\1/p' "$repo/manifest.json" | head -n 1)

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons"
installed_file="$state_dir/installed.tsv"
local_bin="$HOME/.local/bin"
plugins_dir="$config_home/omarchy/plugins"
apps_dir="$data_home/applications"

sections=()
items_sec=()
items_label=()
items_action=()
items_key=()
section_count=()
current=-1

section() {
  sections+=("$1")
  current=$(( ${#sections[@]} - 1 ))
}

item() {
  local n
  n=$(( ${section_count[current]:-0} + 1 ))
  section_count[current]=$n
  items_sec+=("$current")
  items_label+=("$1")
  items_action+=("$2")
  items_key+=("$((current + 1))${n}")
}

# PIN принтера для подписи в списке: читается только локальный файл с правами
# 600, в репозиторий PIN не попадает. Подпись показывает его сразу, без
# терминала и без запуска пункта.
printer_pin_file() { printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-addons/printer-pin"; }
printer_pin() { [[ -s $(printer_pin_file) ]] && tr -d '\n' < "$(printer_pin_file)"; }
printer_host() {
  LC_ALL=C lpstat -v HP-SmartTank-580 2>/dev/null |
    sed -n 's/^device for .*: [a-z]*:\/\///p' | sed 's#/.*##; s#:.*##'
}
printer_label() {
  local pin host label='Принтер: PIN и адрес для входа'
  pin=$(printer_pin || true)
  host=$(printer_host || true)
  if [[ -n $pin ]]; then
    label="Принтер: PIN $pin"
    [[ -n $host ]] && label="$label · $host"
  elif [[ -n $host ]]; then
    label="Принтер: PIN не задан · $host"
  fi
  printf '%s' "$label"
}

# 1. ПРОГРАММЫ
section "ПРОГРАММЫ"
item "Google Chrome" "program:chrome"
item "Visual Studio Code" "program:code"
item "Telegram Desktop" "program:telegram"
item "Tailscale" "program:tailscale"
item "LibreOffice" "program:libreoffice"
item "Papers (PDF)" "program:papers"
item "Веб-приложения Google: Фото, Диск, Сообщения" "program:webapps"
item "КриптоПро CSP, CAdES и JaCarta" "program:cryptopro"
item "Hiddify: приложение и панель в баре" "program:hiddify"
item "Майнер Kryptex (SRBMiner)" "program:miner"
item "Hex: диктовка на русском (GigaAM v3)" "program:hex"
item "Пакеты .deb, .rpm, AppImage и архивы: правой кнопкой (Folio)" "program:packages"
item "Обновить всё: аддон и установленные здесь программы" "update:all"
item "Raspberry Pi Imager: запись SD-карт" "program:imager"
item "Графическое приложение: список с галочками и паролем sudo" "program:gui"
item "Hermes: диктовка — turbo, 1,55 ГБ (рекомендуется)" "program:hermes-dictation:turbo"
item "Hermes: диктовка — large-v3, 2,95 ГБ (максимум качества)" "program:hermes-dictation:large-v3"
item "Hermes: диктовка — medium, 1,46 ГБ" "program:hermes-dictation:medium"
item "Hermes: диктовка — small, 463 МБ" "program:hermes-dictation:small"
item "Hermes: диктовка — base, 141 МБ (по умолчанию у Hermes)" "program:hermes-dictation:base"
item "Hermes: диктовка — tiny, 74 МБ (самая быстрая)" "program:hermes-dictation:tiny"
item "Hermes: все модели Unsloth Studio (автосинк)" "program:hermes-studio"
item "Hermes + Studio: модели, алиасы, проверка связи" "program:hermes-studio-status"
item "Unsloth Studio: разгон модели под видеокарту (по VRAM)" "program:studio-tuning"
item "Antigravity: снять региональную проверку (патч ядра и CLI)" "program:antigravity-bypass"
item "Antigravity: патч, прокси и допуск аккаунта (проверить)" "program:antigravity-bypass-status"
item "Торги Федресурса: сбор лотов, протоколов и цен" "program:torgi"
item "Конверт C5: бланк C6 (PDF) на лист A4 — печать и наклейка" "program:konvert"

# 2. ПЛАГИНЫ
section "ПЛАГИНЫ"
item "Fans: обороты вентиляторов MSI Katana" "plugin:fans"
item "Pulse: CPU, GPU, температуры" "plugin:pulse"
item "Экраны: профили раскладки на горячее подключение (hyprmoncfg)" "plugin:hyprmoncfg"
item "Менеджер плагинов Omarchy: установка и обновление из бара" "plugin:plugin-manager"
item "Сайты и сервер: страницы и быстрая проверка VDS" "plugin:links"
item "GitHub: уведомления, PR и Issues в баре" "plugin:github"
item "Studio Pulse: контекст, токены и GPU Unsloth Studio в баре" "plugin:studio-pulse"

# 3. НАСТРОЙКИ
section "НАСТРОЙКИ"
item "Мышь: чувствительность 0, без ускорения" "setting:mouse"
item "NoGaps: убрать отступы окон" "setting:nogaps"
item "Усиление звука динамиков: +10 дБ с ограничителем" "setting:sound"
item "Прокрутка колёсиком в Chrome" "setting:autoscroll"
item "Chrome браузером по умолчанию" "setting:default-browser"
item "TRIM: проверить и переключить" "setting:trim"
item "Автозапуск Google Chrome и Hermes Agent" "setting:runtime-autostart"
item "Клавиатура: раскладка на Left Alt + Left Shift" "setting:keyboard"
item "GitHub: вход, SSH-ключ для git и подпись коммитов" "setting:github"
item "Почта: подключить Яндекс и Gmail (himalaya)" "setting:mail"
item "Bluetooth-наушники: качественный звук (A2DP)" "setting:bt-audio"
item "Проверка интернета: убрать ложное «ограниченный доступ»" "setting:connectivity-check"
item "Копирование и вставка: работают при русской раскладке" "setting:clipboard-layout"
item "Bluetooth-колонка: не засыпает, пока включён компьютер" "setting:bt-keepalive"

# 4. ОБОРУДОВАНИЕ
section "ОБОРУДОВАНИЕ"
item "Профиль вентиляторов MSI Katana" "hardware:fans"
item "Микроскоп H1600: просмотр, запись, фото, настройки" "hardware:microscope"
item "Принтер HP Smart Tank 580: печать и сканирование" "hardware:printer"
item "Принтер: очередь, задания, чернила, сканер" "hardware:printer-status"
item "Принтер: открыть веб-интерфейс" "hardware:printer-web"
item "$(printer_label)" "hardware:printer-pin"
item "Разлочка видеокарты: полные тензорные ядра (gpu_unlock)" "hardware:gpu-unlock"
item "Разлочка видеокарты: проверка состояния и замер" "hardware:gpu-unlock-status"

# 5. РАБОЧИЙ СТОЛ
section "РАБОЧИЙ СТОЛ"
item "Снимок рабочего стола: тема, панель, конфиги" "desktop:snapshot"

run() {
  case $1 in
    program:torgi) bash "$repo/torgi/install.sh" ;;
    program:konvert) bash "$repo/konvert/install.sh" ;;
    program:miner) bash "$repo/install-miner.sh" ;;
    program:hex) bash "$repo/install-hex.sh" ;;
    program:packages) bash "$repo/install-packages.sh" ;;
    program:imager) bash "$repo/install-imager.sh" ;;
    program:gui) bash "$repo/install-gui.sh" ;;
    program:hermes-dictation:*) bash "$repo/install-hermes-dictation.sh" --model "${1#program:hermes-dictation:}" ;;
    program:hermes-studio-status) bash "$repo/install-hermes-studio.sh" --status ;;
    program:studio-tuning) bash "$repo/install-studio-tuning.sh" ;;
    program:antigravity-bypass-status) bash "$repo/install-antigravity-bypass.sh" --status ;;
    program:antigravity-bypass) bash "$repo/install-antigravity-bypass.sh" ;;
    program:hermes-studio) bash "$repo/install-hermes-studio.sh" ;;
    program:*) bash "$repo/install-all.sh" "${1#program:}" ;;
    update:all) bash "$repo/update-all.sh" ;;
    plugin:studio-pulse) bash "$repo/install-studio-pulse.sh" ;;
    plugin:*) bash "$repo/install-plugin.sh" "${1#plugin:}" ;;
    setting:mouse) bash "$repo/install-mouse.sh" ;;
    setting:nogaps) bash "$repo/install-no-gaps.sh" ;;
    setting:sound) bash "$repo/install-sound-boost.sh" ;;
    setting:autoscroll) bash "$repo/install-all.sh" autoscroll ;;
    setting:default-browser) bash "$repo/install-all.sh" default-browser ;;
    setting:trim)
      if [[ -n ${ADDONS_VALUE:-} ]]; then bash "$repo/install-runtime-settings.sh" trim "$ADDONS_VALUE"
      else bash "$repo/install-runtime-settings.sh" trim ; fi ;;
    setting:runtime-autostart)
      if [[ -n ${ADDONS_VALUE:-} ]]; then bash "$repo/install-runtime-settings.sh" autostart "$ADDONS_VALUE"
      else bash "$repo/install-runtime-settings.sh" autostart ; fi ;;
    setting:keyboard) bash "$repo/install-keyboard.sh" ;;
    setting:github) bash "$repo/install-github.sh" ;;
    setting:mail) bash "$repo/install-mail.sh" ;;
    setting:bt-audio) bash "$repo/install-bt-audio.sh" ;;
    setting:connectivity-check) bash "$repo/install-connectivity-check.sh" ;;
    setting:clipboard-layout) bash "$repo/install-clipboard-layout.sh" ;;
    setting:bt-keepalive) bash "$repo/install-bt-soundbar-keepalive.sh" ;;
    hardware:fans) bash "$repo/restore-desktop.sh" --fan-only ;;
    hardware:microscope) bash "$repo/install-all.sh" microscope ;;
    hardware:printer) bash "$repo/printer/install.sh" ;;
    hardware:printer-status) bash "$repo/printer/status.sh" ;;
    hardware:printer-web) bash "$repo/printer/web.sh" ;;
    hardware:printer-pin)
      if [[ -n ${ADDONS_VALUE:-} ]]; then
        bash "$repo/printer/pin.sh" set "$ADDONS_VALUE"
      elif [[ -s $(printer_pin_file) ]]; then
        bash "$repo/printer/pin.sh" info
      else
        printf 'PIN не задан: введите его в графическом окне или выполните bash printer/pin.sh set <PIN>\n'
      fi
      ;;
    hardware:gpu-unlock) bash "$repo/install-gpu-unlock.sh" ;;
    hardware:gpu-unlock-status) bash "$repo/install-gpu-unlock.sh" --status --bench ;;
    desktop:snapshot) bash "$repo/restore-desktop.sh" --packages --keep-addons-widget --keep-input-and-gaps ;;
    *)
      printf 'Неизвестное действие: %s\n' "$1" >&2
      return 2
      ;;
  esac
}

# Удаление пункта. Возвращает 2, если удалять нечего или нечем.
remove_action() {
  case $1 in
    program:torgi) bash "$repo/torgi/install.sh" --remove ;;
    program:konvert) bash "$repo/konvert/install.sh" --remove ;;
    program:chrome|program:code|program:telegram|program:tailscale|program:libreoffice|program:papers|program:webapps|program:cryptopro|program:hiddify|program:autoscroll)
      bash "$repo/install-all.sh" --remove "${1#program:}"
      ;;
    program:miner) bash "$repo/install-miner.sh" --remove ;;
    program:hex) bash "$repo/install-hex.sh" --remove ;;
    program:packages) bash "$repo/install-packages.sh" --remove ;;
    program:imager) bash "$repo/install-imager.sh" --remove ;;
    program:gui) bash "$repo/install-gui.sh" --remove ;;
    program:hermes-dictation:*) bash "$repo/install-hermes-dictation.sh" --remove --model "${1#program:hermes-dictation:}" --yes ;;
    program:hermes-studio) bash "$repo/install-hermes-studio.sh" --remove ;;
    program:studio-tuning) bash "$repo/install-studio-tuning.sh" --reset ;;
    program:antigravity-bypass) bash "$repo/install-antigravity-bypass.sh" --remove ;;
    plugin:studio-pulse) bash "$repo/install-studio-pulse.sh" --remove ;;
    plugin:*) bash "$repo/install-plugin.sh" --remove "${1#plugin:}" ;;
    setting:mouse) bash "$repo/install-mouse.sh" --remove ;;
    setting:nogaps) bash "$repo/install-no-gaps.sh" --remove ;;
    setting:sound) bash "$repo/install-sound-boost.sh" --remove ;;
    setting:autoscroll) bash "$repo/install-all.sh" --remove autoscroll ;;
    setting:keyboard) bash "$repo/install-keyboard.sh" --remove ;;
    setting:runtime-autostart) bash "$repo/install-runtime-settings.sh" autostart off ;;
    setting:bt-audio) bash "$repo/install-bt-audio.sh" --remove ;;
    setting:connectivity-check) bash "$repo/install-connectivity-check.sh" --remove ;;
    setting:clipboard-layout) bash "$repo/install-clipboard-layout.sh" --remove ;;
    setting:bt-keepalive) bash "$repo/install-bt-soundbar-keepalive.sh" --remove ;;
    hardware:microscope) bash "$repo/microscope/uninstall.sh" ;;
    hardware:printer) bash "$repo/printer/install.sh" --remove ;;
    hardware:gpu-unlock) bash "$repo/install-gpu-unlock.sh" --remove ;;
    *) return 2 ;;
  esac
}

can_remove() {
  case $1 in
    # base — модель Hermes по умолчанию, её не удаляем: у пункта нет обратного действия
    program:hermes-dictation:base) return 1 ;;
    program:chrome|program:code|program:telegram|program:tailscale|program:libreoffice|program:papers|program:webapps|program:cryptopro|program:hiddify|program:autoscroll|program:miner|program:hex|program:packages|program:imager|program:gui|program:hermes-dictation:*|program:hermes-studio|program:studio-tuning|program:antigravity-bypass|program:torgi|program:konvert|plugin:*|setting:mouse|setting:nogaps|setting:sound|setting:autoscroll|setting:keyboard|setting:runtime-autostart|setting:bt-audio|setting:connectivity-check|setting:clipboard-layout|setting:bt-keepalive|hardware:microscope|hardware:printer|hardware:gpu-unlock)
      return 0
      ;;
  esac
  return 1
}

# Пункты, которые ничего не ставят: показывают состояние, обновляют или
# открывают страницу.
action_only() {
  case $1 in
    update:all|hardware:printer-status|hardware:printer-web|hardware:printer-pin|hardware:gpu-unlock-status|program:hermes-studio-status|program:antigravity-bypass-status|program:studio-tuning|setting:trim|setting:runtime-autostart) return 0 ;;
  esac
  return 1
}

# Пункты, которые спрашивают ответ в терминале или открывают браузер: их
# графическая оболочка запускает в окне терминала, а не в журнале.
terminal_only() {
  case $1 in
    # GitHub и почта требуют OAuth и пароль приложения — это терминал.
    setting:github|setting:mail) return 0 ;;
  esac
  return 1
}

plugin_id() {
  local table="$repo/plugins.tsv"
  [[ -f $table ]] || return 1
  awk -F'\t' -v name="$1" '$1 == name { print $2; found = 1 } END { exit found ? 0 : 1 }' "$table"
}

# Модель диктовки Hermes из config.yaml: только чтение, для детектора пунктов
# 116–121.
hermes_whisper_model() {
  awk '/^stt:/{s=1; next} /^[^ #]/{s=0} s && /^  local:/{l=1; next} l && /^    model:/{gsub(/["'"'"']/, "", $2); print $2; exit}' \
    "${HERMES_HOME:-$HOME/.hermes}/config.yaml" 2>/dev/null
}

# Только чтение состояния: ни один детектор ничего не меняет и не просит
# пароль. Реестр дополняет детекторы там, где признака на диске нет.
detect_installed() {
  local action=$1 name id model
  case $action in
    program:chrome) pacman -Q google-chrome >/dev/null 2>&1 ;;
    program:code) pacman -Q visual-studio-code-bin >/dev/null 2>&1 ;;
    program:telegram) pacman -Q telegram-desktop >/dev/null 2>&1 || pacman -Q telegram-desktop-bin >/dev/null 2>&1 ;;
    program:tailscale) pacman -Q tailscale >/dev/null 2>&1 ;;
    program:libreoffice) pacman -Q libreoffice-fresh >/dev/null 2>&1 || pacman -Q libreoffice-still >/dev/null 2>&1 ;;
    program:papers) pacman -Q papers >/dev/null 2>&1 ;;
    program:webapps)
      [[ -f "$apps_dir/Google Photos.desktop" && -f "$apps_dir/Google Drive.desktop" && -f "$apps_dir/Google Messages.desktop" ]]
      ;;
    program:cryptopro) pacman -Q cryptopro-csp-k1 >/dev/null 2>&1 ;;
    program:hiddify) pacman -Q hiddify >/dev/null 2>&1 || pacman -Q hiddify-app-bin >/dev/null 2>&1 ;;
    program:miner) [[ -d "$data_home/kryptex-miner" ]] ;;
    program:hex) pacman -Q hex-bin >/dev/null 2>&1 ;;
    program:packages) [[ -x "$local_bin/fpkg" ]] ;;
    program:imager) [[ -x "$local_bin/imager_2.0.12_amd64.AppImage" ]] ;;
    program:gui) [[ -x "$local_bin/omarchy-addons" ]] ;;
    program:torgi) [[ -x "$local_bin/torgi" && -f "$apps_dir/torgi.desktop" ]] ;;
    program:konvert) [[ -x "$local_bin/konvert" && -f "$apps_dir/konvert.desktop" ]] ;;
    program:hermes-dictation:*)
      # «поставлено» = эта модель сейчас выбрана в Hermes; веса могли остаться в
      # кэше и от прошлых запусков, поэтому на них не смотрим.
      [[ $(hermes_whisper_model) == "${action#program:hermes-dictation:}" ]]
      ;;
    program:hermes-studio)
      hermes config get providers.studio.base_url 2>/dev/null | grep -q '^http'
      ;;
    program:studio-tuning) [[ -f "$state_dir/studio-tuning.profile" ]] ;;
    program:antigravity-bypass)
      # «поставлено» = ядро пропатчено и обёртка запуска на месте; отказ
      # Google по аккаунту на это не влияет.
      [[ -f /opt/Antigravity/resources/bin/language_server.bin &&
        -f /opt/Antigravity/resources/bin/language_server.agybak &&
        -x $local_bin/antigravity-proxy ]]
      ;;
    plugin:studio-pulse)
      [[ -f "$plugins_dir/io.github.amiradelevich.studio-pulse/manifest.json" ]]
      ;;
    plugin:*)
      name=${action#plugin:}
      id=$(plugin_id "$name") || return 1
      [[ -d "$plugins_dir/$id" ]]
      ;;
    setting:mouse) grep -Fq 'sensitivity = 0, accel_profile = "flat"' "$config_home/hypr/input.lua" 2>/dev/null ;;
    setting:nogaps) grep -Fq 'gaps_in = 0' "$config_home/hypr/looknfeel.lua" 2>/dev/null ;;
    setting:sound) [[ -f "$config_home/pipewire/loudness-boost.conf.d/90-boost.conf" ]] ;;
    setting:autoscroll) grep -Fq 'MiddleClickAutoscroll' "$config_home/chrome-flags.conf" 2>/dev/null ;;
    setting:default-browser)
      [[ $(env -u BROWSER xdg-settings get default-web-browser 2>/dev/null) == google-chrome.desktop ]]
      ;;
    setting:runtime-autostart) systemctl --user is-enabled chrome-parser-guard.service >/dev/null 2>&1 ;;
    setting:keyboard) grep -Fq 'grp:lalt_lshift_toggle' "$config_home/hypr/input.lua" 2>/dev/null ;;
    setting:github) command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 ;;
    setting:mail) [[ -f "$config_home/himalaya/config.toml" ]] ;;
    setting:connectivity-check) [[ -f /etc/NetworkManager/conf.d/zz-connectivity-check.conf ]] ;;
    setting:clipboard-layout) [[ -f "$config_home/hypr/clipboard-layout.lua" ]] ;;
    setting:bt-keepalive) systemctl --user is-enabled omarchy-addons-bt-keepalive.service >/dev/null 2>&1 ;;
    hardware:fans) [[ -x /usr/local/libexec/omarchy-fan ]] ;;
    hardware:microscope) [[ -x "$local_bin/microscope" ]] ;;
    hardware:printer) lpstat -v HP-SmartTank-580 >/dev/null 2>&1 ;;
    hardware:gpu-unlock) pacman -Q gpu-unlock-dkms >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

registry_has() {
  [[ -f $installed_file ]] || return 1
  awk -F'\t' -v key="$1" '$1 == key { found = 1 } END { exit found ? 0 : 1 }' "$installed_file"
}

mark_installed() {
  local key=$1
  registry_has "$key" && return 0
  mkdir -p "$state_dir"
  printf '%s\t%s\n' "$key" "$(date +%Y-%m-%dT%H:%M:%S)" >> "$installed_file"
}

unmark_installed() {
  local key=$1
  [[ -f $installed_file ]] || return 0
  awk -F'\t' -v key="$key" '$1 != key' "$installed_file" > "$installed_file.tmp" &&
    mv -- "$installed_file.tmp" "$installed_file"
}

item_installed() {
  local action=$1 key=$2
  registry_has "$key" && return 0
  detect_installed "$action"
}

json_escape() {
  local text=${1//\\/\\\\}
  text=${text//\"/\\\"}
  printf '%s' "$text"
}

json_bool() { if "$@"; then printf 'true'; else printf 'false'; fi; }

json_not_bool() { if "$@"; then printf 'false'; else printf 'true'; fi; }

# Что спросить в графическом окне вместо терминала: PIN принтера или выбор
# on/off. Пустая строка — пункту ответ не нужен.
item_value_json() {
  case $1 in
    hardware:printer-pin)
      [[ -s $(printer_pin_file) ]] || printf ', "value": {"label": "PIN принтера", "secret": true, "hint": "8 цифр с наклейки"}'
      ;;
    setting:trim) printf ', "value": {"label": "TRIM", "choices": ["status", "on", "off"]}' ;;
    setting:runtime-autostart) printf ', "value": {"label": "Автозапуск", "choices": ["status", "on", "off"]}' ;;
  esac
}

print_json() {
  local i first=1 sec=0
  printf '{\n  "name": "Omarchy Add-ons",\n  "version": "%s",\n  "items": [' "$(json_escape "$version")"
  for i in "${!items_label[@]}"; do
    (( first )) || printf ','
    first=0
    sec=${items_sec[i]}
    printf '\n    {"key": "%s", "section": "%s", "label": "%s", "action": "%s", "installable": %s, "removable": %s, "installed": %s, "terminal": %s%s}' \
      "${items_key[i]}" \
      "$(json_escape "${sections[sec]}")" \
      "$(json_escape "${items_label[i]}")" \
      "$(json_escape "${items_action[i]}")" \
      "$(json_not_bool action_only "${items_action[i]}")" \
      "$(json_bool can_remove "${items_action[i]}")" \
      "$(json_bool item_installed "${items_action[i]}" "${items_key[i]}")" \
      "$(json_bool terminal_only "${items_action[i]}")" \
      "$(item_value_json "${items_action[i]}")"
  done
  printf '\n  ]\n}\n'
}

# Number of items in a 1-based section number.
section_size() {
  local s=$1 count=0 i
  for i in "${!items_label[@]}"; do
    (( items_sec[i] == s - 1 )) && count=$((count + 1))
  done
  printf '%s\n' "$count"
}

# Index of an item by 1-based section number and 1-based number inside it.
item_index() {
  local s=$1 n=$2 seen=0 i
  for i in "${!items_label[@]}"; do
    (( items_sec[i] == s - 1 )) || continue
    seen=$((seen + 1))
    if (( seen == n )); then
      printf '%s\n' "$i"
      return 0
    fi
  done
  return 1
}

print_menu() {
  local s=-1 n=0 i
  printf 'Omarchy Add-ons'
  [[ -n $version ]] && printf ' %s' "$version"
  printf '\n\nВведи номера через пробел, например: 13 21 33. Enter — выход.\n'
  printf 'После каждой задачи меню ждёт следующие номера.\n'
  for i in "${!items_label[@]}"; do
    if (( items_sec[i] != s )); then
      s=${items_sec[i]}
      n=0
      printf '\n%d. %s\n' "$((s + 1))" "${sections[s]}"
    fi
    n=$((n + 1))
    printf '   %d%d. %s\n' "$((s + 1))" "$n" "${items_label[i]}"
  done
  printf '\nПиши блок и пункт подряд: 21 — плагин Fans, 34 — прокрутка колёсиком, 311 — звук в Bluetooth-наушниках, 43 — принтер и сканер.\n'
  printf 'Можно и через точку: 2.1, 3.5. Пункты блока 1, а также 34 и 35 ставят только выбранное.\n'
  printf 'Пункт 113 обновляет аддон и только то, что поставлено отсюда.\n'
  printf 'Пункт 115 ставит графическое приложение с галочками и одним паролем sudo.\n'
  printf 'Для пакетов и системных настроек может понадобиться sudo.\n'
}

picks=()
pick_keys=()

collect_picks() {
  local token s n idx ok=1 total raw
  local -a tokens=()
  picks=()
  pick_keys=()
  # Commas are accepted as separators too ("1.3, 2.1").
  for raw in "$@"; do
    raw=${raw//,/ }
    # shellcheck disable=SC2206
    tokens+=($raw)
  done
  for token in "${tokens[@]}"; do
    if [[ $token =~ ^([0-9]+)\.([0-9]+)$ ]]; then
      # 1.11 — блок и пункт через точку.
      s=$((10#${BASH_REMATCH[1]}))
      n=$((10#${BASH_REMATCH[2]}))
    elif [[ $token =~ ^([0-9])([0-9]+)$ ]]; then
      # 111 — первая цифра блок, остальные пункт: 1.11.
      s=$((10#${BASH_REMATCH[1]}))
      n=$((10#${BASH_REMATCH[2]}))
    elif [[ $token =~ ^[0-9]$ ]]; then
      s=$((10#${token}))
      if (( s < 1 || s > ${#sections[@]} )); then
        printf 'Нет блока %d (всего %d).\n' "$s" "${#sections[@]}" >&2
      else
        printf 'Нужен номер пункта: %d1, %d2 и так далее.\n' "$s" "$s" >&2
      fi
      ok=0
      continue
    else
      printf 'Не понял «%s». Пиши блок и пункт подряд: 13 — блок 1 пункт 3, 111 — блок 1 пункт 11.\n' "$token" >&2
      ok=0
      continue
    fi

    if (( s < 1 || s > ${#sections[@]} )); then
      printf 'Нет блока %d (всего %d).\n' "$s" "${#sections[@]}" >&2
      ok=0
      continue
    fi

    total=$(section_size "$s")
    if (( n < 1 || n > total )); then
      printf 'В блоке %d нет пункта %d (всего %d).\n' "$s" "$n" "$total" >&2
      ok=0
      continue
    fi

    idx=$(item_index "$s" "$n") || {
      printf 'Нет пункта %d.%d.\n' "$s" "$n" >&2
      ok=0
      continue
    }
    picks+=("$idx")
    pick_keys+=("$s$n")
  done
  (( ok )) && (( ${#picks[@]} > 0 ))
}

run_picks() {
  local k status=0 idx key action
  local -a failed=()
  local -A seen=()
  for k in "${!picks[@]}"; do
    idx=${picks[k]}
    key=${pick_keys[k]}
    action=${items_action[idx]}
    [[ -n ${seen[$idx]:-} ]] && continue
    seen[$idx]=1
    printf '\n=== %s. %s ===\n' "$key" "${items_label[idx]}"
    if run "$action"; then
      action_only "$action" || mark_installed "$key"
    else
      failed+=("$key")
      status=1
    fi
  done
  if (( ${#failed[@]} )); then
    printf '\nС ошибкой: %s\n' "${failed[*]}" >&2
  else
    printf '\nГотово.\n'
  fi
  return $status
}

remove_picks() {
  local k status=0 idx key action
  local -a failed=() skipped=()
  local -A seen=()
  for k in "${!picks[@]}"; do
    idx=${picks[k]}
    key=${pick_keys[k]}
    action=${items_action[idx]}
    [[ -n ${seen[$idx]:-} ]] && continue
    seen[$idx]=1
    if ! can_remove "$action"; then
      printf '\n=== %s. %s ===\n' "$key" "${items_label[idx]}"
      printf 'Этот пункт не удаляется: у него нет обратного действия.\n' >&2
      skipped+=("$key")
      status=1
      continue
    fi
    printf '\n=== %s. %s ===\n' "$key" "${items_label[idx]}"
    if remove_action "$action"; then
      unmark_installed "$key"
    else
      failed+=("$key")
      status=1
    fi
  done
  if (( ${#skipped[@]} )); then
    printf '\nБез обратного действия: %s\n' "${skipped[*]}" >&2
  fi
  if (( ${#failed[@]} )); then
    printf '\nС ошибкой: %s\n' "${failed[*]}" >&2
  elif (( ${#skipped[@]} == 0 )); then
    printf '\nГотово.\n'
  fi
  return $status
}

# Пункты, которые ставятся установщиками и обновляются повторной установкой.
updatable() {
  case $1 in
    program:*|plugin:*|hardware:*) ! action_only "$1" ;;
    *) return 1 ;;
  esac
}

adopt_installed() {
  local i action key
  for i in "${!items_label[@]}"; do
    action=${items_action[i]}
    key=${items_key[i]}
    updatable "$action" || continue
    detect_installed "$action" || continue
    mark_installed "$key"
  done
}

print_installed() {
  local i action key
  for i in "${!items_label[@]}"; do
    action=${items_action[i]}
    key=${items_key[i]}
    registry_has "$key" || continue
    updatable "$action" || continue
    # Реестр может отставать от машины: удалённое вручную не «обновляем».
    detect_installed "$action" || continue
    printf '%s\t%s\t%s\n' "$key" "$action" "${items_label[i]}"
  done
}

# Read from the controlling terminal when there is one, so the menu still
# works if stdin was redirected when the widget launched it.
input_fd=0
if [[ ! -t 0 ]] && { exec 3</dev/tty; } 2>/dev/null; then
  input_fd=3
fi

interactive() {
  local answer
  print_menu
  # Run what was entered, then stay on the prompt: after every task the menu
  # waits for the next numbers instead of closing the window.
  while :; do
    read -r -u "$input_fd" -p 'Номера (Enter — выход): ' answer || return 0
    answer=${answer//,/ }
    if [[ -z ${answer//[[:space:]]/} ]]; then
      return 0
    fi
    # shellcheck disable=SC2086
    collect_picks $answer || continue
    run_picks
    printf '\n'
  done
}

# --value передаёт ответ из графического окна (PIN принтера, on/off для TRIM),
# чтобы пункт не открывал терминал и не спрашивал в консоли.
value_arg=""
args=()
while (( $# )); do
  case $1 in
    --value) value_arg=${2:-}; shift 2 || shift ;;
    *) args+=("$1"); shift ;;
  esac
done
set -- ${args[@]+"${args[@]}"}
export ADDONS_VALUE=$value_arg

case "${1:-}" in
  --list) print_menu ;;
  --json) print_json ;;
  --adopt) adopt_installed ;;
  --installed) print_installed ;;
  --run)
    shift
    if (( $# == 0 )); then
      print_menu
      exit 0
    fi
    collect_picks "$@" || exit 2
    run_picks
    ;;
  --install)
    shift
    (( $# > 0 )) || { printf 'Нужны номера пунктов.\n' >&2; exit 2; }
    collect_picks "$@" || exit 2
    run_picks
    ;;
  --remove)
    shift
    (( $# > 0 )) || { printf 'Нужны номера пунктов.\n' >&2; exit 2; }
    collect_picks "$@" || exit 2
    remove_picks
    ;;
  ''|--menu) interactive ;;
  -h|--help) print_menu ;;
  *)
    printf 'Неизвестный параметр: %s\n' "$1" >&2
    exit 2
    ;;
esac
