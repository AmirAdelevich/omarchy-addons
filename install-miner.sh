#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
miner_dir="${XDG_DATA_HOME:-$HOME/.local/share}/kryptex-miner"
apps_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

usage() {
  cat <<'EOF'
Использование:
  bash install-miner.sh            поставить SRBMiner и ярлыки
  bash install-miner.sh --remove   остановить майнер и удалить его файлы
EOF
}

if [[ ${1:-} == --remove ]]; then
  pkill -f 'SRBMiner-MULTI' >/dev/null 2>&1 || true
  rm -f -- "$apps_dir/kryptex-miner.desktop" "$apps_dir/kryptex-miner-stop.desktop"
  rm -rf -- "$miner_dir"
  echo 'Майнер остановлен, файлы и ярлыки удалены.'
  exit 0
fi

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
  usage
  exit 0
fi

if [[ $EUID == 0 || $(uname -m) != x86_64 ]]; then
  echo 'Запусти установку от обычного пользователя на Linux x86-64.' >&2
  exit 1
fi
command -v nvidia-smi >/dev/null || { echo 'Установи драйвер NVIDIA и nvidia-smi.' >&2; exit 1; }
sudo pacman -S --needed --noconfirm wget foot python </dev/null
mkdir -p "$miner_dir/SRBMiner-Multi-3-8-3" "$apps_dir"
install -m 755 "$repo_dir/miner/SRBMiner-Multi-3-8-3/SRBMiner-MULTI" "$miner_dir/SRBMiner-Multi-3-8-3/SRBMiner-MULTI"
install -m 755 "$repo_dir/miner/"*.sh "$miner_dir/"
install -m 644 "$repo_dir/miner/launch-background.py" "$miner_dir/"
cat > "$apps_dir/kryptex-miner.desktop" <<DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=Запустить майнер
Comment=SRBMiner для Kryptex, Pearl, лимит 160 Вт
Exec=/usr/bin/bash "$miner_dir/open-miner-console.sh" --restart
Path=$miner_dir
Icon=utilities-terminal
Terminal=false
StartupNotify=false
DESKTOP
cat > "$apps_dir/kryptex-miner-stop.desktop" <<DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=Остановить майнер
Comment=Остановить SRBMiner для Kryptex
Exec=/usr/bin/bash "$miner_dir/open-stop-console.sh"
Path=$miner_dir
Icon=process-stop
Terminal=false
StartupNotify=false
DESKTOP
echo 'Майнер установлен. В меню доступны «Запустить майнер» и «Остановить майнер».'
