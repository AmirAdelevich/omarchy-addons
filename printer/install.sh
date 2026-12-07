#!/usr/bin/env bash
# Печать и сканирование для HP Smart Tank 580 (и других принтеров с
# IPP Everywhere и eSCL) без HP Smart и HPLIP: очередь CUPS с драйвером
# everywhere и сканирование через sane-airscan.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

queue=HP-SmartTank-580
pattern='Smart Tank 580'
uri=
set_default=1
dry_run=0
print_test=0
if_found=0
action=install
found_name=
found_uri=

usage() {
  cat <<'EOF'
Использование:
  bash printer/install.sh                  найти принтер в сети и настроить печать и сканирование
  bash printer/install.sh --uri <адрес>     взять адрес принтера вручную, например ipp://192.168.1.50:631/ipp/print
  bash printer/install.sh --name <имя>      имя очереди CUPS (по умолчанию HP-SmartTank-580)
  bash printer/install.sh --model <текст>   часть названия модели для поиска (по умолчанию «Smart Tank 580»)
  bash printer/install.sh --no-default      не делать принтер принтером по умолчанию
  bash printer/install.sh --test            напечатать тестовую страницу после настройки
  bash printer/install.sh --dry-run         показать план, ничего не меняя в системе
  bash printer/install.sh --remove          удалить очередь CUPS; пакеты остаются
  bash printer/install.sh --if-found        без принтера в сети только предупредить (код 0)

Принтер работает как IPP Everywhere, а сканер — как eSCL/AirScan, поэтому
драйверы HP и приложение HP Smart не нужны. Подключение — по Wi-Fi или по
USB через ipp-usb.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --name) queue=${2:?не указано имя очереди}; shift 2 ;;
    --uri) uri=${2:?не указан адрес принтера}; shift 2 ;;
    --model) pattern=${2:?не указана модель}; shift 2 ;;
    --no-default) set_default=0; shift ;;
    --dry-run) dry_run=1; shift ;;
    --test) print_test=1; shift ;;
    --if-found) if_found=1; shift ;;
    --remove) action=remove; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Неизвестный параметр: $1" ;;
  esac
done

[[ $EUID != 0 ]] || die 'Запусти скрипт от обычного пользователя (без sudo).'

