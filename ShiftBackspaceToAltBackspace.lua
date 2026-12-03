-- Maps Shift-Backspace and Ctrl-Backspace to Alt-Backspace (backward-kill-word)
-- This allows backward word deletion using a more convenient key combination.
-- Ctrl-Backspace moved here from Karabiner (retired 2026-12-02: not allowed on the work Mac).

local log = hs.logger.new('ShiftBackspaceToAltBackspace')

local function on_keydown(evt)
    local keycode = evt:getKeyCode()
    local flags = evt:getFlags()

    -- Check if this is Shift-Backspace or Ctrl-Backspace (exactly one of the two)
    -- Backspace keycode is 51
    local shift_only = flags.shift and not flags.ctrl
    local ctrl_only = flags.ctrl and not flags.shift
    if keycode == 51 and (shift_only or ctrl_only) and not flags.cmd and not flags.alt then
        log.d('Shift/Ctrl-Backspace pressed: sending Alt-Backspace')

        -- Send Alt-Backspace instead
        hs.eventtap.event.newKeyEvent({'alt'}, 'delete', true):post()
        hs.eventtap.event.newKeyEvent({'alt'}, 'delete', false):post()

        -- Return true to suppress the original Shift-Backspace event
        return true
    end

    -- Return false to allow other key events to pass through
    return false
end

-- Create the event tap
local key_tap = hs.eventtap.new({hs.eventtap.event.types.keyDown}, on_keydown)

-- Start the event tap
key_tap:start()

log.i("ShiftBackspaceToAltBackspace: enabled")

return {}
