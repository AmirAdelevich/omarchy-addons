# Omarchy Add-ons

## Плагин Omarchy

На Omarchy x86-64 установи виджет из терминала:

```bash
omarchy plugin add https://github.com/AmirAdelevich/omarchy-addons.git --enable
```

Нажми значок пакета в верхней панели. Первая цифра номера — блок, остальные — пункт внутри блока. Например, `111 21 33` поставит Chrome браузером по умолчанию, плагин Fans и усиление звука. Несколько номеров пишутся через пробел или запятую.

**1. Программы**

11. Google Chrome (AUR).
12. Visual Studio Code (AUR).
13. Telegram Desktop.
14. Tailscale и служба `tailscaled`.
15. LibreOffice Fresh, если не установлен Still.
16. Papers для PDF.
17. Веб-приложения Google Фото, Диск, Сообщения.
18. КриптоПро CSP, CAdES и JaCarta.
19. Hiddify: приложение и панель управления VPN в баре.
110. Майнер Kryptex (SRBMiner).
111. Hex — локальная диктовка на русском (GigaAM v3).

**2. Плагины**

21. Fans — вентиляторы MSI Katana: плагин `omarchy-fan`, helper и драйвер MSI EC.
22. Pulse — процессор, память, GPU, температуры: плагин `omarchy-pulse`.

**3. Настройки**

31. Мышь: чувствительность `0` без ускорения.
32. NoGaps: убрать отступы окон.
33. Усиление звука динамиков: цифровое усиление с ограничителем (см. раздел ниже).
34. Прокрутка колёсиком в Chrome.
35. Google Chrome браузером по умолчанию.
36. TRIM: проверить состояние и переключить асинхронное отбрасывание блоков Btrfs.
37. Автозапуск Google Chrome в графической сессии и Hermes Agent через systemd пользователя.
38. Клавиатура: раскладка переключается только Left Alt + Left Shift.

**4. Оборудование**

41. Драйвер DKMS и профиль вентиляторов MSI Katana.
42. Микроскоп H1600: просмотр, запись видео, фото и настройки качества.
43. Принтер HP Smart Tank 580: печать и сканирование без драйверов HP.
44. Принтер: очередь, задания, чернила и найденные сканеры.
45. Принтер: открыть веб-интерфейс в браузере (вход по PIN, если он сохранён).

**5. Рабочий стол**

51. Снимок рабочего стола с резервной копией. Текущие файлы `hypr/input.lua` и `hypr/looknfeel.lua` сохраняются, виджет добавляется в правую секцию панели.

Ту же нумерацию можно использовать из терминала:

```bash
bash addons-menu.sh --list          # показать меню
bash addons-menu.sh --run 17 33     # веб-приложения и усиление звука
bash install-runtime-settings.sh status
bash install-runtime-settings.sh trim on
bash install-runtime-settings.sh autostart on
```

Пункты блока 1, а также 34 и 35 устанавливают только выбранное: каждый из них — отдельный вызов `install-all.sh` с именем компонента, например `bash install-all.sh chrome`.

### TRIM и автозапуск

Пункт **36** показывает состояние TRIM: параметры Btrfs для `/`, системный таймер `fstrim.timer` и разрешение discard в параметрах LUKS. Режим `on` включает `discard=async` для Btrfs в `/etc/fstab`, применяет его сразу ко всем смонтированным Btrfs-разделам и отключает еженедельный таймер, чтобы не выполнять дублирующий TRIM. Режим `off` ставит `discard=none` и отключает таймер. Изменение `/etc/fstab`, перемонтирование и управление системным таймером требуют пароль `sudo`; перед правкой создаётся резервная копия `/etc/fstab`. Разрешение discard в настройке LUKS остаётся установленным, но при `discard=none` файловая система не отправляет discard-команды.

