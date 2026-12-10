.PHONY: deps deps-mini fmt lint stylua stylua-check selene test

NVIM ?= nvim
GIT ?= git
MINI_PATH ?= deps/mini.nvim
MINI_VERSION ?= v0.18.0

deps: deps-mini

# Pin mini.nvim so every checkout tests against the same mini.test, and move an
# existing checkout to the pinned tag when MINI_VERSION changes.
deps-mini:
	@if [ ! -e "$(MINI_PATH)/.git" ]; then \
		mkdir -p "$$(dirname "$(MINI_PATH)")"; \
		$(GIT) clone --quiet --depth 1 --branch "$(MINI_VERSION)" https://github.com/nvim-mini/mini.nvim "$(MINI_PATH)"; \
	elif [ "$$($(GIT) -C "$(MINI_PATH)" describe --tags --exact-match 2>/dev/null)" != "$(MINI_VERSION)" ]; then \
		$(GIT) -C "$(MINI_PATH)" fetch --quiet --depth 1 origin tag "$(MINI_VERSION)"; \
		$(GIT) -C "$(MINI_PATH)" checkout --quiet "$(MINI_VERSION)"; \
	fi

fmt: stylua

lint: stylua-check selene

stylua:
	stylua .

stylua-check:
	stylua --check .

selene:
	selene ./lua ./tests

test: deps
	MINI_PATH="$(MINI_PATH)" \
		$(NVIM) --headless -u tests/minimal_init.lua -c "lua require('tests.run').run()" -c "qa"
