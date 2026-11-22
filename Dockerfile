# The base is passed as an ARG so CI can pin it by digest (tag@sha256:...) and
# record exactly what was built on. Local builds just use the tag.
ARG BASE_IMAGE=registry.shanemcc.net/public/docker-apache-php-base:latest8.4
FROM ${BASE_IMAGE}

# A release tag of https://github.com/DanielleHuisman/observium-community-edition
# Prefer the "-N" patched tags where they exist (raw v26.1 lacks includes/community.inc.php).
ARG OBSERVIUM_VERSION=v26.1-1
ARG APCU_VERSION=5.1.28

ENV TZ=UTC \
    OBSERVIUM_WEB_MEMORY_LIMIT=512M

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        curl \
        fonts-dejavu-core \
        fping \
        graphviz \
        imagemagick \
        ipmitool \
        libcap2-bin \
        logrotate \
        mariadb-client \
        mtr-tiny \
        python3 \
        python3-pymysql \
        rrdcached \
        rrdtool \
        snmp \
        tzdata \
        whois \
        libgmp-dev \
        libsnmp-dev \
    ; \
    docker-php-ext-install -j"$(nproc)" gmp pcntl snmp sockets; \
    pecl install "apcu-${APCU_VERSION}"; \
    docker-php-ext-enable apcu; \
    rm -rf /tmp/pear; \
    apt-get purge -y libgmp-dev libsnmp-dev; \
    apt-get autoremove -y; \
    rm -rf /var/lib/apt/lists/*; \
    # Let fping/mtr open raw sockets as www-data. Needs NET_RAW in the
    # container's capability set (docker grants it by default).
    setcap cap_net_raw+ep /usr/bin/fping; \
    setcap cap_net_raw+ep /usr/bin/mtr-packet; \
    # rrdcached sidecar mode runs as www-data.
    mkdir -p /run/rrdcached /var/lib/rrdcached/journal; \
    chown www-data:www-data /run/rrdcached /var/lib/rrdcached /var/lib/rrdcached/journal; \
    # Sanity checks: fail the build rather than ship something broken.
    for ext in apcu bcmath curl gd gmp mbstring mysqli pcntl snmp sockets 'Zend OPcache'; do \
        php -m | grep -qix "${ext}"; \
    done; \
    getcap /usr/bin/fping | grep -q cap_net_raw; \
    rrdtool --version >/dev/null; \
    rrdcached -h 2>&1 | grep -q Usage; \
    python3 -c 'import pymysql'

RUN set -eux; \
    mkdir -p /opt/observium; \
    curl -fsSL "https://github.com/DanielleHuisman/observium-community-edition/archive/refs/tags/${OBSERVIUM_VERSION}.tar.gz" \
        | tar -xz -C /opt/observium --strip-components=1 --no-same-owner; \
    test -f /opt/observium/includes/community.inc.php; \
    chown www-data:www-data /opt/observium/rrd /opt/observium/logs

COPY docker/apache-observium.conf /etc/apache2/sites-available/000-default.conf
COPY docker/php-observium.ini /usr/local/etc/php/conf.d/observium.ini
COPY docker/logrotate-observium /etc/logrotate.d/observium
COPY docker/mariadb-client.cnf /etc/mysql/mariadb.conf.d/90-observium-client.cnf
COPY docker/generate-config.php docker/wait-for-db.php /usr/local/lib/observium-docker/
COPY --chmod=0755 docker/observium-entrypoint.sh /usr/local/bin/observium-entrypoint
COPY --chmod=0755 docker/observium-healthcheck.sh /usr/local/bin/observium-healthcheck
COPY --chmod=0755 docker/rrdcached-wrapper.sh /usr/local/bin/rrdcached

WORKDIR /opt/observium
EXPOSE 80

HEALTHCHECK --interval=60s --timeout=10s --start-period=10m --start-interval=10s --retries=3 \
    CMD ["observium-healthcheck"]

ENTRYPOINT ["observium-entrypoint"]
CMD ["apache2-foreground"]

# Metadata last, so per-build values (date, revision) don't invalidate layer cache.
ARG BASE_IMAGE_NAME=registry.shanemcc.net/public/docker-apache-php-base:latest8.4
ARG BASE_IMAGE_DIGEST=unknown
ARG IMAGE_VERSION=dev
ARG VCS_REF=unknown
ARG BUILD_DATE=unknown
LABEL org.opencontainers.image.title="observium-docker" \
      org.opencontainers.image.description="Observium Community Edition on Apache/PHP" \
      org.opencontainers.image.source="https://github.com/ShaneMcC/observium-docker" \
      org.opencontainers.image.licenses="MIT AND LicenseRef-Observium-1.0" \
      org.opencontainers.image.version="${IMAGE_VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="${BASE_IMAGE_NAME}" \
      org.opencontainers.image.base.digest="${BASE_IMAGE_DIGEST}" \
      net.shanemcc.observium-docker.observium-version="${OBSERVIUM_VERSION}"
