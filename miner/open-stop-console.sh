#!/usr/bin/env bash
set -u
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
if [[ ${1:-} != --inside ]]; then
    exec /usr/bin/foot --title='Остановить майнер' /usr/bin/bash "$PWD/open-stop-console.sh" --inside
fi

if bash ./stop-mining.sh; then
    if [[ -f miner.lock ]] && ! flock -w 30 miner.lock true; then
        printf 'Майнер не завершился за 30 секунд.\n'
    else
        printf 'Майнер остановлен.\n'
    fi
else
    printf 'Не удалось остановить майнер.\n'
fi
read -r -p 'Нажмите Enter, чтобы закрыть окно.'
