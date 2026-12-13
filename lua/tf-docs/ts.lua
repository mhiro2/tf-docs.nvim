local M = {}
local hcl = require("tf-docs.hcl")
local kinds = require("tf-docs.kinds")

---@class TfDocsContext
---@field kind TfDocsContextKind
---@field type string|nil
---@field module_source string|nil
---@field module_source_expression string|nil Source text of a non-literal module source.
---@field module_source_reason string|nil
---@field module_name string|nil The module block's label.
---@field module_version string|nil
---@field module_version_expression string|nil Source text of a non-literal module version.
---@field provider_hint string|nil
---@field anchor_candidate string|nil
---@field reference_name string|nil Name of the block a reference under the cursor points to.
---@field reference_prefixed boolean|nil Whether the reference names its kind (data., resource., ...).
---@field enclosing TfDocsContext|nil Context of the block around a reference, used when the reference is not declared.

---@class TfDocsContextCacheEntry
---@field row number
---@field col number
---@field changedtick number
---@field context TfDocsContext|nil

local context_cache = {} ---@type table<number, TfDocsContextCacheEntry>

-- The cache is keyed by (cursor position, changedtick): both uniquely determine
-- the resolved context, so no time-based expiry is needed. Stale entries are
-- dropped on changedtick mismatch here, and on buffer wipe / file rename /
-- :TfDocClearCache via clear_buf_context / clear_context_cache.

---@param bufnr number
---@param cursor integer[]
---@return boolean, TfDocsContext|nil
local function get_cached_context(bufnr, cursor)
  local entry = context_cache[bufnr]
  if not entry then
    return false, nil
  end

  if entry.row ~= cursor[1] or entry.col ~= cursor[2] then
    return false, nil
  end

  -- The buffer may have been wiped and its number reused; guard the lookup.
  local ok, changedtick = pcall(vim.api.nvim_buf_get_changedtick, bufnr)
  if not ok then
    context_cache[bufnr] = nil
    return false, nil
  end
  if entry.changedtick ~= changedtick then
    context_cache[bufnr] = nil
    return false, nil
  end

  return true, entry.context
end

---@param bufnr number
---@param cursor integer[]
---@param context TfDocsContext|nil
local function set_cached_context(bufnr, cursor, context)
  local ok, changedtick = pcall(vim.api.nvim_buf_get_changedtick, bufnr)
  if not ok then
    return
  end
  context_cache[bufnr] = {
    row = cursor[1],
    col = cursor[2],
    changedtick = changedtick,
    context = context,
  }
end

