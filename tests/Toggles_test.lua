-- Toggles.lua tests: a fresh registry with fake switches and a stubbed app API.
-- Nothing real is launched, quit or flipped; alerts go to a recorder.
-- Run: hs -c "return dofile(os.getenv('HOME') .. '/.hammerspoon/tests/Toggles_test.lua')"
local Toggles = dofile(os.getenv('HOME') .. '/.hammerspoon/Toggles.lua')

local results, failed = {}, 0
local function check(name, cond)
    if not cond then failed = failed + 1 end
    table.insert(results, (cond and 'ok   ' or 'FAIL ') .. name)
end

local function registry()
    local r = Toggles.new()
    r.alerts = {}
    r.notify = function(msg) table.insert(r.alerts, msg) end
    return r
end

-- Orderless matching
check('empty query matches', Toggles.matches('', 'KeyCastr'))
check('substring, any case', Toggles.matches('CAST', 'KeyCastr'))
check('terms in any order', Toggles.matches('cast key', 'KeyCastr app'))
check('every term must match', not Toggles.matches('key dnd', 'KeyCastr app'))
check('no pattern magic', Toggles.matches('ctrl-', 'Control-to-Escape ctrl-esc') and not Toggles.matches('c.rl', 'ctrl'))

-- get/set toggle
local r = registry()
local on = false
r:add({name = 'Fake', get = function() return on end, set = function(v) on = v end})
check('flip get/set -> on', r:flip('Fake') == true and on == true)
check('flip get/set -> off', r:flip('Fake') == false and on == false)
check('alerts new state', r.alerts[1] == 'Fake: on' and r.alerts[2] == 'Fake: off')
r:flipper('Fake')()
check('flipper flips by name', on == true)

-- blind toggle (state unknown)
local hits = 0
r:add({name = 'Blind', keywords = 'dnd', toggle = function() hits = hits + 1 end})
check('blind flip returns nil', r:flip('Blind') == nil and hits == 1)
check('blind alert says toggled', r.alerts[#r.alerts] == 'Blind: toggled')

-- validation
check('rejects a toggle with no action', not pcall(function() r:add({name = 'Bad'}) end))
check('rejects an unknown name', not pcall(function() r:flip('Nope') end))

-- feature helper (Keyboard's {isEnabled, enable, disable})
local fstate = true
r:feature('Feat', {isEnabled = function() return fstate end,
                   enable = function() fstate = true end, disable = function() fstate = false end})
check('feature off', r:flip('Feat') == false and fstate == false)
check('feature on', r:flip('Feat') == true and fstate == true)

-- app helper: on = running; stubbed launch / quit
local running, opened, killed = nil, 0, 0
local fakeApp = {kill = function() killed = killed + 1; running = nil end}
r.apps = {get = function(n) return n == 'App' and running or nil end,
          open = function(n) opened = opened + 1; running = fakeApp end}
r:app('App')
check('app off when not running', Toggles.stateOf(r:find('App')) == false)
check('app flip launches', r:flip('App') == true and opened == 1 and running == fakeApp)
check('app on when running', Toggles.stateOf(r:find('App')) == true)
check('app flip quits', r:flip('App') == false and killed == 1 and running == nil)
local closedFor = {}
r.afterLaunch = function(_, n) table.insert(closedFor, n) end
check('no window closing unless asked', #closedFor == 0)
r:app('Quiet', {closeWindows = true})
r.apps.get = function() return nil end
r:flip('Quiet')
check('closeWindows runs after launch', closedFor[1] == 'Quiet')
r.items[#r.items] = nil   -- drop it; rows below count 4

-- picker rows: filter + live state
local all = r:choices('')
check('all rows listed', #all == 4)
check('row shows on', all[1].text == '● Fake' and all[1].subText == 'on')
check('row shows unknown', all[2].text == '◌ Blind')
check('row shows off', all[4].text == '○ App' and all[4].subText == 'off')
local q = r:choices('dnd')
check('keywords match', #q == 1 and q[1].text == '◌ Blind')
check('row id points at item', r.items[q[1].id].name == 'Blind')
local broken = registry()
broken:add({name = 'Err', get = function() error('boom') end, set = function() end})
check('a failing get shows unknown, not a crash', broken:choices('')[1].text == '◌ Err')

-- Tab in the picker: flip the selected row, stay open, keep the selection (fake chooser)
local p = registry()
local pon = false
p:add({name = 'A', get = function() return true end, set = function() end})
p:add({name = 'B', get = function() return pon end, set = function(v) pon = v end})
local fake = {rows = {}, sel = 2, q = '', shown = true, hidden = false}
function fake:isVisible() return self.shown end
function fake:selectedRow(r) if r then self.sel = r end return self.sel end
function fake:selectedRowContents() return self.rows[self.sel] end
function fake:query() return self.q end
function fake:choices(rows) self.rows = rows end
function fake:hide() self.hidden = true end
p.chooser = fake
p:refresh()
p:flipSelected()
check('tab flips the selected row', pon == true)
check('tab re-renders state in place', fake.rows[2].text == '● B')
check('tab keeps the selection', fake.sel == 2)
check('tab leaves the picker open', fake.shown and not fake.hidden)
fake.rows, fake.sel = {}, 1
p:flipSelected()
check('tab on an empty list does nothing', pon == true)
if p.refreshTimer then p.refreshTimer:stop() end

-- the live registry from init.lua
check('live: KeyCastr registered', toggles and toggles:find('KeyCastr') ~= nil)
check('live: keyboard toggles registered',
      toggles:find('Control-to-Escape') ~= nil and toggles:find('Right-Cmd layer') ~= nil)
check('live: DND registered (blind)', toggles:find('Do Not Disturb').toggle ~= nil)

-- leader menu labels: ASCII only (RecursiveBinder pads by bytes, so … or → in a label skews the grid)
local function asciiLabels(tbl, bad)
    for k, v in pairs(tbl) do
        if type(k) == 'table' and k[3] and k[3]:find('[\128-\255]') then table.insert(bad, k[3]) end
        if type(v) == 'table' then asciiLabels(v, bad) end
    end
    return bad
end
local bad = asciiLabels(hyper, {})
check('leader labels are ASCII' .. (#bad > 0 and (': ' .. table.concat(bad, ', ')) or ''), #bad == 0)

table.insert(results, string.format('%d checks, %d failed', #results, failed))
return table.concat(results, '\n')
