#!/usr/bin/env bash
# Bluetooth-колонка не засыпает, пока включён компьютер.
#
# Колонки (LG, JBL, Anker и подобные) выключаются через 10–20 минут без
# входного сигнала. На стороне компьютера это выглядит так: WirePlumber усыпляет
# бездействующий A2DP-узел через 5 секунд, колонка трактует это как «нет
# сигнала» и запускает свой таймер. Аддон закрывает обе причины:
#   1. закрепляет session.suspend-timeout-seconds = 0 у Bluetooth-выходов,
#      поэтому A2DP-соединение не разрывается в простое;
#   2. держит на выходе колонки открытый поток с тихим шумом (-50 dBFS):
#      неслышно, но это не цифровая тишина, и таймер не запускается.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
local_bin="$HOME/.local/bin"

wav="$data_home/omarchy-addons/bt-keepalive.wav"
helper="$local_bin/omarchy-addons-bt-keepalive"
rule="$config_home/wireplumber/wireplumber.conf.d/90-bt-keepalive-no-suspend.conf"
unit="$config_home/systemd/user/omarchy-addons-bt-keepalive.service"
unit_name=omarchy-addons-bt-keepalive.service
source="$repo/bt-keepalive"

action=install

usage() {
  cat <<'EOF'
Использование:
  bash install-bt-soundbar-keepalive.sh           включить: поток, правило, служба
  bash install-bt-soundbar-keepalive.sh --status  показать состояние
  bash install-bt-soundbar-keepalive.sh --remove  выключить и удалить
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --status) action=status ;;
    --remove|--uninstall) action=remove ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

command -v pactl >/dev/null 2>&1 || die 'Не найден pactl (PipeWire).'
command -v pw-cat >/dev/null 2>&1 || die 'Не найден pw-cat (PipeWire).'
systemctl --user show-environment >/dev/null 2>&1 ||
  die 'Нет пользовательской сессии systemd — запусти пункт из графической сессии.'

bluez_sinks() {
  pactl list short sinks 2>/dev/null | awk '$2 ~ /^bluez_output\./ { print $2 }'
}

bluez_cards() {
  pactl list short cards 2>/dev/null | awk '$3 == "module-bluez5-device.c" { print $2 }'
}

# Значение закреплённого таймаута у Bluetooth-выхода: читаем из pw-dump, если
# есть jq. Без jq просто пропускаем строку, состояние остаётся видно по службе.
sink_suspend_timeout() {
  local node=$1
  command -v jq >/dev/null 2>&1 || return 0
  pw-dump 2>/dev/null |
    jq -r --arg n "$node" '
      .[] | select(.info.props["node.name"] == $n)
          | .info.props["session.suspend-timeout-seconds"] // "не задан"' |
    head -n 1
}

# Подключённые аудиоустройства: их выход возвращается в список с задержкой после
# перезапуска WirePlumber, и без ожидания итоговое состояние печатается пустым.
connected_audio_devices() {
  local mac info
  bluetoothctl devices 2>/dev/null | awk '{ print $2 }' | while read -r mac; do
    [[ -n $mac ]] || continue
    info="$(bluetoothctl info "$mac" 2>/dev/null || true)"
    case $info in
      *"Icon: audio"*) ;;
      *) continue ;;
    esac
    case $info in
      *"Connected: yes"*) printf '%s\n' "$mac" ;;
    esac
  done
}

wait_for_sinks() {
  local _
  for _ in {1..40}; do
    [[ -n $(pactl list short sinks 2>/dev/null) ]] && break
    sleep 0.25
  done
  # Колонка возвращается в список позже встроенных выходов: если Bluetooth-карта
  # есть, ждём именно её выход, иначе итоговое состояние печатается пустым.
  if [[ -n $(bluez_cards 2>/dev/null) || -n $(connected_audio_devices) ]]; then
    for _ in {1..40}; do
      [[ -n $(bluez_sinks) ]] && break
      sleep 0.25
    done
  fi
  return 0
}

