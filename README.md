# WebServer

Воспроизведение эталонного FreeBSD-хостинга (jail `web.furgon-center.ru`) на новых машинах:
Ansible-роль + poudriere-репозиторий пакетов с нашими опциями портов.

## Что здесь

- `HANDOFF.md` — текущее состояние работ, доступы, решения, план.
- `pkglist.txt` — список origin'ов (292) = всё, что установлено на эталоне.
- `snapshot/web/` — снимок эталона: `SUMMARY.md` (разбор) + `stage1..4.txt` (сырые данные).
- `scripts/` — утилиты: сбор снимка (`collect_stage*`), `ipscan.sh`, `cert-watch-apache.sh` + cron.
- `audit-web-20261230.md` — аудит доступов в джейле web.
- (дальше) `ansible/` — роль разворачивания, `poudriere/` — наборы и джейлы.

## Эталон

- `web.furgon-center.ru` (83.242.170.131) — FreeBSD 14.3-RELEASE-p16 jail, Apache 2.4.68 + mod_php 8.3.33 (ZTS),
  MySQL 8.4.11, 292 пакета, опции портов в `/var/db/ports`.
- Сборщик: `master.furgon-center.ru` (83.242.170.157) — FreeBSD 15.2 bhyve-VM, poudriere.
