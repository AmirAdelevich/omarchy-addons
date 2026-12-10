#!/usr/bin/env bash
# Antigravity: снимает локальную проверку региона в ядре приложения и в CLI
# и ставит запуск через внешний выход. Патч делает сторонняя утилита
# antigravity-cleaner (Go, версия закреплена), запуск — обёртка
# antigravity-proxy: Go-часть читает HTTPS_PROXY, Chromium-оболочке нужен
# --proxy-server.
set -euo pipefail

cleaner_version=5.5.2
cleaner_repo=dalroot/antigravity-cleaner
cleaner_bin=/usr/local/bin/ag-cleaner
cleaner_link=/usr/local/bin/agc
launcher=$HOME/.local/bin/antigravity-proxy
self_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

app_root=/opt/Antigravity
core=$app_root/resources/bin/language_server
core_bin=$app_root/resources/bin/language_server.bin
core_backup=$app_root/resources/bin/language_server.agybak
asar=$app_root/resources/app.asar
asar_backup=$app_root/resources/app.asar.agybak
cli=/usr/bin/agy
cli_backup=/usr/bin/agy.agybak
ls_log=$HOME/.config/Antigravity/logs/language_server.log
cli_log_dir=$HOME/.gemini/antigravity-cli/log
proxy_ports=(2080 10808 7890 12334)

