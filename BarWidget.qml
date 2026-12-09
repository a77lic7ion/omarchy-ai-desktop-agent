import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// AI Desktop Agent — bar button and settings panel.
//
// The click opens a panel with the on/off and sound switches. The service is
// still the source of truth: the panel calls its methods (or the IPC fallback
// across a hot reload) rather than keeping a second copy of the state.
BarWidget {
  id: root
  moduleName: "ai.desktop-agent"

  property var shell: null
  property var service: null

  function findService() {
    var api = root.shell || (root.bar && root.bar.shell) || null
    if (api && typeof api.serviceFor === "function")
      return api.serviceFor(root.moduleName) || null
    return null
  }

  function refreshService() {
    var found = root.findService()
    if (found && found !== root.service) root.service = found
  }

  function invoke(method, args) {
    if (root.service && typeof root.service[method] === "function")
      return root.service[method].apply(root.service, args)
    var words = args.length ? " " + args.join(" ") : ""
    root.bar.run("omarchy-shell -q agent-pet " + method + words)
    Qt.callLater(root.refreshService)
    return null
  }

  function setEnabled(on) { root.invoke("setEnabled", [on ? "on" : "off"]) }
  function setSound(on) { root.invoke("setSound", [on ? "on" : "off"]) }
  function setAgent(name) { root.invoke("setAgent", [name]) }
  function setRandom(on) { root.invoke("setRandom", [on ? "on" : "off"]) }
  function setSoundEvent(key, value) { root.invoke("setSoundEvent", [key, value]) }
  function previewSound(key, value) { root.invoke("previewSound", [key, value]) }
  function openSoundsFolder() { root.invoke("openSoundsFolder", []) }
  function refreshSounds() { root.invoke("refreshSounds", []) }
  function dismiss() { root.invoke("dismiss", []) }
  function reload() { root.invoke("reload", []) }

  readonly property bool agentOn: root.service ? root.service.enabled : true
  readonly property bool soundOn: root.service ? root.service.sound : true

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }

  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
  }
  onBarChanged: injectPanel()
  onShellChanged: refreshService()
  Component.onCompleted: refreshService()

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: {
      root.refreshService()
      if (root.service && typeof root.service.setEnabled !== "function")
        root.service = null
    }
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    iconComponent: barIcon
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.caption
    active: root.agentOn
    fixedWidth: root.vertical ? -1 : Style.bar.iconSlot
    fixedHeight: root.vertical ? Style.bar.iconSlot : -1
    tooltipText: "AI Desktop Agent — click for settings"
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
    }
  }

  Component {
    id: barIcon

    Image {
      source: Qt.resolvedUrl("assets/bar-icon.svg")
      sourceSize.width: Math.round(Style.bar.iconCanvas * (Screen.devicePixelRatio || 1))
      sourceSize.height: Math.round(Style.bar.iconCanvas * (Screen.devicePixelRatio || 1))
      fillMode: Image.PreserveAspectFit
      smooth: true
    }
  }
}
