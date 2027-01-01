# HANDOFF — fbsd-clone (шаблон FreeBSD-хостинга: Ansible + poudriere)

Обновлено: 2026-12-30. Проект: **воспроизвести эталонный хост `web` на новой VM**
(Terraform, Timeweb) через Ansible-роль + собственные пакеты из poudriere.

---

## 1. Что делаем (и что НЕ делаем)

**Цель:** «абстрактный шаблон» — Ansible-роль, которая на чистой FreeBSD 14.3 VM
поднимает тот же стек, что на эталоне `web.furgon-center.ru` (jail): Apache 2.4 +
mod_php 8.3 (ZTS) + MySQL 8.4 + PHP-расширения + TLS (certbot) + изолированный
vhost с Basic Auth / noindex / CSP.

**Решения владельца (зафиксировано):**

| вопрос | решение |
|---|---|
| Цель | VM на Timeweb, создаётся Terraform'ом; **standalone FreeBSD**, не jail |
| Эталон `web` | рабочий сервер, только чтение; ничего не менять/не перезапускать без прямой команды |
| WordPress | **не наша задача** — ставим только софт под него (платформа) |
| MySQL | шаблонный: БД/пользователь с типовым именем (не `uralkm`), гранты только на свою БД |
| TLS | на цели — **certbot внутри хоста** (`security/py-certbot` + `security/py-certbot-apache`); на эталоне продление вне jail — вынужденная мера |
| Пакеты | собирать **poudriere** на отдельной bhyve-VM (поднимает владелец сам), цель забирает готовые `.pkg` из репозитория |
| Секреты | в отчёты/файлы не пишем; генерация на цели — решаем по ходу |

---

## 2. Эталон `web.furgon-center.ru` (снимок)

Доступ: `ai@web.furgon-center.ru` (пароль у владельца; `ai` в `wheel`,
root — через `su` в PTY). Подробности — `snapshot/web/SUMMARY.md`.

Ключевое (для шаблона):
- FreeBSD 14.3-RELEASE-p16 amd64, **jail** на ZFS (`zdata/home/jail/web`, 200G/18G), 48 CPU.
- 292 пакета (`pkg info | wc -l`), 291 уникальный origin → `pkglist.txt`.
- `apache24-2.4.68` (MPM worker) + `mod_php` (`php_module`), `php83-8.3.33` ZTS + 33 расширения,
  `mysql84-server-8.4.11_3` (MySQL 8.4 LTS), ImageMagick7-nox11, gd, ffmpeg, …
- `/var/db/ports/*/options` — 11 файлов опций; важное: `lang/php83` + `www/mod_php83`
  с **ZTS + EMBED** (не дефолт), `apache24` с `MPM_WORKER + HTTP2 + PROXY…`,
  `graphics/gd` без XPM/HEIF/AVIF/FONTCONFIG/RAQM.
  (`lang/php84*`, `www/mod_php84` — осиротевшие файлы, php84 не установлен.)
- PHP-конфиг: `php.ini` **нет**, всё в `/usr/local/etc/php/*.ini` (ext-*.ini одноstroke
  `extension=….so`), плюс `zz-uralkm-demo.ini` (лимиты 512M/128M/5000/300, disable_functions/classes)
  и добавленный нами `zzz-timezone.ini` (`date.timezone=Europe/Moscow`).
- Apache: `httpd.conf` = sample + модули (socache_shmcb, ssl, userdir, rewrite, php_module) +
  `ExtendedStatus On` + `Protocols h2 h2c http/1.1`; vhost 80 → redirect; vhost 443 на IP;
  `Includes/zz-uralkm-demo.conf` — Basic Auth, CSP, `X-Robots-Tag: noindex`, deny-правила,
  `php_admin_flag engine Off` в uploads, ACME challenge.
- MySQL: по сути дефолт (my.cnf нет): utf8mb4 / utf8mb4_0900_ai_ci, sql_mode дефолтный 8.4,
  max_connections 151, innodb_buffer_pool 128M, log_bin 1, `time_zone=SYSTEM` (MSK после рестарта).
