import QtQuick
import Quickshell.Io

Process {
    id: check
    property var report: ({})
    property bool failed: false
    readonly property bool bridgeInstalled: !!report.bridgeInstalled
    readonly property var browsers: Array.isArray(report.browsers) ? report.browsers : []
    readonly property var nonChromeBrowsers: browsers.filter(b => b.id !== "chrome")
    readonly property var autoNonChromeBrowsers: nonChromeBrowsers.filter(b => b.autoLoad !== "manual")
    readonly property int count: report.attentionCount || 0
    readonly property string affected: browsers
        .filter(b => (b.attentionCount || 0) > 0)
        .map(b => b.label + " (" + b.attentionCount + ")")
        .join(" · ")
    readonly property string warning: failed ? "Could not check browser extensions"
        : (bridgeInstalled && count > 0) ? "Missing or broken extension · " + affected : ""
    readonly property bool bridgeReady: !failed && bridgeInstalled
        && autoNonChromeBrowsers.length > 0
        && autoNonChromeBrowsers.every(b => (b.attentionCount || 0) === 0)
    readonly property bool bridgeHasIssues: failed
        || autoNonChromeBrowsers.some(b => (b.attentionCount || 0) > 0)
        || nonChromeBrowsers.some(b => b.autoLoad === "manual" && (b.attentionCount || 0) > 0)
    readonly property var nonChromeProfileActions: {
        const list = []
        for (const b of nonChromeBrowsers) {
            if (b.autoLoad === "manual") continue
            const profiles = Array.isArray(b.affectedProfiles) ? b.affectedProfiles : []
            for (const p of profiles) {
                list.push({
                    browserId: b.id,
                    browserLabel: b.label,
                    folder: p.folder,
                    name: p.name || p.folder
                })
            }
        }
        return list
    }
    readonly property var chromeProfileActions: {
        const b = report.chrome
        if (!b || !Array.isArray(b.affectedProfiles)) return []
        return b.affectedProfiles.map(p => ({
            browserId: "chrome",
            browserLabel: b.label || "Google Chrome",
            folder: p.folder,
            name: p.name || p.folder
        }))
    }
    command: ["python3", decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")) + "/../bin/browser-picker-bridge-status"]
    stdout: StdioCollector { id: output }
    onExited: function(code, status) {
        try {
            report = JSON.parse(output.text)
            failed = code !== 0 || status !== 0
        } catch (_) {
            report = {}
            failed = true
        }
    }

    function summary(data, fix) {
        if (failed) return warning
        if (!data || !Array.isArray(data.issues)) return ""
        if (data.total === undefined) return data.issues[0] || ""
        if (!data.total) return "No profiles found."
        const installed = data.installed !== undefined ? data.installed : (data.total - data.issues.length)
        const result = installed + "/" + data.total + " profiles have the extension."
        const details = []
        if (Array.isArray(data.setupIssues)) {
            for (const item of data.setupIssues) details.push(item)
        }
        for (const item of data.issues) details.push(item)
        return details.length ? result + " " + fix + "\n" + details.join("\n") : result
    }

    function nonChromeSummary() {
        if (failed) return warning
        if (!nonChromeBrowsers.length) return ""
        const parts = []
        const details = []
        let hasActionable = false
        for (const b of nonChromeBrowsers) {
            if (b.total === undefined) {
                parts.push(b.label + " (unreadable)")
                if (Array.isArray(b.issues) && b.issues.length)
                    details.push(b.label + ": " + b.issues[0])
                hasActionable = true
                continue
            }
            const installed = b.installed !== undefined ? b.installed : (b.total - (b.issues?.length || 0))
            parts.push(b.label + " " + installed + "/" + b.total)
            if ((b.attentionCount || 0) > 0) hasActionable = true
            if (Array.isArray(b.setupIssues)) {
                for (const s of b.setupIssues) details.push(b.label + ": " + s)
            }
            if (Array.isArray(b.issues)) {
                for (const item of b.issues) details.push(b.label + " · " + item)
            }
        }
        const prefix = bridgeReady ? "Installed · " : ""
        const header = prefix + parts.join(" · ")
        if (!details.length) return header
        const hint = hasActionable
            ? ". Fully quit affected browsers and web apps, reopen them (or open listed profiles below), then recheck."
            : ""
        return header + hint + "\n" + details.join("\n")
    }
}
