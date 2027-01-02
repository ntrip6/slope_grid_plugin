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
    property var positionSource: iface.findItemByObjectName("positionSource")
    property var dashBoard: iface.findItemByObjectName("dashBoard")

    property string pickTarget: ""
    property bool detailsExpanded: false
    property var computedPoints: []
    property var lastFrame: null
    property string lastError: ""
    property string statusText: "Set Point A and Point B to start."
    property string zMode: "dem" // "dem" | "gnss" | "manual"
    property var rasterLayerNames: []
    property string selectedDemName: ""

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
        var layers = (typeof ProjectUtils !== "undefined" && ProjectUtils.mapLayers)
            ? ProjectUtils.mapLayers(qgisProject)
            : (qgisProject ? qgisProject.mapLayers : null)

        if (layers) {
            for (var key in layers) {
                var layer = layers[key]
                if (layer && layer.type === Qgis.LayerType.Raster)
                    names.push(layer.name)
            }
        }

        rasterLayerNames = names

        var previousIndex = names.indexOf(selectedDemName)
        if (previousIndex >= 0) {
            demCombo.currentIndex = previousIndex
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
        if (!layerName)
            return null

        var safeName = layerName.replace(/'/g, "''")
        demEvaluator.expressionText =
            "raster_value('" + safeName + "', 1, " +
            "transform(make_point(" + x + "," + y + "), @project_crs, " +
            "layer_property('" + safeName + "','crs')))"

        var result = demEvaluator.evaluate()
        if (result === null || result === undefined || result === "")
            return null

        var number = Number(result)
        return isNaN(number) ? null : number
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

        var projected = positionSource.projectedPosition
        if (!projected) {
            mainWindow.displayToast("Projected GNSS position unavailable.")
            return null
        }

        return {
            x: projected.x,
            y: projected.y,
            z: info.elevationValid ? info.elevation : null
        }
    }

    function applyPoint(target, x, y, gnssZ, fromMapTap) {
        if (fromMapTap && zMode === "gnss") {
            mainWindow.displayToast(
                "Tap Map has no GNSS Z. Switch to DEM/Manual or use GNSS button."
            )
        }

        var demName = (zMode === "dem" &&
                       demCombo.currentIndex >= 0 &&
                       rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex]
            : ""

        var manualValue = target === "A" ? zAField.text : zBField.text
        var zResult = SlopeMath.resolvePointZ(
            x, y, zMode, demName, gnssZ, manualValue, sampleDem
        )

        if (target === "A") {
            xAField.text = x.toFixed(3)
            yAField.text = y.toFixed(3)

            if (zMode !== "manual")
                zAField.text = zResult.z !== null ? zResult.z.toFixed(3) : ""

            zASrcLabel.text = zResult.src
        } else {
            xBField.text = x.toFixed(3)
            yBField.text = y.toFixed(3)

            if (zMode !== "manual")
                zBField.text = zResult.z !== null ? zResult.z.toFixed(3) : ""

            zBSrcLabel.text = zResult.src
        }

        updateFrameSummary()
    }

    function readPoint(target) {
        var x = SlopeMath.parseNum(
            target === "A" ? xAField.text : xBField.text, NaN
        )
        var y = SlopeMath.parseNum(
            target === "A" ? yAField.text : yBField.text, NaN
        )
        var z = SlopeMath.parseNum(
            target === "A" ? zAField.text : zBField.text, null
        )

        if (isNaN(x) || isNaN(y))
            return null

        return { x: x, y: y, z: z }
    }

    function updateFrameSummary() {
        if (isGeographicCrs()) {
            statusText =
                "ERROR: Project CRS is geographic (decimal degrees). Use a projected CRS."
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
        statusText =
            "Az: " + frame.azimuthDeg.toFixed(1) +
            "° | Horiz A→B: " + frame.horizAB.toFixed(2) +
            (frame.hasZ
                ? " | Slope A→B: " + frame.slopeAB.toFixed(2) +
                  " (" + frame.slopeDeg.toFixed(1) + "°, " +
                  frame.slopePct.toFixed(1) + "%)"
                : " | No Z (2D Horizontal mode)")

        var spacingX = SlopeMath.parseNum(spacingXField.text, 20)
        var spacingY = SlopeMath.parseNum(spacingYField.text, 20)
        var extentResult = SlopeMath.computeMaxFromExtent(
            a, b, mapCanvas.mapSettings.extent,
            spacingX, spacingY, useSlopeCheck.checked
        )

        if (extentResult) {
            maxXField.text = extentResult.maxX.toFixed(2)
            maxYField.text = extentResult.maxY.toFixed(2)
        }
    }

    function runGenerate() {
        // Clear a previous result so failed attempts cannot leave stale points
        // available to save or copy.
        computedPoints = []
        lastError = ""

        if (isGeographicCrs()) {
            lastError = "Geographic CRS is not supported."
            mainWindow.displayToast(
                "Cannot generate in a geographic (decimal degree) CRS. Switch to a projected CRS."
            )
            return
        }

        var a = readPoint("A")
        var b = readPoint("B")

        if (!a || !b) {
            lastError = "Set Point A and Point B first."
            mainWindow.displayToast(lastError)
            return
        }

        var demName = (zMode === "dem" &&
                       demCombo.currentIndex >= 0 &&
                       rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex]
            : ""

        var result = SlopeMath.generateGrid({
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

        if (result.error) {
            lastError = result.error
            mainWindow.displayToast(result.error)
            return
        }

        computedPoints = result.points
        lastFrame = result.frame

        if (computedPoints.length === 0) {
            lastError = "No grid points were generated."
            mainWindow.displayToast(lastError)
            return
        }

        mainWindow.displayToast(
            "Generated " + computedPoints.length + " grid points."
        )
    }

    function copyCsvToClipboard() {
        if (computedPoints.length === 0) {
            mainWindow.displayToast("No grid points to copy.")
            return
        }

        clipboardHelper.text = SlopeMath.toCsv(computedPoints)
        clipboardHelper.selectAll()
        clipboardHelper.copy()

        mainWindow.displayToast(
            "Copied " + computedPoints.length + " points as CSV."
        )
    }

    function saveToActiveLayer(layer) {
        if (!layer.startEditing()) {
            mainWindow.displayToast(
                "Could not start editing " + layer.name + "."
            )
            return
        }

        var saved = 0

        for (var i = 0; i < computedPoints.length; i++) {
            var point = computedPoints[i]
            var wkt = (point.z !== null && !isNaN(Number(point.z)))
                ? "POINT Z (" + point.x + " " + point.y + " " + point.z + ")"
                : "POINT (" + point.x + " " + point.y + ")"

            var geometry = GeometryUtils.createGeometryFromWkt(wkt)
            var feature = FeatureUtils.createFeature(layer, geometry)

            if (LayerUtils.addFeature(layer, feature))
                saved++
        }

        if (layer.commitChanges()) {
            mapCanvas.refresh()
            mainWindow.displayToast(
                "Saved " + saved + " points to " + layer.name
            )
        } else {
            layer.rollBack()
            mainWindow.displayToast(
                "Failed to save features to " + layer.name
            )
        }
    }

    function styleGridLayer(layer) {
        try {
            var marker = QgsMarkerSymbol.createSimple({
                "name": "cross",
                "color": "135,135,135,190",
                "outline_color": "135,135,135,190",
                "outline_width": "0.25",
                "size": "2.2",
                "size_unit": "MM"
            })

            if (!marker) {
                console.log("Could not create grid marker symbol.")
                return false
            }

            layer.setRenderer(new QgsSingleSymbolRenderer(marker))

            var labelSettings = new QgsPalLayerSettings()
            labelSettings.fieldName = "grid_id"
            labelSettings.scaleVisibility = true
            labelSettings.minimumScale = 100
            labelSettings.maximumScale = 0

            var textFormat = new QgsTextFormat()
            textFormat.setSize(7)
            textFormat.setColor("#777777")
            labelSettings.setFormat(textFormat)

            var labeling =
                new QgsVectorLayerSimpleLabeling(labelSettings)

            layer.setLabeling(labeling)
            layer.setLabelsEnabled(true)
            layer.triggerRepaint()

            return true
        } catch (error) {
            console.log("Could not style grid GeoPackage layer: " + error)
            return false
        }
    }

    function saveToGeoPackage() {
        // In this QField build, qgisProject.fileName is a property, not a method.
        var projectPath = qgisProject ? qgisProject.fileName : ""

        if (!projectPath) {
            mainWindow.displayToast(
                "Save the project first so the GeoPackage has a folder."
            )
            return
        }

        var folder = FileUtils.absolutePath(projectPath)
        if (!folder) {
            mainWindow.displayToast("Could not determine the project folder.")
            return
        }

        var now = new Date()

        function twoDigits(value) {
            return value < 10 ? "0" + value : String(value)
        }

        var dateStamp = now.getFullYear() + "-" +
                        twoDigits(now.getMonth() + 1) + "-" +
                        twoDigits(now.getDate())

        var outputPath = ""
        var suffix = 1

        while (suffix < 10000) {
            var suffixText = suffix === 1 ? "" : "_" + suffix
            outputPath = folder + "/grid_" + dateStamp +
                         suffixText + ".gpkg"

            if (!FileUtils.fileExists(outputPath))
                break

            suffix++
        }

        if (!outputPath || suffix >= 10000) {
            mainWindow.displayToast(
                "Could not find an unused GeoPackage filename."
            )
            return
        }

        if (!FileUtils.isWithinProjectDirectory(outputPath)) {
            mainWindow.displayToast(
                "QField does not allow writing to that project folder."
            )
            return
        }

        console.log("Grid export project path:", projectPath)
        console.log("Grid export output path:", outputPath)

        // Use 2D point geometry so points with and without elevation coexist.
        // Store elevation as an attribute.
        var features = []

        for (var i = 0; i < computedPoints.length; i++) {
            var point = computedPoints[i]
            var elevation =
                point.z !== null &&
                point.z !== undefined &&
                !isNaN(Number(point.z))
                    ? Number(point.z)
                    : null

            features.push({
                type: "Feature",
                properties: {
                    grid_id: String(point.id),
                    elevation: elevation,
                    z_source: point.z_src ? String(point.z_src) : ""
                },
                geometry: {
                    type: "Point",
                    coordinates: [
                        Number(point.x),
                        Number(point.y)
                    ]
                }
            })
        }

        var geoJson = JSON.stringify({
            type: "FeatureCollection",
            features: features
        })

        var memoryLayer = LayerUtils.memoryLayerFromJsonString(
            "grid_points",
            geoJson,
            mapCanvas.mapSettings.destinationCrs
        )

        if (!memoryLayer || !memoryLayer.isValid()) {
            mainWindow.displayToast(
                "Could not create the temporary grid layer."
            )
            return
        }

        var savedPath = LayerUtils.saveVectorLayerAs(
            memoryLayer,
            outputPath,
            "GPKG"
        )

        console.log("Grid export returned path:", savedPath)

        if (!savedPath) {
            mainWindow.displayToast(
                "GeoPackage export failed. Check the QField log."
            )
            return
        }

        var savedLayer = LayerUtils.loadVectorLayer(
            savedPath,
            "grid_points"
        )

        if (!savedLayer || !savedLayer.isValid()) {
            statusText =
                "GeoPackage created, but QField could not load its layer."
            mainWindow.displayToast(statusText)
            return
        }

        var styleApplied = styleGridLayer(savedLayer)

        qgisProject.addMapLayer(savedLayer)
        mapCanvas.refresh()

        var fileName = FileUtils.fileName(savedPath)
        var successMessage =
            "Created " + fileName + " with " +
            computedPoints.length + " points. Layer added to map."

        statusText = successMessage
        mainWindow.displayToast(successMessage)

        if (!styleApplied) {
            mainWindow.displayToast(
                "Layer loaded, but custom styling failed. Check the QField log."
            )
        }
    }

    function savePoints() {
        if (lastError !== "" || computedPoints.length === 0) {
            mainWindow.displayToast("Generate a valid grid first.")
            return
        }

        var layer = dashBoard ? dashBoard.activeLayer : null
        var isPointLayer =
            layer &&
            layer.type === Qgis.LayerType.Vector &&
            layer.geometryType === Qgis.GeometryType.Point

        if (isPointLayer && layer.isEditable())
            saveToActiveLayer(layer)
        else
            saveToGeoPackage()
    }

    TextEdit {
        id: clipboardHelper
        visible: false
    }

    Connections {
        target: mapCanvas
        enabled: pickTarget !== ""

        function onClicked(point, type) {
            var mapPoint =
                mapCanvas.mapSettings.screenToCoordinate(point)
            var target = pickTarget

            pickTarget = ""
            applyPoint(target, mapPoint.x, mapPoint.y, null, true)

            mainWindow.displayToast(
                "Picked Point " + target + " from map."
            )

            Qt.callLater(function() {
                pluginDialog.open()
            })
        }
    }

    QfToolButton {
        id: pluginButton
        iconSource: "icon.svg"
        bgcolor: Theme.darkGray
        round: true

        onClicked: {
            refreshRasterLayers()
            pluginDialog.visible
                ? pluginDialog.close()
                : pluginDialog.open()
        }
    }

    Dialog {
        id: pluginDialog
        parent: mainWindow.contentItem
        title: "grid_stakeout_plugin (Current CRS)"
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

                                RadioButton {
                                    text: "DEM / LiDAR"
                                    checked: zMode === "dem"
                                    onToggled: if (checked) zMode = "dem"
                                }

                                RadioButton {
                                    text: "GNSS Z"
                                    checked: zMode === "gnss"
                                    onToggled: if (checked) zMode = "gnss"
                                }

                                RadioButton {
                                    text: "Manual"
                                    checked: zMode === "manual"
                                    onToggled: if (checked) zMode = "manual"
                                }

                                Button {
                                    text: detailsExpanded
                                        ? "Hide details"
                                        : "Show details"
                                    onClicked:
                                        detailsExpanded = !detailsExpanded
                                }
                            }

                            ComboBox {
                                id: demCombo
                                Layout.fillWidth: true
                                visible: zMode === "dem" && detailsExpanded
                                model: rasterLayerNames.length > 0
                                    ? rasterLayerNames
                                    : ["(No raster layers)"]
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
                                        var point = getCurrentGnssPoint()
                                        if (point)
                                            applyPoint(
                                                "A",
                                                point.x,
                                                point.y,
                                                point.z,
                                                false
                                            )
                                    }
                                }

                                Button {
                                    text: "Tap Map"
                                    Layout.fillWidth: true

                                    onClicked: {
                                        pickTarget = "A"
                                        pluginDialog.close()
                                        mainWindow.displayToast(
                                            "Tap map to set Point A"
                                        )
                                    }
                                }

                                Label {
                                    id: zASrcLabel
                                    text: ""
                                    font.pixelSize: 11
                                    color: Theme.secondaryTextColor
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: detailsExpanded

                                TextField {
                                    id: xAField
                                    placeholderText: "X (East)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: yAField
                                    placeholderText: "Y (North)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: zAField
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }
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
                                        var point = getCurrentGnssPoint()
                                        if (point)
                                            applyPoint(
                                                "B",
                                                point.x,
                                                point.y,
                                                point.z,
                                                false
                                            )
                                    }
                                }

                                Button {
                                    text: "Tap Map"
                                    Layout.fillWidth: true

                                    onClicked: {
                                        pickTarget = "B"
                                        pluginDialog.close()
                                        mainWindow.displayToast(
                                            "Tap map to set Point B"
                                        )
                                    }
                                }

                                Label {
                                    id: zBSrcLabel
                                    text: ""
                                    font.pixelSize: 11
                                    color: Theme.secondaryTextColor
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: detailsExpanded

                                TextField {
                                    id: xBField
                                    placeholderText: "X (East)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: yBField
                                    placeholderText: "Y (North)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: zBField
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }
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

                                Label {
                                    text: "Spacing X:"
                                    Layout.preferredWidth: 72
                                }

                                TextField {
                                    id: spacingXField
                                    text: "20"
                                    Layout.fillWidth: true
                                }

                                Label {
                                    text: "Spacing Y:"
                                    Layout.preferredWidth: 72
                                }

                                TextField {
                                    id: spacingYField
                                    text: "20"
                                    Layout.fillWidth: true
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: detailsExpanded

                                Label {
                                    text: "Max X:"
                                    Layout.preferredWidth: 72
                                }

                                TextField {
                                    id: maxXField
                                    text: "100"
                                    Layout.fillWidth: true
                                }

                                Label {
                                    text: "Max Y:"
                                    Layout.preferredWidth: 72
                                }

                                TextField {
                                    id: maxYField
                                    text: "100"
                                    Layout.fillWidth: true
                                }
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
                                            var length =
                                                useSlopeCheck.checked &&
                                                lastFrame.hasZ
                                                    ? lastFrame.slopeAB
                                                    : lastFrame.horizAB

                                            maxYField.text =
                                                length.toFixed(2)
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
                                            mainWindow.displayToast(
                                                "Set A and B first."
                                            )
                                            return
                                        }

                                        var spacingX =
                                            SlopeMath.parseNum(
                                                spacingXField.text, 20
                                            )
                                        var spacingY =
                                            SlopeMath.parseNum(
                                                spacingYField.text, 20
                                            )

                                        var result =
                                            SlopeMath.computeMaxFromExtent(
                                                a,
                                                b,
                                                mapCanvas.mapSettings.extent,
                                                spacingX,
                                                spacingY,
                                                useSlopeCheck.checked
                                            )

                                        if (result) {
                                            maxXField.text =
                                                result.maxX.toFixed(2)
                                            maxYField.text =
                                                result.maxY.toFixed(2)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true

                        Button {
                            text: "Generate"
                            highlighted: computedPoints.length === 0
                            Layout.fillWidth: true
                            onClicked: runGenerate()
                        }

                        Button {
                            text: "Save Points"
                            highlighted: computedPoints.length > 0
                            Layout.fillWidth: true
                            onClicked: savePoints()
                        }

                        Button {
                            text: "Copy CSV"
                            highlighted: computedPoints.length > 0
                            Layout.fillWidth: true
                            onClicked: copyCsvToClipboard()
                        }
                    }

                    GroupBox {
                        title: "Preview (" + computedPoints.length +
                               " points" +
                               (computedPoints.length > 20
                                    ? ", showing first 20"
                                    : "") + ")"
                        Layout.fillWidth: true

                        Column {
                            width: parent.width
                            spacing: 2

                            Repeater {
                                model: Math.min(computedPoints.length, 20)

                                RowLayout {
                                    width: parent.width
                                    property var point: computedPoints[index]

                                    Label {
                                        text: point.id
                                        Layout.preferredWidth: 74
                                        font.pixelSize: 11
                                    }

                                    Label {
                                        text: point.x.toFixed(2)
                                        Layout.fillWidth: true
                                        font.pixelSize: 11
                                    }

                                    Label {
                                        text: point.y.toFixed(2)
                                        Layout.fillWidth: true
                                        font.pixelSize: 11
                                    }

                                    Label {
                                        text: point.z !== null
                                            ? point.z.toFixed(2)
                                            : "-"
                                        Layout.preferredWidth: 58
                                        font.pixelSize: 11
                                    }

                                    Label {
                                        text: point.z_src
                                        Layout.preferredWidth: 52
                                        font.pixelSize: 10
                                        color: Theme.secondaryTextColor
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}