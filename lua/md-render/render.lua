local api = vim.api
local config = require("md-render.config")

local M = {}

M.ns = require("md-render.draw").ns

local D = require("md-render.draw")
local tables = require("md-render.tables")
local mermaid = require("md-render.mermaid")

local mark, conceal, inline, replace, overlay, highlight =
  D.mark, D.conceal, D.inline, D.replace, D.overlay, D.highlight
local visible_width, last_row, child_of_type, has_ancestor, chunks_width =
  D.visible_width, D.last_row, D.child_of_type, D.has_ancestor, D.chunks_width

---------------------------------------------------------------------------
-- Inline elements (rendered first so tables can measure the result)
---------------------------------------------------------------------------

local inline_handlers = {}

local function conceal_node(ctx, node)
  local sr, sc, er, ec = node:range()
  conceal(ctx, sr, sc, er, ec)
end

inline_handlers.code_span_delimiter = conceal_node
inline_handlers.emphasis_delimiter = conceal_node

function inline_handlers.code_span(ctx, node)
  local sr, sc, er, ec = node:range()
  highlight(ctx, sr, sc, er, ec, "MdRenderCodeInline", { priority = 90 })
end

function inline_handlers.backslash_escape(ctx, node)
  local sr, sc = node:range()
  conceal(ctx, sr, sc, sr, sc + 1)
end

local entities = {
  ["&nbsp;"] = " ",
  ["&ensp;"] = " ",
  ["&emsp;"] = " ",
  ["&lt;"] = "<",
  ["&gt;"] = ">",
  ["&amp;"] = "&",
  ["&quot;"] = '"',
}

function inline_handlers.entity_reference(ctx, node)
  local char = entities[vim.treesitter.get_node_text(node, ctx.buf)]
  if char then
    local sr, sc, er, ec = node:range()
    conceal(ctx, sr, sc, er, ec, char)
  end
end

--- Keep only the `text` child of a link-like node visible.
local function link(ctx, node, text_type, icon)
  if not ctx.opts.links then
    return
  end
  local text = child_of_type(node, text_type)
  if not text then
    return
  end
  local sr, sc, er, ec = node:range()
  local tsr, tsc, ter, tec = text:range()
  conceal(ctx, sr, sc, tsr, tsc)
  conceal(ctx, ter, tec, er, ec)
  if icon and icon ~= "" then
    inline(ctx, tsr, tsc, icon, "MdRenderLink")
  end
  highlight(ctx, tsr, tsc, ter, tec, "MdRenderLink")
end

function inline_handlers.inline_link(ctx, node)
  link(ctx, node, "^link_text$", ctx.opts.icons.link)
end

function inline_handlers.full_reference_link(ctx, node)
  link(ctx, node, "^link_text$", ctx.opts.icons.link)
end

function inline_handlers.collapsed_reference_link(ctx, node)
  link(ctx, node, "^link_text$", ctx.opts.icons.link)
end

function inline_handlers.shortcut_link(ctx, node)
  -- `[!NOTE]` in a callout is parsed as a shortcut link; the quote renderer handles it
  local text = vim.treesitter.get_node_text(node, ctx.buf)
  if text:match("^%[!%a+%]$") then
    return
  end
  link(ctx, node, "^link_text$", ctx.opts.icons.link)
end

function inline_handlers.image(ctx, node)
  link(ctx, node, "^image_description$", ctx.opts.icons.image)
end

local function autolink(ctx, node)
  if not ctx.opts.links then
    return
  end
  local sr, sc, er, ec = node:range()
  conceal(ctx, sr, sc, sr, sc + 1)
  conceal(ctx, er, ec - 1, er, ec)
  local icon = ctx.opts.icons.link
  if icon and icon ~= "" then
    inline(ctx, sr, sc + 1, icon, "MdRenderLink")
  end
  highlight(ctx, sr, sc, er, ec, "MdRenderLink")
end

inline_handlers.uri_autolink = autolink
inline_handlers.email_autolink = autolink

