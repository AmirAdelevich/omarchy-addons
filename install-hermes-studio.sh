#!/usr/bin/env bash
# Hermes Agent → все модели Unsloth Studio (OpenAI-совместимый /v1).
#
# Установка заводит в Studio API-ключ, прописывает в Hermes провайдера `studio`,
# заводит алиас на КАЖДУЮ модель, которую отдаёт Studio, и ставит таймер, который
# пересканирует список каждые 10 минут: скачал новую модель — алиас появился сам.
#
#   bash install-hermes-studio.sh            поставить/донастроить и проверить
#   bash install-hermes-studio.sh --sync     тихо обновить список (таймер)
#   bash install-hermes-studio.sh --status   модели, алиасы, таймер, связь
#   bash install-hermes-studio.sh --remove   убрать провайдера, алиасы и таймер
set -euo pipefail

PORT=${STUDIO_PORT:-8888}
BASE="http://127.0.0.1:$PORT"
HERMES_HOME=${HERMES_HOME:-$HOME/.hermes}
ENV_FILE="$HERMES_HOME/.env"
AUTH_DIR="$HOME/.unsloth/studio/auth"
AUTH_DB="$AUTH_DIR/auth.db"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons"
STATE_FILE="$STATE_DIR/hermes-studio.aliases"
SIG_FILE="$STATE_DIR/hermes-studio.sig"
LAST_FILE="$STATE_DIR/hermes-studio.last-model"
AUTO_FILE="$STATE_DIR/hermes-studio.auto-switch"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
KEY_NAME=omarchy-addons
PROVIDER=studio
MIN_CTX=64000
DEFAULT_CTX=65536
TOKEN=""
STUDIO_KEY=""
MODEL_ID=""
CTX=0

say() { printf '%s\n' "$*"; }
die() { printf '!! %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'TXT'
Hermes + все локальные модели Unsloth Studio.

  (без аргументов)   настроить и проверить; завести алиасы на все модели
  --sync             тихо обновить алиасы под текущий список моделей (таймер)
  --status           модели, алиасы, таймер и живая проверка связи
  --remove           убрать провайдера, алиасы, ключ и таймер
  --help             эта подсказка

Studio должна быть запущена. Модели Hermes видит через /v1/models, поэтому
достаточно, чтобы Studio отдавала их список; загружена должна быть только та,
которую реально спрашивают. Контекст каждой модели — не меньше 64000 токенов,
иначе Hermes отказывается работать.
TXT
}

command -v hermes >/dev/null 2>&1 || die 'Hermes не найден в PATH'

http() { # method path [json] [token]
  local method=$1 path=$2 body=${3:-} token=${4:-}
  local -a args=(-sS -m 30 -X "$method" "${BASE}${path}")
  [[ -n $token ]] && args+=(-H "Authorization: Bearer ${token}")
  if [[ -n $body ]]; then
    args+=(-H 'Content-Type: application/json' --data "$body")
  fi
  curl "${args[@]}"
}

json_field() { # field < json
  python3 -c 'import json,sys
d=json.load(sys.stdin)
for k in sys.argv[1].split("."):
    d=d.get(k) if isinstance(d, dict) else None
    if d is None: break
print("" if d is None else d)' "$1"
}

auth_db_has_hash() {
  [[ -f $AUTH_DB ]] && python3 - "$AUTH_DB" <<'PY'
import sqlite3, sys
db = sys.argv[1]
try:
    conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    row = conn.execute("select 1 from app_secrets where key='desktop_secret_hash'").fetchone()
except Exception:
    row = None
raise SystemExit(0 if row else 1)
PY
}

