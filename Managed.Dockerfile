# syntax=docker/dockerfile:1
# Pass the locally checked out core as an explicit BuildKit context named source.
FROM ubuntu:24.04 AS build
ARG DEBIAN_FRONTEND=noninteractive
WORKDIR /src
COPY --from=source /ops/build-packages.txt /tmp/build-packages.txt
RUN apt-get update -qq && apt-get install -y --no-install-recommends $(cat /tmp/build-packages.txt)
COPY --from=source /CMakeLists.txt /LICENSE /src/
COPY --from=source /3rdparty/ /src/3rdparty/
COPY --from=source /3rdPartyLicenses/ /src/3rdPartyLicenses/
COPY --from=source /auxiliary_files/ /src/auxiliary_files/
COPY --from=source /cmake/ /src/cmake/
COPY --from=source /icons/ /src/icons/
COPY --from=source /ops/build.sh /ops/rble.ini /src/ops/
COPY --from=source /scripts/ /src/scripts/
COPY --from=source /src/ /src/src/
RUN --network=none TESTS=OFF JOBS=4 bash ops/build.sh
FROM ubuntu:24.04
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates openssl libcap2 libprotobuf32t64 libqt5dbus5t64 libqt5network5t64 libqt5sql5-sqlite libqt5xml5t64 \
    && apt-get clean && install -d -o 10001 -g 10001 -m 0700 /data /run/rble
ARG RBLE_REV=local
LABEL org.opencontainers.image.title="Rble managed voice" \
      org.opencontainers.image.source="https://github.com/isTrih/rble" \
      org.opencontainers.image.revision=$RBLE_REV
COPY --from=build /src/build/rble-server /usr/local/bin/rble-server
COPY --from=build /src/LICENSE /usr/local/share/doc/rble/LICENSE
COPY --from=build /src/ops/rble.ini /etc/rble/template.ini
COPY LICENSE /usr/local/share/doc/rble/LICENSE.docker
COPY --chmod=0755 entrypoint.sh /usr/local/bin/rble-entrypoint
COPY --chmod=0755 scripts/healthcheck.sh /usr/local/bin/rble-health
RUN printf '%s\n' "$RBLE_REV" > /usr/local/share/doc/rble/REVISION
ENV RBLE_AUTH_SOCKET=/run/rble/auth.sock
USER 10001:10001
WORKDIR /data
EXPOSE 64738/tcp 64738/udp
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 CMD ["/usr/local/bin/rble-health"]
ENTRYPOINT ["/usr/local/bin/rble-entrypoint"]
CMD ["-fg"]
