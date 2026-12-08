-- Toggles: one registry of on/off switches, with live state.
-- Front ends: a fuzzy picker (leader → Space) and leader letter keys (HyperMode), both via `flipper`.
--
-- A toggle is {name, get, set} or {name, toggle}:
--   get()     -> true / false (nil when the state can't be read)
--   set(on)   -> switch to `on`
--   toggle()  -> flip blind, for switches whose state can't be read (e.g. Focus / DND)
--   keywords  -> extra words the picker matches on (optional)
-- Helpers make the common cases one line:
--   toggles:app('KeyCastr')                         -- on = running (launch / quit)
--   toggles:feature('Right-Cmd layer', keyboard.layer)  -- {isEnabled, enable, disable}

local M = {}
M.__index = M

function M.new()
    return setmetatable({
        items = {},
        apps = {get = hs.application.get, open = hs.application.open},  -- swapped in tests
        notify = function(msg) hs.alert.show(msg) end,
    }, M)
end

function M:add(spec)
    assert(spec.name, 'toggle needs a name')
    assert(spec.toggle or (spec.get and spec.set), spec.name .. ': needs get+set or toggle')
    table.insert(self.items, spec)
    return spec
end

-- Poll until `name` shows a standard window (≤ 5 s), then close those windows.
-- For apps that open their settings on every launch (KeyCastr).
local function closeStandardWindows(reg, name)
    local tries = 0
    reg.launchTimers = reg.launchTimers or {}   -- held, so the timer isn't garbage-collected
    if reg.launchTimers[name] then reg.launchTimers[name]:stop() end
    local timer
    timer = hs.timer.doEvery(0.2, function()
        tries = tries + 1
        local a = reg.apps.get(name)
        local wins = {}
        for _, w in ipairs(a and a:allWindows() or {}) do
            if w:isStandard() then table.insert(wins, w) end
        end
        for _, w in ipairs(wins) do w:close() end
        if #wins > 0 or tries >= 25 then timer:stop(); reg.launchTimers[name] = nil end
    end)
    reg.launchTimers[name] = timer
end

-- extra: keywords; closeWindows = true to close the windows it opens at launch.
function M:app(name, extra)
    extra = extra or {}
    local reg = self
    return self:add({
        name = name,
        keywords = extra.keywords or 'app',
        get = function() return reg.apps.get(name) ~= nil end,
        set = function(on)
            local a = reg.apps.get(name)
            if on and not a then
                reg.apps.open(name)
                if extra.closeWindows then reg.afterLaunch(reg, name) end
            elseif not on and a then a:kill() end
        end,
    })
end
M.afterLaunch = closeStandardWindows   -- per-registry override in tests

function M:feature(name, f, extra)
    return self:add({
        name = name,
        keywords = extra and extra.keywords,
        get = f.isEnabled,
        set = function(on) if on then f.enable() else f.disable() end end,
    })
end

function M:find(name)
    for _, t in ipairs(self.items) do if t.name == name then return t end end
end

-- Flip a toggle; returns the new state (nil = unknown) and alerts it.
function M:flip(t)
    if type(t) == 'string' then t = assert(self:find(t), 'no toggle: ' .. t) end
    local new
    if t.get and t.set then
        new = not t.get()
        t.set(new)
    else
        t.toggle()
    end
    self.notify(t.name .. ': ' .. (new == nil and 'toggled' or new and 'on' or 'off'))
    return new
end

-- A function for a hotkey / RecursiveBinder entry.
function M:flipper(name)
    return function() self:flip(name) end
end

local function stateOf(t)
    if not t.get then return nil end
    local ok, v = pcall(t.get)
    if ok then return v end
end
M.stateOf = stateOf

-- Orderless match, as in Emacs Consult: every space-separated term is a substring, any order.
function M.matches(query, text)
    text = text:lower()
    for term in (query or ''):lower():gmatch('%S+') do
        if not text:find(term, 1, true) then return false end
    end
    return true
end

function M:choices(query)
    local out = {}
    for i, t in ipairs(self.items) do
        if M.matches(query, t.name .. ' ' .. (t.keywords or '')) then
            local s = stateOf(t)
            table.insert(out, {
                text = (s == nil and '◌ ' or s and '● ' or '○ ') .. t.name,
                subText = s == nil and 'state unknown: toggles' or s and 'on' or 'off',
                id = i,
            })
        end
    end
    return out
end

-- Re-render the rows for the current query, keeping the selected row.
function M:refresh()
    local c = self.chooser
    if not (c and c:isVisible()) then return end
    local row = c:selectedRow()
    c:choices(self:choices(c:query()))
    c:selectedRow(row)
end

-- Tab in the picker: flip the selected row and stay open. App launch / quit is async, so the
-- state marks refresh now and again shortly after.
function M:flipSelected()
    local choice = self.chooser:selectedRowContents()
    if not (choice and choice.id) then return end
    self:flip(self.items[choice.id])
    self:refresh()
    self.refreshTimer = hs.timer.doAfter(0.8, function() self:refresh() end)
end

function M:show()
    if not self.chooser then
        self.chooser = hs.chooser.new(function(choice)   -- Return: flip and close
            if choice then self:flip(self.items[choice.id]) end
        end)
        self.chooser:placeholderText('toggle…   ⏎ flip + close   ⇥ flip + stay')
        -- Our own filter replaces the chooser's built-in one.
        self.chooser:queryChangedCallback(function(q) self.chooser:choices(self:choices(q)) end)
        -- Tab is bound only while the picker is up.
        self.tabKey = hs.hotkey.new({}, 'tab', function() self:flipSelected() end)
        self.chooser:showCallback(function() self.tabKey:enable() end)
        self.chooser:hideCallback(function() self.tabKey:disable() end)
    end
    self.chooser:query('')
    self.chooser:choices(self:choices(''))
    self.chooser:show()
end

return M
