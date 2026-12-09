import QtQuick
import Quickshell
import Quickshell.Io

// AI Desktop Agent — service entry point.
//
// Owns the configuration, the event socket, the session table and the state
// machine. One transparent layer-shell window per screen is created from here.
//
// Events arrive as one JSON object per line on $XDG_RUNTIME_DIR/agent-pet/events.sock:
//   {"agent":"hermes","session":"abc","state":"working","detail":"Bash"}
// state is one of: working | waiting | done | error | idle
//   idle removes the session from the table.
Scope {
  id: root

  // Injected by the shell host when the property exists.
  property var shell: null
  property string omarchyPath: ""
  property var manifest: null

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/agent-pet"
  readonly property string socketPath: runtimeDir + "/events.sock"
  readonly property string userConfigPath: home + "/.config/agent-pet/config.json"
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, ""))

  // ---------------------------------------------------------------- config
  property var config: ({})
  property bool ready: false
  property string configError: ""
  property bool hidden: false
  // Master switch, exposed to the bar widget and `omarchy-shell agent-pet toggle`.
  // OFF = pet never shows and the bell never rings; ON = pet follows auto-hide
  // (idle hides, work shows). Reads from user config so "off" survives reloads.
  property bool enabled: config.enabled !== false
  // Set by the pet window while the user drags it (auto-hide stands down).
  property bool dragging: false

  readonly property real size: Number(config.size) || 560
  readonly property string layer: config.layer === "overlay" ? "overlay" : "top"
  readonly property real gravity: Number(config.gravity) || 1400
  readonly property real throwPower: Number(config.throwPower) || 1.0
  readonly property int sessionTtl: Number(config.sessionTtl) || 900
  // Silence from an agent that was working means it is probably gone (crashed,
  // closed, unreachable). Fall back to the resting pose rather than showing a
  // typing robot forever.
  readonly property int workingTtl: Number(config.workingTtl) || 90
  readonly property int doneHold: Number(config.doneHold) || 4
  // After a finish the pet stays on screen, waiting, for restTtl seconds
  // (default 900 = 15 min) instead of disappearing at once.
  readonly property int restTtl: Number(config.restTtl) || 900
  // Bell rings: one at once + repeats. bellRings = total rings; bellInterval
  // = seconds between repeats (default 300 = 5 min).
  readonly property int bellRings: Math.max(1, Number(config.bellRings) || 3)
  readonly property int bellInterval: Math.max(5, Number(config.bellInterval) || 300)
  property int bellRingsDone: 0
  // Last time we actually rang, so a burst of finish events (Hermes emits
  // several per turn end) rings once, not once per event.
  property double lastRingAt: 0
  // Same burst protection for the three new cues.
  property double lastStartAt: 0
  property double lastFailAt: 0
  property double lastWaitAt: 0
  // When enabled, hide the pet while no agent session is live; show it the
  // moment one starts. Set `"autoHide": false` in ~/.config/agent-pet/config.json
  // to keep the pet on screen at all times.
  readonly property bool autoHide: config.autoHide !== false
  // Bell sound: config `bellSound` overrides everything ("off" = silent).
  // Otherwise each agent has its own sound at assets/sounds/<agent>.wav;
  // the original bundled assets/bell.wav is the final fallback.
  readonly property string bellSoundPath: {
    var s = String(config.bellSound || "")
    if (s === "off") return root.pluginDir + "/assets/bell.wav"
    if (s !== "") return s.charAt(0) === "/" ? s : root.pluginDir + "/" + s
    return root.pluginDir + "/assets/sounds/" + root.agent + ".wav"
  }
  readonly property bool bellEnabled: String(config.bellSound || "") !== "off"
  // Master sound switch, saved in ~/.config/agent-pet/config.json. Set
  // "sound": false to silence the bell without hiding the robot.
  readonly property bool soundEnabled: config.sound !== false && root.bellEnabled
  // Public name used by the bar widget/panel (avoids pointing at soundEnabled).
  readonly property bool sound: root.soundEnabled
  readonly property real bellVolume: Math.max(0, Math.min(1, Number(config.bellVolume) || 0.9))

  // Per-pet sound overrides: config.agentSounds[agent][key] wins over the
  // global key. Without an entry the global cue is used, so random-agent
  // selection runs each pet's own defaults unless the user overrides them.
  readonly property var agentSounds: (config.agentSounds && typeof config.agentSounds === "object") ? config.agentSounds : {}

  function agentOverride(key) {
    var pets = config.agentSounds
    if (!pets || typeof pets !== "object") return null
    var pet = pets[root.agent]
    if (!pet || typeof pet !== "object") return null
    var value = pet[key]
    return value === undefined || value === null ? null : String(value)
  }

  function effectiveSoundRaw(key) {
    var override = root.agentOverride(key)
    return override !== null ? override : String(config[key] || "")
  }

  function effectiveSound(key, fallback) {
    return root.resolveSound(root.effectiveSoundRaw(key), fallback)
  }

  function agentSoundRaw(key) {
    return root.effectiveSoundRaw(key)
  }

  function agentSoundSource(key) {
    return root.agentOverride(key) !== null ? "pet" : "global"
  }

  // Event sounds: start of a job, a failure, and an agent waiting on the user.
  // "" or "off" = no sound; a relative path resolves against the plugin dir.
  readonly property string startSoundPath: root.effectiveSound("startSound", "")
  readonly property string failedSoundPath: root.effectiveSound("failedSound", "")
  readonly property string waitingSoundPath: root.effectiveSound("waitingSound", "")
  readonly property real eventVolume: Math.max(0, Math.min(1, Number(config.eventVolume) || 0.7))
  // User sound library: ~/.config/agent-pet/sounds. bin/sound-list refreshes
  // index.json; the panel lists it and offers Open Folder.
  readonly property string soundLibrary: root.home + "/.config/agent-pet/sounds"
  readonly property string soundIndexPath: root.soundLibrary + "/index.json"
  property var soundFiles: []
  // Completion cue: ""/"agent" = selected pet's bell, "off" = silent,
  // anything else = a sound file path. Per-pet overrides win.
  readonly property string completionSound: String(root.effectiveSoundRaw("completionSound"))
  readonly property string completionSoundPath: {
    var s = String(root.effectiveSoundRaw("completionSound"))
    if (s === "off") return ""
    if (s === "agent" || s === "") return root.bellSoundPath
    return s.charAt(0) === "/" ? s : root.pluginDir + "/" + s
  }

  function resolveSound(value, fallback) {
    var s = String(value || "")
    if (s === "off") return ""
    if (s === "") return fallback
    return s.charAt(0) === "/" ? s : root.pluginDir + "/" + s
  }
  // Selected pet design. Sprites live in assets/webp/<agent>/{waiting,working,done}.webp.
  readonly property var agents: ["agent-orc", "agent-ai-e", "agent-paperclip"]
  readonly property string agent: {
    var want = String(config.agent || "agent-orc")
    // Backwards compatibility with the old id for the robot design.
    if (want === "original-robot") want = "agent-ai-e"
    return root.agents.indexOf(want) >= 0 ? want : "agent-orc"
  }
  // Random-agent mode: pick a different pet for each fresh task.
  property bool randomAgent: false

  function pickRandomAgent() {
    var list = root.agents
    if (!list.length) return root.agent
    var i = Math.floor(Math.random() * list.length)
    return root.setAgent(list[i])
  }

  function setRandom(on) {
    var value = !!(on === true || on === "on" || on === "true" || on === "1")
    root.randomAgent = value
    root.writeConfigValue("randomAgent", value ? "true" : "false", true)
    if (value) root.pickRandomAgent()
    return value ? "random on" : "random off"
  }

  // Right-click dismissal. Stays down until a new busy event arrives.
  property bool dismissed: false
  function dismiss() {
    root.dismissed = true
    root.hidden = true
  }

  function playSound(path, volume) {
    if (!path || path === "off") return
    if (!root.ready || !root.enabled || !root.soundEnabled) return
    Quickshell.execDetached(["/usr/sbin/pw-play", "--volume", String(volume), path])
  }

  function playBell() {
    root.playSound(root.bellSoundPath, root.bellVolume)
  }

  function rebuildConfig() {
    if (!defaultsFile.loaded) return
    var merged = ({})
    try {
      var base = JSON.parse(defaultsFile.text())
      for (var k in base) merged[k] = base[k]
    } catch (e) {
      configError = String(e)
      console.warn("[agent-pet] built-in config is not valid JSON:", e)
    }
    if (userFile.loaded) {
      var text = userFile.text()
      if (text.trim() !== "") {
        try {
          var user = JSON.parse(text)
          for (var u in user) merged[u] = user[u]
        } catch (e2) {
          configError = String(e2)
          console.warn("[agent-pet] user config ignored:", e2)
        }
      }
    }
    config = merged
    root.randomAgent = config.randomAgent === true
    ready = true
    root.refreshSounds()
  }

  FileView {
    id: defaultsFile
    path: root.pluginDir + "/assets/config.json"
    blockLoading: true
    printErrors: false
    onLoaded: root.rebuildConfig()
  }

  FileView {
    id: userFile
    path: root.userConfigPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.rebuildConfig()
    onLoadFailed: root.rebuildConfig()
  }

  FileView {
    id: soundIndex
    path: root.soundIndexPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadSoundFiles()
    onFileChanged: root.loadSoundFiles()
    onLoadFailed: root.soundFiles = []
  }

  function loadSoundFiles() {
    if (!soundIndex.loaded) return
    try {
      var arr = JSON.parse(soundIndex.text())
      root.soundFiles = Array.isArray(arr) ? arr : []
    } catch (e) {
      root.soundFiles = []
    }
  }

  function refreshSounds() {
    Quickshell.execDetached([root.pluginDir + "/bin/sound-list", root.soundIndexPath])
    Qt.callLater(function () { if (soundIndex.reload) soundIndex.reload() }, 250)
  }

  function openSoundFolder() {
    root.refreshSounds()
    Quickshell.execDetached(["xdg-open", root.soundLibrary])
    return "opened " + root.soundLibrary
  }

  // Panel-side writers. Key allowlist keeps the panel from writing arbitrary
  // config keys; values are file paths or the special "agent"/"off" tokens.
  function setSoundEvent(key, value) {
    var k = String(key || "")
    if (["startSound", "waitingSound", "completionSound"].indexOf(k) < 0)
      return "unknown sound key"
    root.writeConfigValue(k, String(value || ""), false)
    return "saved " + k
  }

  function previewSound(key, value) {
    var k = String(key || "")
    var v = String(value || "")
    var path = ""
    if (k === "startSound" || k === "waitingSound") path = v
    else if (k === "completionSound") {
      if (v === "off") path = ""
      else if (v === "agent" || v === "") path = root.bellSoundPath
      else path = v.charAt(0) === "/" ? v : root.pluginDir + "/" + v
    }
    if (!path) return "silent"
    root.playSound(path, root.eventVolume)
    return "preview"
  }

  // Per-pet writers. These live under agentSounds.<agent> and override the
  // global cues for that pet, including when random-agent mode selects it.
  function setAgentSound(key, value) {
    var k = String(key || "")
    if (["startSound", "waitingSound", "failedSound", "completionSound"].indexOf(k) < 0)
      return "unknown sound key"
    var pet = String(root.agent || "")
    configWriter.command = ["python3", "-c",
      "import json,sys,os; p=sys.argv[1]; d=json.load(open(p)) if os.path.exists(p) else {}; a=d.setdefault('agentSounds',{}).setdefault(sys.argv[2],{}); a[sys.argv[3]]=sys.argv[4]; open(p,'w').write(json.dumps(d,indent=2)+'\\n')",
      root.userConfigPath, pet, k, String(value || "")]
    configWriter.running = true
    return "saved " + k + " for " + pet
  }

  function setAgentSounds(startSound, waitingSound, completionSound) {
    var pet = String(root.agent || "")
    configWriter.command = ["python3", "-c",
      "import json,sys,os; p=sys.argv[1]; d=json.load(open(p)) if os.path.exists(p) else {}; a=d.setdefault('agentSounds',{}).setdefault(sys.argv[2],{}); a['startSound']=sys.argv[3]; a['waitingSound']=sys.argv[4]; a['completionSound']=sys.argv[5]; open(p,'w').write(json.dumps(d,indent=2)+'\\n')",
      root.userConfigPath, pet, String(startSound || ""), String(waitingSound || ""), String(completionSound || "")]
    configWriter.running = true
    return "saved sounds for " + pet
  }

  function resetAgentSounds() {
    configWriter.command = ["python3", "-c",
      "import json,sys,os; p=sys.argv[1]; d=json.load(open(p)) if os.path.exists(p) else {}; a=d.get('agentSounds',{}); a.pop(sys.argv[2],None); open(p,'w').write(json.dumps(d,indent=2)+'\\n')",
      root.userConfigPath, String(root.agent || "")]
    configWriter.running = true
    return "global sounds restored for " + root.agent
  }

  function previewAgentSound(key, value) {
    var k = String(key || "")
    var v = String(value || "")
    var path = ""
    if (k === "startSound" || k === "waitingSound" || k === "failedSound") path = v
    else if (k === "completionSound") {
      if (v === "off") path = ""
      else if (v === "agent" || v === "") path = root.bellSoundPath
      else path = v.charAt(0) === "/" ? v : root.pluginDir + "/" + v
    }
    if (!path) return "silent"
    root.playSound(path, root.eventVolume)
    return "preview"
  }

  // ------------------------------------------------------------ session table
  // key = agent + ":" + session. Kept as a fresh object on every change so QML
  // bindings that read it re-evaluate.
  property var sessions: ({})
  property string petState: "waiting"
  property string petDetail: ""
  // Reported by the window so `agent-pet state` can show where the pet is.
  property var petInfo: ({})

  readonly property var rank: ({ waiting: 3, working: 2, done: 1 })

  function handleEvent(line) {
    var ev
    try {
      ev = JSON.parse(line)
    } catch (e) {
      console.warn("[agent-pet] bad event line:", line)
      return
    }
    if (!ev || typeof ev !== "object") return

    var agent = String(ev.agent || "agent")
    // Only the real coding events and the IPC test path drive the pet.
    if (agent !== "hermes" && agent !== "opencode" && agent !== "ipc") return
    var sid = String(ev.session || "default")
    var key = agent + ":" + sid
    var state = String(ev.state || "working")

    var next = ({})
    for (var k in sessions) next[k] = sessions[k]
    var prev = next[key] ? next[key].state : ""
    var now = Date.now()

    // "idle"/"end" (Hermes fires this on session end after a completed task)
    // means the work is over: keep the row, flip it to done so the rest
    // window and repeat bells apply. A session we never tracked does nothing.
    if (state === "idle" || state === "end") {
      if (next[key]) {
        next[key] = {
          agent: agent,
          session: sid,
          state: "done",
          detail: String(ev.detail || next[key].detail || ""),
          ts: Date.now()
        }
      }
    } else {
    // A fresh busy event means the user wants the robot back after a
    // right-click dismissal. In random mode, pick a new pet for this task.
    if (state === "working") {
      root.dismissed = false
      if (root.randomAgent && !(next[key] && next[key].state === "working"))
        root.pickRandomAgent()
    }
    next[key] = {
        agent: agent,
        session: sid,
        state: state,
        detail: String(ev.detail || ""),
        ts: Date.now()
      }
    }

    // New cues, each with burst protection: agents emit several events per
    // turn. `waiting` here means an actual permission/attention event, never
    // the resting pose that recompute() falls back to when nothing is live.
    var live = root.enabled && !root.dismissed && root.soundEnabled
    var failed = state === "error" || state === "failed" || state === "failure"

    if (live && state === "working" && prev !== "working"
        && now - root.lastStartAt > 3000) {
      root.lastStartAt = now
      root.playSound(root.startSoundPath, root.eventVolume)
    }
    if (live && state === "waiting" && prev !== "waiting"
        && now - root.lastWaitAt > 3000) {
      root.lastWaitAt = now
      root.playSound(root.waitingSoundPath, root.eventVolume)
    }
    if (live && failed && prev !== state && now - root.lastFailAt > 3000) {
      root.lastFailAt = now
      root.playSound(root.failedSoundPath, root.eventVolume)
    }

    // A finished turn (but not a failure — that has its own sound) rings the
    // bell: once now, then again every bellInterval until bellRings total have
    // rung. Hermes emits several finish events per turn end, so absorb a burst.
    if (root.enabled && root.soundEnabled
        && (state === "done" || state === "end" || state === "idle")
        && now - root.lastFailAt > 3000) {
      if (now - root.lastRingAt > 3000) {
        root.bellRingsDone = 1
        var cs = String(root.config.completionSound || "")
        if (cs === "off") {
          // Deliberately silent completion: advance the ring sequence anyway.
        } else if (cs === "agent" || cs === "") {
          root.playBell()
        } else {
          root.playSound(root.completionSoundPath, root.eventVolume)
        }
        root.lastRingAt = now
        bellTimer.stop()
        bellTimer.start()
      }
    }

    sessions = next
    recompute()
  }

  // Highest priority wins; ties go to the most recent event. A finished turn
  // holds the done pose for doneHold, then keeps the pet visible and waiting
  // for restTtl (so he stays after a completed task), and only then hides.
  function recompute() {
    var now = Date.now()
    var best = null
    var finished = false
    var resting = false

    for (var k in sessions) {
      var s = sessions[k]
      var age = now - s.ts
      if (age > sessionTtl * 1000) continue
      var state = s.state === "error" ? "done" : s.state
      if (state === "done") {
        if (age <= doneHold * 1000) finished = true
        if (age <= restTtl * 1000) resting = true
        continue
      }
      if (state === "working" && age > workingTtl * 1000) continue
      var r = rank[state] || 0
      if (r === 0) continue
      if (!best || r > best.r || (r === best.r && s.ts >= best.ts)) {
        best = { r: r, ts: s.ts, state: state, detail: s.detail }
      }
    }

    var state = "waiting"
    if (finished) state = "done"
    else if (best) state = best.state
    var detail = best ? best.detail : ""
    if (state !== petState) petState = state
    if (detail !== petDetail) petDetail = detail

    // ------------------------------------------------------------ visibility
    // Show while a turn is working or waiting on the user, while the done pose
    // is held, and through the rest window afterwards (waiting pose). With
    // autoHide off the pet stays on screen even when nothing is live.
    var busy = best !== null && (best.state === "working" || best.state === "waiting")
    var show = !root.autoHide || busy || resting
    if (!root.enabled || root.dismissed || !show) {
      root.hidden = true
    } else {
      root.hidden = false
    }
  }

  // Repeats the bell every bellInterval up to bellRings total rings.
  Timer {
    id: bellTimer
    interval: root.bellInterval * 1000
    repeat: false
    onTriggered: {
      if (root.bellRingsDone < root.bellRings) {
        root.bellRingsDone += 1
        root.playBell()
        bellTimer.start()
      }
    }
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.ready
    onTriggered: root.recompute()
  }

  Process {
    id: configWriter
    command: []
    running: false
  }

  // ---------------------------------------------------------------- socket
  // The directory has to exist (0700) before the server starts listening.
  Process {
    id: mkRuntime
    command: ["mkdir", "-p", "-m", "700", root.runtimeDir]
    Component.onCompleted: running = true
    onExited: function(code) {
      if (code !== 0) console.warn("[agent-pet] could not create " + root.runtimeDir)
      eventServer.active = true
    }
  }

  SocketServer {
    id: eventServer
    path: root.socketPath
    handler: Socket {
      parser: SplitParser {
        onRead: line => root.handleEvent(line)
      }
    }
  }

  // ---------------------------------------------------------------- IPC
  // omarchy-shell agent-pet state | play <waiting|working|done> | toggle | send <json>
  // Functions the service exposes directly (used by the bar widget too):
  function toggle() {
    root.enabled = !root.enabled
    root.writeConfig("enabled", root.enabled)
    root.recompute()
    return root.enabled ? "enabled" : "disabled"
  }

  function setEnabled(on) {
    root.enabled = !!(on === true || on === "on" || on === "true" || on === "1")
    root.writeConfig("enabled", root.enabled)
    root.recompute()
    return root.enabled ? "enabled" : "disabled"
  }

  function setSound(on) {
    var value = !!(on === true || on === "on" || on === "true" || on === "1")
    // Keep the user's own bellSound path/volume; only the master switch changes.
    var path = root.userConfigPath
    configWriter.command = ["python3", "-c",
      "import json,sys,os; p=sys.argv[1]; d=json.load(open(p)) if os.path.exists(p) else {}; d['sound']=(sys.argv[2]=='true'); open(p,'w').write(json.dumps(d,indent=2)+'\\n')",
      path, value ? "true" : "false"]
    configWriter.running = true
    return value ? "sound on" : "sound off"
  }

  function writeConfig(key, value) {
    root.writeConfigValue(key, value ? "true" : "false", true)
  }

  // Generic writer: strings (agent name) need JSON quoting, booleans don't.
  function writeConfigValue(key, value, isBool) {
    configWriter.command = ["python3", "-c",
      "import json,sys,os; p=sys.argv[1]; d=json.load(open(p)) if os.path.exists(p) else {}; "
      + "v=(sys.argv[3]=='true') if sys.argv[4]=='bool' else sys.argv[3]; "
      + "d[sys.argv[2]]=v; open(p,'w').write(json.dumps(d,indent=2)+'\\n')",
      root.userConfigPath, key, String(value), isBool ? "bool" : "string"]
    configWriter.running = true
  }

  function setAgent(name) {
    var want = String(name || "")
    if (root.agents.indexOf(want) < 0) return root.agent
    config = Object.assign({}, config, { agent: want })
    root.writeConfigValue("agent", want, false)
    return root.agent
  }

  IpcHandler {
    target: "agent-pet"

    function state(): string {
      return JSON.stringify({
        ready: root.ready,
        enabled: root.enabled,
        agent: root.agent,
        agents: root.agents,
        randomAgent: root.randomAgent,
        startSoundRaw: root.config.startSound || "",
        waitingSoundRaw: root.config.waitingSound || "",
        completionSound: root.completionSound,
        agentSounds: root.config.agentSounds || {},
        effectiveStartSound: root.startSoundPath,
        effectiveWaitingSound: root.waitingSoundPath,
        effectiveCompletionSound: root.completionSoundPath,
        soundFiles: root.soundFiles,
        bellSound: root.bellSoundPath,
        startSound: root.startSoundPath,
        failedSound: root.failedSoundPath,
        waitingSound: root.waitingSoundPath,
        eventVolume: root.eventVolume,
        sound: root.soundEnabled,
        dismissed: root.dismissed,
        dragging: root.dragging,
        hidden: root.hidden,
        autoHide: root.autoHide,
        configError: root.configError,
        petState: root.petState,
        detail: root.petDetail,
        pet: root.petInfo,
        socket: root.socketPath,
        sessions: root.sessions
      })
    }

    function play(name: string): string {
      root.handleEvent(JSON.stringify({ agent: "ipc", session: "play", state: name }))
      return root.petState
    }

    function send(json: string): string {
      root.handleEvent(json)
      return root.petState
    }

    function toggle(): string {
      return root.toggle()
    }

    function setEnabled(on: string): string {
      return root.setEnabled(on)
    }

    function setSound(on: string): string {
      return root.setSound(on)
    }

    function setAgent(name: string): string {
      return root.setAgent(name)
    }

    function setRandom(on: string): string {
      return root.setRandom(on)
    }

    function setSoundEvent(key: string, value: string): string {
      return root.setSoundEvent(key, value)
    }

    function setAgentSound(key: string, value: string): string {
      return root.setAgentSound(key, value)
    }

    function setAgentSounds(startSound: string, waitingSound: string, completionSound: string): string {
      return root.setAgentSounds(startSound, waitingSound, completionSound)
    }

    function resetAgentSounds(): string {
      return root.resetAgentSounds()
    }

    function previewAgentSound(key: string, value: string): string {
      return root.previewAgentSound(key, value)
    }

    function previewSound(key: string, value: string): string {
      return root.previewSound(key, value)
    }

    function openSoundsFolder(): string {
      return root.openSoundFolder()
    }

    function refreshSounds(): string {
      root.refreshSounds()
      return "refreshed"
    }

    function dismiss(): string {
      root.dismiss()
      return "hidden"
    }

    function reload(): string {
      root.rebuildConfig()
      return "ok"
    }
  }

  // ---------------------------------------------------------------- windows
  function screenName() {
    var screens = Quickshell.screens
    var want = String(config.screen || "")
    if (want) {
      for (var i = 0; i < screens.length; i++) {
        if (screens[i].name === want) return want
      }
    }
    return screens.length ? screens[0].name : ""
  }

  Variants {
    model: root.ready ? Quickshell.screens.filter(s => s.name === root.screenName()) : []

    PetWindow {
      required property var modelData
      screen: modelData
      service: root
    }
  }
}