- Гранты: `GRANT USAGE ON *.*` + `GRANT ALL ON \`uralkm\`.* TO \`uralkm\`@\`localhost\``.
- TLS: certbot (вне jail), `/usr/local/etc/letsencrypt/{live,archive}/test.uralkm.ru`, LE, до 13.03.2027.
- Cron: `/etc/cron.d/uralkm_catalog_test` (ежеминутно, от www) — сайтовый, к платформе отношения не имеет.
- Пользователи: `uralkm` (1001, gid 0 wheel, /home/uralkm, csh), `www` (80), `mysql` (88), `ai` (1002).
- Дерево портов эталона: git, HEAD `60b638008946a5c6bd7cfe7a10ba93639a04e673`; `/usr/src` нет.

### Что на эталоне менялось в сессии 14.12 (по прямой команде)
1. `tzsetup -s Europe/Moscow`
2. `/usr/local/etc/php/zzz-timezone.ini` (`date.timezone = Europe/Moscow`)
3. рестарт `mysql-server` (NOW() → MSK)
4. `ai` добавлен в `wheel` (владелец)
5. **сторож сертификата**: `/usr/local/sbin/cert-watch-apache.sh` + `/etc/cron.d/cert_watch`
   (`*/5 * * * * root …`), состояние `/var/db/cert-watch/test.uralkm.ru.sha256`.
   При изменении отпечатка cert → `httpd -t` → `rc.d/apache24 restart`.
   **graceful на этом хосте сломан** (Apache после SIGUSR1 не поднимается) — только restart.

---

## 3. Файлы у меня (workspace/fbsd-clone)

```
HANDOFF.md                       этот файл
pkglist.txt                      291 origin с эталона (для poudriere bulk)
scripts/collect_stage1.sh        сбор без root (система, pkg, конфиги)
scripts/collect_stage2.sh        сбор под root (mysql/wp-config/apache/логи)
scripts/stage2..4_cmds.txt       списки коротких root-команд (PTY-сессии)
scripts/cert-watch-apache.sh     сторож сертификата (эталон)
scripts/cron-cert-watch          cron-файл сторожа
snapshot/web/stage1..4.txt       сырые данные эталона
snapshot/web/SUMMARY.md          разбор эталона (главный документ по фактам)
```

Заметки по доступу/работе:
- `sshpass -e ssh ai@web…` ; root через `su -m root` в PTY (`script -q /dev/null`), пароль в stdin
  маленькими порциями со `sleep` (без паузы `su` съедает пароль как `^D` → `su: Sorry`).
- В PTY строка команды ограничена ~1 КБ (`MAX_CANON`): длинные скрипты гнать файлами через
  `b64decode -r` (FreeBSD `b64decode` без `-r` требует `begin-base64`-заголовок) или по одной
  короткой команде.
- `/var/log/cron` ещё в UTC (syslogd закэшировал зону до `tzsetup`); после рестарта syslogd будет MSK.
- На эталоне есть `sudo` для `ai`, но только `NOPASSWD: smartctl` (читать — не админ).

---

## 4. План: bhyve-VM под сборку пакетов (poudriere)

**Вводные (ждутся от владельца):** хост (имя/IP, FreeBSD версия), сеть (bridge/NIC/tap),
диск/ZFS-датасет, RAM/vCPU, версия FreeBSD внутри VM, как заходить (SSH ключ/пользователь).

### 4.1. На хосте bhyve (владелец, руками)

