-- Right Command as a layer key (not a Command modifier).
--
-- While enabled and Right Cmd is held (Left Cmd up):
--   * keys in `layer` are rewritten in place (h/j/k/l -> arrows); Shift/Alt/Ctrl
--     held alongside pass through, so Shift+RCmd+h selects left, Alt+RCmd+h jumps a word
--   * Space sends Ctrl-Opt-Shift-Cmd-Space (Spotlight; see onetimesetup_osx)
--   * every other key is swallowed: Right Cmd never acts as Command
-- Left Cmd is untouched (Cmd+H still hides the app).
--
-- No tap/hold timing: the layer is active exactly while the key is physically held.
-- Rewriting the event in place (rather than posting new ones) keeps key repeat and
-- key-up pairing native. Toggle: Hyper (Ctrl+Cmd+Space) -> r.

local log = hs.logger.new('RightCmdLayer')
local obj = {}

local masks = hs.eventtap.event.rawFlagMasks
local types = hs.eventtap.event.types
local kc = hs.keycodes.map

-- Bits stripped from a rewritten event so the target app sees no Command.
local CMD_BITS = masks.command | masks.deviceRightCommand | masks.deviceLeftCommand
-- Bits real arrow-key events carry; some apps (Cocoa text views) look for them.
local ARROW_BITS = masks.secondaryFn | masks.numericPad

-- The hyper chord: bound to system shortcuts nobody types by hand.
local HYPER_MODS = {'ctrl', 'alt', 'shift', 'cmd'}
local HYPER_BITS = masks.control | masks.alternate | masks.shift

-- keycode -> {keycode = target, raw = extra raw flag bits}  (rewritten in place)
--         or {action = fn}  (key swallowed; fn runs once per press, not on repeat)
local layer = {
    [kc.h] = {keycode = kc.left,  raw = ARROW_BITS},
    [kc.j] = {keycode = kc.down,  raw = ARROW_BITS},
    [kc.k] = {keycode = kc.up,    raw = ARROW_BITS},
    [kc.l] = {keycode = kc.right, raw = ARROW_BITS},
    -- Spotlight: onetimesetup_osx (lgreen_onetimesetup_macos_spotlight_hotkey) binds
    -- "Show Spotlight search" to Ctrl-Opt-Shift-Cmd-Space; Alfred keeps Cmd-Space.
    [kc.space] = {action = function() hs.eventtap.keyStroke(HYPER_MODS, 'space') end},
}
obj.layer = layer

-- Keys whose keyDown we rewrote/swallowed: their keyUp gets the same treatment even
-- if Right Cmd was released in between (avoids a stray keyUp for a key never "down").
local rewritten = {}
local swallowed = {}

local function right_cmd_only(raw)
    return (raw & masks.deviceRightCommand) ~= 0 and (raw & masks.deviceLeftCommand) == 0
end

local function rewrite(evt, target)
    evt:setKeyCode(target.keycode)
    evt:rawFlags((evt:rawFlags() & ~CMD_BITS) | target.raw)
end

local function on_key(evt)
    local code = evt:getKeyCode()
    local is_down = evt:getType() == types.keyDown

    if not is_down then
        if rewritten[code] then
            local target = rewritten[code]
            rewritten[code] = nil
            rewrite(evt, target)
            return false
        end
        if swallowed[code] then
            swallowed[code] = nil
            return true
        end
    end

    local raw = evt:rawFlags()
    if not right_cmd_only(raw) then
        return false
    end
    -- Our own posted hyper chord (an `action`) passes through, even if the posted
    -- event inherits the still-held Right Cmd bit; else it would loop.
    if (raw & HYPER_BITS) == HYPER_BITS then
        return false
    end

    local target = layer[code]
    if target and target.action then
        if is_down then
            swallowed[code] = true
            if evt:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) == 0 then
                -- Post outside the tap callback: keyStroke blocks between down and up.
                hs.timer.doAfter(0, target.action)
            end
        end
        return true
    end
    if target then
        if is_down then rewritten[code] = target end
        rewrite(evt, target)
        return false
    end

    if is_down then swallowed[code] = true end
    log.d(string.format('swallowed unmapped RCmd+keycode %d', code))
    return true
end

local tap = hs.eventtap.new({types.keyDown, types.keyUp}, on_key)

obj.enable = function()
    tap:start()
    log.i('RightCmdLayer: enabled')
end

obj.disable = function()
    tap:stop()
    rewritten, swallowed = {}, {}
    log.i('RightCmdLayer: disabled')
end

obj.isEnabled = function() return tap:isEnabled() end

obj.toggle = function()
    if tap:isEnabled() then
        obj.disable()
        hs.alert.show('Right-Cmd layer: Disabled')
    else
        obj.enable()
        hs.alert.show('Right-Cmd layer: Enabled')
    end
end

obj.enable()

return obj
