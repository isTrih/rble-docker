# Context must contain the verified RustFS release binary, not the workspace.
FROM debian:bookworm-slim
RUN install -d -m 0700 -o 10002 -g 10002 /objects
COPY --chmod=0555 rustfs /usr/local/bin/rustfs
COPY --chmod=0444 LICENSE.rustfs /usr/local/share/doc/rustfs/LICENSE
LABEL org.opencontainers.image.title="RustFS for Rble" \
      org.opencontainers.image.version="1.1.0" \
      org.opencontainers.image.source="https://github.com/rustfs/rustfs" \
      org.opencontainers.image.licenses="Apache-2.0"
USER 10002:10002
ENV HOME=/tmp
EXPOSE 9000/tcp
ENTRYPOINT ["/usr/local/bin/rustfs"]
CMD ["server", "/objects"]
