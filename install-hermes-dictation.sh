#!/usr/bin/env bash
# Диктовка Hermes — модели Whisper: скачивает выбранную модель распознавания,
# назначает её в stt.local.model, включает русский язык и прогревает веса,
# чтобы первая диктовка не ждала загрузку.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

hermes_home=${HERMES_HOME:-$HOME/.hermes}
config_file="$hermes_home/config.yaml"
hf_home=${HF_HOME:-$HOME/.cache/huggingface}

models=(tiny base small medium turbo large-v3)
declare -A sizes=(
  [tiny]='74 МБ'
  [base]='141 МБ'
  [small]='463 МБ'
  [medium]='1,46 ГБ'
  [turbo]='1,55 ГБ'
  [large-v3]='2,95 ГБ'
)
declare -A notes=(
  [tiny]='самая быстрая, для коротких заметок'
  [base]='быстрая, качество ниже среднего'
  [small]='компромисс скорости и качества'
  [medium]='точнее small, заметно медленнее на процессоре'
  [turbo]='почти как large-v3, вдвое легче и быстрее'
  [large-v3]='максимальное качество, самая тяжёлая'
)
# Репозиторий весов на Hugging Face для каждой модели: по нему считается
# каталог кэша, чтобы показать и удалить скачанное.
declare -A repos=(
  [tiny]='Systran/faster-whisper-tiny'
  [base]='Systran/faster-whisper-base'
  [small]='Systran/faster-whisper-small'
  [medium]='Systran/faster-whisper-medium'
  [turbo]='mobiuslabsgmbh/faster-whisper-large-v3-turbo'
  [large-v3]='Systran/faster-whisper-large-v3'
)
default_model=turbo

action=install
model=
dry_run=0
assume_yes=0

usage() {
  cat <<'EOF'
Использование:
  bash install-hermes-dictation.sh                    выбрать модель из списка
  bash install-hermes-dictation.sh --model turbo      поставить модель без вопросов
  bash install-hermes-dictation.sh --list             размеры и назначение моделей
  bash install-hermes-dictation.sh --status           что стоит сейчас
  bash install-hermes-dictation.sh --remove [--model <имя>] [--yes]
                                                      вернуть base и удалить веса
  bash install-hermes-dictation.sh --dry-run          показать план, ничего не меняя

Диктовка Hermes распознаёт речь локально (faster-whisper), аудио никуда не
уходит. Модель выбирается в stt.local.model, язык — в stt.language.
По умолчанию ставится turbo: качество почти как large-v3, а весит 1,55 ГБ
вместо 2,95 ГБ. Диктовка в приложении Hermes — кнопка микрофона в поле ввода.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

while (($#)); do
  case $1 in
    --model) model=${2:?не указана модель}; shift 2 ;;
    --list) action=list; shift ;;
    --status) action=status; shift ;;
    --remove) action=remove; shift ;;
    --yes|-y) assume_yes=1; shift ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Неизвестный параметр: $1" ;;
  esac
done

[[ $EUID != 0 ]] || die 'Запусти скрипт от обычного пользователя (без sudo).'
command -v hermes >/dev/null 2>&1 || die 'Нужен Hermes Agent: команда hermes не найдена.'
[[ -f $config_file ]] || die "Нет файла настроек Hermes: $config_file"

config_get() {
  local value
  value=$(hermes config get "$1" 2>/dev/null) || return 1
  value=${value%$'\n'}
  [[ -n $value && $value != null && $value != None ]] || return 1
  printf '%s' "$value"
}

cache_dir() {
  local repo=${repos[$1]}
  printf '%s/hub/models--%s' "$hf_home" "${repo/\//--}"
}

cache_size() {
  local dir
  dir=$(cache_dir "$1")
  [[ -d $dir ]] || return 1
  # -L: файлы весов лежат в общем кэше blobs и подключаются симлинками,
  # без -L du показывает размер самих ссылок.
  du -shL "$dir" 2>/dev/null | cut -f1
}

is_known_model() {
  local candidate
  for candidate in "${models[@]}"; do
    [[ $candidate == "$1" ]] && return 0
  done
  return 1
}

current_model() {
  config_get stt.local.model || printf 'base'
}