restore_desktop_hash() {
  [[ -f $AUTH_DB ]] || return 1
  python3 - "$AUTH_DB" "$AUTH_DIR/.desktop_secret" <<'PY'
import datetime, hashlib, sqlite3, sys
db, secret_path = sys.argv[1], sys.argv[2]
secret = open(secret_path).read().strip()
conn = sqlite3.connect(db)
row = conn.execute("select value from app_secrets where key='api_key_pbkdf2_salt'").fetchone()
if not row:
    raise SystemExit("нет соли api_key_pbkdf2_salt")
salt = bytes.fromhex(row[0])
digest = hashlib.pbkdf2_hmac("sha256", secret.encode(), salt, 100_000).hex()
conn.execute("insert or replace into app_secrets(key,value) values('desktop_secret_hash',?)", (digest,))
conn.execute("insert or replace into app_secrets(key,value) values('desktop_secret_created_at',?)",
             (datetime.datetime.now(datetime.timezone.utc).isoformat(),))
conn.commit()
PY
}

login() {
  [[ -f $AUTH_DIR/.desktop_secret ]] || return 1
  local secret body
  secret=$(cat "$AUTH_DIR/.desktop_secret")
  body=$(http POST /api/auth/desktop-login "{\"secret\":\"$secret\"}") || return 1
  TOKEN=$(printf '%s' "$body" | json_field access_token)
  if [[ -z $TOKEN ]]; then
    # После обновления Studio теряет desktop_secret_hash и отвечает 401.
    auth_db_has_hash || restore_desktop_hash || return 1
    body=$(http POST /api/auth/desktop-login "{\"secret\":\"$secret\"}") || return 1
    TOKEN=$(printf '%s' "$body" | json_field access_token)
  fi
  [[ -n $TOKEN ]]
}

