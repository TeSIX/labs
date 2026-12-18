# Лабораторные работы на Debian 13

Набор скриптов для перевода практикума С. С. Куликова «Информационная
безопасность локальных компьютерных сетей» в среду **Debian 13 на VMware
Workstation**. Исходный материал: <https://studfile.net/preview/16563694/>.

## Что сделано

В репозитории есть отдельные сценарии `labs/lab01.sh` … `labs/lab12.sh`,
а также `labs/lab10-relay.sh` — расширение лабораторной по DHCP через relay
и `labs/lab12-pd.sh` — end-to-end сценарий DHCPv6 Prefix Delegation (IA_PD).
Скрипты используют **одну Debian VM**, но создают внутри неё изолированные
Linux network namespaces: маршрутизаторы, коммутаторы, серверы и компьютеры.
Между namespace соединяются veth-пары; коммутаторы реализуются Linux bridge,
VLAN — 802.1Q, агрегирование — Linux bonding.

Физический сетевой адаптер VMware нужен только для установки пакетов и
управления VM. Для каждой лабораторной не нужно добавлять десятки адаптеров.

> Важно: это учебная адаптация, а не дословный перенос Cisco IOS. Cisco-only
> технологии отмечены в таблице ниже. Скрипты не включают Telnet и не меняют
> `hostname`, пароли, SSH или `/etc/resolv.conf` основной системы VM.

## Подготовка VMware Workstation

1. Создайте VM с Debian 13 (Trixie), желательно 2 vCPU, 2–4 ГБ RAM и 20 ГБ
dиска.
2. Для первой установки пакетов выберите **Bridged** или **NAT** для сетевого
   адаптера VM. Дополнительные адаптеры для лабораторных не нужны.
3. Установите VMware Tools, если они нужны для вашего рабочего процесса, и
   обновите систему:

   ```bash
   sudo apt update && sudo apt full-upgrade -y
   ```

4. Склонируйте репозиторий и запустите установщик из корня репозитория:

   ```bash
   git clone https://github.com/TeSIX/labs.git
   cd labs
   sudo bash install.sh
   ```

   `install.sh` проверяет Debian 13 и устанавливает `iproute2`, `dnsmasq`,
   `isc-dhcp-client`, `isc-dhcp-relay`, `bridge-utils`, `radvd`, `lldpd`,
   `kmod`, `procps`, `util-linux`, `mount`, `wide-dhcpv6-server` и остальные
   необходимые утилиты. Он не запускает лабораторные сети.

### Требования к kernel

Для labs 04, 05, 09, 10 (VLAN-сценарии) и 10-relay нужна поддержка 802.1Q
bridge VLAN filtering (`CONFIG_BRIDGE_VLAN_FILTERING`) и модуль `8021q`.
Для lab07 нужен bonding driver (`CONFIG_BONDING`). Используйте generic kernel
Debian 13, а не минимальный/custom kernel без этих возможностей. Если команда
завершается с `RTNETLINK answers: Operation not supported`, это ограничение
kernel, а не успешный запуск лабораторной; проверьте `modprobe bridge`,
`modprobe 8021q` и `modprobe bonding` и повторите сценарий.

## Вариант и запуск

В `config/lab.env` укажите две последние цифры номера зачетной книжки:

```bash
LAB_VARIANT=07
```

Можно переопределить вариант без изменения файла:

```bash
sudo env LAB_VARIANT=07 bash labs/lab01.sh
```

Примеры запуска всех работ:

```bash
# Расчеты IPv4 и IPv6 не требуют root.
LAB_VARIANT=07 bash labs/lab08.sh
LAB_VARIANT=07 bash labs/lab11.sh

# Настройка namespaces требует root.
sudo env LAB_VARIANT=07 bash labs/lab02.sh
sudo env LAB_VARIANT=07 bash labs/lab03.sh
sudo env LAB_VARIANT=07 bash labs/lab04.sh
sudo env LAB_VARIANT=07 bash labs/lab05.sh
sudo env LAB_VARIANT=07 bash labs/lab06.sh
sudo env LAB_VARIANT=07 bash labs/lab07.sh
sudo env LAB_VARIANT=07 bash labs/lab09.sh
sudo env LAB_VARIANT=07 bash labs/lab10.sh
sudo env LAB_VARIANT=07 bash labs/lab10-relay.sh
sudo env LAB_VARIANT=07 bash labs/lab12.sh
# Optional end-to-end IA_PD extension (wide-dhcpv6-server is installed above):
sudo env LAB_VARIANT=07 bash labs/lab12-pd.sh
```

Для интерактивного изучения оставьте namespaces после завершения скрипта:

