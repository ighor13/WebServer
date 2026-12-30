#!/bin/sh
# collect_stage2.sh — READ-ONLY сбор под root (MySQL, wp-config, staging, логи, cron).
# Ничего не пишет и не запускает, только cat/ls/mysql -e SELECT/SHOW.

line() { printf '\n========== %s ==========\n' "$1"; }
try()  { "$@" 2>&1 || true; }

line "MYSQL SERVER"
try mysql --version
try ls -la /var/db/mysql | head -20
try ls -la /root/.my.cnf 2>/dev/null
try mysql -N -e "SELECT VERSION(), @@version_comment, @@sql_mode, @@character_set_server, @@collation_server, @@default_authentication_plugin, @@time_zone, @@system_time_zone" 2>&1 | head -5
try mysql -N -e "SELECT user, host, plugin FROM mysql.user ORDER BY user, host" 2>&1 | head -30
try mysql -N -e "SHOW DATABASES" 2>&1 | head -30
try sh -c 'for d in $(mysql -N -e "SHOW DATABASES" 2>/dev/null); do mysql -N -e "SHOW CREATE DATABASE \`$d\`" 2>/dev/null; done' | head -40
try mysql -N -e "SHOW GRANTS FOR 'uralkm'@'localhost'" 2>&1 | head -10
try mysql -N -e "SELECT @@max_connections, @@local_infile, @@skip_name_resolve, @@innodb_buffer_pool_size, @@slow_query_log, @@log_error" 2>&1 | head -5

line "WP / DOCROOT"
try ls -la /home/uralkm
try ls -la /home/uralkm/.uralkm-staging 2>/dev/null
try ls -la /home/uralkm/.uralkm-staging/log 2>/dev/null | head -20
try ls -la /home/uralkm/public_html | head -40
try ls -la /home/uralkm/www_log 2>/dev/null | head -10
try du -sh /home/uralkm/public_html 2>/dev/null
try cat /home/uralkm/public_html/wp-config.php 2>/dev/null
try sh -c 'cat /home/uralkm/.uralkm-staging/runtime.private.json 2>/dev/null | tr -d "\n" | sed -E "s/(\"db_password\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"<REDACTED>\"/g; s/(\"salts\"[[:space:]]*:[[:space:]]*\{)[^}]*\}/\1<REDACTED>}/g"' | head -5

line "APACHE EXTRA"
try cat /usr/local/etc/apache24/extra/httpd-ssl.conf 2>/dev/null | grep -vE '^\s*(#|$)'
try ls -la /usr/local/etc/apache24/*.htpasswd /usr/local/etc/apache24/Includes/ 2>/dev/null
try sh -c 'cut -d: -f1 /usr/local/etc/apache24/*.htpasswd 2>/dev/null'

line "USERS"
try pw usershow uralkm 2>&1
try id uralkm
try awk -F: '$3>=1000 {print $1":"$3":"$4":"$6":"$7}' /etc/passwd

line "CRON"
try crontab -l 2>&1
try ls -la /etc/cron.d 2>/dev/null
try cat /etc/crontab

line "SSL / ACME"
try ls -la /usr/local/etc/letsencrypt/live/test.uralkm.ru 2>/dev/null
try ls -la /root/.acme.sh 2>/dev/null | head -10
try sh -c 'ls /usr/local/etc/letsencrypt/archive 2>/dev/null'
try find / -maxdepth 3 -name "acme.sh" -o -maxdepth 3 -name "certbot" 2>/dev/null | head -5
try sh -c 'openssl x509 -in /usr/local/etc/letsencrypt/live/test.uralkm.ru/cert.pem -noout -subject -issuer -dates -ext subjectAltName 2>&1'

line "SSH / ACCESS"
try grep -vE '^\s*(#|$)' /etc/ssh/sshd_config
try ls -la /root/.ssh /home/ai/.ssh 2>/dev/null
try cat /root/.ssh/authorized_keys 2>/dev/null | wc -l
try cat /home/ai/.ssh/authorized_keys 2>/dev/null | wc -l

line "LOGS"
try ls -la /var/log | head -30
try tail -n 15 /home/uralkm/www_log/test.uralkm.ru-error_log 2>/dev/null
try tail -n 15 /var/log/httpd-error.log 2>/dev/null
try tail -n 10 /home/uralkm/.uralkm-staging/log/wordpress.log 2>/dev/null

line "SERVICES"
try service -e
try sysrc -a
try ps auxww
