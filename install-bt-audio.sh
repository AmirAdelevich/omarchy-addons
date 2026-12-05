#!/usr/bin/env bash
# Кеч-качество Bluetooth-наушников: переводит карту в A2DP, убирает причину
# отката в HFP и переносит запись по умолчанию на встроенный микрофон.
#
# HFP (headset-head-unit) — это моно 8–16 кГц, звук как из телефона. PipeWire
# держит его, пока какое-то приложение читает микрофон гарнитуры. Обычно это
# демон диктовки Hex: он прогревает микрофон и не отпускает его в простое.
set -euo pipefail

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/wireplumber"
profile_state="$state_dir/default-profile"
nodes_state="$state_dir/default-nodes"

action=install
codec=auto

usage() {
  cat <<'EOF'
Использование:
  bash install-bt-audio.sh                 A2DP: AAC, иначе SBC-XQ, иначе SBC
  bash install-bt-audio.sh --codec sbc-xq  выбрать кодек: auto, aac, sbc-xq, sbc
  bash install-bt-audio.sh --status        только показать состояние
  bash install-bt-audio.sh --remove        вернуть автоматический выбор профиля
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --codec)
      [[ ${2:-} =~ ^(auto|aac|sbc-xq|sbc)$ ]] || { usage >&2; exit 2; }
      codec=$2
      shift
      ;;
    --status) action=status ;;
    --remove|--uninstall) action=remove ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

command -v pactl >/dev/null 2>&1 || die 'Не найден pactl (PipeWire).'
command -v wpctl >/dev/null 2>&1 || die 'Не найден wpctl (WirePlumber).'

bluetooth_cards() {
  LC_ALL=C pactl list short cards 2>/dev/null |
    awk '$3 == "module-bluez5-device.c" { print $2 }'
}

card_active_profile() {
  LC_ALL=C pactl list cards 2>/dev/null |
    awk -v card="$1" '/^\tName: / { cur = $2 }
      cur == card && /^\tActive Profile:/ { print $3; exit }'
}

# Профили карты, у которых есть звук на выход: служебные строки и порты в
# разделе Profiles не печатаются.
card_profiles() {
  LC_ALL=C pactl list cards 2>/dev/null |
    awk -v card="$1" '
      /^\tName: / { cur = $2; inprof = 0; next }
      cur == card && /^\tProfiles:/ { inprof = 1; next }
      cur == card && inprof && /^\tActive Profile:/ { inprof = 0; next }
      cur == card && inprof {
        line = $0
        sub(/^\t+/, "", line)
        if (index(line, ": ") > 0) {
          split(line, a, ":")
          print a[1]
        }
      }'
}

profiles_for_codec() {
  case $1 in
    aac) printf '%s\n' a2dp-sink ;;
    sbc-xq) printf '%s\n' a2dp-sink-sbc_xq ;;
    sbc) printf '%s\n' a2dp-sink-sbc ;;
    auto) printf '%s\n' a2dp-sink a2dp-sink-sbc_xq a2dp-sink-sbc ;;
  esac
}

choose_profile() {
  local card=$1 want=$2 ids p
  ids="$(card_profiles "$card")"
  while read -r p; do
    [[ -n $p ]] || continue
    if grep -qx -- "$p" <<<"$ids"; then
      printf '%s\n' "$p"
      return 0
    fi
  done < <(profiles_for_codec "$want")
  return 1
}

bluetooth_sinks() {
  LC_ALL=C pactl list short sinks 2>/dev/null |
    awk '$2 ~ /^bluez_output\./ { print $2 }'
}

sink_codec() {
  local node=$1
  command -v jq >/dev/null 2>&1 || return 0
  pw-dump 2>/dev/null |
    jq -r --arg n "$node" '
      .[] | select(.info.props["node.name"] == $n)
          | .info.props["api.bluez5.codec"] // empty'
}

sink_format() {
  LC_ALL=C pactl list short sinks 2>/dev/null |
    awk -v s="$1" '$2 == s { print $3, $5, $6 }'
}

