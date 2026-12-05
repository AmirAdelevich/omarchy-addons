#!/usr/bin/env bash
# Обновление всего комплекта одной командой: сам аддон, плагины Omarchy,
# системные пакеты и настройки Omarchy. Каждый шаг идемпотентен: если
# обновлять нечего, он так и говорит и идёт дальше.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
addon_id=io.github.amiradelevich.omarchy-addons
addon_url=https://raw.githubusercontent.com/AmirAdelevich/omarchy-addons/main/manifest.json
plugins="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"

usage() {
  cat <<'EOF'
Использование:
  bash update-all.sh          обновить аддон, плагины, программы и настройки
  bash update-all.sh status   показать, что устарело, ничего не меняя

Что делает обновление:
  1. обновляет сам аддон из GitHub (пункты меню и установщики);
  2. обновляет плагины Omarchy из их репозиториев;
  3. запускает omarchy update: пакеты системы и настройки Omarchy.

Шаг с системой спросит пароль sudo. Лог обновления Omarchy пишет сам:
проверить его позже — omarchy update analyze logs.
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

pending_packages() {
  command -v checkupdates >/dev/null 2>&1 || return 0
  # checkupdates возвращает 2, когда обновлений нет: это не ошибка статуса.
  local out
  out=$(checkupdates 2>/dev/null || true)
  if [[ -z $out ]]; then
    printf '0'
    return 0
  fi
  printf '%s\n' "$out" | wc -l | tr -d ' '
}

plugin_drift() {
  local dir ahead total=0 stale=0
  for dir in "$plugins"/*/; do
    [[ -d "$dir/.git" ]] || continue
    total=$((total + 1))
    git -C "$dir" fetch -q origin 2>/dev/null || continue
    ahead=$(git -C "$dir" rev-list --count "HEAD..@{u}" 2>/dev/null || echo 0)
    if [[ ${ahead:-0} -gt 0 ]]; then
      stale=$((stale + 1))
      printf '  %-40s отстаёт на %s\n' "$(basename "$dir")" "$ahead"
    fi
  done
  printf 'Плагинов с git: %s, отстают: %s\n' "$total" "$stale"
}

status() {
  local local_version remote pending
  local_version=$(installed_version)
  remote=$(remote_version)
  printf 'Аддон:    установлен %s, на GitHub %s\n' "$local_version" "$remote"
  if [[ $local_version == "$remote" ]]; then
    printf '          обновлять нечего\n'
  else
    printf '          есть новая версия\n'
  fi

  printf 'Плагины:\n'
  plugin_drift

  pending=$(pending_packages)
  if [[ -z $pending ]]; then
    printf 'Пакеты:   checkupdates недоступен, список не проверить\n'
  elif [[ $pending -eq 0 ]]; then
    printf 'Пакеты:   всё обновлено\n'
  else
    printf 'Пакеты:   ждут обновления %s\n' "$pending"
  fi
}

update_all() {
  command -v omarchy >/dev/null 2>&1 || die 'Нет команды omarchy: это не Omarchy?'

  printf '=== 1/3 Аддон ===\n'
  local before after
  before=$(installed_version)
  omarchy plugin update "$addon_id" --yes 2>&1 | tail -2
  after=$(installed_version)
  if [[ $before == "$after" ]]; then
    printf 'Аддон уже последней версии (%s).\n' "$after"
  else
    printf 'Аддон обновлён: %s → %s.\n' "$before" "$after"
  fi

  printf '\n=== 2/3 Плагины Omarchy ===\n'
  omarchy plugin update --yes 2>&1 | tail -6

  printf '\n=== 3/3 Программы и настройки Omarchy ===\n'
  printf 'Обновляю пакеты системы и настройки Omarchy — сейчас спросит пароль sudo.\n'
  omarchy update -y

  printf '\n=== Готово ===\n'
  printf 'Аддон: %s\n' "$(installed_version)"
  printf 'Повторить проверку: bash update-all.sh status\n'
  printf 'Лог обновления: omarchy update analyze logs\n'
}

case "${1:-}" in
  '') update_all ;;
  status) status ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
