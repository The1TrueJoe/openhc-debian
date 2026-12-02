# openhc-debian — openHC's EA and HC-800 images with a Debian root.
#
# The image is openHC's own bundle for the board (kernel, bootstrap, boot-init,
# daemons, modules, firmware, config) with a Debian root in place of
# Buildroot's. See debian/build.sh. LAYERS adds other repositories' layers.

BOARD ?= ea3-v1
BOARDS := $(shell build/boards.sh 2>/dev/null)
# An openHC bundle (.zip or folder) for $(BOARD). Unset: download the one for
# the submodule's commit (needs gh).
OPENHC_BUNDLE ?=
OUT ?= output/openhc-debian-$(BOARD).zip
LAYERS ?=
# Written to /etc/openhc-release as image_version= (CI: the tag or commit).
IMAGE_VERSION ?=

.PHONY: help boards bundle image

help:
	@echo "openhc-debian — openHC EA and HC-800 images with a Debian root"
	@echo ""
	@echo "  make image  [BOARD=...] [OPENHC_BUNDLE=path] [LAYERS=dirs]   build $(OUT)"
	@echo "  make bundle [BOARD=...]                                     fetch openHC's bundle for the submodule's commit"
	@echo ""
	@echo "  current BOARD=$(BOARD)   (boards: $(BOARDS))"

boards:
	@build/boards.sh

bundle:
	build/openhc-bundle.sh $(BOARD) output/openhc-$(BOARD).zip

image: $(if $(OPENHC_BUNDLE),,bundle)
	docker run --rm --privileged --platform linux/amd64 -e IMAGE_VERSION="$(IMAGE_VERSION)" -v "$(CURDIR)":/repo -w /repo debian:trixie \
		sh -c 'apt-get update -qq && apt-get install -y -qq mmdebstrap e2fsprogs unzip zip cpio curl ca-certificates >/dev/null && ln -sf bash /bin/sh && \
		       debian/build.sh "$(or $(OPENHC_BUNDLE),output/openhc-$(BOARD).zip)" "$(OUT)" $(LAYERS)'