internal_source() {
  local sources
  sources="$(LC_ALL=C pactl list short sources 2>/dev/null |
    awk '$2 ~ /^alsa_input\./ { print $2 }')"
  [[ -n $sources ]] || return 1
  # Встроенный микрофон ноутбука: сначала цифровой, затем любой ALSA-вход.
  # Микрофон гарнитуры сюда не попадает — он приходит как bluez_input.
  grep -m1 'HiFi__Mic1__source$' <<<"$sources" ||
    grep -m1 'HiFi__Mic[0-9]*__source$' <<<"$sources" ||
    head -n 1 <<<"$sources"
}

node_id() {
  command -v jq >/dev/null 2>&1 || return 1
  pw-dump 2>/dev/null |
    jq -r --arg n "$1" '.[] | select(.info.props["node.name"] == $n) | .id' |
    head -n 1
}

print_state() {
  local card
  printf 'Карты Bluetooth:\n'
  for card in $(bluetooth_cards); do
    printf '  %s — %s\n' "$card" "$(card_active_profile "$card")"
    printf '    профили: %s\n' "$(card_profiles "$card" | tr '\n' ' ')"
  done
  [[ -n $(bluetooth_cards) ]] || printf '  (нет подключённых)\n'
  printf 'Выход по умолчанию: %s\n' "$(pactl get-default-sink 2>/dev/null || printf '?')"
  printf 'Запись по умолчанию: %s\n' "$(pactl get-default-source 2>/dev/null || printf '?')"
  local sink
  for sink in $(bluetooth_sinks); do
    local c
    c="$(sink_codec "$sink")"
    printf 'Формат %s: %s%s\n' "$sink" "$(sink_format "$sink")" "${c:+ (кодек $c)}"
  done
  if command -v hex >/dev/null 2>&1 && hex status >/dev/null 2>&1; then
    printf 'Hex: release_microphone_while_idle=%s, avoid_bluetooth_microphone=%s\n' \
      "$(hex settings get release_microphone_while_idle 2>/dev/null || printf '?')" \
      "$(hex settings get avoid_bluetooth_microphone 2>/dev/null || printf '?')"
  fi
}

if [[ $action == status ]]; then
  print_state
  exit 0
fi

if [[ $action == remove ]]; then
  changed=0
  stamp="$(date +%Y%m%d-%H%M%S)"

  if [[ -r $profile_state ]] && grep -q '^bluez_card\.' "$profile_state"; then
    cp -p "$profile_state" "$profile_state.bak.$stamp"
    printf 'Резервная копия: %s.bak.%s\n' "$profile_state" "$stamp"
    sed -i '/^bluez_card\./d' "$profile_state"
    changed=1
  fi

  if [[ -r $nodes_state ]] && grep -q '^default\.configured\.audio\.source' "$nodes_state"; then
    cp -p "$nodes_state" "$nodes_state.bak.$stamp"
    printf 'Резервная копия: %s.bak.%s\n' "$nodes_state" "$stamp"
    sed -i '/^default\.configured\.audio\.source/d' "$nodes_state"
    changed=1
  fi

  if (( ! changed )); then
    printf 'Ничего не закреплено: профиль и вход уже выбираются автоматически.\n'
    exit 0
  fi

  systemctl --user restart wireplumber >/dev/null 2>&1 || true
  # WirePlumber отвечает по pactl раньше, чем загрузит устройства: ждём, пока
  # появятся выходы, иначе итоговое состояние печатается пустым.
  for _ in {1..40}; do
    [[ -n $(LC_ALL=C pactl list short sinks 2>/dev/null) ]] && break
    sleep 0.25
  done
  printf 'Автоматический выбор профиля и входа возвращён.\n'
  printf 'Как и раньше, автоматика предпочитает микрофон гарнитуры: пункт 311 снова переведёт запись на встроенный.\n'
  print_state
  exit 0
fi

cards="$(bluetooth_cards)"
if [[ -z $cards ]]; then
  printf 'Bluetooth-устройств не найдено. Подключи наушники и запусти пункт снова.\n'
  exit 0
fi

