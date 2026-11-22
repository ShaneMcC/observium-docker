#!/bin/sh
# Docker HEALTHCHECK. Only the web role is checked: if the container was
# started with another command (rrdcached sidecar, a shell, ...) it reports
# healthy. While the entrypoint is still waiting for the DB / upgrading the
# schema, PID 1's command line contains "apache2-foreground", so the check runs
# (and fails) as it should.
case "$(tr '\0' ' ' < /proc/1/cmdline 2>/dev/null)" in
    *apache2*) ;;
    *) exit 0 ;;
esac

exec curl -fsS -o /dev/null --max-time 8 -A observium-docker-healthcheck http://127.0.0.1/
