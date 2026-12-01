if vim.g.loaded_md_render then
  return
end
vim.g.loaded_md_render = true

vim.api.nvim_create_user_command("MdRender", function(cmd)
  local md = require("md-render")
  local action = cmd.fargs[1] or "toggle"
  if action == "enable" then
    md.enable(0)
  elseif action == "disable" then
    md.disable(0)
  elseif action == "toggle" then
    md.toggle(0)
  elseif action == "refresh" then
    md.refresh()
  elseif action == "preview" then
    require("md-render.mermaid").preview(require("md-render.config").options)
  else
    vim.notify("MdRender: unknown action " .. action, vim.log.levels.ERROR)
  end
end, {
  nargs = "?",
  desc = "Toggle markdown rendering in the current buffer",
  complete = function()
    return { "toggle", "enable", "disable", "refresh", "preview" }
  end,
})

-- Work out of the box without an explicit setup() call. If the user calls
-- setup() themselves (e.g. via lazy.nvim `opts`), that call wins.
vim.schedule(function()
  local md = require("md-render")
  if not md._setup_done then
    md.setup()
  end
end)