current_language() {
  config_get stt.language || printf ''
}

print_models() {
  local name mark
  mark=$(current_model)
  for name in "${models[@]}"; do
    printf '%s — %s — %s%s\n' "$name" "${sizes[$name]}" "${notes[$name]}" \
      "$([[ $name == "$mark" ]] && printf ' ← сейчас стоит')"
  done
  printf '\nКэш весов: %s/hub\n' "$hf_home"
}

print_status() {
  local model language weights
  model=$(current_model)
  language=$(current_language)
  printf 'Hermes: %s\n' "$(command -v hermes)"
  printf 'Настройки: %s\n' "$config_file"
  printf 'Модель диктовки: %s' "$model"
  if is_known_model "$model"; then
    printf ' (%s)\n' "${sizes[$model]}"
  else
    printf '\n'
  fi
  if weights=$(cache_size "$model"); then
    printf 'Веса: скачаны, %s в кэше\n' "$weights"
  else
    printf 'Веса: не скачаны, загрузятся при первой диктовке\n'
  fi
  printf 'Язык распознавания: %s\n' "${language:-не задан, Whisper определит сам}"
}

# Интерпретатор с faster-whisper: у Hermes он лежит в окружении, а не в
# системном python, поэтому ищем по каталогам установки.
find_python() {
  local candidate
  for candidate in \
    "$hermes_home"/tools/python-*/bin/python3 \
    "$hermes_home"/installs/*/environments/*/venv/bin/python \
    python3; do
    [[ -x $candidate ]] || continue
    "$candidate" -I -c 'import faster_whisper' >/dev/null 2>&1 && {
      printf '%s' "$candidate"
      return 0
    }
  done
  return 1
}

