-- Git signs in the file list (installed by the runtimes step).
local ok, git = pcall(require, "git")
if ok then git:setup({ order = 1500 }) end

-- rexdev File Tree: keep yazi inside REXDEV_YAZI_ROOT (~/.config/rex/init.lua).
local root = os.getenv("REXDEV_YAZI_ROOT")
if root and root ~= "" and root ~= "/" then
  root = root:gsub("/+$", "")
  ps.sub("cd", function()
    local cwd = tostring(cx.active.current.cwd)
    if cwd:find("^%a+://") then return end
    if cwd ~= root and cwd:sub(1, #root + 1) ~= root .. "/" then
      ya.emit("cd", { root })
    end
  end)
end
