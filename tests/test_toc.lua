-- Every file the .toc names must exist, or the addon breaks (or shows a
-- question mark for its icon) in game.
local T = dofile("tests/check.lua")
local name = assert(io.popen("ls *.toc")):read("*l")
local addon = name:gsub("%.toc$", "")
local files, interface = 0, nil
for raw in io.lines(name) do
  local line = raw:gsub("\r$", ""):gsub("%s+$", "")
  local icon = line:match("^## IconTexture:%s*(.+)")
  local file = line ~= "" and not line:find("^#") and line:gsub("\\", "/") or nil
  interface = interface or line:match("^## Interface:%s*(%d+)")
  if icon then
    local own = icon:match("^Interface\\AddOns\\" .. addon .. "\\(.+)")
    if own then file = own:gsub("\\", "/") end
  end
  if file then
    files = files + 1
    local f = io.open(file, "rb")
    T.check(f ~= nil, file .. " exists")
    if f then f:close() end
  end
end
T.check(files > 0, "the .toc lists files")
T.check(interface ~= nil, "the .toc has an Interface number")
T.done()
