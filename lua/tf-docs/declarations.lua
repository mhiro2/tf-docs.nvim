local cache = require("tf-docs.cache")
local hcl = require("tf-docs.hcl")
local module_files = require("tf-docs.module_files")
local static_eval = require("tf-docs.static_eval")
local utils = require("tf-docs.utils")

-- Index of the blocks a module declares, so a reference such as
-- `aws_instance.web.id` or `module.vpc.vpc_id` can be traced back to the block
-- it names, whichever file of the module declares it.

local M = {}

---@class TfDocsDeclaration
---@field provider_hint string|nil
---@field module_source string|nil
---@field module_source_expression string|nil
---@field module_source_reason string|nil
---@field module_version string|nil
---@field module_version_expression string|nil

local FIELDS = {
  "provider_hint",
  "module_source",
  "module_source_expression",
  "module_source_reason",
  "module_version",
  "module_version_expression",
}

local PROVIDER_BACKED = { "resource", "data", "ephemeral", "action" }

---@param kind string
---@param type_name string|nil
---@param name string
---@return string
local function key(kind, type_name, name)
  return table.concat({ kind, type_name or "", name }, "\0")
end

---Merge a declaration into the index. An override file replaces only the
---arguments it sets, as Terraform's override files do.
---@param index table<string, TfDocsDeclaration>
---@param declaration_key string
---@param declaration TfDocsDeclaration
---@param override boolean
local function add(index, declaration_key, declaration, override)
  local existing = index[declaration_key]
  if not existing then
    -- An override block without a base block is an error in Terraform.
    if not override then
      index[declaration_key] = declaration
    end
    return
  end
  if not override then
    return
  end
  if declaration.module_source_reason == "module-source-missing" then
    declaration.module_source_reason = nil
  elseif declaration.module_source or declaration.module_source_expression then
    existing.module_source = nil
    existing.module_source_expression = nil
    existing.module_source_reason = nil
  end
  if declaration.module_version or declaration.module_version_expression then
    existing.module_version = nil
    existing.module_version_expression = nil
  end
  for _, field in ipairs(FIELDS) do
    if declaration[field] ~= nil then
      existing[field] = declaration[field]
    end
  end
end

---@param content string
---@param index table<string, TfDocsDeclaration>
---@param override boolean
local function collect_hcl(content, index, override)
  local structure = hcl.scan_structure(vim.split(content, "\n", { plain = true }))
  for _, block in ipairs(structure.blocks) do
    local declaration = {}
    for _, field in ipairs(FIELDS) do
      declaration[field] = block[field]
    end
    if block.kind == "module" then
      add(index, key("module", nil, block.name), declaration, override)
    elseif block.type then
      add(index, key(block.kind, block.type, block.name), declaration, override)
    end
  end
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

---A JSON string argument: a literal, or a template expression when it
---interpolates.
---@param value any
---@return string|nil literal, string|nil expression
local function json_argument(value)
  if type(value) ~= "string" then
    return nil, nil
  end
  if value:find("${", 1, true) or value:find("%{", 1, true) then
    return nil, static_eval.json_template(value)
  end
  return value, nil
end

---Visit every (label, body) pair of a JSON block mapping. HCL's JSON syntax
---allows an array of objects at each level, and an array of bodies for the
---same labels; they are visited in order.
---@param value any
---@param visit fun(label: string, body: table)
local function each_labeled(value, visit)
  for _, object in ipairs(json_objects(value)) do
    if type(object) == "table" and not vim.islist(object) then
      for label, bodies in pairs(object) do
        if type(label) == "string" then
          for _, body in ipairs(json_objects(bodies)) do
            if type(body) == "table" then
              visit(label, body)
            end
          end
        end
      end
    end
  end
end

---@param content string
---@param index table<string, TfDocsDeclaration>
---@param override boolean
local function collect_json(content, index, override)
  local ok, decoded = pcall(vim.json.decode, content)
  if not ok or type(decoded) ~= "table" then
    return
  end

  for _, kind in ipairs(PROVIDER_BACKED) do
    each_labeled(decoded[kind], function(type_name, by_name)
      each_labeled(by_name, function(name, body)
        local provider = type(body.provider) == "string" and body.provider:match("^([%w_-]+)") or nil
        add(index, key(kind, type_name, name), { provider_hint = provider }, override)
      end)
    end)
  end

  each_labeled(decoded.module, function(name, body)
    local declaration = {}
    declaration.module_source, declaration.module_source_expression = json_argument(body.source)
    if declaration.module_source_expression then
      declaration.module_source_reason = "module-source-expression"
    elseif not declaration.module_source then
      declaration.module_source_reason = "module-source-missing"
    end
    declaration.module_version, declaration.module_version_expression = json_argument(body.version)
    add(index, key("module", nil, name), declaration, override)
  end)
end

---@param module_dir string
---@return table<string, TfDocsDeclaration>
local function load(module_dir)
  local files = module_files.list(module_dir)
  local cached = cache.get_declarations(module_dir, module_files.signature(files))
  if cached then
    return cached
  end

  local index = {}
  for _, file in ipairs(files) do
    local content, signature = utils.read_source(file.path)
    file.signature = signature
    if content then
      if file.format == "json" then
        collect_json(content, index, file.override)
      else
        collect_hcl(content, index, file.override)
      end
    end
  end
  cache.set_declarations(module_dir, index, module_files.signature(files))
  return index
end

---The block of `module_dir` that declares `kind "type" "name"`, or
---`module "name"` when kind is "module".
---@param module_dir string|nil
---@param kind string
---@param type_name string|nil
---@param name string
---@return TfDocsDeclaration|nil
function M.find(module_dir, kind, type_name, name)
  if not module_dir then
    return nil
  end
  local declaration = load(module_dir)[key(kind, kind ~= "module" and type_name or nil, name)]
  return declaration and vim.deepcopy(declaration) or nil
end

return M
