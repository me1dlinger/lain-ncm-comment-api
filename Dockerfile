# Runtime image only: it copies an already compiled binary.
#
# The binaries are compiled by the workflow on a runner of their own
# architecture (`dart compile exe`, the same SDK the tests use) and handed to
# this build as build/lain_ncm_comment_api-<arch>:
#
#   dart pub get
#   dart compile exe bin/lain_ncm_comment_api.dart -o build/lain_ncm_comment_api-amd64
#   docker build --platform linux/amd64 .
#
# Keeping compilation out of the image build means no Dart SDK is needed here
# and nothing has to be compiled under QEMU for the arm64 image.
#
# The base is Debian rather than Alpine: a compiled executable links against
# glibc, which musl cannot load.
FROM debian:bookworm-slim

# Buildx sets this to the target architecture (`amd64` / `arm64`), which picks
# the matching binary; a local build defaults to the host's architecture.
ARG TARGETARCH=amd64

# libsqlite3-0 backs the request log database.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY build/lain_ncm_comment_api-${TARGETARCH} /app/lain_ncm_comment_api
COPY docs/ /app/docs/

RUN chmod +x /app/lain_ncm_comment_api

ENV PORT=8383
ENV BASE_URL=http://127.0.0.1:3000
ENV API_KEY=admin@ncm
ENV DATA_DIR=/app/data
ENV CONFIG_FILE=/app/config.conf
ENV REQUEST_LOG_ENABLED=true

VOLUME ["/app/data"]

EXPOSE 8383

ENTRYPOINT ["/app/lain_ncm_comment_api"]
