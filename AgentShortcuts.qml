import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Shortcuts section of the Agents panel (agentselector.agents).
//
// One line per installed coding agent: its mark and name, which open or switch
// to that agent's terminal when clicked, and a shortcut chip that opens a
// recorder for a global Hyprland shortcut doing the same. agents.sh, beside
// this file, owns the store (~/.config/omarchy/agent-shortcuts.json), the
// generated ~/.config/hypr/agent-shortcuts.lua, and the reload.
//
// Kept apart from Panel.qml so the stock panel can be re-synced from upstream
// with only the few lines that place this section.
Column {
  id: root

  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color urgent: Commons.Color.urgent
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family
  // Whether the panel is open: the list is read each time it opens, and an
  // unfinished recording is dropped when it closes.
  property bool open: false

  // True while the recorder holds the keyboard; the panel's key catcher
  // stands down for it.
  readonly property bool recording: editingAgentId !== ""
  // Asked when the recorder lets go, so the panel can take the keys back.
  signal keysReleased()
  // Asked before an agent opens, so the panel can close.
  signal launched()

  width: parent ? parent.width : 0
  spacing: Style.space(8)
  visible: agentRows.length > 0

  readonly property string helperScript: {
    var url = String(Qt.resolvedUrl("agents.sh"))
    return url.indexOf("file://") === 0 ? url.slice(7) : url
  }

  property var agentRows: []
  // Folded down to its header; remembered by agents.sh across sessions.
  property bool collapsed: false
  // Edit shows every agent with an eye to hide or show it. Hidden agents
  // keep their shortcuts; they just leave this list.
  property bool editingList: false
  readonly property var shownRows: editingList ? agentRows : agentRows.filter(function(a) { return !a.hidden })
  readonly property int hiddenCount: agentRows.filter(function(a) { return a.hidden }).length
  readonly property int setCount: agentRows.filter(function(a) { return String(a.shortcut || "") !== "" }).length
  property string lastStateText: ""

  onOpenChanged: {
    if (open) refresh()
    else {
      if (recording) endShortcutEdit()
      editingList = false
    }
  }

  function toggleCollapsed() {
    if (recording) endShortcutEdit()
    editingList = false
    collapsed = !collapsed
    run(["collapse", collapsed ? "on" : "off"])
  }

  function toggleEditList() {
    if (recording) endShortcutEdit()
    editingList = !editingList
  }

  // Flips the row at once and lets the next state read confirm it.
  function setHidden(id, hide) {
    agentRows = agentRows.map(function(a) {
      if (a.id !== id) return a
      var c = Object.assign({}, a)
      c.hidden = hide
      return c
    })
    run([hide ? "hide" : "show", id])
  }

  function run(args) {
    var p = actionProc.createObject(root, { command: [helperScript].concat(args) })
    p.running = true
  }
  Component.onCompleted: refresh()

  function refresh() {
    if (!stateProc.running) stateProc.running = true
  }

  function applyState(text) {
    var t = String(text || "")
    if (t === lastStateText) return
    try {
      var s = JSON.parse(t)
      agentRows = s.agents || []
      collapsed = !!s.collapsed
      lastStateText = t
    } catch (e) {
      console.warn("agents/shortcuts: bad state", e)
    }
  }

  function agentLabel(id) {
    for (var i = 0; i < agentRows.length; i++)
      if (agentRows[i].id === id) return String(agentRows[i].label || id)
    return String(id || "")
  }

  function activate(id) {
    launched()
    Util.execArgv([helperScript, "activate", id])
  }

  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  // ------------------------------------------------------------ recorder
  //
  // One agent at a time can be in the editor. Modifiers come from the keys
  // held while recording or from the chips, so a combo Hyprland already
  // swallows (it never reaches the panel) can still be entered by toggling
  // its modifiers and pressing the bare key.
  property string editingAgentId: ""
  property bool modSuper: false
  property bool modShift: false
  property bool modCtrl: false
  property bool modAlt: false
  property string recordedKey: ""
  property string shortcutError: ""
  property bool shortcutBusy: false
  property var hyprBinds: []

  readonly property var editingAgentRow: {
    for (var i = 0; i < agentRows.length; i++)
      if (agentRows[i].id === editingAgentId) return agentRows[i]
    return null
  }
  readonly property string pendingCombo: comboString(modSuper, modShift, modCtrl, modAlt, recordedKey)
  readonly property string pendingProblem: comboProblem()
  readonly property string pendingConflict: comboConflict(pendingCombo)

  function startShortcutEdit(id) {
    if (id === "") return
    var current = ""
    for (var i = 0; i < agentRows.length; i++)
      if (agentRows[i].id === id) current = String(agentRows[i].shortcut || "")
    editingAgentId = id
    loadCombo(current)
    shortcutError = ""
    if (!bindsProc.running) bindsProc.running = true
    Qt.callLater(function() { recorder.forceActiveFocus() })
  }

  function endShortcutEdit() {
    editingAgentId = ""
    shortcutError = ""
    Qt.callLater(function() { root.keysReleased() })
  }

  function loadCombo(combo) {
    var parts = String(combo || "").split("+").map(function(p) { return p.trim().toUpperCase() })
    modSuper = parts.indexOf("SUPER") >= 0
    modShift = parts.indexOf("SHIFT") >= 0
    modCtrl = parts.indexOf("CTRL") >= 0
    modAlt = parts.indexOf("ALT") >= 0
    var last = parts.length > 0 ? parts[parts.length - 1] : ""
    recordedKey = ["", "SUPER", "SHIFT", "CTRL", "ALT"].indexOf(last) >= 0 ? "" : last
  }

  function comboString(sup, shift, ctrl, alt, key) {
    if (key === "") return ""
    var parts = []
    if (sup) parts.push("SUPER")
    if (shift) parts.push("SHIFT")
    if (ctrl) parts.push("CTRL")
    if (alt) parts.push("ALT")
    parts.push(key)
    return parts.join(" + ")
  }

  // "SUPER + SHIFT + A" reads as "Super+Shift+A" on a line.
  function prettyCombo(combo) {
    if (String(combo || "") === "") return ""
    return String(combo).split("+").map(function(p) {
      p = p.trim()
      return p.length > 1 && !/^F\d+$/.test(p) ? p.charAt(0) + p.slice(1).toLowerCase() : p
    }).join("+")
  }

  // A bare letter would steal it from every text field, so a combo needs a
  // modifier unless its key is a function key.
  function comboProblem() {
    if (recordedKey === "") return ""
    if (!modSuper && !modShift && !modCtrl && !modAlt && !/^F\d+$/.test(recordedKey))
      return "Add a modifier (Super, Ctrl, or Alt) so the key still types normally."
    if (!modSuper && !modCtrl && !modAlt && !/^F\d+$/.test(recordedKey))
      return "Shift alone still types the key. Add Super, Ctrl, or Alt."
    return ""
  }

  function comboMask(combo) {
    var parts = String(combo).split("+").map(function(p) { return p.trim().toUpperCase() })
    var mask = 0
    if (parts.indexOf("SHIFT") >= 0) mask |= 1
    if (parts.indexOf("CTRL") >= 0) mask |= 4
    if (parts.indexOf("ALT") >= 0) mask |= 8
    if (parts.indexOf("SUPER") >= 0) mask |= 64
    return mask
  }

  // What the combo is bound to right now, other than this agent itself.
  function comboConflict(combo) {
    if (combo === "" || editingAgentId === "") return ""
    var parts = combo.split("+")
    var key = parts[parts.length - 1].trim().toUpperCase()
    var mask = comboMask(combo)
    var own = agentLabel(editingAgentId) + " (agent)"
    for (var i = 0; i < hyprBinds.length; i++) {
      var b = hyprBinds[i]
      if (String(b.submap || "") !== "" || b.mouse) continue
      if (Number(b.modmask) !== mask || String(b.key || "").toUpperCase() !== key) continue
      var desc = String(b.description || b.dispatcher || "another action")
      if (desc === own) continue
      return desc
    }
    return ""
  }

  // Qt key -> the xkb name Hyprland binds. Shifted digits map back to their
  // digit so Shift+1 records as 1, not "!".
  function keyNameFor(event) {
    var k = event.key
    if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(k)
    if (k >= Qt.Key_0 && k <= Qt.Key_9) return String.fromCharCode(k)
    if (k >= Qt.Key_F1 && k <= Qt.Key_F24) return "F" + (k - Qt.Key_F1 + 1)
    var names = {}
    names[Qt.Key_Exclam] = "1"; names[Qt.Key_At] = "2"; names[Qt.Key_NumberSign] = "3"
    names[Qt.Key_Dollar] = "4"; names[Qt.Key_Percent] = "5"; names[Qt.Key_AsciiCircum] = "6"
    names[Qt.Key_Ampersand] = "7"; names[Qt.Key_Asterisk] = "8"; names[Qt.Key_ParenLeft] = "9"
    names[Qt.Key_ParenRight] = "0"
    names[Qt.Key_Return] = "RETURN"; names[Qt.Key_Enter] = "RETURN"; names[Qt.Key_Space] = "SPACE"
    names[Qt.Key_Tab] = "TAB"; names[Qt.Key_Backtab] = "TAB"; names[Qt.Key_Backspace] = "BACKSPACE"
    names[Qt.Key_Delete] = "DELETE"; names[Qt.Key_Insert] = "INSERT"; names[Qt.Key_Home] = "HOME"
    names[Qt.Key_End] = "END"; names[Qt.Key_PageUp] = "PRIOR"; names[Qt.Key_PageDown] = "NEXT"
    names[Qt.Key_Up] = "UP"; names[Qt.Key_Down] = "DOWN"; names[Qt.Key_Left] = "LEFT"
    names[Qt.Key_Right] = "RIGHT"
    names[Qt.Key_Minus] = "MINUS"; names[Qt.Key_Underscore] = "MINUS"
    names[Qt.Key_Equal] = "EQUAL"; names[Qt.Key_Plus] = "EQUAL"
    names[Qt.Key_Comma] = "COMMA"; names[Qt.Key_Less] = "COMMA"
    names[Qt.Key_Period] = "PERIOD"; names[Qt.Key_Greater] = "PERIOD"
    names[Qt.Key_Slash] = "SLASH"; names[Qt.Key_Question] = "SLASH"
    names[Qt.Key_Backslash] = "BACKSLASH"; names[Qt.Key_Bar] = "BACKSLASH"
    names[Qt.Key_Semicolon] = "SEMICOLON"; names[Qt.Key_Colon] = "SEMICOLON"
    names[Qt.Key_Apostrophe] = "APOSTROPHE"; names[Qt.Key_QuoteDbl] = "APOSTROPHE"
    names[Qt.Key_QuoteLeft] = "GRAVE"; names[Qt.Key_AsciiTilde] = "GRAVE"
    names[Qt.Key_BracketLeft] = "BRACKETLEFT"; names[Qt.Key_BraceLeft] = "BRACKETLEFT"
    names[Qt.Key_BracketRight] = "BRACKETRIGHT"; names[Qt.Key_BraceRight] = "BRACKETRIGHT"
    return names[k] || ""
  }

  function isModifierKey(k) {
    return k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_AltGr
      || k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R
  }

  function recordKey(event) {
    if (event.key === Qt.Key_Escape) { endShortcutEdit(); return }
    var m = event.modifiers
    var held = (m & (Qt.MetaModifier | Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier)) !== 0
    if (isModifierKey(event.key)) {
      // A modifier on its own lights its chip; the combo waits for a key.
      if (event.key === Qt.Key_Meta || event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R) modSuper = true
      if (event.key === Qt.Key_Shift) modShift = true
      if (event.key === Qt.Key_Control) modCtrl = true
      if (event.key === Qt.Key_Alt) modAlt = true
      return
    }
    // Enter with nothing held saves a finished combo instead of recording it.
    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !held && recordedKey !== "") {
      saveShortcut()
      return
    }
    var name = keyNameFor(event)
    if (name === "") { shortcutError = "That key can't be bound. Try a letter, digit, or F-key."; return }
    shortcutError = ""
    // Held modifiers replace the chips; a bare key keeps whatever is toggled.
    if (held) {
      modSuper = (m & Qt.MetaModifier) !== 0
      modShift = (m & Qt.ShiftModifier) !== 0
      modCtrl = (m & Qt.ControlModifier) !== 0
      modAlt = (m & Qt.AltModifier) !== 0
    }
    recordedKey = name
  }

  function saveShortcut() {
    if (editingAgentId === "" || pendingCombo === "" || pendingProblem !== "" || shortcutBusy) return
    runShortcut(["set", editingAgentId, pendingCombo])
  }

  function clearShortcut() {
    if (editingAgentId === "" || shortcutBusy) return
    runShortcut(["clear", editingAgentId])
  }

  function runShortcut(args) {
    shortcutBusy = true
    shortcutError = ""
    shortcutProc.command = [helperScript, "shortcut"].concat(args)
    shortcutProc.running = true
  }

  // ------------------------------------------------------------ processes

  Process {
    id: stateProc
    running: false
    command: [root.helperScript, "state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyState(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") console.warn("agents/shortcuts", text.trim())
    }
  }

  Component {
    id: actionProc
    Process {
      running: false
      stderr: StdioCollector {
        waitForEnd: true
        onStreamFinished: if (text.trim() !== "") console.warn("agents/shortcuts", text.trim())
      }
      onExited: { root.refresh(); destroy() }
    }
  }

  Process {
    id: shortcutProc
    running: false
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.shortcutError = text.trim()
    }
    onExited: function(code) {
      root.shortcutBusy = false
      root.refresh()
      if (code === 0) root.endShortcutEdit()
      else if (root.shortcutError === "") root.shortcutError = "Saving the shortcut failed."
    }
  }

  Process {
    id: bindsProc
    running: false
    command: ["hyprctl", "binds", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.hyprBinds = JSON.parse(String(text || "[]")) } catch (e) { root.hyprBinds = [] }
      }
    }
  }

  // ------------------------------------------------------------------ view

  // Header: click it to fold the section; Edit picks which agents show.
  Item {
    width: parent.width
    implicitHeight: Math.max(headerText.implicitHeight, editLink.implicitHeight)

    Text {
      id: chevron
      anchors.left: parent.left
      anchors.verticalCenter: headerText.verticalCenter
      textFormat: Text.PlainText
      text: root.collapsed ? "\u{f0142}" : "\u{f0140}"   // nf-md chevron right / down
      color: Qt.darker(root.foreground, 1.4)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    PanelSectionHeader {
      id: headerText
      anchors.left: chevron.right
      anchors.leftMargin: Style.space(4)
      text: root.collapsed && root.setCount > 0 ? "Shortcuts · " + root.setCount + " set" : "Shortcuts"
      foreground: root.foreground
      fontFamily: root.fontFamily
    }

    MouseArea {
      anchors.left: parent.left
      anchors.right: editLink.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggleCollapsed()
    }

    Text {
      id: editLink
      visible: !root.collapsed
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: headerText.verticalCenter
      textFormat: Text.PlainText
      text: root.editingList ? "Done"
        : root.hiddenCount > 0 ? "Edit · " + root.hiddenCount + " hidden" : "Edit"
      color: editHover.hovered || root.editingList ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: root.editingList
      HoverHandler { id: editHover; cursorShape: Qt.PointingHandCursor }
      MouseArea { anchors.fill: parent; onClicked: root.toggleEditList() }
    }
  }

  Text {
    visible: !root.collapsed && !root.editingList && root.shownRows.length === 0
    width: parent.width
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    text: "Every agent is hidden. Edit to show some again; their shortcuts still work."
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  Column {
    visible: !root.collapsed
    width: parent.width
    spacing: Style.space(2)

    Repeater {
      model: root.shownRows

      Item {
        id: line
        required property var modelData
        readonly property string agentId: String(modelData.id)
        readonly property string shortcut: String(modelData.shortcut || "")
        readonly property bool editing: root.editingAgentId === agentId
        readonly property bool isHidden: !!modelData.hidden
        width: parent.width
        implicitHeight: Style.space(32)

        HoverHandler { id: lineHover; cursorShape: Qt.PointingHandCursor }

        Rectangle {
          anchors.fill: parent
          radius: Style.cornerRadius
          color: root.alpha(root.foreground, line.editing ? 0.10 : lineHover.hovered ? 0.06 : 0)
        }

        // Opens or switches to the agent; the chip has its own click.
        MouseArea {
          anchors.fill: parent
          onClicked: root.editingList ? root.setHidden(line.agentId, !line.isHidden) : root.activate(line.agentId)
        }

        Item {
          id: mark
          opacity: line.isHidden ? 0.4 : 1
          width: Style.space(20)
          height: width
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter

          // The stock mark (its -light twin on a light surface) when the
          // assets carry one, as agents.sh reports; else the agent's glyph
          // from agents.json.
          readonly property string file: {
            var light = String(line.modelData.markLight || "")
            if (light !== "" && Util.luminance(root.surface) >= 0.5) return light
            return String(line.modelData.mark || "")
          }

          Image {
            id: markImage
            anchors.fill: parent
            sourceSize.width: width * 2
            sourceSize.height: height * 2
            fillMode: Image.PreserveAspectFit
            source: mark.file !== "" ? Qt.resolvedUrl("assets/" + mark.file) : ""
            visible: status === Image.Ready
          }

          Text {
            anchors.centerIn: parent
            visible: markImage.status !== Image.Ready
            textFormat: Text.PlainText
            text: String(line.modelData.icon || "")
            color: root.foreground
            font.family: String(line.modelData.iconFont || "") !== "" ? line.modelData.iconFont : root.fontFamily
            font.pixelSize: Style.font.icon
          }
        }

        Text {
          anchors.left: mark.right
          anchors.leftMargin: Style.space(10)
          anchors.right: root.editingList ? eye.left : chip.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: String(line.modelData.label || line.agentId)
          color: line.isHidden ? root.dim : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        // The agent's shortcut, or "Set key", dim until the line is hovered.
        Rectangle {
          id: chip
          visible: !root.editingList
          anchors.right: parent.right
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          width: chipText.implicitWidth + Style.space(14)
          height: chipText.implicitHeight + Style.space(6)
          radius: Style.cornerRadius
          color: root.alpha(root.foreground, chipHover.hovered ? 0.14 : 0.06)
          border.width: 1
          border.color: root.alpha(root.foreground, line.shortcut !== "" || line.editing ? 0.35 : 0.18)
          opacity: line.shortcut !== "" || lineHover.hovered || line.editing ? 1 : 0.55

          Text {
            id: chipText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: line.shortcut !== "" ? root.prettyCombo(line.shortcut) : "Set key"
            color: line.shortcut !== "" ? root.foreground : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: line.shortcut !== ""
          }

          HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
          MouseArea {
            anchors.fill: parent
            onClicked: line.editing ? root.endShortcutEdit() : root.startShortcutEdit(line.agentId)
          }
        }

        // In Edit, the eye shows or hides the agent here; the whole line
        // toggles it too. The shortcut stays either way.
        Text {
          id: eye
          visible: root.editingList
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: line.isHidden ? "\u{f0209}" : "\u{f0208}"   // nf-md eye-off / eye
          color: line.isHidden ? root.dim : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.icon
        }
      }
    }
  }

  // ---------- Recorder for one agent ----------
  Column {
    visible: root.recording && !root.collapsed
    width: parent.width
    topPadding: Style.space(4)
    spacing: Style.space(8)

    PanelSectionHeader {
      text: "Shortcut · " + root.agentLabel(root.editingAgentId)
      foreground: root.foreground
      fontFamily: root.fontFamily
    }

    Row {
      id: modRow
      width: parent.width
      spacing: Style.spacing.sm
      readonly property real cellWidth: (width - spacing * 3) / 4

      Repeater {
        model: [
          { name: "Super", prop: "modSuper" },
          { name: "Shift", prop: "modShift" },
          { name: "Ctrl", prop: "modCtrl" },
          { name: "Alt", prop: "modAlt" }
        ]

        Button {
          required property var modelData
          width: modRow.cellWidth
          text: modelData.name
          selected: root[modelData.prop]
          bordered: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          verticalPadding: Style.spacing.controlPaddingY
          onClicked: {
            root[modelData.prop] = !root[modelData.prop]
            recorder.forceActiveFocus()
          }
        }
      }
    }

    // Takes keys while the editor is open; click it to re-arm after using
    // the chips.
    BorderSurface {
      width: parent.width
      implicitHeight: recorderText.implicitHeight + Style.space(20)
      color: root.alpha(root.foreground, recorder.activeFocus ? 0.10 : 0.04)
      borderSpec: Border.flat(root.alpha(root.foreground, recorder.activeFocus ? 0.45 : 0.20), 1)
      radius: Style.cornerRadius

      Item {
        id: recorder
        anchors.fill: parent
        Keys.onPressed: function(event) {
          root.recordKey(event)
          event.accepted = true
        }
      }

      Text {
        id: recorderText
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: root.pendingCombo !== ""
          ? root.prettyCombo(root.pendingCombo)
          : (root.modSuper || root.modShift || root.modCtrl || root.modAlt)
            ? root.prettyCombo(root.comboString(root.modSuper, root.modShift, root.modCtrl, root.modAlt, "…"))
            : "Press a key…"
        color: root.pendingCombo !== "" ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: root.pendingCombo !== ""
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: recorder.forceActiveFocus()
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: root.shortcutError !== "" ? root.shortcutError
        : root.pendingProblem !== "" ? root.pendingProblem
        : root.pendingConflict !== "" ? "Replaces “" + root.pendingConflict + "”."
        : "Hold the modifiers and press a key, or toggle modifiers and press just the key. Enter saves, Esc cancels."
      color: root.shortcutError !== "" || root.pendingProblem !== "" ? root.urgent : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Row {
      id: actionRow
      width: parent.width
      spacing: Style.spacing.sm
      readonly property bool hasShortcut:
        !!root.editingAgentRow && String(root.editingAgentRow.shortcut || "") !== ""
      readonly property real cellWidth: (width - spacing * (hasShortcut ? 2 : 1)) / (hasShortcut ? 3 : 2)

      Button {
        width: actionRow.cellWidth
        text: root.shortcutBusy ? "Saving…" : "Save"
        selected: root.pendingCombo !== "" && root.pendingProblem === ""
        bordered: true
        foreground: root.pendingCombo !== "" && root.pendingProblem === "" ? root.foreground : root.dim
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: root.saveShortcut()
      }

      Button {
        visible: actionRow.hasShortcut
        width: actionRow.cellWidth
        text: "Remove"
        bordered: true
        foreground: root.foreground
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: root.clearShortcut()
      }

      Button {
        width: actionRow.cellWidth
        text: "Cancel"
        bordered: true
        foreground: root.foreground
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: root.endShortcutEdit()
      }
    }
  }
}
