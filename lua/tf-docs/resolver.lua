local config = require("tf-docs.config")
local declarations = require("tf-docs.declarations")
local hcl = require("tf-docs.hcl")
local lockfile = require("tf-docs.lockfile")
local module_manifest = require("tf-docs.module_manifest")
local provider_address = require("tf-docs.provider_address")
local required_providers = require("tf-docs.required_providers")
local root = require("tf-docs.root")
local static_eval = require("tf-docs.static_eval")
local ts = require("tf-docs.ts")
local url = require("tf-docs.url")
local version_constraint = require("tf-docs.version_constraint")

local M = {}

local BUILTIN_PROVIDER = "terraform.io/builtin/terraform"

---@class TfDocsResolveOpts: TfDocsScopeOpts
---@field context? TfDocsContext

---@alias TfDocsVersionFallback
---| "lockfile-missing" # no .terraform.lock.hcl at the workspace root
---| "lockfile-unreadable" # .terraform.lock.hcl exists but could not be read
---| "lockfile-provider-missing" # the lock file does not list the provider
---| "lockfile-version-missing" # the provider entry has no version
---| "lockfile-version-multiple" # the provider entry has several versions; the first is used

---@class TfDocsTrace
---@field module_dir string|nil
---@field workspace_root string|nil
---@field kind string|nil
---@field type string|nil
---@field module_source string|nil Normalized module source without credentials or query parameters.
---@field module_source_expression string|nil The variable/local expression the module source came from.
---@field module_source_reason string|nil
---@field module_version string|nil The Registry module version the URL pins.
---@field module_version_from "version"|"modules.json"|nil Where module_version came from.
---@field module_version_expression string|nil The variable/local expression the module version came from.
---@field provider string|nil
---@field provider_source string|nil
---@field provider_version string|nil
---@field version_fallback TfDocsVersionFallback|nil Why provider_version is not an exact lock file pin.
---@field reference string|nil Address of the reference under the cursor, such as aws_instance.web.
---@field anchor string|nil
---@field url string|nil
---@field reason string|nil
---@field error string|nil

---@param type_name string|nil
---@param provider_hint string|nil
---@param overrides table<string, string>
---@return string|nil
local function infer_provider(type_name, provider_hint, overrides)
  local p = provider_hint
  if not p or p == "" then
    if not type_name then
      return nil
    end
    -- The implied provider is the type's first word: aws_instance -> aws,
    -- and a type without an underscore names its provider (http -> http).
    p = type_name:match("^([^_]+)")
    if not p then
      return nil
    end
  end
  return overrides[p] or p
end

---@param source string
---@param allowlist string[]
---@return boolean
local function allow_anchor(source, allowlist)
  for _, item in ipairs(allowlist) do
    if item == source then
      return true
    end
  end
  return false
end

---The version a Registry module call uses: a literal `version` that pins one
---version; else the version `terraform init` installed, while the installed
---module still has the same source and satisfies a literal constraint; else
---a `version` expression that evaluates to one version. The installed
---version wins over an evaluated one because the evaluation sees only
---defaults, not the values a caller or `init -var` passed.
---@param context TfDocsContext
---@param module_source string
---@param module_dir string|nil
---@param workspace_root string|nil
---@param trace TfDocsTrace
---@return string|nil version, "version"|"modules.json"|nil from
local function pinned_module_version(context, module_source, module_dir, workspace_root, trace)
  local literal = context.module_version or hcl.parenthesized_literal(context.module_version_expression)
  local exact = literal and version_constraint.exact(literal)
  if exact then
    return exact, "version"
  end

  -- Only a literal constraint can rule the installed version out: an
  -- evaluated one may differ from the value init actually used.
  local installed = module_manifest.installed(workspace_root, module_dir, context.module_name)
  if
    installed
    and installed.version
    and installed.registry_source == module_manifest.registry_source(module_source)
    and (not literal or version_constraint.allows(literal, installed.version))
  then
    local version = version_constraint.parse(installed.version)
    if version then
      return version_constraint.format(version), "modules.json"
    end
  end

  local expression = context.module_version_expression
  if expression and not literal then
    trace.module_version_expression = expression
    local evaluated = static_eval.evaluate(expression, static_eval.scope(module_dir, workspace_root))
    exact = evaluated and version_constraint.exact(evaluated)
    if exact then
      return exact, "version"
    end
  end
  return nil, nil
end

---Context of the block a reference under the cursor names, completed with
---what its declaration in the module says (the provider of a resource, the
---source and version of a module, override files applied). A prefixed
---reference (data., resource., ...) stands without a declaration, which may
---be out of reach, such as a data source scoped to a `check` block. Any other
---reference that names no declared block may be a local symbol, such as an
---iterator, and gives way to the enclosing block.
---@param context TfDocsContext
---@param module_dir string|nil
---@return TfDocsContext|nil context, string|nil address
local function follow_reference(context, module_dir)
  local declaration = declarations.find(module_dir, context.kind, context.type, context.reference_name)
  if not declaration and not context.reference_prefixed then
    return context.enclosing, nil
  end

  local address
  if context.kind == "module" then
    address = "module." .. context.reference_name
  elseif context.kind == "resource" then
    address = context.type .. "." .. context.reference_name
  else
    address = string.format("%s.%s.%s", context.kind, context.type, context.reference_name)
  end
  local followed = vim.tbl_extend("force", {}, context, declaration or {})
  followed.reference_name = nil
  followed.reference_prefixed = nil
  followed.enclosing = nil
  return followed, address
