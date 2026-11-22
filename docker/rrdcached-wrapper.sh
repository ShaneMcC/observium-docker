#!/bin/sh
# Shadows /usr/bin/rrdcached (earlier in PATH) so the sidecar can run as
# www-data with the stock command line: Debian's rrdcached writes its PID file
# to /var/run/rrdcached.pid by default, which only root can create. Unless the
# caller passes -p, put it somewhere www-data can write. The file is per
# container and rrdcached copes with a stale one from a previous run.
for arg in "$@"; do
    case "${arg}" in
        -p*) exec /usr/bin/rrdcached "$@" ;;
    esac
done

exec /usr/bin/rrdcached -p "${RRDCACHED_PIDFILE:-/tmp/rrdcached.pid}" "$@"
