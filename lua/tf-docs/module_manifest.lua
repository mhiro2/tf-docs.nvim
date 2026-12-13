local cache = require("tf-docs.cache")
local utils = require("tf-docs.utils")

-- Reads the module manifest that `terraform init` (and `tofu init`) writes to
-- <data dir>/modules/modules.json, which records the source and the version
-- installed for every module call in the configuration.

local M = {}

---@class TfDocsModuleManifestEntry
---@field key string Module call path, such as "vpc" or "network.subnets"; "" for the root module.
---@field version string|nil The installed version; nil for a non-Registry source.
---@field registry_source string|nil Comparable form of a public Registry source (see registry_source).
---@field dir string|nil Directory the module was installed or found in, relative to where init ran.

local PUBLIC_REGISTRY_HOSTS = { "registry.terraform.io/", "registry.opentofu.org/" }

---A public Registry module source in a form that compares equal however it
---is written: "namespace/name/provider" plus any "//subdirectory", lower
---case, without the public registry host or a query.
---@param source string
---@return string|nil
function M.registry_source(source)
  local normalized = source:lower():gsub("[?#].*$", "")
  for _, host in ipairs(PUBLIC_REGISTRY_HOSTS) do
    if vim.startswith(normalized, host) then
      normalized = normalized:sub(#host + 1)
      break
    end
  end
  local address = normalized:match("^([^/]+/[^/]+/[^/]+)") or ""
  if not address:match("^[%w-]+/[%w-]+/[%w-]+$") then
    return nil
  end
  local rest = normalized:sub(#address + 1)
  if rest ~= "" and not vim.startswith(rest, "//") then
    return nil
  end
  return normalized
end

---The manifest of a configuration initialized in `root`. A relative
---TF_DATA_DIR is resolved against the directory init runs in. An absolute
---one is shared by every directory, so the directory init ran in, which the
---manifest's relative paths depend on, cannot be told; it is not read.
---@param root string
---@return string|nil
local function manifest_path(root)
  local data_dir = vim.env.TF_DATA_DIR
  if not data_dir or data_dir == "" then
    data_dir = ".terraform"
  end
  if vim.fn.isabsolutepath(data_dir) == 1 then
    return nil
  end
  return vim.fs.joinpath(root, data_dir, "modules", "modules.json")
end

---@param text string
---@return TfDocsModuleManifestEntry[]
local function parse(text)
  local ok, decoded = pcall(vim.json.decode, text)
  local modules = ok and type(decoded) == "table" and decoded.Modules or nil
  if type(modules) ~= "table" then
    return {}
  end

  local entries = {}
  for _, module in ipairs(modules) do
    if type(module) == "table" and type(module.Key) == "string" then
      entries[#entries + 1] = {
        key = module.Key,
        version = type(module.Version) == "string" and module.Version ~= "" and module.Version or nil,
        registry_source = type(module.Source) == "string" and M.registry_source(module.Source) or nil,
        dir = type(module.Dir) == "string" and module.Dir or nil,
      }
    end
  end
  return entries
end

---@param path string
---@return TfDocsModuleManifestEntry[]
local function load(path)
  local cached = cache.get_module_manifest(path, utils.file_signature(path))
  if cached then
    return cached
  end

  local content, signature = utils.read_source(path)
  local entries = content and parse(content) or {}
  cache.set_module_manifest(path, entries, signature)
  return entries
end

---@param entries TfDocsModuleManifestEntry[]
---@param root string Canonical directory init ran in.
---@param module_dir string Canonical module directory.
---@param name string
---@return TfDocsModuleManifestEntry|nil entry, boolean known Whether the manifest knows module_dir.
local function lookup(entries, root, module_dir, name)
  local by_key = {}
  local callers = {}
  for _, entry in ipairs(entries) do
    by_key[entry.key] = entry
    if entry.dir then
      local dir = vim.fn.isabsolutepath(entry.dir) == 1 and entry.dir or vim.fs.joinpath(root, entry.dir)
      -- Resolved here rather than cached, so a retargeted symbolic link counts.
      if utils.canonical_path(dir) == module_dir then
        callers[#callers + 1] = entry.key
      end
    end
  end
  if #callers == 0 and module_dir == root then
    callers[1] = ""
  end

  local found
  for _, caller in ipairs(callers) do
    local entry = by_key[caller == "" and name or caller .. "." .. name]
    if entry then
      if found and (found.registry_source ~= entry.registry_source or found.version ~= entry.version) then
        return nil, true
      end
      found = entry
    end
  end
  return found, #callers > 0
end

---The manifest entry of the module call `name` made from `module_dir`. The
---manifest is looked for in the workspace root and then in every directory
---above the module (as opened and with symbolic links resolved), since a
---child module is usually detected as a workspace of its own. The first
---manifest that knows `module_dir` (as the root module, or as the directory
---a module call was installed in) answers. When that directory is called
---from several places and the installed modules differ, the answer is
---ambiguous and nil is returned.
---@param workspace_root string|nil
---@param module_dir string|nil
---@param name string|nil
---@return TfDocsModuleManifestEntry|nil
function M.installed(workspace_root, module_dir, name)
  if not module_dir or not name or name == "" then
    return nil
  end

  local canonical_dir = utils.canonical_path(module_dir)
  local roots = workspace_root and { workspace_root } or {}
  for _, dir in ipairs({ vim.fs.normalize(module_dir), canonical_dir }) do
    roots[#roots + 1] = dir
    for parent in vim.fs.parents(dir) do
      roots[#roots + 1] = parent
    end
  end

  local seen = {}
  for _, candidate in ipairs(roots) do
    local root = utils.canonical_path(candidate)
    local path = manifest_path(root)
    if path and not seen[root] then
      seen[root] = true
      local entries = load(path)
      if #entries > 0 then
        local entry, known = lookup(entries, root, canonical_dir, name)
        if known then
          return entry
        end
      end
    end
  end
  return nil
end

return M