print_state() {
  local sink
  printf 'Поток: '
  if [[ -s $wav ]]; then
    printf '%s (%.1f МБ)\n' "$wav" "$(du -m "$wav" | awk '{ print $1 }')"
  else
    printf 'нет (%s)\n' "$wav"
  fi

  printf 'Правило WirePlumber: '
  if [[ -f $rule ]]; then printf '%s\n' "$rule"; else printf 'нет\n'; fi

  printf 'Служба: '
  if systemctl --user is-enabled "$unit_name" >/dev/null 2>&1; then printf 'в автозапуске'; else printf 'не включена'; fi
  if systemctl --user is-active "$unit_name" >/dev/null 2>&1; then printf ', работает\n'; else printf ', не запущена\n'; fi

  printf 'Bluetooth-выходы: '
  sink="$(bluez_sinks | tr '\n' ' ')"
  if [[ -n ${sink// /} ]]; then
    printf '\n'
    for s in $sink; do
      printf '  %s — пауза простоя: %s\n' "$s" "$(sink_suspend_timeout "$s")"
    done
  else
    printf 'нет подключённых\n'
  fi
}

if [[ $action == status ]]; then
  print_state
  exit 0
fi

if [[ $action == remove ]]; then
  changed=0

  if systemctl --user list-unit-files "$unit_name" 2>/dev/null | grep -q "$unit_name"; then
    systemctl --user disable --now "$unit_name" >/dev/null 2>&1 || true
    rm -f "$unit"
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    printf 'Служба %s выключена и удалена.\n' "$unit_name"
    changed=1
  fi

  if [[ -f $rule ]]; then
    rm -f "$rule"
    printf 'Правило удалено: %s\n' "$rule"
    changed=1
  fi

  if [[ -f $helper ]]; then
    rm -f "$helper"
    printf 'Помощник удалён: %s\n' "$helper"
    changed=1
  fi

  if [[ -f $wav ]]; then
    rm -f "$wav"
    printf 'Файл потока удалён: %s\n' "$wav"
    changed=1
  fi

  if ((changed == 0)); then
    printf 'Ничего не установлено: удалять нечего.\n'
    exit 0
  fi

  systemctl --user restart wireplumber >/dev/null 2>&1 || true
  wait_for_sinks
  printf '\nBluetooth-колонка снова может засыпать. Если звук на выходе в простое\n'
  printf 'становится тише или пропадает — это исходное поведение WirePlumber.\n'
  print_state
  exit 0
fi

command -v python3 >/dev/null 2>&1 || die 'Не найден python3: без него не подготовить поток.'
command -v pw-cat >/dev/null 2>&1 || die 'Не найден pw-cat (PipeWire).'

printf 'Подготовка аддона «Bluetooth-колонка не засыпает»\n'

mkdir -p "$(dirname "$wav")" "$local_bin" "$(dirname "$rule")" "$(dirname "$unit")"

if [[ -s $wav ]]; then
  printf 'Поток уже есть: %s\n' "$wav"
else
  printf 'Готовлю тихий поток (шум -50 dBFS, это одна минута работы):\n'
  python3 "$source/generate-wav.py" "$wav"
fi

install -m 0755 "$source/keepalive.sh" "$helper"
printf 'Помощник: %s\n' "$helper"

stamp="$(date +%Y%m%d-%H%M%S)"
# Запись файла с резервной копией: копия создаётся только когда содержимое
# действительно меняется, иначе повторный запуск плодит одинаковые .bak.
write_with_backup() {
  local file=$1 tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  if [[ -f $file ]] && cmp -s "$tmp" "$file"; then
    rm -f "$tmp"
    printf 'Без изменений: %s\n' "$file"
    return 0
  fi
  if [[ -f $file ]]; then
    cp -p "$file" "$file.bak.$stamp"
    printf 'Резервная копия: %s.bak.%s\n' "$file" "$stamp"
  fi
  mv -- "$tmp" "$file"
  printf 'Записан: %s\n' "$file"
}

write_with_backup "$rule" <<'EOF'
## Bluetooth-выходы не усыпляются в простое.
## WirePlumber по умолчанию останавливает бездействующий узел через 5 секунд;
## для колонки это «нет сигнала», после чего её собственный таймер выключает
## питание. Значение 0 оставляет A2DP-соединение открытым.
## Ставится и снимается пунктом меню «Bluetooth-колонка: не засыпает».

monitor.bluez.rules = [
  {
    matches = [
      {
        device.name = "~bluez_card.*"
      }
      {
        node.name = "~bluez_output.*"
      }
    ]
    actions = {
      update-props = {
        session.suspend-timeout-seconds = 0
      }
    }
  }
]
EOF

write_with_backup "$unit" <<'EOF'
[Unit]
Description=Тихий поток для Bluetooth-колонки (не засыпает в простое)
Documentation=https://github.com/AmirAdelevich/omarchy-addons
After=wireplumber.service pipewire-pulse.service
Wants=wireplumber.service pipewire-pulse.service

[Service]
Type=simple
ExecStart=%h/.local/bin/omarchy-addons-bt-keepalive
Restart=always
RestartSec=5
Nice=10
IOSchedulingClass=idle

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable "$unit_name" >/dev/null 2>&1 || true
systemctl --user restart wireplumber >/dev/null 2>&1 || true
wait_for_sinks
systemctl --user restart "$unit_name"

# Служба проверяет выходы раз в 5 секунд: даём ей цикл, чтобы в итоговом
# состоянии был виден настоящий статус, а не «ждёт подключения».
sleep 6

printf '\nГотово: пока компьютер включён, колонка не выключается по таймеру.\n'
printf 'Поток неслышим: это шум на уровне -50 dBFS, ниже шума комнаты.\n\n'
print_state
printf '\nВыключить: bash install-bt-soundbar-keepalive.sh --remove\n'
printf 'Состояние в любой момент: bash install-bt-soundbar-keepalive.sh --status\n'
