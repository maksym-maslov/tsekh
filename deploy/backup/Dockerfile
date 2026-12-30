FROM postgres:17 AS prod
RUN apt-get update && apt-get install --no-install-recommends -y restic ca-certificates curl && rm -rf /var/lib/apt/lists/*
RUN groupadd --system --gid 1000 backup-prod && useradd --system --uid 1000 --gid backup-prod --create-home backup-prod
WORKDIR /backup-prod
COPY ./backup.sh ./
# gosu only switches from root to postgres. This image never runs as root,
# and Trivy finds a critical vulnerability in it (CVE-2025-68121).
RUN rm /usr/local/bin/gosu
USER backup-prod
CMD ["bash", "backup.sh"]
