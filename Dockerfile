ARG ALPINE_TAG=3.22

# ---------- Stage 1: download & verify official v2ray-core release ----------
FROM alpine:${ALPINE_TAG} AS builder

ARG V2RAY_VERSION=v5.53.0
# Optional download prefix, e.g. https://ghfast.top/ (keep the trailing slash)
ARG GITHUB_PROXY=
ARG TARGETARCH

RUN apk add --no-cache ca-certificates curl unzip

WORKDIR /tmp/build

RUN set -eux; \
    case "${TARGETARCH}" in \
      amd64) asset="v2ray-linux-64.zip" ;; \
      arm64) asset="v2ray-linux-arm64-v8a.zip" ;; \
      *) echo "ERROR: unsupported TARGETARCH '${TARGETARCH}' (supported: amd64, arm64)" >&2; exit 1 ;; \
    esac; \
    base="${GITHUB_PROXY}https://github.com/v2fly/v2ray-core/releases/download/${V2RAY_VERSION}"; \
    echo "Downloading ${base}/${asset}"; \
    curl -fsSL --retry 3 --retry-delay 2 -o "${asset}" "${base}/${asset}"; \
    curl -fsSL --retry 3 --retry-delay 2 -o "${asset}.dgst" "${base}/${asset}.dgst"; \
    expected="$(sed -n 's/^SHA2-256= //p' "${asset}.dgst" | tr -d '\r\n ')"; \
    if [ -z "${expected}" ]; then echo "ERROR: SHA2-256 not found in ${asset}.dgst" >&2; exit 1; fi; \
    echo "${expected}  ${asset}" | sha256sum -c -; \
    mkdir -p /out; \
    unzip -q "${asset}" -d /out; \
    test -x /out/v2ray; \
    test -f /out/geoip.dat; \
    test -f /out/geosite.dat; \
    /out/v2ray version

# ---------- Stage 2: minimal runtime image ----------
FROM alpine:${ALPINE_TAG}

ARG V2RAY_VERSION=v5.53.0

LABEL org.opencontainers.image.title="v2ray" \
      org.opencontainers.image.description="v2ray-core runtime image for Aliyun ECI" \
      org.opencontainers.image.version="${V2RAY_VERSION}" \
      org.opencontainers.image.source="https://github.com/v2fly/v2ray-core"

RUN apk add --no-cache ca-certificates tzdata \
 && addgroup -g 10001 -S v2ray \
 && adduser -u 10001 -S -G v2ray -h /home/v2ray v2ray \
 && mkdir -p /etc/v2ray /usr/share/v2ray \
 && chown -R v2ray:v2ray /etc/v2ray

COPY --from=builder /out/v2ray /usr/local/bin/v2ray
COPY --from=builder /out/geoip.dat /out/geosite.dat /usr/share/v2ray/
COPY config/config.json /etc/v2ray/default-config.json
COPY scripts/entrypoint.sh /usr/local/bin/entrypoint.sh

RUN chmod 0755 /usr/local/bin/v2ray /usr/local/bin/entrypoint.sh \
 && chmod 0644 /etc/v2ray/default-config.json

ENV V2RAY_LOCATION_ASSET=/usr/share/v2ray \
    V2RAY_CONFIG_PATH=/etc/v2ray/config.json \
    TZ=Asia/Shanghai

USER v2ray
WORKDIR /home/v2ray

# Documentation only: declare the ports used by the bundled config / examples.
EXPOSE 1080 10086

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
