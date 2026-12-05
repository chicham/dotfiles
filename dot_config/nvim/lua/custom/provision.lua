-- Headless provisioning, run by .chezmoiscripts/run_onchange_after_sync-nvim-plugins.sh.tmpl.
--
-- Two things install themselves in the background on an nvim start: the
-- difftastic.nvim library and the nvim-treesitter parsers. A short-lived
-- headless nvim exits first and kills them half done, so a fresh machine kept
-- failing `review` with "Still downloading". M.wait() keeps one nvim alive
-- until both are done.
local M = {}

-- Block until the difftastic library is ready or failed.
local function difftastic()
  local ok = pcall(function()
    require("lazy").load({ plugins = { "difftastic.nvim" } })
  end)
  if not ok then
    return
  end
  local has, binary = pcall(require, "difftastic-nvim.binary")
  if not has then
    return
  end
  vim.wait(180000, function()
    return binary.state ~= "downloading" and binary.state ~= "building"
  end, 500)
end

-- Block until no new parser has appeared for `quiet` seconds.
local function parsers(quiet)
  local has, ts = pcall(require, "nvim-treesitter")
  if not has then
    return
  end
  local last, still = -1, 0
  vim.wait(600000, function()
    local n = #ts.get_installed()
    still = (n == last) and still + 1 or 0
    last = n
    return still >= quiet
  end, 1000)
end

function M.wait()
  difftastic()
  parsers(20)
end

return M
