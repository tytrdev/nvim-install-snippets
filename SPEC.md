# nvim-install-snippets: MVP spec

## Goal

Plugin authors write one small declarative spec file. The tool generates install snippets for several Neovim plugin managers, puts them into the README between markers, and checks in CI that every generated snippet actually installs and loads the plugin under the real manager.

## Design principles: simple, minimal, very fast

Speed and simplicity come first. When a feature makes the tool slower or heavier, it is cut.

- **Minimal dependencies:** the generator is a small, single binary or a single Lua script run by headless Neovim, with no framework and no package install step at runtime.
- **Fast generation:** generate and check should finish in well under a second on a typical plugin repo. Treat 100 ms as the target.
- **Fast CI:** the GitHub Action should add only seconds to a workflow. Cache the manager installs and run the targets in parallel. Target under 15 seconds for the whole verify step on a warm cache.
- **Small surface:** two commands and one spec file, with no config beyond the spec.
- **Measure it:** CI reports timings for generate and verify, and fails if they regress past the budget.

## Non-goals (MVP)

- Testing that the plugin behaves correctly. We only check that it installs, loads and runs its setup without errors.
- Turning existing manager configs into a spec.
- A hosted service or web UI.

## Spec file

The spec is a Lua file at the repo root, `install.spec.lua`, that returns a table. Lua is used because authors already know it and it can be evaluated in headless Neovim.

```lua
return {
  repo = "owner/plugin.nvim",
  main = "plugin",              -- module passed to require(); default comes from the repo name
  version = nil,                -- optional semver range or tag
  branch = nil,
  dependencies = { "nvim-lua/plenary.nvim" },
  build = nil,                  -- optional shell command, e.g. "make"
  lazy = {                      -- optional lazy-loading triggers
    event = nil, cmd = nil, ft = nil, keys = nil,
  },
  variants = {
    minimal = { opts = {} },
    full = { opts = { --[[ every option with its default ]] } },
  },
  config = nil,                 -- optional escape hatch: raw Lua run after setup
  targets = { "lazy", "vim.pack", "vim-plug", "mini.deps" },
  variant_order = nil,          -- optional README order; default is minimal first, then alphabetical
  readme = {                    -- optional README layout
    layout = "accordion",       -- or "tabs"
    default = nil,              -- target shown up top; default is the first target
    dir = "docs/install",       -- where the tabs layout writes its pages and tab images
  },
}
```

Variants can also set `label`, the toggle text shown for that variant in the README (default: its name).

Validation rules: repo is required, and there must be at least one variant. Unknown fields cause an error. Each variant can override any top-level field.

## MVP targets

- **lazy.nvim**: the full feature set maps directly (dependencies, opts, config, build, event, cmd, ft, keys, version, branch, main).
- **vim.pack** (built into Neovim): `vim.pack.add` with src, version and dependencies listed, followed by `require(main).setup(opts)`. The build step uses a PackChanged autocmd. Lazy-loading is not supported.
- **vim-plug**: `Plug` lines with tag, branch, `do` for the build step, `on` for cmd and `for` for ft, followed by a Lua setup block. event and keys are not supported.
- **mini.deps**: `MiniDeps.add` with source, depends, checkout and a post\_checkout hook for the build step. Lazy-loading is approximated with `later()`.

## Mapping rule

Each spec field has an entry in a per-target mapping table: either an emitter, or `unsupported`. When a feature is unsupported, the generator writes the closest working equivalent plus a one-line comment, e.g. `-- lazy-loading not supported by vim-plug; loads at startup`. It never fails or drops anything silently. Adding a new manager means adding one mapping table plus one emitter.

## Output

- Snippets are emitted per variant and per target, formatted with stylua so they look hand-written.
- README injection: content goes between `<!-- install:start -->` and `<!-- install:end -->`. Each target gets its own collapsible `<details>` block with a heading, and the variants sit inside it.
- A compatibility line lists the manager versions the snippets were verified against.

## Interfaces

- **CLI**: `nvim-install-snippets generate` writes the README. `nvim-install-snippets check` exits non-zero if the README is out of date.
- **GitHub Action**: a composite action that runs generate and verify, and optionally commits the README or opens a pull request.

## Verification (CI)

- For each target and variant: start headless Neovim with an isolated data dir, install the pinned manager version, run the generated snippet, wait for installation, then assert that `require(main)` succeeds and setup ran without errors.
- Self-test: run against a tiny fixture plugin in this repo.
- A lock file, `managers.lock`, pins the tested manager versions.
- A nightly scheduled job tests against the latest release or main of each manager. If it passes, it opens a pull request to bump the lock; if it fails, it opens an issue.

## Acceptance criteria

1. Running generate on the fixture spec produces valid snippets for all four targets and both variants.
2. Every generated snippet passes headless verification under the pinned versions.
3. Unsupported features produce a comment, never a silent drop.
4. The Action can be dropped into another repo with roughly five lines of workflow YAML.

## Later

rocks.nvim, deriving the full variant from the plugin's defaults table, Vimscript-only output, a health-check snippet, and a badge.
