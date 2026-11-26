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

  readonly property string statusText: {
    if (!root.svc) return "Service starting…"
    if (!root.svc.enabled) return "Off — robot hidden"
    if (root.svc.dismissed) return "Dismissed — waiting for the next task"
    if (root.svc.petState === "working") return "Working now"
    return "Idle — appears when an agent is working"
  }

  function open() {
    controller.show()
    Qt.callLater(function () { catcher.forceActiveFocus() })
  }
  function close() { controller.hide() }
  function toggle() { root.opened ? root.close() : root.open() }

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
    // Five agent rows + toggles need more room than the old 420 cap; the
    // panel still respects the screen's availableCardHeight.
    contentHeight: popout.fittedContentHeight(body.implicitHeight, Style.space(720))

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

        Column {
          width: parent.width
          spacing: 2

          Repeater {
            model: root.svc ? root.svc.agents : []
            delegate: Button {
              width: parent.width
              text: modelData === "nox-lantern" ? "Nox Lantern"
                  : modelData === "kettlebot" ? "Kettlebot"
                  : modelData === "orbital-finch" ? "Orbital Finch"
                  : modelData === "prism-pebble" ? "Prism Pebble"
                  : modelData === "original-robot" ? "Original Robot" : modelData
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

        Text {
          width: parent.width
          text: "Settings are saved in ~/.config/agent-pet/config.json. "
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
