# Снимок эталона: web.furgon-center.ru

Собран **только чтением**: `cat`/`ls`/`pkg`/`php -i`/`SHOW`/`SELECT`.
На сервере ничего не изменялось, не устанавливалось и не перезапускалось.
Сырые данные: `stage1.txt` (без root), `stage2.txt` (root), `stage3.txt` (root, добор).

## 1. Платформа

| | |
|---|---|
| ОС | FreeBSD 14.3-RELEASE-p16 (releng/14.3-n271546…, CUSTOM), amd64 |
| Тип | **jail** (`security.jail.jailed=1`), узел `web.furgon-center.ru` |
| Диск | ZFS-датасет `zdata/home/jail/web`: 200G, занято 18G (9%), свободно 182G |
| CPU | 48 (хостовые) |
| Сеть | `epair0b` 83.242.170.131/27, gw 83.242.170.129 |
| Uptime | 104 дня |
| Часовой пояс | MSK (поставлен в этой сессии: `tzsetup -s Europe/Moscow`) |

## 2. Пакеты: 314 установлено

Ключевые:
- `apache24-2.4.68` (MPM worker, mod_php = `php_module`), `ap24-mod_fastcgi-2.4.7.1`
- `php83-8.3.33` (ZTS) + 33 пакета `php83-*`: `bcmath bz2 calendar ctype curl dom exif
  fileinfo filter gd gettext iconv imap intl mbstring mysqli opcache pdo pdo_mysql
  pdo_sqlite pecl-imagick phar posix session simplexml sqlite3 tokenizer xml xmlreader
  xmlwriter zip` — то есть весьRequired-набор из ТЗ + сверх того (`imap`, `pdo_sqlite`, …)
- `mysql84-server-8.4.11_3` + `mysql84-client-8.4.11` (то есть **MySQL 8.4 LTS**, как в ТЗ)
- `ImageMagick7-nox11-7.1.2.25_1`, `libgd`, `ffmpeg`, `ghostscript10`, `gcc14`, `git`, `bash`, `htop`, …

Репозитории pkg: штатные `FreeBSD-ports` + `FreeBSD-kmods` (quarterly), `pkg 2.7.5`.
Дерево портов: `/usr/ports` — git checkout, HEAD `60b638008946a5c6bd7cfe7a10ba93639a04e673`.
Дерево `/usr/src` — отсутствует.

### Опции сборки (make config) — `/var/db/ports/*/options`, 11 файлов
`graphics_gd`, `graphics_ImageMagick7`, `graphics_php83-gd`, `lang_php83-extensions`,
`lang_php83`, `lang_php84-extensions`, `lang_php84`, `misc_mc`, `www_apache24`,
`www_mod_php83`, `www_mod_php84`.

Содержимое всех 11 файлов (включая `OPTIONS_FILE_SET/UNSET`) снято в `stage1.txt`,
а фактические опции собранных пакетов — `pkg query '%Ok'` (в `stage3.txt`, первые 60 строк;
полный список надо снять отдельно — см. «Что нужно дальше»).

## 3. Apache 2.4.68

- Слушает `*:80` и `83.242.170.131:443` (`Listen 80` в `httpd.conf`, `Listen 443` в `extra/httpd-ssl.conf`).
- `IncludeOptional etc/apache24/modules.d/[0-9][0-9][0-9]_*.conf`
- `Include` : `extra/httpd-userdir.conf`, `extra/httpd-vhosts.conf`, `extra/httpd-default.conf`,
  `extra/proxy-html.conf`, `extra/httpd-ssl.conf`, `Includes/*.conf`
- **Vhost 80** (`extra/httpd-vhosts.conf`): `ServerName test.uralkm.ru`, `DocumentRoot /home/uralkm/public_html`,
  `Redirect permanent / https://test.uralkm.ru/`, логи в `/home/uralkm/www_log/`.
- **Vhost 443** (`extra/httpd-ssl.conf`): `83.242.170.131:443`, `ServerName test.uralkm.ru`,
  `SSLEngine on`, `SSLCertificateFile /usr/local/etc/letsencrypt/live/test.uralkm.ru/cert.pem`,
  `SSLCertificateKeyFile …/privkey.pem`, `SSLCertificateChainFile …/fullchain.pem`.