choose_model() {
  local answer index mark
  mark=$(current_model)
  # Вопросы и список идут в stderr: stdout — только выбранное имя модели,
  # его забирает вызывающий код.
  printf 'Модели диктовки Hermes:\n' >&2
  for index in "${!models[@]}"; do
    printf '  %d) %s — %s — %s%s\n' "$((index + 1))" "${models[index]}" \
      "${sizes[${models[index]}]}" "${notes[${models[index]}]}" \
      "$([[ ${models[index]} == "$mark" ]] && printf ' ← сейчас стоит')" >&2
  done
  printf '\nКакую поставить? [1-6, Enter — %s]: ' "$default_model" >&2
  read -r answer
  if [[ -z $answer ]]; then
    printf '%s' "$default_model"
    return 0
  fi
  if [[ $answer =~ ^[0-9]+$ ]] && ((answer >= 1 && answer <= ${#models[@]})); then
    index=$((answer - 1))
    printf '%s' "${models[index]}"
    return 0
  fi
  is_known_model "$answer" && { printf '%s' "$answer"; return 0; }
  die "Нет такой модели: $answer. Список: ${models[*]}"
}

warm_weights() {
  local python
  if ! python=$(find_python); then
    printf 'Не нашёл интерпретатор с faster-whisper: модель скачается при первой диктовке.\n' >&2
    return 0
  fi
  printf 'Скачиваю веса %s (%s) — это один раз, дальше берутся из кэша.\n' "$1" "${sizes[$1]}"
  if ! "$python" -I - "$1" <<'PY'
import sys
from faster_whisper import WhisperModel
WhisperModel(sys.argv[1], device="cpu", compute_type="int8")
PY
  then
    printf 'Загрузить веса не удалось: они скачаются при первой диктовке.\n' >&2
    return 0
  fi
  printf 'Веса на месте.\n'
}

backup_config() {
  local copy
  copy="$config_file.bak-$(date +%Y%m%d-%H%M%S)"
  cp -- "$config_file" "$copy"
  printf 'Копия настроек: %s\n' "$copy"
}

# Веса лежат в общем кэше Hugging Face (blobs), поэтому каталог модели
# удалять мало: место освобождает только удаление через scan_cache_dir.
delete_weights() {
  local python
  if python=$(find_python); then
    if "$python" -I - "${repos[$1]}" <<'PY'
import sys
from huggingface_hub import scan_cache_dir

repo_id = sys.argv[1]
info = scan_cache_dir()
revisions = [
    revision.commit_hash
    for entry in info.repos
    if entry.repo_id == repo_id
    for revision in entry.revisions
]
if not revisions:
    print(f'Весов {repo_id} в кэше нет.')
    raise SystemExit(0)
strategy = info.delete_revisions(*revisions)
print(f'Удалено {strategy.expected_freed_size_str}: {repo_id}')
strategy.execute()
PY
    then
      return 0
    fi
    printf 'Не удалось удалить веса через huggingface_hub, чищу каталог модели.\n' >&2
  fi
  rm -rf -- "$(cache_dir "$1")"
}

if [[ $action == list ]]; then
  print_models
  exit 0
fi

if [[ $action == status ]]; then
  print_status
  exit 0
fi

if [[ $action == remove ]]; then
  target=${model:-$(current_model)}
  if ! is_known_model "$target"; then
    printf 'Нет такой модели: %s. Список: %s\n' "$target" "${models[*]}" >&2
    exit 2
  fi
  if [[ $target == base ]]; then
    printf 'Удалять нечего: base — базовая модель Hermes, она остаётся всегда.\n' >&2
    exit 2
  fi
  weights=$(cache_size "$target" || true)
  active=$(current_model)
  if ((dry_run)); then
    printf 'Будет выполнено: удаление весов %s (%s)%s\n' "$target" "${weights:-нет в кэше}" \
      "$([[ $active == "$target" ]] && printf ', модель вернётся на base')"
    exit 0
  fi
  if ((!assume_yes)); then
    printf 'Удалить веса %s%s%s? [y/N]: ' "$target" "${weights:+ ($weights)}" \
      "$([[ $active == "$target" ]] && printf ', вернуть base')"
    read -r answer
    [[ ${answer,,} == y || ${answer,,} == да ]] || { echo 'Отменено.'; exit 1; }
  fi
  backup_config
  # Настройку трогаем, только если удаляем именно активную модель: иначе
  # диктовка продолжает работать на том, что выбрано сейчас.
  if [[ $active == "$target" ]]; then
    hermes config set stt.local.model base
  fi
  if [[ -n ${weights:-} ]]; then
    delete_weights "$target"
  else
    printf 'Весов %s в кэше не было.\n' "$target"
  fi
  if [[ $active == "$target" ]]; then
    printf 'Диктовка Hermes вернулась на модель base. Язык не менялся.\n'
  else
    printf 'Веса %s удалены. Диктовка осталась на модели %s.\n' "$target" "$active"
  fi
  exit 0
fi

target=${model:-}
if [[ -z $target ]]; then
  target=$(choose_model)
fi
is_known_model "$target" || die "Нет такой модели: $target. Список: ${models[*]}"

current=$(current_model)
language=$(current_language)
weights=$(cache_size "$target" || true)

if [[ $current == "$target" && -n $weights ]]; then
  printf 'Уже установлено: диктовка Hermes на модели %s (%s в кэше).\n' "$target" "$weights"
  printf 'Язык распознавания: %s\n' "${language:-не задан}"
  exit 0
fi

if ((dry_run)); then
  {
    printf 'Будет выполнено:\n'
    printf '  hermes config set stt.local.model %s\n' "$target"
    if [[ -z $language ]]; then
      printf '  hermes config set stt.language ru\n'
    fi
    printf '  загрузка весов %s (%s) в %s/hub\n' "$target" "${sizes[$target]}" "$hf_home"
    printf 'Текущая модель: %s, язык: %s\n' "$current" "${language:-не задан}"
  }
  exit 0
fi

backup_config
hermes config set stt.local.model "$target"
if [[ -z $language ]]; then
  hermes config set stt.language ru
  printf 'Язык распознавания: ru (был не задан).\n'
else
  printf 'Язык распознавания остаётся прежним: %s (меняется hermes config set stt.language <код>).\n' "$language"
fi

warm_weights "$target"

echo
echo "Готово: диктовка Hermes на модели $target (${sizes[$target]})."
echo 'Кнопка микрофона — в поле ввода чата Hermes; Alt+Space — диктовка Omarchy (Hex).'
echo 'Проверить состояние: bash install-hermes-dictation.sh --status'
