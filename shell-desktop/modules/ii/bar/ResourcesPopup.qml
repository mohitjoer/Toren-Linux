import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

// The hardware pop-up, in the style of the quick settings: a solid rounded
// panel, one ring per resource, then the details the rings do not already show
// and the busiest processes.
StyledPopup {
    id: root

    backgroundColor: Appearance.colors.colLayer0
    borderColor: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.88)
    borderWidth: 1
    backgroundRadius: Appearance.rounding.large
    backgroundPadding: 14

    onActiveChanged: ResourceUsage.detailViewers += active ? 1 : -1
    Component.onDestruction: if (active) ResourceUsage.detailViewers--

    // Every GPU, read only while the pop-up is open
    property var gpus: []
    readonly property var busiestGpu: gpus.filter(g => g.load !== null).sort((a, b) => b.load - a.load)[0] ?? null
    readonly property bool gpuHasLoad: busiestGpu !== null
    property Process gpuProc: Process {
        running: root.active
        command: ["bash", `${Directories.scriptPath}/hardware/gpu-stats.sh`]
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.gpus = JSON.parse(line);
                } catch (e) {
                    console.warn("[ResourcesPopup] unreadable GPU figures:", line);
                }
            }
        }
    }

    // The busiest processes, read only while the pop-up is open. top's first
    // pass has no interval to measure, so the second one is used. Its CPU
    // figure is per core; it is divided down to match the CPU ring.
    property var processes: []
    property Process topProc: Process {
        environment: ({ LC_ALL: "C" })
        command: ["sh", "-c", "top -bn2 -d 1 -w 200 -o %CPU | awk '/^ *PID/{n++;next} n==2 && $12!=\"top\"{c=$12; for(i=13;i<=NF;i++) c=c\" \"$i; print $9\"|\"$6\"|\"c; if(++k==4) exit}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = text.trim().split("\n").filter(l => l.includes("|")).map(l => {
                    const parts = l.split("|");
                    return {
                        cpu: (parseFloat(parts[0]) || 0) / Math.max(1, ResourceUsage.cpuThreads),
                        memory: root.fmtTopMemory(parts[1]),
                        name: parts.slice(2).join("|")
                    };
                });
                if (list.length > 0)
                    root.processes = list;
            }
        }
    }
    property Timer topTimer: Timer {
        interval: 2500
        repeat: true
        triggeredOnStart: true
        running: root.active
        onTriggered: root.topProc.running = true
    }

    // top prints KiB, or a figure with its own unit once it is large: "1.2g"
    function fmtTopMemory(text) {
        const scale = { m: 1, g: 1024, t: 1024 * 1024 }[text.slice(-1)] ?? 1 / 1024;
        const mib = (parseFloat(text) || 0) * scale;
        return mib >= 1024 ? (mib / 1024).toFixed(1) + " GiB" : Math.round(mib) + " MiB";
    }
    function kbToGiB(kb) {
        return kb / (1024 * 1024);
    }
    function fmtGiB(kb) {
        return kbToGiB(kb).toFixed(1) + " GiB";
    }
    function fmtUsedOf(used, total) {
        return kbToGiB(used).toFixed(1) + "/" + kbToGiB(total).toFixed(1) + " G";
    }
    // "12th Gen Intel(R) Core(TM) i5-12500H" -> "12th Gen Intel Core i5-12500H"
    function cleanCpuName(name) {
        return name.replace(/\((R|TM)\)/gi, "").replace(/ CPU @.*$/, "").replace(/\s+/g, " ").trim();
    }
    // "NVIDIA Corporation GA107M [GeForce RTX 3050 Mobile]" -> the bracketed name
    function cleanGpuName(name) {
        const names = name.match(/\[([^\]]+)\]/g);
        return names ? names[names.length - 1].slice(1, -1) : (name || "GPU");
    }

    // What the GPU is doing: driving the screen, computing, or asleep
    function gpuNote(gpu) {
        if (gpu.state === "asleep")
            return Translation.tr("Asleep");
        const load = gpu.state === "idle" ? Translation.tr("Idle")
            : gpu.load !== null ? Translation.tr("%1% load").arg(Math.round(gpu.load))
            : Translation.tr("Active");
        return gpu.display ? Translation.tr("Running the display") + " · " + load : load;
    }
    // Only what the driver reports: no rows of dashes
    function gpuReadings(gpu) {
        const list = [];
        if (gpu.vramTotal > 0)
            list.push({ label: "VRAM", value: (gpu.vramUsed / 1024).toFixed(1) + "/" + (gpu.vramTotal / 1024).toFixed(1) + " G" });
        if (gpu.temp > 0)
            list.push({ label: Translation.tr("Temperature"), value: Math.round(gpu.temp) + "°C" });
        if (gpu.clock > 0)
            list.push({ label: Translation.tr("Clock"), value: (gpu.clock / 1000).toFixed(1) + " GHz" });
        if (gpu.power !== null)
            list.push({ label: Translation.tr("Power"), value: Math.round(gpu.power) + " W" });
        if (gpu.fan !== null)
            list.push({ label: Translation.tr("Fan"), value: gpu.fan + " RPM" });
        return list;
    }

    component Card: Rectangle {
        default property alias content: cardColumn.data
        Layout.fillWidth: true
        implicitHeight: cardColumn.implicitHeight + 20
        radius: Appearance.rounding.small
        color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.96)

        ColumnLayout {
            id: cardColumn
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 8
        }
    }

    component CardTitle: RowLayout {
        id: cardTitle
        property string icon
        property string title
        property string note
        Layout.fillWidth: true
        spacing: 6
        MaterialSymbol {
            text: cardTitle.icon
            iconSize: 16
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: cardTitle.title
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: Font.Medium
        }
        StyledText {
            visible: text !== ""
            text: cardTitle.note
            font.pixelSize: 11
            color: Appearance.colors.colSubtext
        }
    }

    // Four equal columns of a small label over its value
    component Stats: GridLayout {
        id: stats
        property var entries: []
        Layout.fillWidth: true
        columns: 4
        columnSpacing: 6
        rowSpacing: 6
        uniformCellWidths: true

        Repeater {
            model: stats.entries
            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: modelData.label
                    font.pixelSize: 11
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: modelData.value
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                }
            }
        }
    }

    component Gauge: Rectangle {
        id: gauge
        property string title
        property string subtitle
        property real fraction: 0
        property real warningThreshold: 100
        readonly property real level: Math.max(0, Math.min(1, fraction || 0))
        readonly property color accent: level * 100 >= warningThreshold ? Appearance.colors.colError : Appearance.colors.colPrimary

        Layout.fillWidth: true
        implicitHeight: 60
        radius: Appearance.rounding.small
        color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.96)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 6
            spacing: 8

            Item {
                implicitWidth: 42
                implicitHeight: 42

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: 4
                        strokeColor: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.9)
                        fillColor: "transparent"
                        PathAngleArc {
                            centerX: 21; centerY: 21
                            radiusX: 19; radiusY: 19
                            startAngle: -90
                            sweepAngle: 360
                        }
                    }
                    ShapePath {
                        strokeWidth: 4
                        strokeColor: gauge.accent
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 21; centerY: 21
                            radiusX: 19; radiusY: 19
                            startAngle: -90
                            sweepAngle: 360 * gauge.level
                        }
                    }
                }
                StyledText {
                    anchors.centerIn: parent
                    text: Math.round(gauge.level * 100) + "%"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    text: gauge.title
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    font.weight: Font.Medium
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: gauge.subtitle
                    font.pixelSize: 11
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }

    Item {
        anchors.centerIn: parent
        implicitWidth: 400
        implicitHeight: mainCol.implicitHeight

        ColumnLayout {
            id: mainCol
            anchors.fill: parent
            spacing: 8

            RowLayout { // Header
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.bottomMargin: 2
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        text: Translation.tr("Hardware")
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.cleanCpuName(ResourceUsage.cpuModel)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }

                RippleButton {
                    id: btopButton
                    implicitWidth: btopRow.implicitWidth + 24
                    implicitHeight: 30
                    padding: 0
                    buttonRadius: 15
                    colBackground: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
                    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.87)
                    colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.8)
                    onClicked: {
                        Quickshell.execDetached(["toren-app", "terminal", "--", "btop"]);
                        if (root.hoverTarget) root.hoverTarget.pinnedOpen = false;
                        root.dismissHover();
                    }

                    contentItem: Item {
                        RowLayout {
                            id: btopRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol {
                                text: "terminal"
                                iconSize: 18
                            }
                            StyledText {
                                text: "btop"
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.weight: Font.Medium
                            }
                        }
                    }

                    StyledToolTip {
                        text: Translation.tr("Open btop")
                    }
                }
            }

            RowLayout { // One ring per resource
                Layout.fillWidth: true
                spacing: 8
                uniformCellSizes: true

                Gauge {
                    title: "CPU"
                    fraction: ResourceUsage.cpuUsage
                    warningThreshold: Config.options.bar.resources.cpuWarningThreshold
                    subtitle: ResourceUsage.cpuTempC > 0 ? Math.round(ResourceUsage.cpuTempC) + "°C" : "--"
                }
                Gauge {
                    title: "RAM"
                    fraction: ResourceUsage.memoryUsedPercentage
                    warningThreshold: Config.options.bar.resources.memoryWarningThreshold
                    subtitle: root.fmtUsedOf(ResourceUsage.memoryUsed, ResourceUsage.memoryTotal)
                }
                Gauge { // The busiest GPU when one reports a load, swap otherwise
                    title: root.gpuHasLoad ? "GPU" : Translation.tr("Swap")
                    fraction: root.gpuHasLoad ? root.busiestGpu.load / 100 : ResourceUsage.swapUsedPercentage
                    warningThreshold: root.gpuHasLoad ? 101 : Config.options.bar.resources.swapWarningThreshold
                    subtitle: !root.gpuHasLoad ? root.fmtUsedOf(ResourceUsage.swapUsed, ResourceUsage.swapTotal)
                        : root.cleanGpuName(root.busiestGpu.name).replace(/^GeForce /, "")
                }
            }

            Card { // Processor: its load over time, then its figures
                CardTitle {
                    readonly property real minutes: ResourceUsage.historyLength * (Config.options?.resources?.updateInterval ?? 3000) / 60000
                    icon: "memory"
                    title: Translation.tr("Processor")
                    note: minutes >= 1 ? Translation.tr("Last %1 min").arg(Math.round(minutes)) : Translation.tr("Last %1 s").arg(Math.round(minutes * 60))
                }
                Canvas {
                    id: historyCanvas
                    Layout.fillWidth: true
                    implicitHeight: 40
                    property var hist: ResourceUsage.cpuUsageHistory
                    readonly property color accent: Appearance.colors.colPrimary
                    readonly property color grid: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
                    onHistChanged: requestPaint()
                    onAccentChanged: requestPaint()
                    onGridChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.strokeStyle = grid;
                        ctx.lineWidth = 1;
                        for (let g = 0; g <= 2; g++) {
                            const gy = Math.round((height - 1) * g / 2) + (g === 2 ? -0.5 : 0.5);
                            ctx.beginPath();
                            ctx.moveTo(0, gy);
                            ctx.lineTo(width, gy);
                            ctx.stroke();
                        }
                        const pts = hist || [];
                        if (pts.length < 2) return;
                        // Newest at the right edge; a short history fills only its part.
                        const step = width / Math.max(1, ResourceUsage.historyLength - 1);
                        const px = i => width - (pts.length - 1 - i) * step;
                        const py = i => height - 2 - Math.max(0, Math.min(1, pts[i])) * (height - 4);
                        const trace = () => {
                            ctx.moveTo(px(0), py(0));
                            for (let i = 1; i < pts.length; i++)
                                ctx.lineTo(px(i), py(i));
                        };
                        ctx.beginPath();
                        trace();
                        ctx.lineTo(width, height);
                        ctx.lineTo(px(0), height);
                        ctx.closePath();
                        ctx.fillStyle = Qt.rgba(accent.r, accent.g, accent.b, 0.16);
                        ctx.fill();
                        ctx.beginPath();
                        trace();
                        ctx.strokeStyle = accent;
                        ctx.lineWidth = 2;
                        ctx.lineJoin = "round";
                        ctx.stroke();
                    }
                }
                Stats {
                    entries: [
                        { label: Translation.tr("Cores/threads"), value: ResourceUsage.cpuCores + "/" + ResourceUsage.cpuThreads },
                        { label: Translation.tr("Avg clock"), value: ResourceUsage.cpuAvgGhz > 0 ? ResourceUsage.cpuAvgGhz.toFixed(1) + " GHz" : "--" },
                        { label: Translation.tr("Load 1/5/15m"), value: [ResourceUsage.load1, ResourceUsage.load5, ResourceUsage.load15].map(v => v.toFixed(1)).join("  ") },
                        { label: Translation.tr("Uptime"), value: DateTime.uptime }
                    ]
                }
            }

            Card {
                CardTitle {
                    icon: "storage"
                    title: Translation.tr("Memory")
                }
                Stats {
                    entries: [
                        { label: Translation.tr("Available"), value: root.fmtGiB(ResourceUsage.memoryFree) },
                        { label: Translation.tr("Page cache"), value: root.fmtGiB(ResourceUsage.memoryCached) },
                        { label: Translation.tr("Total"), value: root.fmtGiB(ResourceUsage.memoryTotal) },
                        // The swap ring shows what is used; without it, both
                        root.gpuHasLoad
                            ? { label: Translation.tr("Swap"), value: root.fmtUsedOf(ResourceUsage.swapUsed, ResourceUsage.swapTotal) }
                            : { label: Translation.tr("Swap free"), value: root.fmtGiB(ResourceUsage.swapFree) }
                    ]
                }
            }

            Repeater { // One card per GPU
                model: root.gpus.length
                Card {
                    id: gpuCard
                    required property int index
                    readonly property var gpu: root.gpus[index] ?? null
                    readonly property var readings: gpu ? root.gpuReadings(gpu) : []
                    CardTitle {
                        icon: "developer_board"
                        title: gpuCard.gpu ? root.cleanGpuName(gpuCard.gpu.name) : ""
                        note: gpuCard.gpu ? root.gpuNote(gpuCard.gpu) : ""
                    }
                    Stats {
                        visible: gpuCard.readings.length > 0
                        entries: gpuCard.readings
                    }
                }
            }

            Card {
                visible: root.processes.length > 0
                CardTitle {
                    icon: "list_alt"
                    title: Translation.tr("Top processes")
                    note: Translation.tr("CPU · Memory")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: root.processes
                        RowLayout {
                            id: processRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: processRow.modelData.name
                                font.pixelSize: Appearance.font.pixelSize.smaller
                            }
                            StyledText {
                                Layout.preferredWidth: 50
                                horizontalAlignment: Text.AlignRight
                                text: processRow.modelData.cpu.toFixed(1) + "%"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                            }
                            StyledText {
                                Layout.preferredWidth: 62
                                horizontalAlignment: Text.AlignRight
                                text: processRow.modelData.memory
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }
}