```sh
# 1) модуль vmm
kldload vmm
kldstat | grep vmm
sysrc kld_list+=" vmm"          # чтобы грузился после ребута (или vmm_load="YES" в loader.conf)

# 2) место на ZFS (пример; имя пула/датасета — по факту)
zfs create -o compression=zstd -o atime=off <POOL>/vm
zfs create -V 200G -o compression=zstd -o volmode=dev -o sparse <POOL>/vm/poudriere   # диск VM (zvol)

# 3) vm-bhyve (проще, чем руками; пакет sysutils/vm-bhyve + sysutils/bhyve-firmware для UEFI)
pkg install -y vm-bhyve bhyve-firmware
sysrc vm_enable=YES
sysrc vm_dir="zfs:<POOL>/vm"
vm init

# 4) сеть: brige через vm-bhyve (хост-сеть не меняем, кроме добавления NIC в bridge)
vm switch create public
vm switch add public <NIC>       # igb0 / re0 / em0 — реальное имя
vm switch list

# 5) образ гостя (FreeBSD 14.3-RELEASE; облачный образ)
vm img https://download.freebsd.org/releases/VM-IMAGES/14.3-RELEASE/amd64/Latest/FreeBSD-14.3-RELEASE-amd64-BASIC-CLOUDINIT-ufs.qcow2.xz

# 6) конфиг VM: /vm_dir/poudriere/poudriere.conf (минимум)
#    loader="uefi"            # или "bhyveload" для UFS-образа
#    graphics="no"
#    cpu=8
#    memory="16G"
#    network0_type="virtio-net"
#    network0_switch="public"
#    disk0_type="virtio-blk"
#    disk0_name="disk0.img"   # или zvol
#    disk0_dev="custom"
#    uuid=<uuidgen>
#    network0_mac="<сгенерированный MAC из диапазона vm-bhyve>"

# 7) запуск / консоль / автозапуск
vm start poudriere
vm console poudriere              # выход из консоли: Ctrl-] (или ~ Ctrl-D)
vm list ; vm status poudriere
sysrc vm_list="poudriere"         # автозапуск при ребуте (по желанию)
```

Альтернатива без vm-bhyve: `bhyve -A -H -P -S -c 8 -m 16G -s 0:0,hostbridge
-s 31,lpc -l com1,stdio -s 3:0,virtio-blk,<zvol> -s 4:0,virtio-net,tapN
-s 29,fbuf,tcp=0.0.0.0:5900,w=1024,h=768 -l bootrom,/usr/local/share/uefi-firmware/BHYVE_UEFI.fd <name>`
+ `bhyveload`/`uefi` — но vm-bhyve экономит кучу ручной работы.

### 4.2. Внутри VM (poudriere) — после того как доступ выдан мне