# avahi-browse -p печатает непечатаемые символы как \DDD в десятичном виде:
# \032 — пробел, \091 — «[». Возвращаем обычное имя.
decode_avahi() {
  local s=$1 out= ch oct
  while [[ $s == *\\* ]]; do
    out+=${s%%\\*}
    s=${s#*\\}
    if [[ ${s:0:3} =~ ^[0-9]{3}$ ]]; then
      printf -v oct '%03o' "$((10#${s:0:3}))"
      printf -v ch "\\$oct"
      out+=$ch
      s=${s:3}
    else
      out+="\\${s:0:1}"
      s=${s:1}
    fi
  done
  printf '%s' "$out$s"
}

# Принтер ищется по имени в анонсах CUPS/IPP в локальной сети (mDNS).
discover() {
  local tag iface proto name type domain host addr port rest
  command -v avahi-browse >/dev/null 2>&1 || return 1
  while IFS=';' read -r tag iface proto name type domain host addr port rest; do
    [[ $tag == '=' && $proto == IPv4 ]] || continue
    name=$(decode_avahi "$name")
    [[ ${name,,} == *"${pattern,,}"* ]] || continue
    found_name=$name
    found_uri="ipp://$addr:$port/ipp/print"
    return 0
  done < <(avahi-browse -rtp _ipp._tcp 2>/dev/null || true)
  return 1
}

remove_queue() {
  local current
  current=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
  if [[ -z $current ]]; then
    echo "Очереди $queue нет — удалять нечего."
    return 0
  fi
  sudo lpadmin -x "$queue"
  echo "Очередь $queue удалена. Пакеты CUPS, sane-airscan и Simple Scan оставлены."
}

if [[ $action == remove ]]; then
  remove_queue
  exit 0
fi

if [[ -z $uri ]]; then
  if discover; then
    uri=$found_uri
  fi
fi
if [[ -n $uri ]]; then
  printf 'Принтер: %s — %s\n' "${found_name:-$pattern}" "$uri"
fi

packages=(cups avahi sane sane-airscan simple-scan ipp-usb)
missing=()
for pkg in "${packages[@]}"; do
  pacman -Q "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done

if ((dry_run)); then
  if ((${#missing[@]})); then
    echo "Пакеты для установки: ${missing[*]}"
  else
    echo 'Все пакеты уже установлены.'
  fi
  if [[ -z $uri ]]; then
    die 'Принтер в сети не найден: укажи адрес через --uri ipp://<IP>:631/ipp/print.'
  fi
  echo "Будет выполнено: lpadmin -p $queue -E -v $uri -m everywhere"
  exit 0
fi

if ((${#missing[@]})); then
  echo "Устанавливаю: ${missing[*]}"
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg add "${missing[@]}"
  else
    sudo pacman -S --needed --noconfirm "${missing[@]}"
  fi
fi

if [[ -z $uri ]]; then
  # Принтер может быть просто выключен, а очередь уже настроена. Для обновления
  # (пункт 113) это не ошибка: печать заработает, когда он включится.
  existing_uri=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
  if [[ -n $existing_uri ]]; then
    printf 'Принтер сейчас не отвечает, но очередь %s уже настроена (%s) — печатать можно, когда он включится.\n' \
      "$queue" "$existing_uri"
    exit 0
  fi
  cat >&2 <<EOF
Принтер «$pattern» в сети не найден.
Проверь, что он включён и в той же сети, что и компьютер.
Что видно в сети: avahi-browse -rt _ipp._tcp
Задать адрес вручную: bash "$repo_dir/install.sh" --uri ipp://192.168.1.50:631/ipp/print
EOF
  if ((if_found)); then
    echo 'Пакеты для печати и сканирования установлены; очередь появится после запуска скрипта с принтером в сети.' >&2
    exit 0
  fi
  exit 1
fi

sudo systemctl enable --now cups.socket
if ! systemctl is-active --quiet avahi-daemon.service; then
  sudo systemctl enable --now avahi-daemon.service
fi

current_uri=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
description=${found_name:-HP Smart Tank 580}

if [[ -z $current_uri ]]; then
  echo "Добавляю очередь $queue → $uri"
  sudo lpadmin -p "$queue" -E -v "$uri" -m everywhere -D "$description"
elif [[ $current_uri != "$uri" ]]; then
  echo "Обновляю адрес очереди $queue: $current_uri → $uri"
  sudo lpadmin -p "$queue" -E -v "$uri"
else
  echo "Очередь $queue уже настроена на $uri."
fi

if ((set_default)); then
  current_default=$(LC_ALL=C lpstat -d 2>/dev/null | sed -n 's/^system default destination: //p' || true)
  if [[ $current_default == "$queue" ]]; then
    echo "Принтер по умолчанию: $queue."
  elif [[ -z $current_default ]]; then
    sudo lpadmin -d "$queue"
    echo "Принтер $queue назначен по умолчанию."
  else
    echo "Принтер по умолчанию уже $current_default; чтобы сменить: sudo lpadmin -d $queue"
  fi
fi

LC_ALL=C lpstat -p "$queue" 2>/dev/null | head -n 1 | sed 's/^/Очередь: /' || true

scanners=$(LC_ALL=C scanimage -L 2>/dev/null | grep -a '^device' | grep -av 'v4l:' || true)
if [[ -n $scanners ]]; then
  printf '%s\n' "$scanners" | head -n 1 | sed 's/^/Сканер: /'
else
  echo 'Сканер не найден: проверь, что принтер включён и доступен по сети.'
fi

if ((print_test)); then
  printf 'HP Smart Tank 580\n\nПечать из Omarchy работает.\n' | lp -d "$queue"
  echo 'Тестовая страница отправлена.'
fi

cat <<EOF

Готово. Печать: Ctrl+P в приложении или lp <файл>.
Сканирование: Simple Scan в меню приложений или
  scanimage --format=pdf --resolution 300 -o scan.pdf
Состояние и чернила: bash "$repo_dir/status.sh"
Веб-интерфейс принтера: bash "$repo_dir/web.sh"
EOF
