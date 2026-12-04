#!/usr/bin/env bash
# GitHub на этой машине: gh, SSH-ключ для git, вход в аккаунт и подпись
# коммитов. Повторный запуск ничего не ломает: что уже настроено, то
# пропускается, и пароля/браузера не требуется.
set -euo pipefail

key="$HOME/.ssh/id_ed25519"
pub="$key.pub"
host=github.com

usage() {
  cat <<'EOF'
Использование:
  bash install-github.sh            настроить GitHub (gh, ключ, вход, git)
  bash install-github.sh status     что уже готово — без запросов и браузера

Что делает настройка:
  1. ставит github-cli, если его нет;
  2. создаёт SSH-ключ ~/.ssh/id_ed25519, если ключа нет;
  3. входит в GitHub через gh auth login (код в браузере) и переключает git на
     ssh, если вход ещё не выполнен;
  4. добавляет ключ в аккаунт (потребует подтвердить расширение доступа
     admin:public_key — это откроет браузер ещё раз);
  5. ставит имя и почту git из аккаунта GitHub, если они не заданы;
  6. проверяет вход по SSH и печатает, под каким аккаунтом всё работает.

Пароль нигде не сохраняется: gh держит токен в keyring, git ходит по ключу.
EOF
}

die() { printf '%s\n' "$*" >&2; exit 1; }

has_gh() { command -v gh >/dev/null 2>&1; }
logged_in() { has_gh && gh auth status >/dev/null 2>&1; }
identity_set() { [[ -n $(git config --global user.name 2>/dev/null || true) ]] && [[ -n $(git config --global user.email 2>/dev/null || true) ]]; }

ssh_out() {
  ssh -T -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new "git@$host" 2>&1 || true
}
ssh_ready() { [[ $(ssh_out) == *"successfully authenticated"* ]]; }
ssh_login() { ssh_out | sed -n 's/^Hi \([^!]*\)!.*/\1/p' | head -1; }
has_scope() { gh auth status 2>&1 | grep -q "'admin:public_key'"; }
has_notifications() { gh auth status 2>&1 | grep -q "'notifications'"; }

known_host() { ssh-keygen -F "$host" >/dev/null 2>&1; }

status() {
  local failed=0
  if has_gh; then
    printf 'gh: %s\n' "$(gh --version | head -1)"
  else
    printf 'gh: не установлен (github-cli)\n'
    failed=1
  fi
  if logged_in; then
    printf 'вход: %s\n' "$(gh auth status 2>&1 | sed -n 's/.*account \([^ ]*\).*/\1/p' | head -1)"
  else
    printf 'вход: не выполнен — gh auth login\n'
    failed=1
  fi
  if [[ -f $pub ]]; then
    printf 'ключ: %s\n' "$pub"
  else
    printf 'ключ: %s отсутствует\n' "$pub"
    failed=1
  fi
  if ssh_ready; then
    printf 'git по ssh: работает как %s\n' "$(ssh_login)"
  else
    printf 'git по ssh: не проверен или ключ не добавлен в аккаунт\n'
    failed=1
  fi
  if has_gh && logged_in && has_notifications; then
    printf 'уведомления: доступ есть (для панели GitHub)\n'
  elif has_gh && logged_in; then
    printf 'уведомления: доступа нет — gh auth refresh -h github.com -s notifications\n'
  fi
  if identity_set; then
    printf 'git: %s <%s>\n' "$(git config --global user.name)" "$(git config --global user.email)"
  else
    printf 'git: имя и почта не заданы\n'
    failed=1
  fi
  return $failed
}

install_all() {
  if ! has_gh; then
    printf 'Ставлю github-cli…\n'
    if command -v omarchy >/dev/null 2>&1; then
      omarchy pkg add github-cli
    else
      sudo pacman -S --needed --noconfirm github-cli
    fi
  fi

  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  if [[ ! -f $pub ]]; then
    printf 'Создаю SSH-ключ %s…\n' "$key"
    ssh-keygen -t ed25519 -N '' -C "$(id -un)@$(hostname -s)" -f "$key" >/dev/null
  fi

  if ! known_host; then
    ssh-keyscan -t ed25519 "$host" >> "$HOME/.ssh/known_hosts" 2>/dev/null || true
    printf 'Ключ хоста %s добавлен в known_hosts.\n' "$host"
  fi

  if ! logged_in; then
    printf 'Вхожу в GitHub: сейчас покажут код, подтверди его в браузере.\n'
    gh auth login --hostname "$host" --git-protocol ssh --web
  fi
  gh config set git_protocol ssh >/dev/null

  if ! ssh_ready; then
    if ! has_scope; then
      printf 'Нужен доступ admin:public_key, чтобы добавить ключ в аккаунт.\n'
      gh auth refresh --hostname "$host" --scopes admin:public_key --web
    fi
    printf 'Добавляю ключ в аккаунт как «%s»…\n' "$(hostname -s)"
    gh ssh-key add "$pub" --title "$(hostname -s)" ||
      printf 'Ключ уже был добавлен раньше — продолжаю.\n'
  fi

  # Уведомления нужны панели GitHub в баре (пункт 26): без scope notifications
  # её список уведомлений пустой, хотя остальное работает.
  if ! has_notifications; then
    printf 'Выдаю gh доступ к уведомлениям для панели GitHub — подтверди в браузере.\n'
    gh auth refresh --hostname "$host" --scopes notifications --web
  fi

  if ! identity_set; then
    local login id
    login=$(gh api user --jq .login)
    id=$(gh api user --jq .id)
    git config --global user.name "$login"
    git config --global user.email "$id+$login@users.noreply.github.com"
    printf 'git: подписываю коммиты как %s <%s>\n' "$login" "$id+$login@users.noreply.github.com"
  fi

  gh auth setup-git >/dev/null 2>&1 || true

  if ssh_ready; then
    printf '\nГотово: git по SSH ходит как %s, gh авторизован.\n' "$(ssh_login)"
    printf 'Проверить в любой момент: bash install-github.sh status\n'
  else
    printf '\nКлюч в аккаунт не попал: добавь его вручную на https://github.com/settings/keys\n' >&2
    printf 'Затем повтори запуск.\n' >&2
    return 1
  fi
}

case "${1:-}" in
  '') install_all ;;
  status) status ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
