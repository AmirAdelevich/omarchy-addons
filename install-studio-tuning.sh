#!/usr/bin/env bash
# Разгон Qwen4 в Unsloth Studio под конкретную видеокарту: контекст, KV,
# батч и MoE-кэш подбираются по объёму VRAM. Профиль для RTX 4070 Laptop
# (12 ГБ) измерен на этой машине, остальные — заведомо осторожные.
#
# Настройки пишутся в override модели Studio (тот же, что применяется при
# автозагрузке через /v1), поэтому переживают перезапуск Studio и не
# теряются при смене модели.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-addons"
marker="$state_dir/studio-tuning.profile"
base="${STUDIO_BASE:-http://127.0.0.1:8888}"
env_file="${HERMES_HOME:-$HOME/.hermes}/.env"

usage() {
  cat <<'EOF'
Использование:
  bash install-studio-tuning.sh            подобрать профиль под видеокарту и применить
  bash install-studio-tuning.sh --status   что подобрано и что стоит в Studio
  bash install-studio-tuning.sh --reset    снять разгон (профиль Studio по умолчанию)

Профили по объёму VRAM (контекст / KV / batch-ubatch / MoE-кэш):
  ≥ 16 ГБ  196608 / q8_0 / 8192-2048 / 4096 МБ   (не проверялся на этой машине)
  ≥ 11 ГБ  131072 / q8_0 / 4096-1024 / 3584 МБ   (RTX 4070 Laptop, измерен)
  < 11 ГБ   65536 / q8_0 / 2048-512  / 2048 МБ

Нужны запущенная Studio и ключ STUDIO_API_KEY (пункт 122).
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

api_key() {
  [[ -f $env_file ]] || return 1
  sed -n 's/^STUDIO_API_KEY=//p' "$env_file" | head -n 1
}

gpu_info() {
  command -v nvidia-smi >/dev/null || die 'Нет nvidia-smi: разгон рассчитан на NVIDIA'
  nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits | head -n 1
}

pick_profile() {
  local mib=$1
  if (( mib >= 16000 )); then
    PROFILE="16+"; CTX=196608; KV=q8_0; BATCH=8192; UBATCH=2048; MOE=4096
  elif (( mib >= 11000 )); then
    PROFILE="12"; CTX=131072; KV=q8_0; BATCH=4096; UBATCH=1024; MOE=3584
  else
    PROFILE="8"; CTX=65536; KV=q8_0; BATCH=2048; UBATCH=512; MOE=2048
  fi
}

require_studio() {
  curl -sS -m 3 -o /dev/null "$base/api/liveness" || die "Studio не отвечает на $base — запусти Unsloth Studio"
}

apply_profile() {
  local key=$1
  require_studio
  local ids
  ids=$(curl -sS -m 10 -H "Authorization: Bearer $key" "$base/v1/models" |
    python3 -c 'import json,sys
for m in (json.load(sys.stdin).get("data") or []):
    mid = m.get("id")
    if mid: print(mid)')
  [[ -n $ids ]] || die 'Studio не вернула список моделей'

  local id
  while IFS= read -r id; do
    [[ -n $id ]] || continue
    curl -sS -m 30 -X PUT -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
      -d "{\"model_id\":\"$id\",\"custom_context_length\":$CTX,\"kv_cache_dtype\":\"$KV\",\"speculative_type\":\"mtp\",\"spec_draft_n_max\":1,\"n_batch\":$BATCH,\"n_ubatch\":$UBATCH,\"llama_extra_args\":[\"--moe-cache-mib\",\"$MOE\"]}" \
      "$base/api/settings/openai-auto-switch/overrides" -o /dev/null -w "  $id -> %{http_code}\n"
  done <<< "$ids"

  local loaded
  loaded=$(curl -sS -m 10 -H "Authorization: Bearer $key" "$base/api/inference/status" |
    python3 -c 'import json,sys
d=json.load(sys.stdin); l=d.get("loaded") or []
print(l[0] if l else "")' 2>/dev/null || true)
  if [[ -n ${loaded:-} ]]; then
    printf 'Перезагружаю %s с новым окном\n' "$loaded"
    curl -sS -m 600 -X POST -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
      -d "{\"model_path\":\"$loaded\",\"use_saved_settings\":true,\"force_reload\":true,\"max_seq_length\":$CTX,\"cache_type_kv\":\"$KV\",\"n_batch\":$BATCH,\"n_ubatch\":$UBATCH}" \
      "$base/api/inference/load" | python3 -c 'import json,sys
d=json.load(sys.stdin)
print("  загружено:", d.get("status"), "ctx", d.get("context_length"))'
  fi
}

main() {
  local key line name mib
  key=$(api_key) || die "Нет STUDIO_API_KEY в $env_file — сначала пункт 122"
  IFS=, read -r name mib <<< "$(gpu_info)"
  name=$(printf '%s' "$name" | sed 's/^ *//;s/ *$//')
  mib=${mib// /}
  pick_profile "$mib"

  printf 'Видеокарта: %s, %s МиБ VRAM\n' "$name" "$mib"
  printf 'Профиль: %s — контекст %s, KV %s, batch %s/%s, MoE-кэш %s МБ\n' \
    "$PROFILE" "$CTX" "$KV" "$BATCH" "$UBATCH" "$MOE"
  apply_profile "$key"
  mkdir -p "$state_dir"
  printf '%s\t%s\t%s\n' "$PROFILE" "$mib" "$name" > "$marker"
  printf '\nГотово. Профиль сохранён в Studio для всех моделей; повторный запуск ничего не ломает.\n'
}

status() {
  if [[ -f $marker ]]; then
    IFS=$'\t' read -r profile mib name < "$marker"
    printf 'Подобрано: профиль %s для %s (%s МиБ)\n' "$profile" "$name" "$mib"
  else
    printf 'Профиль ещё не применялся\n'
  fi
  local key
  key=$(api_key) || { printf 'Нет ключа Studio API\n'; return 0; }
  curl -sS -m 5 -H "Authorization: Bearer $key" "$base/api/settings/openai-auto-switch/overrides" 2>/dev/null |
    python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: print("Studio не отвечает"); raise SystemExit
for mid, cfg in (d.get("overrides") or {}).items():
    print(" ", mid, "ctx", cfg.get("custom_context_length"), "kv", cfg.get("kv_cache_dtype"),
          "batch", cfg.get("n_batch"), cfg.get("n_ubatch"), "moe", " ".join(cfg.get("llama_extra_args") or []))' || true
}

reset() {
  local key id
  key=$(api_key) || die "Нет STUDIO_API_KEY"
  require_studio
  while IFS= read -r id; do
    [[ -n $id ]] || continue
    curl -sS -m 30 -X PUT -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
      -d "{\"model_id\":\"$id\"}" "$base/api/settings/openai-auto-switch/overrides" -o /dev/null -w "  $id сброшен: %{http_code}\n"
  done < <(curl -sS -m 10 -H "Authorization: Bearer $key" "$base/v1/models" |
    python3 -c 'import json,sys
for m in (json.load(sys.stdin).get("data") or []):
    if m.get("id"): print(m["id"])')
  rm -f "$marker"
  printf 'Разгон снят: Studio вернётся к своим настройкам по умолчанию.\n'
}

case ${1:-} in
  ""|--install) main ;;
  --status) status ;;
  --reset|--remove) reset ;;
  -h|--help) usage ;;
  *) usage; exit 2 ;;
esac
