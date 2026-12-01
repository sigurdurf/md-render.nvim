local api = vim.api

local M = {}

local function color(name, attr)
  local ok, hl = pcall(api.nvim_get_hl, 0, { name = name, link = false })
  if ok and hl then
    return hl[attr]
  end
end

local function blend(fg, bg, alpha)
  local function channel(c, shift)
    return bit.band(bit.rshift(c, shift), 0xff)
  end
  local out = 0
  for _, shift in ipairs({ 16, 8, 0 }) do
    local v = math.floor(channel(fg, shift) * alpha + channel(bg, shift) * (1 - alpha) + 0.5)
    out = out + bit.lshift(v, shift)
  end
  return out
end

local function normal_colors()
  local dark = vim.o.background == "dark"
  local bg = color("Normal", "bg") or (dark and 0x1e1e1e or 0xffffff)
  local fg = color("Normal", "fg") or (dark and 0xd0d0d0 or 0x202020)
  return fg, bg
end

local function set(name, val)
  val.default = true
  api.nvim_set_hl(0, name, val)
end

function M.setup()
  local fg, bg = normal_colors()

  for i = 1, 6 do
    local heading = "@markup.heading." .. i .. ".markdown"
    set("MdRenderH" .. i, { link = heading })
    local hfg = color(heading, "fg") or color("Title", "fg")
    if hfg then
      set("MdRenderH" .. i .. "Bg", { bg = blend(hfg, bg, 0.15) })
    else
      set("MdRenderH" .. i .. "Bg", { link = "CursorLine" })
    end
  end

  local code_bg = blend(fg, bg, 0.07)
  set("MdRenderCode", { bg = code_bg })
  set("MdRenderCodeInline", { bg = code_bg })
  set("MdRenderCodeLabel", { link = "@label" })
  set("MdRenderBullet", { link = "@markup.list" })
  set("MdRenderUnchecked", { link = "@markup.list.unchecked" })
  set("MdRenderChecked", { link = "@markup.list.checked" })
  set("MdRenderCheckedText", { link = "Comment" })
  set("MdRenderQuote", { link = "@markup.quote" })
  set("MdRenderHr", { link = "@punctuation.special" })
  set("MdRenderTable", { link = "@punctuation.special" })
  set("MdRenderTableHead", { fg = color("@markup.heading", "fg") or color("Title", "fg"), bold = true })
  set("MdRenderLink", { link = "@markup.link.label" })
  set("MdRenderMermaid", { link = "@punctuation.special" })
  set("MdRenderMermaidText", { link = "Normal" })

  for name, diag in pairs({
    Note = "DiagnosticInfo",
    Tip = "DiagnosticOk",
    Important = "DiagnosticHint",
    Warning = "DiagnosticWarn",
    Caution = "DiagnosticError",
  }) do
    set("MdRender" .. name, { link = diag })
    set("MdRender" .. name .. "Title", { fg = color(diag, "fg"), bold = true })
  end
end

return M
