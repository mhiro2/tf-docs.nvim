local M = {}

---@class TfDocsCacheEntry
---@field value any
---@field signature string

---@type table<string, TfDocsCacheEntry>
local required_cache = {}
---@type table<string, TfDocsCacheEntry>
local scope_cache = {}
---@type table<string, TfDocsCacheEntry>
local lockfile_cache = {}
---@type table<string, TfDocsCacheEntry>
local module_manifest_cache = {}
---@type table<string, TfDocsCacheEntry>
local declarations_cache = {}
-- Registry v2 lookups (session-lived, no TTL). Provider version metadata and
-- resolved doc slugs are stable for a given provider version, so they are kept
-- until an explicit :TfDocClearCache. Editing Terraform files never clears
-- them: the required_providers and lockfile entries are validated by file
-- signature instead.
---@type table<string, { versions: table<string, string>, latest: string|nil }>
local provider_versions_cache = {}
---@type table<string, string>
local slug_cache = {}

---@param module_dir string
---@param signature string
---@return table|nil
function M.get_required(module_dir, signature)
  local entry = required_cache[module_dir]
  if entry and entry.signature == signature then
    return entry.value
  end
  return nil
end

---@param module_dir string
---@param value table
---@param signature string
function M.set_required(module_dir, value, signature)
  required_cache[module_dir] = { value = value, signature = signature }
end

---@param module_dir string
---@param signature string
---@return TfDocsStaticScope|nil
function M.get_scope(module_dir, signature)
  local entry = scope_cache[module_dir]
  if entry and entry.signature == signature then
    return entry.value
  end
  return nil
end

---@param module_dir string
---@param value TfDocsStaticScope
---@param signature string
function M.set_scope(module_dir, value, signature)
  scope_cache[module_dir] = { value = value, signature = signature }
end

---@param workspace_root string
---@param signature string
---@return TfDocsLockfile|nil
function M.get_lockfile(workspace_root, signature)
  local entry = lockfile_cache[workspace_root]
  if entry and entry.signature == signature then
    return entry.value
  end
  return nil
end

---@param workspace_root string
---@param value TfDocsLockfile
---@param signature string
function M.set_lockfile(workspace_root, value, signature)
  lockfile_cache[workspace_root] = { value = value, signature = signature }
end

---@param path string
---@param signature string
---@return TfDocsModuleManifestEntry[]|nil
function M.get_module_manifest(path, signature)
  local entry = module_manifest_cache[path]
  if entry and entry.signature == signature then
    return entry.value
  end
  return nil
end

---@param path string
---@param value TfDocsModuleManifestEntry[]
---@param signature string
function M.set_module_manifest(path, value, signature)
  module_manifest_cache[path] = { value = value, signature = signature }
end

---@param module_dir string
---@param signature string
---@return table<string, TfDocsDeclaration>|nil
function M.get_declarations(module_dir, signature)
  local entry = declarations_cache[module_dir]
  if entry and entry.signature == signature then
    return entry.value
  end
  return nil
end

---@param module_dir string
---@param value table<string, TfDocsDeclaration>
---@param signature string
function M.set_declarations(module_dir, value, signature)
  declarations_cache[module_dir] = { value = value, signature = signature }
end

---Provider version metadata for a registry source ("namespace/name").
---@param source string
---@return { versions: table<string, string>, latest: string|nil }|nil
function M.get_provider_versions(source)
  return provider_versions_cache[source]
end

---@param source string
---@param value { versions: table<string, string>, latest: string|nil }
function M.set_provider_versions(source, value)
  provider_versions_cache[source] = value
end

---Resolved Terraform Registry doc slug for a (source, version, category, type) key.
---@param key string
---@return string|nil
function M.get_slug(key)
  return slug_cache[key]
end

---@param key string
---@param slug string
function M.set_slug(key, slug)
  slug_cache[key] = slug
end

-- Bumped by every clear() so asynchronous work started before a clear can tell
-- that its result must not repopulate the fresh cache.
local generation = 0

---@return integer
function M.generation()
  return generation
end

function M.clear()
  generation = generation + 1
  required_cache = {}
  scope_cache = {}
  lockfile_cache = {}
  module_manifest_cache = {}
  declarations_cache = {}
  provider_versions_cache = {}
  slug_cache = {}
end

return M
