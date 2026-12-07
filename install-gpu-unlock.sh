#!/usr/bin/env bash
# Omarchy addon: разлочка тензорных ядер GeForce (Zagitta/gpu-unlock).
#
# NVIDIA продаёт GeForce с тензорными ядрами, урезанными вдвое на FP16/BF16/TF32
# с накоплением в FP32 — тот самый путь, которым считают обучение и inference без
# квантования. Тот же кремний в картах RTX A/Quadro работает на полной частоте.
# Модуль gpu_unlock снимает ограничитель до загрузки драйвера nvidia: прогоняет
# на карте её же подписанную прошивку и записывает селекторы скорости
# (SS0=0x88888888, SS1=0x8). vBIOS и драйвер не патчатся, снимается пакетом.
#
# Почему шаги именно такие:
#   * makepkg нельзя от рута, поэтому сборка идёт от пользователя, а sudo нужен
#     только на установку пакетов, правку /etc/kernel/cmdline и сборку образа;
#   * в /etc/kernel/cmdline нужен перевод строки в конце: Omarchy склеивает файл
#     с default/boot/cmdline-defaults.conf, иначе значение слипнется с 'quiet';
#   * образ собирает НЕ mkinitcpio -P (на Omarchy нет пресетов) и НЕ
#     `omarchy-boot-sync sync` (он только публикует готовое, а имя образа —
#     sha256 от vmlinuz+initramfs+cmdline), а `omarchy-boot-rebuild`.
set -euo pipefail

REPO_URL=https://github.com/Zagitta/gpu-unlock
SRC=${XDG_CACHE_HOME:-$HOME/.cache}/gpu-unlock/src
CMDLINE=/etc/kernel/cmdline
MODE=install
BENCH=0

while (($#)); do
  case $1 in
    --status) MODE=status ;;
    --remove) MODE=remove ;;
    --bench) BENCH=1 ;;
    -h|--help)
      cat <<'EOF'
Разлочка тензорных ядер GeForce (gpu-unlock).

  bash install-gpu-unlock.sh            установить или доделать установку
  bash install-gpu-unlock.sh --status    что стоит и активна ли разлочка
  bash install-gpu-unlock.sh --bench     замерить BF16/FP16 матмул (Unsloth Studio)
  bash install-gpu-unlock.sh --remove    снять пакеты и вернуть обычную скорость

После установки нужна перезагрузка: разлочка делается на старте, до драйвера.
EOF
      exit 0
      ;;
    *) printf 'Неизвестный параметр: %s (--help)\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

say() { printf '%s\n' "$*"; }
die() { printf '!! %s\n' "$*" >&2; exit 1; }

