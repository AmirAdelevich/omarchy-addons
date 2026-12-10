#!/usr/bin/env bash
# Торги Федресурса (torgi): ставит приложение из GitHub — исходники клонируются
# в кэш аддонов, собираются установщиком самого приложения и кладутся в ~/.local.
# Сборка идёт под обычным пользователем, root нужен только на системные пакеты.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
cache_home=${XDG_CACHE_HOME:-$HOME/.cache}
state_home=${XDG_STATE_HOME:-$HOME/.local/state}
bin_dir=$HOME/.local/bin
slug=torgi
binary=$bin_dir/$slug
desktop=$data_home/applications/$slug.desktop
icon=$data_home/icons/hicolor/scalable/apps/$slug.svg
# Скрипты выгрузки и отчётов установщик приложения кладёт внутрь каталога
# данных (~/.local/share/torgi/scripts), рядом с прогонами. Поэтому при
# удалении снимаем только их, а прогоны, настройки и выгрузки не трогаем.
scripts_dir=$data_home/torgi/scripts
data_dir=$data_home/torgi
license_dir=$data_home/licenses/torgi
src_dir=$cache_home/omarchy-addons/torgi-src
marker=$state_home/omarchy-addons/torgi.commit
remote=https://github.com/AmirAdelevich/torgi.git

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Использование:
  bash torgi/install.sh           поставить или обновить приложение из GitHub
  bash torgi/install.sh --status  что стоит, каких программ не хватает
  bash torgi/install.sh --remove  убрать приложение, данные прогонов остаются
  bash torgi/install.sh --purge   убрать приложение вместе с данными прогонов

Что делает:
  • клонирует AmirAdelevich/torgi в кэш аддонов (нужен доступ к репозиторию:
    через gh, если он авторизован, иначе по сохранённым git-учётным данным);
  • доставляет make-зависимости: base-devel, cmake, qt6-base, qt6-declarative,
    а из программ — python3, pdftotext (poppler) и unzip;
  • собирает и ставит приложение в ~/.local: бинарник, ярлык в меню, иконку
    и скрипты выгрузки/отчётов;
  • повторный запуск обновляет исходники до последнего коммита и пересобирает
    только изменившееся.

Данные прогонов лежат в ~/.local/share/torgi и при --remove не удаляются.
EOF
}

refresh_menus() {
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$data_home/applications" >/dev/null 2>&1 || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$data_home/icons/hicolor" >/dev/null 2>&1 || true
  fi
}

installed_commit() {
  [[ -f $marker ]] || return 1
  head -n1 -- "$marker"
}

source_commit() {
  git -C "$src_dir" rev-parse --short HEAD 2>/dev/null
}

have_source() { [[ -d $src_dir/.git ]]; }

# Доступ к приватному репозиторию: gh отдаёт свой токен git-у, поэтому клон
# работает без второго входа. Без gh пробуем обычный git — он подойдёт, когда
# репозиторий публичный или учётные данные уже сохранены.
sync_source() {
  local depth=(--depth 1)
  if have_source; then
    say "Обновляю исходники в $src_dir"
    git -C "$src_dir" fetch --depth 1 origin master >/dev/null 2>&1 ||
      die "Не удалось получить обновления из $remote. Проверь доступ к репозиторию."
    git -C "$src_dir" checkout -q -B master FETCH_HEAD
    return 0
  fi

  mkdir -p -- "$(dirname -- "$src_dir")"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    say "Клонирую $remote через gh"
    gh repo clone AmirAdelevich/torgi "$src_dir" -- "${depth[@]}" >/dev/null
  else
    say "Клонирую $remote"
    git clone "${depth[@]}" --branch master "$remote" "$src_dir" >/dev/null 2>&1 ||
      die "Репозиторий приватный: войди в GitHub (пункт меню 39 «GitHub: вход и SSH-ключ») и повтори."
  fi
}

available() { command -v "$1" >/dev/null 2>&1; }

# Системные пакеты ставятся только при их отсутствии: у Omarchy Qt 6 и
# компилятор обычно уже есть, и лишний sudo на каждом запуске не нужен.
ensure_packages() {
  local need=() p
  for p in base-devel cmake qt6-base qt6-declarative python poppler unzip git; do
    pacman -Q "$p" >/dev/null 2>&1 || need+=("$p")
  done
  (( ${#need[@]} )) || return 0
  say "Ставлю пакеты: ${need[*]}"
  sudo pacman -S --needed --noconfirm "${need[@]}" </dev/null
}

write_marker() {
  mkdir -p -- "$(dirname -- "$marker")"
  printf '%s\n' "$1" >"$marker"
}

install_torgi() {
  ensure_packages
  sync_source

  local commit
  commit=$(source_commit)
  [[ -n $commit ]] || die "Исходники не найдены в $src_dir"

  if [[ -x $binary && -f $desktop && $(installed_commit || true) == "$commit" ]]; then
    say "Торги Федресурса уже установлены: $binary (коммит $commit)"
    return 0
  fi

  say "Собираю и ставлю torgi (коммит $commit)"
  (
    cd -- "$src_dir"
    bash package/install.sh --user --no-deps --jobs "$(nproc 2>/dev/null || echo 2)"
  )

  [[ -x $binary ]] || die "Сборка прошла, но $binary не появился: смотри вывод выше"
  [[ -f $desktop ]] || die "Нет ярлыка $desktop: смотри вывод выше"
  write_marker "$commit"
  refresh_menus

  say "Торги Федресурса установлены: $binary (коммит $commit)"
  say "Ярлык — в меню приложений. Данные прогонов: $data_dir"
}

show_status() {
  local commit installed missing=() p
  commit=$(if have_source; then source_commit; else echo '—'; fi)
  installed=$(installed_commit || true)

  if [[ -x $binary ]]; then
    say "Приложение: $binary"
    say "Собрано из коммита: ${installed:-неизвестно}"
  else
    say "Приложение не установлено."
  fi
  say "Исходники в кэше: $(if have_source; then echo "$src_dir (коммит $commit)"; else echo 'нет'; fi)"
  for p in python3 pdftotext unzip; do
    available "$p" || missing+=("$p")
  done
  if (( ${#missing[@]} )); then
    say "Не хватает программ: ${missing[*]} — без них не будет разбора PDF и выгрузок."
  else
    say "Разбор ссылок, PDF-протоколы и выгрузки: всё на месте."
  fi
  if [[ -d $data_dir ]]; then
    say "Данные прогонов: $data_dir ($(du -sh "$data_dir" 2>/dev/null | cut -f1))"
  else
    say "Данных прогонов ещё нет: $data_dir"
  fi
}

remove_torgi() {
  local purge=${1:-} p removed=0
  for p in "$binary" "$desktop" "$icon" "$scripts_dir" "$license_dir"; do
    if [[ -e $p || -L $p ]]; then
      rm -rf -- "$p"
      removed=1
    fi
  done
  [[ -f $marker ]] && rm -f -- "$marker"
  refresh_menus

  if (( removed )); then
    say "Торги Федресурса удалены."
  else
    say "Торги Федресурса не установлены."
  fi
  if [[ $purge == --purge && -d $data_dir ]]; then
    rm -rf -- "$data_dir"
    say "Данные прогонов и настройки удалены: $data_dir"
  else
    say "Данные прогонов и настройки остались: $data_dir"
  fi
}

case ${1:-} in
  -h | --help) usage ;;
  --status) show_status ;;
  --remove) remove_torgi ;;
  --purge) remove_torgi --purge ;;
  '') install_torgi ;;
  *) usage >&2; die "Неизвестный аргумент: $1" ;;
esac
