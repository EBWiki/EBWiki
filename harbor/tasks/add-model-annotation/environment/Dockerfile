# Local-only tag. FROM :latest lets Buildx pull a stale Docker Hub image
# that does not include postgresql-client. `docker compose build` tags :dev.
FROM ebwiki/ebwiki:dev
ENV RAILS_ENV=test \
    DATABASE_URL=postgres://blackops:ebwiki@postgres:5432/blackops_test \
    PGHOST=postgres \
    PGUSER=blackops \
    PGPASSWORD=ebwiki \
    PGDATABASE=blackops_test \
    BLACKOPS_DATABASE_PASSWORD=ebwiki \
    REDIS_URL=redis://redis:6379/0 \
    BUNDLE_IGNORE_FUNDING_REQUESTS=1
WORKDIR /usr/src/ebwiki
# Harbor runs workdir/setup.sh only for multi-step tasks, so the model and
# its migration are part of the image. The table is created at run time,
# since Postgres is a sidecar.
COPY harbor_annotation_sample.rb /usr/src/ebwiki/app/models/harbor_annotation_sample.rb
COPY 20990101000000_create_harbor_annotation_samples.rb /usr/src/ebwiki/db/migrate/20990101000000_create_harbor_annotation_samples.rb
ENTRYPOINT []
