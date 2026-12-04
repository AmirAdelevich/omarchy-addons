#!/usr/bin/env bash
# Открывает веб-интерфейс принтера в браузере: страницу самого принтера
# (по умолчанию) или веб-интерфейс CUPS (--cups).
set -uo pipefail

queue=HP-SmartTank-580
target=printer

usage() {
  cat <<'EOF'
Использование:
  bash printer/web.sh [--name <очередь>]   открыть страницу принтера в браузере
  bash printer/web.sh --cups               открыть веб-интерфейс CUPS (http://localhost:631)

Адрес принтера берётся из очереди CUPS, поэтому сначала настрой принтер:
bash printer/install.sh
EOF
}

while (($#)); do
  case $1 in
    --name) queue=${2:?не указано имя очереди}; shift 2 ;;
    --cups) target=cups; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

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
    host=${hostport%%]*}]
  else
    host=${hostport%:*}
  fi
  url=http://$host/
fi

if command -v curl >/dev/null 2>&1; then
  code=$(curl -sk -o /dev/null -m 5 -w '%{http_code}' "$url" || true)
  if [[ $code == 000 ]]; then
    printf 'Не отвечает %s: проверь, что принтер включён и в той же сети.\n' "$url" >&2
    exit 1
  fi
fi

printf 'Открываю %s\n' "$url"
if command -v omarchy >/dev/null 2>&1 && omarchy launch browser "$url" >/dev/null 2>&1; then
  exit 0
fi
if ! xdg-open "$url" >/dev/null 2>&1; then
  echo "Открой вручную: $url" >&2
fi
