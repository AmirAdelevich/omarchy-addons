#!/usr/bin/env bash
# Тихий поток для Bluetooth-колонки: держит выход открытым, чтобы колонка не
# выключалась по таймеру «нет сигнала». Запускается службой
# omarchy-addons-bt-keepalive.service, вручную не нужен.
#
# Логика: ждём Bluetooth-выход, играем на него файл потока, при пропадании
# выхода снова ищем его и, если ничего не подключено, раз в минуту пробуем
# подключиться к спаренным аудиоустройствам.
set -uo pipefail

data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
wav="$data_home/omarchy-addons/bt-keepalive.wav"
connect_interval=${BT_KEEPALIVE_CONNECT_INTERVAL:-60}

log() { printf '%s %s\n' "$(date '+%F %T')" "$*"; }

if [[ ! -s $wav ]]; then
  log "нет файла потока: $wav — переустанови пункт меню"
  exit 1
fi

bluez_sinks() {
  pactl list short sinks 2>/dev/null | awk '$2 ~ /^bluez_output\./ { print $2 }'
}

# Сначала выход по умолчанию, если он Bluetooth: колонка обычно именно он.
# Иначе — первый Bluetooth-выход в списке.
target_sink() {
  local def
  def="$(pactl get-default-sink 2>/dev/null || true)"
  case $def in
    bluez_output.*) printf '%s\n' "$def"; return 0 ;;
  esac
  bluez_sinks | head -n 1
}

# Спаренные устройства с иконкой аудио: наушники и колонки. Микрофоны и
# телефоны сюда не попадают, их будить не нужно.
paired_audio_devices() {
  local mac info
  bluetoothctl devices 2>/dev/null | awk '{ print $2 }' | while read -r mac; do
    [[ -n $mac ]] || continue
    info="$(bluetoothctl info "$mac" 2>/dev/null || true)"
    case $info in
      *"Paired: yes"*)
        case $info in
          *"Icon: audio"*) printf '%s\n' "$mac" ;;
        esac
        ;;
    esac
  done
}

up=0
last_connect=0
log "запущен, файл потока: $wav"

while :; do
  sink="$(target_sink || true)"
  if [[ -n $sink ]]; then
    if ((up == 0)); then
      log "поток на $sink"
      up=1
    fi
    # pw-cat завершается, когда выход исчезает или файл дочитан: цикл сразу
    # продолжает с того же места и держит поток открытым без пауз в минуту.
    pw-cat --playback --target "$sink" "$wav" >/dev/null 2>&1 || true
    sleep 0.3
    continue
  fi

  if ((up == 1)); then
    log "Bluetooth-выход пропал, жду подключения"
    up=0
  fi

  now="$(date +%s)"
  if ((now - last_connect >= connect_interval)); then
    last_connect="$now"
    while read -r mac; do
      [[ -n $mac ]] || continue
      timeout 15 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
    done < <(paired_audio_devices)
  fi
  sleep 5
done
