require("hs.ipc")
hs.autoLaunch(true)

-- Retain long-lived Hammerspoon objects so garbage collection cannot disable them.
local hammerspoonConfig = {}
_G.hammerspoonConfig = hammerspoonConfig

-- Leader-key navigation for Arc (\), Orca (Tab), and Search (Tab, migrated from Herdr).
-- The leader is consumed only for matching app actions; a lone leader is
-- replayed after the timeout (or immediately via Tab Tab in Orca/Search) so normal
-- text entry and terminal completion remain possible.
local arcNavigation = _G.arcNavigation or {}
_G.arcNavigation = arcNavigation

local function stopStoredTimer(name)
  local timer = arcNavigation[name]
  if timer then
    timer:stop()
    arcNavigation[name] = nil
  end
end

stopStoredTimer("prefixTimer")
stopStoredTimer("commandTimer")
stopStoredTimer("archiveTimer")
stopStoredTimer("openGoogleTimer")
stopStoredTimer("openGoogleSubmitTimer")

if arcNavigation.keyTap then
  arcNavigation.keyTap:stop()
end

local ARC_BUNDLE_ID = "company.thebrowser.Browser"
local ORCA_BUNDLE_ID = "com.stablyai.orca"
local SEARCH_BUNDLE_ID = "com.officecommun.search"
local PREFIX_TIMEOUT = 1.25
local REPLAY_MARKER = 0x56494D
local EVENT_SOURCE_USER_DATA = hs.eventtap.event.properties.eventSourceUserData
local keycodes = hs.keycodes.map

local function isArcFrontmost()
  local app = hs.application.frontmostApplication()
  return app ~= nil and app:bundleID() == ARC_BUNDLE_ID
end

local function isPlainKey(flags)
  return not (flags.cmd or flags.alt or flags.ctrl or flags.shift)
end

local function isShiftOnlyKey(flags)
  return flags.shift and not (flags.cmd or flags.alt or flags.ctrl)
end

local function axAttribute(element, name)
  local ok, value = pcall(function()
    return element:attributeValue(name)
  end)
  if ok then
    return value
  end
  return nil
end

local function isArcSidebarTabButton(element, window)
  local frame = window:frame()
  local sawTabContainer = false
  local current = element

  while current do
    local role = axAttribute(current, "AXRole")
    if role == "AXOutline" then
      sawTabContainer = true
    elseif
      role == "AXList"
      and axAttribute(current, "AXSubrole") == "AXSectionList"
    then
      sawTabContainer = true
    elseif role == "AXScrollArea" and sawTabContainer then
      local position = axAttribute(current, "AXPosition")
      local size = axAttribute(current, "AXSize")
      if
        position
        and size
        and math.abs(position.x - frame.x) <= 24
        and size.w <= math.min(600, frame.w * 0.5)
        and size.h >= 100
      then
        return true
      end
    end
    current = axAttribute(current, "AXParent")
  end

  return false
end

local function hoveredArcTabButton(app)
  local window = app:focusedWindow() or app:mainWindow()
  if not window then
    return nil
  end

  local element = hs.axuielement.systemElementAtPosition(hs.mouse.absolutePosition())
  while element do
    if axAttribute(element, "AXRole") == "AXButton" then
      if isArcSidebarTabButton(element, window) then
        return element
      end
      return nil
    end
    element = axAttribute(element, "AXParent")
  end
  return nil
end

local function postMarkedKey(key, isDown)
  local event = hs.eventtap.event.newKeyEvent({}, key, isDown)
  event:setProperty(EVENT_SOURCE_USER_DATA, REPLAY_MARKER)
  event:post()
end

local waitingForPrefix = false
local prefixApplicationPid
local prefixKey
local prefixTimer

local function stopPrefixTimer()
  if prefixTimer then
    prefixTimer:stop()
    prefixTimer = nil
  end
  arcNavigation.prefixTimer = nil
end

local function replayPrefix(key)
  if not key then
    return
  end
  postMarkedKey(key, true)
  postMarkedKey(key, false)
end

local function clearPrefix(replay)
  stopPrefixTimer()
  local keyToReplay = prefixKey
  if waitingForPrefix and replay then
    local app = hs.application.frontmostApplication()
    if app and app:pid() == prefixApplicationPid then
      replayPrefix(keyToReplay)
    end
  end
  waitingForPrefix = false
  prefixApplicationPid = nil
  prefixKey = nil
end

local function replayPrefixAndEvent(event)
  local keyToReplay = prefixKey
  clearPrefix(false)
  replayPrefix(keyToReplay)

  local replayedEvent = event:copy()
  replayedEvent:setProperty(EVENT_SOURCE_USER_DATA, REPLAY_MARKER)
  replayedEvent:post()
end

local function sendShortcut(modifiers, key)
  hs.eventtap.keyStroke(modifiers, key, 0)
end

local function addRightArcSplit()
  local app = hs.application.frontmostApplication()
  if app and app:bundleID() == ARC_BUNDLE_ID then
    app:selectMenuItem({ "View", "Add Split View" })
  end
end

local function runArcCommand(command)
  stopStoredTimer("commandTimer")
  if not isArcFrontmost() then
    return
  end

  sendShortcut({ "cmd" }, "t")
  arcNavigation.commandTimer = hs.timer.doAfter(0.25, function()
    arcNavigation.commandTimer = nil
    if not isArcFrontmost() then
      return
    end

    hs.eventtap.keyStrokes(command)
    arcNavigation.commandTimer = hs.timer.doAfter(0.15, function()
      arcNavigation.commandTimer = nil
      if isArcFrontmost() then
        sendShortcut({}, "return")
      end
    end)
  end)
end

local function archiveHoveredArcTab()
  local app = hs.application.frontmostApplication()
  local button = app and hoveredArcTabButton(app)
  if not button then
    return
  end

  local title = axAttribute(button, "AXTitle")
  local size = axAttribute(button, "AXSize")
  local smallUntitledButton = (title == nil or title == "")
    and size
    and size.w < 60
    and size.h < 60

  if smallUntitledButton then
    return
  end

  local ok = pcall(function()
    button:performAction("AXPress")
  end)
  if not ok then
    return
  end

  stopStoredTimer("archiveTimer")
  arcNavigation.archiveTimer = hs.timer.doAfter(0.15, function()
    arcNavigation.archiveTimer = nil
    local currentApp = hs.application.frontmostApplication()
    if currentApp and currentApp:bundleID() == ARC_BUNDLE_ID then
      currentApp:selectMenuItem({ "File", "Archive Tab" })
    end
  end)
end

-- Orca layout-aware 2D pane navigation and active-pane highlight overlay.
local orcaNavigation = _G.orcaNavigation or {}
_G.orcaNavigation = orcaNavigation

local function cleanupOrcaResources()
  if orcaNavigation.refreshTimer then
    orcaNavigation.refreshTimer:stop()
    orcaNavigation.refreshTimer = nil
  end
  if orcaNavigation.followupRefreshTimer then
    orcaNavigation.followupRefreshTimer:stop()
    orcaNavigation.followupRefreshTimer = nil
  end
  if orcaNavigation.clickTimer then
    orcaNavigation.clickTimer:stop()
    orcaNavigation.clickTimer = nil
  end
  if orcaNavigation.dragTimer then
    orcaNavigation.dragTimer:stop()
    orcaNavigation.dragTimer = nil
  end
  if orcaNavigation.rightSidebarTabTimer then
    orcaNavigation.rightSidebarTabTimer:stop()
    orcaNavigation.rightSidebarTabTimer = nil
  end
  if orcaNavigation.settleTimers then
    for _, timer in ipairs(orcaNavigation.settleTimers) do
      timer:stop()
    end
    orcaNavigation.settleTimers = nil
  end
  if orcaNavigation.walTimer then
    orcaNavigation.walTimer:stop()
    orcaNavigation.walTimer = nil
  end
  if orcaNavigation.appWatcher then
    orcaNavigation.appWatcher:stop()
    orcaNavigation.appWatcher = nil
  end
  if orcaNavigation.dbWatcher then
    orcaNavigation.dbWatcher:stop()
    orcaNavigation.dbWatcher = nil
  end
  if orcaNavigation.windowFilter then
    orcaNavigation.windowFilter:unsubscribeAll()
    orcaNavigation.windowFilter = nil
  end
  if orcaNavigation.mouseTap then
    orcaNavigation.mouseTap:stop()
    orcaNavigation.mouseTap = nil
  end
  if orcaNavigation.canvas then
    pcall(function()
      orcaNavigation.canvas:delete()
    end)
    orcaNavigation.canvas = nil
  end
end

cleanupOrcaResources()

local ORCA_PROFILE_DIR = (os.getenv("HOME") or "")
  .. "/Library/Application Support/orca/profiles/local-default"
local ORCA_DB_PATH = ORCA_PROFILE_DIR .. "/profile-state.db"
local ORCA_DB_WAL_PATH = ORCA_DB_PATH .. "-wal"
local ORCA_APP_RAIL_WIDTH = 40
local ORCA_TAB_BAR_HEIGHT = 36
local ORCA_STATUS_BAR_HEIGHT = 25
local ORCA_BORDER_WIDTH = 2
local ORCA_RESIZE_BORDER_WIDTH = 3
local ORCA_HIGHLIGHT_COLOR = { red = 0.23, green = 0.51, blue = 0.96, alpha = 0.92 }
local ORCA_RESIZE_HIGHLIGHT_COLOR = { red = 0.98, green = 0.75, blue = 0.14, alpha = 0.96 }
local ORCA_OPTIMISTIC_TTL = 1.5
local ORCA_RATIO_OPTIMISTIC_TTL = 2.5
local ORCA_UI_OPTIMISTIC_TTL = 3.5
local ORCA_TERM_SPLIT_TTL = 1.8
local ORCA_SPLIT_MIN_RATIO = 0.15
local ORCA_SPLIT_MAX_RATIO = 0.85
local ORCA_RESIZE_STEP_PX = 80
local ORCA_WAL_POLL_INTERVAL = 0.12

local orcaOptimisticUi = {
  sidebarOpen = nil,
  rightSidebarOpen = nil,
}
local orcaOptimisticPane = nil
local orcaOptimisticRatios = {}
local orcaVirtualSplits = {}
local orcaOptimisticTermSplit = nil
local orcaVirtualSplitCounter = 0
local orcaZoomState = nil
local orcaResizeMode = false
local orcaResizePid = nil
local orcaLastWalSignature = nil
local orcaLastWinFrameSignature = nil
local orcaActiveMouseDrag = nil
local orcaPassiveSuppression = {}

local function clamp(value, minVal, maxVal)
  if value < minVal then
    return minVal
  end
  if value > maxVal then
    return maxVal
  end
  return value
end

local function jsonDecode(raw)
  if type(raw) ~= "string" or raw == "" or not hs.json or not hs.json.decode then
    return nil
  end
  local ok, decoded = pcall(hs.json.decode, raw)
  if ok then
    return decoded
  end
  return nil
end

local function jsonEncodeKey(parts)
  local encoded = {}
  for i = 1, #parts do
    local s = tostring(parts[i]):gsub("\\", "\\\\"):gsub('"', '\\"')
    encoded[i] = '"' .. s .. '"'
  end
  return "[" .. table.concat(encoded, ",") .. "]"
end

local function nowSeconds()
  if hs.timer and hs.timer.secondsSinceEpoch then
    return hs.timer.secondsSinceEpoch()
  end
  return os.time()
end

local function effectiveUiBool(field, dbValue, defaultValue)
  local base = defaultValue
  if dbValue ~= nil then
    base = dbValue == true
  end
  local override = orcaOptimisticUi[field]
  if not override then
    return base
  end
  if dbValue ~= nil and (dbValue == true) == override.value then
    orcaOptimisticUi[field] = nil
    return override.value
  end
  if nowSeconds() - override.at > ORCA_UI_OPTIMISTIC_TTL then
    orcaOptimisticUi[field] = nil
    return base
  end
  return override.value
end

local function computeOrcaContentRect(winFrame, ui, settings)
  local railWidth = (settings and settings.experimentalAppRail == false) and 0 or ORCA_APP_RAIL_WIDTH
  local sidebarOpen = effectiveUiBool("sidebarOpen", ui and ui.sidebarOpen, true)
  local rightSidebarOpen = effectiveUiBool("rightSidebarOpen", ui and ui.rightSidebarOpen, false)
  local leftSidebar = sidebarOpen and ((ui and tonumber(ui.sidebarWidth)) or 280) or 0
  local leftOffset = railWidth + leftSidebar + (leftSidebar > 0 and 1 or 0)
  local rightSidebar = rightSidebarOpen and ((ui and tonumber(ui.rightSidebarWidth)) or 350) or 0
  local bottomOffset = (ui and ui.statusBarVisible == false) and 0 or ORCA_STATUS_BAR_HEIGHT

  return {
    x = winFrame.x + leftOffset,
    y = winFrame.y,
    w = math.max(1, winFrame.w - leftOffset - rightSidebar),
    h = math.max(1, winFrame.h - bottomOffset),
  }
end

local function effectiveSplitRatio(splitKey, dbRatio)
  local baseRatio = clamp(tonumber(dbRatio) or 0.5, 0.05, 0.95)
  local override = orcaOptimisticRatios[splitKey]
  if not override then
    return baseRatio
  end
  local age = nowSeconds() - override.at
  if math.abs(baseRatio - override.ratio) < 0.01 then
    orcaOptimisticRatios[splitKey] = nil
    return baseRatio
  end
  -- If DB ratio moved away from the pre-drag ratio (e.g. another resize landed), trust DB.
  if override.prevDbRatio ~= nil and math.abs(baseRatio - override.prevDbRatio) > 0.015 then
    orcaOptimisticRatios[splitKey] = nil
    return baseRatio
  end
  if age > ORCA_RATIO_OPTIMISTIC_TTL then
    orcaOptimisticRatios[splitKey] = nil
    return baseRatio
  end
  return override.ratio
end

local function countTerminalLeaves(node)
  if not node or type(node) ~= "table" then
    return 0
  end
  if node.type == "split" and node.first and node.second then
    return countTerminalLeaves(node.first) + countTerminalLeaves(node.second)
  end
  return node.leafId and 1 or 0
end

local function replaceTerminalLeafWithSplit(node, targetLeafId, direction, virtualLeafId)
  if not node or type(node) ~= "table" then
    return node, false
  end
  if node.type == "split" and node.first and node.second then
    local nextFirst, replacedFirst = replaceTerminalLeafWithSplit(node.first, targetLeafId, direction, virtualLeafId)
    if replacedFirst then
      return {
        type = "split",
        direction = node.direction,
        ratio = node.ratio,
        first = nextFirst,
        second = node.second,
      }, true
    end
    local nextSecond, replacedSecond = replaceTerminalLeafWithSplit(node.second, targetLeafId, direction, virtualLeafId)
    if replacedSecond then
      return {
        type = "split",
        direction = node.direction,
        ratio = node.ratio,
        first = node.first,
        second = nextSecond,
      }, true
    end
    return node, false
  end
  if node.leafId == targetLeafId then
    return {
      type = "split",
      direction = direction,
      ratio = 0.5,
      first = { type = "leaf", leafId = targetLeafId },
      second = { type = "leaf", leafId = virtualLeafId },
    }, true
  end
  return node, false
end

