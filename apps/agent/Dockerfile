# syntax=docker/dockerfile:1.7

ARG GO_IMAGE=golang:1.26.3-alpine3.22
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian13:nonroot

# ── Stage 1: Build ───────────────────────────────────────────
FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS builder

WORKDIR /src

COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod \
  go mod download && go mod verify

COPY . .

ARG TARGETOS
ARG TARGETARCH
ARG VERSION=dev

RUN --mount=type=cache,target=/go/pkg/mod \
  --mount=type=cache,target=/root/.cache/go-build \
  CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} \
  go build -trimpath \
  -ldflags="-s -w -X main.version=${VERSION}" \
  -o /out/todo-app \
  ./cmd/server

# ── Stage 2: Runtime ─────────────────────────────────────────
# distroless
FROM ${RUNTIME_IMAGE} AS runtime

ARG VERSION=dev
ARG REVISION=unknown
LABEL org.opencontainers.image.title="todo-app" \
  org.opencontainers.image.source="https://github.com/MirajHoque/inferenceops" \
  org.opencontainers.image.version="${VERSION}" \
  org.opencontainers.image.revision="${REVISION}"

WORKDIR /app

COPY --from=builder --chown=nonroot:nonroot /out/todo-app /app/todo-app

# Numeric UID so Kubernetes `runAsNonRoot` can verify it.
USER 65532:65532

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD ["/app/todo-app", "healthcheck"]

ENTRYPOINT ["/app/todo-app"]