- **`Includes/zz-uralkm-demo.conf`** — вся «обвязка» тестового сайта, тегами `<Directory>`:
  `AllowOverride None`, `Options -Indexes -MultiViews -ExecCGI -Includes`, `DirectoryIndex index.php`;
  **Basic Auth** (`AuthUserFile /usr/local/etc/apache24/uralkm-staging-demo.htpasswd`, `Require valid-user`);
  `X-Robots-Tag "noindex, nofollow, noarchive"`, `X-DNS-Prefetch-Control: off`, `X-Content-Type-Options: nosniff`,
  `Referrer-Policy: same-origin`, инлайновые `Content-Security-Policy` (в т.ч. отдельный CSP для
  `/uralkm-office-map.html` и редактора wp-admin);
  `RewriteEngine On` + правила WP (`^index\.php$ - [L]`, `!-f`, `!-d` → `/index.php [L]`);
  запреты: `.sql .gz .zip .log .ini .env .key .pem .bak`, `wp-config.php`, `wp-cron.php`, `xmlrpc.php`,
  `wp-admin/install|setup-config|upgrade.php`, все php в `wp-admin/includes`, `wp-includes`, `wp-content/plugins`;
  `wp-content/uploads`: `php_admin_flag engine Off` + `FilesMatch .php…` denied;
  `<Location "/.well-known/acme-challenge/">` → `Require all granted`;
  в `wp-admin`: `Require valid-user`, для `post|post-new.php` CSP с `blob:`.
- htpasswd-файл `uralkm-staging-demo.htpasswd` (root:www, 0640): логины `demo`, `ighor` (хеши, не пароли).
- HTTP-заголовок `Server` не режет, `trace` — не трогали; в `httpd.conf` дефолтная конфигурация,
  компилируется `-DNOHTTPACCEPT` (MPM worker, как видно и в `ps`, и в логе).

## 4. PHP 8.3.33

- `php.ini` **отсутствует** (`Loaded Configuration File: (none)`), вся конфигурация —
  conf.d-каталог **`/usr/local/etc/php/*.ini`**: `ext-10-opcache.ini` … `ext-30-xmlreader.ini`,
  `ext-99-disable-mail.ini` (`disable_functions=` — пусто!), а также
  - `zz-uralkm-demo.ini` (сайт-специфичное):
    `memory_limit=512M`, `upload_max_filesize=128M`, `post_max_size=128M`, `max_input_vars=5000`,
    `max_execution_time=300`, `display_errors=Off`, `log_errors=On`, `error_log=/home/uralkm/.uralkm-staging/log/php-error.log`,
    `expose_php=Off`, `allow_url_fopen=Off`, `allow_url_include=Off`,
    `disable_functions=imap_open,imap_reopen,imap_mail,curl_multi_exec,curl_multi_select,
actions…curl_multi_add_handle,fsockopen,pfsockopen,stream_socket_client,stream_socket_server,
socket_connect,socket_create,socket_create_listen,socket_create_pair,socket_sendto,ftp_connect,
ftp_ssl_connect,exec,shell_exec,system,passthru,proc_open,popen,pcntl_exec,dl,putenv,
dns_get_record,gethostbyname,gethostbynamel`,
    `disable_classes=Imagick,SoapClient`, `ffi.enable=Off`
  - `zzz-timezone.ini` — добавлен в этой сессии: `date.timezone = Europe/Moscow`
- PHP-FPM **не используется** (процессов нет), PHP — модуль Apache (`mod_php`, ZTS).
- Работает от пользователя `www` (uid 80).

## 5. MySQL 8.4.11

