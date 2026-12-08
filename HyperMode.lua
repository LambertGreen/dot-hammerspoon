-- Implements a Hyper modal mode
--

spoon.SpoonInstall:andUse("RecursiveBinder")
hs.loadSpoon("RecursiveBinder")
key = spoon.RecursiveBinder.singleKey

local wm = require('WindowManagement')
local mouse = require('MousePointer')
local app = require('Application')
local mc = require('MissionControl')
local hideCovered = require('hide-covered-windows')

local hyperMod = {'ctrl', 'command'}
local hyperKey = 'Space'

windowMove = {}
windowMove[key("h", "left")] = wm.moveWindowLeft
windowMove[key("j", "bottom")] = wm.moveWindowDown
windowMove[key("k", "top")] = wm.moveWindowUp
windowMove[key("l", "right")] = wm.moveWindowRight
windowMove[key("u", "top-left")] = wm.moveWindowTopLeft
windowMove[key("i", "top-right")] = wm.moveWindowTopRight
windowMove[key("n", "bottom-left")] = wm.moveWindowBottomLeft
windowMove[key("m", "bottom-right")] = wm.moveWindowBottomRight
windowMove[key("d", "center")] = wm.moveWindowCenter
windowMove[key("f", "maximize")] = wm.moveWindowMaximize
windowMove[key("o", "hide-covered")] = hideCovered.hideCoveredWindows

hsConsole = {}
hsConsole[key("o", "open")] = hs.openConsole
hsConsole[key("c", "close")] = hs.closeConsole
hsConsole[key("t", "toggle OnTop")] = function() hs.consoleOnTop(not hs.consoleOnTop()) end
hsConsole[key("r", "reload config")] = hs.reload

missionControl = {}
missionControl[key("n", "toggle-notifications")] = mc.toggleNotificationCenter
missionControl[key("d", "toggle-dnd")] = toggles:flipper('Do Not Disturb')
missionControl[key("k", "show-mission-control")] = mc.showMissionControl
missionControl[key("j", "show-applications")] = mc.showApplications
missionControl[key("h", "left-space")] = mc.moveLeftSpace
missionControl[key("l", "right-space")] = mc.moveRightSpace
missionControl[key("c", "close-notification")] = function()
  hs.osascript.applescriptFromFile("NotificationClose.applescript") end

hyper = {}
hyper[key("w", "manage windows")] = windowMove
hyper[key("s", "switcher")] = hs.hints.windowHints
hyper[key("q", "kill app")] = app.appKill9
hyper[key("p", "move mouse")] = mouse.movePointerToOtherScreen
hyper[key("c", "console")] = hsConsole
hyper[key("m", "mission-control")] = missionControl
-- Toggles (Toggles.lua registry, set up in init.lua): Space = picker with live state; letters = frequent ones.
-- Labels stay ASCII and short: RecursiveBinder pads by byte count (string.len), so a multibyte char
-- such as … misaligns the grid, and labels over its entry width get cut with "..".
hyper[key("space", "toggles")] = function() toggles:show() end
hyper[key("t", "ctrl-esc")] = toggles:flipper('Control-to-Escape')
hyper[key("r", "rcmd-layer")] = toggles:flipper('Right-Cmd layer')
hyper[key("k", "keycastr")] = toggles:flipper('KeyCastr')

local leader = spoon.RecursiveBinder.recursiveBind(hyper)
hs.hotkey.bind(hyperMod, hyperKey, leader)
-- A lone tap of Right Cmd opens the same menu (Keyboard.lua)
keyboard.setLeader(leader)
