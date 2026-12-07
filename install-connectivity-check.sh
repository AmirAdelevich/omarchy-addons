#!/usr/bin/env bash
# Проверка доступа в интернет для NetworkManager: убирает ложное
# «ограниченный доступ» в баре, когда интернет на самом деле работает.
set -euo pipefail

conf=/etc/NetworkManager/conf.d/zz-connectivity-check.conf
# Прежнее имя: читалось до omarchy-connectivity.conf и проигрывало ему.
legacy=/etc/NetworkManager/conf.d/99-connectivity-check.conf
primary=http://connectivitycheck.gstatic.com/generate_204
fallback=http://cp.cloudflare.com/generate_204

usage() {
  cat <<'TXT'
Проверка интернета: убрать ложное «ограниченный доступ»

  --remove   вернуть проверку Omarchy и перезапустить NetworkManager
  --status   показать, что настроено и что думает NetworkManager
  --help     эта подсказка

Без аргументов ставит drop-in с адресом, который отдаёт 204: только такой
ответ NetworkManager считает полной связью. Родной адрес Omarchy
(ping.omacom.io) у части провайдеров недоступен, из-за чего бар рисует
«ограниченный доступ» при живом интернете.
TXT
}

reachable() {
  curl -4 -fsS -o /dev/null --max-time 8 "$1" >/dev/null 2>&1
}

current_uri() {
  local file
  for file in "$conf" "$legacy"; do
    if [[ -f $file ]]; then
      sed -n 's/^uri=//p' "$file" | head -n1
      return 0
    fi
  done
}

status() {
  local uri
  uri=$(current_uri)
  if [[ -n $uri ]]; then
    printf 'Настроено: %s\n' "$uri"
  else
    printf 'Настроено: нет, действует проверка Omarchy\n'
  fi
  printf 'NetworkManager: %s\n' "$(nmcli networking connectivity 2>/dev/null || echo неизвестно)"
}

case ${1:-} in
  --help|-h) usage; exit 0 ;;
  --status) status; exit 0 ;;
  --remove)
    removed=0
    for file in "$conf" "$legacy"; do
      if [[ -f $file ]]; then
        backup=$(mktemp "$file.bak.XXXXXXXX")
        cp -p -- "$file" "$backup"
        sudo rm -f -- "$file"
        printf 'Резервная копия: %s\n' "$backup"
        removed=1
      fi
    done
    if [[ $removed -eq 1 ]]; then
      sudo systemctl restart NetworkManager
      sleep 6
      printf 'Проверка возвращена к Omarchy. Состояние: %s\n' \
        "$(nmcli networking connectivity 2>/dev/null || echo неизвестно)"
    else
      printf 'Уже удалено: %s нет.\n' "$conf"
    fi
    exit 0
    ;;
  "") ;;
  *) printf 'Неизвестный аргумент: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac

uri=$primary
if ! reachable "$uri"; then
  printf 'Адрес %s не отвечает, пробую %s\n' "$uri" "$fallback"
  uri=$fallback
  if ! reachable "$uri"; then
    printf 'Оба проверочных адреса недоступны — ничего не меняю.\n' >&2
    exit 1
  fi
fi

if [[ $(current_uri) == "$uri" && -f $conf ]]; then
  printf 'Уже настроено: %s\n' "$uri"
else
  if [[ -f $conf ]]; then
    backup=$(mktemp "$conf.bak.XXXXXXXX")
    cp -p -- "$conf" "$backup"
    printf 'Резервная копия: %s\n' "$backup"
  fi
  printf '%s\n' \
    '# Аддон omarchy-addons: проверка доступа в интернет.' \
    '# NetworkManager считает связь полной только при 204 или пустом 200.' \
    '# Родной адрес Omarchy у части провайдеров недоступен.' \
    '# Имя zz-* обязательно: conf.d читается по алфавиту, и файл должен идти' \
    '# после omarchy-connectivity.conf, иначе побеждает адрес Omarchy.' \
    '[connectivity]' \
    "uri=$uri" | sudo tee "$conf" >/dev/null
  sudo rm -f -- "$legacy"
  printf 'Записано: %s\n' "$conf"
  sudo systemctl restart NetworkManager
  sleep 6
fi

state=$(nmcli networking connectivity 2>/dev/null || echo неизвестно)
printf 'Состояние проверки: %s\n' "$state"
if [[ $state != full ]]; then
  printf 'Ожидалось full. Если так и осталось, пришли вывод: подберём другой адрес.\n' >&2
  exit 1
fi
printf 'Готово: бар больше не покажет «ограниченный доступ» при живом интернете.\n'
