-- Do not change the default layout, animation settings, or key bindings.
local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
FengDeck = dofile(root .. "/fengdeck.lua").setup({})