- `mysqld_safe --basedir=/usr/local --datadir=/var/db/mysql --pid-file=/var/db/mysql/web.furgon-center.ru.pid`
- `my.cnf` в `/var/db/mysql/` нет (в каталоге только `auto.cnf`), отдельного конфига не найдено
- `@@time_zone=SYSTEM`, `@@system_time_zone=MSK` (после рестарта 14.12), `unixtime` совпадает с PHP
- Нет `/root/.my.cnf`; `mysql -u root` без пароля — `Access denied`
- База **`uralkm`**: `DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci`, **81 таблица**
- Пользователь **`uralkm@localhost`** (гранты — не сняты, нужен доступ)
- `sql_mode` (сессия): `ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION`
- Клиентский конфиг сайта: `/home/uralkm/.uralkm-staging/mysql-client.private.cnf` (`protocol=SOCKET`, `default-character-set=utf8mb4`)

## 6. Сайт (для понимания, что обслуживает платформа)

- Докroot `/home/uralkm/public_html` (владелец `uralkm:www`, 0755), WP 7.1, тема `uralkm`,
  20 плагинов (woocommerce, wordpress-seo, contact-form-7, jetpack, acf, code-snippets…), `mu-plugins/`
- `wp-config.php` — генерируемый: берёт секреты из `/home/uralkm/.uralkm-staging/runtime.private.json`
  (`profile/db_name/db_user/db_host/db_password/salts[8]`), проверяет `realpath(__DIR__)`,
  `HTTP_HOST=test.uralkm.ru`, `HTTPS=on`, наличие `READY`-файла; `WP_HOME`/`WP_SITEURL` = `https://test.uralkm.ru`;
  `DISABLE_WP_CRON`, `WP_HTTP_BLOCK_EXTERNAL`, `FORCE_SSL_ADMIN`, `DISALLOW_FILE_MODS`, `WP_DEBUG_LOG`,
  `WP_MEMORY_LIMIT=512M` и т.п.
- Cron: `/etc/cron.d/uralkm_catalog_test` (root-owned): `* * * * * www /usr/local/bin/php -d short_open_tag=1
  -d max_execution_time=50 /usr/local/libexec/uralkm-catalog-scheduler/runner.php`. Root-crontab пуст.
- В `/home/uralkm/.uralkm-staging/` — десятки журнальных каталогов и приватных json (не переносим).
- Пользователи: `uralkm` (uid 1001, gid 0 wheel, `/home/uralkm`, `/bin/csh`), `www` (80), `mysql` (88),
  `ai` (1002, добавлен в wheel в этой сессии).
- TLS: Let's Encrypt, `CN=test.uralkm.ru`, SAN `DNS:test.uralkm.ru`, выдан 13.12.2026, действует до 13.03.2027.
  Клиент ACME (acme.sh/certbot) в jail не найден — вероятно, продление на хосте; уточнить.
- Включённые сервисы (`service -e`): `mysql-server`, `sshd`, `cron`, `inetd`, `apache24`, `syslogd`.
  `sysrc -a`: `apache24_enable=YES`, `mysql_enable=YES`, `sshd_enable=YES`, `inetd_enable=YES`,
  `sendmail_*=NO`, `ifconfig_epair0b=inet 83.242.170.131 netmask 255.255.255.224`, `defaultrouter=83.242.170.129`.
- `sshd_config`: почти дефолт (`AuthorizedKeysFile .ssh/authorized_keys`, `Subsystem sftp`);
  `/root/.ssh` и `/home/ai/.ssh` отсутствуют — вход по паролю.

## 7. Что уже есть в снимке (файлы)

| файл | содержимое |
|---|---|
| `stage1.txt` | система, ZFS, сеть, юзеры, sysrc/rc.conf/sysctl.conf/crontab, `pkg info`, `pkg query`, ABI, `/var/db/ports/*/options` (11 шт. целиком), Apache (`httpd -M/-S`, `httpd.conf`, vhosts, Includes), PHP (`--ini`, `-m`, ini-файлы), mysql version, TLS-каталоги, `/home/uralkm`, логи |
| `stage2.txt` | MySQL (версия, datadir, попытки доступа), docroot + staging, `wp-config.php`, Apache SSL-vhost, htpasswd-логины, пользователи, cron, SSL-сертификат, sshd_config, логи, `service -e`, `sysrc -a`, `ps auxww` |
| `stage3.txt` | `ext-99-disable-mail.ini`, `/etc/cron.d/uralkm_catalog_test`, mysql-client.cnf (пароль скрыт), `SHOW CREATE DATABASE uralkm`, 81 таблица, charset/sql_mode, `Include`-строки `httpd.conf`, `wp-content` (плагины/темы), `pkg query '%Ok'` (начало) |

