local M = {}
local kinds = require("tf-docs.kinds")

---@class TfDocsHclToken
---@field kind "ident"|"string"|"symbol"
---@field value string

local scan_structural_tokens

---@param text string
---@return TfDocsHclToken[]
function M.tokenize(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    lines[#lines + 1] = line
  end

  local structural_tokens = scan_structural_tokens(lines)
  local tokens = {} ---@type TfDocsHclToken[]
  for _, token in ipairs(structural_tokens) do
    if token.kind == "ident" or token.kind == "symbol" then
      tokens[#tokens + 1] = { kind = token.kind, value = token.value or "" }
    elseif token.kind == "string" and token.static then
      tokens[#tokens + 1] = { kind = "string", value = token.value or "" }
    end
  end

  return tokens
end

---@param raw string
---@return string|nil
function M.decode_quoted_literal(raw)
  if #raw < 2 or raw:sub(1, 1) ~= '"' or raw:sub(-1) ~= '"' then
    return nil
  end

  local out = {}
  local i = 2
  local last = #raw - 1
  while i <= last do
    local ch = raw:sub(i, i)
    local next_ch = raw:sub(i + 1, i + 1)
    local third_ch = raw:sub(i + 2, i + 2)

    if ch == "\\" then
      local escapes = { n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\" }
      local decoded = escapes[next_ch]
      if decoded then
        out[#out + 1] = decoded
        i = i + 2
      elseif next_ch == "u" or next_ch == "U" then
        local digit_count = next_ch == "u" and 4 or 8
        local digits = raw:sub(i + 2, i + 1 + digit_count)
        local codepoint = #digits == digit_count and digits:match("^%x+$") and tonumber(digits, 16) or nil
        if not codepoint or codepoint > 0x10ffff or (codepoint >= 0xd800 and codepoint <= 0xdfff) then
          return nil
        end
        local ok_char, char = pcall(vim.fn.nr2char, codepoint)
        if not ok_char or not char or char == "" then
          return nil
        end
        out[#out + 1] = char
        i = i + digit_count + 2
      else
        return nil
      end
    elseif (ch == "$" or ch == "%") and next_ch == ch and third_ch == "{" then
      out[#out + 1] = ch .. "{"
      i = i + 3
    elseif (ch == "$" or ch == "%") and next_ch == "{" then
      return nil
    elseif ch == '"' or ch == "\n" or ch == "\r" then
      return nil
    else
      out[#out + 1] = ch
      i = i + 1
    end
  end

  return table.concat(out)
end

---The string of a quoted literal wrapped in parentheses, such as
---`("~> 5.0")`, which HCL evaluates exactly like the bare literal.
---@param expression string|nil
---@return string|nil
function M.parenthesized_literal(expression)
  if not expression then
    return nil
  end
  local inner = vim.trim(expression)
  while inner:sub(1, 1) == "(" and inner:sub(-1) == ")" do
    inner = vim.trim(inner:sub(2, -2))
  end
  return M.decode_quoted_literal(inner)
end

---@class TfDocsHclStructuralToken
---@field kind "ident"|"string"|"symbol"|"heredoc"
---@field value string|nil
---@field line number
---@field col number
---@field line_first boolean
---@field static boolean|nil
---@field end_line number|nil Line of the token's last character (a heredoc's closing delimiter).
---@field end_col number|nil 0-based column just past the token's last character.

---@class TfDocsHclStructuralBlock
---@field kind TfDocsBlockKind
---@field type string|nil
---@field name string
---@field line number
---@field start_col number
---@field end_line number
---@field end_col number
---@field open_token number
---@field close_token number
---@field module_source string|nil
---@field module_source_expression string|nil Source text of a non-literal module source.
---@field module_source_reason string|nil
---@field module_version string|nil
---@field module_version_expression string|nil Source text of a non-literal module version.
---@field provider_hint string|nil

---@class TfDocsHclStructure
---@field tokens TfDocsHclStructuralToken[]
---@field line_tokens table<number, TfDocsHclStructuralToken[]>
---@field blocks TfDocsHclStructuralBlock[]

---@param ch string
---@return boolean
local function is_structural_ident_start(ch)
  return ch:match("[%a_]") ~= nil
end

---@param ch string
---@return boolean
local function is_structural_ident_char(ch)
  return ch:match("[%w_%-]") ~= nil
end

---@param tokens TfDocsHclStructuralToken[]
---@param index number
---@return { kind: TfDocsBlockKind, type: string|nil, name: string, open_token: number }|nil
local function structural_header_at(tokens, index)
  local keyword = tokens[index]
  if not keyword or keyword.kind ~= "ident" then
    return nil
  end

  local previous = tokens[index - 1]
  local follows_one_line_block = previous and previous.kind == "symbol" and previous.value == "}"
  if not keyword.line_first and not follows_one_line_block then
    return nil
  end

  local label_count = kinds.label_count(keyword.value)
  if not label_count then
    return nil
  end
  local labels = {}
  for offset = 1, label_count do
    local label = tokens[index + offset]
    if not label or label.kind ~= "string" or not label.static then
      return nil
    end
    labels[offset] = label.value or ""
  end
  local open = tokens[index + label_count + 1]
  if not open or open.kind ~= "symbol" or open.value ~= "{" then
    return nil
  end

  if label_count == 2 then
    return { kind = keyword.value, type = labels[1], name = labels[2], open_token = index + 3 }
  end
  -- module "<name>", provider "<local name>", and the unlabeled terraform.
  return { kind = keyword.value, type = nil, name = labels[1] or "", open_token = index + label_count + 1 }
end

---@param token TfDocsHclStructuralToken|nil
---@param value string
---@return boolean
local function is_symbol(token, value)
  return token ~= nil and token.kind == "symbol" and token.value == value
end

---@param tokens TfDocsHclStructuralToken[]
---@param index number
---@param close_token number
---@return boolean
local function starts_body_item(tokens, index, close_token)
  local token = tokens[index]
  if not token or token.kind ~= "ident" then
    return false
  end
  if is_symbol(tokens[index + 1], "=") then
    return true
  end

  local cursor = index + 1
  while cursor < close_token do
    local candidate = tokens[cursor]
    if is_symbol(candidate, "{") then
      return true
    end
    if not candidate or (candidate.kind ~= "ident" and candidate.kind ~= "string") then
      return false
    end
    cursor = cursor + 1
  end
  return false
end

---@param tokens TfDocsHclStructuralToken[]
---@param index number
---@param close_token number
---@return boolean
local function expression_ends_at(tokens, index, close_token)
  local next_index = index + 1
  return next_index >= close_token or starts_body_item(tokens, next_index, close_token)
end

local OPENING = { ["{"] = true, ["["] = true, ["("] = true }
local CLOSING = { ["}"] = true, ["]"] = true, [")"] = true }

---Index of the bracket that closes the one at `open`, or `limit - 1` when it
---is not closed before `limit`.
---@param tokens TfDocsHclStructuralToken[]
---@param open integer
---@param limit integer
---@return integer
local function matching_close(tokens, open, limit)
  local depth = 0
  for index = open, limit - 1 do
    local token = tokens[index]
    if token.kind == "symbol" then
      if OPENING[token.value] then
        depth = depth + 1
      elseif CLOSING[token.value] then
        depth = depth - 1
        if depth == 0 then
          return index
        end
      end
    end
  end
  return limit - 1
end
M.matching_close = matching_close

---@param tokens TfDocsHclStructuralToken[]
---@param index number
---@param close_token number
---@return string|nil
local function provider_reference_at(tokens, index, close_token)
  local provider = tokens[index]
  if not provider or provider.kind ~= "ident" then
    return nil
  end

  local expression_end = index
  if is_symbol(tokens[index + 1], ".") then
    local alias = tokens[index + 2]
    if not alias or alias.kind ~= "ident" then
      return nil
    end
    expression_end = index + 2
    -- OpenTofu selects a provider instance by key: aws.by_region[each.key].
    if is_symbol(tokens[index + 3], "[") then
      expression_end = matching_close(tokens, index + 3, close_token)
      if not is_symbol(tokens[expression_end], "]") then
        return nil
      end
    end
  end

  if not expression_ends_at(tokens, expression_end, close_token) then
    return nil
  end
  return provider.value
end

---Index of the last token of the expression starting at `first`. It ends
---before a `,` or the next body item at its own bracket depth (object
---elements and body items), or at `close_token`.
---@param tokens TfDocsHclStructuralToken[]
---@param first integer
---@param close_token integer
---@return integer
local function expression_last(tokens, first, close_token)
  local index = first
  while index < close_token - 1 do
    local token = tokens[index]
    if token.kind == "symbol" and OPENING[token.value] then
      index = matching_close(tokens, index, close_token)
    end
    if
      index >= close_token - 1
      or is_symbol(tokens[index + 1], ",")
      or starts_body_item(tokens, index + 1, close_token)
    then
      return math.min(index, close_token - 1)
    end
    index = index + 1
  end
  return close_token - 1
end

---@class TfDocsHclAttribute
---@field name string
---@field first integer Index of the value's first token.
---@field last integer Index of the value's last token.

---@class TfDocsHclBlock
---@field type string
---@field labels string[]
---@field line number
---@field open integer Index of the body's `{`.
---@field close integer Index of the body's `}`.

---Attributes and blocks directly in the body between `open_token` and
---`close_token` (exclusive). Pass 0 and `#tokens + 1` for a whole file.
---Values never contribute items, so object elements stay inside their
---attribute. Object constructors use the same `name = value` form, so this
---also lists the elements of an object whose braces are passed in.
---@param tokens TfDocsHclStructuralToken[]
---@param open_token integer
---@param close_token integer
---@return { attributes: TfDocsHclAttribute[], blocks: TfDocsHclBlock[] }
function M.body_items(tokens, open_token, close_token)
  local attributes = {} ---@type TfDocsHclAttribute[]
  local blocks = {} ---@type TfDocsHclBlock[]
  local index = open_token + 1
  while index < close_token do
    local token = tokens[index]
    if token.kind == "ident" and is_symbol(tokens[index + 1], "=") and index + 2 < close_token then
      local last = expression_last(tokens, index + 2, close_token)
      attributes[#attributes + 1] = { name = token.value, first = index + 2, last = last }
      index = last + 1
    elseif token.kind == "ident" then
      local labels = {}
      local cursor = index + 1
      while cursor < close_token and (tokens[cursor].kind == "ident" or tokens[cursor].kind == "string") do
        labels[#labels + 1] = tokens[cursor].value or ""
        cursor = cursor + 1
      end
      if cursor < close_token and is_symbol(tokens[cursor], "{") then
        local close = matching_close(tokens, cursor, close_token)
        blocks[#blocks + 1] = { type = token.value, labels = labels, line = token.line, open = cursor, close = close }
        index = close + 1
      else
        index = index + 1
      end
    elseif token.kind == "symbol" and OPENING[token.value] then
      index = matching_close(tokens, index, close_token) + 1
    else
      index = index + 1
    end
  end
  return { attributes = attributes, blocks = blocks }
end

---Source text between two 1-based lines and 0-based columns (end exclusive).
---@param lines string[]
---@param start_line number
---@param start_col number
---@param end_line number
---@param end_col number
---@return string
local function text_range(lines, start_line, start_col, end_line, end_col)
  if start_line == end_line then
    return (lines[start_line] or ""):sub(start_col + 1, end_col)
  end
  local out = { (lines[start_line] or ""):sub(start_col + 1) }
  for line = start_line + 1, end_line - 1 do
    out[#out + 1] = lines[line] or ""
  end
  out[#out + 1] = (lines[end_line] or ""):sub(1, end_col)
  return table.concat(out, "\n")
end

---Source text of the tokens `first..last`, or nil when the last one never
---ends (an unterminated heredoc).
---@param lines string[]
---@param tokens TfDocsHclStructuralToken[]
---@param first integer
---@param last integer
---@return string|nil
function M.token_text(lines, tokens, first, last)
  local head, tail = tokens[first], tokens[last]
  if not head or not tail or not tail.end_col then
    return nil
  end
  return text_range(lines, head.line, head.col, tail.end_line or tail.line, tail.end_col)
end

---The static string value of an attribute, or else its expression text.
---@param attribute { first: integer, last: integer }
---@param tokens TfDocsHclStructuralToken[]
---@param lines string[]
---@return string|nil literal, string|nil expression
local function attribute_value(attribute, tokens, lines)
  local value = tokens[attribute.first]
  if attribute.first == attribute.last and value.kind == "string" and value.static then
    return value.value, nil
  end
  return nil, M.token_text(lines, tokens, attribute.first, attribute.last)
end

---@param block TfDocsHclStructuralBlock
---@param tokens TfDocsHclStructuralToken[]
---@param lines string[]
local function populate_structural_attributes(block, tokens, lines)
  for _, attribute in ipairs(M.body_items(tokens, block.open_token, block.close_token).attributes) do
    if block.kind == "module" and attribute.name == "source" then
      if block.module_source == nil and block.module_source_reason == nil then
        local literal, expression = attribute_value(attribute, tokens, lines)
        block.module_source = literal
        if not literal then
          block.module_source_expression = expression
          block.module_source_reason = "module-source-expression"
        end
      end
    elseif block.kind == "module" and attribute.name == "version" then
      if block.module_version == nil and block.module_version_expression == nil then
        block.module_version, block.module_version_expression = attribute_value(attribute, tokens, lines)
      end
    elseif kinds.is_provider_backed(block.kind) and attribute.name == "provider" and block.provider_hint == nil then
      block.provider_hint = provider_reference_at(tokens, attribute.first, block.close_token)
    end
  end

  if block.kind == "module" and block.module_source == nil and block.module_source_reason == nil then
    block.module_source_reason = "module-source-missing"
  end
end

---@param lines string[]
---@return TfDocsHclStructuralToken[], table<number, TfDocsHclStructuralToken[]>
scan_structural_tokens = function(lines)
  local tokens = {} ---@type TfDocsHclStructuralToken[]
  local line_tokens = {} ---@type table<number, TfDocsHclStructuralToken[]>
  local in_block_comment = false
  local heredoc = nil ---@type { delimiter: string, allow_indent: boolean, token: TfDocsHclStructuralToken }|nil
  local quote = nil ---@type { parts: string[], stack: table[], line: number, col: number, line_first: boolean }|nil

  local function add_token(token)
    tokens[#tokens + 1] = token
    line_tokens[token.line] = line_tokens[token.line] or {}
    line_tokens[token.line][#line_tokens[token.line] + 1] = token
  end

  for line_number, line in ipairs(lines) do
    line_tokens[line_number] = line_tokens[line_number] or {}
    local seen_code = false

    if heredoc then
      -- The closing marker may be followed by whitespace.
      local delimiter_line = line:gsub("[ \t\r]*$", "")
      delimiter_line = heredoc.allow_indent and delimiter_line:gsub("^[ \t]*", "") or delimiter_line
      if delimiter_line == heredoc.delimiter then
        heredoc.token.end_line = line_number
        heredoc.token.end_col = #line
        heredoc = nil
      end
    else
      local index = 1
      local length = #line

      while index <= length do
        local ch = line:sub(index, index)
        local next_ch = line:sub(index + 1, index + 1)

        if quote then
          local top = quote.stack[#quote.stack]
          if top.mode == "block_comment" then
            if ch == "*" and next_ch == "/" then
              quote.parts[#quote.parts + 1] = "*/"
              quote.stack[#quote.stack] = nil
              index = index + 2
            else
              quote.parts[#quote.parts + 1] = ch
              index = index + 1
            end
          elseif top.mode == "interpolation" then
            if ch == '"' then
              quote.parts[#quote.parts + 1] = ch
              quote.stack[#quote.stack + 1] = { mode = "quoted" }
              index = index + 1
            elseif ch == "/" and next_ch == "*" then
              quote.parts[#quote.parts + 1] = "/*"
              quote.stack[#quote.stack + 1] = { mode = "block_comment" }
              index = index + 2
            elseif ch == "#" or (ch == "/" and next_ch == "/") then
              quote.parts[#quote.parts + 1] = line:sub(index)
              index = length + 1
            elseif ch == "{" then
              top.depth = top.depth + 1
              quote.parts[#quote.parts + 1] = ch
              index = index + 1
            elseif ch == "}" then
              top.depth = top.depth - 1
              quote.parts[#quote.parts + 1] = ch
              index = index + 1
              if top.depth == 0 then
                quote.stack[#quote.stack] = nil
              end
            else
              quote.parts[#quote.parts + 1] = ch
              index = index + 1
            end
          elseif ch == "\\" then
            quote.parts[#quote.parts + 1] = line:sub(index, math.min(index + 1, length))
            index = index + 2
          elseif (ch == "$" or ch == "%") and next_ch == ch and line:sub(index + 2, index + 2) == "{" then
            quote.parts[#quote.parts + 1] = line:sub(index, index + 2)
            index = index + 3
          elseif (ch == "$" or ch == "%") and next_ch == "{" then
            quote.parts[#quote.parts + 1] = ch .. next_ch
            quote.stack[#quote.stack + 1] = { mode = "interpolation", depth = 1 }
            index = index + 2
          elseif ch == '"' then
            quote.parts[#quote.parts + 1] = ch
            quote.stack[#quote.stack] = nil
            index = index + 1
            if #quote.stack == 0 then
              local raw = table.concat(quote.parts)
              local value = M.decode_quoted_literal(raw)
              add_token({
                kind = "string",
                value = value,
                line = quote.line,
                col = quote.col,
                end_line = line_number,
                end_col = index - 1,
                line_first = quote.line_first,
                static = value ~= nil,
              })
              quote = nil
            end
          else
            quote.parts[#quote.parts + 1] = ch
            index = index + 1
          end
        elseif in_block_comment then
          if ch == "*" and next_ch == "/" then
            in_block_comment = false
            index = index + 2
          else
            index = index + 1
          end
        elseif ch == "/" and next_ch == "*" then
          in_block_comment = true
          index = index + 2
        elseif ch == "#" or (ch == "/" and next_ch == "/") then
          break
        elseif ch == '"' then
          quote = {
            parts = { ch },
            stack = { { mode = "quoted" } },
            line = line_number,
            col = index - 1,
            line_first = not seen_code,
          }
          seen_code = true
          index = index + 1
        elseif ch == "<" and next_ch == "<" then
          local operator, marker = line:sub(index):match("^(<<%-?)%s*([%a_][%w_%-]*)")
          if marker then
            local token = {
              kind = "heredoc",
              value = nil,
              line = line_number,
              col = index - 1,
              line_first = not seen_code,
            }
            add_token(token)
            seen_code = true
            heredoc = { delimiter = marker, allow_indent = operator == "<<-", token = token }
            index = length + 1
          else
            add_token({
              kind = "symbol",
              value = ch,
              line = line_number,
              col = index - 1,
              end_line = line_number,
              end_col = index,
              line_first = not seen_code,
            })
            seen_code = true
            index = index + 1
          end
        elseif ch:match("%s") then
          index = index + 1
        elseif is_structural_ident_start(ch) then
          local start = index
          index = index + 1
          while index <= length and is_structural_ident_char(line:sub(index, index)) do
            index = index + 1
          end
          add_token({
            kind = "ident",
            value = line:sub(start, index - 1),
            line = line_number,
            col = start - 1,
            end_line = line_number,
            end_col = index - 1,
            line_first = not seen_code,
          })
          seen_code = true
        else
          add_token({
            kind = "symbol",
            value = ch,
            line = line_number,
            col = index - 1,
            end_line = line_number,
            end_col = index,
            line_first = not seen_code,
          })
          seen_code = true
          index = index + 1
        end
      end
    end

    if quote then
      quote.parts[#quote.parts + 1] = "\n"
    end
  end

  return tokens, line_tokens
end

---Structural tokens of `lines`, with positions (see M.body_items), and the
---same tokens grouped by line.
---@param lines string[]
---@return TfDocsHclStructuralToken[], table<number, TfDocsHclStructuralToken[]>
function M.scan_tokens(lines)
  return scan_structural_tokens(lines)
end

---@param lines string[]
---@return TfDocsHclStructure
function M.scan_structure(lines)
  local tokens, line_tokens = scan_structural_tokens(lines)

  local headers_by_open = {}
  local blocks = {} ---@type TfDocsHclStructuralBlock[]
  local depth = 0
  local active = nil ---@type TfDocsHclStructuralBlock|nil

  for index, token in ipairs(tokens) do
    if depth == 0 then
      local header = structural_header_at(tokens, index)
      if header then
        headers_by_open[header.open_token] = {
          kind = header.kind,
          type = header.type,
          name = header.name,
          line = token.line,
          start_col = token.col,
        }
      end
    end

    if token.kind == "symbol" and token.value == "{" then
      local header = headers_by_open[index]
      depth = depth + 1
      if header then
        active = {
          kind = header.kind,
          type = header.type,
          name = header.name,
          line = header.line,
          start_col = header.start_col,
          end_line = #lines,
          end_col = #(lines[#lines] or ""),
          open_token = index,
          close_token = #tokens + 1,
        }
        blocks[#blocks + 1] = active
      end
    elseif token.kind == "symbol" and token.value == "}" then
      if active and depth == 1 then
        active.end_line = token.line
        active.end_col = token.col
        active.close_token = index
        populate_structural_attributes(active, tokens, lines)
        active = nil
      end
      depth = math.max(0, depth - 1)
    end
  end

  if active then
    populate_structural_attributes(active, tokens, lines)
  end

  return { tokens = tokens, line_tokens = line_tokens, blocks = blocks }
end

return M