usage() {
  cat <<'TXT'
Antigravity: снять региональную проверку и запускать через внешний выход

  --status   показать патч, прокси и последний ответ Google по аккаунту
  --remove   вернуть оригинальные файлы и удалить всё поставленное
  --help     эта подсказка

Без аргументов ставит antigravity-cleaner закреплённой версии в /usr/local/bin,
патчит ядро приложения (language_server), app.asar и CLI agy, кладёт обёртку
~/.local/bin/antigravity-proxy.

Патч снимает только локальную проверку страны. Если Google отвечает
«You do not have a valid license of this product (#3501)» или
LOCATION_NOT_ELIGIBLE — это решение сервера по аккаунту, и --status так и
скажет: локальным патчем это не лечится.
TXT
}

die() {
  printf '%s\n' "$1" >&2
  exit 1
}

sha() { sha256sum -- "$1" 2>/dev/null | cut -d' ' -f1; }

core_patched() {
  [[ -f $core_bin && -f $core_backup ]] || return 1
  ! cmp -s -- "$core_bin" "$core_backup"
}

file_patched() { [[ -f $2 ]] && ! cmp -s -- "$1" "$2"; }

proxy_port() {
  local p
  for p in "${proxy_ports[@]}"; do
    if ss -ltn "sport = :$p" 2>/dev/null | grep -q LISTEN; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

# Последний ответ Google по аккаунту: по нему видно, помог ли патч.
gate_verdict() {
  local line=''
  if [[ -f $ls_log ]]; then
    line=$(grep -aE 'ineligible|#3501|LOCATION_NOT_ELIGIBLE' "$ls_log" | tail -n1 || true)
  fi
  if [[ -z $line && -d $cli_log_dir ]]; then
    line=$(grep -ahE 'ineligible|#3501' "$cli_log_dir"/cli-*.log 2>/dev/null | tail -n1 || true)
  fi
  if [[ $line == *ineligible* || $line == *3501* || $line == *LOCATION_NOT_ELIGIBLE* ]]; then
    printf 'Google отказывает аккаунту: это решение сервера, не локальная проверка\n'
    printf '  в журнале: %s\n' "$(printf '%s' "$line" | cut -c1-160)"
    return 1
  fi
  printf 'Свежих отказов по аккаунту в журналах нет\n'
}

status() {
  local app_version cli_version port
  app_version=$(pacman -Q antigravity 2>/dev/null | awk '{print $2}' || true)
  cli_version=$(pacman -Q antigravity-cli 2>/dev/null | awk '{print $2}' || true)
  [[ -n $app_version ]] || app_version='не установлен'

  printf 'Antigravity: %s\n' "$app_version"
  printf 'Antigravity CLI: %s\n' "${cli_version:-не установлен}"

  if core_patched; then
    printf 'Патч ядра: есть (обёртка + language_server.bin %s…)\n' "$(sha "$core_bin" | cut -c1-12)"
  elif [[ -f $core_backup ]]; then
    printf 'Патч ядра: снят (есть резервная копия %s…)\n' "$(sha "$core_backup" | cut -c1-12)"
  else
    printf 'Патч ядра: нет, язык ядра не менялся\n'
  fi
  if file_patched "$cli" "$cli_backup"; then
    printf 'Патч CLI: есть (agy %s…)\n' "$(sha "$cli" | cut -c1-12)"
  else
    printf 'Патч CLI: нет\n'
  fi
  if file_patched "$asar" "$asar_backup"; then
    printf 'Патч app.asar: есть\n'
  else
    printf 'Патч app.asar: нет\n'
  fi
  printf 'Утилита: %s\n' "$([[ -x $cleaner_bin ]] && "$cleaner_bin" version 2>/dev/null || printf 'не установлена')"
  printf 'Обёртка запуска: %s\n' "$([[ -x $launcher ]] && printf '%s' "$launcher" || printf 'нет')"
  printf 'agy через прокси: %s\n' "$(grep -q 'omarchy-addons antigravity-proxy >>>' "$HOME/.bashrc" 2>/dev/null && printf 'есть в ~/.bashrc' || printf 'нет')"

  if port=$(proxy_port); then
    printf 'Прокси: есть на 127.0.0.1:%s\n' "$port"
  else
    local joined='' p
    for p in "${proxy_ports[@]}"; do joined+=${joined:+, }$p; done
    printf 'Прокси: нет активного (порты %s свободны); обёртка поднимет профиль Hiddify\n' "$joined"
  fi

  gate_verdict || true
}

install_cleaner() {
  local arch asset tmp expected actual
  if [[ -x $cleaner_bin ]] && "$cleaner_bin" version 2>/dev/null | grep -q "v$cleaner_version"; then
    printf 'Уже установлено: antigravity-cleaner v%s\n' "$cleaner_version"
    [[ -e $cleaner_link ]] || sudo ln -sf "$cleaner_bin" "$cleaner_link" </dev/null
    return 0
  fi

  case $(uname -m) in
    x86_64) asset=antigravity-cleaner-linux-amd64 ;;
    aarch64|arm64) asset=antigravity-cleaner-linux-arm64 ;;
    *) die "Неизвестная архитектура: $(uname -m)" ;;
  esac

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  printf 'Скачиваю antigravity-cleaner v%s (%s)\n' "$cleaner_version" "$asset"
  curl -fsSL "https://github.com/$cleaner_repo/releases/download/v$cleaner_version/$asset" \
    -o "$tmp/$asset" || die "Не удалось скачать $asset"
  curl -fsSL "https://github.com/$cleaner_repo/releases/download/v$cleaner_version/checksums.txt" \
    -o "$tmp/checksums.txt" || die 'Не удалось скачать checksums.txt'
  expected=$(awk -v name="$asset" '$2 == name { print $1 }' "$tmp/checksums.txt")
  actual=$(sha "$tmp/$asset")
  [[ -n $expected && $expected == "$actual" ]] ||
    die "Контрольная сумма не совпала: ожидалось ${expected:-нет}, получено $actual"

  sudo install -Dm755 "$tmp/$asset" "$cleaner_bin" </dev/null
  sudo ln -sf "$cleaner_bin" "$cleaner_link" </dev/null
  trap - EXIT
  rm -rf "$tmp"
  printf 'Поставлено: %s (и %s)\n' "$cleaner_bin" "$cleaner_link"
}

install_launcher() {
  local source=$self_dir/antigravity/antigravity-proxy
  [[ -f $source ]] || die "Нет файла обёртки: $source"
  mkdir -p "$(dirname "$launcher")"
  if [[ -f $launcher ]] && cmp -s -- "$source" "$launcher"; then
    chmod 755 "$launcher"
    printf 'Уже установлено: %s\n' "$launcher"
    return 0
  fi
  install -Dm755 "$source" "$launcher"
  printf 'Поставлено: %s\n' "$launcher"
}

