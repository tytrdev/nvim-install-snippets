NVIM_BIN ?= nvim

.PHONY: test golden

test:
	$(NVIM_BIN) --clean -l test/run.lua

# Rewrite golden files from current output; review the diff before keeping it.
golden:
	UPDATE_GOLDEN=1 $(NVIM_BIN) --clean -l test/run.lua golden
