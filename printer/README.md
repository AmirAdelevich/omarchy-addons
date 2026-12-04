# Принтер и сканер HP Smart Tank 580

Аддон настраивает печать и сканирование на Omarchy без приложения HP Smart и
без HPLIP. Smart Tank 580 (как и большинство современных HP) умеет
**IPP Everywhere** — печать без драйверов, и **eSCL/AirScan** — сканирование
без драйверов. Поэтому достаточно CUPS и `sane-airscan`.

Что делает установщик:

1. Ставит `cups`, `avahi`, `sane`, `sane-airscan`, `simple-scan` и `ipp-usb`.
2. Включает `cups.socket` (и `avahi-daemon`, если он выключен).
3. Ищет принтер в локальной сети по mDNS: имя модели содержит
   «Smart Tank 580» (`--model` меняет шаблон).
4. Создаёт очередь CUPS с драйвером `everywhere` и адресом
   `ipp://<IP>:631/ipp/print`.
5. Назначает очередь принтером по умолчанию, если другого ещё нет.
6. Проверяет, что SANE видит сканер.

Драйверы HP и HPLIP не нужны: принтер сам объявляет свои возможности, а PPD
генерируется из них. Поэтому обновления прошивки и смена модели не ломают
очередь.

## Установка

Пункт **43** меню или:

```bash
bash printer/install.sh
```

Полезные варианты:

```bash
bash printer/install.sh --test       # напечатать тестовую страницу
bash printer/install.sh --dry-run    # показать план и найденный адрес
bash printer/install.sh --uri ipp://192.168.11.148:631/ipp/print
bash printer/install.sh --name HP-SmartTank-580
bash printer/install.sh --model 'Smart Tank 580'
bash printer/install.sh --no-default
bash printer/install.sh --remove     # удалить очередь, пакеты остаются
```

`--if-found` делает отсутствие принтера предупреждением, а не ошибкой: так
установщик всего комплекта (`install-all.sh`) не падает, если принтер выключен.

Повторный запуск идемпотентен: существующая очередь с тем же адресом не
трогается, при смене IP адрес обновляется.

## Печать

- **Ctrl+P** в приложении.
- `lp файл.pdf`, `lp -d HP-SmartTank-580 фото.jpg`, `lpstat -o` — очередь.
- Веб-интерфейс CUPS: <http://localhost:631> — очереди, задания, тестовая
  страница, параметры.

## Сканирование

- **Simple Scan** в меню приложений (`Super+Alt+Space`): предпросмотр,
  несколько страниц, сохранение в PDF/JPEG/PNG.
- Из терминала:

```bash
scanimage --format=pdf --resolution 300 -o scan.pdf
scanimage --format=jpeg --resolution 300 -o scan.jpg
scanimage --format=png --resolution 600 -o scan.png
scanimage -L                       # список устройств
```

## Состояние и чернила

Пункт **44** меню или:

```bash
bash printer/status.sh
```

Скрипт показывает службы, адрес и состояние очереди, задания, модель,
уровень чернил (принтер отдаёт его по IPP: `marker-levels`) и найденные
сканеры. Ничего не меняет, sudo не нужен.

## Веб-интерфейс

Пункт **45** меню или:

```bash
bash printer/web.sh          # страница принтера в браузере
bash printer/web.sh --cups   # веб-интерфейс CUPS: http://localhost:631
```

Адрес берётся из очереди CUPS, поэтому после смены IP достаточно снова
запустить установщик. На странице принтера — выравнивание головок, отчёты,
настройки Wi-Fi, уровень чернил и серийный номер; CUPS показывает очереди,
задания и тестовую страницу. Скрипт проверяет доступность и, если принтер
не отвечает, сообщает об этом вместо пустой вкладки.

## USB

`ipp-usb` уже установлен установщиком: при подключении кабелем принтер
появляется как IPP-устройство, и его можно добавить так же:

```bash
bash printer/install.sh --uri ipp://HP-Smart-Tank-580.local:631/ipp/print
```

Обычно достаточно `ipp-usb` и запуска установщика без аргументов: mDNS
анонсы приходят и по USB.

## Диагностика

Принтер не найден:

```bash
avahi-browse -rt _ipp._tcp     # анонсы печати
avahi-browse -rt _uscan._tcp   # анонсы сканирования
driverless                     # адреса IPP, которые видит CUPS
getent hosts <имя>.local       # разрешение имени
```

Проверка очереди и CUPS:

```bash
lpstat -v
lpstat -p
systemctl status cups.socket
sudo tail -n 50 /var/log/cups/error_log
curl -s http://<IP>:8080/eSCL/ScannerStatus    # состояние сканера
```

Частые причины:

- принтер в другой сети или включён режим изоляции клиентов на роутере;
- у принтера сменился IP — запусти `bash printer/install.sh` снова;
- сканер не виден — проверь `sane-airscan` (`pacman -Q sane-airscan`) и
  перезапусти `avahi-daemon`;
- после правки `/etc/cups/printers.conf` вручную перезапусти
  `sudo systemctl restart cups.service`.

## Удаление

```bash
bash printer/install.sh --remove
```

Удаляется только очередь. Пакеты остаются: они не мешают и нужны для
сканирования. Полностью убрать стек:

```bash
sudo systemctl disable --now cups.socket
sudo pacman -Rns sane-airscan simple-scan ipp-usb
```