key_works() {
  local code
  code=$(curl -sS -m 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $1" "$BASE/v1/models" || true)
  [[ $code == 200 ]]
}

env_key() {
  [[ -f $ENV_FILE ]] || return 0
  sed -n 's/^STUDIO_API_KEY=//p' "$ENV_FILE" | tail -n 1
}

write_env() {
  mkdir -p "$HERMES_HOME"
  touch "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  python3 - "$ENV_FILE" "$1" <<'PY'
import sys
path, key = sys.argv[1], sys.argv[2]
lines = open(path).read().splitlines()
out = [ln for ln in lines if not ln.startswith("STUDIO_API_KEY=")]
out.append(f"STUDIO_API_KEY={key}")
open(path, "w").write("\n".join(out) + "\n")
PY
}

# Studio по умолчанию отказывается грузить модель по запросу API («No model
# loaded»). Авто-переключение снимает это: Hermes просит любую модель из списка,
# Studio сама её поднимает.
enable_auto_switch() {
  local cur
  cur=$(http GET /api/settings/openai-auto-switch "" "$TOKEN" | json_field enabled)
  [[ $cur == True ]] && return 0
  http PUT /api/settings/openai-auto-switch '{"enabled":true}' "$TOKEN" >/dev/null || return 1
  mkdir -p "$STATE_DIR"; : > "$AUTO_FILE"
}

disable_auto_switch() {
  [[ -f $AUTO_FILE ]] || return 0
  http PUT /api/settings/openai-auto-switch '{"enabled":false}' "$TOKEN" >/dev/null || true
  rm -f "$AUTO_FILE"
}

ensure_key() {
  local existing body key
  existing=$(env_key)
  if [[ -n $existing ]] && key_works "$existing"; then
    STUDIO_KEY=$existing
    return 0
  fi
  body=$(http POST /api/auth/api-keys "{\"name\":\"$KEY_NAME\"}" "$TOKEN") || die 'Studio не выдала API-ключ'
  key=$(printf '%s' "$body" | json_field key)
  [[ -n $key ]] || die "Studio не выдала ключ: $(printf '%s' "$body" | head -c 200)"
  STUDIO_KEY=$key
  write_env "$key"
}

load_state() {
  local status
  status=$(http GET /api/inference/status "" "$TOKEN") || return 1
  MODEL_ID=$(printf '%s' "$status" | python3 -c 'import json,sys
d=json.load(sys.stdin)
loaded=d.get("loaded") or []
print(loaded[0] if loaded else "")')
  CTX=$(printf '%s' "$status" | json_field context_length)
  [[ -n ${CTX:-} ]] || CTX=0
}

model_signature() {
  local ids
  ids=$(curl -sS -m 10 -H "Authorization: Bearer $STUDIO_KEY" "$BASE/v1/models" | python3 -c 'import json,sys
d=json.load(sys.stdin)
print("|".join(sorted(m.get("id","") for m in (d.get("data") or []))))') || return 1
  # Контекст входит в подпись: перезагрузка модели с другой длиной окна
  # должна перезаписать providers.studio.models.*, иначе быстрый путь
  # «ничего не изменилось» оставит в конфиге старое 196k при живых 131k.
  printf '%s|%s|%s' "$ids" "$MODEL_ID" "${CTX:-0}" | md5sum | cut -d" " -f1
}

ping_model() {
  local body t0 t1
  ping_once() {
    local extra=$1
    t0=$(date +%s%N)
    body=$(curl -sS -m 180 -H "Authorization: Bearer $STUDIO_KEY" -H 'Content-Type: application/json' \
      -d "{\"model\":\"$MODEL_ID\",\"messages\":[{\"role\":\"user\",\"content\":\"Ответь одним словом: работает?\"}],\"max_tokens\":64,\"temperature\":0${extra}}" \
      "$BASE/v1/chat/completions" 2>/dev/null || true)
    t1=$(date +%s%N)
    PING_TEXT=$(printf '%s' "$body" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: print(""); raise SystemExit
m=(d.get("choices") or [{}])[0].get("message") or {}
print((m.get("content") or "").strip())')
    PING_MS=$(( (t1 - t0) / 1000000 ))
  }
  ping_once ',"chat_template_kwargs":{"enable_thinking":false}'
  [[ -n $PING_TEXT ]] || ping_once ''
}

# Имя алиаса из id модели: org отбрасываем, "-GGUF" и регистр — тоже, вариант
# кванта уходит в суффикс: repo:Q4_K_M -> repo-q4-k-m.
slug_for() {
  python3 - "$1" <<'PY'
import re, sys
raw = sys.argv[1]
base, _, variant = raw.partition(":")
def clean(s):
    s = s.split("/")[-1]
    s = re.sub(r"-GGUF$", "", s, flags=re.IGNORECASE)
    s = re.sub(r"[^0-9A-Za-z]+", "-", s).strip("-").lower()
    return s
out = clean(base)
if variant:
    v = clean(variant)
    if v:
        out = f"{out}-{v}"
print(out or "local")
PY
}

config_value() { # key — пусто, если не задано
  local out
  out=$(hermes config get "$1" 2>/dev/null || true)
  case $out in
    ""|"Config key not set:"*) return 0 ;;
  esac
  printf '%s' "$out"
}

# Пишем только реальные изменения: таймер не должен дёргать config.yaml каждые
# 10 минут, иначе Hermes перечитывает конфиг на ровном месте. Возвращает 0,
# когда значение изменено, и 1, когда уже такое.
set_if_changed() { # key value
  local key=$1 value=$2 current
  current=$(config_value "$key")
  [[ $current == "$value" ]] && return 1
  hermes config set "$key" "$value" >/dev/null
  return 0
}

managed_aliases() {
  [[ -f $STATE_FILE ]] && cat "$STATE_FILE" || true
}

sync_aliases() {
  local ids_json ids id slug cur added=() removed=() new_list="" ctx_for first_id=""
  ids_json=$(curl -sS -m 15 -H "Authorization: Bearer $STUDIO_KEY" "$BASE/v1/models") || return 1
  ids=$(printf '%s' "$ids_json" | python3 -c 'import json,sys
d=json.load(sys.stdin)
for m in d.get("data") or []:
    mid = m.get("id")
    if mid: print(mid)' 2>/dev/null) || return 1
  [[ -n $ids ]] || return 1

  set_if_changed "providers.$PROVIDER.base_url" "$BASE/v1" || true
  set_if_changed "providers.$PROVIDER.key_env" STUDIO_API_KEY || true

  while IFS= read -r id; do
    [[ -n $id ]] || continue
    [[ -n $first_id ]] || first_id=$id
    slug=$(slug_for "$id")
    cur=$(config_value "model_aliases.$slug.provider")
    if [[ -n $cur && $cur != "$PROVIDER" ]] && ! managed_aliases | grep -qx "$slug"; then
      continue  # чужой алиас с тем же именем не трогаем
    fi
    # Один llama-server — одно окно: реальный контекст загруженной модели
    # относится ко всем её id (базовый, Q4_K_M, Q5_K_M). Пока Studio ничего
    # не держит, уже записанный размер не занижаем — иначе синк каждые
    # 10 минут откатывал бы 196k обратно к 65536.
    ctx_for=$DEFAULT_CTX
    if [[ ${CTX:-0} -ge $MIN_CTX ]]; then
      ctx_for=$CTX
    else
      existing=$(config_value "providers.$PROVIDER.models.$id.context_length")
      if [[ ${existing:-0} -ge $MIN_CTX ]]; then ctx_for=$existing; fi
    fi
    set_if_changed "providers.$PROVIDER.models.$id.context_length" "$ctx_for" && added+=("$id")
    set_if_changed "model_aliases.$slug.model" "$id" && added+=("$slug")
    set_if_changed "model_aliases.$slug.provider" "$PROVIDER" && added+=("$slug")
    new_list+="$slug"$'\n'
  done <<< "$ids"

  # Стабильные shortcut-и на текущую загруженную модель. Если Studio сейчас
  # ничего не держит, оставляем последнюю известную: перезапуск Studio не должен
  # отбирать /model local.
  local alias_model=$MODEL_ID
  if [[ -z $alias_model && -f $LAST_FILE ]]; then
    alias_model=$(cat "$LAST_FILE")
  fi
  # Ничего не загружено и истории нет — берём первую модель из списка, чтобы
  # /model local и /model qwen4 существовали всегда.
  [[ -n $alias_model ]] || alias_model=$first_id
  if [[ -n $MODEL_ID ]]; then
    mkdir -p "$STATE_DIR"; printf '%s\n' "$MODEL_ID" > "$LAST_FILE"
  fi
  if [[ -n $alias_model ]]; then
    for slug in qwen4 local; do
      set_if_changed "model_aliases.$slug.model" "$alias_model" && added+=("$slug")
      set_if_changed "model_aliases.$slug.provider" "$PROVIDER" && added+=("$slug")
      new_list+="$slug"$'\n'
    done
  fi

  mkdir -p "$STATE_DIR"
  # Сносим алиасы, которых больше нет в списке Studio.
  if [[ -f $STATE_FILE ]]; then
    while IFS= read -r slug; do
      [[ -n $slug ]] || continue
      printf '%s' "$new_list" | grep -qx "$slug" && continue
      hermes config unset "model_aliases.$slug.provider" >/dev/null 2>&1 || true
      hermes config unset "model_aliases.$slug.model" >/dev/null 2>&1 || true
      removed+=("$slug")
    done < "$STATE_FILE"
  fi
  printf '%s' "$new_list" | sed '/^$/d' | sort -u > "$STATE_FILE"
  SYNC_ADDED=${#added[@]}
  SYNC_REMOVED=${#removed[@]}
  SYNC_REMOVED_LIST=${removed[*]:-}
  return 0
}

sync_timer_install() {
  mkdir -p "$UNIT_DIR"
  local script_path
  script_path=$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")
  cat > "$UNIT_DIR/hermes-studio-sync.service" <<UNIT
[Unit]
Description=Алиасы Hermes под модели Unsloth Studio

[Service]
Type=oneshot
ExecStart=/bin/bash $script_path --sync
UNIT
  cat > "$UNIT_DIR/hermes-studio-sync.timer" <<'UNIT'
[Unit]
Description=Периодическая сверка моделей Unsloth Studio с Hermes

[Timer]
OnStartupSec=2min
OnUnitActiveSec=10min
Persistent=true

[Install]
WantedBy=timers.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now hermes-studio-sync.timer >/dev/null 2>&1 || true
}

sync_timer_remove() {
  systemctl --user disable --now hermes-studio-sync.timer >/dev/null 2>&1 || true
  rm -f "$UNIT_DIR/hermes-studio-sync.timer" "$UNIT_DIR/hermes-studio-sync.service"
  systemctl --user daemon-reload >/dev/null 2>&1 || true
}

timer_state() {
  if systemctl --user is-active --quiet hermes-studio-sync.timer 2>/dev/null; then
    printf 'активен (каждые 10 минут)'
  elif [[ -f $UNIT_DIR/hermes-studio-sync.timer ]]; then
    printf 'выключен'
  else
    printf 'не установлен'
  fi
}

status() {
  say '== Studio'
  if ! curl -sS -m 5 -o /dev/null "$BASE/api/liveness" 2>/dev/null; then
    say "   не отвечает на $BASE — запусти Unsloth Studio"; return 1
  fi
  say "   запущена: $BASE"
  login || { say '   не удалось войти в API Studio'; return 1; }
  load_state || { say '   не удалось прочитать состояние'; return 1; }

  say '== Модели Studio'
  STUDIO_KEY=$(env_key)
  if [[ -z $STUDIO_KEY ]] || ! key_works "$STUDIO_KEY"; then
    say '   ключа нет или он не работает — запусти установку'; return 1
  fi
  local n=0
  while IFS= read -r id; do
    [[ -n $id ]] || continue
    n=$((n + 1))
    printf '   %s → /model %s\n' "$id" "$(slug_for "$id")"
  done < <(curl -sS -m 15 -H "Authorization: Bearer $STUDIO_KEY" "$BASE/v1/models" | python3 -c 'import json,sys
d=json.load(sys.stdin)
for m in d.get("data") or []:
    mid=m.get("id")
    if mid: print(mid)')
  (( n > 0 )) || say '   список пуст'

  say '== Hermes'
  say "   провайдер $PROVIDER: $(config_value "providers.$PROVIDER.base_url" | sed 's/^$/-/')"
  say "   алиасов studio: $(wc -l < "$STATE_FILE" 2>/dev/null || echo 0)"
  say "   таймер: $(timer_state)"
  if [[ -n $MODEL_ID ]]; then
    say "   загружена: $MODEL_ID, контекст $CTX"
    (( CTX >= MIN_CTX )) || say "   !! контекст меньше $MIN_CTX — Hermes откажется"
    say '== Проверка'
    ping_model
    if [[ -n $PING_TEXT ]]; then
      say "   ответ за $((PING_MS / 1000)),$(( (PING_MS % 1000) / 100 )) с: «$PING_TEXT»"
    else
      say '   запрос прошёл, но ответ пустой (все токены ушли в размышления)'
    fi
  else
    say '   модель не загружена — проверка ответа пропущена'
  fi
}

remove_all() {
  say '== Таймер'
  sync_timer_remove
  say '   снят'
  say '== Алиасы'
  local slug
  for slug in $(managed_aliases) qwen4 local; do
    [[ -n $slug ]] || continue
    hermes config unset "model_aliases.$slug.provider" >/dev/null 2>&1 || true
    hermes config unset "model_aliases.$slug.model" >/dev/null 2>&1 || true
  done
  rm -f "$STATE_FILE" "$SIG_FILE" "$LAST_FILE"
  login || true
  disable_auto_switch
  hermes config unset "providers.$PROVIDER.models" >/dev/null 2>&1 || true
  hermes config unset "providers.$PROVIDER.key_env" >/dev/null 2>&1 || true
  hermes config unset "providers.$PROVIDER.base_url" >/dev/null 2>&1 || true
  if [[ -f $ENV_FILE ]]; then
    python3 - "$ENV_FILE" <<'PY'
import sys
p = sys.argv[1]
lines = [ln for ln in open(p).read().splitlines() if not ln.startswith("STUDIO_API_KEY=")]
open(p, "w").write(("\n".join(lines) + "\n") if lines else "")
PY
  fi
  say '   провайдер, алиасы и ключ убраны; Studio и модели не тронуты'
}

do_sync() { # тихий режим таймера
  curl -sS -m 5 -o /dev/null "$BASE/api/liveness" 2>/dev/null || return 0
  login || return 0
  STUDIO_KEY=$(env_key)
  [[ -n $STUDIO_KEY ]] || return 0
  key_works "$STUDIO_KEY" || return 0
  load_state || return 0
  # Пока список моделей и загруженная модель те же, делать нечего: не дёргаем
  # hermes config (это ~20 запусков python) каждые десять минут.
  local sig
  sig=$(model_signature) || return 0
  if [[ -f $SIG_FILE && $(cat "$SIG_FILE") == "$sig" ]]; then
    return 0
  fi
  SYNC_ADDED=0
  sync_aliases || return 0
  printf '%s\n' "$sig" > "$SIG_FILE"
  if (( SYNC_ADDED > 0 )) || [[ -n ${SYNC_REMOVED_LIST:-} ]]; then
    say "$(date '+%F %T') алиасы studio: +${SYNC_ADDED}${SYNC_REMOVED_LIST:+ -$SYNC_REMOVED_LIST}"
  fi
}

case ${1:-} in
  --help|-h) usage; exit 0 ;;
  --status) status; exit $? ;;
  --sync) do_sync; exit 0 ;;
  --remove) remove_all; exit 0 ;;
  "") ;;
  *) printf 'Неизвестный параметр: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac

say '== Studio'
curl -sS -m 5 -o /dev/null "$BASE/api/liveness" 2>/dev/null || die "Studio не отвечает на $BASE — запусти её"
login || die 'не удалось войти в API Studio (нет .desktop_secret или он не совпадает)'
load_state || die 'не удалось прочитать состояние Studio'
say "   загружена: ${MODEL_ID:-(нет)}, контекст: ${CTX}"

say '== Ключ Studio'
ensure_key
enable_auto_switch && say '   авто-загрузка моделей по запросу включена' || say '   !! не удалось включить авто-загрузку моделей' 
say '   ключ готов и сохранён в Hermes'

say '== Модели и алиасы'
SYNC_ADDED=0
sync_aliases || die 'не удалось прочитать список моделей из Studio'
say "   моделей у Studio: $(curl -sS -m 10 -H "Authorization: Bearer $STUDIO_KEY" "$BASE/v1/models" | python3 -c 'import json,sys;print(len((json.load(sys.stdin).get("data") or [])))')"
say "   алиасов в Hermes: $(wc -l < "$STATE_FILE")"
say "   новые/обновлённые: ${SYNC_ADDED}"
mkdir -p "$STATE_DIR"
model_signature > "$SIG_FILE" 2>/dev/null || true

say '== Таймер'
sync_timer_install
say "   $(timer_state): новая модель подхватится сама в течение 10 минут"

say '== Проверка'
if [[ -n $MODEL_ID ]]; then
  if (( CTX < MIN_CTX )); then
    say "   !! контекст $CTX меньше $MIN_CTX — в Studio подними контекст до 64K+"
  fi
  ping_model
  if [[ -n $PING_TEXT ]]; then
    say "   ответ за $((PING_MS / 1000)),$(( (PING_MS % 1000) / 100 )) с: «$PING_TEXT»"
  else
    say '   запрос прошёл, но ответ пустой — проверь модель в Studio'
  fi
else
  say '   модель не загружена, проверка ответа пропущена'
fi
say 'Готово. В чате Hermes: /model local или имя модели из списка выше.'
