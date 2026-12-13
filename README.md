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

Place the cursor and run `:TfDocOpen` (or your keymap):

| Cursor on | Opens |
|---|---|
| `resource`, `data`, `ephemeral`, `action`, or `list` block | The type's page in the provider docs |
| `module` block with a Registry or remote source | The Registry module page at the pinned or installed version, or the source repository |
| `provider` block or `required_providers` entry | The provider's docs index |
| `provider::aws::arn_parse(...)` call | The function's page in the provider docs |
| A reference such as `aws_vpc.main.id`, `data.aws_ami.ubuntu.id`, or `module.vpc.vpc_id` | The docs of the block it names, as declared in the module |
| Terraform built-ins: `terraform_data`, `terraform_remote_state`, `provider::terraform::*` | The official Terraform Developer page |
| A provider argument or nested block | The same page, with an `#anchor` when available (best-effort) |

For example, `data "aws_ami" "ubuntu" {}` opens
`https://registry.terraform.io/providers/hashicorp/aws/<version>/docs/data-sources/ami`.

- 🧭 Provider source from the module's `required_providers`, including
  OpenTofu `.tofu` files and sources built from variables and locals
- 🔒 Provider version from the workspace's `.terraform.lock.hcl`
- 📋 Copy the URL, peek it in a floating window, or pick a block from a list
- 🧪 Print a resolution trace when something looks wrong

`ephemeral` needs Terraform 1.10+, `action` and `list` (in `.tfquery.hcl`
files) need 1.14+, and provider-defined functions need Terraform 1.8+ or
OpenTofu 1.7+.

## ✅ Requirements

- Neovim **0.12+**
- Optional: a `terraform` or `hcl` Treesitter parser for more accurate cursor
  detection. Without one, tf-docs uses its built-in HCL scanner.
- Optional: `curl`, to look up the exact docs page name in the Terraform
  Registry

## 📦 Installation

Using lazy.nvim:

```lua
{
  "mhiro2/tf-docs.nvim",
  ft = { "terraform", "hcl" },
  -- Many LSP setups map `K` to hover, so this uses `gK`.
  keys = {
    { "gK", "<cmd>TfDocOpen<cr>", ft = { "terraform", "hcl" }, desc = "Terraform: open docs" },
    { "gY", "<cmd>TfDocCopyUrl<cr>", ft = { "terraform", "hcl" }, desc = "Terraform: copy docs URL" },
  },
  config = function()
    require("tf-docs").setup()
  end,
}
```

Neovim does not detect OpenTofu's `.tofu` files yet. Map them to `terraform`
so the keymaps, Treesitter, and your LSP setup apply to them too:

```lua
vim.filetype.add({ extension = { tofu = "terraform" } })
```

<details>
<summary>Use <code>K</code> for docs and fall back to LSP hover</summary>

Map `K` after the LSP attaches, so a `K` mapping from `on_attach` does not
override it:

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
        -- resolve() returns (url|nil, trace) without opening anything.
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

</details>

## 🧰 Commands

| Command | Description |
|---|---|
| `:TfDocOpen` | Open the docs for the symbol under the cursor |
| `:TfDocCopyUrl` | Copy the docs URL to the clipboard (or the unnamed register without clipboard support) |
| `:TfDocPeek` | Show the URL and resolution trace in a floating window |
| `:TfDocList` | List the blocks in the buffer and open the selected one's docs |
| `:TfDocVersion` | Show the provider versions in the lock file |
| `:TfDocDebug` | Print the resolution trace |
| `:TfDocClearCache` | Clear all internal caches |

The same actions are available from Lua (`require("tf-docs").open()`,
`.copy_url()`, `.peek()`, `.list()`, `.resolve()`, `.clear_cache()`); see
`:help tf-docs.nvim-api`.

## ⚙️ Configuration

The defaults:

```lua
require("tf-docs").setup({
  -- Files that mark the workspace root (where the lock file is read).
  root_markers = { ".terraform.lock.hcl", "terraform.tf", "main.tf", "terraform.tofu", "main.tofu", ".git" },
  -- function(bufnr) -> { module_dir?, workspace_root? } for monorepos.
  scope_resolver = nil,

  -- Used when the provider or its version cannot be resolved.
  default_namespace = "hashicorp",
  default_version = "latest",

  -- Link to the argument or nested block under the cursor.
  enable_anchor = true,
  anchor_providers_allowlist = { "hashicorp/aws", "hashicorp/google", "hashicorp/azurerm" },

  -- Map a provider name to another, e.g. { ["google-beta"] = "google" }.
  provider_overrides = {},

  -- Ask the Terraform Registry for the exact docs page name (needs curl).
  enable_registry_lookup = true,
  registry_timeout_ms = 1500,

  -- Open docs for module blocks.
  enable_module_docs = true,

  -- Picker for :TfDocList: "auto" | "builtin" | "vim".
  ui_select_backend = "auto",

  log_level = "warn", -- "debug" | "info" | "warn" | "error"
})
```

Every option is described in `:help tf-docs.nvim-config`.

## 🔍 How it works

tf-docs reads two directories, as Terraform does:

- The **module directory** (the buffer's directory) supplies the provider
  source from `required_providers` in its `.tf`, `.tf.json`, `.tofu`, and
  `.tofu.json` files. Unsaved buffers count.
- The **workspace root** (the nearest directory with a `root_markers` entry)
  supplies the provider version from `.terraform.lock.hcl`.

For `google_compute_instance`, tf-docs takes the provider name `google` (or
the block's `provider = <alias>`), looks up its source in `required_providers`,
pins the version from the lock file, and opens
`https://registry.terraform.io/providers/hashicorp/google/<version>/docs/resources/compute_instance`.

A module or provider `source` written as `var.<name>`, `local.<name>`, or a
string interpolating them is evaluated from the variable's `default`, and in
the root module from `TF_VAR_*` and the automatically loaded tfvars files.
A Registry module opens the version its `version` pins, or else the version
`terraform init` installed (from `.terraform/modules/modules.json`).
An undeclared provider falls back to the lock file and then
`default_namespace`, and a version missing from the lock file falls back to
`default_version`. `:TfDocPeek` shows what each step resolved and which
fallback was used.

The full rules (file loading order, variable precedence, version fallbacks,
and the docs page lookup) are in `:help tf-docs.nvim-resolution`.

<details>
<summary>Monorepos: set the scopes yourself</summary>

When the nearest marker is not the right directory, `scope_resolver` can
return `module_dir`, `workspace_root`, or both for each buffer. Explicit Lua
options take precedence, and any missing field is discovered automatically.

```lua
require("tf-docs").setup({
  scope_resolver = function(bufnr)
    -- { module_dir = "/repo/module", workspace_root = "/repo/env" }
    return vim.b[bufnr].tf_docs_scope
  end,
})

-- Or per call:
require("tf-docs").open(0, { workspace_root = "/repo/environments/production" })
```

</details>

<details>
<summary>Use your own picker for <code>:TfDocList</code></summary>

With `ui_select_backend = "auto"`, `:TfDocList` uses any picker that replaces
`vim.ui.select()`:

- telescope: load `telescope-ui-select.nvim`
- fzf-lua: `require("fzf-lua").register_ui_select()`
- snacks.nvim: `picker = { ui_select = true }`
- mini.pick: `vim.ui.select = require("mini.pick").ui_select`

tf-docs calls it with `kind = "tf-docs"`, so a wrapper can style its prompts
separately. See `:help tf-docs.nvim-picker`.

</details>

## 🛠️ Troubleshooting

- Run `:TfDocPeek` or `:TfDocDebug` to see the module directory, workspace
  root, provider source and version, and why resolution failed.
- Run `:checkhealth tf-docs` to check the Neovim version, `vim.ui.open()`,
  and the Treesitter parsers.
- Run `:TfDocClearCache` if the docs page name looks stale. Other caches
  refresh themselves when files change.

More in `:help tf-docs.nvim-troubleshooting`.

## 📖 Documentation

The full reference is in [`:help tf-docs.nvim`](./doc/tf-docs.nvim.txt).

## ❓ FAQ

### Why not just use Terraform CLI for schema?

This plugin focuses on opening the right Terraform documentation quickly and avoids external dependencies by default.

### Isn’t there already a plugin for this?

Yes—several plugins open Terraform docs. `tf-docs.nvim` differentiates by being **workspace-aware** (namespace + lockfile version) and by focusing on cursor-context-first UX.

## 📄 License

MIT License. See [LICENSE](./LICENSE).
