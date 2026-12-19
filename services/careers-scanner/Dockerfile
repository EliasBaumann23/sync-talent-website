# Private CV inspection service: strict PDF inspection (qpdf/pikepdf) + ClamAV. NOT BUILT OR DEPLOYED YET (Stage 4.2B).
# Base: the official ClamAV image without signatures, ClamAV 1.5.5 on Debian 13, pinned by digest (read 19 Dec 2026).
FROM clamav/clamav-debian:1.5.5_base@sha256:e0fd14a48dc3188cf87fd366c444492257525066d4ab37b9b6a2d4365104be80

# Python for the service; nothing else. Fails the build if the ClamAV programs are not where the service expects them.
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 python3-venv ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && command -v clamd && command -v freshclam \
 && useradd --system --uid 10001 --user-group --home-dir /nonexistent --shell /usr/sbin/nologin scanner

COPY requirements.txt /opt/scanner/requirements.txt
RUN python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir --require-hashes --only-binary=:all: -r /opt/scanner/requirements.txt \
 && /opt/venv/bin/pip uninstall -y pip

COPY app/ /opt/scanner/app/
COPY conf/ /opt/scanner/conf/

# Signatures are baked in at build time (verified by freshclam) and refreshed at every start and on long-lived
# instances. The directory belongs to the unprivileged user so that updates need no privilege.
RUN mkdir -p /var/lib/clamav /tmp/scanner \
 && sed 's|@DB_DIR@|/var/lib/clamav|' /opt/scanner/conf/freshclam.conf | sed 's|^TestDatabases no|TestDatabases yes|' > /tmp/freshclam-build.conf \
 && chown -R scanner:scanner /var/lib/clamav /tmp/scanner \
 && su -s /bin/sh scanner -c 'freshclam --config-file=/tmp/freshclam-build.conf --stdout' \
 && ls -l /var/lib/clamav && test -s /var/lib/clamav/main.cvd -o -s /var/lib/clamav/main.cld \
 && rm -f /tmp/freshclam-build.conf \
 && chmod -R a-w /opt/scanner /opt/venv

ENV PATH=/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 \
    SCANNER_DB_DIR=/var/lib/clamav SCANNER_RUN_DIR=/tmp/scanner SCANNER_CONF_DIR=/opt/scanner/conf
WORKDIR /opt/scanner
USER 10001:10001
EXPOSE 8080
# No shell, no init script from the base image: the service starts clamd itself and stops it on SIGTERM.
ENTRYPOINT ["/opt/venv/bin/python", "-m", "app.server"]