failed=0
for card in $cards; do
  active="$(card_active_profile "$card")"

  if ! target="$(choose_profile "$card" "$codec")"; then
    if [[ $codec != auto ]] && target="$(choose_profile "$card" auto)"; then
      printf '%s: кодека %s нет, беру %s.\n' "$card" "$codec" "$target"
    else
      printf '%s: у устройства нет профиля A2DP, только гарнитурный (%s).\n' \
        "$card" "$active" >&2
      printf 'Звук останется телефонным — это ограничение самого устройства.\n' >&2
      failed=1
      continue
    fi
  fi

  # Профиль уже нужный: WirePlumber не сохраняет выбор при повторной установке
  # того же профиля, поэтому закрепления здесь не будет — и не нужно, политика
  # и так выбирает A2DP, пока микрофон свободен.
  if [[ $active == "$target" ]]; then
    printf '%s: уже %s, менять нечего.\n' "$card" "$target"
    continue
  fi

  printf '%s: %s → %s\n' "$card" "$active" "$target"
  if ! pactl set-card-profile "$card" "$target" 2>/dev/null; then
    printf 'Не удалось переключить профиль %s.\n' "$card" >&2
    failed=1
    continue
  fi
  for _ in {1..20}; do
    [[ $(card_active_profile "$card") == "$target" ]] && break
    sleep 0.15
  done
  if [[ $(card_active_profile "$card") != "$target" ]]; then
    printf '%s: профиль вернулся в %s — микрофон занят другим приложением.\n' \
      "$card" "$(card_active_profile "$card")" >&2
    failed=1
  fi
done

# Запись по умолчанию: пока это микрофон гарнитуры, первое же приложение,
# которое пишет звук, снова утянет карту в HFP.
current_source="$(pactl get-default-source 2>/dev/null || true)"
if [[ $current_source == bluez_input.* || -z $current_source ]]; then
  if wanted="$(internal_source)"; then
    id="$(node_id "$wanted" || true)"
    if [[ -n $id ]] && wpctl set-default "$id" >/dev/null 2>&1; then
      printf 'Запись по умолчанию: %s (было %s).\n' "$wanted" "${current_source:-нет}"
    else
      printf 'Не удалось перевести запись на %s.\n' "$wanted" >&2
      failed=1
    fi
  else
    printf 'Встроенный микрофон не найден — запись оставил как есть.\n' >&2
  fi
else
  printf 'Запись по умолчанию уже не гарнитура: %s\n' "$current_source"
fi

# Hex прогревает микрофон и в простое, а это и есть причина HFP.
if command -v hex >/dev/null 2>&1; then
  if hex status >/dev/null 2>&1; then
    release="$(hex settings get release_microphone_while_idle 2>/dev/null || printf 'true')"
    if [[ $release == false ]]; then
      hex settings set release_microphone_while_idle true >/dev/null
      printf 'Hex: микрофон теперь отпускается в простое.\n'
    else
      printf 'Hex: уже отпускает микрофон в простое.\n'
    fi
    avoid="$(hex settings get avoid_bluetooth_microphone 2>/dev/null || printf 'true')"
    if [[ $avoid == false ]]; then
      hex settings set avoid_bluetooth_microphone true >/dev/null
      printf 'Hex: переключён на встроенный микрофон вместо гарнитуры.\n'
    fi
  else
    printf 'Hex не запущен: настройку «отпускать микрофон в простое» примени вручную после запуска.\n'
  fi
fi

if systemctl --user is-enabled superwhisper.service >/dev/null 2>&1; then
  printf 'Замечание: включена вторая диктовка — superwhisper.service. Две сразу делят микрофон и хоткеи, одну лучше выключить.\n'
fi

printf '\nИтог:\n'
print_state
if (( failed )); then
  printf '\nЕсли профиль снова стал гарнитурным, найди держателя микрофона:\n'
  printf "  pactl list source-outputs | grep -E 'application.name|Source:'\n"
  exit 1
fi
printf '\nУбрать закрепление: bash install-bt-audio.sh --remove\n'
