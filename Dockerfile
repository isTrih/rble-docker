FROM ubuntu:24.04 AS build
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates git
COPY scripts/clone.sh scripts/build.sh /build/
WORKDIR /src
ARG RBLE_REV=d9836588a9d5d047acb1d747df42826b5fed721a
RUN bash /build/clone.sh "$RBLE_REV" && apt-get update && bash /build/build.sh

FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates openssl libcap2 libprotobuf32t64 libqt5dbus5t64 libqt5network5t64 \
      libqt5sql5-sqlite libqt5xml5t64 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 rble \
    && useradd --uid 10001 --gid rble --no-create-home --home-dir /data --shell /usr/sbin/nologin rble \
    && install -d -o rble -g rble -m 0700 /data
LABEL org.opencontainers.image.title="Rble server" \
      org.opencontainers.image.source="https://github.com/isTrih/rble-docker" \
      org.opencontainers.image.documentation="https://istrih.github.io/rble-docs/"
COPY --from=build /src/build/rble-server /usr/local/bin/rble-server
COPY --from=build /src/LICENSE /usr/local/share/doc/rble/LICENSE
COPY --from=build /src/ops/rble.ini /etc/rble/template.ini
COPY --from=build /src/REVISION /usr/local/share/doc/rble/REVISION
COPY LICENSE /usr/local/share/doc/rble/LICENSE.docker
COPY --chmod=0755 entrypoint.sh /usr/local/bin/rble-entrypoint
COPY --chmod=0755 scripts/healthcheck.sh /usr/local/bin/rble-health
USER 10001:10001
WORKDIR /data
VOLUME ["/data"]
EXPOSE 64738/tcp 64738/udp
HEALTHCHECK --interval=20s --timeout=5s --start-period=10s --retries=3 CMD ["/usr/local/bin/rble-health"]
ENTRYPOINT ["/usr/local/bin/rble-entrypoint"]
CMD ["-fg"]
