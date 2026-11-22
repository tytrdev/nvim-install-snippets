NVIM_BIN ?= nvim

.PHONY: test golden verify

test:
	$(NVIM_BIN) --clean -l test/run.lua

# Rewrite golden files from current output; review the diff before keeping it.
golden:
	UPDATE_GOLDEN=1 $(NVIM_BIN) --clean -l test/run.lua golden

# Install every fixture snippet under its pinned manager (network only on a cold cache).
verify:
	bin/nvim-install-snippets verify --spec fixture/install.spec.lua --plugin fixture/fixture.nvim
