local cache = require("tf-docs.cache")
local hcl = require("tf-docs.hcl")
local provider_address = require("tf-docs.provider_address")
local utils = require("tf-docs.utils")

local M = {}

---@class TfDocsLockfileMeta
---@field version_missing boolean|nil
---@field version_multiple boolean|nil

---@type table<string, table<string, TfDocsLockfileMeta>>
local meta_by_workspace = {}

---@param source string
---@return string
local function normalize_source(source)
  return provider_address.normalize(source) or source
end

---@param text string
---@return table<string, string>
function M.parse_text(text)
  local versions = {}
  local meta = {}

  local tokens = hcl.tokenize(text)
  local i = 1
  local n = #tokens

  local function peek(offset)
    local idx = i + (offset or 0)
    if idx < 1 or idx > n then
      return nil
    end
    return tokens[idx]
  end

  while i <= n do
    local t = tokens[i]
    if t.kind == "ident" and t.value == "provider" then
      local label = peek(1)
      local open = peek(2)
      if label and label.kind == "string" and open and open.kind == "symbol" and open.value == "{" then
        local source = normalize_source(label.value)

        i = i + 3
        local depth = 1
        local found_versions = {}

        while i <= n and depth > 0 do
          local cur = tokens[i]
          if cur.kind == "symbol" and cur.value == "{" then
            depth = depth + 1
            i = i + 1
          elseif cur.kind == "symbol" and cur.value == "}" then
            depth = depth - 1
            i = i + 1
          elseif depth == 1 and cur.kind == "ident" and cur.value == "version" then
            local eq = peek(1)
            local val = peek(2)
            if eq and eq.kind == "symbol" and eq.value == "=" and val and val.kind == "string" then
              found_versions[#found_versions + 1] = val.value
              i = i + 3
            else
              i = i + 1
            end
          else
            i = i + 1
          end
        end

        if #found_versions == 1 then
          versions[source] = found_versions[1]
        elseif #found_versions == 0 then
          meta[source] = meta[source] or {}
          meta[source].version_missing = true
        else
          versions[source] = found_versions[1]
          meta[source] = meta[source] or {}
          meta[source].version_multiple = true
        end
      else
        i = i + 1
      end
    else
      i = i + 1
    end
  end

  return versions, meta
end

---@param workspace_root string|nil
---@return table<string, string>
function M.resolve(workspace_root)
  if not workspace_root then
    return {}
  end

  local path = vim.fs.joinpath(workspace_root, ".terraform.lock.hcl")
  local signature = utils.file_signature(path)
  local cached, cached_meta = cache.get_lockfile(workspace_root, signature)
  if cached then
    meta_by_workspace[workspace_root] = cached_meta or {}
    return cached
  end

  local content, final_signature = utils.read_source(path)
  if not content then
    cache.set_lockfile(workspace_root, {}, final_signature, {})
    meta_by_workspace[workspace_root] = {}
    return {}
  end

  local parsed, meta = M.parse_text(content)
  meta = meta or {}
  cache.set_lockfile(workspace_root, parsed, final_signature, meta)
  meta_by_workspace[workspace_root] = meta
  return parsed
end

---@param workspace_root string|nil
---@return table<string, TfDocsLockfileMeta>
function M.get_meta(workspace_root)
  if not workspace_root then
    return {}
  end
  return meta_by_workspace[workspace_root] or {}
end

function M.clear_meta()
  meta_by_workspace = {}
end

---Find a locked provider whose type matches `provider`. Providers locked
---without a usable version still count, since their source address is known.
---When several namespaces lock the same type, `preferred_namespace` wins and
---the remaining ties are broken by address so the result is deterministic.
---@param versions table<string, string>
---@param meta table<string, TfDocsLockfileMeta>
---@param provider string
---@param preferred_namespace string
---@return string|nil
function M.find_source_by_name(versions, meta, provider, preferred_namespace)
  provider = provider:lower()
  local matches = {}
  local seen = {}
  for _, by_source in ipairs({ versions, meta }) do
    for source, _ in pairs(by_source) do
      if not seen[source] and source:match("/([^/]+)$") == provider then
        seen[source] = true
        matches[#matches + 1] = source
      end
    end
  end
  table.sort(matches)

  local preferred = preferred_namespace:lower() .. "/" .. provider
  for _, source in ipairs(matches) do
    if source == preferred then
      return source
    end
  end
  return matches[1]
end

return M