```sh
pkg bootstrap -y ; pkg update
pkg install -y poudriere git nginx
# /usr/local/etc/poudriere.conf:
#   ZPOOL=zroot (или NO_ZFS=yes — тогда nullfs/tmpfs)
#   FREEBSD_HOST=https://download.FreeBSD.org
#   BASEFS=/usr/local/poudriere
#   RESOLV_CONF=/etc/resolv.conf
# jail одной версии с эталоном:
poudriere jail -c -j 143amd64 -v 14.3-RELEASE
# дерево портов — тот же коммит, что эталон (60b638008946a5c6bd7cfe7a10ba93639a04e673):
poudriere ports -c -p ref
# (затем в /usr/local/poudriere/ports/ref сделать git checkout нужного коммита; проверить,
#  что дерево именно гитовое — `poudriere ports -c -p ref -m git+https://git.FreeBSD.org/ports.git`)
# опции портов = копия /var/db/ports эталона:
#   tar czf web-ports-options.tgz -C /var/db/ports .           (на web, чтение)
#   tar xzf web-ports-options.tgz -C /usr/local/etc/poudriere.d/ref-options/
# список портов: pkglist.txt (291 origin; лежит в fbsd-clone/)
poudriere bulk -j 143amd64 -p ref -f /usr/local/etc/poudriere.d/pkglist -J 8
# готовый репозиторий — /usr/local/poudriere/data/packages/… (путь poudriere печатает в конце);
# отдать по HTTP (nginx root), на цели в pkg repo: mirror_type "none", signature_type "none"
```

---

## 5. Открытые вопросы (ждут ответов владельца)

1. **Набор пакетов на цели**: минимальный (apache24, php83 + 30 расширений, mysql84, certbot…)
   или все 291 origin из `pkglist.txt`?
2. **Метод**: poudriere-репозиторий (бинарники с нашими опциями) или pkg-пакеты FreeBSD?
   (php83 в эталоне собран с ZTS+EMBED — не дефолт; готовый pkg-бинарь FreeBSD не совпадёт).
3. **Имена шаблонных сущностей**: предлагаю `site=<имя>` → БД `<site>_db`, юзер `<site>_usr`,
   unix-пользователь `<site>`, каталог `/home/<site>/public_html`, логи `/home/<site>/www_log`.
4. **WP-CLI**: в требованиях есть, на эталоне отсутствует — ставить в шаблон?
5. **Секреты**: генерировать на цели (vault) или переносить с эталона?
6. **Certbot в роли**: ставим `py311-certbot` + `py311-certbot-apache`, challenge = webroot
   (`.well-known/acme-challenge`) или DNS? Нужен ли выпуск в роли или только установка + deploy-hook?
7. **Осиротевшие опции php84** — не берём (подтверждено).

---

## 6. Ближайшие шаги

1. Владелец поднимает bhyve-VM (см. §4.1), даёт доступ.
2. Я: поднимаю poudriere, переношу опции с эталона, собираю `pkglist.txt`, публикую репозиторий.
3. Пишу Ansible-роль (после ответов §5): базовая FreeBSD → pkg repo → пакеты → Apache/PHP/MySQL →
   vhost (Basic Auth, noindex, CSP, TLS) → certbot + deploy-hook → юзер/каталоги/БД.
4. Проверка на чистой VM + сверка с эталоном (diff снимков).

---

## 7. bhyve-сборщик «master» (freebsd.furgon-center.ru) — ход работ 30.12.2026

Хост bhyve: **freebsd.furgon-center.ru** — FreeBSD 14.3-RELEASE-p16, 2× Xeon E5-2697v2
(24C/48T), 384 GB RAM (24×16GB DDR3). Доступа по SSH у меня нет — всё делает владелец руками;
я даю команды. **Решение: гостя ставим на FreeBSD 15.2** (дальше хост новее — джейлы poudriere
могут быть 14.x и 15.x; наоборот нельзя). poudriere-джейл под цель выберем потом
(цель, Timeweb: 14.x или 15.x — ещё решается).

### Сеть

- `ext` — VLAN 3054 (parent `out`), IP `83.242.170.130/27` + 19 `/32`-алиасов;
  **`ext` в `bridge0`** вместе с `epair0a`, `epair1a` (jail'ы).
- Под мастера взят **83.242.170.157** — проверено: был занят только host-wide демонами
  (`named` :53, `ntpd` :123 — биндятся на все адреса), в pf только `pass`-правила,
  `rdr`/`nat` нет, DNS: ttm-part.ru → 31.134.165.194 (уже не наш), part.ttm-part.ru — A нет.
  Снят с `ext`: `ifconfig ext inet 83.242.170.157 -alias`; в `/etc/rc.conf` строка
  `ifconfig_ext_alias20` закомментирована.
- План гостя: `vtnet0` = 83.242.170.157, маска /27, gw 83.242.170.129, DNS 83.242.170.130.

### Что сделано на хосте

| шаг | состояние |
|---|---|
| `kldload vmm` | загружен; в `/boot/loader.conf` добавлено `vmm_load="YES"` (там же `ipfw_load="YES"`) |
| порты: `sysutils/vm-bhyve` | 1.6.2 из портов; опции: `BHYVE_FIRMWARE=on`, `GRUB2_BHYVE=on`, `EXAMPLES=on`, `TMUX=off` |
| зависимости | `bhyve-firmware-1.0_2`, `grub2-bhyve-0.40_11`; по пути собрались gcc13/binutils (edk2). |
| грабли | `dtc` упал на `libyaml.so` — поставили `textproc/libyaml` отдельно (`make install clean BATCH=yes`), потом сборка пошла |
| rc.conf | `vm_enable=YES`, `vm_dir="zfs:zdata/home/bhyve"` |
| `vm init` | выполнен (в `/home/bhyve` появились `.config .img .iso .templates`) |
| switch | `vm switch create -t manual -b bridge0 public` → `vm switch list`: `public manual bridge0` (мост не меняется; tap добавляется при `vm start`) |
| ZFS | `zdata/home/bhyve` (quota=500G, наследует zstd-7 от zdata); гость: `zdata/home/bhyve/master` + zvol `…/master/disk0` (sparse, 200G) |
| шаблон | `/home/bhyve/.templates/poudriere.conf`: `guest=freebsd`, `loader=bhyveload`, `cpu=16`, `memory="32G"`, `network0_type=virtio-net`, `network0_switch=public`, `disk0_type=virtio-blk`, `disk0_name=disk0`, `disk0_dev=sparse-zvol` |
| `vm create -t poudriere -s 200G master` | создан (MAC 58:9c:fc:06:39:9b); до этого упало `dataset already exists` — пришлось `zfs destroy` заранее созданный пустой датасет `zdata/home/bhyve/master` (vm-bhyve создаёт его сам) |
| ISO | `vm iso …/ISO-IMAGES/15.2/FreeBSD-15.2-RELEASE-amd64-disc1.iso` → `/home/bhyve/.iso/` (1281 МБ) |
| установка | `vm install master FreeBSD-15.2-RELEASE-amd64-disc1.iso` → `vm console master` → bsdinstall (на момент записи — экран Welcome) |

### Что вводить в bsdinstall

hostname `master.furgon-center.ru`; Distribution — по умолчанию; Partitioning — **Auto (ZFS) →
Stripe → `vtbd0`**; сеть `vtnet0`: static 83.242.170.157 / 255.255.255.224 / gw 83.242.170.129 /
DNS 83.242.170.130; sshd — YES; root-пароль; пользователь (например `ai`, в `wheel`); Reboot.

### Что дальше (после установки гостя)

1. Внутри гостя: `pkg bootstrap`, поставить poudriere (из портов или pkg — решить),
   `poudriere.conf`, джейл(ы) (14.5 / 15.2 по цели), ports tree, опции с эталона
   (`/var/db/ports` с web → `<set>-options/`), `pkglist.txt` (291 origin), `poudriere bulk`.
2. Отдать репозиторий (локально/копированием на цель), проверить установку пакетов на цели.
3. Дальше — Ansible-роль (см. §5–6).

### Ссылки

- `pkglist.txt` — 291 origin с эталона (список для bulk).
- `snapshot/web/SUMMARY.md` — разбор эталона (Apache/PHP/MySQL/порты-опции).

---

## 8. Гость `master` (сборщик) — доступ и состояние на 30.12.2026 ~17:20

### Доступ

- **SSH**: `ssh -i ~/.ssh/id_ed25519_master root@83.242.170.157` (ключ ed25519 `openterminal-master-builder`,
  приватный — `~/.ssh/id_ed25519_master` в этом jail; в госте ключ в `/root/.ssh/authorized_keys`,
  в `/etc/ssh/sshd_config`: `PermitRootLogin prohibit-password` (заменили `#PermitRootLogin no`), `service sshd reload`).