local function walk_inline(ctx, node)
  local handler = inline_handlers[node:type()]
  if handler then
    handler(ctx, node)
  end
  for child in node:iter_children() do
    if child:named() then
      walk_inline(ctx, child)
    end
  end
end

---------------------------------------------------------------------------
-- Block elements
---------------------------------------------------------------------------

local block = {}

local function heading_line(ctx, row, hl)
  local line = ctx.lines[row + 1]
  highlight(ctx, row, 0, row, #line, hl, { priority = 80 })
  if not ctx.opts.headings.background then
    return
  end
  local bg = hl .. "Bg"
  if ctx.opts.headings.width == "full" then
    mark(ctx, row, 0, { line_hl_group = bg, priority = 80 })
    return
  end
  -- a bar as wide as the render width, not the whole (possibly ultra-wide) window
  highlight(ctx, row, 0, row, #line, bg, { priority = 79 })
  -- Neovim wraps on the raw width (concealed text still counts), so measure the raw
  -- text plus inserted virtual text; otherwise the bar spills onto a second row.
  local fill = ctx.width - D.wrap_width(ctx, row)
  if fill > 0 then
    inline(ctx, row, #line, string.rep(" ", fill), bg, 250)
  end
end

function block.atx_heading(ctx, node)
  local marker = node:child(0)
  local level = marker and tonumber(marker:type():match("^atx_h(%d)_marker$"))
  if not level then
    return
  end
  local row, sc, _, ec = marker:range()
  local hl = "MdRenderH" .. level
  local icon = ctx.opts.icons.headings[level] or ""
  local icon_hl = ctx.opts.headings.background and { hl, hl .. "Bg" } or hl
  replace(ctx, row, sc, ec, icon, icon_hl)
  heading_line(ctx, row, hl)
end

function block.setext_heading(ctx, node)
  local underline = child_of_type(node, "^setext_h%d_underline$")
  if not underline then
    return
  end
  local level = tonumber(underline:type():match("(%d)"))
  local hl = "MdRenderH" .. level
  local sr = node:range()
  local ur = underline:range()
  for row = sr, ur - 1 do
    heading_line(ctx, row, hl)
  end
  local char = level == 1 and "═" or "─"
  overlay(ctx, ur, 0, string.rep(char, ctx.width), hl)
end

local function list_depth(node)
  local depth = 0
  local p = node:parent()
  while p do
    if p:type() == "list" then
      depth = depth + 1
    end
    p = p:parent()
  end
  return depth
end

local function bullet(ctx, node)
  local row, sc, _, ec = node:range()
  local line = ctx.lines[row + 1]
  -- the marker node includes trailing whitespace; find the marker char itself
  local s = line:find("[-+*]", sc + 1)
  if not s then
    return
  end
  local col = s - 1
  local task = node:next_named_sibling()
  if task and task:type():match("^task_list_marker_") then
    -- the checkbox replaces the bullet
    conceal(ctx, row, col, row, ec)
    return
  end
  local icons = ctx.opts.icons.bullets
  local icon = icons[(list_depth(node) - 1) % #icons + 1]
  replace(ctx, row, col, col + 1, icon, "MdRenderBullet")
end

block.list_marker_minus = bullet
block.list_marker_plus = bullet
block.list_marker_star = bullet

local function ordered(ctx, node)
  local sr, sc, er, ec = node:range()
  highlight(ctx, sr, sc, er, ec, "MdRenderBullet")
end

block.list_marker_dot = ordered
block.list_marker_parenthesis = ordered

local function task(ctx, node, checked)
  local row, sc, _, ec = node:range()
  local icon = checked and ctx.opts.icons.checked or ctx.opts.icons.unchecked
  replace(ctx, row, sc, ec, icon, checked and "MdRenderChecked" or "MdRenderUnchecked")
  if checked and ctx.opts.dim_checked then
    local item = node:parent()
    local er = item and last_row(item) or row
    highlight(ctx, row, ec, er, #ctx.lines[er + 1], "MdRenderCheckedText")
  end
end

function block.task_list_marker_unchecked(ctx, node)
  task(ctx, node, false)
end

function block.task_list_marker_checked(ctx, node)
  task(ctx, node, true)
end

function block.thematic_break(ctx, node)
  local row = node:range()
  overlay(ctx, row, 0, string.rep(ctx.opts.hr, ctx.width), "MdRenderHr")
end

local function callout_for(ctx, node)
  local row = node:range()
  local line = ctx.lines[row + 1]
  local s, kind, e = line:match("^[%s>]*()%[!(%a+)%]()")
  if not kind then
    return
  end
  local def = ctx.opts.callouts[kind:lower()]
  if not def then
    return
  end
  return { row = row, sc = s - 1, ec = e - 1, def = def }
end

function block.block_quote(ctx, node)
  -- only handle the outermost quote; nested markers are found by scanning the line prefix
  if has_ancestor(node, "block_quote") then
    return
  end
  local callout = ctx.opts.callouts and callout_for(ctx, node)
  local bar_hl = callout and callout.def.hl or "MdRenderQuote"
  local sr = node:range()
  for row = sr, last_row(node) do
    local line = ctx.lines[row + 1]
    local col = 0
    while col < #line do
      local ch = line:sub(col + 1, col + 1)
      if ch == ">" then
        overlay(ctx, row, col, ctx.opts.quote, bar_hl)
      elseif ch ~= " " and ch ~= "\t" then
        break
      end
      col = col + 1
    end
  end
  if callout then
    local def = callout.def
    replace(ctx, callout.row, callout.sc, callout.ec, {
      { def.icon .. " ", def.hl },
      { def.title, def.hl .. "Title" },
    })
  end
end

local function code_label(ctx, lang)
  local chunks = {}
  if ctx.opts.code.icon then
    local ok, devicons = pcall(require, "nvim-web-devicons")
    if ok then
      local ft = vim.filetype.match({ filename = "x." .. lang }) or lang
      local icon, hl = devicons.get_icon_by_filetype(ft, { default = false })
      if icon then
        chunks[#chunks + 1] = { " " .. icon, { "MdRenderCodeLabel", hl } }
      end
    end
  end
  chunks[#chunks + 1] = { " " .. lang .. " ", "MdRenderCodeLabel" }
  return chunks
end

--- Draw a code block as a box sized to its content (not the window).
---@param fences table<integer, boolean> rows holding ``` fences (their text is hidden)
---@param label? table virt_text chunks shown at the right edge of the first code line
local function code_box(ctx, sr, er, col, first, fences, label)
  local opts = ctx.opts.code
  local pad = opts.padding or 0
  local hl = "MdRenderCode"
  local indent = vim.fn.strdisplaywidth(ctx.lines[sr + 1]:sub(1, col))

  local function width_of(row)
    if fences[row] then
      return indent
    end
    return math.max(vim.fn.strdisplaywidth(ctx.lines[row + 1]), indent)
  end

  local label_w = label and chunks_width(label) or 0
  local box = opts.min_width or 0
  for row = sr, er do
    box = math.max(box, width_of(row) - indent + pad * 2)
  end
  if label then
    box = math.max(box, width_of(first) - indent + pad + label_w + 1)
  end

  for row = sr, er do
    local line = ctx.lines[row + 1]
    if not opts.background then
      if label and row == first then
        mark(ctx, row, 0, { virt_text = label, virt_text_pos = "right_align" })
      end
    else
      local start = math.min(col, #line)
      local lead = {}
      if #line < col then
        -- blank line shorter than the block's indent
        lead[#lead + 1] = { string.rep(" ", indent - vim.fn.strdisplaywidth(line)) }
      end
      if fences[row] then
        lead[#lead + 1] = { string.rep(" ", box), hl }
        inline(ctx, row, start, lead, nil, 10)
      else
        lead[#lead + 1] = { string.rep(" ", pad), hl }
        inline(ctx, row, start, lead, nil, 10)
        if #line > start then
          highlight(ctx, row, start, row, #line, hl, { priority = 10 })
        end
        local fill = box - (width_of(row) - indent) - pad
        local tail = {}
        if label and row == first then
          tail[#tail + 1] = { string.rep(" ", fill - label_w), hl }
          vim.list_extend(tail, label)
        elseif fill > 0 then
          tail[#tail + 1] = { string.rep(" ", fill), hl }
        end
        if #tail > 0 then
          inline(ctx, row, #line, tail, nil, 250)
        end
      end
    end
  end
end

function block.fenced_code_block(ctx, node)
  local sr, sc = node:range()
  local er = last_row(node)

  local delims = {}
  local fences = {}
  for child in node:iter_children() do
    if child:type() == "fenced_code_block_delimiter" then
      delims[#delims + 1] = child
      local row, col = child:range()
      fences[row] = true
      -- hide the fence text; Neovim's bundled highlights also hide the whole line (conceal_lines)
      conceal(ctx, row, col, row, #ctx.lines[row + 1])
    end
  end
  local first = delims[1] and (delims[1]:range() + 1) or sr
  local last = delims[2] and (delims[2]:range() - 1) or er

  local label
  local info = child_of_type(node, "^info_string$")
  local lang = info and child_of_type(info, "^language$")
  local lang_name = lang and vim.treesitter.get_node_text(lang, ctx.buf)
  local status
  if lang_name == "mermaid" and first <= last and mermaid.available(ctx.opts) then
    local text = table.concat(ctx.lines, "\n", first + 1, last + 1) .. "\n"
    local drawn
    drawn, status = mermaid.render(ctx, sr, er, text, sc)
    if drawn then
      return
    end
  end
  if ctx.opts.code.label and lang and first <= last then
    label = code_label(ctx, lang_name)
    if status then
      label[#label + 1] = { status .. " ", "Comment" }
    end
  end
  code_box(ctx, sr, er, sc, first <= last and first or sr, fences, label)
end

function block.indented_code_block(ctx, node)
  local sr, sc = node:range()
  local er = last_row(node)
  while er > sr and ctx.lines[er + 1]:match("^%s*$") do
    er = er - 1
  end
  code_box(ctx, sr, er, sc, sr, {})
end

block.pipe_table = tables.render

local function walk_block(ctx, node)
  local handler = block[node:type()]
  if handler then
    handler(ctx, node)
  end
  for child in node:iter_children() do
    if child:named() then
      walk_block(ctx, child)
    end
  end
end

---------------------------------------------------------------------------

function M.clear(buf)
  if api.nvim_buf_is_valid(buf) then
    api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  end
end

function M.render(buf)
  M.clear(buf)
  local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
  if not ok or not parser then
    return false
  end
  parser:parse(true)

  local win_width
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local info = vim.fn.getwininfo(win)[1]
    local w = info.width - info.textoff
    win_width = win_width and math.min(win_width, w) or w
  end
  win_width = win_width or vim.o.columns
  local width = win_width
  local max = config.options.max_width
  if max and max > 0 then
    width = math.min(width, max)
  end

  local cursor_row
  if api.nvim_get_current_buf() == buf then
    cursor_row = api.nvim_win_get_cursor(0)[1] - 1
  end

  ---@type MdRenderCtx
  local ctx = {
    buf = buf,
    lines = api.nvim_buf_get_lines(buf, 0, -1, false),
    opts = config.options,
    width = width,
    win_width = win_width,
    cursor_row = cursor_row,
    adjust = {},
    hls = {},
    inline_roots = {},
    hidden_ranges = {},
  }

  local inline_parser = parser:children().markdown_inline
  if inline_parser then
    for _, tree in ipairs(inline_parser:trees()) do
      ctx.inline_roots[#ctx.inline_roots + 1] = tree:root()
      walk_inline(ctx, tree:root())
    end
  end

  for _, tree in ipairs(parser:trees()) do
    walk_block(ctx, tree:root())
  end
  return true, ctx.hidden_ranges
end

return M
