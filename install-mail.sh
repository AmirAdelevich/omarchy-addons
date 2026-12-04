#!/usr/bin/env bash
# Мастер почтовых аккаунтов для himalaya: Яндекс, Gmail и свой IMAP.
# Пароль приложения спрашивается один раз и уходит в keyring (secret-tool),
# в конфиге остаётся только команда, которая его достаёт.
set -euo pipefail

config="${XDG_CONFIG_HOME:-$HOME/.config}/himalaya/config.toml"
service=himalaya

usage() {
  cat <<'EOF'
Использование:
  bash install-mail.sh            добавить аккаунт (мастер задаст вопросы)
  bash install-mail.sh status     список аккаунтов и проверка входа
  bash install-mail.sh list       только список аккаунтов
  bash install-mail.sh remove <имя>

Провайдеры: Яндекс, Gmail или свой IMAP/SMTP.
Пароль приложения хранится в keyring, в конфиге его нет.

Яндекс: настройки почты → «Почтовые программы» → разрешить доступ по IMAP;
  пароль для программы — id.yandex.ru → Безопасность → Пароли приложений → Почта.
Gmail: включи двухэтапную проверку, затем myaccount.google.com/apppasswords
  и создай пароль приложения (16 знаков) для «Почта».
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

need_himalaya() {
  command -v himalaya >/dev/null 2>&1 && return 0
  printf 'Ставлю himalaya…\n'
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg add himalaya
  else
    sudo pacman -S --needed --noconfirm himalaya
  fi
}

need_keyring() {
  command -v secret-tool >/dev/null 2>&1 ||
    die 'Нужен secret-tool (пакет libsecret): он хранит пароль приложения.'
}

# Правка конфига: add/remove аккаунта. Пишем через python, чтобы TOML остался
# валидным, а структура himalaya 2.x — с вложенными таблицами imap/smtp.
config_edit() {
  MAIL_CONFIG="$config" python3 - "$@" <<'PY'
import json
import os
import pathlib
import sys
import tomllib

mode, name = sys.argv[1], sys.argv[2]
imap = sys.argv[3] if len(sys.argv) > 3 else ""
smtp = sys.argv[4] if len(sys.argv) > 4 else ""
address = sys.argv[5] if len(sys.argv) > 5 else ""

path = pathlib.Path(os.environ["MAIL_CONFIG"])
data = tomllib.loads(path.read_text()) if path.exists() else {}
accounts = data.setdefault("accounts", {})

if mode == "add":
    others = [key for key in accounts if key != name]
    first = not any(accounts[key].get("default") for key in others)
    secret = f"secret-tool lookup service {os.environ.get('MAIL_SERVICE', 'himalaya')} account {name}"
    accounts[name] = {
        "default": first,
        "email": address,
        "imap": {"server": imap, "sasl": {"plain": {
            "username": address, "password": {"command": secret}}}},
        "smtp": {"server": smtp, "sasl": {"plain": {
            "username": address, "password": {"command": secret}}}},
    }
elif mode == "remove":
    accounts.pop(name, None)
else:
    sys.exit(2)


def fmt(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    return json.dumps(str(value), ensure_ascii=False)


lines = []


def walk(prefix, table):
    scalars = {k: v for k, v in table.items() if not isinstance(v, dict)}
    nested = {k: v for k, v in table.items() if isinstance(v, dict)}
    if prefix:
        lines.append(f"[{prefix}]")
    for key, value in scalars.items():
        lines.append(f"{key} = {fmt(value)}")
    if scalars:
        lines.append("")
    for key, value in nested.items():
        walk(f"{prefix}.{key}" if prefix else key, value)


for key, value in data.items():
    if isinstance(value, dict):
        walk(key, value)
    else:
        lines.append(f"{key} = {fmt(value)}")

path.parent.mkdir(parents=True, exist_ok=True)
path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
print(f"Конфиг: {path}")
PY
}

accounts() {
  [[ -f $config ]] || return 0
  MAIL_CONFIG="$config" python3 - <<'PY'
import os
import pathlib
import tomllib

path = pathlib.Path(os.environ["MAIL_CONFIG"])
data = tomllib.loads(path.read_text()) if path.exists() else {}
for name, account in data.get("accounts", {}).items():
    mark = "yes" if account.get("default") else "no"
    print(f"{name}\t{account.get('email', '—')}\t{mark}")
PY
}

list_accounts() {
  local rows
  rows=$(accounts)
  if [[ -z $rows ]]; then
    printf 'Аккаунтов нет. Добавить: bash install-mail.sh\n'
    return 0
  fi
  printf '%-12s %s\n' "АККАУНТ" "АДРЕС"
  printf '%s\n' "$rows" | while IFS=$'\t' read -r name address is_default; do
    [[ $is_default == yes ]] && address="$address (по умолчанию)"
    printf '%-12s %s\n' "$name" "$address"
  done
}

status() {
  need_keyring
  local rows
  rows=$(accounts)
  if [[ -z $rows ]]; then
    printf 'Почта ещё не настроена. Добавить: bash install-mail.sh\n'
    return 1
  fi
  printf '%s\n' "$rows" | while IFS=$'\t' read -r name address _is_default; do
    local secret
    secret=$(secret-tool lookup service "$service" account "$name" 2>/dev/null || true)
    if [[ -z $secret ]]; then
      printf '%-12s пароль не найден в keyring\n' "$name"
      continue
    fi
    if command -v himalaya >/dev/null 2>&1; then
      if timeout 25 himalaya --account "$name" folder list >/dev/null 2>&1; then
        printf '%-12s вход по IMAP работает (%s)\n' "$name" "$address"
      else
        printf '%-12s IMAP не пускает: проверь пароль приложения и доступ по IMAP (%s)\n' "$name" "$address"
      fi
    else
      printf '%-12s пароль есть, himalaya не установлен\n' "$name"
    fi
  done
}

read_provider() {
  printf '\nПровайдер:\n  1) Яндекс\n  2) Gmail\n  3) Свой IMAP/SMTP\n'
  local choice
  read -r -p 'Номер [1]: ' choice
  case ${choice:-1} in
    1) provider=yandex; imap_server=imaps://imap.yandex.ru:993; smtp_server=smtps://smtp.yandex.ru:465; default_name=yandex ;;
    2) provider=gmail; imap_server=imaps://imap.gmail.com:993; smtp_server=smtps://smtp.gmail.com:465; default_name=gmail ;;
    3)
      provider=custom
      read -r -p 'IMAP-сервер (например imaps://imap.example.com:993): ' imap_server
      read -r -p 'SMTP-сервер (например smtps://smtp.example.com:465): ' smtp_server
      default_name=custom
      ;;
    *) die 'Нет такого варианта.' ;;
  esac
}

