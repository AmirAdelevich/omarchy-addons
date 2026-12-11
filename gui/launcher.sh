#!/usr/bin/env bash
# Запускает окно аддонов и возвращает его туда, где пользователь его оставил.
#
# Wayland запрещает приложению ставить себя по координатам, а правило Hyprland
# с `center` центрует окно при каждом открытии: окно, которое сдвинули вниз,
# при следующем запуске снова уезжает наверх, в центр. Поэтому место запоминает
# эта обёртка: пока окно открыто, она помнит его координаты, после закрытия
# пишет их в state-файл, а при следующем запуске возвращает окно туда же —
# если это место всё ещё попадает на подключённый монитор.
set -uo pipefail

here="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
app="$here/omarchy-addons.bin"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons"
position_file="$state_dir/window-position"

if [[ ! -x $app ]]; then
  printf 'Нет %s — переустанови графическое приложение (пункт 115).\n' "$app" >&2
  exit 1
fi

# Без hyprctl и jq обёртке нечего делать: окно откроется по центру, как раньше.
if ! command -v hyprctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  exec "$app"
fi

window_info() {
  hyprctl clients -j 2>/dev/null |
    jq -r 'map(select(.class == "omarchy-addons")) | .[0] // empty
           | "\(.at[0]) \(.at[1]) \(.address)"'
}

# Место годится, только если его верхний левый угол виден на мониторе:
# иначе после смены монитора окно открылось бы за краем экрана.
position_visible() {
  local x=$1 y=$2
  hyprctl monitors -j 2>/dev/null |
    jq -e --argjson x "$x" --argjson y "$y" '
      any(.[]; $x >= .x and $y >= .y and $x < (.x + .width) and $y < (.y + .height))' \
      >/dev/null 2>&1
}

restore_position() {
  local address=$1 x y
  [[ -s $position_file ]] || return 0
  read -r x y <"$position_file" || return 0
  [[ $x =~ ^-?[0-9]+$ && $y =~ ^-?[0-9]+$ ]] || return 0
  position_visible "$x" "$y" || return 0
  hyprctl dispatch "hl.dsp.window.move({x=$x,y=$y,window=\"address:$address\"})" \
    >/dev/null 2>&1 || true
}

"$app" &
pid=$!

restored=0
last=""
# Пока окна нет — опрос частый, чтобы вернуть место раньше, чем бросок в центр
# станет заметен; когда окно нашлось, хватает 0,5 с, а hyprctl в простое не
# дёргается лишний раз.
delay=0.05
deadline=$((SECONDS + 10))
while kill -0 "$pid" 2>/dev/null; do
  if line=$(window_info) && [[ -n $line ]]; then
    read -r x y address <<<"$line"
    if ((!restored)); then
      restore_position "$address"
      restored=1
      delay=0.5
    fi
    last="$x $y"
  elif ((!restored && SECONDS > deadline)); then
    delay=0.5
  fi
  sleep "$delay"
done

if [[ -n $last ]]; then
  mkdir -p "$state_dir"
  printf '%s\n' "$last" >"$position_file"
fi

wait "$pid"