Пункт **37** включает или выключает службы Chrome и Hermes Agent. Chrome запускается после старта графической сессии из обычного профиля; watchdog поднимает браузер снова после его завершения. Расширения и профиль Chrome скрипт не меняет. Hermes Agent запускается как пользовательская служба на порту `9119`; для доступа по LAN настрой в Hermes парольную авторизацию. Если Hermes Agent не установлен, его служба пропускается. Конфиги перед заменой сохраняются в резервную копию.

### Раскладка клавиатуры

Пункт **38** пишет в `~/.config/hypr/input.lua` одну строку с `kb_options`:

```lua
hl.config({ input = { kb_options = "omarchy:shift_caps_compose,grp:lalt_lshift_toggle" } })
```

Строка задаёт `kb_options` целиком и перекрывает `default/hypr/input.lua`, где Omarchy добавляет `grp:alts_toggle` (Both Alts). После этого раскладка переключается только **Left Alt + Left Shift**. `grp:shifts_toggle` из `/etc/vconsole.conf` (виден в `localectl status` как X11 Options) Hyprland не читает вообще — он берёт оттуда только `XKBLAYOUT` и `XKBVARIANT`, поэтому Both Shifts не работают ни до, ни после настройки. `terminate:ctrl_alt_bksp` и `grp_led:scroll` на переключение не влияют.

Побочный эффект: сочетания `ALT + SHIFT + TAB` и `ALT + SHIFT + XF86AudioPlay` тоже переключают раскладку — Left Alt и Left Shift нажаты, а XKB меняет группу раньше, чем приходит третья клавиша.

```bash
bash install-keyboard.sh status     # раскладки, опции XKB, текущие клавиши
bash install-keyboard.sh --remove   # убрать строку, вернуть Both Alts
```

Перед правкой файла создаётся резервная копия, после `hyprctl reload` проверяются `hyprctl configerrors`; при ошибке файл откатывается.

Для установки пакетов и системных настроек может потребоваться пароль sudo.

Обновление плагина:

```bash
omarchy plugin update io.github.amiradelevich.omarchy-addons
```

## Плагины Fans, Pulse и Hiddify

Пункты **19**, **21** и **22** ставят плагины из собственных репозиториев в `main`, включают их и сразу открывают панель. Источник — `plugins.tsv` (имя, id, URL):

