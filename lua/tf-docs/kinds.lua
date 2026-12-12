local M = {}

---@alias TfDocsBlockKind "resource"|"data"|"ephemeral"|"action"|"list"|"module"|"provider"|"terraform"
---@alias TfDocsContextKind TfDocsBlockKind|"function"
---@alias TfDocsCategory "resources"|"data-sources"|"ephemeral-resources"|"actions"|"list-resources"|"functions"

local DOC_CATEGORIES = {
  resource = "resources",
  data = "data-sources",
  ephemeral = "ephemeral-resources",
  action = "actions",
  list = "list-resources",
}

-- Labels of the top-level blocks tf-docs understands besides provider-backed
-- ones (which take a type and a name). A `terraform` block has docs only
-- through its required_providers entries.
local OTHER_BLOCK_LABELS = {
  module = 1,
  provider = 1,
  terraform = 0,
}

---Registry docs category of a context kind: provider-backed blocks, and
---provider-defined functions (`provider::<name>::<function>`).
---@param kind string|nil
---@return TfDocsCategory|nil
function M.docs_category(kind)
  if kind == "function" then
    return "functions"
  end
  return kind and DOC_CATEGORIES[kind] or nil
end

---@param kind string|nil
---@return boolean
function M.is_provider_backed(kind)
  return kind ~= nil and DOC_CATEGORIES[kind] ~= nil
end

---Number of labels a supported top-level block takes, or nil when tf-docs does
---not handle the block type.
---@param kind string|nil
---@return integer|nil
function M.label_count(kind)
  if M.is_provider_backed(kind) then
    return 2
  end
  return kind and OTHER_BLOCK_LABELS[kind] or nil
end

return M
