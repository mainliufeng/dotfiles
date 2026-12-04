-- Exercise the real V5 callbacks without changing the current desktop.
local source, state = assert(arg[1]), assert(arg[2])
package.preload["default.hypr.paths"] = function() return {state_home=state} end
local function noop() end
local function dispatcher(label)
    return function(spec) return label, spec end
end
local ws, special, bindings, last = {id=7,tiled_layout="master"}, nil, {}, ""
local commands = {}
local window = {workspace=ws, floating=false, fullscreen=0}
local mode, deck, direction = "master", false, nil
hl = {
    config=noop, unbind=noop, define_submap=noop, exec_cmd=function(cmd) commands[#commands+1]=cmd end,
    get_workspaces=function() return {ws} end,
    get_active_special_workspace=function() return special end,
    get_active_workspace=function() return ws end,
    get_active_window=function() return window end,
    get_loaded_plugins=function() return {{name="hyprbars"}} end,
    dispatch=function(d) last=d end,
    dsp=setmetatable({
        window=setmetatable({}, {__index=function(_, k) return dispatcher(k) end}),
        workspace=setmetatable({}, {__index=function(_, k) return dispatcher(k) end}),
    }, {__index=function(_, k) return dispatcher(k) end}),
}
o = {
    rebind=function(chord, _, cb) bindings[chord]=cb end,
    bind=noop, launch_terminal=noop,
    shell_succeeds=function(cmd) return os.execute(cmd)==true end,
    workspace_mode=function(spec)
        assert(spec.workspace=="7")
        mode=spec.mode
        if mode~="floating" then ws.tiled_layout=mode end
    end,
}
FengDeck = {
    active=function(id) return id==7 and deck end,
    start=function() assert(mode=="master"); deck=true; return true end,
    stop=function(id) assert(id==7); deck=false end,
    cycle=function(dir) assert(deck); direction=dir end,
}
dofile(source)
local T, J, K = bindings["SUPER + T"], bindings["SUPER + J"], bindings["SUPER + K"]
J(); assert(last=="layout")
T(); assert(mode=="master" and deck and DotfilesCurrentLayout(7)=="cascade")
assert(io.open(state .. "/omarchy/workspace-layouts/7.lua", "r")==nil,
       "Entering Cascade must not save or rewrite the watched workspace layout.")
J(); assert(direction==1)
K(); assert(direction==-1)
special={id=-99}; J(); assert(direction==-1 and last=="focus")
T(); assert(deck and mode=="master")
special=nil
T(); assert(mode=="scrolling" and not deck and DotfilesCurrentLayout(7)=="scrolling")
J(); assert(last=="focus")
T(); assert(mode=="floating" and not deck and DotfilesCurrentLayout(7)=="floating")
K(); assert(last=="focus")
T(); assert(mode=="master" and not deck)
J(); assert(last=="layout")
T(); assert(mode=="master" and deck and DotfilesCurrentLayout(7)=="cascade")
assert(DotfilesCycleLayout==T)
assert(#commands>0)
for _,cmd in ipairs(commands) do assert(not cmd:find("notification",1,true),cmd) end
print("Layout keys: PASS (Master / Cascade / Scrolling / Floating, no mode write entering Cascade)")