nvidia_pci() { lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:/ {print $1; exit}'; }
nvidia_name() { lspci -s "$1" 2>/dev/null | sed 's/^[0-9a-fA-F:.]* //'; }
cmdline_target() { sed -n 's/.*gpu_unlock\.targets=\([^ ]*\).*/\1/p' "$CMDLINE" 2>/dev/null | head -n1; }
# Не `journalctl | grep -q`: под pipefail grep -q закрывает трубу, journalctl
# получает SIGPIPE, и условие ложно как раз тогда, когда строка нашлась.
is_unlocked() {
  local log
  log=$(journalctl -k -b 2>/dev/null || true)
  [[ $log == *'gpu_unlock: unlocked'* ]]
}
have_pkgs() { pacman -Qq gpu-unlock-dkms gpu-unlock-firmware &>/dev/null; }

# Образ собирает omarchy-boot-rebuild: mkinitcpio -P на Omarchy не работает (нет
# пресетов), а omarchy-boot-sync sync только публикует готовое, оставляя старую
# командную строку внутри образа.
rebuild() {
  say '== пересборка boot-образа'
  if command -v omarchy-boot-rebuild >/dev/null 2>&1; then
    sudo omarchy-boot-rebuild
  else
    sudo mkinitcpio -P
  fi
}

run_bench() {
  local py=${STUDIO_PY:-$HOME/.unsloth/studio/unsloth_studio/bin/python}
  [[ -x $py ]] || py=$(command -v python3) || die 'нет python для замера'
  # Загруженная модель Studio держит почти всю VRAM: матрицы уходят в общую
  # память, и цифры падают вдвое-втрое, не отражая разлочку. Честный замер —
  # только на свободной карте.
  local free_mib
  free_mib=$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits 2>/dev/null | head -n1)
  if [[ -n $free_mib ]] && (( free_mib < 3500 )); then
    say "== замер пропущен: свободно ${free_mib} МиБ VRAM (модель Studio занимает карту)"
    say '   выгрузи модель в Studio и повтори — иначе цифры занижены'
    return 0
  fi
  say "== замер BF16/FP16 матмул (FP32-накопление), $py"
  local ldp=''
  [[ -d ${py%/bin/python}/lib ]] && ldp=$(find "${py%/bin/python}/lib" -maxdepth 3 -type d -name lib -path '*nvidia*' 2>/dev/null | tr '\n' ':')
  LD_LIBRARY_PATH=$ldp "$py" - <<'PY'
import statistics, time
try:
    import torch
except Exception as e:
    raise SystemExit(f"torch не загрузился: {e}")
if not torch.cuda.is_available():
    raise SystemExit("CUDA недоступна (проверь LD_LIBRARY_PATH venv Studio)")
print(f"# {torch.cuda.get_device_name(0)}")
for dt in (torch.bfloat16, torch.float16):
    for n in (4096,):
        a = torch.randn(n, n, device="cuda", dtype=dt)
        b = torch.randn(n, n, device="cuda", dtype=dt)
        ts = []
        for i in range(7):
            torch.cuda.synchronize(); t0 = time.perf_counter()
            a @ b
            torch.cuda.synchronize()
            if i: ts.append(time.perf_counter() - t0)
        print(f"{str(dt).split('.')[-1]:>9} {n}^3: {2*n**3/statistics.median(ts)/1e12:6.1f} TFLOPS")
PY
}

case $MODE in
status)
  pci=$(nvidia_pci)
  say "== карта"
  if [[ -n $pci ]]; then say "   ${pci}  $(nvidia_name "$pci")"; else say '   NVIDIA не найдена'; fi
  say "== пакеты"
  if have_pkgs; then
    pacman -Q gpu-unlock-dkms gpu-unlock-firmware | sed 's/^/   /'
  else
    say '   не установлены'
  fi
  say "== командная строка ядра"
  t=$(cmdline_target)
  if [[ -n $t ]]; then say "   gpu_unlock.targets=$t"; else say '   опции нет'; fi
  say "== модуль в работающем ядре"
  if lsmod | grep -c '^gpu_unlock ' >/dev/null; then
    say "   загружен, версия $(modinfo -F version gpu_unlock 2>/dev/null || echo '?')"
  else
    say '   не загружен'
  fi
  say "== разлочка"
  if is_unlocked; then
    say '   активна (в журнале: gpu_unlock: unlocked)'
  else
    say '   не активна — либо не было перезагрузки, либо модуль не отработал'
    say '   подробности: journalctl -k -b | grep gpu_unlock'
  fi
  ((BENCH)) && run_bench
  exit 0
  ;;
remove)
  if have_pkgs; then
    say '== снимаю пакеты'
    sudo pacman -Rns --noconfirm gpu-unlock-dkms gpu-unlock-firmware
  else
    say '== пакеты уже сняты'
  fi
  if [[ -n $(cmdline_target) ]]; then
    stamp=$(date +%Y%m%d-%H%M%S)
    sudo cp -a "$CMDLINE" "$CMDLINE.bak-$stamp"
    say "   копия: $CMDLINE.bak-$stamp"
    tmp=$(mktemp)
    sed -E 's/ ?gpu_unlock\.targets=[^ ]+//g' "$CMDLINE" >"$tmp"
    sudo install -m 644 "$tmp" "$CMDLINE"
    rm -f "$tmp"
    say '   опция убрана из командной строки'
  fi
  rebuild
  say '== готово: перезагрузись, карта вернётся к обычной скорости'
  exit 0
  ;;
esac

