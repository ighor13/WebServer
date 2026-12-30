#!/bin/sh
# collect_stage1.sh — READ-ONLY сбор конфигурации эталона web.furgon-center.ru
# Запускается по SSH от пользователя ai (без root). Ничего не пишет на сервере.
# Весь вывод — в stdout, локально складывается в snapshot.

set -u
line() { printf '\n========== %s ==========\n' "$1"; }
try()  { "$@" 2>&1 || true; }

line "SYSTEM"
try uname -a
try freebsd-version -kru
try hostname
try sysctl -n kern.osreldate hw.ncpu hw.machine
try date
try uptime
try sysctl -n security.jail.jailed 2>/dev/null
try sysctl -n kern.hostname kern.domainname 2>/dev/null

line "ZFS / DISKS"
try zpool list
try zfs list
try df -h
try swapinfo

line "NETWORK"
try ifconfig -a
try netstat -rn
try sockstat -4 -l

line "USERS / GROUPS"
try awk -F: '$3>=1000 {print $1":"$3":"$4":"$6":"$7}' /etc/passwd
try awk -F: '$3>=1000 {print $1":"$3}' /etc/group
try id
try id ai

line "RC / BOOT / SYSCTL / CRON"
try sysrc -a
try cat /etc/rc.conf
try ls -la /etc/rc.conf.d /boot/loader.conf.d 2>/dev/null
try cat /boot/loader.conf
try cat /etc/sysctl.conf
try ls -la /etc/sysctl.conf.d 2>/dev/null
try cat /etc/crontab
try crontab -l
try cat /etc/periodic.conf

line "PKG / PORTS"
try pkg --version
try pkg info
try pkg query '%o|%n|%v|%a'
try pkg query -e '%a = 0' '%o %n-%v'
try pkg query '%o %n %v %Ok'
try pkg config abi
try ls -la /etc/pkg /usr/local/etc/pkg /usr/local/etc/pkg.d
try cat /etc/pkg/FreeBSD.conf
try ls -la /var/db/ports
try cat /etc/make.conf
try ls -la /usr/ports/.git 2>/dev/null
try git -c 'safe.directory=*' -C /usr/ports rev-parse HEAD 2>/dev/null
try ls -la /usr/src 2>/dev/null | head -20

line "PORTS OPTIONS FILES (/var/db/ports)"
try sh -c 'for d in /var/db/ports/*/; do [ -f "${d}options" ] || continue; echo "--- $d"; cat "${d}options"; done'

line "APACHE"
try httpd -v
try httpd -M
try httpd -S
try ls -la /usr/local/etc/apache24 /usr/local/etc/apache24/Includes /usr/local/etc/apache24/extra
try cat /usr/local/etc/apache24/Includes/zz-uralkm-demo.conf
try cat /usr/local/etc/apache24/extra/httpd-vhosts.conf
try grep -vE '^\s*(#|$)' /usr/local/etc/apache24/httpd.conf

line "PHP"
try php -v
try php --ini
try php -m
try ls -la /usr/local/etc/php
try sh -c 'for f in /usr/local/etc/php/*.ini; do case "$f" in *ext-*) continue;; esac; echo "--- $f"; cat "$f"; done'
try cat /usr/local/etc/php-fpm.conf
try ls -la /usr/local/etc/php-fpm.d

line "MYSQL CLIENT"
try mysql --version
try ls -la /etc/my.cnf /var/db/mysql/my.cnf /usr/local/etc/my.cnf 2>/dev/null
try cat /etc/my.cnf 2>/dev/null

line "TLS"
try ls -la /usr/local/etc/letsencrypt/live 2>/dev/null
try ls -la /usr/local/etc/letsencrypt/live/test.uralkm.ru 2>/dev/null

line "HOME uralkm"
try ls -la /home/uralkm
try ls -la /home/uralkm/public_html | head -40
try ls -la /home/uralkm/.uralkm-staging 2>/dev/null

line "LOGS"
try ls -la /var/log | head -40
try tail -n 20 /var/log/httpd-error.log
