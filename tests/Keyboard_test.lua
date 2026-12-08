-- Keyboard.lua tests: feed synthetic events straight into its tap handler.
-- Nothing is typed for real: posting and deferral are swapped for recorders.
-- Run: hs -c "return dofile(os.getenv('HOME') .. '/.hammerspoon/tests/Keyboard_test.lua')"
local kb = keyboard
local ev = hs.eventtap.event
local types, masks, props = ev.types, ev.rawFlagMasks, ev.properties
local kc = hs.keycodes.map

local RCMD = masks.deviceRightCommand | masks.command
local LCMD = masks.deviceLeftCommand | masks.command
local CTRL = masks.deviceLeftControl | masks.control

local posted, leaderCalls = {}, 0
local saved = {poster = kb.poster, defer = kb.defer, leader = kb.getLeader(),
               ctrl = kb.ctrlEscape.isEnabled(), pass = kb._state.passthrough}
kb.poster = function(mods, code, down) table.insert(posted, {mods = mods, code = code, down = down}) end
kb.defer = function(fn) fn() end
kb.setLeader(function() leaderCalls = leaderCalls + 1 end)
kb._state.passthrough = false

local function flags(name, down, raw)
    local e = ev.newKeyEvent(name, down); e:rawFlags(raw); return e
end
local function key(name, down, raw)
    local e = ev.newKeyEvent({}, name, down); e:rawFlags(raw); return e
end
local function reset()
    posted, leaderCalls = {}, 0
    local s = kb._state
    s.rcmd, s.rcmdUsed, s.ctrl, s.ctrlArmed = false, false, false, false
    s.rewritten, s.hyper = {}, {}
end

local results, failed = {}, 0
local function check(name, cond)
    if not cond then failed = failed + 1 end
    table.insert(results, (cond and 'ok   ' or 'FAIL ') .. name)
end
local h = kb._onEvent

-- Right ⌘ is invisible; h/j/k/l become arrows with Right ⌘ stripped
reset()
check('rcmd down swallowed', h(flags('rightcmd', true, RCMD)) == true)
local e = key('h', true, RCMD)
check('rcmd+h passes', h(e) == false)
check('rcmd+h -> left', e:getKeyCode() == kc.left)
check('rcmd+h has no command', (e:rawFlags() & (masks.command | masks.deviceRightCommand)) == 0)
check('rcmd+h has arrow bits', (e:rawFlags() & masks.numericPad) ~= 0)
e = key('h', false, RCMD)
h(e)
check('keyUp of h -> left', e:getKeyCode() == kc.left)
check('rcmd up swallowed', h(flags('rightcmd', false, 0)) == true)
check('no leader after a used press', leaderCalls == 0)

-- Modifiers combine: Left ⌘ (line start), Shift (select), Ctrl (Spaces)
reset()
h(flags('rightcmd', true, RCMD))
e = key('h', true, RCMD | LCMD)
h(e)
check('lcmd+rcmd+h -> cmd+left', e:getKeyCode() == kc.left and (e:rawFlags() & masks.command) ~= 0)
e = key('j', true, RCMD | masks.shift)
h(e)
check('shift+rcmd+j -> shift+down', e:getKeyCode() == kc.down and (e:rawFlags() & masks.shift) ~= 0)
e = key('l', true, RCMD | CTRL)
h(e)
check('ctrl+rcmd+l -> ctrl+right, no cmd', e:getKeyCode() == kc.right
    and (e:rawFlags() & masks.control) ~= 0 and (e:rawFlags() & masks.command) == 0)
h(flags('rightcmd', false, 0))

-- Other keys under Right ⌘ become Hyper; keyUp follows
reset()
h(flags('rightcmd', true, RCMD))
check('rcmd+space swallowed', h(key('space', true, RCMD)) == true)
check('hyper+space posted', #posted == 1 and posted[1].code == kc.space and posted[1].down == true
    and #posted[1].mods == 4)
h(flags('rightcmd', false, 0))
check('space keyUp after rcmd up swallowed', h(key('space', false, 0)) == true)
check('hyper space keyUp posted', #posted == 2 and posted[2].down == false)

-- Lone tap opens the leader
reset()
h(flags('rightcmd', true, RCMD))
h(flags('rightcmd', false, 0))
check('rcmd tap -> leader', leaderCalls == 1)

-- Right ⌘ + click is a plain click
reset()
h(flags('rightcmd', true, RCMD))
local m = ev.newMouseEvent(types.leftMouseDown, hs.mouse.absolutePosition())
m:rawFlags(RCMD)
h(m)
check('rcmd+click has no command', (m:rawFlags() & masks.command) == 0)
h(flags('rightcmd', false, 0))
check('no leader after rcmd+click', leaderCalls == 0)

-- Ctrl tap -> Escape; modifier events are never dropped
kb.ctrlEscape.enable()
reset()
check('ctrl down passes', h(flags('ctrl', true, CTRL)) == false)
check('ctrl up passes', h(flags('ctrl', false, 0)) == false)
check('ctrl tap -> escape', #posted == 2 and posted[1].code == 'escape')
reset()
h(flags('ctrl', true, CTRL)); h(key('a', true, CTRL)); h(flags('ctrl', false, 0))
check('ctrl+a -> no escape', #posted == 0)
reset()
h(flags('ctrl', true, CTRL)); kb._state.ctrlAt = kb._state.ctrlAt - 1; h(flags('ctrl', false, 0))
check('ctrl long hold -> no escape', #posted == 0)
reset()
h(flags('shift', true, masks.shift | masks.deviceLeftShift))
check('shift down passes', h(flags('ctrl', true, CTRL | masks.shift | masks.deviceLeftShift)) == false)
h(flags('ctrl', false, masks.shift | masks.deviceLeftShift))
check('shift+ctrl tap -> no escape', #posted == 0)
if not saved.ctrl then kb.ctrlEscape.disable() end

-- Our own posted events pass untouched; remote apps get everything raw
reset()
e = key('h', true, RCMD)
e:setProperty(props.eventSourceUserData, 0x4C474B42)
kb._state.rcmd = true
check('tagged event untouched', h(e) == false and e:getKeyCode() == kc.h)
reset()
kb._state.passthrough = true
check('pass-through: rcmd not swallowed', h(flags('rightcmd', true, RCMD)) == false)
e = key('h', true, RCMD)
check('pass-through: h stays h', h(e) == false and e:getKeyCode() == kc.h)

-- restore
reset()
kb._state.passthrough = saved.pass
kb.poster, kb.defer = saved.poster, saved.defer
kb.setLeader(saved.leader)

return string.format('%d checks, %d failed\n%s', #results, failed, table.concat(results, '\n'))
