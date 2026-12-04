ARG BUILD_IMAGE=google-go.pkg.dev/golang:1.27.4@sha256:9ca562ec61672333bbf60fdccc6af039ff9aae1eeffecfc5402954674daadc5e
ARG DOCKER_IMAGE_BASE=gcr.io/distroless/static:latest

FROM --platform=${BUILDPLATFORM:-linux/amd64} $BUILD_IMAGE AS builder
ARG TARGETOS
ARG TARGETARCH
ARG GOFIPS140=v1.26.0
ARG REVISION=
ARG BRANCH=
ARG BUILD_USER=
ARG BUILD_DATE=

WORKDIR /src
COPY . .

RUN VERSION="$(tr -d '[:space:]' < VERSION)" && \
    GOTOOLCHAIN=local CGO_ENABLED=0 GOOS="${TARGETOS:-linux}" GOARCH="${TARGETARCH:-amd64}" GOEXPERIMENT=noboringcrypto GOFIPS140="${GOFIPS140}" \
    go build -mod=vendor -buildvcs=false -tags netgo \
    -ldflags "-X github.com/prometheus/common/version.Version=${VERSION} \
              -X github.com/prometheus/common/version.Revision=${REVISION} \
              -X github.com/prometheus/common/version.Branch=${BRANCH} \
              -X github.com/prometheus/common/version.BuildUser=${BUILD_USER} \
              -X github.com/prometheus/common/version.BuildDate=${BUILD_DATE}" \
    -o /stackdriver-prometheus-sidecar ./cmd/stackdriver-prometheus-sidecar

FROM $DOCKER_IMAGE_BASE
LABEL maintainer="Stackdriver Engineering <engineering@stackdriver.com>"

COPY --from=builder /stackdriver-prometheus-sidecar /bin/stackdriver-prometheus-sidecar

EXPOSE     9091
ENTRYPOINT [ "/bin/stackdriver-prometheus-sidecar" ]
