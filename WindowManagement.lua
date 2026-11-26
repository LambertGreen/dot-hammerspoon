-- Provides window management functions
--
-- Window movement uses macOS native tiling (Sequoia+): each action selects the
-- frontmost app's "Window > Move & Resize" menu item through Accessibility.
-- That keeps Apple's animation and "Tiled windows have margins" gaps, and it
-- works in apps that swallow the fn+Ctrl+arrow defaults (e.g. Electron apps
-- read fn+Ctrl+Up/Down as Ctrl+PageUp/PageDown, their tab switch). The Apple
-- defaults themselves stay untouched as the shared reference.
--
-- Apps without that menu item (e.g. emacs-mac on macOS 27, where
-- selectMenuItem returns nil) fall back to placing the window here, with the
-- same 10pt gap Apple uses (measured on macOS 27: edges and between tiles).
--
-- Note: selectMenuItem only tiles the frontmost app's window; on a background
-- app it returns true and does nothing. These actions always target the
-- frontmost app, so that is fine.
--

-- A nicer hide other windows function that is specific to the current screen
hs.hotkey.bind({"cmd", "alt"}, "H", function()
    local currentScreen = hs.screen.mainScreen()
    local currentSpace = hs.spaces.focusedSpace()
    local allWindows = hs.window.orderedWindows()
    local mainWindow = hs.window.frontmostWindow()

    -- Get frame of the frontmost window
    local mainFrame = mainWindow:frame()

    -- Limit to windows on the current screen and in the same space
    for _, win in ipairs(allWindows) do
        if win:screen() == currentScreen and hs.spaces.windowSpaces(win)[1] == currentSpace then
            if win ~= mainWindow then
                local otherFrame = win:frame()

                -- Check if the window is partially or fully underneath the frontmost window
                if mainFrame:intersect(otherFrame) then
                    win:application():hide()
                end
            end
        end
    end
end)

local log = hs.logger.new('WindowManagement')

-- Gap in points, matching macOS native tiling margins
local GAP = 10

local MOVE_RESIZE = {"Window", "Move & Resize"}
local function moveResize(item) return {MOVE_RESIZE[1], MOVE_RESIZE[2], item} end

-- Place win at a unit rect {x, y, w, h} (fractions of the screen) with GAP
-- around the screen edges and between neighbouring tiles.
local function placeUnit(win, unit)
    local f = win:screen():frame()
    local innerW, innerH = f.w - GAP, f.h - GAP
    win:setFrame(hs.geometry.rect(
        f.x + GAP + unit[1] * innerW,
        f.y + GAP + unit[2] * innerH,
        unit[3] * innerW - GAP,
        unit[4] * innerH - GAP))
end

-- Center win on its screen at its current size
local function placeCenter(win)
    local f, w = win:screen():frame(), win:frame()
    win:setFrame(hs.geometry.rect(
        f.x + (f.w - w.w) / 2,
        f.y + (f.h - w.h) / 2,
        w.w, w.h))
end

-- Try the native menu item; fall back to placing the window ourselves
local function tile(menuPath, fallback)
    local win = hs.window.focusedWindow()
    if not win then return end
    local app = win:application()
    if app and app:selectMenuItem(menuPath) then return end
    log.d(string.format("no native '%s' in %s: using fallback",
        menuPath[#menuPath], app and app:name() or "?"))
    fallback(win)
end

local function unitTile(menuPath, unit)
    return function() tile(menuPath, function(win) placeUnit(win, unit) end) end
end

local obj = {}
-- Window movement
obj.moveWindowLeft        = unitTile(moveResize("Left"),         {0,   0,   0.5, 1})
obj.moveWindowRight       = unitTile(moveResize("Right"),        {0.5, 0,   0.5, 1})
obj.moveWindowUp          = unitTile(moveResize("Top"),          {0,   0,   1,   0.5})
obj.moveWindowDown        = unitTile(moveResize("Bottom"),       {0,   0.5, 1,   0.5})
obj.moveWindowTopLeft     = unitTile(moveResize("Top Left"),     {0,   0,   0.5, 0.5})
obj.moveWindowTopRight    = unitTile(moveResize("Top Right"),    {0.5, 0,   0.5, 0.5})
obj.moveWindowBottomLeft  = unitTile(moveResize("Bottom Left"),  {0,   0.5, 0.5, 0.5})
obj.moveWindowBottomRight = unitTile(moveResize("Bottom Right"), {0.5, 0.5, 0.5, 0.5})
obj.moveWindowMaximize    = unitTile({"Window", "Fill"},         {0,   0,   1,   1})
obj.moveWindowCenter      = function() tile({"Window", "Center"}, placeCenter) end
return obj

