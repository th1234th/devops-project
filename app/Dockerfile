FROM nginx:1.31.0-alpine@sha256:2f07d83bf561b506400dc183b1b2003803e39efbd22451f848adaba14d28c7c7

LABEL org.opencontainers.image.title="devops-web" \
      org.opencontainers.image.description="DevOps Kubernetes Lab web application" \
      org.opencontainers.image.source="https://github.com/th1234th/devops-project"

# Pull in Alpine security fixes released after the base image was built.
RUN apk upgrade --no-cache \
    && rm -f /etc/nginx/conf.d/default.conf

COPY --chmod=644 nginx.conf /etc/nginx/nginx.conf
COPY --chmod=644 index.html /usr/share/nginx/html/index.html

# Built-in "nginx" user (uid 101); nginx.conf keeps all writable paths in /tmp.
USER 101

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["wget", "-q", "--spider", "http://127.0.0.1:8080/healthz"]