- Консоль: на хосте `vm console master` (cu, выход `~.`); `vm stop/poweroff master` при необходимости.
- Ещё раз: на bhyve-хост (`freebsd.furgon-center.ru`) у меня SSH **нет** — там всё делает владелец;
  на `web` доступ `ai@web.furgon-center.ru` (пароль у владельца, через sshpass).

### Что установлено в госте (FreeBSD 15.2-RELEASE, GENERIC, releng/15.2-n286809)

- zpool `zroot` 197G (занято ~10.6G), 16 CPU, 32G RAM, swap 2G; сеть: vtnet0 = 83.242.170.157/27,
  gw 83.242.170.129, DNS 83.242.170.130 (hostname master.furgon-center.ru).
- Установка: Distribution Sets, Auto ZFS (Stripe, vtbd0, GPT (BIOS), 4K=YES, compression=off, atime=off),
  hardening и доп. пользователи — не выбирались. В процессе установки bsdinstall не увидел наборы
  на CD (bhyve) → поставил по сети с download.freebsd.org (Main Site GeoDNS).
- `pkg` 2.9.2 (bootstrap), `poudriere`, `git` — из pkg (FreeBSD:15:amd64/quarterly).

### poudriere

- `/usr/local/etc/poudriere.conf`: `ZPOOL=zroot`, `FREEBSD_HOST=https://download.freebsd.org`,
  `BASEFS=/usr/local/poudriere`, `USE_TMPFS=no` (32G RAM; при 12 джобах tmpfs рискует),
  `DISTFILES_CACHE=/usr/local/poudriere/distfiles`, `RESOLV_CONF=/etc/resolv.conf`, `USE_PORTLINT=no`.
