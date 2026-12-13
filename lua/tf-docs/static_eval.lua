-- Static evaluation of the few expressions Terraform resolves before planning.
--
-- Terraform 1.15+ accepts input variables and local values in a module's
-- `source` and `version`, and Terraform 1.17+ in `required_providers`. Those
-- values must be known without any provider, so they come from variable
-- defaults, TF_VAR_* environment variables, *.tfvars files, and locals built
-- from them. This module evaluates exactly that subset: `var.<name>`,
-- `local.<name>`, and quoted strings whose interpolations are such
-- references. Anything else is not evaluated.

local cache = require("tf-docs.cache")
local hcl = require("tf-docs.hcl")
local module_files = require("tf-docs.module_files")
local utils = require("tf-docs.utils")

local M = {}

---@class TfDocsStaticScope
---@field defaults table<string, string|false> Declared variables and their static string default (false: none).
---@field assigned table<string, string|false> Values assigned by *.tfvars files (false: not a string).
---@field locals table<string, string> HCL source text of local value expressions.
---@field root boolean|nil Whether this is the root module, which TF_VAR_* and *.tfvars assign.

---@type TfDocsStaticScope
local EMPTY = { defaults = {}, assigned = {}, locals = {} }

local evaluate

---Value of an input variable, by Terraform's precedence: *.tfvars files, then
---TF_VAR_* environment variables, then the default. Only a root module gets
---values from the first two; a child module's caller is not known here, so
---it keeps its defaults.
---@param scope TfDocsStaticScope
---@param name string
---@return string|nil
local function variable_value(scope, name)
  local default = scope.defaults[name]
  if default == nil then
    return nil
  end
  if scope.root then
    local assigned = scope.assigned[name]
    if assigned ~= nil then
      return assigned or nil
    end
    local env = vim.env["TF_VAR_" .. name]
    if env then
      return env
    end
  end
  return default or nil
end

