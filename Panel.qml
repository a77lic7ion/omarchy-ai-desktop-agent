import QtQuick
import qs.Commons
import qs.Ui

// Settings panel for the AI Desktop Agent. Everything here calls the service;
// ~/.config/agent-pet/config.json is the persistent store.
Panel {
  id: root
  moduleName: "ai.desktop-agent"
  manageIpc: false

  // Typed Item: KeyboardPanel's mapToItem() rejects a JS-wrapped item.
  property Item anchorItem: null
  property var hostWidget: null

  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color secondary: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.82)
  readonly property var svc: root.hostWidget ? root.hostWidget.service : null

  property string pendingStart: ""
  property string pendingWait: ""
  property string pendingComplete: ""
  property string soundStatus: ""

  readonly property var startOptions: root.svc
    ? [{ value: "", label: "None (silent)" }].concat(root.svc.soundFiles)
    : [{ value: "", label: "None (silent)" }]
  readonly property var waitOptions: root.svc
    ? [{ value: "", label: "None (silent)" }].concat(root.svc.soundFiles)
    : [{ value: "", label: "None (silent)" }]
  readonly property var completeOptions: root.svc
    ? [{ value: "agent", label: "Agent bell (current)" }, { value: "off", label: "Silent" }].concat(root.svc.soundFiles)
    : [{ value: "agent", label: "Agent bell (current)" }, { value: "off", label: "Silent" }]

  readonly property string statusText: {
    if (!root.svc) return "Service starting…"
    if (!root.svc.enabled) return "Off — robot hidden"
    if (root.svc.dismissed) return "Dismissed — waiting for the next task"
    if (root.svc.petState === "working") return "Working now"
    return "Idle — appears when an agent is working"
  }

  function open() {
    root.refreshSounds()
    root.syncPending()
    controller.show()
    Qt.callLater(function () { catcher.forceActiveFocus() })
  }
  function close() { controller.hide() }
  function toggle() { root.opened ? root.close() : root.open() }

  function syncPending() {
    if (!root.svc) return
    root.pendingStart = root.svc.startSoundRaw || ""
    root.pendingWait = root.svc.waitingSoundRaw || ""
    root.pendingComplete = root.svc.completionSound === "" ? "agent" : root.svc.completionSound
    root.soundStatus = ""
  }

  function refreshSounds() {
    if (!root.hostWidget) return
    root.hostWidget.refreshSounds()
    root.syncPending()
  }

  function openSoundsFolder() {
    if (!root.hostWidget) return
    root.hostWidget.openSoundsFolder()
    root.soundStatus = "Opened the sound folder"
  }

  function saveSound(key) {
    if (!root.hostWidget) return
    var value = key === "startSound" ? root.pendingStart
              : key === "waitingSound" ? root.pendingWait
              : root.pendingComplete
    root.soundStatus = root.hostWidget.setSoundEvent(key, value)
  }

  // Write every pending sound choice in one pass, then re-read the config so
  // the service applies it immediately and it survives the next boot.
  function saveConfig() {
    if (!root.hostWidget) return
    root.hostWidget.setSoundEvent("startSound", root.pendingStart)
    root.hostWidget.setSoundEvent("waitingSound", root.pendingWait)
    root.hostWidget.setSoundEvent("completionSound", root.pendingComplete)
    root.hostWidget.reload()
    root.soundStatus = "Config saved to ~/.config/agent-pet/config.json"
  }

  function previewSound(key) {
    if (!root.hostWidget) return
    var value = key === "startSound" ? root.pendingStart
              : key === "waitingSound" ? root.pendingWait
              : root.pendingComplete
    root.hostWidget.previewSound(key, value)
  }

  function setAgent(on) { if (root.hostWidget) root.hostWidget.setAgent(on) }
  function setRandom(on) { if (root.hostWidget) root.hostWidget.setRandom(on) }
  function setSound(on) { if (root.hostWidget) root.hostWidget.setSound(on) }
  function dismiss() { if (root.hostWidget) root.hostWidget.dismiss() }
  function reload() { if (root.hostWidget) root.hostWidget.reload() }

  KeyboardPanel {
    id: popout
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: catcher
    contentWidth: popout.fittedContentWidth(Style.space(360))
    // Content is capped high; KeyboardPanel also respects the screen's
    // availableCardHeight. The panel must never cut off the Save button.
    contentHeight: popout.fittedContentHeight(body.implicitHeight, Style.space(1100))

    PanelKeyCatcher {
      id: catcher
      anchors.fill: parent
      onCloseRequested: root.close()

      Column {
        id: body
        width: parent.width
        spacing: Style.spacing.panelGap

        Text {
          width: parent.width
          text: "AI Desktop Agent"
          color: Color.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          width: parent.width
          text: root.statusText
          color: root.secondary
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        PanelSeparator { foreground: Color.foreground }

        Toggle {
          width: parent.width
          label: "Agent"
          description: "Show the robot while Hermes or OpenCode is busy"
          checked: root.svc ? root.svc.enabled : true
          foreground: Color.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: root.setAgent(!checked)
        }

        Toggle {
          width: parent.width
          label: "Sound"
          description: "Ring the bell when a task finishes"
          checked: root.svc ? root.svc.sound : true
          foreground: Color.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: root.setSound(!checked)
        }

        Text {
          width: parent.width
          text: "Sounds"
          color: Color.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Text {
          width: parent.width
          text: "Choose, preview and save each cue."
          color: root.secondary
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        Column {
          width: parent.width
          spacing: 6

          Column {
            width: parent.width
            spacing: 3

            Row {
              width: parent.width
              spacing: 6

              Text {
                width: parent.width - 104
                text: "Starting work"
                color: Color.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Row {
                spacing: 4
                Button {
                  text: "Play"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.previewSound("startSound")
                }
                Button {
                  text: "Save"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.saveSound("startSound")
                }
              }
            }

            Dropdown {
              width: parent.width
              label: ""
              value: root.pendingStart
              options: root.startOptions
              fontFamily: root.fontFamily
              onChanged: function (v) { root.pendingStart = v }
            }
          }

          Column {
            width: parent.width
            spacing: 3

            Row {
              width: parent.width
              spacing: 6

              Text {
                width: parent.width - 104
                text: "Waiting for you"
                color: Color.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Row {
                spacing: 4
                Button {
                  text: "Play"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.previewSound("waitingSound")
                }
                Button {
                  text: "Save"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.saveSound("waitingSound")
                }
              }
            }

            Dropdown {
              width: parent.width
              label: ""
              value: root.pendingWait
              options: root.waitOptions
              fontFamily: root.fontFamily
              onChanged: function (v) { root.pendingWait = v }
            }
          }

          Column {
            width: parent.width
            spacing: 3

            Row {
              width: parent.width
              spacing: 6

              Text {
                width: parent.width - 104
                text: "Work complete"
                color: Color.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
              }

              Row {
                spacing: 4
                Button {
                  text: "Play"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.previewSound("completionSound")
                }
                Button {
                  text: "Save"
                  fontSize: Style.font.caption
                  fontFamily: root.fontFamily
                  onClicked: root.saveSound("completionSound")
                }
              }
            }

            Dropdown {
              width: parent.width
              label: ""
              value: root.pendingComplete
              options: root.completeOptions
              fontFamily: root.fontFamily
              onChanged: function (v) { root.pendingComplete = v }
            }
          }
        }

        Button {
          width: parent.width
          text: "Open Folder"
          tooltipText: "Open ~/.config/agent-pet/sounds"
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          onClicked: root.openSoundsFolder()
        }

        Text {
          width: parent.width
          text: root.soundStatus
          color: root.secondary
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          visible: root.soundStatus !== ""
        }

        PanelSeparator { foreground: Color.foreground }

        Text {
          width: parent.width
          text: "Switch agent"
          color: Color.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Toggle {
          width: parent.width
          label: "Random agent"
          description: "Pick a different pet for each new task"
          checked: root.svc ? root.svc.randomAgent : false
          foreground: Color.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: root.setRandom(!checked)
        }

        Flow {
          width: parent.width
          spacing: 4

          Repeater {
            model: root.svc ? root.svc.agents : []
            delegate: Button {
              width: (parent.width - 4) / 2
              text: modelData === "agent-orc" ? "Agent Orc"
                  : modelData === "agent-ai-e" ? "Agent AI-E" : modelData
              selected: root.svc && root.svc.agent === modelData
              leftAlign: true
              foreground: Color.foreground
              accent: Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onClicked: root.setAgent(modelData)
            }
          }
        }

        PanelSeparator { foreground: Color.foreground }

        Row {
          width: parent.width
          spacing: Style.spacing.rowGap

          Button {
            text: "Go away"
            foreground: Color.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            tooltipText: "Hide the robot until the next task"
            onClicked: root.dismiss()
          }

          Button {
            text: "Reload config"
            foreground: Color.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            tooltipText: "Re-read ~/.config/agent-pet/config.json"
            onClicked: root.reload()
          }
        }

        Button {
          width: parent.width
          text: "Save Config"
          tooltipText: "Write pending sound choices to ~/.config/agent-pet/config.json"
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          accent: Color.accent
          onClicked: root.saveConfig()
        }

        Text {
          width: parent.width
          text: "Use Save Config for pending sound picks. Settings are saved in "
            + "~/.config/agent-pet/config.json and restored on boot. "
            + "Right-click the robot to dismiss it; drag it anywhere."
          color: root.secondary
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
