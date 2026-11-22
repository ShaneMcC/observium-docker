# observium-docker

A Docker image for [Observium](https://www.observium.org/) Community Edition,
built from the release tags of the
[DanielleHuisman/observium-community-edition](https://github.com/DanielleHuisman/observium-community-edition)
mirror, on top of
[docker-apache-php-base](https://github.com/ShaneMcC/docker-apache-php-base)
(the official `php:8.4-apache` Debian image plus a few common extensions).

The image runs Apache with mod_php serving Observium. It doesn't run cron. You
schedule the poller, discovery and housekeeping jobs from outside the
container, for example with
[deck-chores](https://github.com/funkyfuture/deck-chores) `docker exec`
jobs. The same image can also run as an `rrdcached` sidecar.

## Images and tags

Images are pushed to:

- `ghcr.io/shanemcc/observium-docker`
- `registry.shanemcc.net/public/observium-docker`

| Tag | Meaning |
|---|---|
| `latest` | The most recent release. |
| `26.1-1` | The most recent release of Observium `v26.1-1`. |
| `26.1-1-r1` | Release 1 of the packaging of Observium `v26.1-1`. The `-rN` goes up when the image changes but Observium doesn't. |
| `26.1-1-r1-20261122` | Immutable. That release, built on that date (UTC). |
| `dev-latest` | Built from every push to `master`. Not for production. |

`latest`, `26.1-1` and `26.1-1-r1` all move when the base image is updated: a
daily job rebuilds the latest release on the new base and pushes a new dated
tag. Pin a dated tag if you need a build that never changes.

Each image carries OCI labels:

- `org.opencontainers.image.version` (e.g. `26.1-1-r1`)
- `org.opencontainers.image.revision` (git commit)
- `org.opencontainers.image.created`
- `org.opencontainers.image.base.name` and `org.opencontainers.image.base.digest` (exact base image used)
- `net.shanemcc.observium-docker.observium-version` (e.g. `v26.1-1`)

## Image contract

| | |
|---|---|
| Observium | `/opt/observium` (same path as a classic install). The image has no `.git`. |
| Web | Apache on port **80**, `DocumentRoot /opt/observium/html`, `AllowOverride All` |
| User | Apache workers and all jobs run as **`www-data` (uid/gid 33)**. The entrypoint runs as root. |
| Data | `/opt/observium/rrd` and `/opt/observium/logs`, owned `33:33`. Bind-mount both. |
| Config | `/opt/observium/config.php`. Bind-mount it read-only, or let the entrypoint generate one from env (see below). |
| Default command | `apache2-foreground` |
| Healthcheck | `curl http://127.0.0.1/` when running the web server. Reports healthy for any other command. |
| Binaries | `fping`/`fping6`, `snmp*`, `rrdtool`, `rrdcached`, `mtr`, `whois`, `ipmitool`, `dot` (graphviz), `convert` (imagemagick), `mysql` (MariaDB client), `logrotate`, `python3` + `pymysql` |
| PHP | 8.4 with `snmp`, `gmp`, `sockets`, `pcntl`, `apcu` and `opcache`. `mysqli`, `gd`, `bcmath`, `mbstring`, `curl` and the rest come from the base. |

### Entrypoint behaviour

When the command is `apache2-foreground` (the default), the entrypoint:

1. Generates `/opt/observium/config.php` from `config.php.default` and the
   `OBSERVIUM_DB_*` variables if no config is mounted.
2. Waits for the database named in the **effective** `config.php` (mounted or
   generated), up to `OBSERVIUM_DB_WAIT_TIMEOUT` seconds.
3. Runs `./discovery.php -u` as `www-data` to install or upgrade the schema.
   This happens on every start and does nothing when the schema is already up
   to date. Set `OBSERVIUM_DB_UPGRADE=0` to skip it.
4. Runs `exec apache2-foreground`.

The entrypoint `exec`s any other command directly, without waiting for the DB
or upgrading. This covers `rrdcached ...`, `bash`, `php ...` and so on. If no
config is mounted and `OBSERVIUM_DB_HOST` is set, it still generates a
`config.php` first.

### Environment variables

| Variable | Default | |
|---|---|---|
| `OBSERVIUM_DB_HOST` | (required if no config mounted) | DB host for a generated `config.php` |
| `OBSERVIUM_DB_PORT` | (driver default, 3306) | |
| `OBSERVIUM_DB_NAME` | `observium` | |
| `OBSERVIUM_DB_USER` | `observium` | |
| `OBSERVIUM_DB_PASSWORD` | (required if no config mounted) | |
| `OBSERVIUM_DB_UPGRADE` | `1` | `0` skips `discovery.php -u` at start |
| `OBSERVIUM_DB_WAIT_TIMEOUT` | `300` | Seconds to wait for the DB before giving up (the container then exits) |
| `OBSERVIUM_WEB_MEMORY_LIMIT` | `512M` | PHP `memory_limit` for the web UI. CLI jobs run with no limit (`-1`). |
| `TZ` | `UTC` | System timezone **and** PHP `date.timezone` |

Every `OBSERVIUM_DB_*` connection variable also has a `_FILE` form (e.g.
`OBSERVIUM_DB_PASSWORD_FILE=/run/secrets/db_password`).

The env-generated config only sets the DB connection, and the entrypoint
regenerates it on every start. For anything else (`rrdcached`, SNMP
communities, auth, mail, ...), mount your own `config.php`. The entrypoint
never modifies a mounted config.

### Volumes

Use bind mounts. The image doesn't declare any `VOLUME`s.

| Path | Owner | |
|---|---|---|
| `/opt/observium/config.php` | readable by uid 33 | Mount read-only |
| `/opt/observium/rrd` | `33:33` | RRD files |
| `/opt/observium/logs` | `33:33` | `observium.log` and friends; see logrotate below |
| `/run/rrdcached` | `33:33` | rrdcached socket dir. Only needed with the sidecar; share it between both containers. |
| `/var/lib/rrdcached/journal` | `33:33` | rrdcached journal (sidecar only) |

```sh
mkdir -p /srv/observium/{rrd,logs,rrdcached,rrdcached-journal,db}
chown 33:33 /srv/observium/{rrd,logs,rrdcached,rrdcached-journal}
```

## Example compose

```yaml
services:
  db:
    image: mariadb:10.11
    restart: unless-stopped
    command: --character-set-server=utf8mb4 --collation-server=utf8mb4_general_ci
    environment:
      MARIADB_ROOT_PASSWORD: change-me-root
      MARIADB_DATABASE: observium
      MARIADB_USER: observium
      MARIADB_PASSWORD: change-me
    volumes:
      - /srv/observium/db:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      retries: 30

  rrdcached:
    image: ghcr.io/shanemcc/observium-docker:latest
    restart: unless-stopped
    user: www-data
    # The image's STOPSIGNAL is SIGWINCH (Apache graceful stop), which
    # rrdcached ignores.
    stop_signal: SIGTERM
    stop_grace_period: 2m
    command: >-
      rrdcached -g -m 0666 -l unix:/run/rrdcached/rrdcached.sock
      -w 1800 -z 1800 -f 3600 -j /var/lib/rrdcached/journal
    volumes:
      # Same paths as in the web container: Observium sends absolute filenames.
      - /srv/observium/rrd:/opt/observium/rrd
      - /srv/observium/rrdcached:/run/rrdcached
      - /srv/observium/rrdcached-journal:/var/lib/rrdcached/journal

  observium:
    image: ghcr.io/shanemcc/observium-docker:latest
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
      rrdcached:
        condition: service_started
    environment:
      TZ: Europe/London
    ports:
      - "8080:80"
    volumes:
      - /srv/observium/config.php:/opt/observium/config.php:ro
      - /srv/observium/rrd:/opt/observium/rrd
      - /srv/observium/logs:/opt/observium/logs
      - /srv/observium/rrdcached:/run/rrdcached
    labels:
      # deck-chores cron fields are reversed compared to crontab:
      #   [year month day week day_of_week] hour minute second
      deck-chores.poller.command: /opt/observium/observium-wrapper poller -w 16
      deck-chores.poller.cron: "*/5 0"
      deck-chores.poller.user: www-data
      deck-chores.discovery-new.command: /opt/observium/observium-wrapper discovery --host new
      deck-chores.discovery-new.cron: "*/5 0"
      deck-chores.discovery-new.user: www-data
      deck-chores.discovery-all.command: /opt/observium/observium-wrapper discovery -w 16
      deck-chores.discovery-all.cron: "*/6 33 0"
      deck-chores.discovery-all.user: www-data
      deck-chores.housekeeping-sel.command: /opt/observium/housekeeping.php -ysel
      deck-chores.housekeeping-sel.cron: "5 13 0"
      deck-chores.housekeeping-sel.user: www-data
      deck-chores.housekeeping-rptb.command: /opt/observium/housekeeping.php -yrptb
      deck-chores.housekeeping-rptb.cron: "4 47 0"
      deck-chores.housekeeping-rptb.user: www-data
      deck-chores.logrotate.command: logrotate -s /opt/observium/logs/.logrotate.state /etc/logrotate.d/observium
      deck-chores.logrotate.cron: "0 7 0"
      deck-chores.logrotate.user: www-data

  deck-chores:
    # The :1 tag is stale (1.3.24); current builds are published as src-commit-<sha>.
    image: ghcr.io/funkyfuture/deck-chores:src-commit-a6bdbc2
    restart: unless-stopped
    environment:
      TIMEZONE: Europe/London
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
```

Example `/srv/observium/config.php`:

```php
<?php
$config['db_host'] = 'db';
$config['db_name'] = 'observium';
$config['db_user'] = 'observium';
$config['db_pass'] = 'change-me';

$config['rrdcached'] = 'unix:/run/rrdcached/rrdcached.sock';

$config['snmp']['community'] = ['public'];
```

To create the first admin user:

```sh
docker compose exec -u www-data observium ./adduser.php admin 'a-password' 10
```

## Scheduled jobs

Observium CE's documented cron set, as `docker exec` commands. Always run them
as `www-data`:

| Schedule (crontab) | Command |
|---|---|
| `*/5 * * * *` | `/opt/observium/observium-wrapper poller -w <threads>` |
| `*/5 * * * *` | `/opt/observium/observium-wrapper discovery --host new` |
| `33 */6 * * *` | `/opt/observium/observium-wrapper discovery -w <threads>` |
| `13 5 * * *` | `/opt/observium/housekeeping.php -ysel` |
| `47 4 * * *` | `/opt/observium/housekeeping.php -yrptb` |
| daily | `logrotate -s /opt/observium/logs/.logrotate.state /etc/logrotate.d/observium` |

Thread count (`observium-wrapper`):

- **Poller.** `-w N` on the command line wins. Otherwise it uses
  `$config['poller-wrapper']['threads']` from `config.php`, and failing that
  2 × CPUs (capped at 256).
- **Discovery.** Ignores the config option. Use `-w N`, or it defaults to
  2 × CPUs capped at **8**.

deck-chores runs at most one instance of each job at a time (`max` defaults to
1), so a slow poll doesn't pile up.

### Logrotate

`/etc/logrotate.d/observium` rotates `/opt/observium/logs/*.log` daily (or
past 500M). It keeps 14 compressed copies and uses `copytruncate`. It's
written to run as `www-data` with the state file kept in the logs dir, so it
needs no root and no cron daemon. Run the command above from your scheduler.

## rrdcached sidecar

Run the same image with an `rrdcached` command as `www-data` (see the compose
example) and set `$config['rrdcached'] = 'unix:/run/rrdcached/rrdcached.sock';`.
Some details:

- **Paths must be identical** in both containers. Observium passes absolute
  RRD filenames to the daemon, so mount the RRD dir at `/opt/observium/rrd`
  in the sidecar too.
- **PID file.** Debian's `rrdcached` writes `/var/run/rrdcached.pid` by
  default, which `www-data` can't create. The image puts a small wrapper at
  `/usr/local/bin/rrdcached` that adds `-p /tmp/rrdcached.pid` unless you pass
  `-p` yourself, so the usual command line works unchanged.
- **`-m` applies to the sockets after it.** Put `-m 0666` before `-l` if you
  want it to take effect. Without it the socket is `0755` owned by `www-data`.
  That's fine here, because everything that connects (Apache, the jobs) is
  also uid 33.
- **Stopping.** Use `stop_signal: SIGTERM`. The image's default STOPSIGNAL is
  Apache's `SIGWINCH`, which rrdcached ignores, so Docker would SIGKILL it
  after the grace period. With `-j` and without `-F`, rrdcached doesn't write
  everything out to the RRD files on shutdown. It relies on replaying the
  journal at next start, so keep the journal on a bind mount. Add `-F` (and
  allow a longer `stop_grace_period`) if the RRD files themselves must be
  current after a stop, e.g. before copying them elsewhere.
- rrdcached logs to syslog, which doesn't exist in the container, so the
  sidecar is quiet.

## fping, mtr and NET_RAW

`fping` and `mtr-packet` have `cap_net_raw+ep` file capabilities so they work
as `www-data`. Docker grants `NET_RAW` to containers by default. If you use
`cap_drop: [ALL]`, add `NET_RAW` back (`cap_add: [NET_RAW]`). Without it the
kernel refuses to run those binaries at all ("Operation not permitted"), and
every device shows as down.

## MariaDB client and TLS

The MariaDB 11.4+ `mysql` client refuses servers without TLS by default.
Observium uses that client to load its initial schema on a fresh install, and
falls back to replaying every incremental update (which logs errors) if it
fails. The image ships
`/etc/mysql/mariadb.conf.d/90-observium-client.cnf` with
`ssl-verify-server-cert = off`. The client uses TLS if the server offers it
but doesn't insist on a verifiable certificate, which matches PHP's mysqli.

## Upgrading

Pull the new image and recreate the container. On start the entrypoint runs
`discovery.php -u`, which applies any schema updates the new Observium
version needs. To run upgrades by hand instead, set `OBSERVIUM_DB_UPGRADE=0`
and run `docker exec -u www-data <container> ./discovery.php -u` yourself.

## Building locally

```sh
docker build -t observium-docker .
docker build --build-arg OBSERVIUM_VERSION=v26.1-1 -t observium-docker .
```

`OBSERVIUM_VERSION` is a release tag of
[DanielleHuisman/observium-community-edition](https://github.com/DanielleHuisman/observium-community-edition/tags).
Prefer the patched `-N` tags where they exist (`v26.1-1` rather than `v26.1`).
The raw `v26.1` tag lacks `includes/community.inc.php`, and the build checks
for that file.

## Releases and CI

| Workflow | Trigger | Does |
|---|---|---|
| `build-pr.yml` | PRs to `master` | Build only, no push |
| `build-dev-latest.yml` | push to `master` | Build and push `dev-latest` |
| `release-on-tag.yml` | tag `v*-r*` | Create a GitHub release, then build and push `<X>`, `<observium>`, `latest` and `<X>-<YYYYMMDD>` |
| `check-base-image.yml` | daily | If the base image layers differ from our `latest`, rebuild the most recent release tag (by tag creation date) and push the same tag set with a new dated tag |
| `check-upstream.yml` | daily | If upstream has a newer release than `OBSERVIUM_VERSION`, test-build it and open a PR bumping the Dockerfile. It doesn't tag anything. |

To release, bump `ARG OBSERVIUM_VERSION` if needed (or merge the bot's PR),
then sign and push a tag:

```sh
git tag -s -m v26.1-1-r1 v26.1-1-r1 && git push --tags
```

The tag must be `v<OBSERVIUM_VERSION without the v>-r<n>`. The release
workflow fails if the Dockerfile at that tag builds a different Observium
version. Start `-r1` for each new Observium version, and bump `n` for
packaging-only changes.

### Repository setup

- Secrets `REGISTRY_USERNAME` and `REGISTRY_PASSWORD` (push access to
  `registry.shanemcc.net/public/observium-docker`). GHCR uses the built-in
  `GITHUB_TOKEN`.
- Settings → Actions → General → Workflow permissions: allow GitHub Actions
  to create pull requests (needed by `check-upstream.yml`).
- PRs opened by `check-upstream.yml` use `GITHUB_TOKEN`, so they don't
  trigger `build-pr.yml`. The workflow test-builds the image before it opens
  the PR instead.

## Licence

The files in this repository are MIT licensed (see `LICENSE`). Observium
itself is downloaded at build time and is distributed under its own licence
(`/opt/observium/LICENSE.COMMUNITY` in the image).
