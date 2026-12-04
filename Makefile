# Copyright 2015 The Prometheus Authors
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

GO           ?= go
GOFMT        ?= $(GO)fmt
FIRST_GOPATH := $(firstword $(subst :, ,$(shell $(GO) env GOPATH)))

# Enforce Go modules support just in case the directory is inside GOPATH.
GO111MODULE := on
# Always use the local vendor/ directory to satisfy the dependencies.
GOOPTS := $(GOOPTS) -mod=vendor -buildvcs=false
# Override base image ENV GOEXPERIMENT=boringcrypto (incompatible with GOFIPS140).
GOEXPERIMENT := noboringcrypto
GOFIPS140 ?= v1.26.0

STATICCHECK  := $(FIRST_GOPATH)/bin/staticcheck
GOVERALLS    := $(FIRST_GOPATH)/bin/goveralls
pkgs          = ./...

PREFIX                  ?= $(shell pwd)
BIN_DIR                 ?= $(shell pwd)
BUILD_IMAGE             ?= google-go.pkg.dev/golang:1.27.4@sha256:9ca562ec61672333bbf60fdccc6af039ff9aae1eeffecfc5402954674daadc5e
# Private repo.
DOCKER_IMAGE_BASE       ?= gcr.io/distroless/static:latest
DOCKER_IMAGE_NAME       ?= gcr.io/stackdriver-prometheus/stackdriver-prometheus-sidecar
DOCKER_IMAGE_TAG        ?= $(subst /,-,$(shell git rev-parse --abbrev-ref HEAD))

VERSION    := $(shell tr -d '[:space:]' < VERSION)
REVISION   := $(shell git rev-parse HEAD 2>/dev/null || true)
BRANCH     := $(shell git rev-parse --abbrev-ref HEAD 2>/dev/null || true)
BUILD_USER := $(shell whoami)@$(shell hostname)
BUILD_DATE := $(shell date -u +%Y%m%d-%H:%M:%S)
LDFLAGS    := -X github.com/prometheus/common/version.Version=$(VERSION) \
              -X github.com/prometheus/common/version.Revision=$(REVISION) \
              -X github.com/prometheus/common/version.Branch=$(BRANCH) \
              -X github.com/prometheus/common/version.BuildUser=$(BUILD_USER) \
              -X github.com/prometheus/common/version.BuildDate=$(BUILD_DATE)

ifdef DEBUG
	bindata_flags = -debug
endif

# TODO(jkohen): Reenable staticcheck once it no longer crashes.
all: format build test

style:
	@echo ">> checking code style"
	@! $(GOFMT) -d $(shell find . -path ./vendor -prune -o -name '*.go' -print) | grep '^'

deps:
	@echo ">> getting dependencies"
	GO111MODULE=$(GO111MODULE) $(GO) mod download

test-short:
	@echo ">> running short tests"
	GOEXPERIMENT=$(GOEXPERIMENT) GOFIPS140=$(GOFIPS140) GO111MODULE=$(GO111MODULE) $(GO) test -short $(GOOPTS) $(pkgs)

test:
	@echo ">> running all tests"
	GOEXPERIMENT=$(GOEXPERIMENT) GOFIPS140=$(GOFIPS140) GO111MODULE=$(GO111MODULE) $(GO) test $(GOOPTS) $(pkgs)

cover:
	@echo ">> running all tests with coverage"
	GOEXPERIMENT=$(GOEXPERIMENT) GOFIPS140=$(GOFIPS140) GO111MODULE=$(GO111MODULE) $(GO) test -coverprofile=coverage.out $(GOOPTS) $(pkgs)

format:
	@echo ">> formatting code"
	# Avoid formatting anything under vendor/.
	$(GOFMT) -l -w $(shell find . -path ./vendor -prune -o -name '*.go' -print)

vet:
	@echo ">> vetting code"
	GO111MODULE=$(GO111MODULE) $(GO) vet $(GOOPTS) $(pkgs)

staticcheck: $(STATICCHECK)
	@echo ">> running staticcheck"
	$(STATICCHECK) $(pkgs)

goveralls: cover $(GOVERALLS)
	@echo ">> running goveralls"
	$(GOVERALLS) -coverprofile=coverage.out -service=travis-ci

build:
	@echo ">> building binaries"
	CGO_ENABLED=0 GOEXPERIMENT=$(GOEXPERIMENT) GOFIPS140=$(GOFIPS140) GO111MODULE=$(GO111MODULE) $(GO) build $(GOOPTS) -tags netgo -ldflags "$(LDFLAGS)" -o "$(PREFIX)/stackdriver-prometheus-sidecar" ./cmd/stackdriver-prometheus-sidecar

build-linux-amd64:
	@echo ">> building linux amd64 binaries"
	CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOEXPERIMENT=$(GOEXPERIMENT) GOFIPS140=$(GOFIPS140) GO111MODULE=$(GO111MODULE) $(GO) build $(GOOPTS) -tags netgo -ldflags "$(LDFLAGS)" -o "$(PREFIX)/stackdriver-prometheus-sidecar" ./cmd/stackdriver-prometheus-sidecar

docker:
	@echo ">> building docker image"
	docker build \
		--build-arg "BUILD_IMAGE=$(BUILD_IMAGE)" \
		--build-arg "DOCKER_IMAGE_BASE=$(DOCKER_IMAGE_BASE)" \
		--build-arg "GOFIPS140=$(GOFIPS140)" \
		--build-arg "REVISION=$(REVISION)" \
		--build-arg "BRANCH=$(BRANCH)" \
		--build-arg "BUILD_USER=$(BUILD_USER)" \
		--build-arg "BUILD_DATE=$(BUILD_DATE)" \
		-t "$(DOCKER_IMAGE_NAME):$(DOCKER_IMAGE_TAG)" .

push: test docker
	@echo ">> pushing docker image"
	docker push "$(DOCKER_IMAGE_NAME):$(DOCKER_IMAGE_TAG)"

assets:
	@echo ">> writing assets"
	$(GO) get -u github.com/jteeuwen/go-bindata/...
	go-bindata $(bindata_flags) -pkg ui -o web/ui/bindata.go -ignore '(.*\.map|bootstrap\.js|bootstrap-theme\.css|bootstrap\.css)'  web/ui/templates/... web/ui/static/...
	$(GO) fmt ./web/ui

$(FIRST_GOPATH)/bin/staticcheck:
	GOOS= GOARCH= $(GO) get -u honnef.co/go/tools/cmd/staticcheck

$(FIRST_GOPATH)/bin/goveralls:
	GOOS= GOARCH= $(GO) get -u github.com/mattn/goveralls

.PHONY: all style deps format build build-linux-amd64 test test-short cover vet assets docker push staticcheck $(FIRST_GOPATH)/bin/staticcheck goveralls $(FIRST_GOPATH)/bin/goveralls
