# syntax=docker/dockerfile:1
# Build from the verified rble checkout as the build context.
FROM rust:1.99-slim-bookworm AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY accounts/Cargo.toml accounts/Cargo.toml
COPY accounts/openapi.json accounts/openapi.json
COPY accounts/src accounts/src
COPY accounts/admin accounts/admin
COPY clients/assets/rble.svg clients/assets/rble.svg
COPY accounts/migrations accounts/migrations
COPY crates/rble-protocol crates/rble-protocol
COPY crates/rble-core/Cargo.toml crates/rble-core/Cargo.toml
COPY clients/desktop/Cargo.toml clients/desktop/Cargo.toml
COPY clients/watch/Cargo.toml clients/watch/Cargo.toml
RUN mkdir -p crates/rble-core/src clients/desktop/src clients/watch/src && \
    touch crates/rble-core/src/lib.rs clients/desktop/src/lib.rs clients/watch/src/lib.rs
ARG TARGETARCH
RUN --mount=type=cache,target=/usr/local/cargo/registry,sharing=locked \
    --mount=type=cache,id=rble-accounts-${TARGETARCH},target=/src/target,sharing=locked \
    cargo build -j 3 --locked --release -p rble-accounts && cp target/release/rble-accounts /rble-accounts

FROM debian:bookworm-slim
RUN install -d -m 0700 -o 10001 -g 10001 /accounts /private /run/rble
COPY --from=build /rble-accounts /usr/local/bin/rble-accounts
COPY LICENSE /usr/local/share/doc/rble-accounts/LICENSE
COPY 3rdPartyLicenses/wasmtime_license.txt /usr/local/share/doc/rble-accounts/wasmtime_license.txt
ARG RBLE_REV=local
LABEL org.opencontainers.image.title="Rble accounts" \
      org.opencontainers.image.source="https://github.com/isTrih/rble" \
      org.opencontainers.image.revision=$RBLE_REV
USER 10001:10001
EXPOSE 64739/tcp
ENTRYPOINT ["/usr/local/bin/rble-accounts"]
CMD ["serve"]
