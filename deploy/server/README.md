# deploy/server

Server config files. They contain no secrets.

- `tsekh-cert-renew.service` and `tsekh-cert-renew.timer`: certificate renewal, installed to `/etc/systemd/system/` by [docs/runbook/tls.md](../../docs/runbook/tls.md).
- `tsekh-backup.service` and `tsekh-backup.timer`: nightly backup, installed to `/etc/systemd/system/` by [docs/runbook/backup.md](../../docs/runbook/backup.md).
- All others are used by [docs/runbook/server-setup.md](../../docs/runbook/server-setup.md), which gives the install path of each.
