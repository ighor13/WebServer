#!/bin/sh
# ipscan.sh — READ-ONLY: какие из IP-алиасов реально используются на хосте.
# Ничего не меняет: только sockstat/netstat/arp/ifconfig/pfctl/grep.
#
# Использование:
#   sh ipscan.sh                                    # список по умолчанию, iface=ext
#   sh ipscan.sh igb0                               # другой интерфейс
#   sh ipscan.sh ext 83.242.170.133 83.242.170.134  # свои IP
#
# «Свободен» = на этом IP никто не слушает (нет listen-сокетов с этим адресом),
# нет активных соединений, нет упоминаний в правилах pf и в конфигах, кроме
# rc.conf (там IP и ДОЛЖЕН быть — это alias), и он не привязан к jail/vm.
# Отдельно показываются wildcard-слушатели (*:port) — они ответят на любом IP хоста.

set -u
PATH=/sbin:/usr/sbin:/bin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

IFACE="${IFACE:-ext}"
if [ $# -gt 0 ]; then
    IFACE="$1"
    shift
fi
if [ $# -gt 0 ]; then
    IPS="$*"
else
    IPS="83.242.170.130 83.242.170.133 83.242.170.134 83.242.170.135 83.242.170.136
83.242.170.137 83.242.170.138 83.242.170.139 83.242.170.141 83.242.170.142
83.242.170.143 83.242.170.144 83.242.170.145 83.242.170.146 83.242.170.147
83.242.170.150 83.242.170.151 83.242.170.152 83.242.170.153 83.242.170.157"
fi

echo "Хост: $(hostname)   интерфейс: $IFACE   $(date '+%Y-%m-%d %H:%M:%S %Z')"
if [ "$(id -u)" -ne 0 ]; then
    echo
    echo "ВНИМАНИЕ: запуск не от root:"
    echo "  - sockstat не покажет владельцев сокетов ( USER/COMMAND  будут пустыми);"
    echo "  - pfctl / jail list / vm list будут пропущены (столбцы PF/OTHER = 0/-);"
    echo "  - часть конфигов может быть нечитаема — вердикт FREE может быть неверным."
fi
echo

# одноразовые снимки (только чтение)
SOCK="$(sockstat -4 -l 2>/dev/null || true)"
NET="$(netstat -4an 2>/dev/null || true)"
IFCONF="$(ifconfig "$IFACE" 2>/dev/null || true)"
JAILS="$(jail list 2>/dev/null || true)"
VMS="$(vm list 2>/dev/null || true)"
PF="$( { pfctl -sr 2>/dev/null; pfctl -sn 2>/dev/null; } || true )"

# слушатели на wildcard (*:port) — отвечают на любом IP хоста
WILD=$(echo "$SOCK" | awk '$6 ~ /^\*:/ {print $6}' | sed 's/.*://' | sort -un | tr '\n' ',' | sed 's/,$//')
WILD_WHO=$(echo "$SOCK" | awk '$6 ~ /^\*:/ {print $1"/"$2}' | sort -u | tr '\n' ' ' | sed 's/ $//')
echo "Wildcard-слушатели (*:port): ${WILD:----}   [${WILD_WHO:---}]"
echo

printf '%-16s %-5s %-13s %-6s %-4s %-5s %-3s %s\n' \
       IP ON_IF LISTEN ACTIVE PF OTHER RC VERDICT
printf '%-16s %-5s %-13s %-6s %-4s %-5s %-3s %s\n' \
       --------------- ----- ------- ------ ---- ----- -- -------

free_cnt=0
used_cnt=0

for ip in $IPS; do
    # адрес настроен на интерфейсе?
    if echo "$IFCONF" | grep -Fq "inet $ip "; then onif=yes; else onif=no; fi

    # 1) кто слушает на этом IP: порты + процессы
    ports=$(echo "$SOCK" | awk -v ip="$ip" 'index($6, ip ":") == 1 {print $6}' \
            | sed 's/.*://' | sort -un | tr '\n' ',' | sed 's/,$//')
    who=$(echo "$SOCK" | awk -v ip="$ip" 'index($6, ip ":") == 1 {print $1"/"$2}' \
          | sort -u | tr '\n' ' ' | sed 's/ $//')

    # 2) активные соединения (не LISTEN)
    active=$(echo "$NET" | grep -F "$ip." | grep -v LISTEN | grep -c . || true)

    # 3) правила pf
    pfc=$(echo "$PF" | grep -F -c "$ip" || true)

    # 4) упоминания в конфигах: rc.conf (ожидаемо) отдельно от прочих (занятость)
    rc=$(grep -rIl --exclude='*.sample' -F "$ip" /etc/rc.conf /etc/rc.conf.d 2>/dev/null | tr '\n' ' ')
    other=$(grep -rIl --exclude='*.sample' --exclude='*.default' -F "$ip" \
              /etc/jail.conf /etc/jail.conf.d /usr/local/etc/vm \
              /usr/local/etc/apache24 /usr/local/etc/nginx /usr/local/etc/php-fpm.d \
              2>/dev/null | tr '\n' ' ')
    echo "$JAILS" | grep -Fq "$ip" && other="${other} jail"
    echo "$VMS"   | grep -Fq "$ip" && other="${other} vm"
    [ -n "$other" ] || other="-"
    [ -n "$rc" ]    || rc="-"

    if [ -z "$ports" ] && [ "${active:-0}" -eq 0 ] && [ "${pfc:-0}" -eq 0 ] && [ "$other" = "-" ]; then
        verdict="FREE"; free_cnt=$((free_cnt + 1))
    else
        verdict="USED"; used_cnt=$((used_cnt + 1))
    fi

    printf '%-16s %-5s %-13s %-6s %-4s %-5s %-3s %s\n' \
           "$ip" "$onif" "${ports:-—}" "${active:-0}" "${pfc:-0}" "$other" "$rc" "$verdict"

    if [ "$verdict" = "USED" ]; then
        [ -n "${who:-}" ] && printf '   кто слушает: %s\n' "$who"
        [ "$other" != "-" ] && printf '   в конфигах/списках: %s\n' "$other"
    fi
    [ -z "$ports" ] && [ -n "$WILD" ] && \
        printf '   (IP-специфичных сокетов нет; но на этом IP ответят wildcard-порты: %s)\n' "$WILD"
done

echo
echo "Итого: свободных $free_cnt, занятых $used_cnt"
echo
echo "Проверка со стороны (с другого хоста) — ping и порты:"
echo "  for i in 133 134 135 136 137 138 139 141 142 143 144 145 146 147 150 151 152 153 157; do"
echo "      ping -c1 -W1 83.242.170.\$i >/dev/null 2>&1 && echo \"83.242.170.\$i: ping OK\";"
echo "  done"
echo "  nc -zv 83.242.170.N 80 443 22 3306 2>&1"
