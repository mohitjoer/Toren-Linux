pragma Singleton
pragma ComponentBehavior: Bound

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
    property string gpuName: ""
    property int gpuLoad: -1
    property real gpuTempC: 0
    property real gpuClockGhz: 0
    property real gpuPowerW: -1
    property string gpuFan: "-"
    property string gpuDriver: ""
    property real gpuVramUsedGiB: 0
    property real gpuVramTotalGiB: 0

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
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateCpuUsageHistory()
    }

	Timer {
		interval: 1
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
            if (!hwDetailProc.running) {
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
            interval = Config.options?.resources?.updateInterval ?? 3000
        }
	}

	FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat; path: "/proc/stat" }
    FileView { id: fileLoadavg; path: "/proc/loadavg" }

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
            "GNAME=''; GDRV=''; GLOAD=-1; GTEMP=0; GCLK=0; GPWR=-1; GFAN='-'; GVU=0; GVT=0; " +
            "for c in /sys/class/drm/card[0-9]/device; do [ -e \"$c\" ] || continue; " +
            "  drv=$(basename \"$(readlink -f \"$c/driver\" 2>/dev/null)\" 2>/dev/null); " +
            "  if [ \"$drv\" = 'amdgpu' ] || [ \"$drv\" = 'nvidia' ] || [ -z \"$GDRV\" ]; then " +
            "    GDRV=$drv; " +
            "    [ -r \"$c/gpu_busy_percent\" ] && GLOAD=$(cat \"$c/gpu_busy_percent\" 2>/dev/null || echo -1); " +
            "    if [ -r \"$c/mem_info_vram_total\" ] && [ -r \"$c/mem_info_vram_used\" ]; then " +
            "      vt=$(cat \"$c/mem_info_vram_total\" 2>/dev/null || echo 0); vu=$(cat \"$c/mem_info_vram_used\" 2>/dev/null || echo 0); " +
            "      GVT=$(awk -v b=\"$vt\" 'BEGIN{printf \"%.1f\", b/1073741824}'); " +
            "      GVU=$(awk -v b=\"$vu\" 'BEGIN{printf \"%.1f\", b/1073741824}'); " +
            "    fi; " +
            "    for h in \"$c\"/hwmon/hwmon*; do [ -d \"$h\" ] || continue; " +
            "      [ -r \"$h/temp1_input\" ] && GTEMP=$(($(cat \"$h/temp1_input\" 2>/dev/null || echo 0)/1000)); " +
            "      [ -r \"$h/power1_average\" ] && GPWR=$(($(cat \"$h/power1_average\" 2>/dev/null || echo 0)/1000000)); " +
            "      [ -r \"$h/fan1_input\" ] && GFAN=\"$(cat \"$h/fan1_input\" 2>/dev/null) RPM\"; " +
            "      [ -r \"$h/freq1_input\" ] && GCLK=$(awk -v f=\"$(cat \"$h/freq1_input\" 2>/dev/null || echo 0)\" 'BEGIN{printf \"%.1f\", f/1000000000}'); " +
            "    done; " +
            "    GNAME=$(lspci -s \"$(basename \"$(readlink -f \"$c\")\")\" 2>/dev/null | sed 's/.*: //' | sed 's/ (rev .*//'); " +
            "    [ \"$drv\" = 'amdgpu' ] || [ \"$drv\" = 'nvidia' ] && break; " +
            "  fi; done; " +
            "printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\\n' \"$MODEL\" \"$CORES\" \"$THREADS\" \"$MHZ\" \"$CTEMP\" \"$GNAME\" \"$GLOAD\" \"$GTEMP\" \"$GCLK\" \"$GPWR\" \"$GFAN\" \"$GDRV\" \"$GVU\" \"$GVT\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|")
                if (parts.length >= 14) {
                    if (parts[0]) root.cpuModel = parts[0]
                    root.cpuCores = parseInt(parts[1]) || 0
                    root.cpuThreads = parseInt(parts[2]) || 0
                    root.cpuAvgGhz = parseFloat(parts[3]) || 0
                    root.cpuTempC = parseFloat(parts[4]) || 0
                    root.gpuName = parts[5] || ""
                    root.gpuLoad = parseInt(parts[6])
                    if (isNaN(root.gpuLoad)) root.gpuLoad = -1
                    root.gpuTempC = parseFloat(parts[7]) || 0
                    root.gpuClockGhz = parseFloat(parts[8]) || 0
                    root.gpuPowerW = parseFloat(parts[9])
                    if (isNaN(root.gpuPowerW)) root.gpuPowerW = -1
                    root.gpuFan = parts[10] || "-"
                    root.gpuDriver = parts[11] || ""
                    root.gpuVramUsedGiB = parseFloat(parts[12]) || 0
                    root.gpuVramTotalGiB = parseFloat(parts[13]) || 0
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
