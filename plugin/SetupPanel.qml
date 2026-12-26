import QtQuick
import QtQuick.Layouts
import QtCore as Core
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

Item {
  id: root

  property var shell: null
  property bool opened: false
  property bool startSetupOnLoad: false
  property string statusKey: ""
  property string errorText: ""
  property string pendingSort: ""
  property string pendingAutosave: ""
  property bool pendingOnboarding: false
  property string pendingTrace: ""
  property string activeTrace: ""
  property var document: null
  property bool profileSyncEnabled: false
  property bool profileSyncLoaded: false
  property string profileSyncStatus: ""
  property string profileSyncAction: ""
  property bool settingDefaultHandler: false
  property var pendingRule: null
  property string pendingUrl: ""
  property string operation: ""
  readonly property string installer: decodeURIComponent(String(Qt.resolvedUrl("../install.sh")).replace(/^file:\/\//, ""))
  readonly property string bridgeInstaller: decodeURIComponent(String(Qt.resolvedUrl("../extension/install-bridge.sh")).replace(/^file:\/\//, ""))
  readonly property string chromePolicy: decodeURIComponent(String(Qt.resolvedUrl("../extension/chrome-policy.sh")).replace(/^file:\/\//, ""))
  // chrome-policy.sh status: 0 current, 3 not enabled, 4 out of date; 9 means no Chrome.
  property int chromeState: 9
  property bool chromeWaiting: false
  readonly property string backend: decodeURIComponent(String(Qt.resolvedUrl("../bin/browser-picker-editor-data")).replace(/^file:\/\//, ""))
  readonly property string picker: decodeURIComponent(String(Qt.resolvedUrl("../bin/browser-picker")).replace(/^file:\/\//, ""))

  function open(payloadJson) {
    let repair = false
    let duplicateRequest = false
    startSetupOnLoad = false
    try {
      const request = JSON.parse(payloadJson || "{}")
      repair = request?.extensionRepair === true
      startSetupOnLoad = request?.setup === true
      if (request && typeof request.pattern === "string" && typeof request.url === "string"
          && /^(https?:\/\/|mailto:)/.test(request.url)) {
        if (pendingRule || pendingUrl)
          duplicateRequest = true
        else
          pendingRule = request
      }
    } catch (_) {}
    opened = true
    editor.activeTab = "rules"
    updateProfileShortcuts("status")
    refreshChrome()
    if (!editor.dirty && !dataWorker.running)
      readOrSave("load")
    else if (document && !dataWorker.running)
      applyPendingRule()
    if (duplicateRequest)
      statusKey = "pendingLink"
    Qt.callLater(syncWindowVisibility)
    if (repair) Qt.callLater(() => { if (root.opened) editor.reviewExtensions() })
  }

  function close() {
    opened = false
    startSetupOnLoad = false
    window.visible = false
  }

  function syncWindowVisibility() {
    window.visible = opened
  }

  function install(refreshOnly) {
    if (setup.running)
      return
    settingDefaultHandler = !refreshOnly
    statusKey = "working"
    errorText = ""
    setup.command = refreshOnly ? [installer, "--no-bridge", "--refresh"] : [installer, "--no-bridge"]
    setup.running = true
  }

  Timer { id: profileRefresh; interval: 6000; onTriggered: root.refreshChrome() }
  property string repairFeedback: ""
  property bool checkingProfiles: false

  BridgeCheck {
    id: health
    onReportChanged: {
      if (!root.checkingProfiles) return
      root.checkingProfiles = false
      root.repairFeedback = failed ? "Profile check failed."
        : "Checked at " + Qt.formatTime(new Date(), "hh:mm:ss") + " · "
          + (count === 0 ? "all checked browsers look ready." : count + " " + (count === 1 ? "issue" : "issues") + " remaining.")
    }
  }

  function refreshChrome() {
    if (!health.running)
      health.running = true
    if (!chromeStatusWorker.running)
      chromeStatusWorker.running = true
  }

  function shellQuote(text) {
    return "'" + text.replace(/'/g, "'\\''") + "'"
  }

  // The policy is root-owned, so sudo needs a terminal for its password. The
  // bridge installer runs first so the native host admits Chrome's extension ID.
  function enableChrome() {
    repairFeedback = "Finish Chrome setup in the Omarchy terminal, then restart Chrome and recheck."
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation",
      shellQuote(bridgeInstaller) + " && " + shellQuote(chromePolicy) + " enable"])
    // A reinstall starts from a current policy, so the terminal reports its result.
    if (chromeState === 0)
      return
    chromeWaiting = true
    chromeTimer.checks = 0
    chromeTimer.restart()
  }

  function applyPendingRule() {
    if (!pendingRule)
      return
    pendingUrl = pendingRule.url
    editor.beginRule(pendingRule.pattern, pendingRule.label || "")
    pendingRule = null
  }

  function readOrSave(action, payload) {
    if (dataWorker.running)
      return
    operation = action
    statusKey = action === "save" ? "" : "working"
    errorText = ""
    dataWorker.command = payload ? [backend, action, JSON.stringify(payload)] : [backend, action]
    dataWorker.running = true
  }

  function updateProfileShortcuts(action) {
    if (profileSyncWorker.running)
      return
    profileSyncAction = action
    if (action === "sync")
      profileSyncStatus = ""
    profileSyncWorker.command = [backend, "profile-shortcuts", action]
    profileSyncWorker.running = true
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Core.Settings {
    id: setupHistory
    location: Core.StandardPaths.writableLocation(Core.StandardPaths.ConfigLocation)
      + "/browser-picker/recommended-setup.ini"
    category: "BrowserPickerRecommendedSetup"
    property string profileShortcuts: ""
    property string defaultHandler: ""
    property string bridge: ""
    property bool profileShortcutsFailed: false
    property bool defaultHandlerFailed: false
    property bool bridgeFailed: false
  }

  function reportProfileShortcuts(message, failed = false) {
    profileSyncStatus = message
    if (profileSyncAction === "sync") {
      setupHistory.profileShortcuts = message
      setupHistory.profileShortcutsFailed = failed
    }
  }

  Process {
    id: profileSyncWorker
    stdout: StdioCollector { id: profileSyncOutput }
    stderr: StdioCollector { id: profileSyncErrors }
    onExited: function(code, status) {
      if (code !== 0 || status !== 0) {
        root.reportProfileShortcuts(profileSyncErrors.text.trim()
          ? strings.t("profileSyncFailed") + "\n" + profileSyncErrors.text.trim()
          : strings.t("profileSyncFailed"), true)
        return
      }
      try {
        const result = JSON.parse(profileSyncOutput.text)
        root.profileSyncEnabled = result.enabled
        root.profileSyncLoaded = true
        if (root.profileSyncAction === "sync") {
          if (result.added === 0)
            root.reportProfileShortcuts(strings.t("profileSyncNone"))
          else if (result.added === 1)
            root.reportProfileShortcuts(strings.t("profileSyncOne"))
          else
            root.reportProfileShortcuts(strings.t("profileSyncAdded").arg(result.added))
        }
      } catch (_) {
        root.reportProfileShortcuts(strings.t("profileSyncFailed"), true)
      }
    }
  }

  Process {
    id: setup
    stderr: StdioCollector { id: errors }
    onExited: function(exitCode, exitStatus) {
      root.statusKey = exitCode === 0 && exitStatus === 0 ? "success" : "failure"
      root.errorText = errors.text.trim()
      if (root.settingDefaultHandler)
        setupHistory.defaultHandler = root.statusKey === "success"
          ? strings.t("defaultHandlerSet")
          : strings.t("defaultHandlerFailed") + (root.errorText ? "\n" + root.errorText : "")
      if (root.settingDefaultHandler)
        setupHistory.defaultHandlerFailed = root.statusKey !== "success"
      root.settingDefaultHandler = false
    }
  }

  Process {
    id: bridgeWorker
    command: [root.bridgeInstaller]
    stderr: StdioCollector { id: bridgeErrors }
    onExited: function(code, status) {
      setupHistory.bridge = code === 0 && status === 0
        ? "Fully quit browsers and web apps, then reopen Ardia from the application menu."
        : "Bridge installation failed." + (bridgeErrors.text.trim() ? "\n" + bridgeErrors.text.trim() : "")
      setupHistory.bridgeFailed = code !== 0 || status !== 0
      root.repairFeedback = setupHistory.bridge
      root.refreshChrome()
    }
  }

  Process {
    id: chromeStatusWorker
    command: ["bash", "-c",
      "command -v google-chrome-stable >/dev/null || command -v google-chrome >/dev/null || exit 9; exec \"$1\" status",
      "bash", root.chromePolicy]
    onExited: function(code, status) {
      root.chromeState = status === 0 ? code : 9
      if (root.chromeState === 0)
        root.chromeWaiting = false
    }
  }

  // The terminal runs on its own, so check until Chrome's policy is current,
  // for up to five minutes.
  Timer {
    id: chromeTimer
    property int checks: 0
    interval: 3000
    repeat: true
    onTriggered: {
      if (!root.chromeWaiting || ++checks > 100) {
        root.chromeWaiting = false
        stop()
      } else {
        root.refreshChrome()
      }
    }
  }

  function writePreference() {
    if (preferenceWorker.running || (pendingSort === "" && pendingAutosave === "" && !pendingOnboarding))
      return
    if (pendingAutosave !== "") {
      preferenceWorker.command = [backend, "autosave", pendingAutosave]
      pendingAutosave = ""
    } else if (pendingSort !== "") {
      preferenceWorker.command = [backend, "sort", pendingSort]
      pendingSort = ""
    } else {
      preferenceWorker.command = [backend, "onboarding"]
      pendingOnboarding = false
    }
    preferenceWorker.running = true
  }

  Process {
    id: preferenceWorker
    onExited: function(code, status) {
      if (code !== 0 || status !== 0)
        root.statusKey = "preferenceSaveFailed"
      Qt.callLater(root.writePreference)
    }
  }

  function writeTrace() {
    if (traceWorker.running || pendingTrace === "")
      return
    activeTrace = pendingTrace
    pendingTrace = ""
    traceWorker.command = [backend, "trace"]
    traceWorker.running = true
  }

  Process {
    id: traceWorker
    stdinEnabled: true
    onStarted: write(root.activeTrace + "\n")
    stdout: StdioCollector { id: traceOutput }
    stderr: StdioCollector { id: traceErrors }
    onExited: function(code, status) {
      let result = null
      let error = ""
      if (code === 0 && status === 0) {
        try { result = JSON.parse(traceOutput.text) }
        catch (_) { error = strings.t("invalidData") }
      } else {
        error = traceErrors.text.trim() || strings.t("failure")
      }
      editor.acceptTrace(root.activeTrace, result, error)
      Qt.callLater(root.writeTrace)
    }
  }

  Process {
    id: dataWorker
    stdout: StdioCollector { id: dataOutput }
    stderr: StdioCollector { id: dataErrors }
    onExited: function(code, status) {
      if (code !== 0 || status !== 0) {
        root.statusKey = "failure"
        root.errorText = dataErrors.text.trim()
        return
      }
      try {
        root.document = JSON.parse(dataOutput.text)
      } catch (_) {
        root.statusKey = "invalidData"
        return
      }
      root.statusKey = ""
      if (root.operation === "save" && root.pendingUrl) {
        const url = root.pendingUrl
        root.pendingUrl = ""
        Quickshell.execDetached([root.picker, url])
        if (root.shell) root.shell.hide("browser-better-default")
        else root.close()
      }
      root.applyPendingRule()
      if (root.startSetupOnLoad) {
        root.startSetupOnLoad = false
        if (root.opened && !editor.onboardingSeen)
          Qt.callLater(() => { if (root.opened) editor.startRecommendedSetup() })
      }
    }
  }

  FloatingWindow {
    id: window
    title: strings.t("title")
    visible: false
    implicitWidth: 720
    implicitHeight: 560
    color: Commons.Color.background
    onVisibleChanged: {
      if (!visible && root.opened) {
        if (root.shell) root.shell.hide("browser-better-default")
        else root.close()
      }
    }

    ColumnLayout {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.margins: Commons.Style.space(14)
      spacing: Commons.Style.space(8)

      RulesEditor {
        id: editor
        extensionWarning: health.warning
        Timer {
          interval: 60000
          running: root.opened
          repeat: true
          onTriggered: {
            if (!health.running)
              health.running = true
          }
        }
        Layout.fillWidth: true
        Layout.fillHeight: true
        document: root.document
        editorBackend: root.backend
        allowAutosave: root.pendingUrl === "" && !root.pendingRule
        busy: dataWorker.running || setup.running
        profileSyncEnabled: root.profileSyncEnabled
        profileSyncLoaded: root.profileSyncLoaded
        profileSyncBusy: profileSyncWorker.running
        profileSyncStatus: root.profileSyncStatus
        setupProfileSyncStatus: setupHistory.profileShortcuts
        setupProfileSyncFailed: setupHistory.profileShortcutsFailed
        defaultHandlerFailed: !setup.running && setupHistory.defaultHandlerFailed
        bridgeFailed: setupHistory.bridgeFailed || (health.bridgeInstalled && health.bridgeHasIssues)
        bridgeActionText: health.bridgeReady ? "Reinstall" : "Install extension"
        defaultHandlerStatus: setup.running && root.settingDefaultHandler
          ? strings.t("settingDefaultHandler") : (setupHistory.defaultHandler ? "Last run · " + setupHistory.defaultHandler : "")
        bridgeStatus: bridgeWorker.running ? "Installing bridge…"
          : [setupHistory.bridgeFailed ? setupHistory.bridge : "",
             health.nonChromeSummary() || (setupHistory.bridge ? "Last run · " + setupHistory.bridge : "")].filter(Boolean).join("\n")
        bridgeBusy: bridgeWorker.running
        chromeAvailable: root.chromeState !== 9 || !!health.report.chrome?.total
        chromeFailed: health.failed || (health.bridgeInstalled && (health.report.chrome?.attentionCount || 0) > 0)
        chromeActionText: root.chromeState === 4 ? "Update" : root.chromeState === 0 ? "Reinstall" : "Add to Chrome"
        chromeStatus: root.chromeWaiting ? "Finish in the terminal window…"
          : [root.chromeState === 0 ? "Chrome policy installed." : root.chromeState === 4
              ? "Update the Chrome policy." : "Add the Chrome policy.",
             health.summary(health.report.chrome, "Open the affected profile below and allow Chrome to apply the policy, then recheck.")].filter(Boolean).join(" ")
        bridgeProfiles: health.nonChromeProfileActions
        chromeProfiles: health.chromeProfileActions
        repairFeedback: root.repairFeedback
        onOpenProfileRequested: (browserId, folder, name) => {
          const display = name || folder
          root.repairFeedback = "Opening " + browserId + " · " + display + ". Check the bridge, then recheck profiles."
          Quickshell.execDetached(["bash", "-c",
            'case "$1" in '
            + 'chrome) app=$(command -v google-chrome-stable || command -v google-chrome); exec "$app" "--profile-directory=$2" chrome://extensions/ ;; '
            + 'brave) app=$(command -v brave || command -v brave-browser || command -v brave-browser-stable); exec "$app" "--profile-directory=$2" brave://extensions/ ;; '
            + 'ardia) if [ -x "$HOME/.local/bin/browser-picker-ardia" ]; then app="$HOME/.local/bin/browser-picker-ardia"; else app=ardia; fi; exec "$app" "--profile-directory=$2" ;; '
            + '*) app=$(command -v chromium || command -v chromium-browser); exec "$app" "--profile-directory=$2" chrome://extensions/ ;; '
            + 'esac',
            "bash", browserId, folder])
          profileRefresh.restart()
        }
        onChromePolicyRequested: root.enableChrome()
        onChromeStatusRequested: {
          root.repairFeedback = ""
          root.refreshChrome()
        }
        onRecheckRequested: {
          root.checkingProfiles = true
          root.repairFeedback = "Checking saved browser profiles…"
          root.refreshChrome()
        }
        onBridgeInstallRequested: {
          if (!bridgeWorker.running) {
            root.repairFeedback = "Installing web-app bridge…"
            bridgeWorker.running = true
          }
        }
        onProfileSyncToggled: enabled => root.updateProfileShortcuts(enabled ? "on" : "off")
        onProfileSyncRequested: root.updateProfileShortcuts("sync")
        onAutosaveChosen: enabled => {
          root.pendingAutosave = enabled ? "on" : "off"
          root.writePreference()
        }
        onOnboardingDismissed: {
          root.pendingOnboarding = true
          root.writePreference()
        }
        onDraftDiscarded: root.pendingUrl = ""
        onSetupRequested: refreshOnly => root.install(refreshOnly)
        onSortChosen: order => {
          root.pendingSort = order
          root.writePreference()
        }
        onTraceRequested: request => {
          root.pendingTrace = request
          root.writeTrace()
        }
        onRescanRequested: {
          if (editor.dirty) {
            root.statusKey = "saveFirst"
            root.errorText = ""
          } else {
            root.readOrSave("rescan")
          }
        }
        onSaveRequested: function(rules, fallback) {
          if (root.document)
            root.readOrSave("save", {rules, fallback: fallback || null, revision: root.document.revision})
        }
      }

      Text {
        Layout.fillWidth: true
        visible: root.statusKey !== ""
        color: Commons.Color.foreground
        text: root.statusKey ? strings.t(root.statusKey) : ""
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
      }

      Text {
        Layout.fillWidth: true
        visible: root.statusKey === "failure" && root.errorText !== ""
        color: Commons.Color.foreground
        text: root.errorText
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
      }
    }
  }
}
