-- Module version constraints with the semantics of hashicorp/go-version,
-- which Terraform and OpenTofu use: comma-separated clauses of `=`, `!=`,
-- `>`, `>=`, `<`, `<=`, or `~>`, each with a version of one or more numeric
-- segments and an optional prerelease and build suffix.

local M = {}

---@class TfDocsVersion
---@field segments integer[] Numeric segments, padded to at least three.
---@field prerelease string|nil
---@field precision integer How many numeric segments were written.

local IDENTIFIER = "^[%w~-]+$"

---@param text string
---@return boolean
local function valid_identifiers(text)
  for _, part in ipairs(vim.split(text, ".", { plain = true })) do
    if not part:match(IDENTIFIER) then
      return false
    end
  end
  return true
end

---Parse a version as go-version does: "1.2.3", "v1.2", "1.2.3-rc.1",
---"1.2.3rc1", "1.2.3.4+build". Build metadata is accepted and dropped,
---since it never affects ordering.
---@param text string
---@return TfDocsVersion|nil
function M.parse(text)
  local core, rest = vim.trim(text):match("^v?(%d[%d.]*)(.*)$")
  if not core or core:sub(-1) == "." then
    return nil
  end
  local segments = {}
  for _, part in ipairs(vim.split(core, ".", { plain = true })) do
    if part == "" then
      return nil
    end
    segments[#segments + 1] = tonumber(part)
  end

  local build_start = rest:find("+", 1, true)
  if build_start then
    if not valid_identifiers(rest:sub(build_start + 1)) then
      return nil
    end
    rest = rest:sub(1, build_start - 1)
  end

  local prerelease
  if rest ~= "" then
    -- A prerelease starts with `-`, which may be left out when it begins
    -- with a letter (1.2.3rc1).
    prerelease = rest:match("^%-(.+)$") or (rest:match("^[%a~]") and rest)
    if not prerelease or not valid_identifiers(prerelease) then
      return nil
    end
  end

  local precision = #segments
  for index = precision + 1, 3 do
    segments[index] = 0
  end
  return { segments = segments, prerelease = prerelease, precision = precision }
end

---The canonical string of a version, as the Registry lists it.
---@param version TfDocsVersion
---@return string
function M.format(version)
  local text = table.concat(version.segments, ".")
  if version.prerelease then
    text = text .. "-" .. version.prerelease
  end
  return text
end

---@param a TfDocsVersion
---@param b TfDocsVersion
---@return boolean
local function same_core(a, b)
  for index = 1, math.max(#a.segments, #b.segments) do
    if (a.segments[index] or 0) ~= (b.segments[index] or 0) then
      return false
    end
  end
  return true
end

---@param a TfDocsVersion
---@param b TfDocsVersion
---@return integer -1, 0, or 1
local function compare(a, b)
  for index = 1, math.max(#a.segments, #b.segments) do
    local x, y = a.segments[index] or 0, b.segments[index] or 0
    if x ~= y then
      return x < y and -1 or 1
    end
  end
  if a.prerelease == b.prerelease then
    return 0
  end
  if not a.prerelease or not b.prerelease then
    -- A release sorts after its prereleases.
    return a.prerelease and -1 or 1
  end
  local left = vim.split(a.prerelease, ".", { plain = true })
  local right = vim.split(b.prerelease, ".", { plain = true })
  for index = 1, math.max(#left, #right) do
    local x, y = left[index], right[index]
    if x == nil or y == nil then
      return x == nil and -1 or 1
    end
    if x ~= y then
      local nx, ny = tonumber(x), tonumber(y)
      if nx and ny then
        return nx < ny and -1 or 1
      end
      if nx or ny then
        -- Numeric identifiers sort before alphanumeric ones.
        return nx and -1 or 1
      end
      return x < y and -1 or 1
    end
  end
  return 0
end

---@class TfDocsVersionClause
---@field operator string
---@field version TfDocsVersion

local OPERATORS =
  { ["="] = true, ["!="] = true, [">"] = true, [">="] = true, ["<"] = true, ["<="] = true, ["~>"] = true }

---@param constraint string
---@return TfDocsVersionClause[]|nil
local function parse_constraint(constraint)
  local clauses = {}
  for _, part in ipairs(vim.split(constraint, ",", { plain = true })) do
    local operator, version = vim.trim(part):match("^([=!<>~]*)%s*(.+)$")
    operator = operator == "" and "=" or operator
    local parsed = version and M.parse(version)
    if not parsed or not OPERATORS[operator] then
      return nil
    end
    clauses[#clauses + 1] = { operator = operator, version = parsed }
  end
  return #clauses > 0 and clauses or nil
end

---The version a constraint pins exactly ("5.1.2", "= 5.1"), or nil for a
---range or an unparsable constraint.
---@param constraint string
---@return string|nil
function M.exact(constraint)
  local clauses = parse_constraint(constraint)
  if clauses and #clauses == 1 and clauses[1].operator == "=" then
    return M.format(clauses[1].version)
  end
  return nil
end

---go-version's prerelease rule for ordering operators: a prerelease only
---satisfies a clause that names a prerelease of the same release.
---@param version TfDocsVersion
---@param bound TfDocsVersion
---@return boolean
local function prerelease_allowed(version, bound)
  if version.prerelease and bound.prerelease then
    return same_core(version, bound)
  end
  return not version.prerelease
end

---@param clause TfDocsVersionClause
---@param version TfDocsVersion
---@return boolean
local function clause_allows(clause, version)
  local bound = clause.version
  local operator = clause.operator
  local order = compare(version, bound)
  if operator == "=" then
    return order == 0
  elseif operator == "!=" then
    return order ~= 0
  end
  if not prerelease_allowed(version, bound) then
    return false
  end
  if operator == ">" then
    return order > 0
  elseif operator == ">=" then
    return order >= 0
  elseif operator == "<" then
    return order < 0
  elseif operator == "<=" then
    return order <= 0
  end

  -- `~>`: every written segment but the last is fixed, and the last may
  -- grow: `~> 1.2.3` is `>= 1.2.3, < 1.3.0`, `~> 1.2` is `>= 1.2, < 2.0`,
  -- and `~> 1` is `>= 1`. A prerelease bound admits only prereleases.
  if order < 0 or (bound.prerelease and not version.prerelease) then
    return false
  end
  for index = 1, bound.precision - 1 do
    if version.segments[index] ~= bound.segments[index] then
      return false
    end
  end
  return true
end

---Whether `version` satisfies every clause of `constraint`, or nil when
---either cannot be parsed.
---@param constraint string
---@param version_text string
---@return boolean|nil
function M.allows(constraint, version_text)
  local clauses = parse_constraint(constraint)
  local version = M.parse(version_text)
  if not clauses or not version then
    return nil
  end
  for _, clause in ipairs(clauses) do
    if not clause_allows(clause, version) then
      return false
    end
  end
  return true
end

return M
