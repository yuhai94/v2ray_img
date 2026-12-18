V2RAY_VERSION ?= v5.53.0
REGISTRY       ?= registry.cn-hangzhou.aliyuncs.com
NAMESPACE      ?= your-namespace
IMAGE          ?= v2ray
TAG            ?= $(V2RAY_VERSION)
PLATFORMS      ?= linux/amd64,linux/arm64
PLATFORM       ?= linux/amd64
BUILDER        ?= v2ray-builder
DOCKER         ?= docker

# Optional: download proxy prefix for GitHub releases, e.g. https://ghfast.top/
GITHUB_PROXY ?=

BUILD_ARGS := --build-arg V2RAY_VERSION=$(V2RAY_VERSION) \
              $(if $(GITHUB_PROXY),--build-arg GITHUB_PROXY=$(GITHUB_PROXY))

IMAGE_REF := $(REGISTRY)/$(NAMESPACE)/$(IMAGE)
TEST_CONTAINER := v2ray-smoke-test

.PHONY: help init-builder build push test login clean

help:
	@echo "Targets:"
	@echo "  build   Build a local single-arch image ($(IMAGE_REF):$(TAG), platform $(PLATFORM))"
	@echo "  push    Build multi-arch ($(PLATFORMS)) image and push $(IMAGE_REF):$(TAG) + :latest"
	@echo "  test    Build and run smoke tests on the local image"
	@echo "  login   docker login $(REGISTRY)"
	@echo "  clean   Remove the smoke test container"
	@echo ""
	@echo "Variables:"
	@echo "  V2RAY_VERSION  v2ray-core version to embed (default $(V2RAY_VERSION))"
	@echo "  REGISTRY       image registry host (default $(REGISTRY))"
	@echo "  NAMESPACE      registry namespace (default $(NAMESPACE))"
	@echo "  IMAGE          image name (default $(IMAGE))"
	@echo "  TAG            image tag (default \$$V2RAY_VERSION)"
	@echo "  PLATFORM       local build platform (default $(PLATFORM))"
	@echo "  PLATFORMS      multi-arch platforms for push (default $(PLATFORMS))"
	@echo "  GITHUB_PROXY   optional GitHub download prefix (e.g. https://ghfast.top/)"

init-builder:
	@$(DOCKER) buildx inspect $(BUILDER) >/dev/null 2>&1 || \
		$(DOCKER) buildx create --name $(BUILDER) --driver docker-container --use
	@$(DOCKER) buildx inspect --bootstrap $(BUILDER) >/dev/null

build:
	$(DOCKER) buildx build \
		--platform $(PLATFORM) \
		-t $(IMAGE_REF):$(TAG) \
		$(BUILD_ARGS) \
		--load .

push: init-builder
	$(DOCKER) buildx build \
		--builder $(BUILDER) \
		--platform $(PLATFORMS) \
		-t $(IMAGE_REF):$(TAG) \
		-t $(IMAGE_REF):latest \
		$(BUILD_ARGS) \
		--push .

login:
	$(DOCKER) login $(REGISTRY)

test: build
	@echo ">> checking v2ray version"
	@$(DOCKER) run --rm $(IMAGE_REF):$(TAG) version | head -n 3
	@echo ">> checking built-in default config"
	@$(DOCKER) run --rm $(IMAGE_REF):$(TAG) test -c /etc/v2ray/default-config.json
	@echo ">> checking V2RAY_CONFIG env injection"
	@$(DOCKER) rm -f $(TEST_CONTAINER) >/dev/null 2>&1 || true
	@$(DOCKER) run -d --name $(TEST_CONTAINER) \
		-e V2RAY_CONFIG='{"log":{"loglevel":"warning"},"inbounds":[{"listen":"0.0.0.0","port":1080,"protocol":"socks","settings":{"auth":"noauth"}}],"outbounds":[{"protocol":"freedom"}]}' \
		$(IMAGE_REF):$(TAG) >/dev/null
	@sleep 2
	@$(DOCKER) exec $(TEST_CONTAINER) sh -c 'pgrep -f "v2ray run" >/dev/null' \
		|| ( $(DOCKER) logs $(TEST_CONTAINER); $(DOCKER) rm -f $(TEST_CONTAINER) >/dev/null 2>&1; exit 1 )
	@$(DOCKER) rm -f $(TEST_CONTAINER) >/dev/null 2>&1 || true
	@echo ">> smoke tests passed"

clean:
	-$(DOCKER) rm -f $(TEST_CONTAINER) >/dev/null 2>&1