- jail `152amd64` = 15.2-RELEASE (amd64): `poudriere jail -c -j 152amd64 -v 15.2-RELEASE -a amd64`.
- ports tree `ref`: `poudriere ports -c -p ref -m git+https -B main` (простой `-m git` не сработал —
  git:// ФТП-протокол закрыт). HEAD на 30.12: `0c0cde0503afcaf0cb59373c8dd93a69c080785d`.
- опции: `/usr/local/etc/poudriere.d/152amd64-options/` ← копия `/var/db/ports` эталона (13 каталогов).
- список портов: `/usr/local/etc/poudriere.d/pkglist` (292 origin'а = все пакеты эталона; взято с `web`).
- дымовой тест: `poudriere bulk -j 152amd64 -p ref -f /tmp/smoke -J 4` (pkg, samurai, muon, pkgconf) — ок.
- **полная сборка** (в фоне): `nohup poudriere bulk -j 152amd64 -p ref -f /usr/local/etc/poudriere.d/pkglist -J 12 > /root/bulk-152amd64-ref.log 2>&1 &`
  - на 17:20: очередь 437 портов (292 origin'а + зависимости), идёт, занимает ~10G;
  - репозиторий: `/usr/local/poudriere/data/packages/152amd64-ref/` (All/ Latest/ meta.conf data.pkg);
  - логи: `/usr/local/poudriere/data/logs/bulk/152amd64-ref/<timestamp>/`.

### Дальше

1. Дождаться конца сборки; посмотреть объём и состав репозитория.
2. **Ansible-роль + наш pkg-репозиторий** — развернуть тестовый сервер (цель — Timeweb VM; версия цели
   ещё не выбрана; если 14.x — нужен джейл 14.x).
3. Потом — остальные версии (14.3/14.4/14.5, 15.0/15.1) по мере надобности.

---

## 9. Вечер 30.12.2026: сборка, фиксы, аудит, git

### Сборка 15.2 (152amd64)
- `pkglist` (292 origin) развернулся в **437 портов** с зависимостями; идёт ~6 часов.
- Упали 3 порта: `php83-pdo_mysql`, `php83-pdo_sqlite`, `php83-xmlreader` — «depends on file:
  /usr/local/lib/php/20230831/pdo.so — not found». Причина: `Mk/Uses/php.mk` определяет суффикс
  `-zts` у `PHP_EXT_DIR` по наличию `httpd`/MPM в сборочном окружении; `php83-pdo` собрался с
  `-zts`, а эти — без. Официальная рекомендация из php.mk: для poudriere с ZTS — прописать
  `WITH_MPM=...` в make.conf.
- **Фикс:** `/usr/local/etc/poudriere.d/make.conf` → `WITH_MPM=worker` (общий для ВСЕХ джейлов).
- `/root/build-fix152.sh` (nohup) — после конца цепочки перезапускает 152amd64 (добьёт 3 упавших).
- Самые долгие порты: `rust-1.100.1`, `llvm19`, `llvm23`, `gcc14`, `mysql84-server` (по 2–4 ч каждый).

### Цепочка остальных версий
- `/root/build-rest.sh` (nohup, лог `/root/build-rest.log`): ждёт конца 152 → **143 → 144 → 145 → 150 → 151**;
  копирует `<jail>-options` из `152amd64-options`, `poudriere bulk -J 12`, при свободном <30G — стоп.
- Джейлы: `143amd64` 14.3-RELEASE-p16 (pkgbase `base_release_3`), `144amd64` 14.4-RELEASE-p14 (http),
  `152amd64` 15.2-RELEASE (http). Ещё будут `145amd64` (14.5), `150amd64` (15, pkgbase `base_release_0`),
  `151amd64` (15.1).
- Место: `zroot` 197G — занято ~56–61G (28%), свободно ~140G; `/root/space.log` пишется каждые 10 мин.

### Прочее
- `mc` 4.8.33 (SUBSHELL=off — опции эталона `misc_mc` в `/var/db/ports/misc_mc/options`) и
  `htop` 3.5.3 — собраны из портов на мастере (не в джейле).
- Аудит `web`: см. `audit-web-20261230.md` (UID-коллизия ighor=1001=uralkm, права поправлены).
- Git: **https://github.com/ighor13/WebServer** (master). Deploy key `~/.ssh/id_ed25519_webserver`
  (алиас `github-webserver` в `~/.ssh/config`), remote `git@github-webserver:ighor13/WebServer.git`.
  Коммит `b0c2d94`. ⚠️ был инцидент: в stage2.txt попал хэш пароля uralkm — вычищено amend+force-push;
  старый коммит `1656f0a` мог осесть в reflog → рекомендуется сменить пароль uralkm в джейле.

---

## 10. 01.01.2027 — результаты ночной сборки, фиксы, flavor

### Что сделано/найдено за ночь
- **152amd64 (15.2) ГОТОВО** 00:36: репозиторий `152amd64-ref` — 441 пакет (после рестарта с `ALLOW_MAKE_JOBS`,
  пакеты из `.building` подхватились — «Using packages from previously failed, or uncommitted, build»).
- `build-rest2.sh` повёл цепочку дальше: **144amd64 (14.4) идёт** (llvm19 в конце), затем 145 → 150 → 151 → refix 152.
- **143amd64 (14.3) упал за 22 с**: `Ports Collection support for your FreeBSD version has ended`
  (14.3 EOL, ports tree main её не поддерживает) → добавлен `ALLOW_UNSUPPORTED_SYSTEM=yes`
  в `/usr/local/etc/poudriere.d/143amd64-make.conf`; повтор — в `post-all2.sh` (после `ALL2 DONE`).
- **Настройки (важно):**
  - `poudriere.conf`: `ALLOW_MAKE_JOBS=yes` (без него poudriere пишет `DISABLE_MAKE_JOBS=poudriere` →
    MAKE_JOBS_NUMBER=1 → llvm/rust по 13–21 ч; со включением llvm19 ~4-9ч).
  - `poudriere.d/make.conf` (общий для всех джейлов): `WITH_MPM=worker`, `MAKE_JOBS_NUMBER=4`.
    (`WITH_MPM` — из php.mk: при poudriere+ZTS нужен, иначе PHP_EXT_DIR без `-zts` → 3 php83-фейла.)
  - `poudriere.d/143amd64-make.conf`: `ALLOW_UNSUPPORTED_SYSTEM=yes` (только 14.3).
- **Flavor-баг**: `pkg query '%o'` на эталоне отдаёт origin без flavor → в pkglist попало
  `graphics/ImageMagick7`, `graphics/libwmf`, `graphics/pecl-imagick` без вкуса → собрались
  `ImageMagick7` (X11), `libwmf`, `php85-pecl-imagick` вместо `*-nox11`/`php83-pecl-imagick`.
  Исправлено в pkglist: `graphics/ImageMagick7@nox11`, `graphics/libwmf@nox11`, `graphics/pecl-imagick@php83`
  (коммит `a254c8e`). 152 подхватит на шаге «refix», 144 — в `post-all2.sh`.
  (ещё различие: `py312-Babel`→`py312-babel` — переименование в портах, не проблема)

### Скрипты/логи на мастере
- `/root/build-rest2.sh` → `/root/build-rest2.log` (маркер `ALL2 DONE`): 152 → 143 → 144 → 145 → 150 → 151 → refix 152.
- `/root/post-all2.sh` → `/root/post-all2.log` (маркер `POST2 DONE`): после ALL2 DONE — bulk 144 (flavor) → bulk 143 (retry).
- `/root/space.log` — zpool alloc/free каждые 10 мин. `/root/bulk-*.log` — старые логи.
- Джейлы: 152amd64 (15.2), 143amd64 (14.3-p16, pkgbase), 144amd64 (14.4-p14); 145/150/151 создаст build-rest2.
- Место на 01.01 11:00: zroot 197G, занято 43.5G (22%), свободно 154G.
- Git: `b0c2d94` (init) → `7ecef25` (HANDOFF вечер) → `a254c8e` (flavor-фикс pkglist).

### Что осталось
1. Дождаться `ALL2 DONE` → потом `POST2 DONE` (144-флейвор, 143-retry).
2. После всего — проверить наборы: счётчики пакетов должны быть ~441/442 у каждой версии;
   при желании удалить из репозиториев «неправильные» flavor-пакеты (`ImageMagick7-7*`, `libwmf-0*`,
   `php85-pecl-imagick-*`) и перегенерировать мету (`poudriere bulk` — быстро).
3. Дальше — Ansible-роль (ещё не начата) + развёртывание тестового сервера из нашего репо.
