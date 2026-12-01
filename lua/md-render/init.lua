local api = vim.api
local config = require("md-render.config")
local render = require("md-render.render")

local M = {}

--- Per-buffer state: { enabled = bool, timer = uv_timer? }
---@type table<integer, {enabled: boolean, timer?: uv.uv_timer_t}>
local buffers = {}

local augroup = api.nvim_create_augroup("MdRender", { clear = true })

local function in_insert()
  local mode = api.nvim_get_mode().mode
  return mode:sub(1, 1) == "i" or mode:sub(1, 1) == "R"
end

--- Apply (rendered=true) or restore (rendered=false) conceal options on every window showing `buf`.
local function set_window_opts(buf, rendered)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local saved = vim.w[win].md_render_saved
    if rendered then
      if not saved then
        vim.w[win].md_render_saved = { conceallevel = vim.wo[win].conceallevel, concealcursor = vim.wo[win].concealcursor }
      end
      vim.wo[win][0].conceallevel = 2
      vim.wo[win][0].concealcursor = "nvc"
    else
      -- in insert mode show the raw source, even if the user normally conceals
      vim.wo[win][0].conceallevel = 0
      if saved then
        vim.wo[win][0].concealcursor = saved.concealcursor
      end
    end
  end
end

local function restore_window_opts(buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local saved = vim.w[win].md_render_saved
    if saved then
      vim.wo[win][0].conceallevel = saved.conceallevel
      vim.wo[win][0].concealcursor = saved.concealcursor
      vim.w[win].md_render_saved = nil
    end
  end
end

--- Show the source (used while in insert mode).
local function hide(buf)
  render.clear(buf)
  set_window_opts(buf, false)
end

--- Render the buffer, unless we are in insert mode.
local function show(buf)
  local state = buffers[buf]
  if not state or not state.enabled or not api.nvim_buf_is_valid(buf) then
    return
  end
  if in_insert() and api.nvim_get_current_buf() == buf then
    hide(buf)
    return
  end
  local ok, ranges = render.render(buf)
  if ok then
    state.ranges = ranges
    state.inside = M._range_at_cursor(buf)
    set_window_opts(buf, true)
  end
end

--- Index of the wrapped table (hidden source rows) the cursor is on, if any.
function M._range_at_cursor(buf)
  local state = buffers[buf]
  if not state or not state.ranges or api.nvim_get_current_buf() ~= buf then
    return nil
  end
  local row = api.nvim_win_get_cursor(0)[1] - 1
  for i, r in ipairs(state.ranges) do
    if row >= r[1] and row <= r[2] then
      return i
    end
  end
end

local function schedule(buf)
  local state = buffers[buf]
  if not state then
    return
  end
  if not state.timer then
    state.timer = vim.uv.new_timer()
  end
  state.timer:stop()
  state.timer:start(
    config.options.debounce,
    0,
    vim.schedule_wrap(function()
      show(buf)
    end)
  )
end

function M.attach(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  if buffers[buf] then
    return
  end
  buffers[buf] = { enabled = config.options.enabled }

  api.nvim_create_autocmd("InsertEnter", {
    group = augroup,
    buffer = buf,
    callback = function()
      if buffers[buf] and buffers[buf].enabled then
        hide(buf)
      end
    end,
  })
  api.nvim_create_autocmd("InsertLeave", {
    group = augroup,
    buffer = buf,
    callback = function()
      show(buf)
    end,
  })
  -- wrapped tables hide their source rows; show the source while the cursor is on them
  api.nvim_create_autocmd("CursorMoved", {
    group = augroup,
    buffer = buf,
    callback = function()
      local state = buffers[buf]
      if state and state.enabled and state.ranges and #state.ranges > 0 then
        if M._range_at_cursor(buf) ~= state.inside then
          show(buf)
        end
      end
    end,
  })
  api.nvim_create_autocmd({ "TextChanged", "BufWinEnter" }, {
    group = augroup,
    buffer = buf,
    callback = function()
      schedule(buf)
    end,
  })
  api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = augroup,
    buffer = buf,
    callback = function()
      M.detach(buf)
    end,
  })

  show(buf)
end

function M.detach(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local state = buffers[buf]
  if not state then
    return
  end
  if state.timer then
    state.timer:stop()
    state.timer:close()
  end
  buffers[buf] = nil
  api.nvim_clear_autocmds({ group = augroup, buffer = buf })
  render.clear(buf)
  restore_window_opts(buf)
end

function M.enable(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  if not buffers[buf] then
    M.attach(buf)
  end
  buffers[buf].enabled = true
  show(buf)
end

function M.disable(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local state = buffers[buf]
  if not state then
    return
  end
  state.enabled = false
  render.clear(buf)
  restore_window_opts(buf)
end

function M.toggle(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local state = buffers[buf]
  if state and state.enabled then
    M.disable(buf)
  else
    M.enable(buf)
  end
end

--- Re-render every attached buffer (e.g. after a config or colorscheme change).
function M.refresh()
  for buf in pairs(buffers) do
    show(buf)
  end
end

M._setup_done = false

---@param opts? MdRenderConfig
function M.setup(opts)
  M._setup_done = true
  config.set(opts)
  require("md-render.highlights").setup()

  local setup_group = api.nvim_create_augroup("MdRenderSetup", { clear = true })
  api.nvim_create_autocmd("FileType", {
    group = setup_group,
    pattern = config.options.filetypes,
    callback = function(ev)
      M.attach(ev.buf)
    end,
  })
  api.nvim_create_autocmd("ColorScheme", {
    group = setup_group,
    callback = function()
      require("md-render.highlights").setup()
    end,
  })
  api.nvim_create_autocmd("VimResized", {
    group = setup_group,
    callback = function()
      M.refresh()
    end,
  })
  api.nvim_create_autocmd("WinResized", {
    group = setup_group,
    callback = function()
      for _, win in ipairs(vim.v.event.windows or {}) do
        if api.nvim_win_is_valid(win) then
          schedule(api.nvim_win_get_buf(win))
        end
      end
    end,
  })

  -- pick up markdown buffers that were opened before setup ran
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.tbl_contains(config.options.filetypes, vim.bo[buf].filetype) then
      M.attach(buf)
    end
  end
  M.refresh()
end

return M
