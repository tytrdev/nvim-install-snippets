# nvim-install-snippets

Generates Neovim plugin-manager install snippets (lazy.nvim, vim.pack, vim-plug,
mini.deps) from a declarative `install.spec.lua`. See [SPEC.md](SPEC.md) for the
MVP spec. Status: all four emitters, README injection, `generate`/`check` and
local `verify` work. The GitHub Action is not built yet.

Pure Lua, run by headless Neovim (`nvim -l`). No other dependencies.

## Layout

```
bin/nvim-install-snippets       shell wrapper: exec nvim --clean -l lua/install_snippets/cli.lua
lua/install_snippets/
  init.lua                      public API: load(), render(), target registry
  spec.lua                      sandboxed loader, validator, variant resolution, main defaulting
  mapping.lua                   field list, unsupported()/todo() markers, completeness check, driver
  luagen.lua                    renders Lua values as hand-written-looking source
  readme.lua                    builds the install section, splices it between the markers
  version.lua                   classifies `version` as a semver range or a tag
  cli.lua                       CLI entry: generate, check, print
  targets/                      one mapping table + emitter per manager
    lazy.lua  vim_pack.lua  vim_plug.lua  mini_deps.lua
managers.lock                   pinned manager versions (compatibility line; verify will use them)
fixture/
  README.md                     fixture README with generated install section
  install.spec.lua              fixture spec: dependencies, build, lazy triggers, two variants
  fixture.nvim/lua/fixture/     tiny plugin whose setup() records that it ran
test/
  run.lua                       minimal test runner
  test_*.lua                    test files
  golden/                       expected lazy.nvim output for the fixture
```

Each target maps every spec field (see `mapping.FIELDS`) to an emitter
function, `unsupported(comment, fallback)`, or `todo(note)`. The driver refuses
to render a target whose table is missing a field, and an unsupported field
always writes a one-line comment into the snippet.

## Usage

Put the markers in your README:

```md
<!-- install:start -->
<!-- install:end -->
```

Then, from the repo root:

```sh
nvim-install-snippets generate   # write snippets between the markers
nvim-install-snippets check      # exit 1 if the README is out of date
```

Variants appear with `minimal` first, then alphabetically. To choose the
order, add `variant_order = { "full", "minimal" }` to the spec; any variants it
leaves out follow in the default order.

Both take `--spec FILE`, `--readme FILE` and `--lock FILE`. Text outside the
markers is never touched, and `generate` only writes when something changed.

## Verify

```sh
nvim-install-snippets verify --plugin .   # or: make verify (runs the fixture)
```

For each target and variant, verify starts headless Neovim twice, with
isolated XDG directories:

1. **Install run:** the generated snippet plus the manager's install step
   (`PlugInstall --sync` for vim-plug, draining `later()` for mini.deps).
2. **Clean run:** a fresh start. It fires the spec's lazy triggers (events, then
   ft, then cmd, then keys) until setup runs.

A job passes when `require(main)` succeeds, `setup()` was called and did not
throw, and the clean run printed no errors. Setup is detected by wrapping
`require(main).setup` as soon as the module lands in `package.loaded`, so it
works with any plugin and any manager's loader.

Nothing touches the network on a warm run. A per-run gitconfig rewrites
`https://github.com/` URLs to local remotes:

- bare mirrors in the cache, for the managers pinned in `managers.lock` and for
  the dependencies
- a throwaway git repo of the plugin's current files, with any branch and tag
  the spec asks for

Snippets run exactly as generated, and a repo missing from the cache fails
loudly instead of silently reaching the network. All jobs run in parallel. On
the fixture, verify takes about 1.2 s warm and about 4 s cold.

To preview without touching the README:

```sh
bin/nvim-install-snippets print fixture/install.spec.lua lazy full
```

Arguments are `[spec] [target] [variant]`; leave off the last two to print all.
Set `NVIM_BIN` to use a different Neovim binary (not `NVIM`, which Neovim sets
to its server address inside `:terminal`).

## Tests

```sh
make test       # nvim --clean -l test/run.lua
make golden     # rewrite test/golden/* from current output, then review the diff
```

Pass a substring to run a subset: `nvim --clean -l test/run.lua validate`.
