# lumi-relay: nur Python-Standardbibliothek, keine Pakete.
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 DATA_DIR=/data PORT=8740
RUN useradd --system --uid 10001 --home-dir /nonexistent --shell /usr/sbin/nologin relay \
 && mkdir -p /data && chown relay /data
COPY --chown=root:root --chmod=0644 lumi_relay.py /app/lumi_relay.py
USER relay
VOLUME ["/data"]
EXPOSE 8740
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["python3", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8740/v1/health', timeout=4).status == 200 else 1)"]
CMD ["python3", "/app/lumi_relay.py"]