```bash
sudo env LAB_VARIANT=07 LAB_KEEP=1 bash labs/lab04.sh
ip netns list
# После просмотра:
sudo bash labs/cleanup.sh 04
```

При следующем запуске того же номера лабораторной старые namespaces этого
набора автоматически удаляются. По умолчанию после работы скрипт сам удаляет
свои namespaces и временные файлы.

## Соответствие лабораторным работам

| № | Скрипт | Реализация в Debian | Ограничение адаптации |
|---|--------|---------------------|------------------------|
| 1 | `lab01.sh` | CLI Linux, IP/MAC/маршруты, локальный файл конфигурации | Пароли, console/AUX/VTY и `write memory` показаны безопасными аналогами; host-настройки не изменяются |
| 2 | `lab02.sh` | veth, Ethernet, IP/MAC, ping; bridge как логический аналог hub | Медный/оптический кабель, V.35 DCE/DTE и реальные hub/repeater требуют hardware |
| 3 | `lab03.sh` | Linux bridge, MAC table, ARP, ping, switch SVI; необязательный isolated discovery через `lldpd -c` | Команды Cisco IOS CDP задокументированы; `lldpd` не воспроизводит Cisco CLI |
| 4 | `lab04.sh` | 802.1Q access и trunk на двух Linux bridges | — |
| 5 | `lab05.sh` | Статическая синхронизация VLAN и явные trunk | VTP/DTP — проприетарные Cisco протоколы, не эмулируются |
| 6 | `lab06.sh` | STP/RSTP на трех bridges, root priority, bridge guard | Rapid PVST+ и точные PortFast/BPDU Guard команды Cisco отсутствуют |
| 7 | `lab07.sh` | Static bonding и LACP (`802.3ad`) | PAgP — проприетарный Cisco протокол |
| 8 | `lab08.sh`, `lab08.py` | Расчеты IPv4, маски, диапазоны и субнеттинг | Не требует root |
| 9 | `lab09.sh` | Router-on-a-stick между VLAN2–VLAN4 | — |
| 10 | `lab10.sh` | DHCPv4 через dnsmasq для одной и нескольких VLAN | — |
| 10+ | `lab10-relay.sh` | Central DHCP server + `dhcrelay` | Нужен отдельный запуск после `install.sh` |
| 11 | `lab11.sh`, `lab11.py` | IPv6 compression/expansion, субнеттинг, EUI-64 | Не требует root |
| 12 | `lab12.sh` | SLAAC, stateless DHCPv6 и stateful IA_NA через dnsmasq; router — lab DNS endpoint | dnsmasq сам по себе не делегирует префиксы |
| 12+ | `lab12-pd.sh` | wide-dhcpv6-server + ISC dhclient IA_PD + downstream SLAAC/DNS | Нужна поддержка mount namespace; server state изолирован в private tmpfs |

`lab12-pd.sh` запускайте отдельно от `lab12.sh`: оба набора используют префикс
namespace `l12_`, поэтому следующий запуск очищает namespaces предыдущего набора.
Сервер IA_PD использует private mount namespace и tmpfs для `/var/lib/dhcpv6`;
на host VM не создаются и не изменяются его DUID/lease files.

## Отчеты

Вывод скриптов можно сохранить в отчет:

```bash
mkdir -p reports
LAB_VARIANT=07 bash labs/lab08.sh | tee reports/lab08-07.txt
sudo env LAB_VARIANT=07 bash labs/lab04.sh | tee reports/lab04-07.txt
```

В выводе находятся адреса, маршруты, ARP/MAC-таблицы, VLAN table, STP state,
bonding state и DHCP leases. Для physical layer запишите отдельно тип кабеля,
скорость, duplex и DCE/DTE — эти параметры veth не моделирует.

## Безопасность и очистка

- Все сетевые изменения выполняются только в namespaces `l01_` … `l12_`;
  IA_PD server state additionally uses a private mount namespace.
- Не используйте эти сценарии на production-сети.
- IPv6-префиксы `2001:db8::/32` используются только для документации.
- Не включайте Telnet; для удаленного доступа используйте SSH.
- Для полной очистки:

  ```bash
  sudo bash labs/cleanup.sh
  ```

- Если скрипт завершился с ошибкой, посмотрите `ip netns list` и логи в
  `/tmp/debian-labs-<номер>-*` при `LAB_KEEP=1`.

## Проверка репозитория

```bash
make check
make test
```

`make check` проверяет синтаксис shell/Python; `make test` проверяет расчеты
IPv4/IPv6, EUI-64 и derivation IA_PD без изменения сети.