add_account() {
  need_himalaya
  need_keyring

  read_provider
  local address name password account_name_exists
  read -r -p 'Адрес почты: ' address
  [[ $address =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] || die 'Это не похоже на адрес почты.'
  read -r -p "Имя аккаунта [$default_name]: " name
  name=${name:-$default_name}
  [[ $name =~ ^[a-z0-9_-]+$ ]] || die 'Имя аккаунта: строчные латинские буквы, цифры, - и _'

  account_name_exists=$(accounts | awk -F'\t' -v n="$name" '$1 == n { print "yes" }')
  if [[ -n $account_name_exists ]]; then
    local answer
    read -r -p "Аккаунт «$name» уже есть. Перезаписать? [y/N]: " answer
    [[ ${answer,,} == y ]] || { printf 'Отменено.\n'; exit 0; }
  fi

  case $provider in
    yandex) printf '\nЯндекс: включи в настройках почты «Почтовые программы → Разрешить доступ к почтовой программе»,\nа пароль возьми на id.yandex.ru → Безопасность → Пароли приложений → Почта.\n' ;;
    gmail) printf '\nGmail: нужна двухэтапная проверка, затем myaccount.google.com/apppasswords →\n«Пароль приложения» для Почты (16 знаков, без пробелов).\n' ;;
    custom) printf '\nСвой сервер: подойдёт обычный пароль или пароль приложения, если он есть.\n' ;;
  esac

  read -r -s -p 'Пароль приложения (ввод не видно): ' password
  printf '\n'
  [[ -n $password ]] || die 'Пустой пароль.'

  printf '%s' "$password" | secret-tool store --label="himalaya $name" service "$service" account "$name"
  printf 'Пароль сохранён в keyring под именем «%s».\n' "$name"

  config_edit add "$name" "$imap_server" "$smtp_server" "$address"

  printf '\nПроверяю вход…\n'
  if timeout 30 himalaya --account "$name" folder list >/dev/null 2>&1; then
    printf 'Готово: %s подключён. Папки читаются.\n' "$address"
    printf 'Проверить позже: bash install-mail.sh status\n'
  else
    printf 'Аккаунт записан, но IMAP не ответил. Частые причины:\n' >&2
    printf '  • в Яндексе не включён доступ по IMAP или взят обычный пароль вместо пароля приложения;\n' >&2
    printf '  • в Gmail нет двухэтапной проверки или пароль приложения скопирован с пробелами.\n' >&2
    printf 'Поправить пароль: повтори запуск мастера для аккаунта «%s».\n' "$name" >&2
    return 1
  fi
}

remove_account() {
  local name=${1:-}
  [[ -n $name ]] || die 'Укажи имя: bash install-mail.sh remove yandex'
  config_edit remove "$name"
  secret-tool clear service "$service" account "$name" 2>/dev/null || true
  printf 'Аккаунт «%s» удалён из конфига и keyring.\n' "$name"
}

case "${1:-}" in
  '') add_account ;;
  add) add_account ;;
  status) status ;;
  list) list_accounts ;;
  remove) shift; remove_account "${1:-}" ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
