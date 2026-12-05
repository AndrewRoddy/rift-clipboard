-- Yanks go to the system clipboard, like Neovim's clipboard=unnamedplus.
--
-- Every yank rift makes (`yy`, `yiw`, Visual `y`, counts, ...) raises a
-- TextYank event with the text, and this plugin copies that text to the
-- system clipboard.
--
-- The other way round: text copied outside rift is added to rift's
-- clipboard ring, so `p` / `P` paste it like a yank. rift can't be told
-- when the system clipboard changes, so it's checked every `poll_ms` and
-- whenever the terminal regains focus. Text ending in a line break pastes
-- as whole lines, as in Neovim.
local M = {
  name = "rift-clipboard",
  version = "0.2.0",
  api_level = 1,
  options = {
    report = { type = "integer", default = 2, desc = "Show \"N lines yanked\" for yanks of more lines than this" },
    paste = { type = "boolean", default = true, desc = "Make text copied outside rift paste with p / P" },
    poll_ms = { type = "integer", default = 250, desc = "How often to check the system clipboard, in ms" },
  },
}

-- Texts this plugin put on the system clipboard, oldest first. When the
-- clipboard shows one of them, it's our own copy coming back, not
-- something copied outside rift.
local own = {}
local MAX_OWN = 20

-- The clipboard text last seen, so each outside copy is taken once.
local last_seen

-- An outside copy this plugin just added to the ring. Its TextYank comes
-- once rift has applied the yank, and isn't copied straight back.
local importing

local function normalize(text)
  return (text:gsub("\r\n", "\n"))
end

local function line_count(text)
  local _, n = text:gsub("\n", "")
  return n
end

function M.copy_to_system(text)
  own[#own + 1] = text
  while #own > MAX_OWN do table.remove(own, 1) end
  last_seen = text
  local ok, err = pcall(rift.clipboard.system.set, text)
  if not ok then rift.notify("clipboard: " .. tostring(err), "error") end
end

local function on_yank(ev, report)
  local text = ev.text
  if importing and (text == importing or text .. "\n" == importing) then
    importing = nil
    return
  end
  -- Linewise text ends in a line break, as Neovim puts it on the clipboard.
  if ev.kind == "line" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  M.copy_to_system(text)
  if ev.kind == "line" then
    local n = line_count(text)
    if n > report then rift.notify(n .. " lines yanked", "info", { id = "rift-clipboard" }) end
  end
end

-- Take text copied outside rift into the ring.
function M.check_system()
  local ok, text = pcall(rift.clipboard.system.get)
  if not ok or not text or text == "" then return end
  text = normalize(text)
  if text == last_seen then return end
  last_seen = text
  for i = #own, 1, -1 do
    if own[i] == text then
      -- Our own copy. Anything older can't come back any more.
      for _ = 1, i do table.remove(own, 1) end
      return
    end
  end
  importing = text
  local ok2, err = pcall(rift.clipboard.yank, text)
  if not ok2 then rift.notify("clipboard: " .. tostring(err), "error") end
end

function M.setup(opts)
  rift.event.on("TextYank", function(ev) on_yank(ev, opts.report) end)
  if opts.paste then
    -- Whatever is on the clipboard when rift starts counts as copied
    -- outside, so `p` pastes it straight away.
    M.check_system()
    rift.timer.start(math.max(opts.poll_ms, 50), M.check_system, { ["repeat"] = true })
    rift.event.on("FocusGained", M.check_system)
  end
end

return M