---@param body string Template text between the quotes.
---@param scope TfDocsStaticScope
---@param visiting table<string, boolean>
---@return string|nil
local function evaluate_template(body, scope, visiting)
  local out = {}
  local literal_start = 1
  local index = 1
  -- `~}` strips the whitespace that starts the next literal.
  local strip_leading = false

  ---@param stop integer
  ---@param strip_trailing boolean `${~` strips the whitespace ending this literal.
  ---@return boolean
  local function flush(stop, strip_trailing)
    local chunk = body:sub(literal_start, stop)
    if strip_leading then
      chunk = chunk:gsub("^%s+", "")
    end
    if strip_trailing then
      chunk = chunk:gsub("%s+$", "")
    end
    strip_leading = false
    if chunk == "" then
      return true
    end
    local decoded = hcl.decode_quoted_literal('"' .. chunk .. '"')
    out[#out + 1] = decoded
    return decoded ~= nil
  end

  while index <= #body do
    local ch = body:sub(index, index)
    local next_ch = body:sub(index + 1, index + 1)
    if ch == "\\" then
      index = index + 2
    elseif (ch == "$" or ch == "%") and next_ch == ch and body:sub(index + 2, index + 2) == "{" then
      index = index + 3
    elseif ch == "$" and next_ch == "{" then
      local close = body:find("}", index + 2, true)
      if not close then
        return nil
      end
      local inner = body:sub(index + 2, close - 1)
      if not flush(index - 1, inner:sub(1, 1) == "~") then
        return nil
      end
      local strip_after = inner:sub(-1) == "~"
      local value = evaluate((inner:gsub("^~", ""):gsub("~$", "")), scope, visiting)
      if not value then
        return nil
      end
      out[#out + 1] = value
      strip_leading = strip_after
      index = close + 1
      literal_start = index
    elseif (ch == "%" and next_ch == "{") or ch == '"' then
      -- Template directives, or more than one string in the expression.
      return nil
    else
      index = index + 1
    end
  end

  if not flush(#body, false) then
    return nil
  end
  return table.concat(out)
end

---@param text string
---@param scope TfDocsStaticScope
---@param visiting table<string, boolean> Locals being evaluated, to stop cycles.
---@return string|nil
evaluate = function(text, scope, visiting)
  text = vim.trim(text)
  local namespace, name = text:match("^([%a_][%w_]*)%s*%.%s*([%a_][%w_%-]*)$")
  if namespace == "var" then
    return variable_value(scope, name)
  end
  if namespace == "local" then
    local expression = scope.locals[name]
    if not expression or visiting[name] then
      return nil
    end
    visiting[name] = true
    local value = evaluate(expression, scope, visiting)
    visiting[name] = nil
    return value
  end
  if #text >= 2 and text:sub(1, 1) == '"' and text:sub(-1) == '"' then
    return evaluate_template(text:sub(2, -2), scope, visiting)
  end
  return nil
end

---Evaluate an HCL expression to a string, or nil when it is not one of the
---supported static forms or a reference has no static string value.
---@param expression string
---@param scope TfDocsStaticScope|nil
---@return string|nil
function M.evaluate(expression, scope)
  return evaluate(expression, scope or EMPTY, {})
end

---Quote a JSON-syntax string as the HCL template it stands for: in Terraform's
---JSON syntax, string values of expressions are templates.
---@param value string
---@return string
function M.json_template(value)
  local escaped = value:gsub('[\\"]', "\\%0"):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
  return '"' .. escaped .. '"'
end

---@param value any
---@return table[]
local function json_objects(value)
  if type(value) ~= "table" then
    return {}
  end
  if vim.islist(value) then
    return value
  end
  return { value }
end

---@param content string
---@return string[] lines, TfDocsHclStructuralToken[] tokens
local function scan(content)
  local lines = vim.split(content, "\n", { plain = true })
  return lines, hcl.scan_tokens(lines)
end

---@param content string
---@param scope TfDocsStaticScope
local function collect_hcl(content, scope)
  local lines, tokens = scan(content)
  for _, block in ipairs(hcl.body_items(tokens, 0, #tokens + 1).blocks) do
    if block.type == "locals" and #block.labels == 0 then
      for _, attribute in ipairs(hcl.body_items(tokens, block.open, block.close).attributes) do
        scope.locals[attribute.name] = hcl.token_text(lines, tokens, attribute.first, attribute.last)
      end
    elseif block.type == "variable" and #block.labels == 1 then
      local name = block.labels[1]
      -- An override block without `default` keeps the earlier default.
      scope.defaults[name] = scope.defaults[name] or false
      for _, attribute in ipairs(hcl.body_items(tokens, block.open, block.close).attributes) do
        if attribute.name == "default" then
          local text = hcl.token_text(lines, tokens, attribute.first, attribute.last)
          scope.defaults[name] = text and M.evaluate(text) or false
        end
      end
    end
  end
end

---@param content string
---@param scope TfDocsStaticScope
local function collect_json(content, scope)
  local ok, decoded = pcall(vim.json.decode, content)
  if not ok or type(decoded) ~= "table" then
    return
  end
  for _, locals in ipairs(json_objects(decoded.locals)) do
    for name, value in pairs(type(locals) == "table" and locals or {}) do
      if type(name) == "string" then
        scope.locals[name] = type(value) == "string" and M.json_template(value) or nil
      end
    end
  end
  for _, variables in ipairs(json_objects(decoded.variable)) do
    for name, bodies in pairs(type(variables) == "table" and variables or {}) do
      for _, body in ipairs(json_objects(bodies)) do
        if type(name) == "string" and type(body) == "table" then
          scope.defaults[name] = scope.defaults[name] or false
          if body.default ~= nil then
            scope.defaults[name] = type(body.default) == "string" and body.default or false
          end
        end
      end
    end
  end
end

---@param content string
---@param format "hcl"|"json"
---@param scope TfDocsStaticScope
local function collect_tfvars(content, format, scope)
  if format == "json" then
    local ok, decoded = pcall(vim.json.decode, content)
    if ok and type(decoded) == "table" and not vim.islist(decoded) then
      for name, value in pairs(decoded) do
        scope.assigned[name] = type(value) == "string" and value or false
      end
    end
    return
  end
  local lines, tokens = scan(content)
  for _, attribute in ipairs(hcl.body_items(tokens, 0, #tokens + 1).attributes) do
    local text = hcl.token_text(lines, tokens, attribute.first, attribute.last)
    scope.assigned[attribute.name] = text and M.evaluate(text) or false
  end
end

---Variables and locals of the module in `module_dir`. The module is the root
---module when it is the workspace root, where `terraform init` runs; only
---then do TF_VAR_* and the terraform.tfvars / *.auto.tfvars files in it
---assign its variables.
---@param module_dir string|nil
---@param workspace_root string|nil
---@return TfDocsStaticScope
function M.scope(module_dir, workspace_root)
  if not module_dir then
    return EMPTY
  end
  module_dir = utils.canonical_path(module_dir)
  local root = workspace_root ~= nil and utils.canonical_path(workspace_root) == module_dir

  local files = module_files.list(module_dir)
  local tfvars = root and module_files.list_tfvars(module_dir) or {}
  local function signature()
    return tostring(root) .. "\1" .. module_files.signature(files) .. "\1" .. module_files.signature(tfvars)
  end

  local cached = cache.get_scope(module_dir, signature())
  if cached then
    return cached
  end

  local scope = { defaults = {}, assigned = {}, locals = {}, root = root }
  for _, file in ipairs(files) do
    local content, file_signature = utils.read_source(file.path)
    file.signature = file_signature
    if content then
      if file.format == "json" then
        collect_json(content, scope)
      else
        collect_hcl(content, scope)
      end
    end
  end
  for _, file in ipairs(tfvars) do
    local content, file_signature = utils.read_source(file.path)
    file.signature = file_signature
    if content then
      collect_tfvars(content, file.format, scope)
    end
  end

  cache.set_scope(module_dir, scope, signature())
  return scope
end

return M