## 8. Дополнения (stage4)

### PHP-конфиг — как он устроен
`/usr/local/etc/php/ext-*.ini` — стандартные файлы из пакетов, каждый в одну строку:
`extension=bcmath.so`, `extension=curl.so`, … , `zend_extension=opcache.so` (opcache),
`ext-99-disable-mail.ini` → `disable_functions=` (пусто, ничего не отключено).
Единственные «нештатные» файлы: `zz-uralkm-demo.ini` (лимиты + disable_* — см. §4) и
`zzz-timezone.ini` (добавлен в этой сессии).

### MySQL — по сути дефолтная конфигурация (my.cnf отсутствует)
| переменная | значение |
|---|---|
| `@@version` / `@@version_compile_os` | `8.4.11` / `FreeBSD14.3` |
| `@@character_set_server` / `@@collation_server` | `utf8mb4` / `utf8mb4_0900_ai_ci` |
| `@@sql_mode` | `ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION` |
| `@@max_connections` | `151` |
| `@@innodb_buffer_pool_size` | `134217728` (128 MiB) |
| `@@default_storage_engine` | `InnoDB` |
| `@@log_bin` | `1` (binlog включён, `log-bin` не задан — дефолт) |
| `@@lower_case_table_names` | `0` |
| `@@time_zone` / `@@system_time_zone` | `SYSTEM` / `MSK` |
| Гранты `uralkm@localhost` | `GRANT USAGE ON *.*` + `GRANT ALL PRIVILEGES ON \`uralkm\`.*` |

→ для шаблона: MySQL настраивать не нужно (дефолты 8.4 LTS совпадают с ТЗ),
достаточно `CREATE DATABASE <db> CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci` и
`CREATE USER <u>@localhost` + `GRANT ALL ON <db>.* TO <u>@localhost`.

### Apache: что изменено относительно `*.sample` (для шаблона)
`httpd.conf`:
- раскомментированы модули: `socache_shmcb`, `ssl`, `userdir`, `rewrite`
- добавлены: `LoadModule php_module libexec/apache24/libphp.so`,
  `<FilesMatch "\.php$">SetHandler application/x-httpd-php</FilesMatch>`,
  `<FilesMatch "\.phps$">…php-source…</FilesMatch>`, `ExtendedStatus On`, `Protocols h2 h2c http/1.1`
- закомментированы `DocumentRoot`/`<Directory>` по умолчанию (`/usr/local/www/apache24/data`)
`extra/httpd-vhosts.conf` — один vhost на `*:80`: ServerName/ServerAdmin, DocumentRoot,
`Redirect permanent / https://<site>/`, логи в `<home>/www_log/`.
`extra/httpd-ssl.conf` — дефолтный `<VirtualHost _default_:443>` закомментирован,
вместо него `<VirtualHost <IP>:443>` с `SSLEngine on` и тремя путями к сертификатам certbot.
`extra/httpd-default.conf` — без изменений.
`modules.d/` — пусто (только README).

### LetsEncrypt / certbot
- Каталог `/usr/local/etc/letsencrypt/{live,archive}` внутри jail; `accounts/` и `renewal/` **отсутствуют**
  — продление выполняется на хосте (вне jail), в jail лежит только результат (симлинки `live/…` → `archive/<site>/cert2.pem`).
- `live/<site>/README` — фирменный файл **certbot** ⇒ использовался certbot.
- Порт: **`security/py-certbot`** (пакет `py311-certbot`), плагин для Apache — **`security/py-certbot-apache`**
  (`py311-certbot-apache`); альтернатива — `security/acme.sh`.
- В jail проверено: `acme.sh`/`certbot` не установлены.

