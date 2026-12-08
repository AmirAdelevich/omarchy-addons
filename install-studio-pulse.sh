#!/usr/bin/env bash
# Studio Pulse — виджет бара со состоянием Unsloth Studio: занятый контекст,
# скорость генерации, prefill, TTFT, GPU и переключение моделей.
#
# Виджет лежит в этом же репозитории (studio-pulse/) и копируется в
# ~/.config/omarchy/plugins: отдельного репозитория у него нет, поэтому
# обновление аддона (пункт 113) обновляет и его файлы.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
id=io.github.amiradelevich.studio-pulse
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
plugins="$config_home/omarchy/plugins"
shell_json="$config_home/omarchy/shell.json"
dst="$plugins/$id"
src="$repo/studio-pulse"
hermes_env="${HERMES_HOME:-$HOME/.hermes}/.env"

usage() {
  cat <<'EOF'
Использование:
  bash install-studio-pulse.sh            поставить виджет и вывести на панель
  bash install-studio-pulse.sh --remove   убрать с панели и удалить файлы
  bash install-studio-pulse.sh --status   показать состояние

Виджет показывает в баре кольцо занятого контекста, скорость токенов и
процент, а по клику — карточку: контекст, скорость, prefill, TTFT, MTP,
GPU, список моделей Studio и кнопки загрузки/выгрузки.

Нужен ключ Studio API: его создаёт пункт 122 «Hermes: все модели Unsloth
Studio».
EOF
}

bar_has_widget() {
  [[ -f $shell_json ]] && grep -q "\"$id\"" "$shell_json"
}

status() {
  if [[ -d $dst ]]; then
    printf 'Виджет: установлен (%s)\n' "$dst"
    if bar_has_widget; then
      printf 'Панель: выведен\n'
    else
      printf 'Панель: не выведен — bash %s\n' "$0"
    fi
  else
    printf 'Виджет: не установлен\n'
  fi
  if [[ -f $hermes_env ]] && grep -q '^STUDIO_API_KEY=' "$hermes_env"; then
    printf 'Ключ Studio API: есть в %s\n' "$hermes_env"
  else
    printf 'Ключ Studio API: нет — нужен пункт 122\n'
  fi
}

install() {
  command -v python3 >/dev/null || { printf 'Требуется python3\n' >&2; exit 1; }
  [[ -f $src/manifest.json ]] || { printf 'Нет исходников виджета: %s\n' "$src" >&2; exit 1; }

  mkdir -p "$plugins"
  if [[ -d $dst ]]; then
    rm -rf -- "$dst"
    printf 'Обновляю файлы виджета\n'
  else
    printf 'Ставлю виджет\n'
  fi
  cp -r -- "$src" "$dst"
  chmod +x "$dst"/*.py
  rm -rf -- "$dst/__pycache__"

  if bar_has_widget; then
    printf 'Панель: виджет уже выведен\n'
  else
    omarchy bar put "$id" --section right
    printf 'Панель: виджет выведен справа\n'
  fi

  if [[ -f $hermes_env ]] && grep -q '^STUDIO_API_KEY=' "$hermes_env"; then
    printf 'Ключ Studio API: есть\n'
  else
    printf 'Ключ Studio API не найден — запусти пункт 122, иначе виджет будет пустым\n'
  fi

  printf '\nГотово. Левый клик — карточка, правый — вид, средний — открыть Studio.\n'
}

remove() {
  if bar_has_widget; then
    omarchy bar remove "$id" || true
    printf 'Панель: виджет убран\n'
  fi
  if [[ -d $dst ]]; then
    rm -rf -- "$dst"
    printf 'Файлы виджета удалены\n'
  else
    printf 'Виджет и так не установлен\n'
  fi
}

case ${1:-} in
  ""|--install) install ;;
  --remove) remove ;;
  --status) status ;;
  -h|--help) usage ;;
  *) usage; exit 2 ;;
esac
