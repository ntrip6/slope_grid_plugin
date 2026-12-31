import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.qfield
import org.qgis
import Theme

import "slope_math.js" as SlopeMath

Item {
    id: plugin

    property var mainWindow: iface.mainWindow()
    property var mapCanvas: iface.mapCanvas()
    property var positionSource: iface.findItemByObjectName('positionSource')
    property var dashBoard: iface.findItemByObjectName('dashBoard')

    property string pickTarget: ""          // "" | "A" | "B"
    property var computedPoints: []
    property var lastFrame: null
    property string lastError: ""
    property string statusText: "Set Point A and Point B to start."
    property string zMode: "dem"            // "dem" | "gnss" | "manual"
    property var rasterLayerNames: []
    property string selectedDemName: ""

    // Single reusable top-level ExpressionEvaluator
    ExpressionEvaluator {
        id: demEvaluator
        mode: ExpressionEvaluator.ExpressionMode
        project: qgisProject
    }

    Component.onCompleted: {
        iface.addItemToPluginsToolbar(pluginButton)
        refreshRasterLayers()
    }

    function refreshRasterLayers() {
        var names = []
        // Use ProjectUtils.mapLayers(qgisProject) if available; fallback to property
        var layers = (typeof ProjectUtils !== "undefined" && ProjectUtils.mapLayers)
            ? ProjectUtils.mapLayers(qgisProject)
            : (qgisProject ? qgisProject.mapLayers : null)

        if (layers) {
            for (var key in layers) {
                var lyr = layers[key]
                if (lyr && lyr.type === Qgis.LayerType.Raster) {
                    names.push(lyr.name)
                }
            }
        }
        rasterLayerNames = names

        // Preserve user's previously selected DEM if it still exists
        var prevIdx = names.indexOf(selectedDemName)
        if (prevIdx >= 0) {
            demCombo.currentIndex = prevIdx
        } else if (names.length > 0) {
            demCombo.currentIndex = 0
            selectedDemName = names[0]
        }
    }

    function isGeographicCrs() {
        var crs = mapCanvas.mapSettings.destinationCrs
        return crs && crs.isGeographic === true
    }

    function sampleDem(layerName, x, y) {
        if (!layerName) return null
        var safe = layerName.replace(/'/g, "''")
        demEvaluator.expressionText =
            "raster_value('" + safe + "', 1, " +
            "transform(make_point(" + x + "," + y + "), @project_crs, layer_property('" + safe + "','crs')))"
        var res = demEvaluator.evaluate()
        if (res === null || res === undefined || res === "") return null
        var n = Number(res)
        return isNaN(n) ? null : n
    }

    function getCurrentGnssPoint() {
        if (!positionSource || !positionSource.active) {
            mainWindow.displayToast("GNSS is not active.")
            return null
        }
        var info = positionSource.positionInformation
        if (!info || !info.latitudeValid || !info.longitudeValid) {
            mainWindow.displayToast("No valid GNSS fix yet.")
            return null
        }
        var proj = positionSource.projectedPosition
        if (!proj) {
            mainWindow.displayToast("Projected GNSS position unavailable.")
            return null
        }
        return {
            x: proj.x,
            y: proj.y,
            z: info.elevationValid ? info.elevation : null
        }
    }

    function applyPoint(target, x, y, gnssZ, fromMapTap) {
        if (fromMapTap && zMode === "gnss") {
            mainWindow.displayToast("Tap Map has no GNSS Z. Switch to DEM/Manual or use GNSS button.")
        }

        var demName = (zMode === "dem" && demCombo.currentIndex >= 0 && rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex] : ""
        var manualVal = (target === "A") ? zAField.text : zBField.text
        var zRes = SlopeMath.resolvePointZ(x, y, zMode, demName, gnssZ, manualVal, sampleDem)

        if (target === "A") {
            xAField.text = x.toFixed(3)
            yAField.text = y.toFixed(3)
            if (zMode !== "manual") {
                // Clear stale Z if lookup failed
                zAField.text = (zRes.z !== null) ? zRes.z.toFixed(3) : ""
            }
            zASrcLabel.text = zRes.src
        } else {
            xBField.text = x.toFixed(3)
            yBField.text = y.toFixed(3)
            if (zMode !== "manual") {
                zBField.text = (zRes.z !== null) ? zRes.z.toFixed(3) : ""
            }
            zBSrcLabel.text = zRes.src
        }
        updateFrameSummary()
    }

    function readPoint(target) {
        var x = SlopeMath.parseNum(target === "A" ? xAField.text : xBField.text, NaN)
        var y = SlopeMath.parseNum(target === "A" ? yAField.text : yBField.text, NaN)
        var z = SlopeMath.parseNum(target === "A" ? zAField.text : zBField.text, null)
        if (isNaN(x) || isNaN(y)) return null
        return { x: x, y: y, z: z }
    }

    function updateFrameSummary() {
        if (isGeographicCrs()) {
            statusText = "ERROR: Project CRS is geographic (decimal degrees). This plugin requires a projected CRS (UTM, US feet, etc.)."
            lastFrame = null
            return
        }
        var a = readPoint("A")
        var b = readPoint("B")
        if (!a || !b) {
            statusText = "Enter valid X, Y for both A and B."
            lastFrame = null
            return
        }
        var frame = SlopeMath.buildFrame(a, b)
        if (!frame) {
            statusText = "A and B must be different points."
            lastFrame = null
            return
        }
        lastFrame = frame
        statusText = "Az: " + frame.azimuthDeg.toFixed(1) + "°"
            + " | Horiz A→B: " + frame.horizAB.toFixed(2)
            + (frame.hasZ
                ? " | Slope A→B: " + frame.slopeAB.toFixed(2) + " ("
                  + frame.slopeDeg.toFixed(1) + "°, " + frame.slopePct.toFixed(1) + "%)"
                : " | No Z (2D Horizontal mode)")

        // Auto-fill map view extent
        var sx = SlopeMath.parseNum(spacingXField.text, 20)
        var sy = SlopeMath.parseNum(spacingYField.text, 20)
        var res = SlopeMath.computeMaxFromExtent(
            a, b, mapCanvas.mapSettings.extent,
            sx, sy, useSlopeCheck.checked
        )
        if (res) {
            maxXField.text = res.maxX.toFixed(2)
            maxYField.text = res.maxY.toFixed(2)
        }
    }

    function runGenerate() {
        if (isGeographicCrs()) {
            mainWindow.displayToast("Cannot generate grid in geographic (decimal degree) CRS. Switch to a projected CRS (UTM, US feet, etc.).")
            return
        }
        var a = readPoint("A")
        var b = readPoint("B")
        if (!a || !b) {
            mainWindow.displayToast("Set Point A and Point B first.")
            return
        }
        var demName = (zMode === "dem" && demCombo.currentIndex >= 0 && rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex] : ""

        var res = SlopeMath.generateGrid({
            a: a,
            b: b,
            spacingX: spacingXField.text,
            spacingY: spacingYField.text,
            maxX: maxXField.text,
            maxY: maxYField.text,
            useSlopeY: useSlopeCheck.checked,
            zMode: zMode,
            demLayerName: demName
        }, sampleDem)

        if (res.error) {
            computedPoints = []
            lastError = res.error
            mainWindow.displayToast(res.error)
            return
        }
        lastError = ""
        computedPoints = res.points
        lastFrame = res.frame
        mainWindow.displayToast("Generated " + computedPoints.length + " grid points.")
    }

    function copyCsvToClipboard() {
        if (computedPoints.length === 0) {
            mainWindow.displayToast("No grid points to copy.")
            return
        }
        clipboardHelper.text = SlopeMath.toCsv(computedPoints)
        clipboardHelper.selectAll()
        clipboardHelper.copy()
        mainWindow.displayToast("Copied " + computedPoints.length + " points as CSV.")
    }

    // Writes to the currently selected active Point layer (no on-the-fly GPKG creation).
    // Test console output for any TypeError on your exact QField version.
    function saveToActiveLayer() {
        if (lastError !== "" || computedPoints.length === 0) {
            mainWindow.displayToast("Generate a valid grid first.")
            return
        }
        var layer = dashBoard ? dashBoard.activeLayer : null
        if (!layer || layer.type !== Qgis.LayerType.Vector || layer.geometryType !== Qgis.GeometryType.Point) {
            mainWindow.displayToast("Select an editable Point layer as Active Layer first.")
            return
        }

        layer.startEditing()
        var saved = 0

        for (var i = 0; i < computedPoints.length; i++) {
            var p = computedPoints[i]
            var wkt = (p.z !== null && !isNaN(p.z))
                ? "POINT Z (" + p.x + " " + p.y + " " + p.z + ")"
                : "POINT (" + p.x + " " + p.y + ")"

            var geom = GeometryUtils.createGeometryFromWkt(wkt)
            var feat = FeatureUtils.createFeature(layer, geom)

            if (LayerUtils.addFeature(layer, feat)) {
                saved++
            }
        }

        if (layer.commitChanges()) {
            mapCanvas.refresh()
            mainWindow.displayToast("Saved " + saved + " points to " + layer.name)
        } else {
            layer.rollBack()
            mainWindow.displayToast("Failed to save features to " + layer.name)
        }
    }

    TextEdit { id: clipboardHelper; visible: false }

    // Note: verify whether your QField build emits screen or map coords on mapCanvas.onClicked
    Connections {
        target: mapCanvas
        enabled: pickTarget !== ""
        function onClicked(point, type) {
            var mapPt = mapCanvas.mapSettings.screenToCoordinate(point)
            var t = pickTarget
            pickTarget = ""
            pluginDialog.open()
            applyPoint(t, mapPt.x, mapPt.y, null, true)
            mainWindow.displayToast("Picked Point " + t + " from map.")
        }
    }

    QfToolButton {
        id: pluginButton
        // Ship your own icon.svg next to main.qml
        iconSource: "icon.svg"
        iconColor: Theme.mainTextColor
        bgcolor: Theme.darkGray
        round: true
        onClicked: {
            refreshRasterLayers()
            pluginDialog.visible ? pluginDialog.close() : pluginDialog.open()
        }
    }

    Dialog {
        id: pluginDialog
        parent: mainWindow.contentItem
        title: "Slope-Grid Layout (Current CRS)"
        modal: false
        closePolicy: Popup.CloseOnEscape
        width: Math.min(parent.width - 20, 440)
        height: Math.min(parent.height - 40, 720)
        x: (parent.width - width) / 2
        y: 20

        background: Rectangle {
            color: Theme.mainBackgroundColor
            radius: 6
            border.color: Theme.controlBorderColor
            border.width: 1
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ColumnLayout {
                    width: pluginDialog.availableWidth
                    spacing: 8

                    GroupBox {
                        title: "Z Elevation Source"
                        Layout.fillWidth: true
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                RadioButton { text: "DEM / LiDAR"; checked: zMode === "dem"; onToggled: if (checked) zMode = "dem" }
                                RadioButton { text: "GNSS Z"; checked: zMode === "gnss"; onToggled: if (checked) zMode = "gnss" }
                                RadioButton { text: "Manual"; checked: zMode === "manual"; onToggled: if (checked) zMode = "manual" }
                            }
                            ComboBox {
                                id: demCombo
                                Layout.fillWidth: true
                                visible: zMode === "dem"
                                model: rasterLayerNames.length > 0 ? rasterLayerNames : ["(No raster layers)"]
                                enabled: rasterLayerNames.length > 0
                                onActivated: selectedDemName = currentText
                            }
                        }
                    }

                    GroupBox {
                        title: "Point A — Origin (0,0) / Top of Left Edge"
                        Layout.fillWidth: true
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Button {
                                    text: "GNSS"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        var g = getCurrentGnssPoint()
                                        if (g) applyPoint("A", g.x, g.y, g.z, false)
                                    }
                                }
                                Button {
                                    text: "Tap Map"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        pickTarget = "A"
                                        pluginDialog.close()
                                        mainWindow.displayToast("Tap map to set Point A")
                                    }
                                }
                                Label { id: zASrcLabel; text: ""; font.pixelSize: 11; color: Theme.secondaryTextColor }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                TextField { id: xAField; placeholderText: "X (East)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                                TextField { id: yAField; placeholderText: "Y (North)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                                TextField { id: zAField; placeholderText: "Z (Elev)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                            }
                        }
                    }

                    GroupBox {
                        title: "Point B — Far End of Left Edge (Defines Slope)"
                        Layout.fillWidth: true
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Button {
                                    text: "GNSS"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        var g = getCurrentGnssPoint()
                                        if (g) applyPoint("B", g.x, g.y, g.z, false)
                                    }
                                }
                                Button {
                                    text: "Tap Map"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        pickTarget = "B"
                                        pluginDialog.close()
                                        mainWindow.displayToast("Tap map to set Point B")
                                    }
                                }
                                Label { id: zBSrcLabel; text: ""; font.pixelSize: 11; color: Theme.secondaryTextColor }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                TextField { id: xBField; placeholderText: "X (East)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                                TextField { id: yBField; placeholderText: "Y (North)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                                TextField { id: zBField; placeholderText: "Z (Elev)"; Layout.fillWidth: true; onEditingFinished: updateFrameSummary() }
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: statusText
                        font.bold: true
                        font.pixelSize: 12
                    }

                    GroupBox {
                        title: "Grid Spacing & Extent (Right of A→B)"
                        Layout.fillWidth: true
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Label { text: "Spacing X:"; Layout.preferredWidth: 72 }
                                TextField { id: spacingXField; text: "20"; Layout.fillWidth: true }
                                Label { text: "Spacing Y:"; Layout.preferredWidth: 72 }
                                TextField { id: spacingYField; text: "20"; Layout.fillWidth: true }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Label { text: "Max X:"; Layout.preferredWidth: 72 }
                                TextField { id: maxXField; text: "100"; Layout.fillWidth: true }
                                Label { text: "Max Y:"; Layout.preferredWidth: 72 }
                                TextField { id: maxYField; text: "100"; Layout.fillWidth: true }
                            }
                            CheckBox {
                                id: useSlopeCheck
                                checked: true
                                text: "Use slope distance along A→B (local Y)"
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Button {
                                    text: "Use A→B Length"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        updateFrameSummary()
                                        if (lastFrame) {
                                            var len = useSlopeCheck.checked && lastFrame.hasZ
                                                ? lastFrame.slopeAB : lastFrame.horizAB
                                            maxYField.text = len.toFixed(2)
                                        }
                                    }
                                }
                                Button {
                                    text: "Fill Map View"
                                    Layout.fillWidth: true
                                    onClicked: {
                                        var a = readPoint("A")
                                        var b = readPoint("B")
                                        if (!a || !b) {
                                            mainWindow.displayToast("Set A and B first.")
                                            return
                                        }
                                        var sx = SlopeMath.parseNum(spacingXField.text, 20)
                                        var sy = SlopeMath.parseNum(spacingYField.text, 20)
                                        var res = SlopeMath.computeMaxFromExtent(
                                            a, b, mapCanvas.mapSettings.extent,
                                            sx, sy, useSlopeCheck.checked
                                        )
                                        if (res) {
                                            maxXField.text = res.maxX.toFixed(2)
                                            maxYField.text = res.maxY.toFixed(2)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Button { text: "Generate"; highlighted: true; Layout.fillWidth: true; onClicked: runGenerate() }
                        Button { text: "Save Active"; Layout.fillWidth: true; onClicked: saveToActiveLayer() }
                        Button { text: "Copy CSV"; Layout.fillWidth: true; onClicked: copyCsvToClipboard() }
                    }

                    // Capped text preview (avoids nested scrolling issues on touch screens)
                    GroupBox {
                        title: "Preview (" + computedPoints.length + " points"
                               + (computedPoints.length > 20 ? ", showing first 20" : "") + ")"
                        Layout.fillWidth: true
                        Column {
                            width: parent.width
                            spacing: 2
                            Repeater {
                                model: Math.min(computedPoints.length, 20)
                                RowLayout {
                                    width: parent.width
                                    property var p: computedPoints[index]
                                    Label { text: p.id; Layout.preferredWidth: 74; font.pixelSize: 11 }
                                    Label { text: p.x.toFixed(2); Layout.fillWidth: true; font.pixelSize: 11 }
                                    Label { text: p.y.toFixed(2); Layout.fillWidth: true; font.pixelSize: 11 }
                                    Label { text: p.z !== null ? p.z.toFixed(2) : "-"; Layout.preferredWidth: 58; font.pixelSize: 11 }
                                    Label { text: p.z_src; Layout.preferredWidth: 52; font.pixelSize: 10; color: Theme.secondaryTextColor }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}