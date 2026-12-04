#!/usr/bin/env bash
# Состояние принтера и сканера: очередь CUPS, задания, чернила по IPP и
# найденные устройства SANE. Ничего не меняет в системе.
set -uo pipefail

queue=HP-SmartTank-580

usage() {
  cat <<'EOF'
Использование:
  bash printer/status.sh [--name <очередь>]

Показывает службы CUPS, адрес и состояние очереди, текущие задания,
уровень чернил по IPP и найденные сканеры. По умолчанию очередь
HP-SmartTank-580.
EOF
}

while (($#)); do
  case $1 in
    --name) queue=${2:?не указано имя очереди}; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

ink_label() {
  case ${1,,} in
    *cyan*) printf 'Голубой (C)' ;;
    *magenta*) printf 'Пурпурный (M)' ;;
    *yellow*) printf 'Жёлтый (Y)' ;;
    *black*) printf 'Чёрный (K)' ;;
    *) printf '%s' "$1" ;;
  esac
}

printf 'Принтер: %s\n' "$queue"
printf 'cups.socket: %s\n' "$(systemctl is-active cups.socket 2>/dev/null || true)"
printf 'avahi: %s\n' "$(systemctl is-active avahi-daemon.service 2>/dev/null || true)"

if ! command -v lpstat >/dev/null 2>&1; then
  echo 'CUPS не установлен. Настрой принтер: bash printer/install.sh'
  exit 1
fi

uri=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
if [[ -z $uri ]]; then
  echo "Очереди $queue нет. Настрой её: bash printer/install.sh"
  exit 1
fi

printf 'Адрес: %s\n' "$uri"
web_rest=${uri#*://}
web_hostport=${web_rest%%/*}
if [[ $web_hostport == \[* ]]; then
  web_host=${web_hostport%%]*}]
else
  web_host=${web_hostport%:*}
fi
printf 'Веб-интерфейс: http://%s/\n' "$web_host"
LC_ALL=C lpstat -p "$queue" 2>/dev/null | sed 's/^/  /'

jobs=$(LC_ALL=C lpstat -o "$queue" 2>/dev/null || true)
if [[ -n $jobs ]]; then
  echo 'Задания:'
  printf '%s\n' "$jobs" | sed 's/^/  /'
else
  echo 'Заданий в очереди нет.'
fi

model=
attrs=
if command -v ipptool >/dev/null 2>&1 && [[ -f /usr/share/cups/ipptool/get-printer-attributes.test ]]; then
  attrs=$(ipptool -tv "$uri" /usr/share/cups/ipptool/get-printer-attributes.test 2>/dev/null || true)
  model=$(sed -n 's/^ *printer-make-and-model ([^)]*) = //p' <<<"$attrs" | head -n 1)
fi

if [[ -n $model ]]; then
  printf 'Модель: %s\n' "$model"
fi

names=$(sed -n 's/^ *marker-names ([^)]*) = //p' <<<"$attrs" | head -n 1)
levels=$(sed -n 's/^ *marker-levels ([^)]*) = //p' <<<"$attrs" | head -n 1)
if [[ -n $names && -n $levels ]]; then
  IFS=',' read -r -a ink_names <<<"$names"
  IFS=',' read -r -a ink_levels <<<"$levels"
  echo 'Чернила:'
  for i in "${!ink_names[@]}"; do
    printf '  %-16s %s%%\n' "$(ink_label "${ink_names[i]}")" "${ink_levels[i]:-?}"
  done
else
  echo 'Уровень чернил недоступен: принтер не ответил на запрос IPP.'
fi

reasons=$(sed -n 's/^ *printer-state-reasons ([^)]*) = //p' <<<"$attrs" | head -n 1)
if [[ -n $reasons && $reasons != none ]]; then
  printf 'Предупреждения: %s\n' "$reasons"
fi

if command -v scanimage >/dev/null 2>&1; then
  scanners=$(LC_ALL=C scanimage -L 2>/dev/null | grep -a '^device' | grep -av 'v4l:' || true)
  if [[ -n $scanners ]]; then
    echo 'Сканер:'
    printf '%s\n' "$scanners" | sed 's/^/  /'
  else
    echo 'Сканер не найден: включи принтер и проверь сеть.'
  fi
else
  echo 'scanimage не установлен: bash printer/install.sh'
fi

cat <<'EOF'

Печать: Ctrl+P в приложении, lp <файл>, веб-интерфейс http://localhost:631
Веб-интерфейс принтера: bash printer/web.sh (CUPS: --cups)
Сканирование: Simple Scan в меню приложений или
  scanimage --format=pdf --resolution 300 -o scan.pdf
EOF
