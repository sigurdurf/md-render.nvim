-- Headless tests: nvim --headless -u NONE -l tests/run.lua (from the plugin root)
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.cmd("runtime plugin/md-render.lua")

local md = require("md-render")
local ns = require("md-render.render").ns
md.setup({ mermaid = { command = { root .. "/tests/fake-mermaid.sh" } } })

local failures = 0
local function check(name, cond)
  if not cond then
    failures = failures + 1
    io.write("  FAIL: " .. name .. "\n")
  end
end

local function marks(buf)
  return vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
end

local function has_virt(buf, text)
  for _, m in ipairs(marks(buf)) do
    for _, chunk in ipairs(m[4].virt_text or {}) do
      if chunk[1]:find(text, 1, true) then
        return true
      end
    end
  end
  return false
end

local lines = {
  "# Title",
  "",
  "- item with `code` and **bold** and [a link](https://example.com)",
  "  - [ ] todo",
  "  - [x] done",
  "",
  "> quote",
  "",
  "---",
  "",
  "```lua",
  "print(1)",
  "```",
  "",
  "| a | b |",
  "|---|---|",
  "| **bold** | 2 |",
  "",
  "> [!NOTE]",
  "> callout",
}

local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
vim.bo[buf].filetype = "markdown"

local opts = require("md-render.config").options

check("renders extmarks", #marks(buf) > 0)
check("heading icon", has_virt(buf, opts.icons.headings[1]))
check("bullet icon", has_virt(buf, opts.icons.bullets[1]))
check("unchecked icon", has_virt(buf, opts.icons.unchecked))
check("checked icon", has_virt(buf, opts.icons.checked))
check("code label", has_virt(buf, " lua "))
check("hr", has_virt(buf, opts.hr .. opts.hr .. opts.hr))
check("quote", has_virt(buf, opts.quote))
-- column 1 is as wide as the visible "bold" (4), not the raw "**bold**" (8)
check("table delimiter sized to visible text", has_virt(buf, "├──────┼───┤"))
check("table top border", has_virt(buf, "┌──────┬───┐") or (function()
  for _, m in ipairs(marks(buf)) do
    for _, l in ipairs(m[4].virt_lines or {}) do
      if l[1][1]:find("┌──────┬───┐", 1, true) then
        return true
      end
    end
  end
end)())
check("callout title", has_virt(buf, "Note"))
check("conceallevel set", vim.wo.conceallevel == 2)

-- entering insert mode shows the source
vim.api.nvim_exec_autocmds("InsertEnter", { buffer = buf })
check("insert clears extmarks", #marks(buf) == 0)
check("insert conceallevel 0", vim.wo.conceallevel == 0)

vim.api.nvim_exec_autocmds("InsertLeave", { buffer = buf })
check("leave re-renders", #marks(buf) > 0)
check("leave conceallevel 2", vim.wo.conceallevel == 2)

md.disable(buf)
check("disable clears", #marks(buf) == 0)
check("disable restores conceallevel", vim.wo.conceallevel == 0)

md.enable(buf)
check("enable renders", #marks(buf) > 0)

-- a table wider than the window is redrawn as wrapped virtual lines
local wide = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(wide)
vim.api.nvim_buf_set_lines(wide, 0, -1, false, {
  "intro",
  "",
  "| Name | Description |",
  "|---|---|",
  "| x | " .. string.rep("some long **prose** in a cell ", 12) .. "|",
  "",
  "outro",
})
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.bo[wide].filetype = "markdown"

local function wrapped_state(b)
  local hidden, vlines = 0, 0
  for _, m in ipairs(marks(b)) do
    if m[4].conceal_lines then
      hidden = hidden + 1
    end
    vlines = vlines + #(m[4].virt_lines or {})
  end
  return hidden, vlines
end

local hidden, vlines = wrapped_state(wide)
check("wide table hides its 3 source rows", hidden == 3)
check("wide table wraps into many virtual lines", vlines > 6)

-- cursor onto the table shows its source
vim.api.nvim_win_set_cursor(0, { 5, 0 })
vim.api.nvim_exec_autocmds("CursorMoved", { buffer = wide })
hidden = wrapped_state(wide)
check("cursor on wide table reveals source", hidden == 0)
vim.api.nvim_win_set_cursor(0, { 7, 0 })
vim.api.nvim_exec_autocmds("CursorMoved", { buffer = wide })
hidden = wrapped_state(wide)
check("cursor leaving wide table hides source again", hidden == 3)

-- mermaid blocks are replaced by the renderer's output once it arrives
local mm = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(mm)
vim.api.nvim_buf_set_lines(mm, 0, -1, false, {
  "intro", "", "```mermaid", "graph LR", "  A --> B", "```", "", "```mermaid", "fail", "```", "", "outro",
})
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.bo[mm].filetype = "markdown"
check("mermaid shows pending status", has_virt(mm, "rendering"))
local drawn = vim.wait(3000, function()
  return (wrapped_state(mm)) == 4 and has_virt(mm, "error")
end, 20)
check("mermaid diagram replaces block", drawn)
local _, vl = wrapped_state(mm)
check("mermaid diagram has 3 lines", vl == 3)
vim.api.nvim_win_set_cursor(0, { 4, 0 })
vim.api.nvim_exec_autocmds("CursorMoved", { buffer = mm })
check("cursor on mermaid block reveals source", (wrapped_state(mm)) == 0)

-- :MdRender preview opens the diagram under the cursor in a float
vim.api.nvim_win_set_cursor(0, { 5, 0 })
vim.cmd("MdRender preview")
local float = vim.api.nvim_get_current_win()
check("preview opens a float", vim.api.nvim_win_get_config(float).relative == "editor")
check("preview shows the diagram", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:find("┌───┐", 1, true) ~= nil)
check("preview does not wrap", vim.wo[float].wrap == false)
vim.cmd("close")

-- a table wider than half the window still renders aligned in place
-- (the delimiter row used to count twice towards the wrap width)
local half = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(half)
local cols = vim.o.columns
vim.api.nvim_buf_set_lines(half, 0, -1, false, {
  "intro",
  "| a | " .. string.rep("b", math.floor(cols * 0.6) - 8) .. " |",
  "|---|" .. string.rep("-", math.floor(cols * 0.6) - 6) .. "|",
  "| 1 | 2 |",
  "outro",
})
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.bo[half].filetype = "markdown"
check("table wider than half the window stays aligned", (wrapped_state(half)) == 0)

if failures > 0 then
  io.write(failures .. " failure(s)\n")
  os.exit(1)
end
io.write("ok\n")