# --- установка -----------------------------------------------------------------
(($(id -u) != 0)) || die 'запускай от обычного пользователя: сборка makepkg от рута запрещена'

pci=$(nvidia_pci)
[[ -n $pci ]] || die 'карты NVIDIA не видно (lspci) — нечего разлочивать'
say "== карта: $pci  $(nvidia_name "$pci")"

if have_pkgs && [[ -n $(cmdline_target) ]]; then
  if is_unlocked; then
    say '== уже установлено: разлочка активна с текущей загрузки'
    ((BENCH)) && run_bench
    exit 0
  fi
  say '== пакеты и опция на месте, но разлочка в этой загрузке не активна'
  rebuild
  say '== перезагрузись: модуль отработает до драйвера nvidia'
  exit 0
fi

say '== проверяю инструменты сборки'
need=()
for p in git python zstd openssl fakeroot; do
  pacman -Qq "$p" &>/dev/null || need+=("$p")
done
for p in gcc make; do
  pacman -Qq "$p" &>/dev/null || need+=("base-devel")
done
if ((${#need[@]})); then
  need=($(printf '%s\n' "${need[@]}" | sort -u))
  say "   доставляю: ${need[*]}"
  sudo pacman -S --needed --noconfirm "${need[@]}"
fi

say "== исходники: $SRC"
if [[ -d $SRC/.git ]]; then
  git -C "$SRC" fetch --depth 1 origin HEAD >/dev/null 2>&1 || die 'не удалось обновить исходники (сеть?)'
  git -C "$SRC" reset --hard FETCH_HEAD >/dev/null
else
  rm -rf "$SRC"
  mkdir -p "$(dirname "$SRC")"
  git clone --depth 1 "$REPO_URL" "$SRC" >/dev/null || die 'не удалось склонировать gpu-unlock (сеть?)'
fi
ver=$(cat "$SRC/VERSION")

devid=$(lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:/ {split($3,a,":"); print a[2]; exit}')
if [[ -n $devid ]] && ! grep -qi "0x$devid" "$SRC/kernel/gpu_unlock/recipes.c"; then
  die "карта с идентификатором $devid не в списке рецептов gpu-unlock $ver — разлочки для неё нет"
fi

say "== сборка пакетов $ver (скачает ~370 МБ образов NVIDIA, это долго)"
(cd "$SRC/packaging/arch" && makepkg -f --nodeps --noconfirm) || die 'makepkg не собрал пакеты'
shopt -s nullglob
pkgs=("$SRC"/packaging/arch/gpu-unlock-dkms-*.pkg.tar.zst "$SRC"/packaging/arch/gpu-unlock-firmware-*.pkg.tar.zst)
shopt -u nullglob
((${#pkgs[@]} == 2)) || die 'сборка не дала оба пакета'

say '== установка пакетов'
sudo pacman -U --noconfirm "${pkgs[@]}"

if [[ -z $(cmdline_target) ]]; then
  stamp=$(date +%Y%m%d-%H%M%S)
  sudo cp -a "$CMDLINE" "$CMDLINE.bak-$stamp"
  say "== копия командной строки: $CMDLINE.bak-$stamp"
  tmp=$(mktemp)
  cp "$CMDLINE" "$tmp"
  # Перевод строки обязателен: без него значение слипнется со следующим файлом.
  [[ -n $(tail -c1 "$tmp") ]] && echo >>"$tmp"
  printf 'gpu_unlock.targets=%s\n' "$pci" >>"$tmp"
  sudo install -m 644 "$tmp" "$CMDLINE"
  rm -f "$tmp"
  say "== в командную строку добавлено gpu_unlock.targets=$pci"
else
  say "== в командной строке уже есть gpu_unlock.targets=$(cmdline_target)"
fi

say '== DKMS'
dkms status | grep -i 'gpu-unlock' | sed 's/^/   /' \
  || die 'DKMS не собрал модуль (лог: /var/lib/dkms/gpu-unlock/$ver/build/make.log)'

rebuild
say '== готово'
say '   перезагрузись, потом проверь:  bash install-gpu-unlock.sh --status --bench'
