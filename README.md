# tf-docs.nvim

<a href="https://deepwiki.com/mhiro2/tf-docs.nvim"><img src="https://img.shields.io/badge/DeepWiki-mhiro2%2Ftf--docs.nvim-blue.svg?logo=data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACwAAAAyCAYAAAAnWDnqAAAAAXNSR0IArs4c6QAAA05JREFUaEPtmUtyEzEQhtWTQyQLHNak2AB7ZnyXZMEjXMGeK/AIi+QuHrMnbChYY7MIh8g01fJoopFb0uhhEqqcbWTp06/uv1saEDv4O3n3dV60RfP947Mm9/SQc0ICFQgzfc4CYZoTPAswgSJCCUJUnAAoRHOAUOcATwbmVLWdGoH//PB8mnKqScAhsD0kYP3j/Yt5LPQe2KvcXmGvRHcDnpxfL2zOYJ1mFwrryWTz0advv1Ut4CJgf5uhDuDj5eUcAUoahrdY/56ebRWeraTjMt/00Sh3UDtjgHtQNHwcRGOC98BJEAEymycmYcWwOprTgcB6VZ5JK5TAJ+fXGLBm3FDAmn6oPPjR4rKCAoJCal2eAiQp2x0vxTPB3ALO2CRkwmDy5WohzBDwSEFKRwPbknEggCPB/imwrycgxX2NzoMCHhPkDwqYMr9tRcP5qNrMZHkVnOjRMWwLCcr8ohBVb1OMjxLwGCvjTikrsBOiA6fNyCrm8V1rP93iVPpwaE+gO0SsWmPiXB+jikdf6SizrT5qKasx5j8ABbHpFTx+vFXp9EnYQmLx02h1QTTrl6eDqxLnGjporxl3NL3agEvXdT0WmEost648sQOYAeJS9Q7bfUVoMGnjo4AZdUMQku50McDcMWcBPvr0SzbTAFDfvJqwLzgxwATnCgnp4wDl6Aa+Ax283gghmj+vj7feE2KBBRMW3FzOpLOADl0Isb5587h/U4gGvkt5v60Z1VLG8BhYjbzRwyQZemwAd6cCR5/XFWLYZRIMpX39AR0tjaGGiGzLVyhse5C9RKC6ai42ppWPKiBagOvaYk8lO7DajerabOZP46Lby5wKjw1HCRx7p9sVMOWGzb/vA1hwiWc6jm3MvQDTogQkiqIhJV0nBQBTU+3okKCFDy9WwferkHjtxib7t3xIUQtHxnIwtx4mpg26/HfwVNVDb4oI9RHmx5WGelRVlrtiw43zboCLaxv46AZeB3IlTkwouebTr1y2NjSpHz68WNFjHvupy3q8TFn3Hos2IAk4Ju5dCo8B3wP7VPr/FGaKiG+T+v+TQqIrOqMTL1VdWV1DdmcbO8KXBz6esmYWYKPwDL5b5FA1a0hwapHiom0r/cKaoqr+27/XcrS5UwSMbQAAAABJRU5ErkJggg==" alt="DeepWiki"></a>
[![GitHub Release](https://img.shields.io/github/release/mhiro2/tf-docs.nvim?style=flat)](https://github.com/mhiro2/tf-docs.nvim/releases/latest)
[![CI](https://github.com/mhiro2/tf-docs.nvim/actions/workflows/ci.yaml/badge.svg?branch=main)](https://github.com/mhiro2/tf-docs.nvim/actions/workflows/ci.yaml)
<img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="MIT License">

Open the *correct* Terraform documentation for the symbol under your cursor, with workspace-aware resolution:

- Resolves provider **namespace/name** from the current module's `required_providers`
- Resolves provider **version** from the workspace's `.terraform.lock.hcl`
- Opens Registry, Developer, or source docs for **provider-backed blocks and modules**
- Optional best-effort deep-link to an **attribute / nested block anchor**

This is designed to eliminate repeated Google searches and reduce context switching while authoring Terraform.

## 🎬 Demo

### Select a supported Terraform block from a list and open docs

<img src="https://github.com/user-attachments/assets/3632bc1a-7d29-4e37-83a9-73b94642e9f8" width="100%" alt="TfDocList: list and select" />

### Peek the resolved info without leaving Neovim

<img src="https://github.com/user-attachments/assets/7fce2021-aca3-4205-b8a4-b54fad63e620" width="100%" alt="TfDocPeek: quick preview" />

### Open the docs for the symbol under the cursor

> [!NOTE]
> this opens your external browser via `vim.ui.open()`.

<img src="https://github.com/user-attachments/assets/a3d5f753-caa4-4e6f-8866-e46e66b217e5" width="100%" alt="TfDocOpen: opens browser" />

## ✨ Features

- 🔎 Open the right Terraform docs for the symbol under your cursor:
  - `resource "<TYPE>" "<NAME>" { ... }`
  - `data "<TYPE>" "<NAME>" { ... }`
  - `ephemeral "<TYPE>" "<NAME>" { ... }`
  - `action "<TYPE>" "<NAME>" { ... }`
  - `list "<TYPE>" "<NAME>" { ... }` in `.tfquery.hcl` files
  - `module "<NAME>" { source = "..." }` *(best-effort)*
  - `provider "<NAME>" { ... }` and each `required_providers` entry (the
    provider's docs index)
  - Provider-defined function calls such as `provider::aws::arn_parse(...)`,
    in any expression
- 🧭 Resolve provider source (`namespace/name`) from the buffer's module directory, including OpenTofu `.tofu` files
- 🔒 Resolve provider version from the detected workspace root
- 🔗 Best-effort deep linking to the argument/block under cursor (`#anchor`, allowlist-based)
- 🌐 Open URLs via `vim.ui.open()` (cross-platform)
- 📋 Copy resolved URL to clipboard
- 👀 Peek resolved info (URL + trace) in a floating window
- 📋 List all supported Terraform blocks in the current buffer
- 🧪 Print a resolution trace for debugging
- 🧹 Clear internal caches

## ✅ Requirements

- Neovim **0.12+**
- Terraform/HCL Treesitter parser(s) are optional
  - If available, tf-docs uses Treesitter for more accurate cursor context detection
  - Without them, tf-docs falls back to a built-in stateful HCL structure scanner

No external commands are required for the default workflow.

## 📦 Installation

Using lazy.nvim:

```lua
{
  "mhiro2/tf-docs.nvim",
  ft = { "terraform", "hcl" },
  -- Keys with `ft` are buffer-local: lazy.nvim maps them only in Terraform/HCL
  -- buffers, and pressing one loads the plugin.
  --
  -- Note: many LSP setups map `K` to hover, so this uses `gK`. To keep `K` and
  -- route it (tf-docs -> hover), see the `LspAttach` example below.
  keys = {
    { "gK", "<cmd>TfDocOpen<cr>", ft = { "terraform", "hcl" }, desc = "Terraform: open docs" },
    { "gY", "<cmd>TfDocCopyUrl<cr>", ft = { "terraform", "hcl" }, desc = "Terraform: copy docs URL" },
  },
  config = function()
    require("tf-docs").setup()
  end,
}
```

To keep `K` and fall back to LSP hover when there are no docs to open, map it
after the LSP attaches. A `K` mapping created in an LSP `on_attach` would
otherwise override it:

```lua
vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local buf = args.buf
    local ft = vim.bo[buf].filetype
    if ft ~= "terraform" and ft ~= "hcl" then
      return
    end

    -- Run after other attach handlers so this mapping wins.
    vim.schedule(function()
      vim.keymap.set("n", "K", function()
        local tf = require("tf-docs")
        -- resolve() returns (url|nil, trace) without opening anything,
        -- so we can route to LSP hover when there's no docs to open.
        local url = tf.resolve(0)
        if url and url ~= "" then
          tf.open(0)
          return
        end
        vim.lsp.buf.hover()
      end, { buffer = buf, desc = "Terraform: docs or hover" })
    end)
  end,
})
```

If you want the optional Treesitter-based context detection, make sure a `terraform` or `hcl` parser is available on your `runtimepath`. With Neovim 0.12 this can be provided by any parser manager or by manually placing `parser/terraform.*` or `parser/hcl.*` on the `runtimepath`.

OpenTofu's `.tofu` files are read for provider resolution, but Neovim does not
detect their filetype yet. Map them to `terraform` so the keymaps above,
Treesitter, and your LSP setup apply to them too:

```lua
vim.filetype.add({ extension = { tofu = "terraform" } })
```

Now place the cursor inside a Terraform block and press `gK` (or `K` if you opted into the routing mapping above).

## 🧰 Commands

* `:TfDocOpen`
  Resolve a supported block under the cursor and open its documentation URL.
* `:TfDocCopyUrl`
  Resolve and copy the URL to your clipboard.
* `:TfDocDebug`
  Print a resolution trace (module directory, workspace root, module source
  and the variable or local it came from, provider source/version and any
  version fallback, kind/type, URL, and the error detail when resolution
  failed). The
  URL is resolved synchronously, so it reflects the registry-corrected slug only
  when it is already cached (see [How the docs slug is resolved](#how-the-docs-slug-is-resolved));
  otherwise it shows the heuristic URL.
* `:TfDocPeek`
  Show a lightweight "peek" UI (resolved URL + trace) in a floating window. Same
  synchronous behavior as `:TfDocDebug` regarding the slug.
* `:TfDocList`
  List all supported Terraform blocks in the current buffer. Select one to open its documentation.
* `:TfDocVersion`
  Display provider versions from the workspace root's `.terraform.lock.hcl` in a floating window.
* `:TfDocClearCache`
  Clear all internal resolution caches. Provider and lockfile caches normally
  refresh themselves when files change, including changes made outside Neovim.
  Registry lookups are kept until this command runs: editing Terraform files
  keeps every slug already looked up, and only a new symbol or provider version
  needs a fresh lookup.

## 🧩 Lua API

For keymaps and integrations, prefer the public functions on the `tf-docs`
module over requiring internal modules (`tf-docs.resolver`, `tf-docs.ui`, …),
whose layout may change without notice. `open`/`copy_url`/`peek`/`list`/`resolve`
take an optional `bufnr` (defaults to the current buffer) followed by an
optional scope `opts` table. `resolve` additionally accepts a precomputed
cursor `context`; `clear_cache` takes no arguments. For a buffer other than the
current one, the cursor comes from a window showing that buffer (in any tab
page), or else from where the cursor last left it (the `"` mark), never from
the current window.

```lua
local tf = require("tf-docs")

tf.open()        -- resolve the symbol under the cursor and open its docs
tf.copy_url()    -- resolve and copy the docs URL to the clipboard
tf.peek()        -- show the resolved URL + trace in a floating window
tf.list()        -- pick a supported block in the buffer and open its docs
tf.clear_cache() -- clear all internal resolution caches

-- resolve() returns the URL (or nil) and a trace without opening a browser
-- or showing the "unresolved" notification, so callers can route the result
-- themselves (e.g. K between tf-docs and LSP hover; see Installation).
-- It is synchronous: the URL carries the registry-corrected slug only when
-- that slug is already cached, otherwise the heuristic URL. open/copy_url/list
-- additionally perform the (async) registry lookup before acting.
local url, trace = tf.resolve()

-- Every action accepts explicit scopes for monorepo integrations. Normally
-- these are inferred from the buffer path and root_markers.
local scopes = {
  module_dir = "/repo/modules/network",
  workspace_root = "/repo/environments/production",
}
tf.open(0, scopes)
tf.copy_url(0, scopes)
tf.peek(0, scopes)
tf.list(0, scopes)
url, trace = tf.resolve(0, scopes)
```

The trace distinguishes `module_dir` (where `required_providers` is read) from
`workspace_root` (where `.terraform.lock.hcl` is read). Other fields include
`kind`, `type`, `provider_source`, `provider_version`, `url`, `reason` (why no
URL was resolved), `version_fallback` (why `provider_version` is not an exact
lock file pin; see [Fallbacks](#how-provider-resolution-works)), and `error`
(the detail of an internal error, with `reason = "exception"`).

## ⚙️ Configuration

Default configuration is intentionally conservative. You can override via:

```lua
require("tf-docs").setup({
  -- Workspace-root markers. The nearest marker directory wins; this order only
  -- breaks ties between markers in the same directory.
  root_markers = { ".terraform.lock.hcl", "terraform.tf", "main.tf", "terraform.tofu", "main.tofu", ".git" },

  -- Optional monorepo scope hook used by commands and Lua actions.
  scope_resolver = nil,

  default_namespace = "hashicorp",
  default_version = "latest",

  -- Best-effort attribute/block anchor links
  enable_anchor = true,
  anchor_providers_allowlist = {
    "hashicorp/aws",
    "hashicorp/google",
    "hashicorp/azurerm",
  },

  -- Override inferred provider name.
  -- Example: { ["google-beta"] = "google" } opens hashicorp/google docs for
  -- blocks with `provider = google-beta`.
  provider_overrides = {},

  -- Resolve the real docs slug via the Terraform Registry API.
  --
  -- The registry doc-page slug is the filename the provider authors chose, not a
  -- deterministic transform of the type: most hashicorp/google resources drop the
  -- prefix (google_compute_instance -> "compute_instance") but some keep it
  -- (google_service_account -> "google_service_account"), and resource vs data
  -- source can differ. When enabled, tf-docs asks the registry for the real slug,
  -- caches it for the session, and only falls back to the prefix-stripping
  -- heuristic if the API does not answer within `registry_timeout_ms`.
  -- Requires `curl`. Set to false to always use the (offline) heuristic.
  enable_registry_lookup = true,
  registry_timeout_ms = 1500,

  -- Module docs (best-effort)
  --
  -- If the cursor is inside:
  --   module "x" { source = "..." }
  -- tf-docs tries to resolve a URL from `source`:
  -- - Terraform Registry modules: "namespace/name/provider" or "registry.terraform.io/..."
  -- - VCS/URL sources: "https://...", "ssh://git@...", "git@host:org/repo",
  --   "github.com/org/repo", and "bitbucket.org/org/repo" are normalized to a
  --   browsable repository URL (the git:: prefix, "?ref=" query, "//subdir",
  --   trailing ".git", and URL credentials are stripped).
  -- Resolved URLs and traces never retain URL userinfo or query parameters.
  -- The source may be a quoted string, or (Terraform 1.15+, with variables
  -- declared `const = true`; OpenTofu infers it) `var.<name>`, `local.<name>`,
  -- or a quoted string interpolating them. Locals may chain through each
  -- other. A variable takes its `default`; in the root module (the workspace
  -- root) TF_VAR_<name> overrides it, and terraform.tfvars and *.auto.tfvars
  -- override both. Values a caller passes to a child module are not read, so
  -- a child module uses its defaults. Any other expression (function calls,
  -- conditionals, ...) is reported as unresolved instead of being guessed.
  -- If it can't build a URL, it falls back to "unresolved".
  -- Only http(s) URLs are opened; any other scheme is refused.
  enable_module_docs = true,

  -- UI backend for selection (e.g., `:TfDocList`).
  -- "auto": Call `vim.ui.select()` when a picker (or your own wrapper) has replaced it, otherwise use built-in.
  -- "builtin": Always use built-in simple float window UI.
  -- "vim": Always call `vim.ui.select()`, even Neovim's default one.
  ui_select_backend = "auto", -- "auto" | "builtin" | "vim"

  -- Notification threshold. Useful when debugging (`:TfDocDebug`), otherwise you can ignore it.
  log_level = "warn", -- "debug" | "info" | "warn" | "error"
})
```

### How provider resolution works

tf-docs treats Terraform's two filesystem scopes separately:

* The **module directory** is the directory containing the current buffer.
  All configuration files directly in that directory (`*.tf`, `*.tf.json`,
  and OpenTofu's `*.tofu` and `*.tofu.json`) are scanned for
  `required_providers`. Modified in-memory files,
  including new buffers that do not exist on disk yet, take precedence over
  disk.
* The **workspace root** is found by walking upward from the module directory.
  The nearest directory containing any `root_markers` entry wins; marker order
  only breaks ties in the same directory. Its `.terraform.lock.hcl` supplies
  provider versions.

For file discovery and ordering, tf-docs follows Terraform's and OpenTofu's
loading rules: basenames starting with `.`, ending with `~`, or wrapped in `#`
are ignored; a `.tofu` file hides the `.tf` file with the same name (and
`.tofu.json` hides `.tf.json`), as in OpenTofu, so a module that ships `.tofu`
files resolves the way OpenTofu reads it; normal files are processed
first; and override files (`override.tf` or `*_override.tf`, with any of the
four extensions) are applied afterward in filename order. A provider
declaration without an explicit `source` clears an earlier source and uses the
implied `hashicorp/<local-name>` address.

Terraform 1.17+ also accepts input variables and local values in a provider
`source`. tf-docs evaluates `var.<name>`, `local.<name>`, and quoted strings
interpolating them the same way as a module `source` (see `enable_module_docs`
below). A `source` with no static value uses the lock file's address when
exactly one locked provider has that name, and is reported as unresolved
(`provider-source-expression`) otherwise.

For monorepos where path-based discovery is insufficient, `scope_resolver`
can return `module_dir`, `workspace_root`, or both for each buffer. It applies
to `:TfDocOpen`, `:TfDocCopyUrl`, `:TfDocDebug`, `:TfDocPeek`, `:TfDocList`, and
`:TfDocVersion`, as well as the Lua actions. Explicit Lua action options take
precedence over the callback, and any still-missing field is discovered
automatically.

For example, a callback can read a buffer-local scope set by another plugin:

```lua
require("tf-docs").setup({
  scope_resolver = function(bufnr)
    -- { module_dir = "/repo/module", workspace_root = "/repo/env" }
    return vim.b[bufnr].tf_docs_scope
  end,
})
```

For a type like `google_compute_instance`:

1. Provider name is inferred from the prefix: `google`
   - If `provider = <alias>` is set in the block, that alias is preferred
2. The module directory's `required_providers` is consulted to resolve
   `source = "namespace/name"`
3. The workspace root's `.terraform.lock.hcl` is consulted to resolve the version
4. URL is generated for that `(namespace, name, version)` and opened

Provider addresses are compared case-insensitively, and the public registry
hostnames `registry.terraform.io` and `registry.opentofu.org` are dropped, so a
lock file written by OpenTofu still pins the version of `hashicorp/aws`.
Providers from any other hostname (for example HCP Terraform's
`app.terraform.io/<org>/<name>` private registry) have no public docs page, so
they are reported as unresolved instead of producing a broken URL.

Terraform's exact built-in types bypass this provider flow and Registry lookup:

* `terraform_data` opens the official Terraform Developer resource page
* `terraform_remote_state` opens the official Terraform Developer data-source page
* functions of the built-in provider (`terraform.io/builtin/terraform`, under
  any local name, or an undeclared `terraform`) open the official Terraform
  Developer function page

Their trace reports `terraform.io/builtin/terraform` as the provider source.

Fallbacks:

* If `required_providers` does not declare the provider, the lock file is
  searched for a provider of the same name (an entry without a version still
  counts). When several namespaces match, `default_namespace` wins, then the
  alphabetically first address. With no match,
  `<default_namespace>/<provider>` (`hashicorp/<provider>`) is used
* If the version cannot be pinned from `.terraform.lock.hcl`, tf-docs still
  resolves a URL and reports which fallback it used. `:TfDocPeek` and
  `:TfDocDebug` always show it next to the version, and opening or copying the
  URL notifies:

  | Fallback | Version used | Notice |
  |---|---|---|
  | `lockfile-missing`: no lock file in the workspace root | `default_version` (`latest`) | info |
  | `lockfile-unreadable`: the lock file exists but cannot be read | `default_version` (`latest`) | warn |
  | `lockfile-provider-missing`: the provider is not in the lock file | `default_version` (`latest`) | info |
  | `lockfile-version-missing`: the provider entry has no `version` | `default_version` (`latest`) | warn |
  | `lockfile-version-multiple`: the provider entry has several `version`s | the first one | warn |

### How the docs slug is resolved

The last path segment of a docs URL (the "slug") is **not** a deterministic
transform of the provider-backed block type — it is the documentation filename the
provider authors chose. Most resources drop the provider prefix
(`google_compute_instance` → `compute_instance`), but some keep it
(`google_service_account` → `google_service_account`), and the same name can
differ between a resource and a data source.

With `enable_registry_lookup = true` (default), tf-docs asks the Terraform
Registry API for the real slug, trying the prefix-stripped slug first and then
the full type name, and caches the answer for the session (concurrent opens of
the same symbol share one lookup). If the API does not
respond within `registry_timeout_ms`, it falls back to the prefix-stripping
heuristic so opening docs never blocks — the network result still backfills the
cache, so the next open for that provider version is instant and correct.

This requires `curl` and only applies to the public Terraform Registry
(`namespace/name` sources). Set `enable_registry_lookup = false` to always use
the offline heuristic.

### Provider hints and overrides

If a provider-backed block includes `provider = <alias>`, tf-docs prefers that
alias when inferring the provider. You can normalize aliases via
`provider_overrides` before URL building (e.g. `google-beta` -> `google`).

### UI customization for `:TfDocList`

The `:TfDocList` command uses a built-in simple float window UI by default. You can customize this behavior:

* **Auto (default)**: Uses `vim.ui.select()` whenever something has replaced
  Neovim's default implementation (telescope-ui-select, fzf-lua, snacks.nvim,
  mini.pick, dressing, your own wrapper, ...), otherwise the built-in list. It is
  checked on every call, so a lazily loaded picker is used as soon as it
  registers, and an installed picker that never registered is not.
* **Built-in**: Always use the built-in cursor-relative float window
* **Vim**: Always call `vim.ui.select()`, whatever is behind it

If you prefer a specific UI:

```lua
require("tf-docs").setup({
  ui_select_backend = "builtin", -- or "auto" (default) / "vim"
})
```

The built-in UI supports:
- Navigation: `j`/`k` or `<C-n>`/`<C-p>`
- Confirm: `<CR>`
- Cancel: `<Esc>` or `q`

#### Using your own picker (telescope / snacks / fzf-lua / mini.pick / ...)

tf-docs does not ship picker-specific integrations. Instead it goes through
`vim.ui.select()`, which every major picker can take over, and tags each call
with `kind = "tf-docs"` so you can theme or route it separately from other
prompts (LSP code actions, etc.).

List entries are formatted as aligned columns to work well with fuzzy matching:

```text
resource   aws_instance.web                      (line 3)
data       aws_ami.ubuntu                        (line 12)
ephemeral  aws_secretsmanager_secret_version.db  (line 20)
module     vpc                                   (line 31)
```

1. Make your picker handle `vim.ui.select()`:
   - telescope: load `telescope-ui-select.nvim`
   - fzf-lua: `require("fzf-lua").register_ui_select()` (or `ui_select = true` in its setup)
   - snacks.nvim: `picker = { ui_select = true }` in `require("snacks").setup()`
   - mini.pick: `vim.ui.select = require("mini.pick").ui_select`
2. Nothing else is needed: `ui_select_backend = "auto"` uses any replaced
   `vim.ui.select`, whichever picker or wrapper installed it.

To customize only tf-docs prompts, wrap `vim.ui.select` and branch on `opts.kind`:

```lua
local select = vim.ui.select
vim.ui.select = function(items, opts, on_choice)
  if opts and opts.kind == "tf-docs" then
    -- Any picker API works here; this example uses snacks.nvim.
    return Snacks.picker.select(items, vim.tbl_extend("force", opts, {
      layout = { preset = "select" },
    }), on_choice)
  end
  return select(items, opts, on_choice)
end
```

## 📚 Examples

### Resource

```hcl
resource "google_compute_instance" "vm" {
  # cursor anywhere inside this block
}
```

Opens:

* `https://registry.terraform.io/providers/hashicorp/google/<version>/docs/resources/compute_instance`

### Data source

```hcl
data "aws_ami" "ubuntu" {
  # ...
}
```

Opens:

* `https://registry.terraform.io/providers/hashicorp/aws/<version>/docs/data-sources/ami`

### Ephemeral resource, action, and list resource

`ephemeral` requires Terraform 1.10+; `action` and `list` require Terraform 1.14+.

```hcl
ephemeral "aws_ssm_parameter" "database_password" {
  name = "/secrets/database/password"
}

action "aws_events_put_events" "publish" {
  config {
    # ...
  }
}

# In a .tfquery.hcl file
list "aws_vpc" "existing" {
  provider = aws
}
```

These open the corresponding provider documentation categories:

* `.../docs/ephemeral-resources/ssm_parameter`
* `.../docs/actions/events_put_events`
* `.../docs/list-resources/vpc`

### Terraform built-ins

```hcl
resource "terraform_data" "bootstrap" {
  input = "ready"
}

data "terraform_remote_state" "network" {
  backend = "local"
}
```

These exact built-in types open their official Terraform Developer pages rather
than the discontinued `hashicorp/terraform` provider pages:

* `https://developer.hashicorp.com/terraform/language/resources/terraform-data`
* `https://developer.hashicorp.com/terraform/language/state/remote-state-data`

The built-in provider's functions, such as
`provider::terraform::encode_tfvars(...)`, open
`https://developer.hashicorp.com/terraform/language/functions/terraform-<name>`.

### Provider-defined functions (Terraform 1.8+ / OpenTofu 1.7+)

```hcl
locals {
  region = provider::aws::arn_parse(var.arn).region
  #        ^ cursor on the function name
}
```

Opens:

* `https://registry.terraform.io/providers/hashicorp/aws/<version>/docs/functions/arn_parse`

The local name between `provider::` and `::` resolves through
`required_providers` and the lock file like a block's provider does.
OpenTofu's `provider::<name>::<alias>::<function>(...)` form works too. Only a
call counts: a mention in a comment or a string, or a name without `(`, does
not.

### Custom provider source

```hcl
terraform {
  required_providers {
    mycloud = {
      source = "mycorp/mycloud"
    }
  }
}

resource "mycloud_instance" "x" {}
```

Opens:

* `https://registry.terraform.io/providers/mycorp/mycloud/<version>/docs/resources/instance`

### Provider configuration

```hcl
terraform {
  required_providers {
    mycloud = {            # <- cursor anywhere in this entry
      source = "mycorp/mycloud"
    }
  }
}

provider "mycloud" {       # <- or anywhere in this block
  region = "us-east-1"
}
```

Opens the provider's docs index, with the version from the lock file:

* `https://registry.terraform.io/providers/mycorp/mycloud/<version>/docs`

### Anchors (best-effort)

If your cursor is on `boot_disk` inside `google_compute_instance`, tf-docs may append:

* `#boot_disk-1`

The innermost provider argument or nested block under the cursor is used, and a
`dynamic "x"` block links to `x`. Terraform meta-arguments and meta blocks
(`count`, `for_each`, `depends_on`, `provider`, `lifecycle`, `provisioner`,
`connection`) are not provider arguments, so the cursor on them (or anywhere
inside them) opens the page without an anchor.

Anchor behavior is not guaranteed across all providers and is intentionally limited by allowlist.

## 🛠️ Troubleshooting

### “No supported Terraform block under cursor”

* Ensure your buffer filetype is `terraform` or `hcl`:

  * `:set filetype?`
* If detection is inaccurate in complex files, ensure a `terraform` or `hcl` Treesitter parser is available on your `runtimepath`

### Wrong provider namespace or version

* Check `:TfDocDebug` output
* Ensure:

  * `terraform { required_providers { ... } }` exists in a `.tf`, `.tf.json`,
    `.tofu`, or `.tofu.json` file directly in the module directory
  * `.terraform.lock.hcl` exists in the detected workspace root
* For monorepos, inspect both `module directory` and `workspace root` in
  `:TfDocDebug`. The nearest marker directory wins; use `scope_resolver` for
  commands or explicit scope options on any Lua action when an integration
  needs different scopes.

### Cache invalidation

tf-docs caches parsed `required_providers`, lockfile data, Registry responses,
and Treesitter context. Required-provider and lockfile entries carry filesystem
signatures, so creation, replacement, and updates made by `terraform init`, Git,
another editor, or a terminal are detected on the next resolution. Negative
entries for missing files refresh when those files appear. Modified in-memory
module files take precedence over disk, including new buffers that have not
been saved yet. Registry responses describe published provider versions, so
saving files does not clear them; they live for the session.

You can clear every cache manually with `:TfDocClearCache` when troubleshooting.

### Health check

Use `:checkhealth tf-docs` to verify your environment (Neovim version, `vim.ui.open`, optional Treesitter parser availability).

### Linux/macOS/Windows open behavior

* This plugin uses `vim.ui.open()` (available since Neovim 0.10.0).
* If `vim.ui.open()` fails, tf-docs logs the error via `vim.notify` (see `:messages`).
* If your system cannot open URLs, verify your Neovim build and OS integration.

## ❓ FAQ

### Why not just use Terraform CLI for schema?

This plugin focuses on opening the right Terraform documentation quickly and avoids external dependencies by default.

### Isn’t there already a plugin for this?

Yes—several plugins open Terraform docs. `tf-docs.nvim` differentiates by being **workspace-aware** (namespace + lockfile version) and by focusing on cursor-context-first UX.

## 📄 License

MIT License. See [LICENSE](./LICENSE).
