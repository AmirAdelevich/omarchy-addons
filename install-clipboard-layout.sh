#!/usr/bin/env bash
# Omarchy addon: копирование и вставка при любой раскладке.
#
# Симптом: на русской раскладке SUPER+C и SUPER+V не работают, а в консоли
# появляется "send_key_state: key not found".
#
# Причина: Omarchy отправляет в окно CTRL+C / CTRL+SHIFT+V по ИМЕНИ клавиши
# ("C", "V"), а Hyprland ищет это имя в текущей раскладке. В русской раскладке
# таких символов нет, поэтому dispatch падает и ничего не отправляет.
#
# Решение: те же действия, но клавиша задаётся кодом (code:NN) — код раскладке
# не подчиняется. Файл с переопределением клавиш кладётся в ~/.config/hypr и
# подключается одной строкой require из hyprland.lua.
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SRC=$REPO_DIR/clipboard/clipboard-layout.lua
HYPR_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/hypr
DEST=$HYPR_DIR/clipboard-layout.lua
MAIN=$HYPR_DIR/hyprland.lua
MARKER="omarchy-addons: clipboard-layout"
REQUIRE='require("hypr.clipboard-layout")'
MODE=install

case ${1:-} in
  ''|--install) MODE=install ;;
  --status) MODE=status ;;
  --remove) MODE=remove ;;
  -h|--help)
    cat <<'EOF'
Копирование и вставка при любой раскладке (SUPER+C / SUPER+V и русская раскладка).

  bash install-clipboard-layout.sh            поставить и перезагрузить конфиг
  bash install-clipboard-layout.sh --status    что стоит, без изменений
  bash install-clipboard-layout.sh --remove    убрать и вернуть поведение Omarchy
EOF
    exit 0
    ;;
  *) printf 'Неизвестный параметр: %s (--help)\n' "$1" >&2; exit 2 ;;
esac

say() { printf '%s\n' "$*"; }
die() { printf '!! %s\n' "$*" >&2; exit 1; }

# Сколько раз в текущей сессии объявлено «универсальное» действие.
bind_count() {
  hyprctl binds -j 2>/dev/null | grep -c "\"description\": \"Universal $1\"" || true
}

reload() {
  hyprctl reload >/dev/null 2>&1 || die 'hyprctl reload не сработал — Hyprland запущен?'
}

case $MODE in
status)
  say '== файл переопределения'
  if [[ -f $DEST ]]; then
    if cmp -s "$SRC" "$DEST"; then say "   $DEST — как в репозитории"
    else say "   $DEST — отличается от репозитория, запусти установку"; fi
  else
    say '   нет'
  fi
  say '== подключение в hyprland.lua'
  if grep -qF "$MARKER" "$MAIN" 2>/dev/null; then say '   есть'; else say '   нет'; fi
  say '== привязки в текущей сессии'
  for action in copy paste cut; do
    say "   Universal $action: $(bind_count "$action")"
  done
  say '== правильный ответ: файл на месте, подключение есть, у каждого действия ровно 1 привязка'
  exit 0
  ;;
remove)
  if [[ -f $MAIN ]] && grep -qF "$MARKER" "$MAIN"; then
    stamp=$(date +%Y%m%d-%H%M%S)
    cp -a "$MAIN" "$MAIN.bak-$stamp"
    say "== копия: $MAIN.bak-$stamp"
    sed -i "/$MARKER/d; /hypr\.clipboard-layout/d" "$MAIN"
    say '== строка require убрана'
  fi
  if [[ -f $DEST ]]; then
    rm -f "$DEST"
    say "== удалён $DEST"
  fi
  reload
  say '== готово: копирование снова как у Omarchy (ломается на русской раскладке)'
  exit 0
  ;;
esac

[[ -f $SRC ]] || die "нет файла $SRC — запускай установщик из репозитория"
[[ -f $MAIN ]] || die "нет $MAIN — это не Omarchy с Hyprland?"

if [[ -f $DEST ]] && cmp -s "$SRC" "$DEST" && grep -qF "$MARKER" "$MAIN"; then
  say '== уже установлено, ставлю только перезагрузку конфига'
  reload
  say "   супер+C/V работают при любой раскладке"
  exit 0
fi

say "== кладу $DEST"
install -Dm644 "$SRC" "$DEST"

if ! grep -qF "$MARKER" "$MAIN"; then
  stamp=$(date +%Y%m%d-%H%M%S)
  cp -a "$MAIN" "$MAIN.bak-$stamp"
  say "== копия: $MAIN.bak-$stamp"
  # После require("hypr.bindings"): свои привязки должны перекрыть привязки Omarchy.
  awk -v marker="-- $MARKER — копирование и вставка при любой раскладке" \
      -v req="require(\"hypr.clipboard-layout\")" '
    { print }
    $0 ~ /require\("hypr\.bindings"\)/ && !done { print marker; print req; done = 1 }
  ' "$MAIN" >"$MAIN.new"
  if ! grep -qF "$MARKER" "$MAIN.new"; then
    rm -f "$MAIN.new"
    die 'не нашёл require("hypr.bindings") в hyprland.lua — добавь строку подключения сам'
  fi
  mv "$MAIN.new" "$MAIN"
  say '== подключил в hyprland.lua'
fi

reload
sleep 1

failures=0
for action in copy paste cut; do
  count=$(bind_count "$action")
  if [[ $count != 1 ]]; then
    say "!! Universal $action объявлен $count раз(а) вместо одного"
    failures=1
  fi
done
((failures == 0)) || die 'конфиг загрузился не так, как ожидалось — смотри hyprctl binds'

say '== готово: супер+C, супер+V, супер+X и супер+A работают на любой раскладке'
say '   проверка: включи русскую раскладку и нажми супер+V в терминале'