end

---@param bufnr number
---@param opts TfDocsResolveOpts|nil
---@return string|nil, TfDocsTrace
function M.resolve(bufnr, opts)
  local cfg = config.get()
  local trace = {}
  opts = opts or {}

  local scopes = root.resolve_scopes(bufnr, cfg, opts)
  local module_dir = scopes.module_dir
  local workspace_root = scopes.workspace_root
  trace.module_dir = module_dir
  trace.workspace_root = workspace_root

  local context = opts.context or ts.get_context(bufnr)
  if context and context.reference_name then
    context, trace.reference = follow_reference(context, module_dir)
  end
  if not context then
    trace.reason = "no-context"
    return nil, trace
  end

  trace.kind = context.kind
  trace.type = context.type
  trace.module_source_reason = context.module_source_reason
  trace.anchor = context.anchor_candidate

  if context.kind == "module" then
    if not cfg.enable_module_docs then
      trace.reason = "module-disabled"
      return nil, trace
    end

    local module_source = context.module_source
    local expression = context.module_source_expression
    if not module_source and expression then
      trace.module_source_expression = expression
      module_source = static_eval.evaluate(expression, static_eval.scope(module_dir, workspace_root))
      if module_source then
        trace.module_source_reason = nil
      end
    end

    local module_url, safe_source, registry_address = url.module_url(module_source or "")
    trace.module_source = safe_source
    if not module_url then
      trace.reason = trace.module_source_reason or "module-source-unresolved"
      return nil, trace
    end

    if registry_address then
      local version, from = pinned_module_version(context, module_source, module_dir, workspace_root, trace)
      if version then
        module_url = url.module_version_url(registry_address, version)
        trace.module_version = version
        trace.module_version_from = from
      end
    end

    trace.url = module_url
    return module_url, trace
  end

  local builtin_url = url.builtin_url(context.kind, context.type)
  if builtin_url then
    trace.provider = "terraform"
    trace.provider_source = BUILTIN_PROVIDER
    trace.url = builtin_url
    return builtin_url, trace
  end

  local provider = infer_provider(context.type, context.provider_hint, cfg.provider_overrides)
  if not provider then
    trace.reason = "provider-unresolved"
    return nil, trace
  end
  trace.provider = provider

  local required = required_providers.resolve(module_dir, workspace_root)

  -- The built-in provider's functions are documented with the language. A
  -- module names it in required_providers, under any local name; an
  -- undeclared `terraform` can only mean it, since hashicorp/terraform has no
  -- functions.
  if
    context.kind == "function"
    and context.type
    and (required[provider] == BUILTIN_PROVIDER or (provider == "terraform" and required[provider] == nil))
  then
    trace.provider_source = BUILTIN_PROVIDER
    trace.url = url.builtin_function_url(context.type)
    return trace.url, trace
  end

  local lock = lockfile.resolve(workspace_root)

  local source = required[provider]
  if source == false then
    -- required_providers declares the provider with a source expression that
    -- has no static value. The lock file still knows the address, but only an
    -- unambiguous match is safe: the expression may pick any namespace.
    source = lockfile.find_source_by_name(lock, provider)
    if not source then
      trace.reason = "provider-source-expression"
      return nil, trace
    end
  end
  source = source
    or lockfile.find_source_by_name(lock, provider, cfg.default_namespace)
    or (cfg.default_namespace .. "/" .. provider)
  trace.provider_source = source

  -- Docs URLs only exist for public-registry providers. A private registry
  -- host (HCP Terraform, Terraform Enterprise, ...) must not be turned into a
  -- registry.terraform.io path that does not exist.
  if not provider_address.is_public(source) then
    trace.reason = "provider-source-unsupported"
    return nil, trace
  end

  local version = lock.versions[source]
  local meta = lock.meta[source]
  if lock.state == "missing" then
    trace.version_fallback = "lockfile-missing"
  elseif lock.state == "unreadable" then
    trace.version_fallback = "lockfile-unreadable"
  elseif meta and meta.version_multiple then
    trace.version_fallback = "lockfile-version-multiple"
  elseif meta and meta.version_missing then
    trace.version_fallback = "lockfile-version-missing"
  elseif not version then
    trace.version_fallback = "lockfile-provider-missing"
  end
  version = version or cfg.default_version
  trace.provider_version = version

  local type_prefix = context.type and context.type:match("^([^_]+)_") or provider

  local base_url
  if context.kind == "provider" then
    base_url = url.provider_base(source, version)
  elseif context.kind == "function" and context.type then
    base_url = url.docs_url(source, version, "functions", context.type)
  elseif context.type then
    base_url = url.provider_doc_url(context.kind, source, version, context.type, type_prefix)
  end

  if not base_url then
    trace.reason = "url-unresolved"
    return nil, trace
  end

  if cfg.enable_anchor and trace.anchor and allow_anchor(source, cfg.anchor_providers_allowlist) then
    base_url = url.with_anchor(base_url, trace.anchor)
  end

  trace.url = base_url
  return base_url, trace
end

return M
