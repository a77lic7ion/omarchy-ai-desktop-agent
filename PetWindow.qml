import QtQuick
import Quickshell
import Quickshell.Wayland

// One fullscreen transparent layer-shell window per screen. Input is masked to
// the pet's body, so clicks everywhere else fall through to the desktop.
PanelWindow {
  id: win

  property var service

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  color: "transparent"
  // Normal + exclusiveZone 0: the window covers the usable area, so its bottom
  // edge is the floor the pet stands on, not underneath the bar.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0
  WlrLayershell.namespace: "agent-pet"
  WlrLayershell.layer: win.service.layer === "overlay" ? WlrLayer.Overlay : WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  visible: !win.service.hidden

  Item {
    id: area
    anchors.fill: parent
  }

  Pet {
    id: pet
    service: win.service
    areaW: area.width
    areaH: area.height
    onXChanged: { win.syncGeometry(); win.refreshInputRegion() }
    onYChanged: { win.syncGeometry(); win.refreshInputRegion() }
    Component.onCompleted: win.syncGeometry()
  }

  function syncGeometry() {
    if (!win.service) return
    var r = pet.bodyRect()
    win.service.petInfo = {
      x: Math.round(pet.x),
      y: Math.round(pet.y),
      bodyX: Math.round(r.x),
      bodyY: Math.round(r.y),
      bodyW: Math.round(r.w),
      bodyH: Math.round(r.h)
    }
  }

  // Quickshell documents that a Region sometimes needs an explicit changed()
  // when its geometry moves. Write the numbers imperatively rather than
  // binding them, so no cached binding can keep the old input rectangle.
  Region {
    id: inputRegion
  }

  function refreshInputRegion() {
    // Pad the click mask while dragging so a fast drag can't slip the pointer
    // outside the region and drop the implicit grab (which loses the release).
    var pad = win.service && win.service.dragging ? 48 : 0
    inputRegion.x = Math.round(pet.bodyX) - pad
    inputRegion.y = Math.round(pet.bodyY) - pad
    inputRegion.width = Math.round(pet.bodyW) + pad * 2
    inputRegion.height = Math.round(pet.bodyH) + pad * 2
    inputRegion.changed()
  }

  Component.onCompleted: win.refreshInputRegion()

  Timer {
    interval: 250
    running: true
    repeat: true
    onTriggered: if (win.visible) win.refreshInputRegion()
  }

  mask: win.service && !win.service.hidden ? inputRegion : null
  onVisibleChanged: {
    if (win.visible) {
      win.syncGeometry()
      win.refreshInputRegion()
    }
  }
}
