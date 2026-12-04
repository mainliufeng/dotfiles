-- Load only the distro-packaged module. Its loader checks the compositor ABI.
local library = "/usr/lib/cua/hyprland/cua-hyprland-plugin.so"
local file = io.open(library, "rb")
if not file then return end
file:close()
local function loaded()
  for _, plugin in ipairs(hl.get_loaded_plugins()) do
    if plugin.name == "cua-hyprland-plugin" then return true end
  end
  return false
end
if not loaded() then hl.plugin.load(library) end
if loaded() then hl.config({plugin = {cua = {enabled = true}}}) end
