-- Keyboard: one event tap, one picture of the modifiers. Replaces RightCmdLayer + ControlTapToEscape.
--
-- Right ⌘ is a combo key, not Command (invisible to every app and tap after ours):
--   hold + h/j/k/l   -> real arrows, rewritten in place; ⇧ ⌥ ⌃ and Left ⌘ combine
--                       (⌃← switches Space, ⌥← word, ⌘← line start, ⇧ selects)
--   hold + other key -> Hyper (⌃⌥⇧⌘) + that key, e.g. Right ⌘+Space = Spotlight
--   tap alone        -> the leader menu (HyperMode; ⌃⌘Space still works)
-- Ctrl tapped alone (< CTRL_TAP_MAX) -> Escape. Modifier events are observed, never dropped.
-- A remote-desktop / VM app in front -> everything passes through: the remote runs its own setup.
-- Watchdog: re-enables the tap if macOS disables it, and re-heads it (newest tap runs first)
-- so it stays ahead of taps other apps start later (KeyCastr, BetterCmdTab, …).
--
-- Toggles (HyperMode): r = layer, t = ctrl->escape. See keybinding-system notes in CLAUDE.md.

local log = hs.logger.new('Keyboard', 'info')
local ev = hs.eventtap.event
local types, props, masks = ev.types, ev.properties, ev.rawFlagMasks
local kc = hs.keycodes.map

local obj = {}

local TAG = 0x4C474B42          -- eventSourceUserData on events we post: they pass untouched
local TAP_MAX = 0.30            -- Right ⌘ down→up faster than this, nothing else pressed = tap
local CTRL_TAP_MAX = 0.50       -- Ctrl held longer than this sends no Escape
local REHEAD_EVERY = 30         -- seconds between idle re-heads
local WATCH_EVERY = 2           -- seconds between tap health checks

local RCMD = kc.rightcmd
local ARROW_BITS = masks.secondaryFn | masks.numericPad   -- real arrow events carry these
local OTHER_MODS = masks.shift | masks.alternate | masks.command
local HYPER = {'ctrl', 'alt', 'shift', 'cmd'}
local ARROWS = {[kc.h] = kc.left, [kc.j] = kc.down, [kc.k] = kc.up, [kc.l] = kc.right}

-- Apps whose window is a remote desktop or VM: keys pass straight through to them.
local REMOTE = {
    ['Screen Sharing'] = true, ['Windows App'] = true, ['Microsoft Remote Desktop'] = true,
    ['Parallels Desktop'] = true, ['Parallels Mac VM'] = true, ['Windows 11'] = true,
    ['macOS 12 VM'] = true, ['VirtualBox VM'] = true, ['NoMachine'] = true,
    ['Remotix'] = true, ['Geforce Now'] = true, ['GeForceNOW'] = true,
}
obj.remoteApps = REMOTE

local features = {layer = true, ctrlEscape = false}  -- ctrl->escape starts off, as before
local state = {
    rcmd = false, rcmdAt = 0, rcmdUsed = false,
    ctrl = false, ctrlArmed = false, ctrlAt = 0,
    rewritten = {},   -- keycode -> arrow keycode: its keyUp gets the same rewrite
    hyper = {},       -- keycodes sent as Hyper: their keyUp is sent as Hyper too
    passthrough = false,
    secure = false,
}
local leader = nil
local tap

local function now() return hs.timer.secondsSinceEpoch() end

-- Remove Right ⌘ from flags; keep Command only if Left ⌘ is down.
local function stripRightCmd(raw)
    raw = raw & ~masks.deviceRightCommand
    if (raw & masks.deviceLeftCommand) == 0 then raw = raw & ~masks.command end
    return raw
end

-- Swappable so tests/Keyboard_test.lua can record instead of typing real keys.
obj.poster = function(mods, code, down, isRepeat)
    local e = ev.newKeyEvent(mods, code, down)
    e:setProperty(props.eventSourceUserData, TAG)
    if isRepeat then e:setProperty(props.keyboardEventAutorepeat, 1) end
    e:post()
end
obj.defer = function(fn) hs.timer.doAfter(0, fn) end   -- run outside the tap callback
local function post(...) return obj.poster(...) end

local function onFlags(e, raw)
    local t = now()
    if features.layer and e:getKeyCode() == RCMD then
        if (raw & masks.deviceRightCommand) ~= 0 then
            state.rcmd, state.rcmdAt, state.rcmdUsed = true, t, false
        else
            state.rcmd = false
            if not state.rcmdUsed and t - state.rcmdAt < TAP_MAX and leader then
                obj.defer(leader)
            end
        end
        state.ctrlArmed = false
        return true                          -- Right ⌘ never reaches anyone else
    end

    if state.rcmd then
        state.rcmdUsed = true
        raw = stripRightCmd(raw)
        e:rawFlags(raw)
    end

    if features.ctrlEscape then
        local ctrl = (raw & masks.control) ~= 0
        local others = raw & OTHER_MODS
        if ctrl ~= state.ctrl then
            if ctrl and others == 0 then
                state.ctrlArmed, state.ctrlAt = true, t
            elseif not ctrl and state.ctrlArmed and others == 0 and t - state.ctrlAt < CTRL_TAP_MAX then
                post({}, 'escape', true)
                post({}, 'escape', false)
                log.d('ctrl tap -> escape')
                state.ctrlArmed = false
            else
                state.ctrlArmed = false
            end
        else
            state.ctrlArmed = false          -- another modifier changed: not a lone tap
        end
        state.ctrl = ctrl
    end
    return false                             -- observed, never dropped
