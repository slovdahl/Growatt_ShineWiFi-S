# Telnet debug logger

Continuously logs the firmware's telnet debug stream (`TLog`'s
`TelnetSerialStream`, a plain-text TCP stream on port 23, no telnet
protocol negotiation) to a file on a server that runs 24/7.

The stick is only powered while there's sun, so the connection goes down for
anywhere from a few hours to most of a winter day, every day. `log-growatt.sh`
handles this by reconnecting with backoff while the stick is unreachable, and
only logging state transitions (connection lost / reconnected, with how long
it was down) rather than every retry attempt — otherwise the log would fill
up with reconnect noise during every outage.

## Requirements

- `socat` — used for the TCP connection, with TCP keepalive tuned down
  (`keepidle=10,keepintvl=5,keepcnt=3`) so an abrupt power loss (no TCP FIN)
  is detected within ~25s instead of the OS default of ~2 hours.
- `moreutils` — provides `ts`, used to prefix every line with a timestamp.

On Debian/Ubuntu: `apt install socat moreutils`

## Setup

1. Copy `log-growatt.sh` to the server, e.g. `/opt/growatt-logger/log-growatt.sh`,
   and make sure it's executable (`chmod +x`).
2. Copy `growatt-logger.service` to `/etc/systemd/system/`, adjusting the
   `GROWATT_HOST` (and `ExecStart` path, if different) to match your setup.
   `GROWATT_HOST` can be the stick's mDNS hostname (`<hostname>.local` — the
   firmware advertises itself via `MDNS.addService("telnet", "tcp", 23)`,
   which requires the server to have mDNS resolution installed, e.g.
   `avahi-daemon`/`libnss-mdns` on Debian/Ubuntu, and to be on the same L2
   segment as the stick) or a stable IP from a DHCP reservation.
3. Copy `growatt.logrotate` to `/etc/logrotate.d/growatt` to keep weeks of
   logs from filling the disk. `copytruncate` is used because the logger
   holds the log file open for its entire run, so a normal rename-based
   rotation would go unnoticed without it.
4. Enable and start the service:

   ```sh
   sudo systemctl daemon-reload
   sudo systemctl enable --now growatt-logger
   ```

## Configuration

All configuration is via environment variables (set them in the systemd
unit, or export them before running the script directly):

| Variable                   | Default                       | Meaning                                      |
|-----------------------------|--------------------------------|-----------------------------------------------|
| `GROWATT_HOST`              | *(required)*                   | Stick's hostname or IP                       |
| `GROWATT_PORT`              | `23`                            | Telnet debug port                            |
| `GROWATT_LOGFILE`           | `/var/log/growatt/growatt.log` | Log file path                                |
| `GROWATT_MAX_RETRY_INTERVAL`| `120`                           | Cap (seconds) on the reconnect backoff       |
| `GROWATT_CONNECT_TIMEOUT`   | `5`                             | Seconds to wait for a connection attempt before giving up |
