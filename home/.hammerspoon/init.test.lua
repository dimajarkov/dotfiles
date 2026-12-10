package.preload["hs.ipc"] = function()
  return {}
end
package.preload["reminders-vim"] = function()
  return { start = function() end }
end

local mode = assert(arg[1])
local initPath = assert(arg[2])
local legacyInitPath = arg[3]
local buttonPresses = 0
local pressedTitles = {}
local spawnedTasks = {}
local selectedMenuItems = {}
local disabledMenuItems = {}
local timers = {}
local keyActions = {}
local postedEvents = {}
local leftClicks = {}
local mouseEvents = {}
local canvasFrames = {}
local canvasElements = nil
local canvasVisible = false
local mousePos = { x = 20, y = 20 }
local typedText = {}
local hotkeys = {}
local requestedBundleID
local applicationUnhidden = false
local applicationActivated = false
local button
local keyTapCallback
local mouseTapCallbacks = {}
local function mouseTapCallback(event)
  local result = false
  for _, cb in ipairs(mouseTapCallbacks) do
    if cb(event) then
      result = true
    end
  end
  return result
end
local hoveredQueries = 0
local frontmostBundleID = "company.thebrowser.Browser"
local frontmostPid = 41

local function element(attributes, parent)
  return {
    attributeValue = function(_, name)
      if name == "AXParent" then
        return parent
      end
      local value = attributes[name]
      if value == nil then
        error("missing attribute")
      end
      return value
    end,
    performAction = function(_, action)
      assert(action == "AXPress")
      buttonPresses = buttonPresses + 1
      pressedTitles[#pressedTitles + 1] = attributes.AXTitle or attributes.AXDescription or ""
    end,
  }
end

local window = {
  frame = function()
    return { x = 0, y = 0, w = 1200, h = 800 }
  end,
}
local scrollArea = element({
  AXRole = "AXScrollArea",
  AXPosition = { x = 0, y = 0 },
  AXSize = { w = 200, h = 500 },
})
local outline = element({ AXRole = "AXOutline" }, scrollArea)
local app = {
  bundleID = function()
    return frontmostBundleID
  end,
  pid = function()
    return frontmostPid
  end,
  name = function()
    return "Arc"
  end,
  unhide = function()
    applicationUnhidden = true
  end,
  activate = function(_, allWindows)
    applicationActivated = allWindows
  end,
  focusedWindow = function()
    return window
  end,
  mainWindow = function()
    return window
  end,
  selectMenuItem = function(_, path)
    local key = table.concat(path, ">")
    if disabledMenuItems[key] then
      return false
    end
    selectedMenuItems[#selectedMenuItems + 1] = path
    return true
  end,
}

local mockAxAppElement = nil
local mockAxWinElement = nil
local hs = {
  configdir = "/test/hammerspoon",
  autoLaunch = function() end,
  alert = { show = function() end },
  application = {
    get = function(bundleID)
      requestedBundleID = bundleID
      return app
    end,
    open = function()
      return app
    end,
    frontmostApplication = function()
      return app
    end,
  },
  axuielement = {
    applicationElement = function()
      return mockAxAppElement
    end,
    windowElement = function()
      return mockAxWinElement
    end,
    systemElementAtPosition = function()
      hoveredQueries = hoveredQueries + 1
      return button
    end,
  },
  eventtap = {
    event = {
      properties = { eventSourceUserData = "sourceUserData" },
      types = {
        keyDown = "keyDown",
        leftMouseDown = "leftMouseDown",
        leftMouseDragged = "leftMouseDragged",
        leftMouseUp = "leftMouseUp",
      },
      newMouseEvent = function(eventType, point)
        local ev = {
          eventType = eventType,
          point = { x = point.x, y = point.y },
          properties = {},
        }
        function ev:setProperty(prop, value)
          self.properties[prop] = value
        end
        function ev:post()
          mouseEvents[#mouseEvents + 1] = self
        end
        return ev
      end,
      newKeyEvent = function(modifiers, key, isDown)
        local ev = {
          modifiers = modifiers,
          key = key,
          isDown = isDown,
          properties = {},
        }
        function ev:setProperty(prop, value)
          self.properties[prop] = value
        end
        function ev:post()
          postedEvents[#postedEvents + 1] = self
        end
        return ev
      end,
    },
    isSecureInputEnabled = function()
      return false
    end,
    keyStroke = function(modifiers, key)
      keyActions[#keyActions + 1] = { modifiers = modifiers, key = key }
    end,
    keyStrokes = function(text)
      typedText[#typedText + 1] = text
    end,
    leftClick = function(point)
      leftClicks[#leftClicks + 1] = { x = point.x, y = point.y }
      mousePos = { x = point.x, y = point.y }
    end,
    new = function(events, callback)
      if events and events[1] == "keyDown" then
        keyTapCallback = callback
      elseif events and (events[1] == "leftMouseUp" or events[1] == "leftMouseDown") then
        mouseTapCallbacks[#mouseTapCallbacks + 1] = callback
      end
      return {
        start = function(self)
          return self
        end,
        stop = function() end,
      }
    end,
  },
  fs = {
    pathToAbsolute = function(path)
      return path
    end,
  },
  task = {
    new = function(cmd, callback, args)
      local record = { cmd = cmd, args = args, started = false, callback = callback }
      spawnedTasks[#spawnedTasks + 1] = record
      return {
        start = function()
          record.started = true
        end,
      }
    end,
  },
  hotkey = {
    bind = function(_, key, callback)
      hotkeys[key] = callback
      return {}
    end,
  },
  keycodes = {
    map = {
      ["\\"] = 92,
      tab = 48,
      escape = 53,
      ["return"] = 36,
      delete = 51,
      left = 123,
      right = 124,
      up = 126,
      down = 125,
      a = 0,
      b = 11,
      c = 8,
      d = 2,
      e = 14,
      f = 3,
      h = 4,
      j = 38,
      k = 40,
      l = 37,
      n = 45,
      p = 35,
      q = 12,
      r = 15,
      s = 1,
      t = 17,
      v = 9,
      w = 13,
      x = 7,
      [";"] = 41,
      ["-"] = 27,
      ["="] = 24,
      ["/"] = 44,
      ["["] = 33,
      ["]"] = 30,
      [","] = 43,
      ["0"] = 29,
      ["1"] = 18,
      ["2"] = 19,
      ["3"] = 20,
      ["4"] = 21,
      ["5"] = 23,
      ["6"] = 22,
      ["7"] = 26,
      ["8"] = 28,
      ["9"] = 25,
    },
  },
  mouse = {
    absolutePosition = function(pos)
      if pos then
        mousePos = { x = pos.x, y = pos.y }
        return mousePos
      end
      return { x = mousePos.x, y = mousePos.y }
    end,
  },
  canvas = {
    windowLevels = { floating = 3 },
    windowBehaviors = { canJoinAllSpaces = 1 },
    new = function(frame)
      canvasFrames[#canvasFrames + 1] = frame
      local obj = {}
      function obj:level() return self end
      function obj:behavior() return self end
      function obj:clickActivating() return self end
      function obj:frame(f)
        canvasFrames[#canvasFrames + 1] = f
        return self
      end
      function obj:replaceElements(elements)
        canvasElements = elements
        return self
      end
      function obj:show()
        canvasVisible = true
        return self
      end
      function obj:hide()
        canvasVisible = false
        return self
      end
      function obj:delete()
        canvasVisible = false
      end
      return obj
    end,
  },
  pathwatcher = {
    new = function()
      return { start = function(self) return self end }
    end,
  },
  reload = function() end,
  timer = {
    doAfter = function(_, callback)
      local timer = {
        callback = callback,
        stop = function(self)
          self.stopped = true
        end,
        fire = function(self)
          if not self.stopped then
            self.callback()
          end
        end,
      }
      timers[#timers + 1] = timer
      return timer
    end,
  },
  menubar = {
    new = function()
      return {
        setTitle = function() end,
        setMenu = function() end,
      }
    end,
  },
}

_G.hs = hs

local function keyEvent(keyCode, flags, userData)
  local eventFlags = flags or {}
  local eventUserData = userData
  local ev = {
    keyCode = keyCode,
    flags = eventFlags,
    properties = { sourceUserData = eventUserData },
  }
  function ev:getProperty(prop)
    return self.properties[prop]
  end
  function ev:setProperty(prop, value)
    self.properties[prop] = value
  end
  function ev:getKeyCode()
    return self.keyCode
  end
  function ev:getFlags()
    return self.flags
  end
  function ev:copy()
    return keyEvent(self.keyCode, self.flags, self.properties.sourceUserData)
  end
  function ev:post()
    postedEvents[#postedEvents + 1] = self
  end
  return ev
end

if mode == "reload-open" or mode == "reload-submit" then
  assert(legacyInitPath, "legacy init path is required for reload behavior tests")
  dofile(legacyInitPath)
  assert(keyTapCallback(keyEvent(42)) == true)
  assert(keyTapCallback(keyEvent(17)) == true)

  local pendingTimer = assert(_G.arcNavigation.openGoogleTimer)
  if mode == "reload-submit" then
    pendingTimer:fire()
    pendingTimer = assert(_G.arcNavigation.openGoogleSubmitTimer)
    keyActions = {}
    typedText = {}
  end

  dofile(initPath)
  pendingTimer:fire()

  if mode == "reload-open" then
    assert(#typedText == 0, "stale Google timer typed into Arc after reload")
  else
    for _, action in ipairs(keyActions) do
      assert(action.key ~= "return", "stale submit timer sent Return after reload")
    end
  end
  return
end

dofile(initPath)

if mode == "zen" then
  assert(hotkeys["3"], "Cmd+3 app shortcut was not registered")()
  assert(requestedBundleID == "app.zen-browser.zen", "Cmd+3 must focus Zen")
  assert(applicationUnhidden, "Zen must be unhidden")
  assert(applicationActivated, "Zen must bring all windows to the front")
  return
end

if mode == "orca" then
  local function assertSameMods(actual, expected, label)
    assert(#actual == #expected, label .. ": modifier count mismatch")
    for i = 1, #expected do
      assert(actual[i] == expected[i], label .. ": expected modifier " .. expected[i] .. ", got " .. tostring(actual[i]))
    end
  end

  local function assertOrcaChord(keyName, flags, expectedMods, expectedKey)
    keyActions = {}
    assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true, "Tab prefix must be consumed")
    assert(keyTapCallback(keyEvent(hs.keycodes.map[keyName], flags)) == true, "Followup " .. keyName .. " must be consumed")
    assert(#keyActions == 1, "Expected 1 shortcut for " .. keyName .. ", got " .. #keyActions)
    assertSameMods(keyActions[1].modifiers, expectedMods, keyName)
    assert(keyActions[1].key == expectedKey, keyName .. ": expected key " .. expectedKey .. ", got " .. tostring(keyActions[1].key))
  end

  frontmostBundleID = "com.stablyai.orca"
  frontmostPid = 99

  -- Modified Tab keys must pass straight through to Orca.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab, { shift = true })) == false)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab, { ctrl = true })) == false)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab, { cmd = true })) == false)

  -- Plain Tab-prefix chords migrated from Herdr.
  assertOrcaChord("q", nil, { "cmd" }, "q")
  assertOrcaChord("b", nil, { "cmd" }, "b")
  assertOrcaChord("e", nil, { "cmd" }, "p")
  assertOrcaChord("c", nil, { "cmd" }, "t")
  assertOrcaChord("p", nil, { "cmd", "shift" }, "[")
  assertOrcaChord("n", nil, { "cmd", "shift" }, "]")
  for digit = 1, 9 do
    assertOrcaChord(tostring(digit), nil, { "ctrl" }, tostring(digit))
  end
  -- Fallback pane navigation when DB state is unavailable.
  assertOrcaChord("l", nil, { "cmd" }, "[")
  assertOrcaChord("left", { fn = true }, { "cmd" }, "[")
  assertOrcaChord("k", nil, { "cmd" }, "[")
  assertOrcaChord("up", { fn = true }, { "cmd" }, "[")
  assertOrcaChord(";", nil, { "cmd" }, "]")
  assertOrcaChord("right", { fn = true }, { "cmd" }, "]")
  assertOrcaChord("j", nil, { "cmd" }, "]")
  assertOrcaChord("down", { fn = true }, { "cmd" }, "]")
  assertOrcaChord("h", nil, { "cmd" }, "d")
  assertOrcaChord("v", nil, { "cmd", "shift" }, "d")
  assertOrcaChord("-", nil, { "cmd", "shift" }, "d")
  assertOrcaChord("f", nil, { "cmd", "shift" }, "return")
  assertOrcaChord("x", nil, { "cmd" }, "w")
  assertOrcaChord("s", nil, { "cmd" }, ",")

  -- 2D directional navigation across split Tab Groups + highlight overlay.
  _G.orcaNavigation.resetTransientState()
  local mockOrcaState = {
    worktreeId = "wt-1",
    ui = {
      activeView = "terminal",
      sidebarOpen = true,
      sidebarWidth = 200,
      rightSidebarOpen = false,
      statusBarVisible = true,
    },
    settings = { experimentalAppRail = true },
    activeGroupId = "g-left",
    tabGroups = {
      { id = "g-left", activeTabId = "chat-1" },
      { id = "g-top-right", activeTabId = "chat-2" },
      { id = "g-bottom-right", activeTabId = "chat-3" },
    },
    tabGroupLayout = {
      type = "split",
      direction = "horizontal",
      ratio = 0.5,
      first = { type = "leaf", groupId = "g-left" },
      second = {
        type = "split",
        direction = "vertical",
        ratio = 0.5,
        first = { type = "leaf", groupId = "g-top-right" },
        second = { type = "leaf", groupId = "g-bottom-right" },
      },
    },
    terminalLayoutsByTabId = {},
  }
  _G.orcaNavigation.readState = function()
    return mockOrcaState
  end

  -- Move right from g-left -> g-top-right via Tab ; (clicks target and restores mouse).
  leftClicks = {}
  canvasFrames = {}
  mousePos = { x = 50, y = 60 }
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map[";"])) == true)
  assert(canvasVisible == true, "Highlight canvas must be visible after navigating right")
  assert(
    canvasElements
      and canvasElements[1].strokeColor.blue > 0.9
      and canvasElements[1].strokeColor.red < 0.3,
    "Orca pane highlight must be blue"
  )
  assert(canvasFrames[#canvasFrames].x > 600, "Highlight must move to right pane")
  assert(_G.orcaNavigation.clickTimer, "Cross-group focus must schedule a click")
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1 and leftClicks[1].x > 600, "Must click inside right pane")
  assert(mousePos.x == 50 and mousePos.y == 60, "Must restore original mouse position")

  -- Rapidly move down from g-top-right -> g-bottom-right via Tab + Down (with macOS fn=true)
  -- even before SQLite updates activeGroupId (optimistic tracking).
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.down, { fn = true })) == true)
  assert(canvasFrames[#canvasFrames].y > 300, "Highlight must move to bottom-right pane")
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1 and leftClicks[1].y > 300, "Must click inside bottom-right pane")

  -- Move back left from g-bottom-right -> g-left via Tab l.
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.l)) == true)
  assert(canvasFrames[#canvasFrames].x < 400, "Highlight must move back to left pane")
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1 and leftClicks[1].x < 400, "Must click inside left pane")

  -- Edge no-op: pressing Tab l on leftmost pane does not click or crash.
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.l)) == true)
  assert(#leftClicks == 0 and _G.orcaNavigation.clickTimer == nil, "Left edge must be a no-op")

  -- Tab f zooms a split Tab Group to max (0.85) and pressing Tab f again restores 0.50.
  local function drainDragTimers()
    local guard = 0
    while _G.orcaNavigation.dragTimer and guard < 20 do
      guard = guard + 1
      local t = _G.orcaNavigation.dragTimer
      t:fire()
    end
  end

  mouseEvents = {}
  mousePos = { x = 100, y = 120 }
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.f)) == true)
  drainDragTimers()
  assert(#mouseEvents >= 3, "Tab f on split Tab Group must drag the split divider")
  assert(mouseEvents[1].eventType == "leftMouseDown")
  assert(mouseEvents[#mouseEvents].eventType == "leftMouseUp")
  assert(mouseEvents[#mouseEvents].point.x > mouseEvents[1].point.x, "Zooming left pane must drag divider right")
  assert(mousePos.x == 100 and mousePos.y == 120, "Tab f must restore cursor position")
  assert(canvasFrames[#canvasFrames].w > 750, "Highlight must expand to zoomed pane width")

  -- Second Tab f restores divider back to original 0.50 ratio.
  mouseEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.f)) == true)
  drainDragTimers()
  assert(#mouseEvents >= 3, "Second Tab f must drag divider back")
  assert(mouseEvents[#mouseEvents].point.x < mouseEvents[1].point.x, "Restore must drag divider left")
  assert(canvasFrames[#canvasFrames].w < 550, "Highlight must restore to original pane width")

  -- Tab r enters Herdr-style Resize Mode (amber border), resizes with ; / l / 0, and exits on Return.
  assert(_G.orcaNavigation.isResizeMode() == false)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.r)) == true)
  assert(_G.orcaNavigation.isResizeMode() == true, "Tab r must enter Resize Mode")
  assert(canvasElements and canvasElements[1].strokeWidth == 3, "Resize Mode must show thick amber border")
  assert(canvasElements[1].strokeColor.red > 0.9, "Resize Mode border must be amber")

  mouseEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map[";"])) == true)
  drainDragTimers()
  assert(#mouseEvents >= 3 and mouseEvents[#mouseEvents].point.x > mouseEvents[1].point.x, "; in Resize Mode must drag divider right")
  assert(_G.orcaNavigation.isResizeMode() == true, "Resize Mode must stay active after resize step")

  mouseEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["0"])) == true)
  drainDragTimers()
  assert(#mouseEvents >= 3, "0 in Resize Mode must equalize divider")

  assert(keyTapCallback(keyEvent(hs.keycodes.map["return"])) == true)
  assert(_G.orcaNavigation.isResizeMode() == false, "Return must exit Resize Mode")
  assert(canvasElements and canvasElements[1].strokeWidth == 2, "Exiting Resize Mode must restore normal blue border")
  assert(
    canvasElements[1].strokeColor.blue > 0.9 and canvasElements[1].strokeColor.red < 0.3,
    "Exiting Resize Mode must restore blue border color"
  )

  -- 2-pane internal terminal split uses native Cmd+] without mouse click.
  mockOrcaState = {
    worktreeId = "wt-2",
    ui = { activeView = "terminal", sidebarOpen = false, rightSidebarOpen = false, statusBarVisible = false },
    settings = { experimentalAppRail = false },
    activeGroupId = "g-term",
    tabGroups = { { id = "g-term", activeTabId = "t-1" } },
    tabGroupLayout = { type = "leaf", groupId = "g-term" },
    terminalLayoutsByTabId = {
      ["t-1"] = {
        activeLeafId = "leaf-1",
        root = {
          type = "split",
          direction = "vertical",
          ratio = 0.5,
          first = { type = "leaf", leafId = "leaf-1" },
          second = { type = "leaf", leafId = "leaf-2" },
        },
      },
    },
  }
  keyActions = {}
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map[";"])) == true)
  assert(#leftClicks == 0, "2-pane terminal split should use native Cmd+] instead of mouse click")
  assert(#keyActions == 1 and keyActions[1].key == "]", "Expected Cmd+] for 2-pane terminal split")
  assert(canvasFrames[#canvasFrames].x >= 600, "Highlight must jump to right terminal sub-pane")

  -- Hide highlight when Orca is in Settings view.
  mockOrcaState.ui.activeView = "settings"
  _G.orcaNavigation.refreshHighlight(app)
  assert(canvasVisible == false, "Highlight must hide outside workspace view")

  -- AC-1: Sidebar toggle (Tab b / Cmd+B / Cmd+L) updates immediately even while DB is stale.
  _G.orcaNavigation.resetTransientState()
  mockOrcaState = {
    worktreeId = "wt-ac1",
    ui = {
      activeView = "terminal",
      sidebarOpen = true,
      sidebarWidth = 280,
      rightSidebarOpen = false,
      rightSidebarWidth = 350,
      statusBarVisible = true,
    },
    settings = { experimentalAppRail = true },
    activeGroupId = "g-main",
    tabGroups = { { id = "g-main", activeTabId = "chat-1" } },
    tabGroupLayout = { type = "leaf", groupId = "g-main" },
    terminalLayoutsByTabId = {},
  }
  _G.orcaNavigation.refreshHighlight(app)
  assert(canvasFrames[#canvasFrames].x == 321, "Open sidebar must start highlight at 40+280+1=321")

  -- Press Tab b to hide sidebar; DB STILL has sidebarOpen=true!
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.b)) == true)
  assert(canvasFrames[#canvasFrames].x == 40, "Hiding sidebar must immediately move highlight to x=40")
  -- Even if a refresh runs before DB flushes, highlight must NOT jump back to stale x=321.
  _G.orcaNavigation.refreshHighlight(app)
  assert(canvasFrames[#canvasFrames].x == 40, "Stale DB sidebarOpen=true must not revert hidden sidebar highlight")
  -- Press Tab b again to re-open sidebar; highlight must immediately return to x=321.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.b)) == true)
  assert(canvasFrames[#canvasFrames].x == 321, "Re-opening sidebar must immediately return highlight to x=321")

  -- Passive Cmd+Shift+E toggles right sidebar optimistically without consuming the key.
  local beforeWidth = canvasFrames[#canvasFrames].w
  assert(keyTapCallback(keyEvent(hs.keycodes.map.l, { cmd = true })) == false)
  assert(canvasFrames[#canvasFrames].w == beforeWidth, "Cmd+L must no longer toggle right sidebar")
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e, { cmd = true, shift = true })) == false)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Shift+E must immediately shrink width by rightSidebarWidth"
  )
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e, { cmd = true, shift = true })) == false)
  assert(canvasFrames[#canvasFrames].w == beforeWidth, "Second Cmd+Shift+E must restore full width")

  -- Passive Cmd+Opt+1/3/4 open right sidebar optimistically without consuming the key.
  assert(keyTapCallback(keyEvent(hs.keycodes.map["1"], { cmd = true, alt = true })) == false)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Opt+1 must immediately shrink width by rightSidebarWidth"
  )
  -- Repeated Cmd+Opt+3 keeps right sidebar open (does not toggle it closed).
  assert(keyTapCallback(keyEvent(hs.keycodes.map["3"], { cmd = true, alt = true })) == false)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Opt+3 must keep right sidebar open"
  )
  assert(keyTapCallback(keyEvent(hs.keycodes.map["4"], { cmd = true, alt = true })) == false)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Opt+4 must keep right sidebar open"
  )
  -- Cmd+Shift+E closes it again.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e, { cmd = true, shift = true })) == false)
  assert(canvasFrames[#canvasFrames].w == beforeWidth, "Cmd+Shift+E must close right sidebar opened by Cmd+Opt+1..4")

  -- Cmd+Opt+2 opens right sidebar if closed and presses the Agents tab button.
  local agentsButton = element({
    AXRole = "AXButton",
    AXTitle = "Agents",
    AXDescription = "Agents",
    AXSize = { w = 32, h = 36 },
  })
  local explorerButton = element({
    AXRole = "AXButton",
    AXTitle = "Explorer (⌥⌘1)",
    AXDescription = "Explorer (⌥⌘1)",
    AXSize = { w = 32, h = 36 },
  })
  local activityBarGroup = element({
    AXRole = "AXGroup",
    AXChildren = { explorerButton, agentsButton },
  })
  mockAxWinElement = element({
    AXRole = "AXWindow",
    AXChildren = { activityBarGroup },
  })
  selectedMenuItems = {}
  buttonPresses = 0
  timers = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["2"], { cmd = true, alt = true })) == true)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Opt+2 from closed state must open right sidebar optimistically"
  )
  assert(#selectedMenuItems == 1 and selectedMenuItems[1][3] == "Toggle Right Sidebar")
  assert(#timers >= 1)
  timers[#timers].callback()
  assert(buttonPresses == 1, "Cmd+Opt+2 must press Agents button after opening right sidebar")

  -- Cmd+Opt+2 when right sidebar is already open immediately presses Agents without toggling sidebar.
  selectedMenuItems = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["2"], { cmd = true, alt = true })) == true)
  assert(#selectedMenuItems == 0, "Cmd+Opt+2 must not re-toggle an already-open right sidebar")
  assert(buttonPresses == 2, "Cmd+Opt+2 must immediately press Agents button when right sidebar is open")

  -- Cmd+Opt+5 opens Agent Deck tab (and ignores bottom status bar button with similar title).
  local statusBarDeckButton = element({
    AXRole = "AXButton",
    AXTitle = "Agent Deck",
    AXDescription = "Agent Deck",
    AXPosition = { x = 850, y = 780 },
    AXSize = { w = 88, h = 20 },
  })
  local agentDeckButton = element({
    AXRole = "AXButton",
    AXTitle = "Agent Deck for Orca: Agent Deck",
    AXDescription = "Agent Deck for Orca: Agent Deck",
    AXPosition = { x = 920, y = 18 },
    AXSize = { w = 36, h = 35 },
  })
  local agentInboxButton = element({
    AXRole = "AXButton",
    AXTitle = "Agent Inbox",
    AXDescription = "Agent Inbox",
    AXPosition = { x = 956, y = 18 },
    AXSize = { w = 36, h = 35 },
  })
  local fullActivityBarGroup = element({
    AXRole = "AXGroup",
    AXChildren = { explorerButton, agentsButton, agentDeckButton, agentInboxButton },
  })
  mockAxWinElement = element({
    AXRole = "AXWindow",
    AXChildren = { statusBarDeckButton, fullActivityBarGroup },
  })

  -- Close right sidebar first via Cmd+Shift+E so Cmd+Opt+5 tests opening from closed state.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e, { cmd = true, shift = true })) == false)
  assert(canvasFrames[#canvasFrames].w == beforeWidth)

  selectedMenuItems = {}
  pressedTitles = {}
  timers = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["5"], { cmd = true, alt = true })) == true)
  assert(
    canvasFrames[#canvasFrames].w == beforeWidth - 350,
    "Cmd+Opt+5 from closed state must open right sidebar optimistically"
  )
  assert(#selectedMenuItems == 1 and selectedMenuItems[1][3] == "Toggle Right Sidebar")
  assert(#timers >= 1)
  timers[#timers].callback()
  assert(
    #pressedTitles == 1 and pressedTitles[1] == "Agent Deck for Orca: Agent Deck",
    "Cmd+Opt+5 must press the Agent Deck right-sidebar tab, not the bottom status bar item"
  )

  -- Cmd+Opt+6 when right sidebar is already open immediately presses Agent Inbox without toggling sidebar.
  selectedMenuItems = {}
  pressedTitles = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["6"], { cmd = true, alt = true })) == true)
  assert(#selectedMenuItems == 0, "Cmd+Opt+6 must not re-toggle an already-open right sidebar")
  assert(
    #pressedTitles == 1 and pressedTitles[1] == "Agent Inbox",
    "Cmd+Opt+6 must immediately press Agent Inbox tab when right sidebar is open"
  )

  -- When a plugin tab button is not visible in AX, Cmd+Opt+6 falls back to `orca plugin open` after retries.
  mockAxWinElement = element({
    AXRole = "AXWindow",
    AXChildren = { activityBarGroup },
  })
  spawnedTasks = {}
  timers = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["6"], { cmd = true, alt = true })) == true)
  for _ = 1, 3 do
    assert(#timers >= 1)
    timers[#timers].callback()
  end
  assert(
    #spawnedTasks == 1
      and spawnedTasks[1].started
      and spawnedTasks[1].args[1] == "plugin"
      and spawnedTasks[1].args[2] == "open"
      and spawnedTasks[1].args[3] == "anthony-fp.agent-inbox",
    "Cmd+Opt+6 must fall back to orca plugin open when AX tab button is absent"
  )
  mockAxWinElement = nil

  -- Tab+c opens Orca's native "New tab" menu in the active pane via AXPress.
  do
    local prevReadState = _G.orcaNavigation.readState
    local splitState = {
      worktreeId = "wt-newtab",
      ui = {
        activeView = "terminal",
        sidebarOpen = true,
        sidebarWidth = 200,
        rightSidebarOpen = false,
        statusBarVisible = true,
      },
      settings = { experimentalAppRail = true },
      activeGroupId = "g-left",
      tabGroups = {
        { id = "g-left", activeTabId = "chat-1" },
        { id = "g-right", activeTabId = "chat-2" },
      },
      tabGroupLayout = {
        type = "split",
        direction = "horizontal",
        ratio = 0.5,
        first = { type = "leaf", groupId = "g-left" },
        second = { type = "leaf", groupId = "g-right" },
      },
      terminalLayoutsByTabId = {},
    }
    _G.orcaNavigation.readState = function()
      return splitState
    end

    local leftNewTabPressed = 0
    local rightNewTabPressed = 0
    local leftNewTabBtn = element({
      AXRole = "AXPopUpButton",
      AXTitle = "New tab",
      AXDescription = "New tab",
      AXFrame = { x = 310, y = 4, w = 26, h = 27 },
    })
    leftNewTabBtn.performAction = function(_, action)
      assert(action == "AXPress")
      leftNewTabPressed = leftNewTabPressed + 1
    end
    local rightNewTabBtn = element({
      AXRole = "AXPopUpButton",
      AXTitle = "New tab",
      AXDescription = "New tab",
      AXFrame = { x = 860, y = 4, w = 26, h = 27 },
    })
    rightNewTabBtn.performAction = function(_, action)
      assert(action == "AXPress")
      rightNewTabPressed = rightNewTabPressed + 1
    end
    mockAxWinElement = element({
      AXRole = "AXWindow",
      AXChildren = {
        element({ AXRole = "AXGroup", AXChildren = { leftNewTabBtn, rightNewTabBtn } }),
      },
    })

    _G.orcaNavigation.resetTransientState()
    keyActions = {}
    assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
    assert(keyTapCallback(keyEvent(hs.keycodes.map.c)) == true)
    assert(leftNewTabPressed == 1 and rightNewTabPressed == 0, "Tab+c must press left pane New tab button when g-left is active")
    assert(#keyActions == 0, "Tab+c must not send Cmd+T when New tab button AXPress succeeds")

    splitState.activeGroupId = "g-right"
    keyActions = {}
    assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
    assert(keyTapCallback(keyEvent(hs.keycodes.map.c)) == true)
    assert(leftNewTabPressed == 1 and rightNewTabPressed == 1, "Tab+c must press right pane New tab button when g-right is active")
    assert(#keyActions == 0, "Tab+c must not send Cmd+T when right pane New tab button AXPress succeeds")

    -- Restore readState and clear mockAxWinElement.
    _G.orcaNavigation.readState = prevReadState
    mockAxWinElement = nil
  end

  -- AC-2 & AC-3: Tab h splits right and immediately highlights ONLY the new right empty split pane.
  _G.orcaNavigation.resetTransientState()
  mockOrcaState.ui.sidebarOpen = false
  _G.orcaNavigation.refreshHighlight(app)
  local fullFrame = canvasFrames[#canvasFrames]
  assert(fullFrame.x == 40 and fullFrame.w == 1160, "Expected full unsplit content rect (40, w=1160)")

  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.h)) == true)
  local rightSplitFrame = canvasFrames[#canvasFrames]
  assert(rightSplitFrame.x == 40 + 580, "Tab h must highlight ONLY the new right half (x=620), got " .. tostring(rightSplitFrame.x))
  assert(rightSplitFrame.w == 580, "Tab h right split width must be 580, got " .. tostring(rightSplitFrame.w))

  -- Navigating left from the empty right split focuses the original left pane.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.l)) == true)
  assert(canvasFrames[#canvasFrames].x == 40 and canvasFrames[#canvasFrames].w == 580, "Tab l must move highlight to left half")
  if _G.orcaNavigation.clickTimer then _G.orcaNavigation.clickTimer:fire() end

  -- Navigating right moves back to the empty right split pane.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map[";"])) == true)
  assert(canvasFrames[#canvasFrames].x == 620 and canvasFrames[#canvasFrames].w == 580, "Tab ; must move highlight back to right half")
  if _G.orcaNavigation.clickTimer then _G.orcaNavigation.clickTimer:fire() end

  -- Closing the empty right split with Tab x immediately snaps highlight back to full width.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.x)) == true)
  assert(canvasFrames[#canvasFrames].x == 40 and canvasFrames[#canvasFrames].w == 1160, "Tab x on empty split must immediately restore full parent rect")

  -- Tab v splits down and immediately highlights ONLY the new bottom half.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.v)) == true)
  local bottomSplitFrame = canvasFrames[#canvasFrames]
  assert(bottomSplitFrame.y > 300 and bottomSplitFrame.h < 450, "Tab v must highlight ONLY the new bottom half")

  -- Promoting virtual split when a real new group appears in SQLite seamlessly reconciles it.
  mockOrcaState.tabGroups = {
    { id = "g-main", activeTabId = "chat-1" },
    { id = "g-real-new", activeTabId = "chat-new" },
  }
  mockOrcaState.tabGroupLayout = {
    type = "split",
    direction = "vertical",
    ratio = 0.5,
    first = { type = "leaf", groupId = "g-main" },
    second = { type = "leaf", groupId = "g-real-new" },
  }
  mockOrcaState.activeGroupId = "g-real-new"
  _G.orcaNavigation.refreshHighlight(app)
  assert(canvasFrames[#canvasFrames].y > 300, "Promoted real split group must stay highlighted in bottom half")

  -- AC-4: Manual mouse drag on a split divider immediately updates highlight without stale ratio memory.
  _G.orcaNavigation.resetTransientState()
  mockOrcaState = {
    worktreeId = "wt-ac4",
    ui = { activeView = "terminal", sidebarOpen = false, rightSidebarOpen = false, statusBarVisible = false },
    settings = { experimentalAppRail = false },
    activeGroupId = "g-left",
    tabGroups = {
      { id = "g-left", activeTabId = "chat-1" },
      { id = "g-right", activeTabId = "chat-2" },
    },
    tabGroupLayout = {
      type = "split",
      direction = "horizontal",
      ratio = 0.5,
      first = { type = "leaf", groupId = "g-left" },
      second = { type = "leaf", groupId = "g-right" },
    },
    terminalLayoutsByTabId = {},
  }
  _G.orcaNavigation.refreshHighlight(app)
  assert(canvasFrames[#canvasFrames].w == 600, "Initial 50/50 left pane width must be 600")
  assert(mouseTapCallback, "Mouse tap callback must be registered")
  local function mockMouseEvent(evType, x, y)
    return {
      getType = function() return evType end,
      getProperty = function() return nil end,
      location = function() return { x = x, y = y } end,
    }
  end
  -- Drag divider from x=600 to x=840 (ratio 0.70) while DB still says 0.50.
  mouseTapCallback(mockMouseEvent("leftMouseDown", 600, 300))
  mouseTapCallback(mockMouseEvent("leftMouseUp", 840, 300))
  assert(canvasFrames[#canvasFrames].w == 840, "Manual mouse divider drag must immediately resize highlight to 840, got " .. tostring(canvasFrames[#canvasFrames].w))

  -- Navigating to an AI chat pane clicks directly inside the bottom composer textarea so typing works immediately.
  _G.orcaNavigation.resetTransientState()
  mockOrcaState = {
    worktreeId = "wt-chat-focus",
    ui = { activeView = "terminal", sidebarOpen = false, rightSidebarOpen = false, statusBarVisible = false },
    settings = { experimentalAppRail = false },
    activeGroupId = "g-left",
    tabGroups = {
      { id = "g-left", activeTabId = "editor-1" },
      { id = "g-right-top", activeTabId = "structured-agent-session-abc" },
      { id = "g-right-bottom", activeTabId = "chat-short" },
    },
    unifiedTabs = {
      { id = "editor-1", contentType = "editor" },
      { id = "structured-agent-session-abc", contentType = "agent-session" },
      { id = "chat-short", contentType = "agent-session" },
    },
    tabGroupLayout = {
      type = "split",
      direction = "horizontal",
      ratio = 0.5,
      first = { type = "leaf", groupId = "g-left" },
      second = {
        type = "split",
        direction = "vertical",
        ratio = 0.8125,
        first = { type = "leaf", groupId = "g-right-top" },
        second = { type = "leaf", groupId = "g-right-bottom" },
      },
    },
    terminalLayoutsByTabId = {},
  }
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map[";"])) == true)
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1)
  assert(leftClicks[1].x == 900, "Normal chat pane clickX must be horizontally centered at 900, got " .. tostring(leftClicks[1].x))
  assert(leftClicks[1].y == 650 - 112, "Normal chat pane clickY must hit composer textarea at 538, got " .. tostring(leftClicks[1].y))

  -- Navigating down to a short AI chat pane (h=150) clicks inside its short composer textarea.
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.j)) == true)
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1)
  assert(leftClicks[1].x == 900)
  assert(leftClicks[1].y == 800 - 60, "Short chat pane clickY must hit composer textarea at 740, got " .. tostring(leftClicks[1].y))

  -- Navigating left back to an editor pane clicks its safe top-left margin (not composer bottom).
  leftClicks = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.l)) == true)
  _G.orcaNavigation.clickTimer:fire()
  assert(#leftClicks == 1)
  assert(leftClicks[1].x == 14 and leftClicks[1].y == 50, "Editor pane click must stay at safe top-left margin")

  -- Restore nil readState for remaining chord tests.
  _G.orcaNavigation.resetTransientState()
  _G.orcaNavigation.readState = function() return nil end

  -- Shifted Tab-prefix chords migrated from Herdr.
  assertOrcaChord("n", { shift = true }, { "cmd" }, "n")
  assertOrcaChord("w", { shift = true }, { "cmd", "alt" }, "r")
  assertOrcaChord("d", { shift = true }, { "cmd", "shift" }, "delete")
  assertOrcaChord("t", { shift = true }, { "cmd" }, "r")
  assertOrcaChord("x", { shift = true }, { "cmd" }, "w")

  -- Tab Shift+/ opens Orca's Help menu item.
  selectedMenuItems = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map["/"], { shift = true })) == true)
  assert(#selectedMenuItems == 1)
  assert(selectedMenuItems[1][1] == "Help" and selectedMenuItems[1][2] == "Explore Orca")

  -- Tab Tab immediately sends a marked literal Tab (down + up).
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(#postedEvents == 2, "Tab Tab must post marked Tab down and up")
  assert(postedEvents[1].key == "tab" and postedEvents[1].isDown == true)
  assert(postedEvents[2].key == "tab" and postedEvents[2].isDown == false)
  assert(postedEvents[1].properties.sourceUserData == 0x56494D)

  -- Tab Escape cancels prefix mode cleanly without replaying Tab.
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.escape)) == true)
  assert(#postedEvents == 0, "Tab Escape must not replay Tab")

  -- Tab followed by an unbound key replays Tab then the key, both marked.
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.a)) == true)
  assert(#postedEvents == 3, "Unbound followup must replay Tab down/up plus followup event")
  assert(postedEvents[1].key == "tab" and postedEvents[1].isDown == true)
  assert(postedEvents[2].key == "tab" and postedEvents[2].isDown == false)
  assert(postedEvents[3].keyCode == hs.keycodes.map.a)
  assert(postedEvents[3].properties.sourceUserData == 0x56494D)

  -- Timeout replays Tab if Orca stays frontmost, and drops it if focus moved.
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  timers[#timers]:fire()
  assert(#postedEvents == 2 and postedEvents[1].key == "tab")

  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  frontmostBundleID = "com.apple.Terminal"
  frontmostPid = 123
  timers[#timers]:fire()
  assert(#postedEvents == 0, "Timeout after switching away from Orca must not replay Tab")

  -- Non-Orca / non-Arc / non-Search apps do not intercept Tab.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == false)
  return
end

if mode == "search" then
  frontmostBundleID = "com.officecommun.search"
  frontmostPid = 88

  local function assertSearchMenu(followupKey, flags, expectedMenu)
    selectedMenuItems = {}
    keyActions = {}
    postedEvents = {}
    local leaderConsumed = keyTapCallback(keyEvent(hs.keycodes.map.tab))
    local followupConsumed = keyTapCallback(keyEvent(hs.keycodes.map[followupKey], flags))
    assert(leaderConsumed == true, "Tab leader was not consumed for Search " .. followupKey)
    assert(followupConsumed == true, "Followup was not consumed for Search " .. followupKey)
    assert(#selectedMenuItems == 1, "Expected one menu selection for Search " .. followupKey .. ", got " .. #selectedMenuItems)
    assert(selectedMenuItems[1][1] == expectedMenu[1] and selectedMenuItems[1][2] == expectedMenu[2],
      "Unexpected menu for Search " .. followupKey .. ": " .. table.concat(selectedMenuItems[1], " > "))
    assert(#keyActions == 0, "Unexpected keyStroke for Search menu action " .. followupKey)
  end

  local function assertSearchChord(followupKey, flags, expectedMods, expectedKey)
    selectedMenuItems = {}
    keyActions = {}
    postedEvents = {}
    local leaderConsumed = keyTapCallback(keyEvent(hs.keycodes.map.tab))
    local followupConsumed = keyTapCallback(keyEvent(hs.keycodes.map[followupKey], flags))
    assert(leaderConsumed == true, "Tab leader was not consumed for Search " .. followupKey)
    assert(followupConsumed == true, "Followup was not consumed for Search " .. followupKey)
    assert(#keyActions == 1, "Expected one keyStroke for Search " .. followupKey .. ", got " .. #keyActions)
    assert(keyActions[1].key == expectedKey, "Expected key " .. expectedKey .. ", got " .. tostring(keyActions[1].key))
    assert(
      table.concat(keyActions[1].modifiers, "+") == table.concat(expectedMods, "+"),
      "Expected modifiers " .. table.concat(expectedMods, "+") .. ", got " .. table.concat(keyActions[1].modifiers, "+")
    )
  end

  -- Split actions (h, v, - all open Search's side-by-side Split View).
  assertSearchMenu("h", nil, { "Tabs", "Split Current Page" })
  assertSearchMenu("v", nil, { "Tabs", "Split Current Page" })
  assertSearchMenu("-", nil, { "Tabs", "Split Current Page" })
  assertSearchMenu("f", nil, { "Tabs", "Separate Split Tabs" })

  -- Directional navigation: l/; focus left/right split panes; j/k move next/prev tab.
  assertSearchMenu("l", nil, { "Tabs", "Focus Left Page" })
  assertSearchMenu("left", nil, { "Tabs", "Focus Left Page" })
  assertSearchMenu(";", nil, { "Tabs", "Focus Right Page" })
  assertSearchMenu("right", nil, { "Tabs", "Focus Right Page" })
  assertSearchMenu("j", nil, { "Tabs", "Next Tab" })
  assertSearchMenu("down", nil, { "Tabs", "Next Tab" })
  assertSearchMenu("k", nil, { "Tabs", "Previous Tab" })
  assertSearchMenu("up", nil, { "Tabs", "Previous Tab" })

  -- Tab, sidebar, close, and app bindings matching Herdr.
  assertSearchChord("q", nil, { "cmd" }, "q")
  assertSearchChord("b", nil, { "cmd" }, "s")
  assertSearchChord("c", nil, { "cmd" }, "t")
  assertSearchMenu("p", nil, { "Tabs", "Previous Tab" })
  assertSearchMenu("n", nil, { "Tabs", "Next Tab" })
  for digit = 1, 9 do
    assertSearchChord(tostring(digit), nil, { "cmd" }, tostring(digit))
  end
  assertSearchChord("x", nil, { "cmd" }, "w")
  assertSearchChord("s", nil, { "cmd" }, ",")

  -- Shifted Tab-prefix bindings.
  assertSearchChord("n", { shift = true }, { "cmd" }, "n")
  assertSearchChord("d", { shift = true }, { "cmd", "shift" }, "w")
  assertSearchMenu("t", { shift = true }, { "Tabs", "Rename Tab" })
  assertSearchMenu("p", { shift = true }, { "Tabs", "Rename Tab" })

  -- Tab Shift+X closes both pages when in Split View, and falls back to Cmd+W otherwise.
  disabledMenuItems = {}
  assertSearchMenu("x", { shift = true }, { "Tabs", "Close Both Pages" })
  disabledMenuItems = { ["Tabs>Close Both Pages"] = true }
  assertSearchChord("x", { shift = true }, { "cmd" }, "w")
  disabledMenuItems = {}

  -- Tab Tab replays a literal Tab; Tab Escape cancels; unbound keys replay Tab + key.
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(#postedEvents == 2 and postedEvents[1].key == "tab" and postedEvents[2].key == "tab")

  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.escape)) == true)
  assert(#postedEvents == 0, "Tab Escape must not replay Tab")

  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.a)) == true)
  assert(#postedEvents == 3 and postedEvents[1].key == "tab" and postedEvents[3].keyCode == hs.keycodes.map.a)

  -- Timeout replays Tab if Search stays frontmost.
  postedEvents = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  timers[#timers]:fire()
  assert(#postedEvents == 2 and postedEvents[1].key == "tab")

  -- Search active-pane / active-window highlight tests:
  -- 1. Focused element inside a split pane AXGroup -> highlights exact pane frame.
  local hostingView = element({
    AXRole = "AXGroup",
    AXSubrole = "AXHostingView",
    AXFrame = { x = 0, y = 0, w = 1200, h = 800 },
  })
  local rightPane = element({
    AXRole = "AXGroup",
    AXSubrole = "",
    AXFrame = { x = 602, y = 0, w = 598, h = 800 },
  }, hostingView)
  local webArea = element({
    AXRole = "AXWebArea",
    AXSubrole = "",
    AXFrame = { x = 602, y = 0, w = 598, h = 1200 },
  }, rightPane)
  mockAxAppElement = element({ AXFocusedUIElement = webArea })
  canvasFrames = {}
  canvasVisible = false
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(canvasVisible == true)
  assert(
    canvasFrames[#canvasFrames].x == 602
      and canvasFrames[#canvasFrames].w == 598
      and canvasFrames[#canvasFrames].h == 800,
    "Expected AX pane highlight (602, 598x800)"
  )

  -- 2. Fallback to session.json split layout when AX focus is not inside a pane.
  mockAxAppElement = nil
  _G.searchNavigation.readSession = function()
    return {
      active = 0,
      splits = {
        { sizes = { 0.4, 0.6 }, focused = 1, axis = "horizontal", tabs = { 0, 1 } },
      },
    }
  end
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(
    canvasFrames[#canvasFrames].x == 480 and canvasFrames[#canvasFrames].w == 720,
    "Expected session.json split highlight (480, 720w)"
  )

  -- 3. Fallback to full window frame when not in a split.
  _G.searchNavigation.readSession = function()
    return { active = 0, splits = {} }
  end
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(
    canvasFrames[#canvasFrames].x == 0
      and canvasFrames[#canvasFrames].y == 0
      and canvasFrames[#canvasFrames].w == 1200
      and canvasFrames[#canvasFrames].h == 800,
    "Expected full-window highlight fallback"
  )

  -- 4. Tab+e enters Search sidebar focus mode, highlights sidebar, and cycles tabs with j/k.
  mockAxAppElement = element({ AXFocusedUIElement = webArea })
  selectedMenuItems = {}
  canvasFrames = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e)) == true)
  assert(_G.searchNavigation.isSidebarMode() == true, "Tab+e must enter Search sidebar mode")
  assert(#selectedMenuItems == 1 and selectedMenuItems[1][1] == "View" and selectedMenuItems[1][2] == "Show Sidebar")
  assert(canvasFrames[#canvasFrames].x == 0 and canvasFrames[#canvasFrames].w == 300,
    "Sidebar mode must highlight the sidebar strip (x=0, w=300)")

  -- j/down and k/up cycle tabs while staying in sidebar mode.
  selectedMenuItems = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.j)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.down)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.k)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.up)) == true)
  assert(_G.searchNavigation.isSidebarMode() == true, "j/k must keep Search in sidebar mode")
  assert(#selectedMenuItems == 4)
  assert(selectedMenuItems[1][2] == "Next Tab" and selectedMenuItems[2][2] == "Next Tab")
  assert(selectedMenuItems[3][2] == "Previous Tab" and selectedMenuItems[4][2] == "Previous Tab")

  -- Return exits sidebar mode and restores pane highlight.
  canvasFrames = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map["return"])) == true)
  assert(_G.searchNavigation.isSidebarMode() == false, "Return must exit sidebar mode")
  assert(canvasFrames[#canvasFrames].x == 602 and canvasFrames[#canvasFrames].w == 598)

  -- Tab inside sidebar mode exits sidebar mode and immediately enters prefix mode.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e)) == true)
  assert(_G.searchNavigation.isSidebarMode() == true)
  selectedMenuItems = {}
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(_G.searchNavigation.isSidebarMode() == false)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.h)) == true)
  assert(#selectedMenuItems == 1 and selectedMenuItems[1][2] == "Split Current Page")

  -- Unbound key inside sidebar mode exits sidebar mode and passes through.
  assert(keyTapCallback(keyEvent(hs.keycodes.map.tab)) == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.e)) == true)
  assert(_G.searchNavigation.isSidebarMode() == true)
  assert(keyTapCallback(keyEvent(hs.keycodes.map.a)) == false)
  assert(_G.searchNavigation.isSidebarMode() == false)

  -- 5. Card layout top-inset normalization: Search's SwiftUI AXGroup has topInset=0 while
  -- bottom/left/right are inset by 8px; the highlight must hug the card (y=8, h=784) with 10px radius.
  _G.searchNavigation.resetState()
  local cardRightPane = element({
    AXRole = "AXGroup",
    AXSubrole = "",
    AXFrame = { x = 604, y = 0, w = 588, h = 792 },
  }, hostingView)
  local cardWebArea = element({
    AXRole = "AXWebArea",
    AXSubrole = "",
    AXFrame = { x = 604, y = 0, w = 588, h = 1200 },
  }, cardRightPane)
  mockAxAppElement = element({ AXFocusedUIElement = cardWebArea })
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(
    canvasFrames[#canvasFrames].x == 604
      and canvasFrames[#canvasFrames].y == 8
      and canvasFrames[#canvasFrames].w == 588
      and canvasFrames[#canvasFrames].h == 784,
    "Expected card-hugging rect (604, 8, 588x784), got "
      .. canvasFrames[#canvasFrames].x .. "," .. canvasFrames[#canvasFrames].y
      .. " " .. canvasFrames[#canvasFrames].w .. "x" .. canvasFrames[#canvasFrames].h
  )
  assert(canvasElements and canvasElements[1].roundedRectRadii.xRadius == 10,
    "Card layout must use 10px rounded corners")
  assert(
    canvasElements
      and canvasElements[1].strokeColor.blue > 0.9
      and canvasElements[1].strokeColor.red < 0.3,
    "Search pane highlight must be blue"
  )

  -- 6. No-op diffing: refreshing again with identical geometry skips redundant canvas redraws.
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(#canvasFrames == 0, "Unchanged highlight geometry must not trigger redundant canvas redraws")

  -- 7. Fallback preserves observed 8px card inset when AX is unavailable.
  mockAxAppElement = nil
  mockAxWinElement = nil
  _G.searchNavigation.readSession = function()
    return { active = 0, splits = {} }
  end
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(
    canvasFrames[#canvasFrames].x == 8
      and canvasFrames[#canvasFrames].y == 8
      and canvasFrames[#canvasFrames].w == 1184
      and canvasFrames[#canvasFrames].h == 784,
    "Fallback after observing card layout must preserve 8px card inset"
  )

  -- 8. Direct AXWindow pane discovery ignores offscreen hidden sidebar and snaps on leftMouseDown
  -- without flickering back to the previously focused pane before AX focus settles.
  local cardLeftPane = element({
    AXRole = "AXGroup",
    AXSubrole = "",
    AXFrame = { x = 8, y = 0, w = 588, h = 792 },
  }, hostingView)
  local offscreenSidebar = element({
    AXRole = "AXGroup",
    AXSubrole = "",
    AXFrame = { x = -290, y = 0, w = 280, h = 800 },
  }, hostingView)
  local innerHosting = element({
    AXRole = "AXGroup",
    AXSubrole = "AXHostingView",
    AXChildren = { offscreenSidebar, cardLeftPane, cardRightPane },
  })
  mockAxWinElement = element({
    AXRole = "AXWindow",
    AXChildren = { innerHosting },
  })
  -- Currently focused on right pane; click inside left pane on leftMouseDown.
  mockAxAppElement = element({ AXFocusedUIElement = cardWebArea })
  assert(_G.searchNavigation.refreshHighlight() == true)
  canvasFrames = {}
  local function mouseEv(evType, pt)
    return {
      getType = function() return evType end,
      location = function() return pt end,
      getProperty = function() return 0 end,
    }
  end
  mouseTapCallback(mouseEv("leftMouseDown", { x = 200, y = 400 }))
  assert(
    #canvasFrames >= 1
      and canvasFrames[#canvasFrames].x == 8
      and canvasFrames[#canvasFrames].y == 8
      and canvasFrames[#canvasFrames].w == 588
      and canvasFrames[#canvasFrames].h == 784,
    "leftMouseDown inside left card must immediately snap highlight to left card"
  )
  -- Intermediate refresh while AX still reports right pane must hold the optimistic left card.
  canvasFrames = {}
  assert(_G.searchNavigation.refreshHighlight() == true)
  assert(#canvasFrames == 0, "Intermediate refresh before AX focus catches up must not flicker back")
  -- Once mouseUp + AX focus moves to left pane, highlight stays locked on left card.
  local leftWebArea = element({ AXRole = "AXWebArea", AXFrame = { x = 8, y = 0, w = 588, h = 800 } }, cardLeftPane)
  mockAxAppElement = element({ AXFocusedUIElement = leftWebArea })
  mouseTapCallback(mouseEv("leftMouseUp", { x = 200, y = 400 }))
  assert(_G.searchNavigation.refreshHighlight() == true)
  mockAxWinElement = nil

  -- 9. Overflowing AX rect is clamped strictly within the Search window bounds.
  local clamped = _G.searchNavigation.normalizeCardRect(
    { x = -20, y = -15, w = 1240, h = 830 },
    { x = 0, y = 0, w = 1200, h = 800 },
    false
  )
  assert(
    clamped and clamped.x == 0 and clamped.y == 0 and clamped.w == 1200 and clamped.h == 800,
    "Overflowing AX frame must be clamped to window bounds"
  )

  -- 10. Switching away from Search hides the highlight.
  frontmostBundleID = "com.apple.Terminal"
  assert(_G.searchNavigation.refreshHighlight() == false)
  assert(canvasVisible == false)
  return
end

local title = mode == "small" and "" or "A regular tab"
local size = mode == "small" and { w = 20, h = 20 } or { w = 180, h = 40 }
button = element({ AXRole = "AXButton", AXTitle = title, AXSize = size }, outline)

local leaderConsumed = keyTapCallback(keyEvent(hs.keycodes.map["\\"]))
local commandConsumed = keyTapCallback(keyEvent(hs.keycodes.map.x))
assert(leaderConsumed == true)
assert(commandConsumed == true)
assert(hoveredQueries == 1, "expected one hovered-tab lookup, got " .. hoveredQueries)

if mode == "small" then
  assert(buttonPresses == 0)
  assert(#selectedMenuItems == 0)
else
  assert(buttonPresses == 1, "expected one AXPress, got " .. buttonPresses)
  assert(#timers == 2)
  timers[#timers].callback()
  assert(#selectedMenuItems == 1)
  assert(selectedMenuItems[1][1] == "File")
  assert(selectedMenuItems[1][2] == "Archive Tab")
end