# agy в интерактивной оболочке идёт через прокси, если утилита на месте.
# Свой блок нужен потому, что antigravity-cleaner пишет такой же в $HOME
# процесса, а под sudo это /root.
install_rc_wrapper() {
  local rc=$HOME/.bashrc
  touch "$rc"
  if grep -q 'omarchy-addons antigravity-proxy >>>' "$rc"; then
    printf 'Уже настроено: %s (agy через прокси)\n' "$rc"
    return 0
  fi
  cat >> "$rc" <<'TXT'

# >>> omarchy-addons antigravity-proxy >>>
# Аддон omarchy-addons: agy идёт через локальный прокси, если он запущен.
agy() {
  if command -v agc >/dev/null 2>&1; then
    AGC_AUTO_FALLBACK=1 command agc cli "$@"
  else
    command agy "$@"
  fi
}
# <<< omarchy-addons antigravity-proxy <<<
TXT
  printf 'Записано: %s (agy через прокси)\n' "$rc"
}

install_all() {
  pacman -Q antigravity >/dev/null 2>&1 ||
    die 'Antigravity не установлен: сначала поставь антигравити из репозитория Omarchy'
  [[ -d $app_root/resources/bin ]] || die "Нет каталога $app_root/resources/bin"

  install_cleaner
  install_launcher
  install_rc_wrapper

  printf 'Патчу ядро, app.asar и CLI (нужен sudo)\n'
  sudo "$cleaner_bin" patch all </dev/null

  if core_patched; then
    printf 'Проверка: ядро пропатчено (%s…), CLI %s\n' \
      "$(sha "$core_bin" | cut -c1-12)" "$(file_patched "$cli" "$cli_backup" && printf 'пропатчен' || printf 'без изменений')"
  else
    printf 'Проверка: ядро не изменилось — смотри вывод выше\n' >&2
    exit 1
  fi

  printf '\nДальше: агент запускается обёрткой %s\n' "$launcher"
  printf 'CLI в оболочке идёт через прокси, если он запущен (agy → agc cli).\n'
  gate_verdict || true
}

restore_pair() { # файл и его резервная копия
  [[ -f $2 ]] || return 0
  sudo cp -p -- "$2" "$1" </dev/null
  sudo rm -f -- "$2" </dev/null
  printf 'Возвращено: %s\n' "$1"
}

remove_all() {
  local rc=0
  if [[ -f $core_backup ]]; then
    restore_pair "$core" "$core_backup"
  fi
  if [[ -f $core_bin ]]; then
    sudo rm -f -- "$core_bin" </dev/null
    printf 'Удалено: %s\n' "$core_bin"
  fi
  [[ -f $asar_backup ]] && restore_pair "$asar" "$asar_backup"
  [[ -f $cli_backup ]] && restore_pair "$cli" "$cli_backup"

  local bashrc=$HOME/.bashrc marker
  if [[ -f $bashrc ]]; then
    for marker in 'antigravity-cleaner agy proxy' 'omarchy-addons antigravity-proxy'; do
      grep -q "$marker" "$bashrc" || continue
      awk -v start_re="^# >>> $marker >>>$" -v end_re="^# <<< $marker <<<$" '
        $0 ~ start_re { skip = 1; next }
        $0 ~ end_re { skip = 0; next }
        !skip
      ' "$bashrc" > "$bashrc.addons-tmp"
      mv -- "$bashrc.addons-tmp" "$bashrc"
      printf 'Возвращено: %s (функция обёртки agy убрана)\n' "$bashrc"
    done
  fi

  if [[ -e $cleaner_bin || -L $cleaner_link ]]; then
    sudo rm -f -- "$cleaner_bin" "$cleaner_link" </dev/null
    printf 'Удалено: %s и %s\n' "$cleaner_bin" "$cleaner_link"
  fi
  if [[ -e $launcher ]]; then
    rm -f -- "$launcher"
    printf 'Удалено: %s\n' "$launcher"
  fi
  rm -rf -- "$HOME/.cache/antigravity-cleaner" 2>/dev/null || true
  return $rc
}

case ${1:-} in
  --help|-h) usage; exit 0 ;;
  --status) status; exit 0 ;;
  --remove) remove_all; exit 0 ;;
  '') install_all ;;
  *) printf 'Неизвестный аргумент: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
