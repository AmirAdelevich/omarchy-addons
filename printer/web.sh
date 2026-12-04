#!/usr/bin/env bash
# Открывает веб-интерфейс принтера в браузере: страницу самого принтера
# (по умолчанию) или веб-интерфейс CUPS (--cups).
#
# Страницы настроек HP закрыты авторизацией admin + PIN. Если PIN сохранён
# (printer/pin.sh set), страница открывается через локальный прокси, который
# сам подставляет авторизацию, и браузер ничего не спрашивает.
set -uo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd) || exit 1
queue=HP-SmartTank-580
target=printer
use_pin=true
action=open
port=${EWS_PORT:-18081}
runtime=${XDG_RUNTIME_DIR:-/tmp}
pidfile="$runtime/omarchy-addons-ews.pid"
pin_file="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-addons/printer-pin"

usage() {
  cat <<'EOF'
Использование:
  bash printer/web.sh [--name <очередь>]   открыть страницу принтера в браузере
  bash printer/web.sh --plain              открыть напрямую, без прокси и PIN
  bash printer/web.sh --cups               веб-интерфейс CUPS (http://localhost:631)
  bash printer/web.sh --stop               остановить локальный прокси с PIN

Адрес принтера берётся из очереди CUPS, поэтому сначала настрой принтер:
bash printer/install.sh

PIN веб-интерфейса (admin + PIN с наклейки принтера) хранится только локально:
bash printer/pin.sh set <PIN>
EOF
}

while (($#)); do
  case $1 in
    --name) queue=${2:?не указано имя очереди}; shift 2 ;;
    --cups) target=cups; shift ;;
    --plain) use_pin=false; shift ;;
    --stop) action=stop; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

stop_proxy() {
  [[ -f $pidfile ]] || { echo 'Прокси не запущен.'; return 0; }
  local pid
  pid=$(cat "$pidfile" 2>/dev/null || true)
  if [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    echo 'Прокси остановлен.'
  else
    echo 'Прокси не запущен.'
  fi
  rm -f -- "$pidfile"
}

if [[ $action == stop ]]; then
  stop_proxy
  exit 0
fi

if [[ $target == cups ]]; then
  url=http://localhost:631
else
  uri=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
  if [[ -z $uri ]]; then
    echo "Очереди $queue нет. Сначала настрой принтер: bash printer/install.sh" >&2
    exit 1
  fi
  rest=${uri#*://}
  hostport=${rest%%/*}
  if [[ $hostport == \[* ]]; then
    host=${hostport%%]*}
    host=${host#[}
  else
    host=${hostport%:*}
  fi
  # mDNS-имя принтера может не резолвиться напрямую: тогда берём адрес у avahi.
  if ! getent hosts "$host" >/dev/null 2>&1 && command -v avahi-resolve >/dev/null 2>&1; then
    resolved=$(avahi-resolve -n "$host" 2>/dev/null | awk 'NR==1 { print $2 }')
    [[ -n ${resolved:-} ]] && host=$resolved
  fi
  url=http://$host/
fi

open_url() {
  printf 'Открываю %s\n' "$1"
  if command -v omarchy >/dev/null 2>&1 && omarchy launch browser "$1" >/dev/null 2>&1; then
    return 0
  fi
  xdg-open "$1" >/dev/null 2>&1
}

if [[ $target == printer && $use_pin == true && ! -s $pin_file ]]; then
  echo 'PIN принтера не сохранён: страница откроется без авторизации.' >&2
  echo 'Сохранить PIN: bash printer/pin.sh set <PIN>' >&2
  use_pin=false
fi

if [[ $target == printer && $use_pin == true ]]; then
  if ! command -v python3 >/dev/null 2>&1; then
    echo 'Для входа по PIN нужен python3; открываю страницу без него.' >&2
    open_url "$url"
    exit $?
  fi
  running=false
  if [[ -f $pidfile ]]; then
    pid=$(cat "$pidfile" 2>/dev/null || true)
    if [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null; then running=true; fi
  fi
  if [[ $running == false ]]; then
    PRINTER_PIN=$(tr -d '\n' < "$pin_file") nohup python3 "$repo/printer/ews-proxy.py" \
      "$host" "$port" >/dev/null 2>&1 &
    echo $! > "$pidfile"
    ready=false
    for _ in $(seq 1 40); do
      if curl -sk -o /dev/null -m 1 "http://127.0.0.1:$port/" 2>/dev/null; then
        ready=true
        break
      fi
      sleep 0.1
    done
    if [[ $ready == false ]]; then
      rm -f -- "$pidfile"
      echo 'Прокси с PIN не поднялся; открываю страницу принтера напрямую.' >&2
      open_url "$url"
      exit $?
    fi
  fi
  open_url "http://127.0.0.1:$port/"
  printf 'Вход выполнен как admin с сохранённым PIN. Остановить прокси: bash printer/web.sh --stop\n'
  exit 0
fi

if command -v curl >/dev/null 2>&1; then
  code=$(curl -sk -o /dev/null -m 5 -w '%{http_code}' "$url" || true)
  if [[ $code == 000 ]]; then
    printf 'Не отвечает %s: проверь, что принтер включён и в той же сети.\n' "$url" >&2
    exit 1
  fi
fi

open_url "$url"
