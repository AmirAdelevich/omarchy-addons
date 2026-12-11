#!/usr/bin/env bash
# Что можно обновить: сам аддон, плагины из plugins.tsv и пакеты программ,
# поставленных отсюда. Только читает и ничего не меняет.
#
#   check-updates.sh            человеческий отчёт (всегда свежий)
#   check-updates.sh --json     то же для графического окна (кэш 10 минут)
#   check-updates.sh --json --refresh
#                               проверить заново, мимо кэша
set -uo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
addon_id=io.github.amiradelevich.omarchy-addons
addon_url=https://raw.githubusercontent.com/AmirAdelevich/omarchy-addons/main/manifest.json
plugins="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-addons"
cache_file="$cache_dir/updates.json"

json=0
force=0
for arg in "$@"; do
  case $arg in
    --json) json=1 ;;
    --refresh) force=1 ;;
    -h|--help)
      sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    status|--status) ;;
    *)
      printf 'Неизвестный параметр: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

json_escape() {
  local text=${1//\\/\\\\}
  text=${text//\"/\\\"}
  printf '%s' "$text"
}

addon_version() {
  local file="$plugins/$addon_id/manifest.json"
  [[ -f $file ]] || { printf 'не установлен'; return; }
  python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$file" 2>/dev/null || printf '?'
}

json_version() {
  python3 -c 'import json,sys;print(json.load(sys.stdin)["version"])' 2>/dev/null || true
}

# Сначала origin/main в клоне плагина (raw отдаёт закэшированный manifest),
# затем gh api, затем обычный curl.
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

# Пакеты, за которые отвечает пункт меню. Пусто — обновление идёт повторной
# установкой (AppImage, fpkg, майнер), и пакетного признака у него нет.
packages_for() {
  case $1 in
    program:chrome) printf 'google-chrome\n' ;;
    program:code) printf 'visual-studio-code-bin\n' ;;
    program:telegram) printf 'telegram-desktop telegram-desktop-bin\n' ;;
    program:tailscale) printf 'tailscale\n' ;;
    program:libreoffice) printf 'libreoffice-fresh libreoffice-still\n' ;;
    program:papers) printf 'papers\n' ;;
    program:cryptopro) printf 'cryptopro-csp-k1 jacartauc\n' ;;
    program:hiddify) printf 'hiddify hiddify-app-bin\n' ;;
    program:hex) printf 'hex-bin\n' ;;
    hardware:gpu-unlock) printf 'gpu-unlock-dkms gpu-unlock-firmware\n' ;;
  esac
}

plugin_id() {
  awk -F'\t' -v name="$1" '$1 == name { print $2; exit }' "$repo/plugins.tsv" 2>/dev/null
}

# Имена пакетов с доступными обновлениями: репозиторий и AUR. Без сети
# (checkupdates недоступен) остаётся pacman -Qu по текущей базе.
pending_packages() {
  local pending
  pending=$(mktemp)
  if command -v checkupdates >/dev/null 2>&1; then
    checkupdates >>"$pending" 2>/dev/null || true
  else
    pacman -Qu >>"$pending" 2>/dev/null || true
  fi
  if command -v yay >/dev/null 2>&1; then
    yay -Qua >>"$pending" 2>/dev/null || true
  fi
  awk 'NF { print $1 }' "$pending" | sort -u
  rm -f -- "$pending"
}

json_packages() {
  local out="" pkg
  for pkg in $1; do
    out+="${out:+, }\"$(json_escape "$pkg")\""
  done
  printf '[%s]' "$out"
}

# Отпечаток базы pacman: после `omarchy update` (и любой установки пакета)
# кэш десятиминутной давности уже врёт — в нём старый список обновлений.
pacman_stamp() {
  stat -c %Y /var/lib/pacman/local 2>/dev/null || printf '0'
}

compute() {
  local local_version remote addon_update=0 key action label name id dir ahead pkg
  local -a keys=() labels=() reasons=() pkgs=()
  local pending
  pending=$(pending_packages)

  local_version=$(addon_version)
  remote=$(remote_version)
  [[ $local_version != "$remote" && $remote != "?" ]] && addon_update=1

  while IFS=$'\t' read -r key action label; do
    [[ -n $key ]] || continue
    case $action in
      plugin:*)
        name=${action#plugin:}
        id=$(plugin_id "$name")
        [[ -n $id && -d $plugins/$id/.git ]] || continue
        git -C "$plugins/$id" fetch -q origin 2>/dev/null || continue
        ahead=$(git -C "$plugins/$id" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)
        if [[ ${ahead:-0} -gt 0 ]]; then
          keys+=("$key")
          labels+=("$label")
          reasons+=("отстаёт на $ahead")
          pkgs+=("")
        fi
        ;;
      *)
        local found=""
        for pkg in $(packages_for "$action"); do
          if grep -qx -- "$pkg" <<<"$pending"; then
            found+="${found:+ }$pkg"
          fi
        done
        if [[ -n $found ]]; then
          keys+=("$key")
          labels+=("$label")
          reasons+=("обновление пакета: $found")
          pkgs+=("$found")
        fi
        ;;
    esac
  done < <(bash "$repo/addons-menu.sh" --installed)

  if ((json)); then
    local i first=1 total=${#keys[@]}
    ((addon_update)) && total=$((total + 1))
    {
      printf '{\n  "addon": {"installed": "%s", "remote": "%s", "available": %s},\n  "items": [' \
        "$(json_escape "$local_version")" "$(json_escape "$remote")" \
        "$( ((addon_update)) && printf true || printf false )"
      for i in "${!keys[@]}"; do
        ((first)) || printf ','
        first=0
        printf '\n    {"key": "%s", "label": "%s", "reason": "%s", "packages": %s}' \
          "$(json_escape "${keys[i]}")" "$(json_escape "${labels[i]}")" "$(json_escape "${reasons[i]}")" \
          "$(json_packages "${pkgs[i]}")"
      done
      printf '\n  ],\n  "total": %s\n}\n' "$total"
    } >"$cache_file.tmp" && mv -- "$cache_file.tmp" "$cache_file"
    pacman_stamp >"$cache_file.stamp" 2>/dev/null || true
    cat "$cache_file"
  else
    printf 'Аддон:    установлен %s, на GitHub %s' "$local_version" "$remote"
    if ((addon_update)); then
      printf ' — есть обновление\n'
    else
      printf ' — обновлять нечего\n'
    fi
    if ((${#keys[@]})); then
      printf 'Обновления:\n'
      for i in "${!keys[@]}"; do
        printf '  %-4s %-52s %s\n' "${keys[i]}" "${labels[i]}" "${reasons[i]}"
      done
      printf 'Всего: %s. Обновить: bash update-all.sh\n' "$(( ${#keys[@]} + addon_update ))"
    else
      printf 'Обновления: установленные отсюда программы и плагины свежие.\n'
    fi
  fi
}

if ((json && !force)) && [[ -f $cache_file ]]; then
  age=$(( $(date +%s) - $(stat -c %Y "$cache_file" 2>/dev/null || echo 0) ))
  cached_stamp=$(cat "$cache_file.stamp" 2>/dev/null || printf '')
  if ((age >= 0 && age < 600)) && [[ $cached_stamp == "$(pacman_stamp)" ]]; then
    cat "$cache_file"
    exit 0
  fi
fi

mkdir -p "$cache_dir"
compute