| Имя | Плагин | Репозиторий |
|-----|--------|-------------|
| `fans` | `io.github.amiradelevich.fan` | [`omarchy-fan`](https://github.com/AmirAdelevich/omarchy-fan) |
| `pulse` | `io.github.sanchokusika.pulse` | [`omarchy-pulse`](https://github.com/AmirAdelevich/omarchy-pulse) |
| `hiddify` | `msi.hiddify` | [`omarchy-hiddify`](https://github.com/AmirAdelevich/omarchy-hiddify) |

```bash
bash install-plugin.sh fans     # плагин, helper, драйвер MSI EC
bash install-plugin.sh pulse    # плагин Pulse
bash install-plugin.sh hiddify  # панель Hiddify
bash install-plugin.sh list     # таблица плагинов
```

Повторный запуск ничего не дублирует: установленный плагин обновляется через `omarchy plugin update <id> --yes`, включённый не включается второй раз, панель открывается через IPC (`omarchy-shell <id> open`).

Пункт **21** дополнительно собирает драйвер MSI EC через DKMS (исходники из снимка, `dkms` и `linux-omarchy-headers` ставятся при необходимости), прописывает автозагрузку модуля в `/etc/modules-load.d/msi-ec.conf` и кладёт helper `/usr/local/libexec/omarchy-fan` — через него панель меняет режимы охлаждения. Здесь нужен пароль sudo; без него панель работает, но показывает прочерки вместо оборотов и не меняет режимы. Если модуль уже собран и загружен, повторный запуск его не пересобирает. Старый виджет `msi.katana-fans` из снимка при этом выключается, чтобы не дублировать датчики; профиль из снимка и пункт 41 остаются как есть. Кривые вентиляторов требуют `ec_sys` с записью: `sudo modprobe ec_sys write_support=1`.

Пункт **19** сначала ставит само приложение Hiddify, затем панель `msi.hiddify` и открывает её; без приложения панель предлагает установку.

## NoGaps

После установки Omarchy открой терминал и выполни:

```bash
git clone https://github.com/AmirAdelevich/omarchy-addons.git
cd omarchy-addons
bash install-no-gaps.sh
```

Скрипт задаёт нулевые отступы по краям и между окнами в `hypr/looknfeel.lua`, сохраняет текущую толщину рамок и перечитывает настройки Hyprland.

Если на рабочем столе включена прокрутка (Scrolling), выбери плиточную раскладку Tiling (Dwindle) в меню раскладок Omarchy. В режиме прокрутки колонки могут оставлять место у краёв даже при нулевых отступах. Из режима Scrolling можно сразу вернуться в Tiling командой `omarchy-hyprland-workspace-layout-toggle back`, запущенной на нужном рабочем столе.

## Микроскоп H1600

Дополнение для USB-микроскопа OSEECAM H1600 (`0ac8:3420`, 16 МП, UVC/MJPEG);
работает и с любой UVC-камерой, которая отдаёт MJPG. Установка — пункт **42**
меню или вручную:

```bash
bash microscope/install.sh
```

Что появляется в меню приложений:

- **«Микроскоп (H1600)»** — живой просмотр с кнопками **Запись** (H.264 в
  `~/Videos`), **Фото** (`~/Pictures`), **Настройки** и **Во весь экран**.
  Горячие клавиши: `r` — запись, `p` — фото, `F11` — полный экран.
- **«Микроскоп — настройки»** — разрешение и частота кадров, яркость, контраст,
  насыщенность, резкость, баланс белого и экспозиция. Применяется сразу, в том
  числе во время просмотра; там же кнопки «Сброс», «Снимок» и «Просмотр».

Установщик ставит недостающие пакеты (`ffmpeg`, `v4l-utils`, `python-gobject`,
`gtk4`, `libadwaita`), ярлыки, конфиг `~/.config/microscope/config` и правило
Hyprland, чтобы окно открывалось плавающим в формате 16:9 (бэкап
`hyprland.lua.bak.*`). Настройки просмотра — в том же конфиге:

```ini
VIEW_SIZE=1920x1080
VIEW_FPS=30
VIEW_CROP=0      # поставь 24, если у камеры зелёная полоса внизу кадра
```

Удаление: `bash microscope/uninstall.sh`. Подробности и диагностика —
в [`microscope/README.md`](microscope/README.md).

## Принтер и сканер (HP Smart Tank 580)

Отдельное приложение HP под Linux не нужно: Smart Tank 580 работает как
**IPP Everywhere** для печати и по **eSCL/AirScan** для сканирования. Аддон
ставит обычный стек CUPS и `sane-airscan`, сам находит принтер в сети и
заводит очередь. Драйверы HP и HPLIP не используются. Установка — пункт **43**
меню или вручную:

```bash
bash printer/install.sh                    # найти принтер в Wi-Fi и настроить
bash printer/install.sh --test             # плюс тестовая страница
bash printer/install.sh --dry-run          # только показать план
bash printer/install.sh --uri ipp://192.168.11.148:631/ipp/print
bash printer/install.sh --no-default       # не назначать принтером по умолчанию
bash printer/install.sh --remove           # убрать очередь; пакеты остаются
```

Поиск идёт по названию модели (`--model`, по умолчанию «Smart Tank 580») в
анонсах mDNS. Ставятся `cups`, `avahi`, `sane`, `sane-airscan`, `simple-scan` и
`ipp-usb` (последний — чтобы тот же режим работал и по USB). Скрипт включает
`cups.socket`, создаёт очередь `HP-SmartTank-580` с моделью `everywhere` и
назначает её принтером по умолчанию, только если другого ещё нет. Повторный
запуск ничего не дублирует, а при смене IP обновляет адрес очереди.

Печать:

- **Ctrl+P** в приложении: Chrome, LibreOffice, Papers, Plain.
- Из терминала: `lp файл.pdf`, `lp -d HP-SmartTank-580 фото.jpg`.
- Веб-интерфейс CUPS: <http://localhost:631> — очереди, задания, тестовая
  страница.

Сканирование:

- **Simple Scan** в меню приложений (`Super+Alt+Space`).
- `scanimage --format=pdf --resolution 300 -o scan.pdf` — PDF в файл;
  `--format=jpeg` — JPEG, `-o -` — вывод в stdout.

Пункт **44** или `bash printer/status.sh` показывает службы CUPS, адрес и
состояние очереди, задания, модель, уровень чернил по IPP и найденные сканеры.

Пункт **45** или `bash printer/web.sh` открывает веб-интерфейс принтера в
браузере: шестерёнка, выравнивание головок, отчёты, настройки Wi-Fi. В нём же
видна страница HP по адресу принтера. Веб-интерфейс CUPS (очереди и задания) —
`bash printer/web.sh --cups` или <http://localhost:631>.

Если принтер сменил IP, запусти установку снова: скрипт найдёт его по имени
через mDNS и обновит адрес. Если сеть не отдаёт анонсы, укажи адрес через
`--uri`. Диагностика — в [`printer/README.md`](printer/README.md).

## Установка всего комплекта

Команды рассчитаны на Omarchy x86-64. Для скачивания публичного репозитория вход в GitHub не требуется.

### Новая машина

Если папки `~/omarchy-addons` ещё нет, выполни в терминале:

```bash
cd ~ && git clone https://github.com/AmirAdelevich/omarchy-addons.git && bash omarchy-addons/install-all.sh
```

### Машина, на которой комплект уже скачан

Если папка `~/omarchy-addons` уже есть, обнови копию и запусти установщик:

```bash
cd ~/omarchy-addons && git pull --ff-only && bash install-all.sh
```

Эта же команда подходит, если предыдущий запуск остановился на ошибке `$BROWSER is set and can't be changed with xdg-settings`. Обновлённый скрипт устанавливает комплект до настройки браузера. Если сменить браузер по умолчанию всё равно не удастся, он выведет предупреждение в конце.

Скрипт устанавливает Google Chrome и Visual Studio Code из AUR. Если Telegram Desktop ещё не установлен из репозитория Arch, скрипт устанавливает его из AUR. Tailscale устанавливается из репозитория Arch, а служба `tailscaled` включается автоматически. Для подключения к своей сети после установки выполни `sudo tailscale up`. В конце скрипт пытается назначить Google Chrome браузером по умолчанию для текущего пользователя.

Скрипт скачивает закреплённый архив из Releases, проверяет SHA-256 и устанавливает КриптоПро CSP с CAdES, JaCarta и Hiddify через pacman. Если Hiddify уже установлен, скрипт пропускает его установку. Скрипт включает PC/SC, добавляет системную политику расширения CAdES для Google Chrome, включает прокрутку нажатием колёсика для текущего пользователя и применяет NoGaps. Pacman может запросить подтверждение. После установки полностью закрой и снова открой Chrome.

Установщик добавляет в меню веб-приложения Google Фото, Google Диск и Google Сообщения. В Google нужно войти вручную, а для Сообщений потребуется привязать телефон. Для документов скрипт устанавливает LibreOffice (если ещё нет Fresh или Still) и Papers для просмотра PDF.

Скрипт также ставит микроскоп H1600 и настраивает печать и сканирование: если Smart Tank 580 виден в сети, появляется очередь CUPS, иначе остаются только пакеты, а принтер можно настроить позже пунктом **43**. Ещё он ставит Hex с русской моделью GigaAM v3 и назначает его диктовкой Omarchy (пункт **111**).

Архив релиза также содержит исходные пакеты для пересборки и файл `INSTALL.md` с диагностикой считывателя и проверкой лицензии КриптоПро.

## Восстановление рабочего стола

Снимок обновлён 14 ноября 2026 года с текущей установленной системы. В нём сохранены тема **Nord**, обои **0-black-moon**, шрифт **iA Writer Mono S**, нулевые отступы окон, GDK_SCALE=2, раскладки us/ru с Alt+Shift, верхняя панель, док и приложения по умолчанию.

Из сторонних плагинов устанавливаются **Fans** (`msi.katana-fans`) с его helper и **Pulse** (`io.github.sanchokusika.pulse`) из репозитория `AmirAdelevich/omarchy-pulse`. Остальные сторонние плагины устанавливаются вручную. Верхняя панель содержит встроенные виджеты Omarchy, Fans и Pulse. Версии сторонних плагинов и дополнительные темы Astral и Azure Glow закреплены в `desktop/sources.tsv`.

### Pulse

Pulse показывает процессор, память, GPU, температуры и энергопотребление. Ватты CPU читаются из счётчиков Intel RAPL и требуют узкого правила sudoers, иначе в панели останутся только ватты GPU из `nvidia-smi`:

```sudoers
<username> ALL=(root) NOPASSWD: /usr/bin/cat /sys/class/powercap/intel-rapl\:0/energy_uj, /usr/bin/cat /sys/class/powercap/intel-rapl\:0\:0/energy_uj
```

Правило устанавливается в `/etc/sudoers.d/pulse-rapl`. После восстановления рабочего стола проверь его командой `sudo -n cat /sys/class/powercap/intel-rapl:0/energy_uj`.

### Новая машина

В терминале обычного пользователя Omarchy выполни:

```bash
git clone https://github.com/AmirAdelevich/omarchy-addons.git
cd omarchy-addons
bash restore-desktop.sh --packages
```

### Уже скачанный комплект

```bash
cd ~/omarchy-addons
git pull --ff-only
bash restore-desktop.sh --packages
```

Параметр `--packages` устанавливает базовые компоненты рабочего стола — шрифт iA Writer и Chromium. CryptoPro и основной набор приложений устанавливаются прежним скриптом `install-all.sh` из раздела выше.

Для применения только рабочего стола и необходимых ему компонентов запусти `bash restore-desktop.sh`. Для проверки состава снимка без применения настроек используй `bash restore-desktop.sh --dry-run`.

Сохраняются настройки часового пояса Europe/Moscow, GTK, Hyprland, терминалов, шрифтов, курсора, Fcitx5, Neovim, tmux, btop, VS Code, MIME-ассоциаций, ярлыки и параметры погоды. Старые настройки целевой машины сохраняются в приватном каталоге `~/.local/state/omarchy-addons/desktop.*` с учётом XDG_STATE_HOME.

### Вентиляторы MSI Katana

Для **Katana 17 B12VFK с прошивкой 17L5EMS2.115** установи `dkms` и заголовки текущего ядра (`linux-omarchy-headers` для Omarchy). Если плагин управления вентиляторами уже установлен, восстанови только драйвер:

```bash
bash restore-desktop.sh --fan-driver-only
```

Служба загрузит драйвер и применит сохранённый на ноутбуке профиль, если он есть. При обновлении ядра DKMS автоматически пересоберёт модуль при наличии заголовков новой версии. Проверить результат можно командами `dkms status` и `systemctl status katana-fans-driver.service`.

Чтобы применить кривые, режим и Cooler Boost из снимка, выбери пункт **41** либо запусти `bash restore-desktop.sh --fan-only`. При полном восстановлении рабочего стола для этого служит параметр `--fan-control`.

Чтобы отменить установку драйвера, отключи службу командой `sudo systemctl disable --now katana-fans-driver.service`, удали модуль командой `sudo dkms remove msi-ec/0.18.katana1 --all` и перезагрузи компьютер.

Учётные данные GitHub и других сервисов, подписки и конфигурации VPN, браузерные профили, история диктовки, буфер обмена и уведомления исключены из публичного снимка. На другом компьютере потребуется войти в свои приложения. Для применения масштаба к уже запущенным программам может потребоваться повторный вход в сессию.

## Усиление звука

На ноутбуках динамики часто уже работают на максимуме: в PipeWire стоит 100%, в ALSA `Master` и `Speaker` — 0 дБ, а ползунок Omarchy не поднимается выше 100%. Программно громче сделать нечего, поэтому аддон добавляет цифровое усиление и ограничитель:

- виртуальный выход **Loudness Boost** с усилением **+10 дБ**;
- лимитер удерживает пики на **−1 dBFS**, чтобы громкие треки не хрипели;
- физический выход остаётся под ним и по-прежнему отвечает за громкость, поэтому клавиши и ползунок Omarchy работают как раньше.

Установка из меню — пункт 7, или вручную:

```bash
bash install-sound-boost.sh            # +10 дБ
bash install-sound-boost.sh --gain 14  # сильнее, 1..24 дБ
```

Усиление применяется к динамикам, которые были выходом при установке. На HDMI и наушники оно не влияет: при переключении выхода звук идёт напрямую. Нужен пакет `lsp-plugins-lv2` — скрипт поставит его сам через pacman.

Убрать усиление и вернуть обычный выход:

```bash
bash install-sound-boost.sh --remove
```

Файлы аддона: `~/.config/pipewire/loudness-boost.conf`, `~/.config/pipewire/loudness-boost.conf.d/90-boost.conf` и служба `~/.config/systemd/user/loudness-boost.service`.

## Hex: диктовка на русском

Hex — локальная диктовка: удерживаешь клавишу, говоришь, и текст появляется
там, где стоит курсор. Распознавание идёт на ноутбуке, аудио никуда не
уходит. Аддон ставит `hex-bin` из репозитория Omarchy, скачивает русскую
модель **GigaAM v3** (~274 МБ), включает `hex.service` и назначает Hex
бэкендом `omarchy dictation`. Установка — пункт **111** меню или:

```bash
bash install-hex.sh          # GigaAM v3, язык ru
bash install-hex.sh --ui ru  # плюс русский интерфейс Hex
bash install-hex.sh --model whisper_large_v3_turbo   # много языков, ~886 МБ
bash install-hex.sh --dry-run
bash install-hex.sh --remove
```

Модель скачивается и выбирается до первого запуска Hex, поэтому английская
модель по умолчанию не тянется. Готово: удерживай **Alt+Space** и говори.
Проверить состояние и модели:

```bash
hex status
hex model list
hex settings list | grep -i language
```

История, словарь, горячие клавиши и выбор модели — в окне Hex (`hex start`).
Для английского вместе с русским поставь `whisper_large_v3_turbo` и укажи
`--language ru`; GigaAM понимает только русский.

## Копирование и вставка

В Foot, Ghostty, Kitty и Alacritty Ctrl+C копирует выделенный текст, Ctrl+V вставляет содержимое буфера обмена. Ctrl+Alt+C останавливает выполняемую команду. Ctrl+Shift+C и Ctrl+Shift+V также доступны для копирования и вставки.

## Майнер Kryptex

Установка SRBMiner-MULTI 3.8.3 для NVIDIA на Omarchy x86-64:

```bash
cd ~/omarchy-addons
bash install-miner.sh
```

Установщик добавляет приложение «Запустить майнер». При нажатии оно перезапускает майнер и показывает журнал. Приложение «Остановить майнер» останавливает его и показывает результат. Профиль Pearl использует пул prl-ru.kryptex.network:8048, логин krxXV29VP7.worker, ядро 2550 МГц со смещением +200, память 5001 МГц и лимит 160 Вт. Нужен драйвер NVIDIA. Установщик добавляет wget, foot и Python и может запросить пароль sudo.

Логин Kryptex записан в файле miner/start-srb-160w.sh и будет доступен всем, кому доступен репозиторий.
