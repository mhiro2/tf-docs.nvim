-- Provider source addresses: [<HOSTNAME>/]<NAMESPACE>/<TYPE>.
--
-- Terraform compares provider addresses case-insensitively and normalizes them
-- to lowercase. The public registries (Terraform and OpenTofu) mirror the same
-- namespace/type pairs, so their hostname is dropped and the address becomes
-- "namespace/type", which is the shape the Terraform Registry docs URLs use.
-- Any other hostname (HCP Terraform, private registries, ...) is kept so that
-- callers can tell it apart from a public-registry provider.

local M = {}

local PUBLIC_HOSTS = {
  ["registry.terraform.io"] = true,
  ["registry.opentofu.org"] = true,
}

-- Namespace used by Terraform when a source address names only the type.
local IMPLIED_NAMESPACE = "hashicorp"

---Normalize a provider source address. Public-registry addresses become
---"namespace/type"; other hostnames are kept as "hostname/namespace/type".
---Returns nil for strings that are not a provider source address.
---@param source string|nil
---@return string|nil
function M.normalize(source)
  if type(source) ~= "string" then
    return nil
  end
  local parts = vim.split(vim.trim(source):lower(), "/", { plain = true })
  for _, part in ipairs(parts) do
    if part == "" or part:find("%s") then
      return nil
    end
  end

  if #parts == 1 then
    return IMPLIED_NAMESPACE .. "/" .. parts[1]
  end
  if #parts == 2 then
    return parts[1] .. "/" .. parts[2]
  end
  if #parts == 3 then
    if PUBLIC_HOSTS[parts[1]] then
      return parts[2] .. "/" .. parts[3]
    end
    return table.concat(parts, "/")
  end
  return nil
end

---Whether a normalized address points at a public registry ("namespace/type").
---@param source string|nil
---@return boolean
function M.is_public(source)
  return type(source) == "string" and source:match("^[^/]+/[^/]+$") ~= nil
end

return M
