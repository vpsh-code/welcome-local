# The runtime payload is staged by scripts/package-docker.sh after strict
# manifest validation. This keeps the final image independent of a base OS.
FROM scratch

ARG APP_VERSION=0.0.0-private
ARG PACKAGING_REVISION=unknown
ARG RUNTIME_MANIFEST_SHA256=unknown
ARG CONTROLLER_REVISION=unknown

COPY runtime-rootfs/ /
COPY --chown=65532:65532 --chmod=0700 runtime-data/ /var/lib/netatmo-welcome-local/
COPY --chmod=0755 container-init /opt/netatmo-welcome-local/container-init

LABEL org.opencontainers.image.title="Netatmo Welcome Local" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.netatmo-welcome-local.packaging-revision="${PACKAGING_REVISION}" \
      org.netatmo-welcome-local.controller-revision="${CONTROLLER_REVISION}" \
      org.netatmo-welcome-local.runtime-manifest="${RUNTIME_MANIFEST_SHA256}"

USER 65532:65532
WORKDIR /opt/netatmo-welcome-local
VOLUME ["/var/lib/netatmo-welcome-local"]
ENTRYPOINT ["/opt/netatmo-welcome-local/container-init"]
CMD ["gui"]
