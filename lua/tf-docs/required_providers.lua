local cache = require("tf-docs.cache")
local hcl = require("tf-docs.hcl")
local module_files = require("tf-docs.module_files")
local provider_address = require("tf-docs.provider_address")
local static_eval = require("tf-docs.static_eval")
local utils = require("tf-docs.utils")

local M = {}

---Keep malformed addresses verbatim so the resolver can report them instead
---of silently guessing a public-registry provider.
---@param source string
---@return string
local function normalize_source(source)
  return provider_address.normalize(source) or source
end

---@param token TfDocsHclStructuralToken|nil
---@param value string
---@return boolean
local function is_symbol(token, value)
  return token ~= nil and token.kind == "symbol" and token.value == value
end

---Parse `terraform { required_providers { ... } }` in HCL. A `source` that is
---not a quoted string is returned in `expressions` as source text, for the
---caller to evaluate against the module's variables and locals.
---@param text string
---@return table<string, string> sources, table<string, boolean> declared, table<string, string> expressions
function M.parse_text(text)
  local sources, declared, expressions = {}, {}, {}
  local lines = vim.split(text, "\n", { plain = true })
  local tokens = hcl.scan_tokens(lines)

  for _, terraform in ipairs(hcl.body_items(tokens, 0, #tokens + 1).blocks) do
    if terraform.type == "terraform" and #terraform.labels == 0 then
      for _, block in ipairs(hcl.body_items(tokens, terraform.open, terraform.close).blocks) do
        if block.type == "required_providers" and #block.labels == 0 then
          for _, entry in ipairs(hcl.body_items(tokens, block.open, block.close).attributes) do
            local alias = entry.name
            declared[alias] = true
            sources[alias] = nil
            expressions[alias] = nil
            -- Legacy string values are version constraints, not provider
            -- source addresses; only object values carry a source.
            if is_symbol(tokens[entry.first], "{") and is_symbol(tokens[entry.last], "}") then
              for _, field in ipairs(hcl.body_items(tokens, entry.first, entry.last).attributes) do
                if field.name == "source" then
                  local value = tokens[field.first]
                  if field.first == field.last and value.kind == "string" and value.static then
                    sources[alias] = normalize_source(value.value)
                    expressions[alias] = nil
                  else
                    sources[alias] = nil
                    expressions[alias] = hcl.token_text(lines, tokens, field.first, field.last) or ""
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  return sources, declared, expressions
end

---@param sources table<string, string>
---@param declared table<string, boolean>
---@param expressions table<string, string>
---@param body any
local function parse_json_terraform_body(sources, declared, expressions, body)
  if type(body) ~= "table" or type(body.required_providers) ~= "table" then
    return
  end
  for alias, requirement in pairs(body.required_providers) do
    if type(alias) == "string" then
      declared[alias] = true
      sources[alias] = nil
      expressions[alias] = nil
      if type(requirement) == "table" and type(requirement.source) == "string" then
        -- JSON strings are templates, so "${var.x}" is an expression.
        if requirement.source:find("${", 1, true) then
          expressions[alias] = static_eval.json_template(requirement.source)
        else
          sources[alias] = normalize_source(requirement.source)
        end
      end
    end
  end
end

---Parse `required_providers` in Terraform JSON syntax; see M.parse_text.
---@param text string
---@return table<string, string> sources, table<string, boolean> declared, table<string, string> expressions
function M.parse_json(text)
  local ok, decoded = pcall(vim.json.decode, text)
  if not ok or type(decoded) ~= "table" or type(decoded.terraform) ~= "table" then
    return {}, {}, {}
  end

  local sources, declared, expressions = {}, {}, {}
  if vim.islist(decoded.terraform) then
    for _, body in ipairs(decoded.terraform) do
      parse_json_terraform_body(sources, declared, expressions, body)
    end
  else
    parse_json_terraform_body(sources, declared, expressions, decoded.terraform)
  end
  return sources, declared, expressions
end

---Provider sources by local name for the module in `module_dir`. A source
---written as an expression without a static value maps to false: the
---provider is declared, but its address is unknown.
---@param module_dir string|nil
---@param workspace_root string|nil Decides whether this is the root module; see static_eval.scope.
---@return table<string, string|false>
function M.resolve(module_dir, workspace_root)
  if not module_dir then
    return {}
  end
  module_dir = utils.canonical_path(module_dir)
  local root = workspace_root ~= nil and utils.canonical_path(workspace_root) == module_dir

  -- Expressions read variables, so tfvars files are part of the signature.
  local files = module_files.list(module_dir)
  local tfvars = root and module_files.list_tfvars(module_dir) or {}
  local function signature()
    return tostring(root) .. "\1" .. module_files.signature(files) .. "\1" .. module_files.signature(tfvars)
  end

  local cached = cache.get_required(module_dir, signature())
  if cached then
    return cached
  end

  ---@type table<string, string|{ expression: string }>
  local merged = {}
  for _, file in ipairs(files) do
    local content, file_signature = utils.read_source(file.path)
    file.signature = file_signature
    if content then
      local parse = file.format == "json" and M.parse_json or M.parse_text
      local sources, declared, expressions = parse(content)
      for alias, _ in pairs(declared) do
        -- A declaration without source uses Terraform's implied provider
        -- address and must not fall back to a similarly named lockfile entry.
        merged[alias] = "hashicorp/" .. alias
      end
      for alias, source in pairs(sources) do
        merged[alias] = source
      end
      for alias, expression in pairs(expressions) do
        merged[alias] = { expression = expression }
      end
    end
  end

  local result = {} ---@type table<string, string|false>
  local scope
  for alias, source in pairs(merged) do
    if type(source) == "table" then
      scope = scope or static_eval.scope(module_dir, workspace_root)
      local value = static_eval.evaluate(source.expression, scope)
      result[alias] = value and normalize_source(value) or false
    else
      result[alias] = source
    end
  end

  cache.set_required(module_dir, result, signature())
  return result
end

return M