end

local function onKey(e, down, raw)
    local code = e:getKeyCode()
    if down then state.ctrlArmed = false end

    if not down then                         -- keyUp follows whatever its keyDown became
        local arrow = state.rewritten[code]
        if arrow then
            state.rewritten[code] = nil
            e:setKeyCode(arrow)
            e:rawFlags(stripRightCmd(raw) | ARROW_BITS)
            return false
        end
        if state.hyper[code] then
            state.hyper[code] = nil
            post(HYPER, code, false)
            return true
        end
    end

    if not (features.layer and state.rcmd) then return false end
    state.rcmdUsed = true

    local arrow = ARROWS[code]
    if arrow then
        if down then state.rewritten[code] = arrow end
        e:setKeyCode(arrow)
        e:rawFlags(stripRightCmd(raw) | ARROW_BITS)
        return false
    end
    if down then
        state.hyper[code] = true
        post(HYPER, code, true, e:getProperty(props.keyboardEventAutorepeat) ~= 0)
        return true
    end
    e:rawFlags(stripRightCmd(raw))           -- keyUp of a key pressed before Right ⌘
    return false
end

local function onEvent(e)
    if e:getProperty(props.eventSourceUserData) == TAG then return false end
    local t = e:getType()
    local raw = e:rawFlags()
    local pending = next(state.rewritten) ~= nil or next(state.hyper) ~= nil
    if state.passthrough and not pending and not state.rcmd then return false end
    if t == types.flagsChanged then return onFlags(e, raw) end
    if t == types.keyDown or t == types.keyUp then return onKey(e, t == types.keyDown, raw) end
    -- mouse button: not a tap of anything; strip Right ⌘ so Right ⌘+click is a plain click
    state.ctrlArmed = false
    if state.rcmd then
        state.rcmdUsed = true
        e:rawFlags(stripRightCmd(raw))
    end
    return false
end
obj._onEvent, obj._state = onEvent, state   -- for tests via `hs -c`

local function running() return features.layer or features.ctrlEscape end
local function idle()
    return not state.rcmd and next(state.rewritten) == nil and next(state.hyper) == nil
end

local function newTap()
    return hs.eventtap.new({types.keyDown, types.keyUp, types.flagsChanged,
        types.leftMouseDown, types.rightMouseDown, types.otherMouseDown}, onEvent)
end

local function sync()
    if running() then
        if not tap:isEnabled() then tap:start() end
    else
        tap:stop()
        state.rcmd, state.ctrlArmed = false, false
        state.rewritten, state.hyper = {}, {}
    end
end

-- Stop + start puts our tap at the head of the chain again (newest tap runs first).
local function rehead(reason)
    if not running() then return end
    if not idle() then hs.timer.doAfter(1, function() rehead(reason) end); return end
    tap:stop(); tap:start()
    log.d('re-headed: ' .. reason)
end
obj.rehead = rehead

local function setPassthrough(app)
    local name = app and app:name()
    local on = name ~= nil and REMOTE[name] == true
    if on ~= state.passthrough then
        state.passthrough = on
        log.i((on and 'pass-through on: ' or 'pass-through off: ') .. tostring(name))
    end
end

obj.appWatcher = hs.application.watcher.new(function(name, event, app)
    if event == hs.application.watcher.activated then
        setPassthrough(app)
    elseif event == hs.application.watcher.launched then
        hs.timer.doAfter(2, function() rehead('launched ' .. tostring(name)) end)
    end
end)

obj.watchdog = hs.timer.new(WATCH_EVERY, function()
    if running() and not tap:isEnabled() then
        tap:start()
        log.i('tap was disabled by macOS (timeout?): re-enabled')
    end
    local secure = hs.eventtap.isSecureInputEnabled()
    if secure ~= state.secure then
        state.secure = secure
        log.i(secure and 'Secure Input on: no tap sees keys until it ends'
                      or 'Secure Input off')
    end
end)

obj.reheadTimer = hs.timer.new(REHEAD_EVERY, function() rehead('periodic') end)

local function feature(key, label)
    local f = {}
    f.isEnabled = function() return features[key] end
    f.enable = function() features[key] = true; sync(); log.i(label .. ': enabled') end
    f.disable = function() features[key] = false; sync(); log.i(label .. ': disabled') end
    f.toggle = function()
        if features[key] then f.disable() else f.enable() end
        hs.alert.show(label .. ': ' .. (features[key] and 'Enabled' or 'Disabled'))
    end
    return f
end
obj.layer = feature('layer', 'Right-Cmd layer')
obj.ctrlEscape = feature('ctrlEscape', 'Control-to-Escape')

obj.setLeader = function(fn) leader = fn end
obj.getLeader = function() return leader end

tap = newTap()
setPassthrough(hs.application.frontmostApplication())
sync()
obj.appWatcher:start()
obj.watchdog:start()
obj.reheadTimer:start()

return obj
