#!/usr/bin/env bash
# PIN веб-интерфейса принтера HP. Хранится только локально в
# ~/.config/omarchy-addons/printer-pin с правами 600: репозиторий публичный,
# поэтому в git PIN не попадает.
set -euo pipefail

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-addons"
pin_file="$config_dir/printer-pin"

usage() {
  cat <<'EOF'
Использование:
  bash printer/pin.sh info        справка: адрес принтера, пользователь, PIN
  bash printer/pin.sh set <PIN>   сохранить PIN принтера (только цифры)
  bash printer/pin.sh status      сказать, сохранён ли PIN, не показывая его
  bash printer/pin.sh show        вывести PIN (для ручного ввода в веб-интерфейсе)
  bash printer/pin.sh remove      удалить сохранённый PIN

PIN — это 8 цифр с наклейки внутри принтера; в веб-интерфейсе HP он вводится
вместе с именем пользователя admin. Хранится PIN только локально, в
~/.config/omarchy-addons/printer-pin с правами 600: репозиторий публичный.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

# Справочная информация: как войти в веб-интерфейс принтера.
info() {
  local queue=HP-SmartTank-580 uri host pin
  uri=$(LC_ALL=C lpstat -v "$queue" 2>/dev/null | sed -n 's/^device for .*: //p' || true)
  host=
  if [[ -n $uri ]]; then
    host=${uri#*://}
    host=${host%%/*}
    host=${host%:*}
  fi
  printf 'Принтер: HP Smart Tank 580, очередь CUPS %s\n' "$queue"
  if [[ -n $host ]]; then
    printf 'Адрес веб-интерфейса: http://%s/\n' "$host"
  else
    printf 'Очередь CUPS не настроена: bash printer/install.sh\n'
  fi
  printf 'Вход: пользователь admin, пароль — PIN ниже\n'
  if [[ -s $pin_file ]]; then
    pin=$(tr -d '\n' < "$pin_file")
    printf 'PIN: %s\n' "$pin"
    printf 'Файл: %s (права 600, в git не попадает)\n' "$pin_file"
  else
    printf 'PIN: не сохранён — bash printer/pin.sh set <PIN>\n'
  fi
  printf 'Открыть страницу с автоматическим входом: bash printer/web.sh\n'
}

save() {
  local pin=${1:-}
  [[ $pin =~ ^[0-9]{4,16}$ ]] || die 'PIN — только цифры, 4–16 знаков.'
  mkdir -p "$config_dir"
  chmod 700 "$config_dir"
  (umask 077; printf '%s\n' "$pin" > "$pin_file")
  chmod 600 "$pin_file"
  printf 'PIN сохранён в %s (права 600, в git не попадает).\n' "$pin_file"
}

status() {
  if [[ -s $pin_file ]]; then
    printf 'PIN сохранён: %s, цифр %s.\n' "$pin_file" "$(tr -d '\n' < "$pin_file" | wc -c)"
  else
    printf 'PIN не сохранён. Добавить: bash printer/pin.sh set <PIN>\n'
    return 1
  fi
}

case "${1:-}" in
  set)
    pin=${2:-}
    if [[ -z $pin ]]; then
      [[ -t 0 ]] || die 'Укажи PIN: bash printer/pin.sh set <PIN>'
      printf 'PIN с наклейки принтера (только цифры, ввод скрыт): ' >&2
      read -r -s pin
      printf '\n' >&2
    fi
    save "$pin"
    ;;
  status|'') status ;;
  info) info ;;
  show)
    [[ -s $pin_file ]] || die 'PIN не сохранён.'
    cat "$pin_file"
    ;;
  remove)
    if [[ -e $pin_file ]]; then
      rm -f -- "$pin_file"
      printf 'PIN удалён.\n'
    else
      printf 'PIN и так не сохранён.\n'
    fi
    ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
