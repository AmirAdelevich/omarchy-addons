#!/usr/bin/env bash
# Обновление аддона и только того, что поставлено отсюда: плагины, программы
# и оборудование из меню. Системные пакеты и настройки Omarchy этот пункт не
# трогает — для них есть `omarchy update` (и флаг --system ниже).
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
addon_id=io.github.amiradelevich.omarchy-addons
addon_url=https://raw.githubusercontent.com/AmirAdelevich/omarchy-addons/main/manifest.json
plugins="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"

usage() {
  cat <<'EOF'
Использование:
  bash update-all.sh           обновить аддон и всё, что поставлено отсюда
  bash update-all.sh status    показать, что обновляется, ничего не меняя
  bash update-all.sh --system  вдобавок обновить пакеты и настройки Omarchy

Что делает обновление:
  1. обновляет сам аддон из GitHub (пункты меню и установщики);
  2. если у поставленных отсюда программ есть обновление пакета, запускает
     `omarchy update -y` (-Syu, AUR, миграции): по одному пакеты в Arch
     не обновляют, а повторный запуск установщика их не обновляет вовсе;
  3. заново запускает установщики только тех пунктов, которые поставлены
     отсюда и всё ещё стоят: плагины, оборудование, настройки программ.

Установщики идемпотентны: повторный запуск обновляет программу или плагин и
ничего не ломает. Пароль sudo спрашивается один раз, если он нужен.
Системные пакеты обновляет `omarchy update`, а не пункт 113.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

installed_version() {
  local file="$plugins/$addon_id/manifest.json"
  [[ -f $file ]] || { printf 'не установлен'; return; }
  python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$file" 2>/dev/null || printf '?'
}

json_version() {
  python3 -c 'import json,sys;print(json.load(sys.stdin)["version"])' 2>/dev/null || true
}

# Версия в GitHub. Сначала origin/main в самом клоне плагина: raw.githubusercontent
# отдаёт закэшированный manifest и врёт про «есть новая версия» сразу после push.
remote_version() {
  local dir="$plugins/$addon_id" out=""
  if [[ -d $dir/.git ]]; then
    git -C "$dir" fetch -q origin 2>/dev/null || true
    out=$({ git -C "$dir" show origin/main:manifest.json 2>/dev/null || true; } | json_version)
  fi
  if [[ -z $out ]] && command -v gh >/dev/null 2>&1; then
    out=$({ gh api "repos/AmirAdelevich/omarchy-addons/contents/manifest.json" --jq .content 2>/dev/null |
      base64 -d 2>/dev/null || true; } | json_version)
  fi
  if [[ -z $out ]]; then
    out=$({ curl -fsSL -m 10 "$addon_url" 2>/dev/null || true; } | json_version)
  fi
  printf '%s' "${out:-?}"
}

# Пары «номер, действие, название» только для пунктов, поставленных отсюда.
installed_items() {
  bash "$repo/addons-menu.sh" --adopt
  bash "$repo/addons-menu.sh" --installed
}

status() {
  local count=0 key action label
  printf 'Поставлено отсюда (обновляет пункт 113):\n'
  while IFS=$'\t' read -r key action label; do
    [[ -n $key ]] || continue
    count=$((count + 1))
    printf '  %-4s %-16s %s\n' "$key" "$action" "$label"
  done < <(installed_items)
  if ((count == 0)); then
    printf '  ничего: ставь пункты меню, они запомнятся для обновления\n'
  else
    printf 'Всего: %s\n' "$count"
  fi
  printf '\n'
  bash "$repo/check-updates.sh"
}

update_self() {
  command -v omarchy >/dev/null 2>&1 || die 'Нет команды omarchy: это не Omarchy?'
  local before after
  before=$(installed_version)
  printf '=== 1/2 Аддон ===\n'
  if omarchy plugin update "$addon_id" --yes 2>&1 | tail -2; then
    after=$(installed_version)
    if [[ $before == "$after" ]]; then
      printf 'Аддон уже последней версии (%s).\n' "$after"
    else
      printf 'Аддон обновлён: %s → %s.\n' "$before" "$after"
    fi
  else
    printf 'Сам аддон не обновился (не установлен как плагин?); продолжаю.\n' >&2
  fi
}

# Что из поставленного отсюда ждёт обновления пакета: «ключ<TAB>пакеты».
# Проверка свежая (--refresh): кэш десятиминутной давности тут соврёт.
pending_item_packages() {
  bash "$repo/check-updates.sh" --json --refresh 2>/dev/null |
    python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except ValueError:
    raise SystemExit(0)
for item in data.get("items", []):
    packages = item.get("packages") or []
    if packages:
        print(item.get("key", "") + "\t" + " ".join(packages))
'
}

# Пакеты обновляет только система: в Arch обновлять по одному пакету нельзя —
# это частичное обновление, и после него ломается следующий pacman. Повторный
# запуск установщика (как для плагинов и настроек) пакет не обновляет: они
# ставят через `--needed`, а база pacman без -Sy остаётся старой, поэтому
# список «есть обновление пакета» не менялся никогда. omarchy update делает
# -Syu, обновляет AUR-пакеты и проводит миграции Omarchy.
update_packages() {
  local listing key list pkg
  local -a packages=() keys=()
  listing=$(pending_item_packages)
  [[ -n $listing ]] || return 0
  while IFS=$'\t' read -r key list; do
    [[ -n $key ]] || continue
    keys+=("$key")
    for pkg in $list; do
      packages+=("$pkg")
    done
  done <<<"$listing"
  ((${#packages[@]})) || return 0

  printf '\n=== Пакеты (%s) ===\n' "${keys[*]}"
  printf 'Обновляю: %s\n' "${packages[*]}"
  printf 'Одному pacman -S --needed их не обновить: без -Sy база старее пакетов, а обновлять по одному в Arch нельзя. Запускаю omarchy update -y.\n'
  if command -v omarchy >/dev/null 2>&1 && omarchy update -y; then
    printf 'Пакеты обновлены.\n'
  else
    printf 'Обновление пакетов не прошло: повтори `omarchy update`.\n' >&2
    return 1
  fi
}

update_items() {
  local failed=() updated=0 key action label row
  printf '\n=== 2/2 Программы, плагины и оборудование отсюда ===\n'
  # Список читаем заранее и в массив: если листать его через `while read`,
  # дочерний установщик наследует список как stdin и съедает следующую строку.
  # Именно так pacman в пункте 18 выхватывал «19<TAB>program:hiddify» вместо
  # ответа на свой вопрос «Приступить к установке?».
  local -a rows=()
  mapfile -t rows < <(installed_items)
  for row in "${rows[@]}"; do
    [[ -n $row ]] || continue
    IFS=$'\t' read -r key action label <<<"$row"
    [[ -n $key ]] || continue
    printf '\n=== %s. %s ===\n' "$key" "$label"
    # Повторный запуск установщика и есть обновление: все они идемпотентны.
    # stdin закрыт: вопросы установщиков не должны брать данные из списка.
    if bash "$repo/addons-menu.sh" --install "$key" </dev/null; then
      updated=$((updated + 1))
    else
      failed+=("$key")
    fi
  done
  printf '\nОбновлено пунктов: %s\n' "$updated"
  if ((${#failed[@]})); then
    printf 'С ошибкой: %s\n' "${failed[*]}" >&2
    return 1
  fi
}

update_all() {
  local failed=0
  update_self
  update_packages || failed=1
  update_items || failed=1
  printf '\n=== Готово ===\n'
  printf 'Аддон: %s\n' "$(installed_version)"
  # Итог — свежая проверка без кэша: иначе окно и человек видят список,
  # посчитанный до обновления, и кажется, что ничего не изменилось.
  printf '\n'
  bash "$repo/check-updates.sh" || true
  ((failed == 0)) || return 1
}

main() {
  case "${1:-}" in
    '') update_all ;;
    status) status ;;
    --system)
      update_all
      printf '\n=== Пакеты и настройки Omarchy ===\n'
      omarchy update -y
      ;;
    -h|--help) usage ;;
    *) usage >&2; exit 2 ;;
  esac
}

main "$@"
