# XinM_OS superproject
BUILD       ?= build-os
DIST        ?= dist
KERNEL      := kernel
DESKTOP     := desktop

.PHONY: all image data submodules run clean dist

all: image

submodules:
	@git submodule update --init --recursive

image: submodules
	$(MAKE) -C $(DESKTOP) lib KERNEL_DIR=$(CURDIR)/$(KERNEL)
	$(MAKE) -C $(KERNEL) BUILD=$(BUILD) image DESKTOP_DIR=$(CURDIR)/$(DESKTOP)
	$(MAKE) -C $(KERNEL) BUILD=$(BUILD) data
	@mkdir -p $(DIST)
	@cp $(KERNEL)/$(BUILD)/esp-x64.img $(DIST)/esp-x64.img
	@cp $(KERNEL)/$(BUILD)/data.img $(DIST)/data.img
	@echo "XinM_OS images: $(DIST)/esp-x64.img $(DIST)/data.img"

data: submodules
	$(MAKE) -C $(KERNEL) BUILD=$(BUILD) data
	@mkdir -p $(DIST)
	@cp $(KERNEL)/$(BUILD)/data.img $(DIST)/data.img

run: image
	@mkdir -p $(BUILD)/firmware
	@[ -f $(BUILD)/firmware/OVMF_VARS_4M.fd ] || cp /usr/share/OVMF/OVMF_VARS_4M.fd $(BUILD)/firmware/OVMF_VARS_4M.fd
	qemu-system-x86_64 -machine q35 -cpu max -m 1024 \
	  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
	  -drive if=pflash,format=raw,file=$(BUILD)/firmware/OVMF_VARS_4M.fd \
	  -drive if=virtio,format=raw,file=$(DIST)/esp-x64.img \
	  -drive if=virtio,format=raw,file=$(DIST)/data.img \
	  -vga std -serial mon:stdio -no-reboot

clean:
	$(MAKE) -C $(KERNEL) BUILD=$(BUILD) clean || true
	$(MAKE) -C $(DESKTOP) clean || true
	rm -rf $(BUILD) $(DIST)