local function replaceGroupLeafWithVirtualSplit(node, vs)
  if not node or type(node) ~= "table" then
    return node, false
  end
  if node.type == "split" and node.first and node.second then
    local nextFirst, replacedFirst = replaceGroupLeafWithVirtualSplit(node.first, vs)
    if replacedFirst then
      return {
        type = "split",
        direction = node.direction,
        ratio = node.ratio,
        virtualSplit = node.virtualSplit,
        first = nextFirst,
        second = node.second,
      }, true
    end
    local nextSecond, replacedSecond = replaceGroupLeafWithVirtualSplit(node.second, vs)
    if replacedSecond then
      return {
        type = "split",
        direction = node.direction,
        ratio = node.ratio,
        virtualSplit = node.virtualSplit,
        first = node.first,
        second = nextSecond,
      }, true
    end
    return node, false
  end
  if node.groupId == vs.targetGroupId then
    return {
      type = "split",
      direction = vs.direction,
      ratio = vs.ratio,
      virtualSplit = vs,
      first = node,
      second = {
        type = "leaf",
        groupId = vs.id,
        isVirtualLanding = true,
        virtualSplit = vs,
      },
    }, true
  end
  return node, false
end

local function reconcileVirtualSplits(worktreeId, dbGroups)
  local list = orcaVirtualSplits[worktreeId]
  if not list or #list == 0 then
    return nil
  end

  local currentGroupSet = {}
  for _, g in ipairs(dbGroups or {}) do
    if g.id then
      currentGroupSet[g.id] = true
    end
  end

  -- Count how many brand-new real groups appeared since the earliest virtual split.
  local newRealIds = {}
  local earliest = list[1]
  for gid in pairs(currentGroupSet) do
    if not earliest.knownGroupIds[gid] then
      newRealIds[#newRealIds + 1] = gid
    end
  end

  local promotedVirtualIds = {}
  local remainingToPromote = #newRealIds
  if remainingToPromote > 0 then
    -- Prefer promoting the currently focused virtual pane first.
    if orcaOptimisticPane and orcaOptimisticPane.worktreeId == worktreeId then
      for _, vs in ipairs(list) do
        if vs.id == orcaOptimisticPane.id and remainingToPromote > 0 then
          promotedVirtualIds[vs.id] = true
          remainingToPromote = remainingToPromote - 1
          break
        end
      end
    end
    for _, vs in ipairs(list) do
      if remainingToPromote <= 0 then
        break
      end
      if not promotedVirtualIds[vs.id] then
        promotedVirtualIds[vs.id] = true
        remainingToPromote = remainingToPromote - 1
      end
    end
  end

  local kept = {}
  local virtualIdsKept = {}

  for _, vs in ipairs(list) do
    if not promotedVirtualIds[vs.id] then
      local targetExists = currentGroupSet[vs.targetGroupId] or virtualIdsKept[vs.targetGroupId]
      if targetExists then
        for _, gid in ipairs(newRealIds) do
          vs.knownGroupIds[gid] = true
        end
        kept[#kept + 1] = vs
        virtualIdsKept[vs.id] = true
      else
        promotedVirtualIds[vs.id] = true
      end
    end
  end

  if #kept == 0 then
    orcaVirtualSplits[worktreeId] = nil
  else
    orcaVirtualSplits[worktreeId] = kept
  end

  if orcaOptimisticPane and orcaOptimisticPane.worktreeId == worktreeId and promotedVirtualIds[orcaOptimisticPane.id] then
    orcaOptimisticPane = nil
  end

  return orcaVirtualSplits[worktreeId]
end

local function removeVirtualSplit(worktreeId, virtualGroupId)
  local list = orcaVirtualSplits[worktreeId]
  if not list then
    return nil
  end
  local removed = nil
  local kept = {}
  for _, vs in ipairs(list) do
    if vs.id == virtualGroupId then
      removed = vs
    elseif removed and vs.targetGroupId == virtualGroupId then
      -- Also drop any nested virtual splits hanging off the closed virtual pane.
    else
      kept[#kept + 1] = vs
    end
  end
  orcaVirtualSplits[worktreeId] = (#kept > 0) and kept or nil
  return removed
end

local function copyAncestors(ancestors, extra)
  local nextAncestors = {}
  for i = 1, #ancestors do
    nextAncestors[i] = ancestors[i]
  end
  nextAncestors[#nextAncestors + 1] = extra
  return nextAncestors
end

local function flattenTerminalLayout(
  node,
  rect,
  worktreeId,
  tabId,
  groupId,
  activeGroupId,
  activeLeafId,
  path,
  ancestors,
  out
)
  if not node or type(node) ~= "table" then
    return
  end

  if node.type == "split" and node.first and node.second then
    local splitKey = worktreeId .. "|t:" .. tostring(tabId) .. ":" .. path
    local ratio = effectiveSplitRatio(splitKey, node.ratio)
    local firstPath = path == "" and "first" or (path .. ".first")
    local secondPath = path == "" and "second" or (path .. ".second")
    -- Orca terminalLayoutsByTabId uses direction="vertical" for side-by-side (left/right)
    -- and direction="horizontal" for stacked (top/bottom).
    if node.direction == "vertical" then
      local firstW = rect.w * ratio
      local splitMetaFirst = {
        splitKey = splitKey,
        kind = "terminal",
        axis = "horizontal",
        side = "first",
        ratio = ratio,
        rect = rect,
      }
      local splitMetaSecond = {
        splitKey = splitKey,
        kind = "terminal",
        axis = "horizontal",
        side = "second",
        ratio = ratio,
        rect = rect,
      }
      flattenTerminalLayout(
        node.first,
        { x = rect.x, y = rect.y, w = firstW, h = rect.h },
        worktreeId,
        tabId,
        groupId,
        activeGroupId,
        activeLeafId,
        firstPath,
        copyAncestors(ancestors, splitMetaFirst),
        out
      )
      flattenTerminalLayout(
        node.second,
        { x = rect.x + firstW, y = rect.y, w = rect.w - firstW, h = rect.h },
        worktreeId,
        tabId,
        groupId,
        activeGroupId,
        activeLeafId,
        secondPath,
        copyAncestors(ancestors, splitMetaSecond),
        out
      )
    else
      local firstH = rect.h * ratio
      local splitMetaFirst = {
        splitKey = splitKey,
        kind = "terminal",
        axis = "vertical",
        side = "first",
        ratio = ratio,
        rect = rect,
      }
      local splitMetaSecond = {
        splitKey = splitKey,
        kind = "terminal",
        axis = "vertical",
        side = "second",
        ratio = ratio,
        rect = rect,
      }
      flattenTerminalLayout(
        node.first,
        { x = rect.x, y = rect.y, w = rect.w, h = firstH },
        worktreeId,
        tabId,
        groupId,
        activeGroupId,
        activeLeafId,
        firstPath,
        copyAncestors(ancestors, splitMetaFirst),
        out
      )
      flattenTerminalLayout(
        node.second,
        { x = rect.x, y = rect.y + firstH, w = rect.w, h = rect.h - firstH },
        worktreeId,
        tabId,
        groupId,
        activeGroupId,
        activeLeafId,
        secondPath,
        copyAncestors(ancestors, splitMetaSecond),
        out
      )
    end
    return
  end

  local leafId = node.leafId
  if not leafId then
    return
  end

  out[#out + 1] = {
    id = groupId .. ":" .. leafId,
    groupId = groupId,
    leafId = leafId,
    isTerminalSubPane = true,
    hasExpandedTerminal = false,
    ancestors = ancestors,
    rect = rect,
    highlightRect = rect,
    clickX = rect.x + math.min(12, rect.w * 0.5),
    clickY = rect.y + math.min(12, rect.h * 0.5),
    isActive = (groupId == activeGroupId) and (leafId == activeLeafId),
  }
end

local function flattenOrcaLayout(state, contentRect)
  local panes = {}
  local worktreeId = state.worktreeId or ""
  local activeGroupId = state.activeGroupId
  local tabGroupsById = {}
  for _, group in ipairs(state.tabGroups or {}) do
    if group.id then
      tabGroupsById[group.id] = group
    end
  end
  local tabContentTypeById = {}
  for _, tab in ipairs(state.unifiedTabs or {}) do
    if tab.id and tab.contentType then
      tabContentTypeById[tab.id] = tab.contentType
    end
  end

  local function walkGroup(node, rect, path, ancestors)
    if not node or type(node) ~= "table" then
      return
    end

    if node.type == "split" and node.first and node.second then
      local splitKey = worktreeId .. "|g:" .. path
      local dbRatio = clamp(tonumber(node.ratio) or 0.5, 0.05, 0.95)
      local ratio = node.virtualSplit and clamp(tonumber(node.virtualSplit.ratio) or 0.5, ORCA_SPLIT_MIN_RATIO, ORCA_SPLIT_MAX_RATIO)
        or effectiveSplitRatio(splitKey, node.ratio)
      local firstPath = path == "" and "first" or (path .. ".first")
      local secondPath = path == "" and "second" or (path .. ".second")
      -- Orca tabGroupLayouts uses direction="horizontal" for side-by-side (left/right)
      -- and direction="vertical" for stacked (top/bottom).
      if node.direction == "horizontal" then
        local firstW = rect.w * ratio
        walkGroup(
          node.first,
          { x = rect.x, y = rect.y, w = firstW, h = rect.h },
          firstPath,
          copyAncestors(ancestors, {
            splitKey = splitKey,
            kind = "group",
            axis = "horizontal",
            side = "first",
            ratio = ratio,
            dbRatio = dbRatio,
            virtualSplit = node.virtualSplit,
            rect = rect,
          })
        )
        walkGroup(
          node.second,
          { x = rect.x + firstW, y = rect.y, w = rect.w - firstW, h = rect.h },
          secondPath,
          copyAncestors(ancestors, {
            splitKey = splitKey,
            kind = "group",
            axis = "horizontal",
            side = "second",
            ratio = ratio,
            dbRatio = dbRatio,
            virtualSplit = node.virtualSplit,
            rect = rect,
          })
        )
      else
        local firstH = rect.h * ratio
        walkGroup(
          node.first,
          { x = rect.x, y = rect.y, w = rect.w, h = firstH },
          firstPath,
          copyAncestors(ancestors, {
            splitKey = splitKey,
            kind = "group",
            axis = "vertical",
            side = "first",
            ratio = ratio,
            dbRatio = dbRatio,
            virtualSplit = node.virtualSplit,
            rect = rect,
          })
        )
        walkGroup(
          node.second,
          { x = rect.x, y = rect.y + firstH, w = rect.w, h = rect.h - firstH },
          secondPath,
          copyAncestors(ancestors, {
            splitKey = splitKey,
            kind = "group",
            axis = "vertical",
            side = "second",
            ratio = ratio,
            dbRatio = dbRatio,
            virtualSplit = node.virtualSplit,
            rect = rect,
          })
        )
      end
      return
    end

    local groupId = node.groupId
    if not groupId then
      return
    end

    local group = tabGroupsById[groupId]
    local activeTabId = group and group.activeTabId or nil
    local termLayout = activeTabId and state.terminalLayoutsByTabId and state.terminalLayoutsByTabId[activeTabId] or nil
    local effectiveTermRoot = termLayout and termLayout.root or nil
    local effectiveTermActiveLeaf = termLayout and termLayout.activeLeafId or nil

    if
      termLayout
      and orcaOptimisticTermSplit
      and orcaOptimisticTermSplit.worktreeId == worktreeId
      and orcaOptimisticTermSplit.tabId == activeTabId
    then
      local leafCount = countTerminalLeaves(effectiveTermRoot)
      if leafCount > orcaOptimisticTermSplit.baseLeafCount or (nowSeconds() - orcaOptimisticTermSplit.at) > ORCA_TERM_SPLIT_TTL then
        orcaOptimisticTermSplit = nil
      elseif effectiveTermRoot then
        local splitRoot, replaced = replaceTerminalLeafWithSplit(
          effectiveTermRoot,
          orcaOptimisticTermSplit.parentLeafId,
          orcaOptimisticTermSplit.direction,
          orcaOptimisticTermSplit.virtualLeafId
        )
        if replaced then
          effectiveTermRoot = splitRoot
          effectiveTermActiveLeaf = orcaOptimisticTermSplit.virtualLeafId
        end
      end
    end

    local bodyRect = {
      x = rect.x,
      y = rect.y + ORCA_TAB_BAR_HEIGHT,
      w = rect.w,
      h = math.max(1, rect.h - ORCA_TAB_BAR_HEIGHT),
    }

    if termLayout and effectiveTermRoot and effectiveTermRoot.type == "split" and not termLayout.expandedLeafId then
      local startIdx = #panes + 1
      flattenTerminalLayout(
        effectiveTermRoot,
        bodyRect,
        worktreeId,
        activeTabId,
        groupId,
        activeGroupId,
        effectiveTermActiveLeaf,
        "",
        ancestors,
        panes
      )
      local countInGroup = #panes - startIdx + 1
      for idx = startIdx, #panes do
        panes[idx].terminalSubPaneCount = countInGroup
        panes[idx].isTerminalTab = true
        panes[idx].activeTabId = activeTabId
        panes[idx].groupRect = rect
      end
      return
    end

    local contentType = activeTabId and tabContentTypeById[activeTabId] or nil
    local isChatPane = (contentType == "agent-session" or contentType == "room")
      or (
        not termLayout
        and type(activeTabId) == "string"
        and activeTabId:sub(1, 25) == "structured-agent-session-"
      )

    local clickX = bodyRect.x + math.min(14, bodyRect.w * 0.5)
    local clickY = bodyRect.y + math.min(14, bodyRect.h * 0.5)
    if node.isVirtualLanding == true then
      -- Focus the centered "Search agents and files" input inside an empty split landing pane.
      clickX = bodyRect.x + bodyRect.w * 0.5
      clickY = clamp(bodyRect.y + bodyRect.h * 0.5 - 98, bodyRect.y + 18, bodyRect.y + bodyRect.h - 18)
    elseif isChatPane then
      -- Focus directly inside the AI chat composer textarea ("Ask anything, @ or /")
      -- so typing starts immediately without needing to click the input box.
      clickX = rect.x + rect.w * 0.5
      if rect.h >= 190 then
        clickY = rect.y + rect.h - 112
      else
        clickY = math.max(bodyRect.y + 44, rect.y + rect.h - 60)
      end
    end

    panes[#panes + 1] = {
      id = groupId,
      groupId = groupId,
      activeTabId = activeTabId,
      contentType = contentType,
      isChatPane = isChatPane,
      leafId = effectiveTermActiveLeaf,
      isTerminalTab = termLayout ~= nil,
      isTerminalSubPane = false,
      isVirtualLanding = node.isVirtualLanding == true,
      virtualSplit = node.virtualSplit,
      hasExpandedTerminal = termLayout ~= nil and termLayout.expandedLeafId ~= nil,
      terminalSubPaneCount = 1,
      ancestors = ancestors,
      rect = rect,
      groupRect = rect,
      highlightRect = rect,
      clickX = clickX,
      clickY = clickY,
      isActive = (groupId == activeGroupId),
    }
  end

  local root = state.tabGroupLayout
  if not root and activeGroupId then
    root = { type = "leaf", groupId = activeGroupId }
  end
  local activeVirtualSplits = reconcileVirtualSplits(worktreeId, state.tabGroups)
  if root and activeVirtualSplits then
    for _, vs in ipairs(activeVirtualSplits) do
      root = replaceGroupLeafWithVirtualSplit(root, vs)
    end
  end
  if root then
    walkGroup(root, contentRect, "", {})
  end

  return panes
end

local function selectNeighborPane(panes, current, direction)
  if not panes or not current then
    return nil
  end

  local cur = current.rect
  local curCx = cur.x + cur.w * 0.5
  local curCy = cur.y + cur.h * 0.5
  local eps = 4
  local best = nil
  local bestHasOverlap = false
  local bestPrimary = math.huge
  local bestSecondary = math.huge

  for _, cand in ipairs(panes) do
    if cand.id ~= current.id then
      local r = cand.rect
      local inDir = false
      local primary = math.huge
      local overlap = 0
      local secondary = math.huge

      if direction == "left" then
        inDir = (r.x + r.w) <= (cur.x + eps)
        primary = math.max(0, cur.x - (r.x + r.w))
        overlap = math.min(cur.y + cur.h, r.y + r.h) - math.max(cur.y, r.y)
        secondary = math.abs((r.y + r.h * 0.5) - curCy)
      elseif direction == "right" then
        inDir = r.x >= (cur.x + cur.w - eps)
        primary = math.max(0, r.x - (cur.x + cur.w))
        overlap = math.min(cur.y + cur.h, r.y + r.h) - math.max(cur.y, r.y)
        secondary = math.abs((r.y + r.h * 0.5) - curCy)
      elseif direction == "up" then
        inDir = (r.y + r.h) <= (cur.y + eps)
        primary = math.max(0, cur.y - (r.y + r.h))
        overlap = math.min(cur.x + cur.w, r.x + r.w) - math.max(cur.x, r.x)
        secondary = math.abs((r.x + r.w * 0.5) - curCx)
      elseif direction == "down" then
        inDir = r.y >= (cur.y + cur.h - eps)
        primary = math.max(0, r.y - (cur.y + cur.h))
        overlap = math.min(cur.x + cur.w, r.x + r.w) - math.max(cur.x, r.x)
        secondary = math.abs((r.x + r.w * 0.5) - curCx)
      end

      if inDir then
        local hasOverlap = overlap > 1
        local better = false
        if best == nil then
          better = true
        elseif hasOverlap ~= bestHasOverlap then
          better = hasOverlap
        elseif math.abs(primary - bestPrimary) > 2 then
          better = primary < bestPrimary
        else
          better = secondary < bestSecondary
        end

        if better then
          best = cand
          bestHasOverlap = hasOverlap
          bestPrimary = primary
          bestSecondary = secondary
        end
      end
    end
  end

  return best
end

local function readOrcaStateFromDb()
  if not hs.sqlite3 or not hs.sqlite3.open or not hs.json then
    return nil
  end

  local okOpen, db = pcall(hs.sqlite3.open, ORCA_DB_PATH, hs.sqlite3.OPEN_READONLY)
  if not okOpen or not db then
    return nil
  end

  local parts = {}
  local uiDoc = nil
  local settingsDoc = nil

  pcall(function()
    for domain, partKey, payload in db:urows(
      'SELECT domain, part_key, payload FROM profile_state_document_parts WHERE domain IN ("workspaceSession", "workspaceSessionsByHostId")'
    ) do
      parts[domain .. "|" .. partKey] = payload
    end
    for domain, payload in db:urows(
      'SELECT domain, payload FROM profile_state_documents WHERE domain IN ("ui", "settings")'
    ) do
      if domain == "ui" then
        uiDoc = jsonDecode(payload)
      elseif domain == "settings" then
        settingsDoc = jsonDecode(payload)
      end
    end
  end)

  pcall(function()
    db:close()
  end)

  local worktreeId = jsonDecode(parts["workspaceSession|" .. jsonEncodeKey({ "activeWorktreeId" })])
  if type(worktreeId) ~= "string" or worktreeId == "" then
    return nil
  end

  local hostId = jsonDecode(parts["workspaceSession|" .. jsonEncodeKey({ "activeWorkspaceExecutionHostId" })])
  local useRemote = type(hostId) == "string" and hostId ~= "" and hostId ~= "local"

  local function readSessionPart(keyParts)
    if useRemote then
      local remoteKeyParts = { hostId }
      for i = 1, #keyParts do
        remoteKeyParts[i + 1] = keyParts[i]
      end
      local remoteRaw = parts["workspaceSessionsByHostId|" .. jsonEncodeKey(remoteKeyParts)]
      if remoteRaw ~= nil then
        return jsonDecode(remoteRaw)
      end
    end
    return jsonDecode(parts["workspaceSession|" .. jsonEncodeKey(keyParts)])
  end

  local tabGroups = readSessionPart({ "tabGroups", worktreeId }) or {}
  local unifiedTabs = readSessionPart({ "unifiedTabs", worktreeId }) or {}
  local tabGroupLayout = readSessionPart({ "tabGroupLayouts", worktreeId })
  local activeGroupId = readSessionPart({ "activeGroupIdByWorktree", worktreeId })
  if not activeGroupId and tabGroups[1] then
    activeGroupId = tabGroups[1].id
  end

  local terminalLayoutsByTabId = {}
  for _, group in ipairs(tabGroups) do
    if group.activeTabId then
      local tl = readSessionPart({ "terminalLayoutsByTabId", group.activeTabId })
      if tl then
        terminalLayoutsByTabId[group.activeTabId] = tl
      end
    end
  end

  return {
    worktreeId = worktreeId,
    hostId = hostId,
    ui = uiDoc or {},
    settings = settingsDoc or {},
    tabGroups = tabGroups,
    unifiedTabs = unifiedTabs,
    tabGroupLayout = tabGroupLayout,
    activeGroupId = activeGroupId,
    terminalLayoutsByTabId = terminalLayoutsByTabId,
  }
end

local function resolveActivePane(panes, worktreeId)
  if not panes or #panes == 0 then
    return nil
  end

  local dbActive = nil
  for _, pane in ipairs(panes) do
    if pane.isActive then
      dbActive = pane
      break
    end
  end

  if orcaOptimisticPane and orcaOptimisticPane.worktreeId == worktreeId then
    local age = nowSeconds() - orcaOptimisticPane.at
    if not orcaOptimisticPane.sticky and dbActive and dbActive.id == orcaOptimisticPane.id then
      orcaOptimisticPane = nil
    elseif orcaOptimisticPane.sticky or age <= ORCA_OPTIMISTIC_TTL then
      for _, pane in ipairs(panes) do
        if pane.id == orcaOptimisticPane.id then
          return pane
        end
      end
      orcaOptimisticPane = nil
    else
      orcaOptimisticPane = nil
    end
  end

  return dbActive or panes[1]
end

local function hideOrcaHighlight()
  if orcaNavigation.canvas then
    orcaNavigation.canvas:hide()
  end
end

local function showOrcaHighlight(rect)
  if not hs.canvas or not hs.canvas.new or not rect then
    return
  end

  local frame = {
    x = math.floor(rect.x + 0.5),
    y = math.floor(rect.y + 0.5),
    w = math.max(4, math.floor(rect.w + 0.5)),
    h = math.max(4, math.floor(rect.h + 0.5)),
  }

  local canvas = orcaNavigation.canvas
  if not canvas then
    canvas = hs.canvas.new(frame)
    if canvas.level and hs.canvas.windowLevels and hs.canvas.windowLevels.floating then
      canvas:level(hs.canvas.windowLevels.floating)
    end
    if canvas.behavior and hs.canvas.windowBehaviors and hs.canvas.windowBehaviors.canJoinAllSpaces then
      canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
    end
    if canvas.clickActivating then
      canvas:clickActivating(false)
    end
    orcaNavigation.canvas = canvas
  else
    canvas:frame(frame)
  end

  local borderWidth = orcaResizeMode and ORCA_RESIZE_BORDER_WIDTH or ORCA_BORDER_WIDTH
  local strokeColor = orcaResizeMode and ORCA_RESIZE_HIGHLIGHT_COLOR or ORCA_HIGHLIGHT_COLOR
  local inset = borderWidth * 0.5
  canvas:replaceElements({
    {
      type = "rectangle",
      action = "stroke",
      strokeColor = strokeColor,
      strokeWidth = borderWidth,
      roundedRectRadii = { xRadius = 6, yRadius = 6 },
      frame = {
        x = inset,
        y = inset,
        w = math.max(1, frame.w - borderWidth),
        h = math.max(1, frame.h - borderWidth),
      },
    },
  })
  canvas:show()
end

local function getOrcaLayoutSnapshot(app)
  local orcaApp = app or hs.application.frontmostApplication()
  if not orcaApp or orcaApp:bundleID() ~= ORCA_BUNDLE_ID then
    return nil
  end
  local window = orcaApp:focusedWindow() or orcaApp:mainWindow()
  if not window then
    return nil
  end
  if window.isMinimized and window:isMinimized() then
    return nil
  end
  local winFrame = window:frame()
  if not winFrame or winFrame.w < 50 or winFrame.h < 50 then
    return nil
  end

  local state = orcaNavigation.readState()
  if not state then
    return nil
  end

  local contentRect = computeOrcaContentRect(winFrame, state.ui, state.settings)
  local panes = flattenOrcaLayout(state, contentRect)
  local activePane = resolveActivePane(panes, state.worktreeId)
  return {
    app = orcaApp,
    window = window,
    state = state,
    contentRect = contentRect,
    panes = panes,
    activePane = activePane,
  }
end

local function refreshOrcaHighlight(app)
  local frontmost = app or hs.application.frontmostApplication()
  if not frontmost or frontmost:bundleID() ~= ORCA_BUNDLE_ID then
    hideOrcaHighlight()
    return
  end

  local snap = getOrcaLayoutSnapshot(frontmost)
  if not snap or not snap.activePane then
    hideOrcaHighlight()
    return
  end

  local activeView = snap.state.ui and snap.state.ui.activeView
  if activeView and activeView ~= "terminal" then
    hideOrcaHighlight()
    return
  end

  showOrcaHighlight(snap.activePane.highlightRect)
end

local function scheduleOrcaHighlightRefresh(delaySeconds)
  if not hs.timer or not hs.timer.doAfter then
    return
  end
  if orcaNavigation.refreshTimer then
    orcaNavigation.refreshTimer:stop()
    orcaNavigation.refreshTimer = nil
  end
  orcaNavigation.refreshTimer = hs.timer.doAfter(delaySeconds or 0.12, function()
    orcaNavigation.refreshTimer = nil
    refreshOrcaHighlight()
  end)
end

local function scheduleOrcaSettleBurst()
  if not hs.timer or not hs.timer.doAfter then
    return
  end
  if orcaNavigation.settleTimers then
    for _, timer in ipairs(orcaNavigation.settleTimers) do
      timer:stop()
    end
  end
  orcaNavigation.settleTimers = {}
  local delays = { 0.06, 0.2, 0.5, 1.0 }
  for _, delay in ipairs(delays) do
    local t
    t = hs.timer.doAfter(delay, function()
      refreshOrcaHighlight()
    end)
    orcaNavigation.settleTimers[#orcaNavigation.settleTimers + 1] = t
  end
end

local function focusOrcaTargetPane(target, current, worktreeId)
  orcaOptimisticPane = {
    id = target.id,
    worktreeId = worktreeId,
    at = nowSeconds(),
    sticky = target.isVirtualLanding == true,
  }
  showOrcaHighlight(target.highlightRect)

  -- When moving between 2 terminal sub-panes inside the same tab group, use Orca's native
  -- keyboard shortcut so TUI apps with mouse reporting (like nvim/btop) are untouched.
  if
    current
    and target.groupId == current.groupId
    and target.isTerminalSubPane
    and target.terminalSubPaneCount == 2
  then
    sendShortcut({ "cmd" }, "]")
    scheduleOrcaSettleBurst()
    return
  end

  if orcaNavigation.clickTimer then
    orcaNavigation.clickTimer:stop()
    orcaNavigation.clickTimer = nil
  end

  orcaNavigation.clickTimer = hs.timer.doAfter(0, function()
    orcaNavigation.clickTimer = nil
    local prevPos = hs.mouse and hs.mouse.absolutePosition and hs.mouse.absolutePosition() or nil
    if hs.eventtap and hs.eventtap.leftClick then
      hs.eventtap.leftClick({ x = target.clickX, y = target.clickY }, 0)
    end
    if prevPos and hs.mouse and hs.mouse.absolutePosition then
      hs.mouse.absolutePosition(prevPos)
    end
    scheduleOrcaSettleBurst()
  end)
end

local function navigateOrcaPane(app, direction)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    local fallbackKey = (direction == "left" or direction == "up") and "[" or "]"
    sendShortcut({ "cmd" }, fallbackKey)
    scheduleOrcaHighlightRefresh(0.25)
    return
  end

  local target = selectNeighborPane(snap.panes, snap.activePane, direction)
  if not target then
    showOrcaHighlight(snap.activePane.highlightRect)
    return
  end

  focusOrcaTargetPane(target, snap.activePane, snap.state.worktreeId)
end

local function postMarkedMouseEvent(eventType, point)
  if not hs.eventtap or not hs.eventtap.event or not hs.eventtap.event.newMouseEvent then
    return
  end
  local ev = hs.eventtap.event.newMouseEvent(eventType, point)
  if ev.setProperty then
    ev:setProperty(EVENT_SOURCE_USER_DATA, REPLAY_MARKER)
  end
  ev:post()
end

local function computeDividerDragPoints(ancestor, targetRatio)
  local r = ancestor.rect
  local clampedTarget = clamp(targetRatio, ORCA_SPLIT_MIN_RATIO, ORCA_SPLIT_MAX_RATIO)
  if ancestor.axis == "horizontal" then
    local startX = r.x + r.w * ancestor.ratio
    local endX = r.x + r.w * clampedTarget
    local grabY = ancestor.kind == "group"
      and (r.y + ORCA_TAB_BAR_HEIGHT + math.max(10, (r.h - ORCA_TAB_BAR_HEIGHT) * 0.5))
      or (r.y + r.h * 0.5)
    return { x = startX, y = grabY }, { x = endX, y = grabY }, clampedTarget
  end

  local startY = r.y + r.h * ancestor.ratio
  local endY = r.y + r.h * clampedTarget
  local grabX = r.x + r.w * 0.5
  return { x = grabX, y = startY }, { x = grabX, y = endY }, clampedTarget
end

local function runOrcaSplitDrags(app, steps)
  if not steps or #steps == 0 then
    return
  end
  if orcaNavigation.dragTimer then
    orcaNavigation.dragTimer:stop()
    orcaNavigation.dragTimer = nil
  end
  if orcaNavigation.rightSidebarTabTimer then
    orcaNavigation.rightSidebarTabTimer:stop()
    orcaNavigation.rightSidebarTabTimer = nil
  end

  local savedPos = hs.mouse and hs.mouse.absolutePosition and hs.mouse.absolutePosition() or nil
  local types = hs.eventtap and hs.eventtap.event and hs.eventtap.event.types or {}

  local function finish()
    orcaNavigation.dragTimer = nil
    if savedPos and hs.mouse and hs.mouse.absolutePosition then
      hs.mouse.absolutePosition(savedPos)
    end
    refreshOrcaHighlight(app)
    scheduleOrcaHighlightRefresh(0.35)
  end

  local function runStep(index)
    if index > #steps then
      finish()
      return
    end

    local step = steps[index]
    local snap = getOrcaLayoutSnapshot(app)
    local ancestor = nil
    if snap and snap.activePane then
      for _, anc in ipairs(snap.activePane.ancestors or {}) do
        if anc.splitKey == step.splitKey then
          ancestor = anc
          break
        end
      end
    end
    if not ancestor then
      runStep(index + 1)
      return
    end

    local p1, p2, clampedTarget = computeDividerDragPoints(ancestor, step.targetRatio)
    if math.abs(clampedTarget - ancestor.ratio) < 0.004 then
      runStep(index + 1)
      return
    end

    if hs.mouse and hs.mouse.absolutePosition then
      hs.mouse.absolutePosition(p1)
    end
    if types.leftMouseDown then
      postMarkedMouseEvent(types.leftMouseDown, p1)
    end

    orcaNavigation.dragTimer = hs.timer.doAfter(0.015, function()
      local mid = { x = (p1.x + p2.x) * 0.5, y = (p1.y + p2.y) * 0.5 }
      if types.leftMouseDragged then
        postMarkedMouseEvent(types.leftMouseDragged, mid)
        postMarkedMouseEvent(types.leftMouseDragged, p2)
      end
      orcaNavigation.dragTimer = hs.timer.doAfter(0.015, function()
        if types.leftMouseUp then
          postMarkedMouseEvent(types.leftMouseUp, p2)
        end
        if ancestor.virtualSplit then
          ancestor.virtualSplit.ratio = clampedTarget
        else
          orcaOptimisticRatios[ancestor.splitKey] = {
            ratio = clampedTarget,
            prevDbRatio = ancestor.dbRatio,
            at = nowSeconds(),
          }
        end
        refreshOrcaHighlight(app)
        orcaNavigation.dragTimer = hs.timer.doAfter(0.02, function()
          runStep(index + 1)
        end)
      end)
    end)
  end

  orcaNavigation.dragTimer = hs.timer.doAfter(0, function()
    runStep(1)
  end)
end

local function findNearestAncestorByAxis(ancestors, axis)
  if not ancestors then
    return nil
  end
  for i = #ancestors, 1, -1 do
    if axis == nil or ancestors[i].axis == axis then
      return ancestors[i]
    end
  end
  return nil
end

local function resizeOrcaPane(app, axis, deltaPx)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    return
  end

  local ancestor = findNearestAncestorByAxis(snap.activePane.ancestors, axis)
  if not ancestor then
    return
  end

  local span = ancestor.axis == "horizontal" and ancestor.rect.w or ancestor.rect.h
  if span <= 1 then
    return
  end

  local deltaRatio = deltaPx / span
  local targetRatio = clamp(ancestor.ratio + deltaRatio, ORCA_SPLIT_MIN_RATIO, ORCA_SPLIT_MAX_RATIO)
  orcaZoomState = nil
  runOrcaSplitDrags(app, { { splitKey = ancestor.splitKey, targetRatio = targetRatio } })
end

local function growOrShrinkOrcaPane(app, sign)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    return
  end

  local ancestor = findNearestAncestorByAxis(snap.activePane.ancestors, nil)
  if not ancestor then
    return
  end

  local deltaPx = (ancestor.side == "first" and 1 or -1) * sign * ORCA_RESIZE_STEP_PX
  resizeOrcaPane(app, ancestor.axis, deltaPx)
end

local function equalizeOrcaPane(app)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    return
  end

  local steps = {}
  for _, anc in ipairs(snap.activePane.ancestors or {}) do
    steps[#steps + 1] = { splitKey = anc.splitKey, targetRatio = 0.5 }
  end
  if #steps == 0 then
    return
  end
  orcaZoomState = nil
  runOrcaSplitDrags(app, steps)
end

local function toggleOrcaZoom(app)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    sendShortcut({ "cmd", "shift" }, "return")
    scheduleOrcaHighlightRefresh(0.2)
    return
  end

  local active = snap.activePane
  -- Inside a split Terminal tab (or already-expanded terminal pane), use Orca's native 100% zoom.
  if active.isTerminalSubPane or active.hasExpandedTerminal then
    sendShortcut({ "cmd", "shift" }, "return")
    scheduleOrcaHighlightRefresh(0.2)
    return
  end

  local groupAncestors = {}
  for _, anc in ipairs(active.ancestors or {}) do
    if anc.kind == "group" then
      groupAncestors[#groupAncestors + 1] = anc
    end
  end
  if #groupAncestors == 0 then
    return
  end

  local zoomKey = (snap.state.worktreeId or "") .. "|" .. active.groupId
  if orcaZoomState and orcaZoomState.key == zoomKey then
    local restoreSteps = {}
    for _, anc in ipairs(groupAncestors) do
      local savedRatio = orcaZoomState.ratios[anc.splitKey]
      if savedRatio ~= nil then
        restoreSteps[#restoreSteps + 1] = { splitKey = anc.splitKey, targetRatio = savedRatio }
      end
    end
    orcaZoomState = nil
    runOrcaSplitDrags(app, restoreSteps)
    return
  end

  local alreadyZoomed = true
  for _, anc in ipairs(groupAncestors) do
    local zoomedTarget = anc.side == "first" and ORCA_SPLIT_MAX_RATIO or ORCA_SPLIT_MIN_RATIO
    if math.abs(anc.ratio - zoomedTarget) > 0.02 then
      alreadyZoomed = false
      break
    end
  end
  if alreadyZoomed then
    local equalizeSteps = {}
    for _, anc in ipairs(groupAncestors) do
      equalizeSteps[#equalizeSteps + 1] = { splitKey = anc.splitKey, targetRatio = 0.5 }
    end
    orcaZoomState = nil
    runOrcaSplitDrags(app, equalizeSteps)
    return
  end

  local savedRatios = {}
  local zoomSteps = {}
  for _, anc in ipairs(groupAncestors) do
    savedRatios[anc.splitKey] = anc.ratio
    local targetRatio = anc.side == "first" and ORCA_SPLIT_MAX_RATIO or ORCA_SPLIT_MIN_RATIO
    zoomSteps[#zoomSteps + 1] = { splitKey = anc.splitKey, targetRatio = targetRatio }
  end
  orcaZoomState = {
    key = zoomKey,
    ratios = savedRatios,
  }
  runOrcaSplitDrags(app, zoomSteps)
end

local function exitOrcaResizeMode(app)
  if not orcaResizeMode then
    return
  end
  orcaResizeMode = false
  orcaResizePid = nil
  refreshOrcaHighlight(app)
end

local function enterOrcaResizeMode(app)
  orcaResizeMode = true
  orcaResizePid = app and app:pid() or nil
  refreshOrcaHighlight(app)
end

local function handleOrcaResizeKey(app, keyCode, flags)
  if not app or app:pid() ~= orcaResizePid then
    exitOrcaResizeMode(app)
    return false
  end

  if isPlainKey(flags) then
    if
      (keycodes.escape ~= nil and keyCode == keycodes.escape)
      or (keycodes["return"] ~= nil and keyCode == keycodes["return"])
      or (keycodes.r ~= nil and keyCode == keycodes.r)
      or (keycodes.q ~= nil and keyCode == keycodes.q)
    then
      exitOrcaResizeMode(app)
      return true
    end

    if (keycodes.l ~= nil and keyCode == keycodes.l) or (keycodes.left ~= nil and keyCode == keycodes.left) then
      resizeOrcaPane(app, "horizontal", -ORCA_RESIZE_STEP_PX)
      return true
    end
    if (keycodes[";"] ~= nil and keyCode == keycodes[";"]) or (keycodes.right ~= nil and keyCode == keycodes.right) then
      resizeOrcaPane(app, "horizontal", ORCA_RESIZE_STEP_PX)
      return true
    end
    if (keycodes.k ~= nil and keyCode == keycodes.k) or (keycodes.up ~= nil and keyCode == keycodes.up) then
      resizeOrcaPane(app, "vertical", -ORCA_RESIZE_STEP_PX)
      return true
    end
    if (keycodes.j ~= nil and keyCode == keycodes.j) or (keycodes.down ~= nil and keyCode == keycodes.down) then
      resizeOrcaPane(app, "vertical", ORCA_RESIZE_STEP_PX)
      return true
    end
    if keycodes["="] ~= nil and keyCode == keycodes["="] then
      growOrShrinkOrcaPane(app, 1)
      return true
    end
    if keycodes["-"] ~= nil and keyCode == keycodes["-"] then
      growOrShrinkOrcaPane(app, -1)
      return true
    end
    if keycodes["0"] ~= nil and keyCode == keycodes["0"] then
      equalizeOrcaPane(app)
      return true
    end
    if keycodes.f ~= nil and keyCode == keycodes.f then
      exitOrcaResizeMode(app)
      toggleOrcaZoom(app)
      return true
    end
  elseif isShiftOnlyKey(flags) and keycodes["="] ~= nil and keyCode == keycodes["="] then
    growOrShrinkOrcaPane(app, 1)
    return true
  end

  exitOrcaResizeMode(app)
  return false
end

local function suppressPassiveShortcut(tag)
  orcaPassiveSuppression[tag] = nowSeconds() + 0.12
end

local function consumePassiveSuppression(tag)
  local untilTs = orcaPassiveSuppression[tag]
  if untilTs and nowSeconds() <= untilTs then
    orcaPassiveSuppression[tag] = nil
    return true
  end
  orcaPassiveSuppression[tag] = nil
  return false
end

local function toggleOptimisticSidebar(field, defaultValue, app)
  local state = orcaNavigation.readState()
  local dbVal = state and state.ui and state.ui[field] or nil
  local current = effectiveUiBool(field, dbVal, defaultValue)
  orcaOptimisticUi[field] = {
    value = not current,
    prevDb = dbVal,
    at = nowSeconds(),
  }
  refreshOrcaHighlight(app)
  scheduleOrcaSettleBurst()
end

local function setOptimisticSidebar(field, targetValue, app)
  local state = orcaNavigation.readState()
  local dbVal = state and state.ui and state.ui[field] or nil
  orcaOptimisticUi[field] = {
    value = targetValue == true,
    prevDb = dbVal,
    at = nowSeconds(),
  }
  refreshOrcaHighlight(app)
  scheduleOrcaSettleBurst()
end

local ORCA_CLI_PATH = "/Applications/Orca.app/Contents/Resources/bin/orca"

local ORCA_RIGHT_SIDEBAR_TABS = {
  agents = {
    prefixes = { "Agents" },
    fallbackAfterExplorerIndex = 2,
  },
  agentDeck = {
    prefixes = { "Agent Deck" },
    pluginKey = "1am.agent-deck",
  },
  agentInbox = {
    prefixes = { "Agent Inbox" },
    pluginKey = "anthony-fp.agent-inbox",
  },
}

local function isVisibleOrcaAxButton(element)
  if not element or axAttribute(element, "AXRole") ~= "AXButton" then
    return false
  end
  local size = axAttribute(element, "AXSize")
  if size and (size.w <= 4 or size.h <= 4) then
    return false
  end
  return true
end

local function matchesOrcaRightSidebarTab(element, tabSpec, winFrame)
  if not tabSpec or not isVisibleOrcaAxButton(element) then
    return false
  end
  local pos = axAttribute(element, "AXPosition")
  if pos and winFrame and pos.y and winFrame.y and pos.y > winFrame.y + 120 then
    return false
  end
  local title = axAttribute(element, "AXTitle") or ""
  local desc = axAttribute(element, "AXDescription") or ""
  for _, prefix in ipairs(tabSpec.prefixes or {}) do
    local len = #prefix
    if title:sub(1, len) == prefix or desc:sub(1, len) == prefix then
      return true
    end
  end
  return false
end

local function findOrcaRightSidebarTabInContainer(container, tabSpec, winFrame)
  local children = container and axAttribute(container, "AXChildren")
  if type(children) ~= "table" then
    return nil
  end
  local visibleButtons = {}
  local sawExplorer = false
  for _, child in ipairs(children) do
    if isVisibleOrcaAxButton(child) then
      if matchesOrcaRightSidebarTab(child, tabSpec, winFrame) then
        return child
      end
      local title = axAttribute(child, "AXTitle") or ""
      local desc = axAttribute(child, "AXDescription") or ""
      if title:sub(1, 8) == "Explorer" or desc:sub(1, 8) == "Explorer" then
        sawExplorer = true
      end
      visibleButtons[#visibleButtons + 1] = child
    end
  end
  local fallbackIndex = tabSpec and tabSpec.fallbackAfterExplorerIndex
  if sawExplorer and fallbackIndex and #visibleButtons >= fallbackIndex then
    return visibleButtons[fallbackIndex]
  end
  return nil
end

local function findOrcaRightSidebarTabButton(win, rightSidebarWidth, tabSpec)
  if not win or not hs.axuielement or not tabSpec then
    return nil
  end

  local frame = win:frame()
  if hs.axuielement.systemElementAtPosition and frame and frame.w and frame.w > 0 then
    local barLeft = frame.x + frame.w - (rightSidebarWidth or 350)
    local probePoints = {
      { x = barLeft + 48, y = frame.y + 18 },
      { x = barLeft + 16, y = frame.y + 18 },
    }
    for _, point in ipairs(probePoints) do
      local ok, el = pcall(hs.axuielement.systemElementAtPosition, point)
      local cur = ok and el or nil
      for _ = 1, 4 do
        if not cur then
          break
        end
        if matchesOrcaRightSidebarTab(cur, tabSpec, frame) then
          return cur
        end
        local parent = axAttribute(cur, "AXParent")
        local sibling = findOrcaRightSidebarTabInContainer(parent, tabSpec, frame)
        if sibling then
          return sibling
        end
        cur = parent
      end
    end
  end

  if hs.axuielement.windowElement then
    local ok, axWin = pcall(hs.axuielement.windowElement, win)
    if ok and axWin then
      local function walk(el, depth)
        if not el or depth > 18 then
          return nil
        end
        if matchesOrcaRightSidebarTab(el, tabSpec, frame) then
          return el
        end
        local children = axAttribute(el, "AXChildren")
        if type(children) == "table" then
          for _, child in ipairs(children) do
            local found = walk(child, depth + 1)
            if found then
              return found
            end
          end
        end
        return nil
      end
      return walk(axWin, 0)
    end
  end

  return nil
end

local function pressOrcaRightSidebarTab(app, rightSidebarWidth, tabSpec)
  if not app then
    return false
  end
  local win = app:focusedWindow() or app:mainWindow()
  local button = findOrcaRightSidebarTabButton(win, rightSidebarWidth, tabSpec)
  if not button then
    return false
  end
  local ok = pcall(function()
    button:performAction("AXPress")
  end)
  return ok
end

local function matchesOrcaNewTabButton(el)
  if not el then
    return false
  end
  local role = axAttribute(el, "AXRole")
  if role ~= "AXPopUpButton" and role ~= "AXButton" then
    return false
  end
  local title = axAttribute(el, "AXTitle") or ""
  local desc = axAttribute(el, "AXDescription") or ""
  if title ~= "New tab" and desc ~= "New tab" then
    return false
  end
  local frame = axAttribute(el, "AXFrame")
  if type(frame) == "table" and ((frame.w and frame.w <= 0) or (frame.h and frame.h <= 0)) then
    return false
  end
  return true
end

local function findOrcaNewTabButton(win, activeGroupRect)
  if not win or not hs.axuielement or not hs.axuielement.windowElement then
    return nil
  end
  local ok, axWin = pcall(hs.axuielement.windowElement, win)
  if not ok or not axWin then
    return nil
  end

  local candidates = {}
  local function walk(el, depth)
    if not el or depth > 35 then
      return
    end
    local role = axAttribute(el, "AXRole")
    if role == "AXPopUpButton" or role == "AXButton" then
      if matchesOrcaNewTabButton(el) then
        candidates[#candidates + 1] = {
          el = el,
          frame = axAttribute(el, "AXFrame"),
        }
      end
      return
    end
    if role == "AXStaticText" or role == "AXImage" then
      return
    end
    local children = axAttribute(el, "AXChildren")
    if type(children) == "table" then
      for _, child in ipairs(children) do
        walk(child, depth + 1)
      end
    end
  end

  walk(axWin, 0)
  if #candidates == 0 then
    return nil
  end

  if activeGroupRect then
    local bestInGroup = nil
    local bestDy = math.huge
    for _, item in ipairs(candidates) do
      local f = item.frame
      if type(f) == "table" and f.x and f.y and f.w and f.h then
        local cx = f.x + (f.w * 0.5)
        local cy = f.y + (f.h * 0.5)
        if
          cx >= (activeGroupRect.x - 4)
          and cx <= (activeGroupRect.x + activeGroupRect.w + 4)
          and cy >= (activeGroupRect.y - 4)
          and cy <= (activeGroupRect.y + ORCA_TAB_BAR_HEIGHT + 24)
        then
          local dy = math.abs(cy - (activeGroupRect.y + ORCA_TAB_BAR_HEIGHT * 0.5))
          if dy < bestDy then
            bestDy = dy
            bestInGroup = item.el
          end
        end
      end
    end
    if bestInGroup then
      return bestInGroup
    end
  end

  return candidates[1].el
end

local function openOrcaNewTabMenu(app)
  local orcaApp = app or hs.application.frontmostApplication()
  if not orcaApp then
    sendShortcut({ "cmd" }, "t")
    scheduleOrcaSettleBurst()
    return false
  end
  local snap = getOrcaLayoutSnapshot(orcaApp)
  local win = (snap and snap.window) or orcaApp:focusedWindow() or orcaApp:mainWindow()
  local activeGroupRect = snap and snap.activePane and (snap.activePane.groupRect or snap.activePane.rect) or nil
  local button = findOrcaNewTabButton(win, activeGroupRect)
  if button then
    local ok = pcall(function()
      button:performAction("AXPress")
    end)
    if ok then
      scheduleOrcaSettleBurst()
      return true
    end
  end
  sendShortcut({ "cmd" }, "t")
  scheduleOrcaSettleBurst()
  return false
end

local function openOrcaPluginPanelViaCli(pluginKey)
  if not pluginKey or not hs.task or not hs.task.new then
    return false
  end
  local ok, task = pcall(hs.task.new, ORCA_CLI_PATH, function()
    scheduleOrcaSettleBurst()
  end, { "plugin", "open", pluginKey })
  if ok and task then
    pcall(function()
      task:start()
    end)
    return true
  end
  return false
end

local function openOrcaRightSidebarTab(app, tabSpec)
  if orcaNavigation.rightSidebarTabTimer then
    orcaNavigation.rightSidebarTabTimer:stop()
    orcaNavigation.rightSidebarTabTimer = nil
  end
  if not app or not tabSpec then
    return false
  end

  local state = orcaNavigation.readState()
  local rightSidebarWidth = (state and state.ui and tonumber(state.ui.rightSidebarWidth)) or 350
  local isOpen = effectiveUiBool("rightSidebarOpen", state and state.ui and state.ui.rightSidebarOpen, false)

  if isOpen and pressOrcaRightSidebarTab(app, rightSidebarWidth, tabSpec) then
    scheduleOrcaSettleBurst()
    return true
  end

  if not isOpen then
    setOptimisticSidebar("rightSidebarOpen", true, app)
    pcall(function()
      app:selectMenuItem({ "View", "Appearance", "Toggle Right Sidebar" })
    end)
  end

  local delays = { 0.05, 0.08, 0.12 }
  local attempt = 1
  local function tryPress()
    orcaNavigation.rightSidebarTabTimer = nil
    local frontmost = hs.application.frontmostApplication()
    if not frontmost or frontmost:bundleID() ~= ORCA_BUNDLE_ID then
      return
    end
    if pressOrcaRightSidebarTab(frontmost, rightSidebarWidth, tabSpec) then
      scheduleOrcaSettleBurst()
      return
    end
    attempt = attempt + 1
    if attempt <= #delays and hs.timer and hs.timer.doAfter then
      orcaNavigation.rightSidebarTabTimer = hs.timer.doAfter(delays[attempt], tryPress)
    elseif tabSpec.pluginKey then
      openOrcaPluginPanelViaCli(tabSpec.pluginKey)
    end
  end

  if hs.timer and hs.timer.doAfter then
    orcaNavigation.rightSidebarTabTimer = hs.timer.doAfter(delays[1], tryPress)
  elseif tabSpec.pluginKey then
    openOrcaPluginPanelViaCli(tabSpec.pluginKey)
  end
  return true
end

local function openOrcaAgentsRightSidebarTab(app)
  return openOrcaRightSidebarTab(app, ORCA_RIGHT_SIDEBAR_TABS.agents)
end

local function recordOptimisticSplit(app, groupDirection)
  local snap = getOrcaLayoutSnapshot(app)
  if not snap or not snap.activePane then
    scheduleOrcaSettleBurst()
    return
  end

  local active = snap.activePane
  local worktreeId = snap.state.worktreeId
  orcaZoomState = nil

  -- Terminal tabs split internally (terminalLayoutsByTabId) and persist quickly.
  if active.isTerminalTab and active.activeTabId and active.leafId then
    local termLayout = snap.state.terminalLayoutsByTabId
      and snap.state.terminalLayoutsByTabId[active.activeTabId]
    local baseCount = termLayout and countTerminalLeaves(termLayout.root) or 1
    orcaVirtualSplitCounter = orcaVirtualSplitCounter + 1
    local vLeafId = "__vleaf_" .. tostring(orcaVirtualSplitCounter)
    orcaOptimisticTermSplit = {
      worktreeId = worktreeId,
      groupId = active.groupId,
      tabId = active.activeTabId,
      parentLeafId = active.leafId,
      direction = (groupDirection == "horizontal") and "vertical" or "horizontal",
      baseLeafCount = baseCount,
      virtualLeafId = vLeafId,
      at = nowSeconds(),
    }
    orcaOptimisticPane = {
      id = active.groupId .. ":" .. vLeafId,
      worktreeId = worktreeId,
      at = nowSeconds(),
      sticky = false,
    }
    refreshOrcaHighlight(app)
    scheduleOrcaSettleBurst()
    return
  end

  -- Non-terminal tabs (Chat / Editor / Browser / Landing) create an empty split landing
  -- Tab Group that Orca prunes from SQLite until a tab is launched inside it.
  local knownGroupIds = {}
  for _, g in ipairs(snap.state.tabGroups or {}) do
    if g.id then
      knownGroupIds[g.id] = true
    end
  end

  orcaVirtualSplitCounter = orcaVirtualSplitCounter + 1
  local virtualId = "__virtual_split_" .. tostring(orcaVirtualSplitCounter)
  local list = orcaVirtualSplits[worktreeId]
  if not list then
    list = {}
    orcaVirtualSplits[worktreeId] = list
  end
  list[#list + 1] = {
    id = virtualId,
    targetGroupId = active.groupId,
    direction = groupDirection,
    ratio = 0.5,
    knownGroupIds = knownGroupIds,
    createdAt = nowSeconds(),
  }
  orcaOptimisticPane = {
    id = virtualId,
    worktreeId = worktreeId,
    at = nowSeconds(),
    sticky = true,
  }
  refreshOrcaHighlight(app)
  scheduleOrcaSettleBurst()
end

local function handleOrcaCloseIntent(app)
  local snap = getOrcaLayoutSnapshot(app)
  if snap and snap.activePane then
    local worktreeId = snap.state.worktreeId
    if snap.activePane.isVirtualLanding then
      local removed = removeVirtualSplit(worktreeId, snap.activePane.groupId)
      if removed then
        orcaOptimisticPane = {
          id = removed.targetGroupId,
          worktreeId = worktreeId,
          at = nowSeconds(),
          sticky = removed.targetGroupId:sub(1, 16) == "__virtual_split_",
        }
        refreshOrcaHighlight(app)
        scheduleOrcaSettleBurst()
        return
      end
    end
    orcaZoomState = nil
    orcaOptimisticRatios = {}
    orcaOptimisticTermSplit = nil
  end
  scheduleOrcaSettleBurst()
end

local function findDividerNearPoint(snap, point)
  if not snap or not snap.panes or not point then
    return nil
  end
  local seen = {}
  local best = nil
  local bestDist = 14
  for _, pane in ipairs(snap.panes) do
    for _, anc in ipairs(pane.ancestors or {}) do
      if not seen[anc.splitKey] then
        seen[anc.splitKey] = true
        local r = anc.rect
        if anc.axis == "horizontal" then
          local divX = r.x + r.w * anc.ratio
          if point.y >= r.y and point.y <= (r.y + r.h) then
            local d = math.abs(point.x - divX)
            if d <= bestDist then
              bestDist = d
              best = anc
            end
          end
        else
          local divY = r.y + r.h * anc.ratio
          if point.x >= r.x and point.x <= (r.x + r.w) then
            local d = math.abs(point.y - divY)
            if d <= bestDist then
              bestDist = d
              best = anc
            end
          end
        end
      end
    end
  end
  return best
end

local function startOrcaWalPoller()
  if not hs.timer or not hs.timer.doEvery then
    return
  end
  if orcaNavigation.walTimer then
    return
  end
  orcaNavigation.walTimer = hs.timer.doEvery(ORCA_WAL_POLL_INTERVAL, function()
    local frontmost = hs.application.frontmostApplication()
    if not frontmost or frontmost:bundleID() ~= ORCA_BUNDLE_ID then
      if orcaNavigation.walTimer then
        orcaNavigation.walTimer:stop()
        orcaNavigation.walTimer = nil
      end
      hideOrcaHighlight()
      return
    end
    local changed = false
    if hs.fs and hs.fs.attributes then
      local attr = hs.fs.attributes(ORCA_DB_WAL_PATH) or hs.fs.attributes(ORCA_DB_PATH)
      if attr then
        local sig = tostring(attr.modification or "") .. ":" .. tostring(attr.size or "")
        if sig ~= orcaLastWalSignature then
          orcaLastWalSignature = sig
          changed = true
        end
      end
    end
    local win = frontmost:focusedWindow() or frontmost:mainWindow()
    if win then
      local f = win:frame()
      if f then
        local winSig = string.format("%.0f,%.0f,%.0f,%.0f", f.x, f.y, f.w, f.h)
        if winSig ~= orcaLastWinFrameSignature then
          orcaLastWinFrameSignature = winSig
          changed = true
        end
      end
    end
    if changed then
      refreshOrcaHighlight(frontmost)
    end
  end)
end

local function stopOrcaWalPoller()
  if orcaNavigation.walTimer then
    orcaNavigation.walTimer:stop()
    orcaNavigation.walTimer = nil
  end
end

orcaNavigation.readState = readOrcaStateFromDb
orcaNavigation.computeContentRect = computeOrcaContentRect
orcaNavigation.flattenLayout = flattenOrcaLayout
orcaNavigation.selectNeighborPane = selectNeighborPane
orcaNavigation.refreshHighlight = refreshOrcaHighlight
orcaNavigation.navigatePane = navigateOrcaPane
orcaNavigation.toggleZoom = toggleOrcaZoom
orcaNavigation.resizePane = resizeOrcaPane
orcaNavigation.enterResizeMode = enterOrcaResizeMode
orcaNavigation.exitResizeMode = exitOrcaResizeMode
orcaNavigation.recordOptimisticSplit = recordOptimisticSplit
orcaNavigation.handleCloseIntent = handleOrcaCloseIntent
orcaNavigation.toggleOptimisticSidebar = toggleOptimisticSidebar
orcaNavigation.setOptimisticSidebar = setOptimisticSidebar
orcaNavigation.openRightSidebarTab = openOrcaRightSidebarTab
orcaNavigation.openAgentsRightSidebarTab = openOrcaAgentsRightSidebarTab
orcaNavigation.openNewTabMenu = openOrcaNewTabMenu
orcaNavigation.isResizeMode = function()
  return orcaResizeMode
end
orcaNavigation.resetTransientState = function()
  orcaOptimisticUi = { sidebarOpen = nil, rightSidebarOpen = nil }
  orcaOptimisticPane = nil
  orcaOptimisticRatios = {}
  orcaVirtualSplits = {}
  orcaOptimisticTermSplit = nil
  orcaZoomState = nil
  orcaResizeMode = false
  orcaResizePid = nil
  orcaActiveMouseDrag = nil
  orcaPassiveSuppression = {}
end

local function addKeyBinding(bindings, keyName, action)
  local code = keycodes[keyName]
  if code ~= nil then
    bindings[code] = action
  end
end

local function shortcutAction(modifiers, key, refreshesHighlight)
  return function()
    sendShortcut(modifiers, key)
    if refreshesHighlight then
      scheduleOrcaSettleBurst()
    end
  end
end

local function paneNavAction(direction)
  return function(app)
    navigateOrcaPane(app, direction)
  end
end

-- Herdr Tab-prefix bindings translated to Orca's native macOS shortcuts.
-- Option (Alt) aliases are intentionally omitted because AeroSpace owns Alt globally.
local orcaPlainBindings = {}
local orcaShiftBindings = {}

addKeyBinding(orcaPlainBindings, "q", shortcutAction({ "cmd" }, "q"))
addKeyBinding(orcaPlainBindings, "b", function(app)
  suppressPassiveShortcut("cmd-b")
  sendShortcut({ "cmd" }, "b")
  toggleOptimisticSidebar("sidebarOpen", true, app)
end)
addKeyBinding(orcaPlainBindings, "e", shortcutAction({ "cmd" }, "p"))
addKeyBinding(orcaPlainBindings, "c", function(app)
  openOrcaNewTabMenu(app)
end)
addKeyBinding(orcaPlainBindings, "p", shortcutAction({ "cmd", "shift" }, "[", true))
addKeyBinding(orcaPlainBindings, "n", shortcutAction({ "cmd", "shift" }, "]", true))
for digit = 1, 9 do
  local digitKey = tostring(digit)
  addKeyBinding(orcaPlainBindings, digitKey, shortcutAction({ "ctrl" }, digitKey, true))
end
-- True 2D directional navigation across both split Tab Groups and internal Terminal panes.
addKeyBinding(orcaPlainBindings, "l", paneNavAction("left"))
addKeyBinding(orcaPlainBindings, "left", paneNavAction("left"))
addKeyBinding(orcaPlainBindings, "k", paneNavAction("up"))
addKeyBinding(orcaPlainBindings, "up", paneNavAction("up"))
addKeyBinding(orcaPlainBindings, ";", paneNavAction("right"))
addKeyBinding(orcaPlainBindings, "right", paneNavAction("right"))
addKeyBinding(orcaPlainBindings, "j", paneNavAction("down"))
addKeyBinding(orcaPlainBindings, "down", paneNavAction("down"))
addKeyBinding(orcaPlainBindings, "h", function(app)
  suppressPassiveShortcut("cmd-d")
  sendShortcut({ "cmd" }, "d")
  recordOptimisticSplit(app, "horizontal")
end)
addKeyBinding(orcaPlainBindings, "v", function(app)
  suppressPassiveShortcut("cmd-shift-d")
  sendShortcut({ "cmd", "shift" }, "d")
  recordOptimisticSplit(app, "vertical")
end)
addKeyBinding(orcaPlainBindings, "-", function(app)
  suppressPassiveShortcut("cmd-shift-d")
  sendShortcut({ "cmd", "shift" }, "d")
  recordOptimisticSplit(app, "vertical")
end)
addKeyBinding(orcaPlainBindings, "f", function(app)
  toggleOrcaZoom(app)
end)
addKeyBinding(orcaPlainBindings, "r", function(app)
  enterOrcaResizeMode(app)
end)
addKeyBinding(orcaPlainBindings, "x", function(app)
  suppressPassiveShortcut("cmd-w")
  sendShortcut({ "cmd" }, "w")
  handleOrcaCloseIntent(app)
end)
addKeyBinding(orcaPlainBindings, "s", shortcutAction({ "cmd" }, ",", true))

addKeyBinding(orcaShiftBindings, "n", shortcutAction({ "cmd" }, "n", true))
addKeyBinding(orcaShiftBindings, "w", shortcutAction({ "cmd", "alt" }, "r"))
addKeyBinding(orcaShiftBindings, "d", shortcutAction({ "cmd", "shift" }, "delete", true))
addKeyBinding(orcaShiftBindings, "t", shortcutAction({ "cmd" }, "r"))
addKeyBinding(orcaShiftBindings, "x", function(app)
  suppressPassiveShortcut("cmd-w")
  sendShortcut({ "cmd" }, "w")
  handleOrcaCloseIntent(app)
end)
addKeyBinding(orcaShiftBindings, "/", function(app)
  app:selectMenuItem({ "Help", "Explore Orca" })
end)

-- Search active-pane / active-window highlight overlay (matching Orca's border style).
local searchNavigation = _G.searchNavigation or {}
_G.searchNavigation = searchNavigation

local SEARCH_DATA_DIR = (os.getenv("HOME") or "")
  .. "/Library/Application Support/Search"
local SEARCH_SESSION_PATH = SEARCH_DATA_DIR .. "/session.json"
local SEARCH_BORDER_WIDTH = ORCA_BORDER_WIDTH
local SEARCH_HIGHLIGHT_COLOR = ORCA_HIGHLIGHT_COLOR
local SEARCH_SIDEBAR_HIGHLIGHT_COLOR = ORCA_RESIZE_HIGHLIGHT_COLOR
local SEARCH_DEFAULT_SIDEBAR_WIDTH = 300
local SEARCH_POLL_INTERVAL = 0.10
local SEARCH_DRAG_THROTTLE = 0.016
local SEARCH_SETTLE_DELAYS = { 0.01, 0.04, 0.10, 0.22 }
local SEARCH_CARD_CORNER_RADIUS = 10
local SEARCH_SPLIT_GAP = 8
local SEARCH_OPTIMISTIC_TTL = 0.25

local searchSidebarMode = false
local searchSidebarPid = nil
local searchLastCanvasState = nil
local searchObservedCardInset = nil
local searchSessionCache = { mtime = nil, data = nil }
local searchOptimisticRect = nil
local searchLastDragRefreshAt = 0

local function stopSearchAxObserver()
  if searchNavigation.axObserver then
    pcall(function()
      searchNavigation.axObserver:stop()
    end)
    searchNavigation.axObserver = nil
    searchNavigation.axObserverPid = nil
  end
end

local function cleanupSearchResources()
  if searchNavigation.settleTimers then
    for _, timer in ipairs(searchNavigation.settleTimers) do
      timer:stop()
    end
    searchNavigation.settleTimers = nil
  end
  if searchNavigation.pollTimer then
    searchNavigation.pollTimer:stop()
    searchNavigation.pollTimer = nil
  end
  stopSearchAxObserver()
  if searchNavigation.sessionWatcher then
    pcall(function()
      searchNavigation.sessionWatcher:stop()
    end)
    searchNavigation.sessionWatcher = nil
  end
  if searchNavigation.appWatcher then
    searchNavigation.appWatcher:stop()
    searchNavigation.appWatcher = nil
  end
  if searchNavigation.windowFilter then
    searchNavigation.windowFilter:unsubscribeAll()
    searchNavigation.windowFilter = nil
  end
  if searchNavigation.mouseTap then
    searchNavigation.mouseTap:stop()
    searchNavigation.mouseTap = nil
  end
  if searchNavigation.canvas then
    pcall(function()
      searchNavigation.canvas:delete()
    end)
    searchNavigation.canvas = nil
  end
  searchLastCanvasState = nil
  searchOptimisticRect = nil
end

cleanupSearchResources()

local function hideSearchHighlight()
  if searchLastCanvasState and not searchLastCanvasState.visible then
    return
  end
  if searchNavigation.canvas then
    pcall(function()
      searchNavigation.canvas:hide()
    end)
  end
  searchLastCanvasState = { visible = false }
end

local function showSearchHighlight(rect)
  if not hs.canvas or not hs.canvas.new or not rect then
    return
  end

  local frame = {
    x = math.floor(rect.x + 0.5),
    y = math.floor(rect.y + 0.5),
    w = math.max(4, math.floor(rect.w + 0.5)),
    h = math.max(4, math.floor(rect.h + 0.5)),
  }

  local borderWidth = searchSidebarMode and ORCA_RESIZE_BORDER_WIDTH or SEARCH_BORDER_WIDTH
  local strokeColor = searchSidebarMode and SEARCH_SIDEBAR_HIGHLIGHT_COLOR or SEARCH_HIGHLIGHT_COLOR
  local radius = (searchObservedCardInset and searchObservedCardInset > 0) and SEARCH_CARD_CORNER_RADIUS or 6
  local prev = searchLastCanvasState
  local canvas = searchNavigation.canvas

  if
    canvas
    and prev
    and prev.visible
    and prev.x == frame.x
    and prev.y == frame.y
    and prev.w == frame.w
    and prev.h == frame.h
    and prev.borderWidth == borderWidth
    and prev.sidebarMode == searchSidebarMode
    and prev.radius == radius
  then
    return
  end

  local needsElementRebuild = not canvas
    or not prev
    or prev.w ~= frame.w
    or prev.h ~= frame.h
    or prev.borderWidth ~= borderWidth
    or prev.sidebarMode ~= searchSidebarMode
    or prev.radius ~= radius

  if not canvas then
    canvas = hs.canvas.new(frame)
    if canvas.level and hs.canvas.windowLevels and hs.canvas.windowLevels.floating then
      canvas:level(hs.canvas.windowLevels.floating)
    end
    if canvas.behavior and hs.canvas.windowBehaviors and hs.canvas.windowBehaviors.canJoinAllSpaces then
      canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
    end
    if canvas.clickActivating then
      canvas:clickActivating(false)
    end
    searchNavigation.canvas = canvas
  else
    canvas:frame(frame)
  end

  if needsElementRebuild then
    local inset = borderWidth * 0.5
    canvas:replaceElements({
      {
        type = "rectangle",
        action = "stroke",
        strokeColor = strokeColor,
        strokeWidth = borderWidth,
        roundedRectRadii = { xRadius = radius, yRadius = radius },
        frame = {
          x = inset,
          y = inset,
          w = math.max(1, frame.w - borderWidth),
          h = math.max(1, frame.h - borderWidth),
        },
      },
    })
  end
  canvas:show()
  searchLastCanvasState = {
    x = frame.x,
    y = frame.y,
    w = frame.w,
    h = frame.h,
    borderWidth = borderWidth,
    sidebarMode = searchSidebarMode,
    radius = radius,
    visible = true,
  }
end

local function readSearchSession()
  if not hs.json or not hs.json.decode then
    return nil
  end
  local mtime = hs.fs and hs.fs.attributes and hs.fs.attributes(SEARCH_SESSION_PATH, "modification") or nil
  if mtime and searchSessionCache.mtime == mtime and searchSessionCache.data ~= nil then
    return searchSessionCache.data
  end
  local file = io.open(SEARCH_SESSION_PATH, "r")
  if not file then
    return nil
  end
  local contents = file:read("*a")
  file:close()
  if not contents or contents == "" then
    return nil
  end
  local ok, decoded = pcall(hs.json.decode, contents)
  if ok and type(decoded) == "table" then
    searchSessionCache = { mtime = mtime, data = decoded }
    return decoded
  end
  return nil
end

local function searchRectOverlapsWindow(frame, winFrame)
  if not frame or not winFrame then
    return false
  end
  local overlapW = math.min(winFrame.x + winFrame.w, frame.x + frame.w) - math.max(winFrame.x, frame.x)
  local overlapH = math.min(winFrame.y + winFrame.h, frame.y + frame.h) - math.max(winFrame.y, frame.y)
  return overlapW >= 80 and overlapH >= 80
end

local function normalizeSearchCardRect(rect, winFrame, recordInset)
  if not rect or not winFrame then
    return nil
  end
  local winRight = winFrame.x + winFrame.w
  local winBottom = winFrame.y + winFrame.h

  -- Clamp to the Search window so an overflowing AX frame can never escape the window.
  local left = math.max(winFrame.x, rect.x)
  local top = math.max(winFrame.y, rect.y)
  local right = math.min(winRight, rect.x + rect.w)
  local bottom = math.min(winBottom, rect.y + rect.h)
  if (right - left) < 40 or (bottom - top) < 40 then
    return nil
  end

  local topInset = top - winFrame.y
  local bottomInset = winBottom - bottom
  local leftInset = left - winFrame.x
  local rightInset = winRight - right

  -- Search's card layout insets cards by ~8px on all outer sides, but its SwiftUI
  -- AXGroup extends into the top window drag strip (topInset == 0 while bottomInset == 8).
  local cardInset = nil
  if bottomInset >= 4 and bottomInset <= 20 then
    cardInset = bottomInset
  elseif leftInset >= 4 and leftInset <= 20 then
    cardInset = leftInset
  elseif rightInset >= 4 and rightInset <= 20 then
    cardInset = rightInset
  end

  if cardInset then
    if recordInset ~= false then
      searchObservedCardInset = cardInset
    end
    if topInset < cardInset and (bottom - (winFrame.y + cardInset)) >= 40 then
      top = winFrame.y + cardInset
    end
  elseif recordInset ~= false and bottomInset == 0 and leftInset == 0 and rightInset == 0 then
    searchObservedCardInset = 0
  end

  return {
    x = left,
    y = top,
    w = math.max(4, right - left),
    h = math.max(4, bottom - top),
  }
end

local function applySearchFallbackCardInset(rect, winFrame, isLeft, isRight, isTop, isBottom)
  local inset = searchObservedCardInset or 0
  if inset <= 0 then
    return rect
  end
  local halfGap = SEARCH_SPLIT_GAP * 0.5
  local leftPad = isLeft and inset or halfGap
  local rightPad = isRight and inset or halfGap
  local topPad = isTop and inset or halfGap
  local bottomPad = isBottom and inset or halfGap
  local x = rect.x + leftPad
  local y = rect.y + topPad
  local w = math.max(4, rect.w - leftPad - rightPad)
  local h = math.max(4, rect.h - topPad - bottomPad)
  return normalizeSearchCardRect({ x = x, y = y, w = w, h = h }, winFrame, false) or rect
end

local function collectSearchPaneRectsFromAX(win, winFrame)
  if not win or not hs.axuielement or not hs.axuielement.windowElement then
    return {}
  end
  local okWin, axWin = pcall(hs.axuielement.windowElement, win)
  if not okWin or not axWin then
    return {}
  end

  local panes = {}
  local function scan(el, depth)
    if not el or depth > 4 then
      return
    end
    local kids = axAttribute(el, "AXChildren")
    if type(kids) ~= "table" then
      return
    end
    for _, child in ipairs(kids) do
      local role = axAttribute(child, "AXRole")
      local subrole = axAttribute(child, "AXSubrole")
      if role == "AXGroup" then
        if subrole == "AXHostingView" then
          scan(child, depth + 1)
        else
          local frame = axAttribute(child, "AXFrame")
          if
            frame
            and frame.w
            and frame.h
            and frame.w >= 120
            and frame.h >= winFrame.h * 0.5
            and searchRectOverlapsWindow(frame, winFrame)
          then
            local norm = normalizeSearchCardRect(frame, winFrame, true)
            if norm then
              panes[#panes + 1] = norm
            end
          end
        end
      end
    end
  end

  scan(axWin, 0)
  table.sort(panes, function(a, b)
    if math.abs(a.x - b.x) > 4 then
      return a.x < b.x
    end
    return a.y < b.y
  end)
  return panes
end

local function resolveSearchPaneFromAX(app, winFrame)
  if not hs.axuielement or not hs.axuielement.applicationElement then
    return nil
  end
  local okApp, axApp = pcall(hs.axuielement.applicationElement, app)
  if not okApp or not axApp then
    return nil
  end
  local focused = axAttribute(axApp, "AXFocusedUIElement")
  if not focused then
    return nil
  end

  local cur = focused
  local steps = 0
  while cur and steps < 24 do
    local role = axAttribute(cur, "AXRole")
    local subrole = axAttribute(cur, "AXSubrole")
    local parent = axAttribute(cur, "AXParent")
    if role == "AXGroup" and subrole ~= "AXHostingView" and parent then
      local parentRole = axAttribute(parent, "AXRole")
      local parentSubrole = axAttribute(parent, "AXSubrole")
      if parentRole == "AXGroup" and parentSubrole == "AXHostingView" then
        local frame = axAttribute(cur, "AXFrame")
        if
          frame
          and frame.w
          and frame.h
          and frame.w >= 120
          and frame.h >= winFrame.h * 0.5
          and searchRectOverlapsWindow(frame, winFrame)
        then
          return normalizeSearchCardRect(frame, winFrame, true)
        end
      end
    end
    cur = parent
    steps = steps + 1
  end
  return nil
end

local function resolveActiveSearchSplitFromSession()
  local session = searchNavigation.readSession and searchNavigation.readSession() or readSearchSession()
  if not session or type(session.splits) ~= "table" or session.active == nil then
    return nil
  end
  local activeTab = session.active
  for _, split in ipairs(session.splits) do
    if type(split.tabs) == "table" and type(split.sizes) == "table" and #split.tabs == #split.sizes and #split.tabs >= 2 then
      local containsActive = false
      local focusedIdx = nil
      for idx, tabIdx in ipairs(split.tabs) do
        if tabIdx == activeTab then
          containsActive = true
        end
        if tabIdx == split.focused then
          focusedIdx = idx
        end
      end
      if containsActive and focusedIdx then
        return split, focusedIdx
      end
    end
  end
  return nil
end

local function resolveSearchPaneFromSession(winFrame)
  local split, focusedIdx = resolveActiveSearchSplitFromSession()
  if not split or not focusedIdx then
    return nil
  end
  local total = 0
  for _, size in ipairs(split.sizes) do
    total = total + (tonumber(size) or 0)
  end
  if total <= 0 then
    return nil
  end
  local offset = 0
  for idx = 1, focusedIdx - 1 do
    offset = offset + ((tonumber(split.sizes[idx]) or 0) / total)
  end
  local ratio = (tonumber(split.sizes[focusedIdx]) or 0) / total
  local isFirst = focusedIdx == 1
  local isLast = focusedIdx == #split.tabs
  if split.axis == "vertical" then
    local raw = {
      x = winFrame.x,
      y = winFrame.y + winFrame.h * offset,
      w = winFrame.w,
      h = winFrame.h * ratio,
    }
    return applySearchFallbackCardInset(raw, winFrame, true, true, isFirst, isLast)
  end
  local raw = {
    x = winFrame.x + winFrame.w * offset,
    y = winFrame.y,
    w = winFrame.w * ratio,
    h = winFrame.h,
  }
  return applySearchFallbackCardInset(raw, winFrame, isFirst, isLast, true, true)
end

local function resolveSearchSidebarRect(app, win, winFrame)
  local sidebarWidth = SEARCH_DEFAULT_SIDEBAR_WIDTH
  local axRect = resolveSearchPaneFromAX(app, winFrame)
  if not axRect then
    local panes = collectSearchPaneRectsFromAX(win, winFrame)
    axRect = panes[1]
  end
  if axRect and axRect.x > winFrame.x + 80 and (axRect.x - winFrame.x) <= math.min(600, winFrame.w * 0.5) then
    sidebarWidth = axRect.x - winFrame.x
  end
  return {
    x = winFrame.x,
    y = winFrame.y,
    w = math.min(sidebarWidth, winFrame.w),
    h = winFrame.h,
  }
end

local function searchWindowKey(win)
  if win and win.id then
    local ok, id = pcall(function() return win:id() end)
    if ok and id then
      return id
    end
  end
  return "default"
end

local function searchRectsMatch(a, b)
  if not a or not b then
    return false
  end
  return math.abs(a.x - b.x) <= 2
    and math.abs(a.y - b.y) <= 2
    and math.abs(a.w - b.w) <= 2
    and math.abs(a.h - b.h) <= 2
end

local function resolveSearchHighlightRect(app)
  if not app or app:bundleID() ~= SEARCH_BUNDLE_ID then
    return nil
  end
  if app.isHidden and app:isHidden() then
    return nil
  end
  local win = app:focusedWindow() or app:mainWindow()
  if not win or (win.isMinimized and win:isMinimized()) or (win.isVisible and not win:isVisible()) then
    return nil
  end
  local winFrame = win:frame()
  if not winFrame or winFrame.w < 100 or winFrame.h < 100 then
    return nil
  end

  if searchSidebarMode then
    return resolveSearchSidebarRect(app, win, winFrame)
  end

  local axRect = resolveSearchPaneFromAX(app, winFrame)
  if searchOptimisticRect then
    local age = nowSeconds() - searchOptimisticRect.at
    if age <= SEARCH_OPTIMISTIC_TTL and searchOptimisticRect.winKey == searchWindowKey(win) then
      -- While Search is still transferring AX focus off the previous pane, hold the
      -- optimistic target so the highlight never flickers back to the old pane.
      if not axRect or (searchOptimisticRect.prevAxRect and searchRectsMatch(axRect, searchOptimisticRect.prevAxRect)) then
        local clamped = normalizeSearchCardRect(searchOptimisticRect.rect, winFrame, false)
        if clamped then
          return clamped
        end
      end
    end
    searchOptimisticRect = nil
  end

  if axRect then
    return axRect
  end

  local panes = collectSearchPaneRectsFromAX(win, winFrame)
  if #panes == 1 then
    return panes[1]
  elseif #panes >= 2 then
    local _, focusedIdx = resolveActiveSearchSplitFromSession()
    if focusedIdx and panes[focusedIdx] then
      return panes[focusedIdx]
    end
    return panes[1]
  end

  local sessionRect = resolveSearchPaneFromSession(winFrame)
  if sessionRect then
    return sessionRect
  end

  return applySearchFallbackCardInset(
    { x = winFrame.x, y = winFrame.y, w = winFrame.w, h = winFrame.h },
    winFrame,
    true,
    true,
    true,
    true
  )
end

local function refreshSearchHighlight(appOverride)
  local app = appOverride or (hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication())
  if not app or app:bundleID() ~= SEARCH_BUNDLE_ID then
    hideSearchHighlight()
    return false
  end
  local rect = resolveSearchHighlightRect(app)
  if not rect then
    hideSearchHighlight()
    return false
  end
  showSearchHighlight(rect)
  return true
end

local function scheduleSearchSettleBurst()
  if not hs.timer or not hs.timer.doAfter then
    return
  end
  if searchNavigation.settleTimers then
    for _, timer in ipairs(searchNavigation.settleTimers) do
      timer:stop()
    end
  end
  searchNavigation.settleTimers = {}
  for _, delay in ipairs(SEARCH_SETTLE_DELAYS) do
    local timer = hs.timer.doAfter(delay, function()
      refreshSearchHighlight()
    end)
    searchNavigation.settleTimers[#searchNavigation.settleTimers + 1] = timer
  end
end

local function startSearchAxObserver(app)
  if
    not app
    or app:bundleID() ~= SEARCH_BUNDLE_ID
    or not hs.axuielement
    or not hs.axuielement.observer
    or not hs.axuielement.observer.new
    or not hs.axuielement.applicationElement
  then
    return
  end
  local pid = app:pid()
  if not pid then
    return
  end
  if searchNavigation.axObserver and searchNavigation.axObserverPid == pid then
    return
  end
  stopSearchAxObserver()

  local okObs, obs = pcall(hs.axuielement.observer.new, pid)
  if not okObs or not obs then
    return
  end
  local okAx, axApp = pcall(hs.axuielement.applicationElement, app)
  if not okAx or not axApp then
    pcall(function() obs:stop() end)
    return
  end

  obs:callback(function(_, _, notification)
    local front = hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication()
    if not front or front:bundleID() ~= SEARCH_BUNDLE_ID then
      hideSearchHighlight()
      return
    end
    if notification == "AXWindowMoved" or notification == "AXWindowResized" then
      local now = nowSeconds()
      if (now - searchLastDragRefreshAt) >= SEARCH_DRAG_THROTTLE then
        searchLastDragRefreshAt = now
        refreshSearchHighlight(front)
      end
      scheduleSearchSettleBurst()
      return
    end
    refreshSearchHighlight(front)
  end)

  for _, notif in ipairs({
    "AXFocusedUIElementChanged",
    "AXFocusedWindowChanged",
    "AXMainWindowChanged",
    "AXWindowMoved",
    "AXWindowResized",
    "AXWindowMiniaturized",
    "AXWindowDeminiaturized",
    "AXUIElementDestroyed",
  }) do
    pcall(function()
      obs:addWatcher(axApp, notif)
    end)
  end

  local okStart = pcall(function()
    obs:start()
  end)
  if okStart then
    searchNavigation.axObserver = obs
    searchNavigation.axObserverPid = pid
  end
end

local function stopSearchPoller()
  if searchNavigation.pollTimer then
    searchNavigation.pollTimer:stop()
    searchNavigation.pollTimer = nil
  end
end

local function startSearchPoller()
  stopSearchPoller()
  if not hs.timer or not hs.timer.doEvery then
    return
  end
  searchNavigation.pollTimer = hs.timer.doEvery(SEARCH_POLL_INTERVAL, function()
    local app = hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication()
    if not app or app:bundleID() ~= SEARCH_BUNDLE_ID then
      stopSearchPoller()
      stopSearchAxObserver()
      hideSearchHighlight()
      return
    end
    refreshSearchHighlight(app)
  end)
end

searchNavigation.readSession = readSearchSession
searchNavigation.refreshHighlight = refreshSearchHighlight
searchNavigation.normalizeCardRect = normalizeSearchCardRect
searchNavigation.resetState = function()
  searchLastCanvasState = nil
  searchObservedCardInset = nil
  searchOptimisticRect = nil
  searchSessionCache = { mtime = nil, data = nil }
end

local function exitSearchSidebarMode(app)
  if not searchSidebarMode then
    return
  end
  searchSidebarMode = false
  searchSidebarPid = nil
  refreshSearchHighlight(app)
end

local function enterSearchSidebarMode(app)
  if not app or app:bundleID() ~= SEARCH_BUNDLE_ID then
    return
  end
  app:selectMenuItem({ "View", "Show Sidebar" })
  searchSidebarMode = true
  searchSidebarPid = app:pid()
  refreshSearchHighlight(app)
  scheduleSearchSettleBurst()
end

local beginPrefix
local function handleSearchSidebarKey(app, keyCode, flags)
  if isPlainKey(flags) then
    if
      (keycodes.j ~= nil and keyCode == keycodes.j)
      or (keycodes.down ~= nil and keyCode == keycodes.down)
    then
      app:selectMenuItem({ "Tabs", "Next Tab" })
      scheduleSearchSettleBurst()
      return true
    end
    if
      (keycodes.k ~= nil and keyCode == keycodes.k)
      or (keycodes.up ~= nil and keyCode == keycodes.up)
    then
      app:selectMenuItem({ "Tabs", "Previous Tab" })
      scheduleSearchSettleBurst()
      return true
    end
    if
      (keycodes.escape ~= nil and keyCode == keycodes.escape)
      or (keycodes["return"] ~= nil and keyCode == keycodes["return"])
      or (keycodes[";"] ~= nil and keyCode == keycodes[";"])
      or (keycodes.right ~= nil and keyCode == keycodes.right)
      or (keycodes.q ~= nil and keyCode == keycodes.q)
    then
      exitSearchSidebarMode(app)
      return true
    end
    if keycodes.tab ~= nil and keyCode == keycodes.tab then
      exitSearchSidebarMode(app)
      beginPrefix(app, "tab")
      return true
    end
  end

  exitSearchSidebarMode(app)
  return false
end

searchNavigation.isSidebarMode = function()
  return searchSidebarMode
end

local function menuAction(menuPath, refreshesSearchHighlight)
  return function(app)
    if app then
      app:selectMenuItem(menuPath)
    end
    if refreshesSearchHighlight then
      refreshSearchHighlight(app)
      scheduleSearchSettleBurst()
    end
  end
end

local function searchShortcutAction(modifiers, key)
  return function()
    sendShortcut(modifiers, key)
    scheduleSearchSettleBurst()
  end
end

-- Herdr Tab-prefix bindings translated to Search browser's native menus and shortcuts.
-- Option (Alt) aliases are intentionally omitted because AeroSpace owns Alt globally.
-- Search's Split View is side-by-side (up to 4 panes); j/k navigate tabs in the
-- vertical sidebar (matching Arc) while l/; focus left/right split panes.
local searchPlainBindings = {}
local searchShiftBindings = {}

addKeyBinding(searchPlainBindings, "q", shortcutAction({ "cmd" }, "q"))
addKeyBinding(searchPlainBindings, "b", searchShortcutAction({ "cmd" }, "s"))
addKeyBinding(searchPlainBindings, "e", function(app)
  if searchSidebarMode then
    exitSearchSidebarMode(app)
  else
    enterSearchSidebarMode(app)
  end
end)
addKeyBinding(searchPlainBindings, "c", searchShortcutAction({ "cmd" }, "t"))
addKeyBinding(searchPlainBindings, "p", menuAction({ "Tabs", "Previous Tab" }, true))
addKeyBinding(searchPlainBindings, "n", menuAction({ "Tabs", "Next Tab" }, true))
for digit = 1, 9 do
  local digitKey = tostring(digit)
  addKeyBinding(searchPlainBindings, digitKey, searchShortcutAction({ "cmd" }, digitKey))
end
addKeyBinding(searchPlainBindings, "l", menuAction({ "Tabs", "Focus Left Page" }, true))
addKeyBinding(searchPlainBindings, "left", menuAction({ "Tabs", "Focus Left Page" }, true))
addKeyBinding(searchPlainBindings, ";", menuAction({ "Tabs", "Focus Right Page" }, true))
addKeyBinding(searchPlainBindings, "right", menuAction({ "Tabs", "Focus Right Page" }, true))
addKeyBinding(searchPlainBindings, "j", menuAction({ "Tabs", "Next Tab" }, true))
addKeyBinding(searchPlainBindings, "down", menuAction({ "Tabs", "Next Tab" }, true))
addKeyBinding(searchPlainBindings, "k", menuAction({ "Tabs", "Previous Tab" }, true))
addKeyBinding(searchPlainBindings, "up", menuAction({ "Tabs", "Previous Tab" }, true))
addKeyBinding(searchPlainBindings, "h", menuAction({ "Tabs", "Split Current Page" }, true))
addKeyBinding(searchPlainBindings, "v", menuAction({ "Tabs", "Split Current Page" }, true))
addKeyBinding(searchPlainBindings, "-", menuAction({ "Tabs", "Split Current Page" }, true))
addKeyBinding(searchPlainBindings, "f", menuAction({ "Tabs", "Separate Split Tabs" }, true))
addKeyBinding(searchPlainBindings, "x", searchShortcutAction({ "cmd" }, "w"))
addKeyBinding(searchPlainBindings, "s", shortcutAction({ "cmd" }, ","))

addKeyBinding(searchShiftBindings, "n", searchShortcutAction({ "cmd" }, "n"))
addKeyBinding(searchShiftBindings, "d", searchShortcutAction({ "cmd", "shift" }, "w"))
addKeyBinding(searchShiftBindings, "t", menuAction({ "Tabs", "Rename Tab" }))
addKeyBinding(searchShiftBindings, "p", menuAction({ "Tabs", "Rename Tab" }))
addKeyBinding(searchShiftBindings, "x", function(app)
  if app and app:selectMenuItem({ "Tabs", "Close Both Pages" }) then
    scheduleSearchSettleBurst()
    return
  end
  sendShortcut({ "cmd" }, "w")
  scheduleSearchSettleBurst()
end)

beginPrefix = function(app, key)
  waitingForPrefix = true
  prefixApplicationPid = app:pid()
  prefixKey = key
  stopPrefixTimer()
  prefixTimer = hs.timer.doAfter(PREFIX_TIMEOUT, function()
    if waitingForPrefix then
      clearPrefix(true)
    end
  end)
  arcNavigation.prefixTimer = prefixTimer
end

local function handleArcPrefixFollowup(keyCode, flags, event)
  if not isPlainKey(flags) then
    replayPrefixAndEvent(event)
    return true
  end

  if keyCode == keycodes.x then
    clearPrefix(false)
    archiveHoveredArcTab()
    return true
  end

  if keyCode == keycodes.l then
    clearPrefix(false)
    sendShortcut({ "ctrl", "shift" }, "1")
    return true
  end

  if keyCode == keycodes[";"] then
    clearPrefix(false)
    sendShortcut({ "ctrl", "shift" }, "2")
    return true
  end

  if keyCode == keycodes.j then
    clearPrefix(false)
    sendShortcut({ "cmd", "alt" }, "down")
    return true
  end

  if keyCode == keycodes.k then
    clearPrefix(false)
    sendShortcut({ "cmd", "alt" }, "up")
    return true
  end

  if keyCode == keycodes.h then
    clearPrefix(false)
    addRightArcSplit()
    return true
  end

  if keyCode == keycodes.v then
    clearPrefix(false)
    runArcCommand("Add Top Split")
    return true
  end

  replayPrefixAndEvent(event)
  return true
end

local function handleTabPrefixFollowup(app, keyCode, flags, event, plainBindings, shiftBindings)
  if isPlainKey(flags) then
    if keycodes.tab ~= nil and keyCode == keycodes.tab then
      clearPrefix(false)
      replayPrefix("tab")
      return true
    end

    if keycodes.escape ~= nil and keyCode == keycodes.escape then
      clearPrefix(false)
      return true
    end

    local action = plainBindings[keyCode]
    if action then
      clearPrefix(false)
      action(app)
      return true
    end
  elseif isShiftOnlyKey(flags) then
    local action = shiftBindings[keyCode]
    if action then
      clearPrefix(false)
      action(app)
      return true
    end
  end

  replayPrefixAndEvent(event)
  return true
end

local function handleOrcaPrefixFollowup(app, keyCode, flags, event)
  return handleTabPrefixFollowup(app, keyCode, flags, event, orcaPlainBindings, orcaShiftBindings)
end

local function handleSearchPrefixFollowup(app, keyCode, flags, event)
  return handleTabPrefixFollowup(app, keyCode, flags, event, searchPlainBindings, searchShiftBindings)
end

local arcKeyTap = hs.eventtap.new(
  { hs.eventtap.event.types.keyDown },
  function(event)
    if event:getProperty(EVENT_SOURCE_USER_DATA) == REPLAY_MARKER then
      return false
    end

    if hs.eventtap.isSecureInputEnabled() then
      clearPrefix(false)
      exitOrcaResizeMode()
      exitSearchSidebarMode()
      return false
    end

    local app = hs.application.frontmostApplication()
    if waitingForPrefix and (not app or app:pid() ~= prefixApplicationPid) then
      clearPrefix(false)
    end
    if orcaResizeMode and (not app or app:bundleID() ~= ORCA_BUNDLE_ID or app:pid() ~= orcaResizePid) then
      exitOrcaResizeMode()
    end
    if searchSidebarMode and (not app or app:bundleID() ~= SEARCH_BUNDLE_ID or app:pid() ~= searchSidebarPid) then
      exitSearchSidebarMode()
    end
    if not app then
      return false
    end

    local bundleID = app:bundleID()
    if bundleID ~= ARC_BUNDLE_ID and bundleID ~= ORCA_BUNDLE_ID and bundleID ~= SEARCH_BUNDLE_ID then
      return false
    end

    local keyCode = event:getKeyCode()
    local flags = event:getFlags()

    if orcaResizeMode and bundleID == ORCA_BUNDLE_ID then
      return handleOrcaResizeKey(app, keyCode, flags)
    end
    if searchSidebarMode and bundleID == SEARCH_BUNDLE_ID then
      return handleSearchSidebarKey(app, keyCode, flags)
    end

    if not waitingForPrefix then
      if bundleID == ARC_BUNDLE_ID then
        if keycodes["\\"] ~= nil and keyCode == keycodes["\\"] and isPlainKey(flags) then
          beginPrefix(app, "\\")
          return true
        end
        return false
      end

      if bundleID == SEARCH_BUNDLE_ID then
        if keycodes.tab ~= nil and keyCode == keycodes.tab and isPlainKey(flags) then
          beginPrefix(app, "tab")
          return true
        end
        return false
      end

      if keycodes.tab ~= nil and keyCode == keycodes.tab and isPlainKey(flags) then
        beginPrefix(app, "tab")
        return true
      end
      local isCmdOnly = flags.cmd and not (flags.alt or flags.ctrl or flags.shift)
      local isCmdShift = flags.cmd and flags.shift and not (flags.alt or flags.ctrl)
      local isCmdAlt = flags.cmd and flags.alt and not (flags.ctrl or flags.shift)
      if isCmdOnly then
        if keycodes.b ~= nil and keyCode == keycodes.b then
          if not consumePassiveSuppression("cmd-b") then
            toggleOptimisticSidebar("sidebarOpen", true, app)
          end
        elseif keycodes.d ~= nil and keyCode == keycodes.d then
          if not consumePassiveSuppression("cmd-d") then
            recordOptimisticSplit(app, "horizontal")
          end
        elseif keycodes.w ~= nil and keyCode == keycodes.w then
          if not consumePassiveSuppression("cmd-w") then
            handleOrcaCloseIntent(app)
          end
        elseif
          (keycodes["["] ~= nil and keyCode == keycodes["["])
          or (keycodes["]"] ~= nil and keyCode == keycodes["]"])
          or (keycodes.t ~= nil and keyCode == keycodes.t)
        then
          scheduleOrcaSettleBurst()
        end
      elseif isCmdShift then
        if keycodes.e ~= nil and keyCode == keycodes.e then
          if not consumePassiveSuppression("cmd-shift-e") then
            toggleOptimisticSidebar("rightSidebarOpen", false, app)
          end
        elseif keycodes.d ~= nil and keyCode == keycodes.d then
          if not consumePassiveSuppression("cmd-shift-d") then
            recordOptimisticSplit(app, "vertical")
          end
        elseif
          (keycodes["["] ~= nil and keyCode == keycodes["["])
          or (keycodes["]"] ~= nil and keyCode == keycodes["]"])
          or (keycodes["return"] ~= nil and keyCode == keycodes["return"])
        then
          scheduleOrcaSettleBurst()
        end
      elseif isCmdAlt then
        if keycodes["2"] ~= nil and keyCode == keycodes["2"] then
          openOrcaRightSidebarTab(app, ORCA_RIGHT_SIDEBAR_TABS.agents)
          return true
        elseif keycodes["5"] ~= nil and keyCode == keycodes["5"] then
          openOrcaRightSidebarTab(app, ORCA_RIGHT_SIDEBAR_TABS.agentDeck)
          return true
        elseif keycodes["6"] ~= nil and keyCode == keycodes["6"] then
          openOrcaRightSidebarTab(app, ORCA_RIGHT_SIDEBAR_TABS.agentInbox)
          return true
        elseif
          (keycodes["1"] ~= nil and keyCode == keycodes["1"])
          or (keycodes["3"] ~= nil and keyCode == keycodes["3"])
          or (keycodes["4"] ~= nil and keyCode == keycodes["4"])
        then
          setOptimisticSidebar("rightSidebarOpen", true, app)
        end
      elseif flags.ctrl and not (flags.cmd or flags.alt or flags.shift) then
        scheduleOrcaSettleBurst()
      end
      return false
    end

    if bundleID == ARC_BUNDLE_ID then
      return handleArcPrefixFollowup(keyCode, flags, event)
    end

    if bundleID == SEARCH_BUNDLE_ID then
      return handleSearchPrefixFollowup(app, keyCode, flags, event)
    end

    return handleOrcaPrefixFollowup(app, keyCode, flags, event)
  end
)

arcNavigation.keyTap = arcKeyTap
arcKeyTap:start()

-- Keep the Orca active-pane highlight synchronized with app focus, window geometry,
-- mouse clicks, and Orca's live profile-state.db updates.
if hs.application and hs.application.watcher then
  orcaNavigation.appWatcher = hs.application.watcher.new(function(_, eventType, appObject)
    if not appObject or appObject:bundleID() ~= ORCA_BUNDLE_ID then
      if eventType == hs.application.watcher.activated then
        stopOrcaWalPoller()
        hideOrcaHighlight()
      end
      return
    end
    if eventType == hs.application.watcher.activated then
      startOrcaWalPoller()
      refreshOrcaHighlight(appObject)
      scheduleOrcaSettleBurst()
    elseif
      eventType == hs.application.watcher.deactivated
      or eventType == hs.application.watcher.hidden
      or eventType == hs.application.watcher.terminated
    then
      exitOrcaResizeMode()
      stopOrcaWalPoller()
      hideOrcaHighlight()
    end
  end):start()
end

if hs.window and hs.window.filter then
  local okFilter, wf = pcall(hs.window.filter.new, "Orca")
  if okFilter and wf then
    wf:subscribe({
      hs.window.filter.windowMoved,
      hs.window.filter.windowFocused,
      hs.window.filter.windowUnfocused,
      hs.window.filter.windowMinimized,
      hs.window.filter.windowUnminimized,
    }, function()
      refreshOrcaHighlight()
      scheduleOrcaHighlightRefresh(0.05)
    end)
    orcaNavigation.windowFilter = wf
  end
end

if
  hs.eventtap
  and hs.eventtap.event
  and hs.eventtap.event.types
  and hs.eventtap.event.types.leftMouseUp
then
  local mouseEventsToWatch = { hs.eventtap.event.types.leftMouseUp }
  if hs.eventtap.event.types.leftMouseDown then
    mouseEventsToWatch[#mouseEventsToWatch + 1] = hs.eventtap.event.types.leftMouseDown
  end
  orcaNavigation.mouseTap = hs.eventtap.new(
    mouseEventsToWatch,
    function(event)
      if event.getProperty and event:getProperty(EVENT_SOURCE_USER_DATA) == REPLAY_MARKER then
        return false
      end
      local app = hs.application.frontmostApplication()
      if not app or app:bundleID() ~= ORCA_BUNDLE_ID then
        orcaActiveMouseDrag = nil
        return false
      end
      local evType = event.getType and event:getType() or hs.eventtap.event.types.leftMouseUp
      local loc = event.location and event:location() or nil
      if evType == hs.eventtap.event.types.leftMouseDown then
        if loc then
          local snap = getOrcaLayoutSnapshot(app)
          local divider = findDividerNearPoint(snap, loc)
          if divider then
            orcaActiveMouseDrag = {
              divider = divider,
              startLoc = { x = loc.x, y = loc.y },
              worktreeId = snap.state.worktreeId,
            }
          else
            orcaActiveMouseDrag = nil
          end
        else
          orcaActiveMouseDrag = nil
        end
        return false
      end

      -- leftMouseUp handling
      exitOrcaResizeMode(app)
      local drag = orcaActiveMouseDrag
      orcaActiveMouseDrag = nil

      if drag and loc then
        local moved = math.abs(loc.x - drag.startLoc.x) + math.abs(loc.y - drag.startLoc.y)
        if moved >= 4 then
          local d = drag.divider
          local r = d.rect
          local newRatio = d.ratio
          if d.axis == "horizontal" and r.w > 1 then
            newRatio = clamp((loc.x - r.x) / r.w, ORCA_SPLIT_MIN_RATIO, ORCA_SPLIT_MAX_RATIO)
          elseif d.axis == "vertical" and r.h > 1 then
            newRatio = clamp((loc.y - r.y) / r.h, ORCA_SPLIT_MIN_RATIO, ORCA_SPLIT_MAX_RATIO)
          end
          orcaZoomState = nil
          if d.virtualSplit then
            d.virtualSplit.ratio = newRatio
          else
            orcaOptimisticRatios[d.splitKey] = {
              ratio = newRatio,
              prevDbRatio = d.dbRatio,
              at = nowSeconds(),
            }
          end
          refreshOrcaHighlight(app)
          scheduleOrcaSettleBurst()
          return false
        end
      end

      if loc then
        local snap = getOrcaLayoutSnapshot(app)
        if snap then
          for _, pane in ipairs(snap.panes) do
            local r = pane.rect
            if loc.x >= r.x and loc.x <= (r.x + r.w) and loc.y >= r.y and loc.y <= (r.y + r.h) then
              -- Clicking the 'x' close button on an empty virtual split landing pane closes it.
              if
                pane.isVirtualLanding
                and loc.x >= (r.x + r.w - 44)
                and loc.y >= (r.y + ORCA_TAB_BAR_HEIGHT - 4)
                and loc.y <= (r.y + ORCA_TAB_BAR_HEIGHT + 40)
              then
                local removed = removeVirtualSplit(snap.state.worktreeId, pane.groupId)
                if removed then
                  orcaOptimisticPane = {
                    id = removed.targetGroupId,
                    worktreeId = snap.state.worktreeId,
                    at = nowSeconds(),
                    sticky = removed.targetGroupId:sub(1, 16) == "__virtual_split_",
                  }
                  refreshOrcaHighlight(app)
                  scheduleOrcaSettleBurst()
                  return false
                end
              end
              orcaOptimisticPane = {
                id = pane.id,
                worktreeId = snap.state.worktreeId,
                at = nowSeconds(),
                sticky = pane.isVirtualLanding == true,
              }
              showOrcaHighlight(pane.highlightRect)
              break
            end
          end
        end
      end
      scheduleOrcaSettleBurst()
      return false
    end
  ):start()
end

if hs.pathwatcher and hs.fs and hs.fs.attributes and hs.fs.attributes(ORCA_PROFILE_DIR) then
  orcaNavigation.dbWatcher = hs.pathwatcher.new(ORCA_PROFILE_DIR, function(paths)
    for _, path in ipairs(paths) do
      if path:match("profile%-state%.db") then
        refreshOrcaHighlight()
        return
      end
    end
  end):start()
end

do
  local initialFrontmost = hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication()
  if initialFrontmost and initialFrontmost:bundleID() == ORCA_BUNDLE_ID then
    startOrcaWalPoller()
  end
end
refreshOrcaHighlight()

-- Keep the Search active-pane / active-window highlight synchronized with app focus,
-- native AX notifications, window geometry, mouse clicks/drags, and session updates.
if hs.application and hs.application.watcher then
  searchNavigation.appWatcher = hs.application.watcher.new(function(_, eventType, appObject)
    if not appObject or appObject:bundleID() ~= SEARCH_BUNDLE_ID then
      if eventType == hs.application.watcher.activated then
        stopSearchPoller()
        stopSearchAxObserver()
        hideSearchHighlight()
      end
      return
    end
    if eventType == hs.application.watcher.activated then
      startSearchAxObserver(appObject)
      startSearchPoller()
      refreshSearchHighlight(appObject)
      scheduleSearchSettleBurst()
    elseif
      eventType == hs.application.watcher.deactivated
      or eventType == hs.application.watcher.hidden
      or eventType == hs.application.watcher.terminated
    then
      exitSearchSidebarMode()
      stopSearchPoller()
      stopSearchAxObserver()
      hideSearchHighlight()
    end
  end):start()
end

if hs.window and hs.window.filter then
  local okFilter, wf = pcall(hs.window.filter.new, "Search")
  if okFilter and wf then
    local events = {
      hs.window.filter.windowMoved,
      hs.window.filter.windowFocused,
      hs.window.filter.windowUnfocused,
      hs.window.filter.windowMinimized,
      hs.window.filter.windowUnminimized,
    }
    for _, extra in ipairs({
      hs.window.filter.windowDestroyed,
      hs.window.filter.windowHidden,
      hs.window.filter.windowVisible,
    }) do
      if extra then
        events[#events + 1] = extra
      end
    end
    wf:subscribe(events, function()
      refreshSearchHighlight()
      scheduleSearchSettleBurst()
    end)
    searchNavigation.windowFilter = wf
  end
end

if
  hs.eventtap
  and hs.eventtap.event
  and hs.eventtap.event.types
  and hs.eventtap.event.types.leftMouseUp
then
  local searchMouseEvents = { hs.eventtap.event.types.leftMouseUp }
  if hs.eventtap.event.types.leftMouseDown then
    table.insert(searchMouseEvents, 1, hs.eventtap.event.types.leftMouseDown)
  end
  if hs.eventtap.event.types.leftMouseDragged then
    searchMouseEvents[#searchMouseEvents + 1] = hs.eventtap.event.types.leftMouseDragged
  end

  searchNavigation.mouseTap = hs.eventtap.new(
    searchMouseEvents,
    function(event)
      if event.getProperty and event:getProperty(EVENT_SOURCE_USER_DATA) == REPLAY_MARKER then
        return false
      end
      local app = hs.application.frontmostApplication()
      if not app or app:bundleID() ~= SEARCH_BUNDLE_ID then
        return false
      end
      local evType = event.getType and event:getType() or nil
      if evType == hs.eventtap.event.types.leftMouseDown then
        exitSearchSidebarMode(app)
        local loc = event.location and event:location() or nil
        local win = app:focusedWindow() or app:mainWindow()
        local winFrame = win and win:frame() or nil
        if loc and win and winFrame then
          local panes = collectSearchPaneRectsFromAX(win, winFrame)
          for _, pane in ipairs(panes) do
            if
              loc.x >= pane.x
              and loc.x <= (pane.x + pane.w)
              and loc.y >= pane.y
              and loc.y <= (pane.y + pane.h)
            then
              local prevAxRect = resolveSearchPaneFromAX(app, winFrame)
              searchOptimisticRect = {
                rect = pane,
                prevAxRect = prevAxRect,
                at = nowSeconds(),
                winKey = searchWindowKey(win),
              }
              showSearchHighlight(pane)
              scheduleSearchSettleBurst()
              return false
            end
          end
        end
        refreshSearchHighlight(app)
        scheduleSearchSettleBurst()
        return false
      elseif evType == hs.eventtap.event.types.leftMouseDragged then
        local now = nowSeconds()
        if (now - searchLastDragRefreshAt) >= SEARCH_DRAG_THROTTLE then
          searchLastDragRefreshAt = now
          refreshSearchHighlight(app)
        end
        return false
      end

      -- leftMouseUp
      exitSearchSidebarMode(app)
      searchOptimisticRect = nil
      refreshSearchHighlight(app)
      scheduleSearchSettleBurst()
      return false
    end
  ):start()
end

if hs.pathwatcher and hs.fs and hs.fs.attributes and hs.fs.attributes(SEARCH_DATA_DIR) then
  searchNavigation.sessionWatcher = hs.pathwatcher.new(SEARCH_DATA_DIR, function(paths)
    for _, path in ipairs(paths) do
      if path:match("session%.json") then
        searchSessionCache = { mtime = nil, data = nil }
        local app = hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication()
        if app and app:bundleID() == SEARCH_BUNDLE_ID then
          refreshSearchHighlight(app)
        end
        return
      end
    end
  end):start()
end

do
  local initialFrontmost = hs.application and hs.application.frontmostApplication and hs.application.frontmostApplication()
  if initialFrontmost and initialFrontmost:bundleID() == SEARCH_BUNDLE_ID then
    startSearchAxObserver(initialFrontmost)
    startSearchPoller()
  end
end
refreshSearchHighlight()

local function reloadConfig(changedPaths)
  for _, path in ipairs(changedPaths) do
    if path:match("%.lua$") then
      hs.reload()
      return
    end
  end
end

local configFile = hs.fs.pathToAbsolute(hs.configdir .. "/init.lua")
local configSourceDirectory = configFile:match("^(.+)/[^/]+$")
local configDirectories = { hs.configdir }

if configSourceDirectory ~= hs.configdir then
  table.insert(configDirectories, configSourceDirectory)
end

hammerspoonConfig.configWatchers = {}
for _, directory in ipairs(configDirectories) do
  table.insert(
    hammerspoonConfig.configWatchers,
    hs.pathwatcher.new(directory, reloadConfig):start()
  )
end
