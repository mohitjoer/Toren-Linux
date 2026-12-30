pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Simple polled resource usage service with RAM, Swap, and CPU usage.
 */
Singleton {
    id: root
	property real memoryTotal: 1
	property real memoryFree: 0
	property real memoryUsed: memoryTotal - memoryFree
    property real memoryUsedPercentage: memoryUsed / memoryTotal
    property real swapTotal: 1
	property real swapFree: 0
	property real swapUsed: swapTotal - swapFree
    property real swapUsedPercentage: swapTotal > 0 ? (swapUsed / swapTotal) : 0
    property real cpuUsage: 0
    property var previousCpuStats
    property real memoryCached: 0
    property string cpuModel: "CPU"
    property int cpuCores: 0
    property int cpuThreads: 0
    property real cpuAvgGhz: 0
    property real cpuTempC: 0
    property real load1: 0
    property real load5: 0
    property real load15: 0

    property string maxAvailableMemoryString: kbToGbString(ResourceUsage.memoryTotal)
    property string maxAvailableSwapString: kbToGbString(ResourceUsage.swapTotal)
    property string maxAvailableCpuString: "--"

    readonly property int historyLength: Config?.options.resources.historyLength ?? 60
    property list<real> cpuUsageHistory: []
    property list<real> memoryUsageHistory: []
    property list<real> swapUsageHistory: []

    function kbToGbString(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB";
    }

    function updateMemoryUsageHistory() {
        memoryUsageHistory = [...memoryUsageHistory, memoryUsedPercentage]
        if (memoryUsageHistory.length > historyLength) {
            memoryUsageHistory.shift()
        }
    }
    function updateSwapUsageHistory() {
        swapUsageHistory = [...swapUsageHistory, swapUsedPercentage]
        if (swapUsageHistory.length > historyLength) {
            swapUsageHistory.shift()
        }
    }
    function updateCpuUsageHistory() {
        cpuUsageHistory = [...cpuUsageHistory, cpuUsage]
        if (cpuUsageHistory.length > historyLength) {
            cpuUsageHistory.shift()
        }
    }
    property int detailViewers: 0 // open hardware pop-ups; every bar has its own
    readonly property bool detailsShown: detailViewers > 0
    onDetailsShownChanged: if (detailsShown) hwDetailProc.running = true
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateCpuUsageHistory()
    }

	Timer {
        property bool started: false
        // Nobody sees the figures on a locked screen.
		interval: !started ? 1 : GlobalStates.screenLocked ? 30000 : Config.options?.resources?.updateInterval ?? 3000
        running: true
        repeat: true
		onTriggered: {
            // Reload files
            fileMeminfo.reload()
            fileStat.reload()
            fileLoadavg.reload()

            // Parse memory and swap usage
            const textMeminfo = fileMeminfo.text()
            memoryTotal = Number(textMeminfo.match(/MemTotal: *(\d+)/)?.[1] ?? 1)
            memoryFree = Number(textMeminfo.match(/MemAvailable: *(\d+)/)?.[1] ?? 0)
            memoryCached = Number(textMeminfo.match(/^Cached:\s+(\d+)/m)?.[1] ?? 0)
            swapTotal = Number(textMeminfo.match(/SwapTotal: *(\d+)/)?.[1] ?? 1)
            swapFree = Number(textMeminfo.match(/SwapFree: *(\d+)/)?.[1] ?? 0)

            const la = (fileLoadavg.text() || "").trim().split(/\s+/)
            if (la.length >= 3) {
                load1 = parseFloat(la[0]) || 0
                load5 = parseFloat(la[1]) || 0
                load15 = parseFloat(la[2]) || 0
            }
            // the model and the thread count once, the rest while the pop-up shows it
            if (!hwDetailProc.running && (root.cpuThreads === 0 || root.detailsShown)) {
                hwDetailProc.running = true
            }

            // Parse CPU usage
            const textStat = fileStat.text()
            const cpuLine = textStat.match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/)
            if (cpuLine) {
                const stats = cpuLine.slice(1).map(Number)
                const total = stats.reduce((a, b) => a + b, 0)
                const idle = stats[3]

                if (previousCpuStats) {
                    const totalDiff = total - previousCpuStats.total
                    const idleDiff = idle - previousCpuStats.idle
                    cpuUsage = totalDiff > 0 ? (1 - idleDiff / totalDiff) : 0
                }

                previousCpuStats = { total, idle }
            }

            root.updateHistories()
            started = true
        }
	}

	FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat; path: "/proc/stat" }
    FileView { id: fileLoadavg; path: "/proc/loadavg" }

    // Runs on every poll while the pop-up is open, and must not read a GPU: that can wake a sleeping
    // one. The hardware pop-up reads them with scripts/hardware/gpu-stats.sh.
    Process {
        id: hwDetailProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["sh", "-c",
            "MODEL=$(awk -F: '/^model name/{gsub(/^ +/,\"\",$2); print $2; exit}' /proc/cpuinfo); " +
            "THREADS=$(nproc 2>/dev/null || echo 1); " +
            "CORES=$(awk -F: '/^cpu cores/{gsub(/^ +/,\"\",$2); print $2; exit}' /proc/cpuinfo); " +
            "[ -n \"$CORES\" ] || CORES=$THREADS; " +
            "MHZ=$(awk -F: '/^cpu MHz/{s+=$2; n++} END{if(n>0) printf \"%.1f\", (s/n)/1000; else print 0}' /proc/cpuinfo); " +
            "CTEMP=0; for f in /sys/class/hwmon/hwmon*/name; do " +
            "  n=$(cat \"$f\" 2>/dev/null); " +
            "  case \"$n\" in k10temp|coretemp|zenpower|acpitz) " +
            "    d=${f%/name}; t=$(cat \"$d/temp1_input\" 2>/dev/null || echo 0); " +
            "    [ \"$t\" -gt 0 ] 2>/dev/null && { CTEMP=$((t/1000)); break; };; esac; done; " +
            "printf '%s|%s|%s|%s|%s\\n' \"$MODEL\" \"$CORES\" \"$THREADS\" \"$MHZ\" \"$CTEMP\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|")
                if (parts.length >= 5) {
                    if (parts[0]) root.cpuModel = parts[0]
                    root.cpuCores = parseInt(parts[1]) || 0
                    root.cpuThreads = parseInt(parts[2]) || 0
                    root.cpuAvgGhz = parseFloat(parts[3]) || 0
                    root.cpuTempC = parseFloat(parts[4]) || 0
                }
            }
        }
    }

    Process {
        id: findCpuMaxFreqProc
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        command: ["bash", "-c", "lscpu | grep 'CPU max MHz' | awk '{print $4}'"]
        running: true
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                root.maxAvailableCpuString = (parseFloat(outputCollector.text) / 1000).toFixed(0) + " GHz"
            }
        }
    }
}
