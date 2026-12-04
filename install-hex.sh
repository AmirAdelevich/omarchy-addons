#!/usr/bin/env bash
# Hex — локальная диктовка: ставит Hex из репозитория Omarchy, русскую
# модель GigaAM v3, включает службу и назначает Hex бэкендом диктовки.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

model=gigaam_v3
language=ru
ui=
dry_run=0
action=install

usage() {
  cat <<'EOF'
Использование:
  bash install-hex.sh                    поставить Hex с русской моделью GigaAM v3
  bash install-hex.sh --model <id>       другая модель, например whisper_large_v3_turbo
  bash install-hex.sh --language <код>   язык распознавания (по умолчанию ru)
  bash install-hex.sh --ui ru            перевести интерфейс Hex на русский
  bash install-hex.sh --dry-run          показать команды, ничего не меняя
  bash install-hex.sh --remove           удалить Hex; настройки и модели останутся

GigaAM v3 понимает только русский (~274 МБ). Для нескольких языков возьми
whisper_large_v3_turbo (~886 МБ). Горячая клавиша диктовки Omarchy —
Alt+Space, остальные настройки — в окне Hex.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --model) model=${2:?не указана модель}; shift 2 ;;
    --language) language=${2:?не указан язык}; shift 2 ;;
    --ui) ui=${2:?не указан язык интерфейса}; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    --remove) action=remove; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Неизвестный параметр: $1" ;;
  esac
done

[[ $EUID != 0 ]] || die 'Запусти скрипт от обычного пользователя (без sudo).'
[[ $(uname -m) == x86_64 ]] || die 'Скрипт рассчитан на Omarchy x86-64.'
command -v omarchy >/dev/null 2>&1 || die 'Нужен Omarchy: команда omarchy не найдена.'

if [[ $action == remove ]]; then
  if ((dry_run)); then
    echo 'Будет выполнено: omarchy remove dictation hex'
    exit 0
  fi
  omarchy remove dictation hex
  echo 'Hex удалён. Настройки, история и модели остались в ~/.local/share/hex.'
  exit 0
fi

if ((dry_run)); then
  cat <<EOF
Будет выполнено:
  omarchy pkg add hex-bin
  hex quit
  hex model install $model --language $language
  hex model use $model --language $language
  systemctl --user enable hex.service
  hex start
  omarchy-dictation-use hex
  omarchy-restart-hyprctl
${ui:+  hex settings set ui_language $ui
}  уведомление о готовности
EOF
  exit 0
fi

echo 'Устанавливаю Hex (hex-bin из репозитория Omarchy).'
omarchy pkg add hex-bin
command -v hex >/dev/null 2>&1 || die 'Hex установился, но команда hex не найдена. Перезайди в сессию и запусти скрипт снова.'

# Гасим уже запущенный Hex: без него модель скачивается на месте, с прогрессом,
# и первым запуском выбирается русская, а не модель по языку системы.
hex quit >/dev/null 2>&1 || true

echo "Скачиваю модель $model (язык $language) и выбираю её."
hex model install "$model" --language "$language"
if ! hex model use "$model" --language "$language"; then
  echo "Не удалось сразу выбрать $model: возможно, загрузка идёт в фоне." >&2
  echo 'Проверь: hex model list' >&2
fi

systemctl --user enable hex.service
hex start

omarchy-dictation-use hex
omarchy-restart-hyprctl

if [[ -n $ui ]]; then
  hex settings set ui_language "$ui"
fi

omarchy-notification-send -t 10000 'Hex готов' "Диктовка: Alt+Space. Модель $model, язык $language."
echo
echo 'Готово. Удерживай Alt+Space и говори — текст появится там, где стоит курсор.'
echo "Модель: $model, язык: $language. Настройки и словарь — в окне Hex (hex start)."
