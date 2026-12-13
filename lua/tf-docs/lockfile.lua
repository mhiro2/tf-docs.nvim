local cache = require("tf-docs.cache")
local hcl = require("tf-docs.hcl")
local provider_address = require("tf-docs.provider_address")
local utils = require("tf-docs.utils")

local M = {}

---@alias TfDocsLockfileState
---| "found" # the lock file was read
---| "missing" # the workspace root has no lock file
---| "unreadable" # a lock file exists but could not be read as a regular file

---@class TfDocsLockfileMeta
---@field version_missing boolean|nil
---@field version_multiple boolean|nil

---@param source string
---@return string
local function normalize_source(source)
  return provider_address.normalize(source) or source
end

---@param text string
---@return table<string, string> versions, table<string, TfDocsLockfileMeta> meta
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

---@class TfDocsLockfile
---@field versions table<string, string>
---@field meta table<string, TfDocsLockfileMeta>
---@field state TfDocsLockfileState

---@param state TfDocsLockfileState
---@return TfDocsLockfile
local function empty_lockfile(state)
  return { versions = {}, meta = {}, state = state }
end

---@param workspace_root string|nil
---@return TfDocsLockfile
function M.resolve(workspace_root)
  if not workspace_root then
    return empty_lockfile("missing")
  end

  local path = vim.fs.joinpath(workspace_root, ".terraform.lock.hcl")
  local cached = cache.get_lockfile(workspace_root, utils.file_signature(path))
  if cached then
    return cached
  end

  local content, signature = utils.read_source(path)
  local lock
  if content then
    local versions, meta = M.parse_text(content)
    lock = { versions = versions, meta = meta, state = "found" }
  else
    -- read_source reports "missing" only when nothing exists at the path.
    lock = empty_lockfile(signature == "missing" and "missing" or "unreadable")
  end
  cache.set_lockfile(workspace_root, lock, signature)
  return lock
end

---Find a locked provider whose type matches `provider`. Providers locked
---without a usable version still count, since their source address is known.
---When several namespaces lock the same type, `preferred_namespace` wins and
---the remaining ties are broken by address so the result is deterministic.
---Without `preferred_namespace`, only an unambiguous match is returned.
---@param lock TfDocsLockfile
---@param provider string
---@param preferred_namespace string|nil
---@return string|nil
function M.find_source_by_name(lock, provider, preferred_namespace)
  provider = provider:lower()
  local matches = {}
  local seen = {}
  for _, by_source in ipairs({ lock.versions, lock.meta }) do
    for source, _ in pairs(by_source) do
      if not seen[source] and source:match("/([^/]+)$") == provider then
        seen[source] = true
        matches[#matches + 1] = source
      end
    end
  end
  table.sort(matches)
  if not preferred_namespace then
    return #matches == 1 and matches[1] or nil
  end

  local preferred = preferred_namespace:lower() .. "/" .. provider
  for _, source in ipairs(matches) do
    if source == preferred then
      return source
    end
  end
  return matches[1]
end

return M
