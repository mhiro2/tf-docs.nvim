local utils = require("tf-docs.utils")

local M = {}

---@class TfDocsModuleFile
---@field path string
---@field name string
---@field format "hcl"|"json"
---@field override boolean
---@field signature string

-- Configuration file suffixes, with the `.tf` counterpart a `.tofu` file
-- shadows. OpenTofu loads `foo.tofu` instead of `foo.tf` when both exist;
-- Terraform never reads `.tofu` files, so plain Terraform modules are unaffected.
local SUFFIXES = {
  { suffix = ".tofu.json", format = "json", shadows = ".tf.json" },
  { suffix = ".tf.json", format = "json" },
  { suffix = ".tofu", format = "hcl", shadows = ".tf" },
  { suffix = ".tf", format = "hcl" },
}

---@param name string
---@return { stem: string, format: "hcl"|"json", shadows: string|nil }|nil
local function classify_config(name)
  for _, entry in ipairs(SUFFIXES) do
    if #name > #entry.suffix and name:sub(-#entry.suffix) == entry.suffix then
      return { stem = name:sub(1, -#entry.suffix - 1), format = entry.format, shadows = entry.shadows }
    end
  end
  return nil
end

---@param name string
---@return boolean
local function is_ignored(name)
  return name:sub(1, 1) == "." or name:sub(-1) == "~" or (name:sub(1, 1) == "#" and name:sub(-1) == "#")
end

---@param stem string
---@return boolean
local function is_override(stem)
  return stem == "override" or stem:match("_override$") ~= nil
end

---@param name string
---@return { stem: string, format: "hcl"|"json" }|nil
local function classify_tfvars(name)
  if name == "terraform.tfvars" or name:match(".%.auto%.tfvars$") then
    return { stem = name, format = "hcl" }
  end
  if name == "terraform.tfvars.json" or name:match(".%.auto%.tfvars%.json$") then
    return { stem = name, format = "json" }
  end
  return nil
end

---Files directly in `module_dir` that `classify` accepts, including modified
---in-memory buffers even before they exist on disk.
---@param module_dir string
---@param classify fun(name: string): { stem: string, format: "hcl"|"json", shadows: string|nil }|nil
---@return table<string, TfDocsModuleFile> by_path
---@return table<string, boolean> shadowed
local function scan(module_dir, classify)
  local by_path = {} ---@type table<string, TfDocsModuleFile>
  local shadowed = {} ---@type table<string, boolean>

  ---@param path string
  ---@param name string
  local function add(path, name)
    if is_ignored(name) then
      return
    end
    local kind = classify(name)
    if not kind then
      return
    end
    path = vim.fs.normalize(path)
    if kind.shadows then
      shadowed[vim.fs.joinpath(vim.fs.dirname(path), kind.stem .. kind.shadows)] = true
    end
    by_path[path] = {
      path = path,
      name = name,
      format = kind.format,
      override = is_override(kind.stem),
      signature = utils.file_signature(path),
    }
  end

  local handle = vim.uv.fs_scandir(module_dir)
  if handle then
    while true do
      local name, entry_type = vim.uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if entry_type == "file" or entry_type == "link" then
        add(vim.fs.joinpath(module_dir, name), name)
      end
    end
  end

  for _, path in ipairs(utils.modified_buffer_paths(module_dir)) do
    add(path, vim.fs.basename(path))
  end
  return by_path, shadowed
end

---Configuration files of the module in `module_dir`, in the order Terraform
---and OpenTofu load them: normal files first, then override files, each by
---filename. Modified in-memory buffers count even before they exist on disk.
---@param module_dir string
---@return TfDocsModuleFile[]
function M.list(module_dir)
  local by_path, shadowed = scan(module_dir, classify_config)
  local files = {}
  for path, file in pairs(by_path) do
    if not shadowed[path] then
      files[#files + 1] = file
    end
  end
  table.sort(files, function(a, b)
    if a.override ~= b.override then
      return not a.override
    end
    if a.name ~= b.name then
      return a.name < b.name
    end
    return a.path < b.path
  end)
  return files
end

---Variable definition files in `module_dir`, in the order Terraform applies
---them: terraform.tfvars, terraform.tfvars.json, then *.auto.tfvars and
---*.auto.tfvars.json by filename. Later files win.
---@param module_dir string
---@return TfDocsModuleFile[]
function M.list_tfvars(module_dir)
  local by_path = scan(module_dir, classify_tfvars)
  local rank = { ["terraform.tfvars"] = 1, ["terraform.tfvars.json"] = 2 }
  local files = {}
  for _, file in pairs(by_path) do
    files[#files + 1] = file
  end
  table.sort(files, function(a, b)
    local ra, rb = rank[a.name] or 3, rank[b.name] or 3
    if ra ~= rb then
      return ra < rb
    end
    if a.name ~= b.name then
      return a.name < b.name
    end
    return a.path < b.path
  end)
  return files
end

---Cache signature covering the set of files and each file's content state.
---@param files TfDocsModuleFile[]
---@return string
function M.signature(files)
  local parts = {}
  for _, file in ipairs(files) do
    parts[#parts + 1] = file.path
    parts[#parts + 1] = file.format
    parts[#parts + 1] = file.signature
  end
  return table.concat(parts, "\0")
end

return M