---@param node userdata|table
---@return (userdata|table)[]
local function named_children(node)
  local children = {}
  for index = 0, node:named_child_count() - 1 do
    local child = node:named_child(index)
    if child then
      children[#children + 1] = child
    end
  end
  return children
end

---@param bufnr number
---@param node userdata|table
---@return string|nil
local function node_text(bufnr, node)
  if vim.treesitter.get_node_text then
    return vim.treesitter.get_node_text(node, bufnr)
  end

  local start_row, start_col, end_row, end_col = node:range()
  local lines = vim.api.nvim_buf_get_text(bufnr, start_row, start_col, end_row, end_col, {})
  return table.concat(lines, "\n")
end

---@class TfDocsAstAttribute
---@field name string
---@field expression string

---@param bufnr number
---@param attribute userdata|table
---@return TfDocsAstAttribute|nil
local function ast_attribute(bufnr, attribute)
  local children = named_children(attribute)
  local name
  local expression
  for _, child in ipairs(children) do
    local child_type = child:type()
    if child_type == "identifier" and not name then
      name = node_text(bufnr, child)
    elseif child_type == "expression" and not expression then
      expression = node_text(bufnr, child)
    end
  end

  if not name or not expression then
    return nil
  end
  return { name = name, expression = expression }
end

---@class TfDocsAstBlock
---@field block_type string
---@field labels string[]
---@field body userdata|table|nil

---@param bufnr number
---@param block userdata|table
---@return TfDocsAstBlock|nil
local function ast_block(bufnr, block)
  local children = named_children(block)
  local block_type
  local labels = {}
  local body
  for _, child in ipairs(children) do
    local child_type = child:type()
    if child_type == "identifier" and not block_type then
      block_type = node_text(bufnr, child)
    elseif child_type == "string_lit" then
      local text = node_text(bufnr, child)
      local label = text and hcl.decode_quoted_literal(text) or nil
      if label then
        labels[#labels + 1] = label
      end
    elseif child_type == "body" then
      body = child
    end
  end

  if not block_type then
    return nil
  end
  return { block_type = block_type, labels = labels, body = body }
end

---@param block userdata|table
---@return boolean
local function is_top_level_block(block)
  local body = block:parent()
  if not body then
    return false
  end
  if body:type() ~= "body" then
    return false
  end

  local root = body:parent()
  if not root then
    return false
  end
  return root:type() == "config_file"
end

---@param bufnr number
---@param body userdata|table|nil
---@return table<string, TfDocsAstAttribute>
local function ast_attributes(bufnr, body)
  if not body then
    return {}
  end
  local children = named_children(body)

  local attributes = {}
  for _, child in ipairs(children) do
    if child:type() == "attribute" then
      local attribute = ast_attribute(bufnr, child)
      if attribute and not attributes[attribute.name] then
        attributes[attribute.name] = attribute
      end
    end
  end
  return attributes
end

---@param expression string
---@return string|nil
local function provider_hint_from_expression(expression)
  local tokens = hcl.tokenize(expression)
  if #tokens == 1 and tokens[1].kind == "ident" then
    return tokens[1].value
  end
  -- <name>.<alias>, optionally followed by OpenTofu's instance key:
  -- <name>.<alias>[each.key].
  if
    #tokens >= 3
    and tokens[1].kind == "ident"
    and tokens[2].kind == "symbol"
    and tokens[2].value == "."
    and tokens[3].kind == "ident"
    and (#tokens == 3 or (tokens[4].kind == "symbol" and tokens[4].value == "[" and tokens[#tokens].value == "]"))
  then
    return tokens[1].value
  end
  return nil
end

-- Meta-arguments and meta blocks are part of the Terraform language, not of a
-- provider schema, so provider docs have no anchor for them.
local META_ARGUMENTS = { count = true, for_each = true, depends_on = true, provider = true }
local META_BLOCKS = { lifecycle = true, provisioner = true, connection = true }
-- Arguments that configure a `dynamic` block generator rather than the block.
local DYNAMIC_ARGUMENTS = { for_each = true, iterator = true, labels = true }

---@class TfDocsAnchorStep
---@field kind "attribute"|"block"
---@field name string
---@field label string|nil
---@field line number|nil
---@field end_line number|nil Last line of a multi-line (heredoc) argument value.

---Pick the docs anchor for the nested arguments/blocks enclosing the cursor
---inside a provider-backed block, ordered outermost first. The innermost
---provider argument or block wins; meta-arguments yield no anchor, and a
---`dynamic "x"` block stands for the generated `x` block.
---@param path TfDocsAnchorStep[]
---@return string|nil
local function anchor_from_path(path)
  local top = path[1]
  if not top then
    return nil
  end
  if (top.kind == "attribute" and META_ARGUMENTS[top.name]) or (top.kind == "block" and META_BLOCKS[top.name]) then
    return nil
  end

  local anchor
  local index = 1
  while index <= #path do
    local step = path[index]
    if step.kind == "block" and step.name == "dynamic" then
      anchor = step.label
      local inner = path[index + 1]
      if inner and inner.kind == "attribute" and DYNAMIC_ARGUMENTS[inner.name] then
        return anchor
      end
      index = index + ((inner and inner.kind == "block" and inner.name == "content") and 2 or 1)
    else
      anchor = step.name
      index = index + 1
    end
  end
  return anchor
end

---Context for the entry of `terraform { required_providers { ... } }` that
---encloses the cursor, given the path inside the `terraform` block.
---@param path TfDocsAnchorStep[]
---@return TfDocsContext|nil
local function required_provider_context(path)
  local block, entry = path[1], path[2]
  if block and block.kind == "block" and block.name == "required_providers" and entry and entry.kind == "attribute" then
    return { kind = "provider", type = nil, provider_hint = entry.name }
  end
  return nil
end

---@param bufnr number
---@param node userdata|table
---@return TfDocsContext|nil
local function context_from_ast(bufnr, node)
  -- Nested arguments/blocks between the cursor and the top-level block,
  -- innermost first; reversed into an outermost-first path once found.
  local steps = {} ---@type TfDocsAnchorStep[]
  local current = node

  while current do
    local current_type = current:type()

    if current_type == "attribute" then
      local attribute = ast_attribute(bufnr, current)
      if attribute then
        steps[#steps + 1] = { kind = "attribute", name = attribute.name }
      end
    elseif current_type == "block" then
      local block = ast_block(bufnr, current)
      local top_level = is_top_level_block(current)

      local required_labels = block and top_level and kinds.label_count(block.block_type)
      if block and required_labels then
        local path = vim.fn.reverse(steps)
        local kind = block.block_type
        if #block.labels < required_labels then
          return nil
        end
        if kind == "terraform" then
          return required_provider_context(path)
        end
        if kind == "provider" then
          return { kind = "provider", type = nil, provider_hint = block.labels[1] }
        end
        local anchor = anchor_from_path(path)

        local attributes = ast_attributes(bufnr, block.body)
        if kind == "module" then
          local context = {
            kind = "module",
            type = nil,
            module_name = block.labels[1],
            anchor_candidate = anchor,
          }
          if attributes.version then
            local expression = vim.trim(attributes.version.expression)
            context.module_version = hcl.decode_quoted_literal(expression)
            context.module_version_expression = not context.module_version and expression or nil
          end
          local source = attributes.source
          if not source then
            context.module_source_reason = "module-source-missing"
            return context
          end

          local expression = vim.trim(source.expression)
          context.module_source = hcl.decode_quoted_literal(expression)
          if not context.module_source then
            context.module_source_expression = expression
            context.module_source_reason = "module-source-expression"
          end
          return context
        end

        local provider = attributes.provider
        return {
          kind = kind,
          type = block.labels[1],
          provider_hint = provider and provider_hint_from_expression(provider.expression) or nil,
          anchor_candidate = anchor,
        }
      end

      if block then
        steps[#steps + 1] = { kind = "block", name = block.block_type, label = block.labels[1] }
      end
    end

    current = current:parent()
  end

  return nil
end

---@param bufnr number
---@param cursor_pos integer[]
---@return "ok"|"unavailable"|"error", TfDocsContext|nil
local function get_context_treesitter(bufnr, cursor_pos)
  if not vim.treesitter or not vim.treesitter.get_parser then
    return "unavailable", nil
  end

  -- In minimal test environments (for example, -u tests/minimal_init.lua), parser may be unavailable.
  local ok_parser, parser = pcall(function()
    return vim.treesitter.get_parser(bufnr, "terraform")
  end)
  if not ok_parser or not parser then
    ok_parser, parser = pcall(function()
      return vim.treesitter.get_parser(bufnr, "hcl")
    end)
  end
  if not ok_parser or not parser then
    ok_parser, parser = pcall(function()
      return vim.treesitter.get_parser(bufnr)
    end)
  end
  if not ok_parser or not parser then
    return "unavailable", nil
  end

  local ok_trees, trees = pcall(function()
    return parser:parse()
  end)
  if not ok_trees or not trees or not trees[1] then
    return "error", nil
  end

  local ok_root, root = pcall(function()
    return trees[1]:root()
  end)
  if not ok_root or not root then
    return "error", nil
  end

  local ok_has_error, has_error = pcall(function()
    return root:has_error()
  end)
  if not ok_has_error or has_error then
    return "error", nil
  end

  local row0 = cursor_pos[1] - 1
  local col0 = cursor_pos[2]

  local ok_node, node = pcall(function()
    return root:named_descendant_for_range(row0, col0, row0, col0)
  end)
  if not ok_node then
    return "error", nil
  end
  if not node then
    return "ok", nil
  end

  local ok_context, context = pcall(context_from_ast, bufnr, node)
  if not ok_context then
    return "error", nil
  end
  return "ok", context
end

---@param token TfDocsHclStructuralToken|nil
---@param value string
---@return boolean
local function is_symbol(token, value)
  return token ~= nil and token.kind == "symbol" and token.value == value
end

---Rebuild the path of nested arguments/blocks enclosing the cursor from the
---structural tokens of a top-level block, mirroring what the Treesitter AST
---provides. Values inside expressions (objects, lists, calls) never add
---steps, so `tags = { Name = ... }` stays on `tags`.
---@param structure TfDocsHclStructure
---@param block TfDocsHclStructuralBlock
---@param row number
---@param col number
---@return TfDocsAnchorStep[]
local function path_from_structure(structure, block, row, col)
  local tokens = structure.tokens
  local path = {} ---@type TfDocsAnchorStep[]
  -- Frames: "body" holds statements at `level` path steps deep; "expr" is any
  -- bracketed expression, inside which statements are not recognized.
  local frames = { { kind = "body", level = 0 } }
  local pending = nil ---@type { step: TfDocsAnchorStep, open: number }|nil

  local function truncate(level)
    for index = #path, level + 1, -1 do
      path[index] = nil
    end
  end

  for index = block.open_token + 1, block.close_token - 1 do
    local token = tokens[index]
    if token.line > row or (token.line == row and token.col > col) then
      break
    end
    -- A closing bracket under the cursor still belongs to what it closes.
    if
      token.line == row
      and token.col == col
      and token.kind == "symbol"
      and (token.value == "}" or token.value == "]" or token.value == ")")
    then
      break
    end
    local frame = frames[#frames]
    local previous = tokens[index - 1]

    if pending and pending.open == index then
      truncate(frame.level)
      path[#path + 1] = pending.step
      frames[#frames + 1] = { kind = "body", level = #path }
      pending = nil
    elseif
      frame.kind == "body"
      and token.kind == "ident"
      and (token.line_first or is_symbol(previous, "{") or is_symbol(previous, "}"))
    then
      local next_index = index + 1
      if is_symbol(tokens[next_index], "=") then
        truncate(frame.level)
        path[#path + 1] = { kind = "attribute", name = token.value, line = token.line }
      else
        local label
        while tokens[next_index] and (tokens[next_index].kind == "string" or tokens[next_index].kind == "ident") do
          label = label or tokens[next_index].value
          next_index = next_index + 1
        end
        if is_symbol(tokens[next_index], "{") then
          pending =
            { step = { kind = "block", name = token.value, label = label, line = token.line }, open = next_index }
        end
      end
    elseif token.kind == "heredoc" then
      local last = path[#path]
      if frame.kind == "body" and last and last.kind == "attribute" then
        last.end_line = token.end_line or math.huge
      end
    elseif token.kind == "symbol" and (token.value == "{" or token.value == "[" or token.value == "(") then
      frames[#frames + 1] = { kind = "expr", level = frame.level }
    elseif token.kind == "symbol" and (token.value == "}" or token.value == "]" or token.value == ")") then
      if #frames > 1 then
        frames[#frames] = nil
        if frame.kind == "body" then
          truncate(frames[#frames].level)
        end
      end
    end
  end

  if pending then
    truncate(frames[#frames].level)
    path[#path + 1] = pending.step
  end

  -- A finished argument above the cursor (e.g. the cursor sits on a blank line
  -- after it) no longer encloses the cursor; a heredoc value spans to its
  -- closing delimiter.
  local last = path[#path]
  if frames[#frames].kind == "body" and last and last.kind == "attribute" and row > (last.end_line or last.line) then
    path[#path] = nil
  end
  return path
end

---@param block TfDocsHclStructuralBlock
---@param row number
---@param col number
---@return boolean
local function block_contains_position(block, row, col)
  if row < block.line or row > block.end_line then
    return false
  end
  if row == block.line and col < block.start_col then
    return false
  end
  if row == block.end_line and col > block.end_col then
    return false
  end
  return true
end

---@param bufnr number
---@param cursor integer[]
---@return TfDocsContext|nil
local function get_context_fallback(bufnr, cursor)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local structure = hcl.scan_structure(lines)
  local row = cursor[1]
  local col = cursor[2]

  for _, block in ipairs(structure.blocks) do
    if block_contains_position(block, row, col) then
      local path = path_from_structure(structure, block, row, col)
      if block.kind == "terraform" then
        return required_provider_context(path)
      end
      if block.kind == "provider" then
        return { kind = "provider", type = nil, provider_hint = block.name }
      end
      local anchor = anchor_from_path(path)
      if block.kind == "module" then
        return {
          kind = "module",
          type = nil,
          module_source = block.module_source,
          module_source_expression = block.module_source_expression,
          module_source_reason = block.module_source_reason,
          module_name = block.name,
          module_version = block.module_version,
          module_version_expression = block.module_version_expression,
          anchor_candidate = anchor,
        }
      end
      return {
        kind = block.kind,
        type = block.type,
        provider_hint = block.provider_hint,
        anchor_candidate = anchor,
      }
    end
  end

  return nil
end

---Context of a provider-defined function call whose name spans `col`:
---provider::<local name>::<function>, or OpenTofu's
---provider::<local name>::<alias>::<function>, followed by `(`.
---@param tokens TfDocsHclStructuralToken[] Tokens of the cursor row.
---@param col integer
---@return TfDocsContext|nil
local function function_at(tokens, col)
  for index, token in ipairs(tokens) do
    if token.kind == "ident" and token.value == "provider" and token.col <= col then
      -- The parts of the name are adjacent.
      local names = {}
      local cursor_index = index
      while
        is_symbol(tokens[cursor_index + 1], ":")
        and is_symbol(tokens[cursor_index + 2], ":")
        and tokens[cursor_index + 3]
        and tokens[cursor_index + 3].kind == "ident"
        and tokens[cursor_index + 1].col == tokens[cursor_index].end_col
        and tokens[cursor_index + 2].col == tokens[cursor_index + 1].end_col
        and tokens[cursor_index + 3].col == tokens[cursor_index + 2].end_col
      do
        names[#names + 1] = tokens[cursor_index + 3].value
        cursor_index = cursor_index + 3
      end
      local last = tokens[cursor_index]
      if (#names == 2 or #names == 3) and is_symbol(tokens[cursor_index + 1], "(") and col < last.end_col then
        return { kind = "function", type = names[#names], provider_hint = names[1] }
      end
    end
  end
  return nil
end

-- Prefixes of references to <kind>.<type>.<name>; a resource may be
-- written with or without its prefix.
local PREFIXED_REFERENCE_KINDS = { data = true, ephemeral = true, action = true, resource = true }

-- Roots of references that never name a resource, even with an underscore.
local NON_RESOURCE_ROOTS = {
  var = true,
  ["local"] = true,
  module = true,
  each = true,
  count = true,
  path = true,
  self = true,
  terraform = true,
}

---Attribute names of the traversal that starts at tokens[first], with index
---and splat steps skipped, the index of its last token, and the token
---indexes of its index brackets.
---@param tokens TfDocsHclStructuralToken[]
---@param first integer
---@return string[] names, integer last, integer[][] brackets
local function traversal(tokens, first)
  local names = { tokens[first].value }
  local last = first
  local brackets = {}
  while tokens[last + 1] do
    local step = tokens[last + 1]
    if is_symbol(step, ".") then
      local attribute = tokens[last + 2]
      if attribute and attribute.kind == "ident" then
        names[#names + 1] = attribute.value
      elseif not is_symbol(attribute, "*") then
        break
      end
      last = last + 2
    elseif is_symbol(step, "[") then
      local close = hcl.matching_close(tokens, last + 1, #tokens + 1)
      if not is_symbol(tokens[close], "]") then
        break
      end
      brackets[#brackets + 1] = { last + 1, close }
      last = close
    else
      break
    end
  end
  return names, last, brackets
end

---Names that `for` expressions, `dynamic` blocks, and `iterator` arguments
---bind anywhere in the buffer. A traversal rooted at one of them may be a
---local symbol rather than a resource, so it is not treated as a reference.
---@param tokens TfDocsHclStructuralToken[]
---@return table<string, boolean>
local function bound_names(tokens)
  local names = {}
  for index, token in ipairs(tokens) do
    local next_token = tokens[index + 1]
    if token.kind == "ident" and next_token then
      if token.value == "for" and next_token.kind == "ident" then
        names[next_token.value] = true
        if is_symbol(tokens[index + 2], ",") and tokens[index + 3] and tokens[index + 3].kind == "ident" then
          names[tokens[index + 3].value] = true
        end
      elseif token.value == "dynamic" and next_token.kind == "string" and next_token.value then
        names[next_token.value] = true
      elseif token.value == "iterator" and is_symbol(next_token, "=") then
        -- A dynamic block's iterator is a bare name; anything longer is an
        -- ordinary argument that happens to be called `iterator`.
        local value, after = tokens[index + 2], tokens[index + 3]
        if value and value.kind == "ident" and not is_symbol(after, ".") and not is_symbol(after, "[") then
          names[value.value] = true
        end
      end
    end
  end
  return names
end

---Context of the block a reference such as `aws_instance.web.id`,
---`data.aws_ami.ubuntu`, or `module.vpc.vpc_id` names. A prefixed
---reference (data., resource., ...) names its kind for certain; the
---resolver follows the others only to a declared block, so a local symbol
---is never taken for a resource. Names bound in the buffer are skipped.
---@param names string[]
---@param bound table<string, boolean>
---@return TfDocsContext|nil
local function reference_context(names, bound)
  local root = names[1]
  if bound[root] then
    return nil
  end
  if PREFIXED_REFERENCE_KINDS[root] then
    if #names >= 3 then
      return {
        kind = root,
        type = names[2],
        reference_name = names[3],
        reference_prefixed = true,
        anchor_candidate = names[4],
      }
    end
  elseif root == "module" then
    if #names >= 2 then
      return { kind = "module", type = nil, module_name = names[2], reference_name = names[2] }
    end
  elseif not NON_RESOURCE_ROOTS[root] and #names >= 2 then
    return { kind = "resource", type = root, reference_name = names[2], anchor_candidate = names[3] }
  end
  return nil
end

---Context of the reference whose traversal spans `col`. A cursor inside an
---index of a traversal belongs to the expression in the index.
---@param tokens TfDocsHclStructuralToken[] Tokens of the cursor row.
---@param col integer
---@param bound table<string, boolean>
---@return TfDocsContext|nil
local function reference_at(tokens, col, bound)
  for index, token in ipairs(tokens) do
    if token.col > col then
      return nil
    end
    if token.kind == "ident" and not is_symbol(tokens[index - 1], ".") then
      local names, last, brackets = traversal(tokens, index)
      if col < tokens[last].end_col then
        local in_index = false
        for _, bracket in ipairs(brackets) do
          if col >= tokens[bracket[1]].end_col and col < tokens[bracket[2]].col then
            in_index = true
          end
        end
        if not in_index then
          return reference_context(names, bound)
        end
      end
    end
  end
  return nil
end

---Context of a function call or a reference under the cursor, found in the
---expression tokens so comments, strings, and heredocs never count.
---@param bufnr number
---@param cursor integer[]
---@return TfDocsContext|nil
local function expression_context(bufnr, cursor)
  local row, col = cursor[1], cursor[2]
  local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1]
  if not line or not line:find(".", 1, true) and not line:find("provider::", 1, true) then
    return nil
  end

  -- Tokenize the whole buffer: a line may continue a string or a heredoc.
  local all_tokens, line_tokens = hcl.scan_tokens(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  local tokens = line_tokens[row] or {}
  return function_at(tokens, col) or reference_at(tokens, col, bound_names(all_tokens))
end

---Cursor of `bufnr` as (1-based row, 0-based col): the current window when
---the buffer is current, otherwise a window showing it (in the current tab
---page first, then any other), otherwise the position where the cursor last
---left it (the `"` mark). Never the cursor of an unrelated window.
---@param bufnr number
---@return integer[]|nil
function M.buffer_cursor(bufnr)
  if bufnr == 0 or bufnr == vim.api.nvim_get_current_buf() then
    return vim.api.nvim_win_get_cursor(0)
  end
  local winid = vim.fn.bufwinid(bufnr)
  if winid == -1 then
    winid = vim.fn.win_findbuf(bufnr)[1] or -1
  end
  if winid ~= -1 then
    return vim.api.nvim_win_get_cursor(winid)
  end
  local ok, mark = pcall(vim.api.nvim_buf_get_mark, bufnr, '"')
  if ok and mark[1] > 0 then
    return mark
  end
  return nil
end

---@param bufnr number
---@param cursor_pos integer[]|nil Defaults to the buffer's own cursor (see buffer_cursor).
---@return TfDocsContext|nil
function M.get_context(bufnr, cursor_pos)
  if bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local cursor = cursor_pos or M.buffer_cursor(bufnr)
  if not cursor or cursor[1] < 1 then
    return nil
  end
  local row = cursor[1]

  local cache_hit, cached_context = get_cached_context(bufnr, cursor)
  if cache_hit then
    return cached_context
  end

  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if line_count == 0 or row > line_count then
    set_cached_context(bufnr, cursor, nil)
    return nil
  end

  local expression = expression_context(bufnr, cursor)
  if expression and expression.kind == "function" then
    set_cached_context(bufnr, cursor, expression)
    return expression
  end

  local treesitter_status, context = get_context_treesitter(bufnr, cursor)
  if treesitter_status ~= "ok" then
    context = get_context_fallback(bufnr, cursor)
  end
  if expression then
    -- The resolver falls back to the enclosing block when the reference
    -- names no block of the module, such as a `for` or `dynamic` iterator.
    expression.enclosing = context
    context = expression
  end
  set_cached_context(bufnr, cursor, context)
  return context
end

---Drop the cached context for a single buffer (e.g. on BufWipeout/BufFilePost).
---@param bufnr number
function M.clear_buf_context(bufnr)
  context_cache[bufnr] = nil
end

---Drop all cached contexts (e.g. on :TfDocClearCache).
function M.clear_context_cache()
  context_cache = {}
end

---@class TfDocsBlock
---@field kind TfDocsBlockKind
---@field type string|nil
---@field name string
---@field line number
---@field col number

---@param bufnr number
---@return TfDocsBlock[]
function M.list_blocks(bufnr)
  local results = {}
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local structure = hcl.scan_structure(lines)

  for _, block in ipairs(structure.blocks) do
    -- A terraform block has docs only for its required_providers entries.
    if block.kind ~= "terraform" then
      results[#results + 1] = {
        kind = block.kind,
        type = block.type,
        name = block.name,
        line = block.line,
        col = block.start_col,
      }
    end
  end

  return results
end

return M
