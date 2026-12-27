import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors
import org.kde.ksysguard.process as Process

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    hideOnWindowDeactivate: !root.pinned

    property bool pinned: false
    property string topMode: "cpu" // "cpu" | "ram"
    property var topProcesses: []

    // Auto-discovered hardware sensor IDs (works on any Linux machine)
    property var discoveredDisks: []
    property var discoveredFans: []
    property string detectedIpSensor: ""
    property string detectedBatteryPrefix: ""

    // Optional NVIDIA GPU fan speed (%) via nvidia-smi (on-demand, zero errors on non-NVIDIA)
    property int nvidiaFanPct: -1
    property bool nvidiaFanAvailable: false
    property var nvidiaExecSource: null
    readonly property string nvidiaFanCmd: "nvidia-smi --query-gpu=fan.speed --format=csv,noheader,nounits"

    // Native desktop font (automatically uses SF Pro Text if configured in KDE)
    readonly property string uiFont: Kirigami.Theme.defaultFont.family

    // Neutral macOS Graphite palette (+ subtle warm alerts only when high)
    readonly property color colText: "#F5F5F7"
    readonly property color colLabel: "#98989D"
    readonly property color colMuted: "#78787E"
    readonly property color colBarBg: "#2C2C30"
    readonly property color colBarFill: "#A1A1A6"
    readonly property color colWarn: "#E5B567"
    readonly property color colCrit: "#E06C75"
    readonly property color colCardBg: Qt.rgba(1, 1, 1, 0.045)
    readonly property color colCardBorder: Qt.rgba(1, 1, 1, 0.085)
    readonly property color colCheckOn: "#8E8E93"
    readonly property color colSparkLine: "#A1A1A6"
    readonly property color colSparkLine2: "#6E6E73"
    readonly property color colSparkFill: Qt.rgba(0.63, 0.63, 0.65, 0.14)

    // Sparkline rolling histories (last 45 samples)
    property var cpuHistory: []
    property var gpuHistory: []
    property var netDownHistory: []
    property var netUpHistory: []
    readonly property int maxSamples: 45

    readonly property bool hasPinnedDisks:
        Plasmoid.configuration.pinnedDiskIds && Plasmoid.configuration.pinnedDiskIds.length > 0

    readonly property bool hasPinnedFans:
        Plasmoid.configuration.pinnedFanIds && Plasmoid.configuration.pinnedFanIds.length > 0

    readonly property bool anyShownInBar:
        Plasmoid.configuration.showCpu ||
        Plasmoid.configuration.showCpuTemp ||
        Plasmoid.configuration.showRam ||
        Plasmoid.configuration.showSwap ||
        (Plasmoid.configuration.showGpu && sGpuUsage.status === Sensors.Sensor.Ready) ||
        (Plasmoid.configuration.showGpuTemp && sGpuTemp.status === Sensors.Sensor.Ready) ||
        (Plasmoid.configuration.showVram && sGpuVramUsed.status === Sensors.Sensor.Ready) ||
        (Plasmoid.configuration.showGpuPower && sGpuPower.status === Sensors.Sensor.Ready) ||
        (Plasmoid.configuration.showGpuFan && root.nvidiaFanAvailable) ||
        Plasmoid.configuration.showNet ||
        Plasmoid.configuration.showDiskIo ||
        Plasmoid.configuration.showDiskAll ||
        root.hasPinnedDisks ||
        root.hasPinnedFans ||
        (Plasmoid.configuration.showBattery && root.detectedBatteryPrefix.length > 0) ||
        Plasmoid.configuration.showUptime

    function isDiskPinned(diskPrefix) {
        var list = Plasmoid.configuration.pinnedDiskIds || [];
        return list.indexOf(diskPrefix) >= 0;
    }

    function toggleDiskPin(diskPrefix) {
        var list = (Plasmoid.configuration.pinnedDiskIds || []).slice();
        var idx = list.indexOf(diskPrefix);
        if (idx >= 0) {
            list.splice(idx, 1);
        } else {
            list.push(diskPrefix);
        }
        Plasmoid.configuration.pinnedDiskIds = list;
    }

    function isFanPinned(fanSensorId) {
        var list = Plasmoid.configuration.pinnedFanIds || [];
        return list.indexOf(fanSensorId) >= 0;
    }

    function toggleFanPin(fanSensorId) {
        var list = (Plasmoid.configuration.pinnedFanIds || []).slice();
        var idx = list.indexOf(fanSensorId);
        if (idx >= 0) {
            list.splice(idx, 1);
        } else {
            list.push(fanSensorId);
        }
        Plasmoid.configuration.pinnedFanIds = list;
    }

    function pushHistory(arr, val) {
        var next = arr.slice();
        var num = Number(val);
        next.push(isNaN(num) || num < 0 ? 0 : num);
        if (next.length > maxSamples) {
            next.shift();
        }
        return next;
    }

    // --- Hardware Auto-Discovery via KSystemStats Tree ---
    Sensors.SensorTreeModel {
        id: sensorTree
    }

    Timer {
        id: discoveryTimer
        interval: 1200
        running: true
        repeat: false
        onTriggered: root.discoverHardware()
    }

    // Dynamically instantiate Plasma5Support executable engine if available (for NVIDIA GPU fan %)
    Component.onCompleted: {
        try {
            root.nvidiaExecSource = Qt.createQmlObject(
                'import QtQuick\n' +
                'import org.kde.plasma.plasma5support as Plasma5Support\n' +
                'Plasma5Support.DataSource {\n' +
                '    engine: "executable"\n' +
                '    connectedSources: []\n' +
                '    onNewData: function(sourceName, data) {\n' +
                '        var out = (data["stdout"] || "").trim();\n' +
                '        var code = data["exit code"];\n' +
                '        disconnectSource(sourceName);\n' +
                '        if (code === 0 && out.length > 0) {\n' +
                '            var n = parseInt(out.split("\\n")[0], 10);\n' +
                '            if (!isNaN(n) && n >= 0 && n <= 100) {\n' +
                '                root.nvidiaFanPct = n;\n' +
                '                root.nvidiaFanAvailable = true;\n' +
                '            }\n' +
                '        }\n' +
                '    }\n' +
                '}',
                root,
                "nvidiaFanExec"
            );
            // Probe once on startup to detect NVIDIA fan support
            if (root.nvidiaExecSource) {
                root.nvidiaExecSource.connectSource(root.nvidiaFanCmd);
            }
        } catch (e) {
            root.nvidiaExecSource = null;
        }
    }

    Timer {
        id: nvidiaFanTimer
        interval: 3000
        running: root.nvidiaExecSource !== null && (root.expanded || Plasmoid.configuration.showGpuFan)
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (root.nvidiaExecSource) {
                root.nvidiaExecSource.connectSource(root.nvidiaFanCmd);
            }
        }
    }

    function discoverHardware() {
        var disks = [];
        var seenDisk = {};
        var fans = [];
        var seenFan = {};
        var foundIp = "";
        var foundBat = "";

        function walk(parentIdx, depth) {
            var count = sensorTree.rowCount(parentIdx);
            for (var r = 0; r < count; r++) {
                var idx = sensorTree.index(r, 0, parentIdx);
                var sid = sensorTree.data(idx, Sensors.SensorTreeModel.SensorId) || "";

                if (sid.startsWith("disk/") && sid.endsWith("/usedPercent") && !sid.startsWith("disk/all/")) {
                    var prefix = sid.slice(0, -"/usedPercent".length);
                    if (!seenDisk[prefix]) {
                        seenDisk[prefix] = true;
                        disks.push(prefix);
                    }
                } else if ((sid.startsWith("lmsensors/") || sid.startsWith("gpu/")) &&
                           /\/fan[0-9a-zA-Z_-]*$/i.test(sid)) {
                    if (!seenFan[sid]) {
                        seenFan[sid] = true;
                        fans.push(sid);
                    }
                } else if (!foundIp && sid.startsWith("network/") && sid.endsWith("/ipv4address") &&
                           !sid.startsWith("network/all/") && !sid.startsWith("network/lo/")) {
                    foundIp = sid;
                } else if (!foundBat && sid.startsWith("power/") && sid.endsWith("/chargePercentage")) {
                    foundBat = sid.slice(0, -"/chargePercentage".length);
                }

                if (depth < 2 && sensorTree.rowCount(idx) > 0) {
                    walk(idx, depth + 1);
                }
            }
        }

        walk(sensorTree.index(-1, -1), 0);

        // Retry once more if KSystemStats tree hasn't finished populating yet
        if (disks.length === 0 && !foundIp && discoveryTimer.interval < 4000) {
            discoveryTimer.interval = 4000;
            discoveryTimer.start();
            return;
        }

        fans.sort();
        root.discoveredDisks = disks.slice(0, 6);
        root.discoveredFans = fans.slice(0, 10);
        root.detectedIpSensor = foundIp;
        root.detectedBatteryPrefix = foundBat;
    }

    // --- On-demand KSystemStats Sensors ---
    Sensors.Sensor {
        id: sCpuUsage
        sensorId: "cpu/all/usage"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showCpu
        onValueChanged: root.cpuHistory = root.pushHistory(root.cpuHistory, value)
    }
    Sensors.Sensor {
        id: sCpuTemp
        sensorId: "cpu/all/averageTemperature"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showCpuTemp
    }
    Sensors.Sensor {
        id: sCpuFreq
        sensorId: "cpu/all/averageFrequency"
        updateRateLimit: 2000
        enabled: root.expanded
    }

    Sensors.Sensor {
        id: sRamPct
        sensorId: "memory/physical/usedPercent"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showRam
    }
    Sensors.Sensor {
        id: sRamUsed
        sensorId: "memory/physical/used"
        updateRateLimit: 1000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sRamTotal
        sensorId: "memory/physical/total"
        updateRateLimit: 10000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sRamFree
        sensorId: "memory/physical/free"
        updateRateLimit: 2000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sRamCache
        sensorId: "memory/physical/cache"
        updateRateLimit: 2000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sSwapPct
        sensorId: "memory/swap/usedPercent"
        updateRateLimit: 2000
        enabled: root.expanded || Plasmoid.configuration.showSwap
    }
    Sensors.Sensor {
        id: sSwapUsed
        sensorId: "memory/swap/used"
        updateRateLimit: 2000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sSwapTotal
        sensorId: "memory/swap/total"
        updateRateLimit: 10000
        enabled: root.expanded
    }

    Sensors.Sensor {
        id: sGpuName
        sensorId: "gpu/gpu0/name"
        updateRateLimit: 60000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sGpuUsage
        sensorId: "gpu/gpu0/usage"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showGpu
        onValueChanged: root.gpuHistory = root.pushHistory(root.gpuHistory, value)
    }
    Sensors.Sensor {
        id: sGpuTemp
        sensorId: "gpu/gpu0/temperature"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showGpuTemp
    }
    Sensors.Sensor {
        id: sGpuVramUsed
        sensorId: "gpu/gpu0/usedVram"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showVram
    }
    Sensors.Sensor {
        id: sGpuVramTotal
        sensorId: "gpu/gpu0/totalVram"
        updateRateLimit: 60000
        enabled: root.expanded || Plasmoid.configuration.showVram
    }
    Sensors.Sensor {
        id: sGpuPower
        sensorId: "gpu/gpu0/power"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showGpuPower
    }
    Sensors.Sensor {
        id: sGpuClock
        sensorId: "gpu/gpu0/coreFrequency"
        updateRateLimit: 2000
        enabled: root.expanded
    }

    Sensors.Sensor {
        id: sNetDown
        sensorId: "network/all/download"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showNet
        onValueChanged: root.netDownHistory = root.pushHistory(root.netDownHistory, value)
    }
    Sensors.Sensor {
        id: sNetUp
        sensorId: "network/all/upload"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showNet
        onValueChanged: root.netUpHistory = root.pushHistory(root.netUpHistory, value)
    }
    Sensors.Sensor {
        id: sNetTotalDown
        sensorId: "network/all/totalDownload"
        updateRateLimit: 2000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sNetTotalUp
        sensorId: "network/all/totalUpload"
        updateRateLimit: 2000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sNetIp
        sensorId: root.detectedIpSensor
        updateRateLimit: 15000
        enabled: root.expanded && root.detectedIpSensor.length > 0
    }

    Sensors.Sensor {
        id: sDiskRead
        sensorId: "disk/all/read"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showDiskIo
    }
    Sensors.Sensor {
        id: sDiskWrite
        sensorId: "disk/all/write"
        updateRateLimit: 1000
        enabled: root.expanded || Plasmoid.configuration.showDiskIo
    }
    Sensors.Sensor {
        id: sDiskAllPct
        sensorId: "disk/all/usedPercent"
        updateRateLimit: 5000
        enabled: root.expanded || Plasmoid.configuration.showDiskAll
    }
    Sensors.Sensor {
        id: sDiskAllUsed
        sensorId: "disk/all/used"
        updateRateLimit: 5000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sDiskAllFree
        sensorId: "disk/all/free"
        updateRateLimit: 5000
        enabled: root.expanded
    }
    Sensors.Sensor {
        id: sDiskAllTotal
        sensorId: "disk/all/total"
        updateRateLimit: 60000
        enabled: root.expanded
    }

    Sensors.Sensor {
        id: sBatPct
        sensorId: root.detectedBatteryPrefix.length > 0 ? (root.detectedBatteryPrefix + "/chargePercentage") : ""
        updateRateLimit: 5000
        enabled: root.detectedBatteryPrefix.length > 0 && (root.expanded || Plasmoid.configuration.showBattery)
    }
    Sensors.Sensor {
        id: sBatRate
        sensorId: root.detectedBatteryPrefix.length > 0 ? (root.detectedBatteryPrefix + "/chargeRate") : ""
        updateRateLimit: 5000
        enabled: root.detectedBatteryPrefix.length > 0 && root.expanded
    }

    Sensors.Sensor {
        id: sUptime
        sensorId: "os/system/uptime"
        updateRateLimit: 10000
        enabled: root.expanded || Plasmoid.configuration.showUptime
    }

    // --- Native KSysGuard Process Model (active ONLY while popup is expanded) ---
    Process.ProcessDataModel {
        id: procModel
        flatList: true
        enabled: root.expanded
        enabledAttributes: ["name", "usage", "memory"]
    }

    Timer {
        id: procTimer
        interval: 2000
        running: root.expanded
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshTopProcesses()
    }

    onExpandedChanged: {
        if (expanded) {
            root.discoverHardware();
            Qt.callLater(refreshTopProcesses);
        }
    }

    onTopModeChanged: refreshTopProcesses()

    function refreshTopProcesses() {
        var rows = procModel.rowCount();
        if (rows <= 0) {
            root.topProcesses = [];
            return;
        }
        var attrs = procModel.enabledAttributes;
        var nameCol = attrs.indexOf("name");
        var cpuCol = attrs.indexOf("usage");
        var memCol = attrs.indexOf("memory");
        if (nameCol < 0 || cpuCol < 0 || memCol < 0) return;

        var grouped = {};
        for (var r = 0; r < rows; r++) {
            var pname = procModel.data(procModel.index(r, nameCol), Process.ProcessDataModel.Value);
            var pcpu = Number(procModel.data(procModel.index(r, cpuCol), Process.ProcessDataModel.Value)) || 0;
            var pmem = Number(procModel.data(procModel.index(r, memCol), Process.ProcessDataModel.Value)) || 0;
            if (!pname || pname.length === 0) continue;
            if (!grouped[pname]) {
                grouped[pname] = { name: pname, cpu: 0, mem: 0 };
            }
            grouped[pname].cpu += pcpu;
            grouped[pname].mem += pmem;
        }

        var list = [];
        for (var k in grouped) {
            list.push(grouped[k]);
        }
        if (root.topMode === "cpu") {
            list.sort(function(a, b) { return b.cpu - a.cpu; });
        } else {
            list.sort(function(a, b) { return b.mem - a.mem; });
        }

        var top = [];
        for (var i = 0; i < Math.min(4, list.length); i++) {
            var item = list[i];
            var valStr = root.topMode === "cpu"
                ? item.cpu.toFixed(1) + "%"
                : root.fmtKiB(item.mem);
            top.push({ name: item.name, value: valStr });
        }
        root.topProcesses = top;
    }

    // --- Formatting & Subtle Alert Helpers ---
    function fmtPct(sensor) {
        var v = Number(sensor.value);
        if (isNaN(v)) return "0%";
        return Math.round(v) + "%";
    }

    function fmtTemp(sensor) {
        var v = Number(sensor.value);
        if (isNaN(v) || v <= 0) return "--°C";
        return Math.round(v) + "°C";
    }

    function fmtRate(bytesPerSec) {
        var b = Number(bytesPerSec);
        if (isNaN(b) || b < 0) return "0 K/s";
        if (b < 1024) return Math.round(b) + " B/s";
        if (b < 1024 * 1024) return (b / 1024).toFixed(b < 10240 ? 1 : 0) + " K/s";
        return (b / (1024 * 1024)).toFixed(1) + " M/s";
    }

    function fmtKiB(kib) {
        var k = Number(kib);
        if (isNaN(k) || k <= 0) return "0 MiB";
        if (k < 1024 * 1024) return Math.round(k / 1024) + " MiB";
        return (k / (1024 * 1024)).toFixed(2) + " GiB";
    }

    function fmtUptime(secs) {
        var s = Math.floor(Number(secs) || 0);
        if (s <= 0) return "--";
        var d = Math.floor(s / 86400);
        var h = Math.floor((s % 86400) / 3600);
        var m = Math.floor((s % 3600) / 60);
        if (d > 0) return d + "d " + h + "h";
        if (h > 0) return h + "h " + m + "m";
        return m + "m";
    }

    function fmtWatts(sensor) {
        var v = Number(sensor.value);
        if (isNaN(v) || v <= 0) return "-- W";
        return Math.round(v) + " W";
    }

    function clampRatio(val, maxVal) {
        var v = Number(val);
        var m = Number(maxVal);
        if (isNaN(v) || isNaN(m) || m <= 0) return 0;
        return Math.max(0, Math.min(1, v / m));
    }

    function usageColor(pct) {
        var v = Number(pct);
        if (isNaN(v)) return root.colText;
        if (v >= 95) return root.colCrit;
        if (v >= 88) return root.colWarn;
        return root.colText;
    }

    function barFillColor(ratio) {
        if (ratio >= 0.95) return root.colCrit;
        if (ratio >= 0.88) return root.colWarn;
        return root.colBarFill;
    }

    function tempColor(tempC) {
        var v = Number(tempC);
        if (isNaN(v)) return root.colText;
        if (v >= 88) return root.colCrit;
        if (v >= 80) return root.colWarn;
        return root.colText;
    }

    function shortDiskLabel(rawName) {
        var s = (rawName || "Disk").trim();
        // Strip localized suffixes if KSystemStats puts description in name
        if (s.length > 12) return s.slice(0, 12);
        return s;
    }

    function shortFanLabel(sensorId, sensorName) {
        var m = (sensorId || "").match(/\/(fan[0-9a-zA-Z_-]*)$/i);
        if (m) return m[1].toUpperCase();
        var s = (sensorName || "FAN").trim();
        return s.length > 10 ? s.slice(0, 10) : s;
    }

    function fmtRpm(sensor) {
        var v = Number(sensor.value);
        if (isNaN(v) || v <= 0) return "0 RPM";
        return Math.round(v) + " RPM";
    }

    // --- Compact Top-Bar Metric Item ---
    component BarMetric: RowLayout {
        property string label: ""
        property string val: ""
        property color valColor: root.colText
        spacing: 4
        Layout.alignment: Qt.AlignVCenter

        QQC2.Label {
            text: label
            visible: label.length > 0
            color: root.colLabel
            font.family: root.uiFont
            font.pixelSize: 11
            font.weight: Font.Medium
            Layout.alignment: Qt.AlignVCenter
        }
        QQC2.Label {
            text: val
            color: valColor
            font.family: root.uiFont
            font.pixelSize: 12
            font.weight: Font.Medium
            font.features: ({ "tnum": 1 })
            Layout.alignment: Qt.AlignVCenter
        }
    }

    // --- Minimal Graphite Sparkline Canvas ---
    component Sparkline: Canvas {
        id: spark
        property var series: []
        property var series2: []
        property real fixedMax: 100

        Layout.fillWidth: true
        Layout.leftMargin: 23
        Layout.rightMargin: 6
        height: 24

        onSeriesChanged: requestPaint()
        onSeries2Changed: requestPaint()
        onWidthChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            ctx.strokeStyle = "rgba(255, 255, 255, 0.06)";
            ctx.lineWidth = 1;
            ctx.beginPath();
            ctx.moveTo(0, height - 1);
            ctx.lineTo(width, height - 1);
            ctx.stroke();

            var s1 = series || [];
            var s2 = series2 || [];
            if (s1.length < 2 && s2.length < 2) return;

            var maxVal = fixedMax;
            if (maxVal <= 0) {
                maxVal = 1024;
                for (var i = 0; i < s1.length; i++) if (s1[i] > maxVal) maxVal = s1[i];
                for (var j = 0; j < s2.length; j++) if (s2[j] > maxVal) maxVal = s2[j];
            }

            function drawSeries(arr, strokeCol, fillCol) {
                if (arr.length < 2) return;
                var n = root.maxSamples;
                var step = width / Math.max(1, n - 1);
                var offset = (n - arr.length) * step;

                ctx.beginPath();
                for (var idx = 0; idx < arr.length; idx++) {
                    var x = offset + idx * step;
                    var ratio = Math.max(0, Math.min(1, arr[idx] / maxVal));
                    var y = (height - 2) - ratio * (height - 4);
                    if (idx === 0) ctx.moveTo(x, y);
                    else ctx.lineTo(x, y);
                }
                ctx.strokeStyle = strokeCol;
                ctx.lineWidth = 1.4;
                ctx.stroke();

                if (fillCol) {
                    ctx.lineTo(offset + (arr.length - 1) * step, height - 1);
                    ctx.lineTo(offset, height - 1);
                    ctx.closePath();
                    ctx.fillStyle = fillCol;
                    ctx.fill();
                }
            }

            if (s2.length >= 2) drawSeries(s2, root.colSparkLine2, null);
            if (s1.length >= 2) drawSeries(s1, root.colSparkLine, root.colSparkFill);
        }
    }

    // --- Reusable Toggle Row in Popover ---
    component ToggleRow: Rectangle {
        id: rowRoot
        property string title: ""
        property string valueText: ""
        property color valueColor: root.colText
        property string subText: ""
        property bool checked: false
        property real progress: -1
        signal toggled()

        Layout.fillWidth: true
        implicitHeight: rowCol.implicitHeight + 8
        radius: 6
        color: rowHover.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"

        MouseArea {
            id: rowHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: rowRoot.toggled()
        }

        ColumnLayout {
            id: rowCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    width: 15
                    height: 15
                    radius: 4
                    color: rowRoot.checked ? root.colCheckOn : "transparent"
                    border.width: 1
                    border.color: rowRoot.checked ? root.colCheckOn : "#636366"
                    Layout.alignment: Qt.AlignVCenter

                    QQC2.Label {
                        anchors.centerIn: parent
                        text: "✓"
                        visible: rowRoot.checked
                        color: "#1C1C1E"
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                QQC2.Label {
                    text: rowRoot.title
                    color: rowRoot.checked ? root.colText : root.colLabel
                    font.family: root.uiFont
                    font.pixelSize: 12
                    font.weight: rowRoot.checked ? Font.Medium : Font.Normal
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                QQC2.Label {
                    text: rowRoot.valueText
                    color: rowRoot.valueColor
                    font.family: root.uiFont
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }
            }

            Rectangle {
                visible: rowRoot.progress >= 0
                Layout.fillWidth: true
                Layout.leftMargin: 23
                height: 4
                radius: 2
                color: root.colBarBg

                Rectangle {
                    width: Math.max(2, parent.width * Math.max(0, Math.min(1, rowRoot.progress)))
                    height: parent.height
                    radius: 2
                    color: root.barFillColor(rowRoot.progress)
                }
            }

            QQC2.Label {
                visible: rowRoot.subText.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 23
                text: rowRoot.subText
                color: root.colMuted
                font.family: root.uiFont
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
    }

    component InfoLine: RowLayout {
        property string label: ""
        property string value: ""
        Layout.fillWidth: true
        Layout.leftMargin: 29
        Layout.rightMargin: 6

        QQC2.Label {
            text: label
            color: root.colMuted
            font.family: root.uiFont
            font.pixelSize: 11
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
        QQC2.Label {
            text: value
            color: "#D1D1D6"
            font.family: root.uiFont
            font.pixelSize: 11
            font.features: ({ "tnum": 1 })
        }
    }

    component SectionCard: Rectangle {
        id: card
        property string heading: ""
        default property alias content: cardCol.data

        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 14
        radius: 9
        color: root.colCardBg
        border.width: 1
        border.color: root.colCardBorder

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 7
            spacing: 3

            QQC2.Label {
                visible: card.heading.length > 0
                text: card.heading
                color: root.colLabel
                font.family: root.uiFont
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                Layout.leftMargin: 6
                Layout.bottomMargin: 1
            }
        }
    }

    // === TOP BAR VIEW ===
    compactRepresentation: Rectangle {
        id: compactBox
        Layout.minimumWidth: barRow.implicitWidth + 14
        Layout.preferredWidth: barRow.implicitWidth + 14
        Layout.maximumWidth: barRow.implicitWidth + 14
        Layout.fillHeight: true

        radius: 5
        color: barMouse.containsMouse || root.expanded ? Qt.rgba(1, 1, 1, 0.10) : "transparent"

        MouseArea {
            id: barMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }

        RowLayout {
            id: barRow
            anchors.centerIn: parent
            spacing: 10

            Kirigami.Icon {
                visible: !root.anyShownInBar
                source: "utilities-system-monitor-symbolic"
                implicitWidth: 16
                implicitHeight: 16
                color: root.colText
            }

            BarMetric {
                visible: Plasmoid.configuration.showCpu
                label: "CPU"
                val: root.fmtPct(sCpuUsage)
                valColor: root.usageColor(sCpuUsage.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showCpuTemp
                label: "CPU"
                val: root.fmtTemp(sCpuTemp)
                valColor: root.tempColor(sCpuTemp.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showRam
                label: "RAM"
                val: root.fmtPct(sRamPct)
                valColor: root.usageColor(sRamPct.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showSwap
                label: "SWP"
                val: root.fmtPct(sSwapPct)
            }
            BarMetric {
                visible: Plasmoid.configuration.showGpu && sGpuUsage.status === Sensors.Sensor.Ready
                label: "GPU"
                val: root.fmtPct(sGpuUsage)
                valColor: root.usageColor(sGpuUsage.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showGpuTemp && sGpuTemp.status === Sensors.Sensor.Ready
                label: "Temp"
                val: root.fmtTemp(sGpuTemp)
                valColor: root.tempColor(sGpuTemp.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showVram && sGpuVramUsed.status === Sensors.Sensor.Ready
                label: "VRAM"
                val: sGpuVramUsed.formattedValue
            }
            BarMetric {
                visible: Plasmoid.configuration.showGpuPower && sGpuPower.status === Sensors.Sensor.Ready
                label: "GPU"
                val: root.fmtWatts(sGpuPower)
            }
            BarMetric {
                visible: Plasmoid.configuration.showGpuFan && root.nvidiaFanAvailable
                label: "GFAN"
                val: root.nvidiaFanPct + "%"
            }
            BarMetric {
                visible: Plasmoid.configuration.showNet
                label: "↓"
                val: root.fmtRate(sNetDown.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showNet
                label: "↑"
                val: root.fmtRate(sNetUp.value)
            }
            BarMetric {
                visible: Plasmoid.configuration.showDiskIo
                label: "I/O"
                val: root.fmtRate((Number(sDiskRead.value) || 0) + (Number(sDiskWrite.value) || 0))
            }
            BarMetric {
                visible: Plasmoid.configuration.showDiskAll
                label: "DSK"
                val: root.fmtPct(sDiskAllPct)
                valColor: root.usageColor(sDiskAllPct.value)
            }

            // Dynamic pinned individual disks
            Repeater {
                model: Plasmoid.configuration.pinnedDiskIds || []
                BarMetric {
                    id: dynDiskBar
                    Sensors.Sensor {
                        id: barDiskName
                        sensorId: modelData + "/name"
                        updateRateLimit: 60000
                        enabled: true
                    }
                    Sensors.Sensor {
                        id: barDiskPct
                        sensorId: modelData + "/usedPercent"
                        updateRateLimit: 5000
                        enabled: true
                    }
                    visible: barDiskPct.status === Sensors.Sensor.Ready
                    label: root.shortDiskLabel(barDiskName.formattedValue)
                    val: root.fmtPct(barDiskPct)
                    valColor: root.usageColor(barDiskPct.value)
                }
            }

            // Dynamic pinned individual fans
            Repeater {
                model: Plasmoid.configuration.pinnedFanIds || []
                BarMetric {
                    Sensors.Sensor {
                        id: barFanSensor
                        sensorId: modelData
                        updateRateLimit: 2000
                        enabled: true
                    }
                    visible: barFanSensor.status === Sensors.Sensor.Ready && Number(barFanSensor.value) > 0
                    label: root.shortFanLabel(modelData, barFanSensor.shortName)
                    val: root.fmtRpm(barFanSensor)
                }
            }

            BarMetric {
                visible: Plasmoid.configuration.showBattery && root.detectedBatteryPrefix.length > 0
                label: "BAT"
                val: root.fmtPct(sBatPct)
            }
            BarMetric {
                visible: Plasmoid.configuration.showUptime
                label: "Up"
                val: root.fmtUptime(sUptime.value)
            }
        }
    }

    // === DETAILED POPOVER ===
    fullRepresentation: Item {
        Layout.minimumWidth: 365
        Layout.preferredWidth: 375
        Layout.maximumWidth: 390
        Layout.minimumHeight: Math.min(scrollCol.implicitHeight + 24, 620)
        Layout.preferredHeight: Math.min(scrollCol.implicitHeight + 24, 780)

        QQC2.ScrollView {
            anchors.fill: parent
            contentWidth: availableWidth
            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

            ColumnLayout {
                id: scrollCol
                width: parent.width - 20
                x: 10
                y: 10
                spacing: 7

                // Header + Pin Toggle
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        QQC2.Label {
                            text: "MacStats Monitor"
                            color: root.colText
                            font.family: root.uiFont
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        QQC2.Label {
                            text: "Check ✓ to show/hide metrics on the top bar"
                            color: root.colMuted
                            font.family: root.uiFont
                            font.pixelSize: 11
                        }
                    }

                    Rectangle {
                        implicitWidth: pinRow.implicitWidth + 14
                        implicitHeight: 24
                        radius: 6
                        color: root.pinned ? "#8E8E93" : (pinMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05))
                        border.width: 1
                        border.color: root.pinned ? "#8E8E93" : root.colCardBorder

                        MouseArea {
                            id: pinMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.pinned = !root.pinned
                        }

                        RowLayout {
                            id: pinRow
                            anchors.centerIn: parent
                            spacing: 4
                            Kirigami.Icon {
                                source: "window-pin"
                                implicitWidth: 12
                                implicitHeight: 12
                                color: root.pinned ? "#1C1C1E" : root.colText
                            }
                            QQC2.Label {
                                text: root.pinned ? "Pinned" : "Pin"
                                color: root.pinned ? "#1C1C1E" : root.colText
                                font.family: root.uiFont
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                    }
                }

                // CPU Card
                SectionCard {
                    heading: "CPU"

                    ToggleRow {
                        title: "CPU Usage"
                        valueText: sCpuUsage.formattedValue
                        valueColor: root.usageColor(sCpuUsage.value)
                        progress: root.clampRatio(sCpuUsage.value, 100)
                        checked: Plasmoid.configuration.showCpu
                        onToggled: Plasmoid.configuration.showCpu = !Plasmoid.configuration.showCpu
                    }
                    Sparkline {
                        series: root.cpuHistory
                        fixedMax: 100
                    }
                    ToggleRow {
                        title: "CPU Temperature"
                        valueText: sCpuTemp.formattedValue
                        valueColor: root.tempColor(sCpuTemp.value)
                        checked: Plasmoid.configuration.showCpuTemp
                        onToggled: Plasmoid.configuration.showCpuTemp = !Plasmoid.configuration.showCpuTemp
                    }
                    InfoLine {
                        label: "Average Frequency"
                        value: sCpuFreq.formattedValue
                    }
                }

                // RAM & Swap Card
                SectionCard {
                    heading: "MEMORY (RAM & SWAP)"

                    ToggleRow {
                        title: "Memory Usage"
                        valueText: sRamPct.formattedValue
                        valueColor: root.usageColor(sRamPct.value)
                        subText: sRamUsed.formattedValue + " used of " + sRamTotal.formattedValue
                        progress: root.clampRatio(sRamPct.value, 100)
                        checked: Plasmoid.configuration.showRam
                        onToggled: Plasmoid.configuration.showRam = !Plasmoid.configuration.showRam
                    }
                    InfoLine {
                        label: "Free / Cache"
                        value: sRamFree.formattedValue + " / " + sRamCache.formattedValue
                    }
                    ToggleRow {
                        title: "Swap"
                        valueText: sSwapPct.formattedValue
                        subText: sSwapUsed.formattedValue + " of " + sSwapTotal.formattedValue
                        checked: Plasmoid.configuration.showSwap
                        onToggled: Plasmoid.configuration.showSwap = !Plasmoid.configuration.showSwap
                    }
                }

                // GPU Card (auto-hidden on systems without GPU telemetry)
                SectionCard {
                    visible: sGpuUsage.status === Sensors.Sensor.Ready || sGpuTemp.status === Sensors.Sensor.Ready
                    heading: sGpuName.formattedValue ? ("GPU — " + sGpuName.formattedValue.toUpperCase()) : "GPU"

                    ToggleRow {
                        title: "GPU Usage"
                        valueText: sGpuUsage.formattedValue
                        valueColor: root.usageColor(sGpuUsage.value)
                        progress: root.clampRatio(sGpuUsage.value, 100)
                        checked: Plasmoid.configuration.showGpu
                        onToggled: Plasmoid.configuration.showGpu = !Plasmoid.configuration.showGpu
                    }
                    Sparkline {
                        series: root.gpuHistory
                        fixedMax: 100
                    }
                    ToggleRow {
                        visible: sGpuTemp.status === Sensors.Sensor.Ready
                        title: "GPU Temperature"
                        valueText: sGpuTemp.formattedValue
                        valueColor: root.tempColor(sGpuTemp.value)
                        checked: Plasmoid.configuration.showGpuTemp
                        onToggled: Plasmoid.configuration.showGpuTemp = !Plasmoid.configuration.showGpuTemp
                    }
                    ToggleRow {
                        visible: sGpuVramUsed.status === Sensors.Sensor.Ready
                        title: "Video Memory (VRAM)"
                        valueText: sGpuVramUsed.formattedValue + " / " + sGpuVramTotal.formattedValue
                        progress: root.clampRatio(sGpuVramUsed.value, sGpuVramTotal.value)
                        checked: Plasmoid.configuration.showVram
                        onToggled: Plasmoid.configuration.showVram = !Plasmoid.configuration.showVram
                    }
                    ToggleRow {
                        visible: sGpuPower.status === Sensors.Sensor.Ready
                        title: "GPU Power Draw"
                        valueText: sGpuPower.formattedValue
                        subText: sGpuClock.formattedValue ? ("Core Clock: " + sGpuClock.formattedValue) : ""
                        checked: Plasmoid.configuration.showGpuPower
                        onToggled: Plasmoid.configuration.showGpuPower = !Plasmoid.configuration.showGpuPower
                    }
                    ToggleRow {
                        visible: root.nvidiaFanAvailable
                        title: "GPU Fan Speed"
                        valueText: root.nvidiaFanPct + "%"
                        progress: root.clampRatio(root.nvidiaFanPct, 100)
                        checked: Plasmoid.configuration.showGpuFan
                        onToggled: Plasmoid.configuration.showGpuFan = !Plasmoid.configuration.showGpuFan
                    }
                }

                // Network Card
                SectionCard {
                    heading: "NETWORK"

                    ToggleRow {
                        title: "Live Traffic (↓ / ↑)"
                        valueText: "↓ " + root.fmtRate(sNetDown.value) + "  ↑ " + root.fmtRate(sNetUp.value)
                        checked: Plasmoid.configuration.showNet
                        onToggled: Plasmoid.configuration.showNet = !Plasmoid.configuration.showNet
                    }
                    Sparkline {
                        series: root.netDownHistory
                        series2: root.netUpHistory
                        fixedMax: 0
                    }
                    InfoLine {
                        label: "Session Total (↓ / ↑)"
                        value: sNetTotalDown.formattedValue + " / " + sNetTotalUp.formattedValue
                    }
                    InfoLine {
                        visible: sNetIp.formattedValue.length > 0
                        label: "Local IP"
                        value: sNetIp.formattedValue
                    }
                }

                // Storage Card (auto-discovered drives + total + I/O)
                SectionCard {
                    heading: "STORAGE"

                    ToggleRow {
                        title: "Disk Activity (I/O)"
                        valueText: "R " + root.fmtRate(sDiskRead.value) + "  W " + root.fmtRate(sDiskWrite.value)
                        checked: Plasmoid.configuration.showDiskIo
                        onToggled: Plasmoid.configuration.showDiskIo = !Plasmoid.configuration.showDiskIo
                    }

                    Repeater {
                        model: root.discoveredDisks
                        ToggleRow {
                            id: diskRow
                            Sensors.Sensor { id: dName; sensorId: modelData + "/name"; updateRateLimit: 60000; enabled: root.expanded }
                            Sensors.Sensor { id: dPct; sensorId: modelData + "/usedPercent"; updateRateLimit: 5000; enabled: root.expanded }
                            Sensors.Sensor { id: dUsed; sensorId: modelData + "/used"; updateRateLimit: 5000; enabled: root.expanded }
                            Sensors.Sensor { id: dFree; sensorId: modelData + "/free"; updateRateLimit: 5000; enabled: root.expanded }
                            Sensors.Sensor { id: dTotal; sensorId: modelData + "/total"; updateRateLimit: 60000; enabled: root.expanded }

                            // Hide tiny boot partitions (< 5 GiB) and unmounted/empty containers (0% + 0 used)
                            visible: dTotal.status === Sensors.Sensor.Ready &&
                                     Number(dTotal.value) > 5368709120 &&
                                     Number(dUsed.value) > 0
                            title: dName.formattedValue || modelData
                            valueText: dPct.formattedValue
                            valueColor: root.usageColor(dPct.value)
                            subText: dUsed.formattedValue + " used • " + dFree.formattedValue + " free of " + dTotal.formattedValue
                            progress: root.clampRatio(dPct.value, 100)
                            checked: root.isDiskPinned(modelData)
                            onToggled: root.toggleDiskPin(modelData)
                        }
                    }

                    ToggleRow {
                        title: "All Drives (Combined)"
                        valueText: sDiskAllPct.formattedValue
                        valueColor: root.usageColor(sDiskAllPct.value)
                        subText: sDiskAllUsed.formattedValue + " used • " + sDiskAllFree.formattedValue + " free of " + sDiskAllTotal.formattedValue
                        progress: root.clampRatio(sDiskAllPct.value, 100)
                        checked: Plasmoid.configuration.showDiskAll
                        onToggled: Plasmoid.configuration.showDiskAll = !Plasmoid.configuration.showDiskAll
                    }
                }

                // Fans Card (auto-discovered RPM fans via lm-sensors / KSystemStats)
                SectionCard {
                    visible: root.discoveredFans.length > 0
                    heading: "FANS"

                    Repeater {
                        model: root.discoveredFans
                        ToggleRow {
                            Sensors.Sensor {
                                id: fSensor
                                sensorId: modelData
                                updateRateLimit: 2000
                                enabled: root.expanded
                            }
                            visible: fSensor.status === Sensors.Sensor.Ready && Number(fSensor.value) > 0
                            title: fSensor.name || root.shortFanLabel(modelData, "")
                            valueText: root.fmtRpm(fSensor)
                            progress: root.clampRatio(fSensor.value, 3000)
                            checked: root.isFanPinned(modelData)
                            onToggled: root.toggleFanPin(modelData)
                        }
                    }
                }

                // Battery Card (auto-shown only on laptops)
                SectionCard {
                    visible: root.detectedBatteryPrefix.length > 0
                    heading: "BATTERY"

                    ToggleRow {
                        title: "Battery Charge"
                        valueText: sBatPct.formattedValue
                        subText: sBatRate.formattedValue ? ("Rate: " + sBatRate.formattedValue) : ""
                        progress: root.clampRatio(sBatPct.value, 100)
                        checked: Plasmoid.configuration.showBattery
                        onToggled: Plasmoid.configuration.showBattery = !Plasmoid.configuration.showBattery
                    }
                }

                // Top Processes Card
                SectionCard {
                    heading: ""

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.rightMargin: 6
                        Layout.bottomMargin: 2

                        QQC2.Label {
                            text: "TOP PROCESSES"
                            color: root.colLabel
                            font.family: root.uiFont
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.6
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            spacing: 4
                            Repeater {
                                model: [
                                    { id: "cpu", label: "CPU" },
                                    { id: "ram", label: "RAM" }
                                ]
                                Rectangle {
                                    implicitWidth: segLbl.implicitWidth + 12
                                    implicitHeight: 19
                                    radius: 4
                                    color: root.topMode === modelData.id ? "#8E8E93" : Qt.rgba(1, 1, 1, 0.06)

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.topMode = modelData.id
                                    }

                                    QQC2.Label {
                                        id: segLbl
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: root.topMode === modelData.id ? "#1C1C1E" : root.colLabel
                                        font.family: root.uiFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                    }

                    Repeater {
                        model: root.topProcesses
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            QQC2.Label {
                                text: modelData.name
                                color: "#D1D1D6"
                                font.family: root.uiFont
                                font.pixelSize: 11
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                            QQC2.Label {
                                text: modelData.value
                                color: root.colText
                                font.family: root.uiFont
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }

                    QQC2.Label {
                        visible: root.topProcesses.length === 0
                        Layout.leftMargin: 8
                        text: "Loading processes..."
                        color: root.colMuted
                        font.family: root.uiFont
                        font.pixelSize: 11
                    }
                }

                // System / Uptime Card
                SectionCard {
                    heading: "SYSTEM"

                    ToggleRow {
                        title: "System Uptime"
                        valueText: root.fmtUptime(sUptime.value)
                        checked: Plasmoid.configuration.showUptime
                        onToggled: Plasmoid.configuration.showUptime = !Plasmoid.configuration.showUptime
                    }
                }

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    Layout.bottomMargin: 4
                    horizontalAlignment: Text.AlignHCenter
                    text: "Tip: Press Meta + Esc for full System Monitor"
                    color: root.colMuted
                    font.family: root.uiFont
                    font.pixelSize: 10
                }
            }
        }
    }
}
