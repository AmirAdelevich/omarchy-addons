#!/bin/sh
# Запуск Raspberry Pi Imager без потери Wayland-сессии.
#
# AppImage сам перезапускает себя от root:
#   pkexec --disable-internal-agent <этот файл>
# чтобы получить право писать на SD-карту. pkexec передаёт root-процессу
# только DISPLAY и XAUTHORITY, а WAYLAND_DISPLAY теряется. В Wayland-сессии
# Qt тогда выбирает плагин xcb, не может подключиться к XWayland и приложение
# падает с SIGABRT.
#
# Обёртка поднимает права так же, как AppImage, но перед запуском настоящего
# образа отдаёт root-процессу сокет Wayland пользователя, который её вызвал.

self=$(readlink -f -- "$0")
real="$self.real"

if [ "$(id -u)" -ne 0 ]; then
	exec pkexec --disable-internal-agent "$self" "$@"
fi

# Пользователь, который запустил обёртку. PKEXEC_UID ставит pkexec,
# SUDO_UID — sudo; если их нет, ищем сокет Wayland в /run/user.
uid=${PKEXEC_UID:-${SUDO_UID:-}}
if [ -z "$uid" ] || ! [ -d "/run/user/$uid" ]; then
	uid=$(find /run/user -maxdepth 2 -name 'wayland-*' ! -name '*.lock' -type s 2>/dev/null |
		sed -n 's|^/run/user/\([0-9][0-9]*\)/.*|\1|p' | head -n 1)
fi

if [ -n "$uid" ]; then
	export XDG_RUNTIME_DIR="/run/user/$uid"
	for sock in "$XDG_RUNTIME_DIR"/wayland-*; do
		[ -S "$sock" ] || continue
		case $sock in *.lock) continue ;; esac
		export WAYLAND_DISPLAY=${sock##*/}
		break
	done
fi

# Если сокет нашёлся, Qt обязан грузить wayland. Без сокета оставляем выбор
# приложению: так работают X11 и сессии без Wayland.
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
	export QT_QPA_PLATFORM=wayland
fi

exec "$real" "$@"