### Опции сборки портов — что нестандартного
`lang/php83` (+`www/mod_php83`): `ZTS`, `EMBED`, `FPM`, `CGI`, `CLI`, `MYSQLND`, `DTRACE`, `PCRE`,
`LINKTHR`, `IPV6` — ON; `DEBUG`, `PHPDBG`, `NOASLR` — OFF. **ZTS+EMBED — не дефолт**, включены
ради `mod_php`.
`lang/php83-extensions`: набор из 30 расширений (см. выше); выключены `XSL SOAP SODIUM SOCKETS FTP
PCNTL GMP LDAP ODBC PGSQL READLINE SNMP TIDY ZLIB FFI ENCHANT DBA PSPELL SHMOP SYSV* PDO_DBLIB PDO_FIREBIRD
PDO_ODBC PDO_PGSQL`.
`graphics/gd`: `PNG JPEG WEBP TIFF FREETYPE ICONV THREADS` — ON; `XPM HEIF AVIF LIQ FONTCONFIG RAQM` — OFF.
`graphics/php83-gd`: `JIS WEBP X11` — OFF.
`graphics/ImageMagick7`: `nox11`, 30+ опций SET (`16BIT_PIXEL BZIP2 DOCS FFTW FREETYPE HDRI HEIF JBIG JPEG
JPEG2000 JXL LCMS2 LQR LZMA MODULES OPENEXR OPENMP PDF PERL PNG RAW THREADS TIFF WEBP WMF`), `FFMPEG` OFF.
`www/apache24`: `MPM_WORKER` (не PREFORK/EVENT), `HTTP2`, `PROXY` (+ все подмодули), `SSL`, `CGI`, `CGID`,
`DAV`, `STATUS`, `INFO`, `WATCHDOG`, `SED`; выключены `BROTLI LUA LDAP SUEXEC SUEXEC_SYSLOG`.
`misc/mc` — просто установленый Midnight Commander (к шаблону отношения не имеет).
`lang/php84`, `lang/php84-extensions`, `www/mod_php84` — **осиротевшие** файлы опций: php84 не установлен
(в `pkg info` php84 нет). В шаблон не берём.

## 9. Изменения, внесённые в этой сессии (по прямым указаниям)

1. `tzsetup -s Europe/Moscow` — системная таймзона MSK.
2. `/usr/local/etc/php/zzz-timezone.ini` — `date.timezone = Europe/Moscow`.
3. Перезапуск `mysql-server` (чтобы `NOW()` стал MSK, `@@system_time_zone=MSK`).
4. `ai` добавлен в `wheel` (сделано заказчиком).
5. **Сторож сертификата** (сертификаты обновляются вне jail, Apache сам не узнаёт):
   - `/usr/local/sbin/cert-watch-apache.sh` (0755) — сравнивает SHA-256 отпечаток
     `live/<site>/fullchain.pem` с `/var/db/cert-watch/<site>.sha256`; при изменении
     делает `httpd -t` → `rc.d/apache24 restart` → проверяет `status` (при неудаче `start`),
     и только после успеха обновляет отпечаток; лог в syslog с тегом `cert-watch-apache`.
     `DRY_RUN=1` — режим проверки без перезапуска. Первое наблюдение только записывает отпечаток.
     **graceful не используется** — на этом хосте Apache после SIGUSR1 не поднимается.
   - `/etc/cron.d/cert_watch` — `*/5 * * * * root /usr/local/sbin/cert-watch-apache.sh`.
   - `/var/db/cert-watch/test.uralkm.ru.sha256` — текущий отпечаток
     (`CF:E7:A1:86:81:EF:9E:71:85:DB:D2:03:27:CC:AD:A9:BD:04:2E:FE:D8:64:73:2B:FA:7E:1C:54:7F:BD:8D:EA`).
   - Проверено: без изменений — no-op (rc=0); с подменённым отпечатком в DRY_RUN — детектит
     «certificate changed for: test.uralkm.ru»; состояние восстановлено.
   - На целевом хосте это делать не нужно: там certbot будет внутри и достаточно
     `--deploy-hook "service apache24 restart"` (или renewal-hook в `/usr/local/etc/letsencrypt/renewal-hooks/deploy/`).
