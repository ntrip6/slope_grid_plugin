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
    property var pointHandler: iface.findItemByObjectName("pointHandler")
    property var positionSource: iface.findItemByObjectName("positionSource")
    property var dashBoard: iface.findItemByObjectName("dashBoard")
    property var featureForm: iface.findItemByObjectName("featureForm")

    property string pickTarget: ""
    property bool mapPickAvailable: false
    property bool advancedTab: settingsTabs.currentIndex === 1
    property var computedPoints: []
    property var lastFrame: null
    property string lastError: ""
    property string statusText: "Set Point A and Point B to start."
    property string zMode: "dem" // "dem" | "gnss"
    property var rasterLayerNames: []
    property string selectedDemName: ""
    property var selectedBaseline: null
    property var selectedPolygon: null
    property string selectionKey: ""
    property string selectionError: ""
    property string selectionDescription: ""
    property string selectionSummary: "Selected: 0 features"
    property int selectionCount: 0
    property bool selectedZAOverride: false
    property bool selectedZBOverride: false

    ExpressionEvaluator {
        id: demEvaluator
        mode: ExpressionEvaluator.ExpressionMode
        project: qgisProject
    }

    ExpressionEvaluator {
        id: selectionEvaluator
        mode: ExpressionEvaluator.ExpressionMode
        project: qgisProject
    }

    Component.onCompleted: {
        iface.addItemToPluginsToolbar(pluginButton)
        refreshRasterLayers()
        if (pointHandler) {
            // Run before QField's high-priority location marker handler.
            mapPickAvailable = pointHandler.registerHandler(
                "grid_stakeout_map_pick", handleMapInteraction, 101
            )
        }
        if (!mapPickAvailable)
            console.warn("Grid Stakeout: unable to register map point handler.")
    }

    Component.onDestruction: {
        if (mapPickAvailable && pointHandler)
            pointHandler.deregisterHandler("grid_stakeout_map_pick")
    }

    function startMapPick(target) {
        if (!mapPickAvailable) {
            mainWindow.displayToast("Map picking is unavailable. Check the QField log.")
            return
        }

        pickTarget = target
        pluginDialog.close()
        mainWindow.displayToast("Tap map to set Point " + target)
    }

    function handleMapInteraction(point, type, interactionType) {
        if (pickTarget === "" || interactionType !== "clicked")
            return false

        var mapPoint = mapCanvas.mapSettings.screenToCoordinate(
            Qt.point(point.x, point.y)
        )
        var target = pickTarget
        pickTarget = ""
        applyPoint(target, mapPoint.x, mapPoint.y, null, true)
        mainWindow.displayToast("Picked Point " + target + " from map.")
        Qt.callLater(function() {
            pluginDialog.open()
        })
        return true
    }

    function refreshRasterLayers() {
        var previousDemName = selectedDemName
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
        } else {
            selectedDemName = ""
        }

        if (zMode === "dem" && previousDemName !== selectedDemName)
            computedPoints = []
        if (selectedBaseline) {
            refreshSelectedElevations(false)
            updateFrameSummary()
        }
    }

    function selectionNumbers(value, count) {
        var parts = String(value).split("|")
        if (parts.length !== count)
            return null
        var numbers = []
        for (var i = 0; i < parts.length; i++) {
            if (parts[i].trim() === "")
                return null
            var number = Number(parts[i])
            if (!isFinite(number))
                return null
            numbers.push(number)
        }
        return numbers
    }

    function setSelectionError(message) {
        selectedBaseline = null
        selectedPolygon = null
        selectionKey = ""
        selectionError = message
        selectionDescription = message
        computedPoints = []
        lastFrame = null
        statusText = message
        mainWindow.displayToast(message)
    }

    function setZMode(mode) {
        if (zMode !== mode) {
            zMode = mode
            computedPoints = []
            refreshSelectedElevations(false)
            updateFrameSummary()
        }
    }

    function refreshSelectedElevations(resetOverrides) {
        if (!selectedBaseline)
            return

        if (resetOverrides) {
            selectedZAOverride = false
            selectedZBOverride = false
        }

        var demName = (zMode === "dem" && demCombo.currentIndex >= 0 &&
                       rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex] : ""
        if (!selectedZAOverride) {
            var a = selectedBaseline.a
            var zA = SlopeMath.resolvePointZ(
                a.x, a.y, zMode, demName, null, null, sampleDem
            )
            selectedZAField.text = zA.z !== null ? zA.z.toFixed(3) : ""
        }
        if (!selectedZBOverride) {
            var b = selectedBaseline.b
            var zB = SlopeMath.resolvePointZ(
                b.x, b.y, zMode, demName, null, null, sampleDem
            )
            selectedZBField.text = zB.z !== null ? zB.z.toFixed(3) : ""
        }
    }

    function selectedGeometryWkt(layer, feature) {
        selectionEvaluator.layer = layer
        selectionEvaluator.feature = feature
        selectionEvaluator.variables = {}
        selectionEvaluator.expressionText =
            "CASE WHEN is_valid($geometry) THEN " +
            "geom_to_wkt(transform($geometry, @layer_crs, @project_crs), 17) " +
            "ELSE '' END"
        var wkt = String(selectionEvaluator.evaluate())
        return wkt === "NULL" ? "" : wkt
    }

    function selectionCountText(count, geometryType) {
        var typeName = geometryType === Qgis.GeometryType.Point ? "point"
            : geometryType === Qgis.GeometryType.Line ? "line"
            : geometryType === Qgis.GeometryType.Polygon ? "polygon" : "feature"
        return "Selected: " + count + " " + typeName + (count === 1 ? "" : "s")
    }

    function refreshSelection() {
        var layer = dashBoard ? dashBoard.activeLayer : null
        var features = []
        var selectedCount = 0
        var geometryType = null

        if (layer && layer.type === Qgis.LayerType.Vector) {
            geometryType = layer.geometryType()
            if (geometryType === Qgis.GeometryType.Point ||
                geometryType === Qgis.GeometryType.Line ||
                geometryType === Qgis.GeometryType.Polygon) {
                var selectionModel = featureForm ? featureForm.model : null
                if (selectionModel && selectionModel.selectedLayer === layer &&
                    selectionModel.selectedCount > 0) {
                    var selectedFeatures = selectionModel.selectedFeatures
                    selectedCount = selectionModel.selectedCount
                    if (!selectedFeatures || selectedFeatures.length !== selectedCount) {
                        selectionCount = selectedCount
                        selectionSummary = selectionCountText(selectedCount, geometryType)
                        setSelectionError("Could not read the selected feature.")
                        return
                    }
                    for (var i = 0; i < Math.min(selectedCount, 2); i++)
                        features.push(selectedFeatures[i])
                } else {
                    var layerId = String(layer.id).replace(/'/g, "''")
                    var iterator = LayerUtils.createFeatureIteratorFromExpression(
                        layer, "is_selected('" + layerId + "', $currentfeature)"
                    )
                    while (iterator.hasNext()) {
                        var selectedFeature = iterator.next()
                        if (selectedCount < 2)
                            features.push(selectedFeature)
                        selectedCount++
                    }
                    iterator.close()
                }
            }
        }

        selectionSummary = selectionCountText(selectedCount, geometryType)
        selectionCount = selectedCount

        if (features.length === 0 ||
            (geometryType === Qgis.GeometryType.Point && features.length < 2)) {
            if (selectionKey !== "" || selectionError !== "") {
                selectedBaseline = null
                selectedPolygon = null
                selectionKey = ""
                selectionError = ""
                selectionDescription = ""
                computedPoints = []
                updateFrameSummary()
            }
            selectionDescription = selectedCount === 1 &&
                geometryType === Qgis.GeometryType.Point
                ? "Select at least two points to use them as A and B." : ""
            return
        }

        if (isGeographicCrs()) {
            setSelectionError("Use a projected project CRS for the selected feature.")
            return
        }

        var geometryWkt = selectedGeometryWkt(layer, features[0])
        var secondWkt = geometryType === Qgis.GeometryType.Point
            ? selectedGeometryWkt(layer, features[1]) : ""
        if (!geometryWkt || (geometryType === Qgis.GeometryType.Point && !secondWkt)) {
            setSelectionError("The selected feature has invalid geometry or cannot be reprojected.")
            return
        }

        var key = String(layer.id) + ":" + String(features[0].id) + ":" + geometryWkt
        if (geometryType === Qgis.GeometryType.Point)
            key += ":" + String(features[1].id) + ":" + secondWkt
        if (key === selectionKey && selectionError === "")
            return

        var baseline
        var polygon = null
        selectionEvaluator.variables = { geometryWkt: geometryWkt }
        if (geometryType === Qgis.GeometryType.Point) {
            selectionEvaluator.variables = { firstWkt: geometryWkt, secondWkt: secondWkt }
            selectionEvaluator.expressionText =
                "with_variable('a', geom_from_wkt(@firstWkt), " +
                "with_variable('b', geom_from_wkt(@secondWkt), " +
                "with_variable('p', coalesce(geometry_n(@a, 1), @a), " +
                "with_variable('q', coalesce(geometry_n(@b, 1), @b), " +
                "array_to_string(array(x(@p), y(@p), x(@q), y(@q)), '|')))))"
            var pointCoordinates = selectionNumbers(selectionEvaluator.evaluate(), 4)
            if (pointCoordinates) {
                baseline = {
                    a: { x: pointCoordinates[0], y: pointCoordinates[1] },
                    b: { x: pointCoordinates[2], y: pointCoordinates[3] }
                }
            }
        } else if (geometryType === Qgis.GeometryType.Line) {
            selectionEvaluator.expressionText =
                "with_variable('g', geom_from_wkt(@geometryWkt), " +
                "with_variable('line', coalesce(geometry_n(@g, 1), @g), " +
                "array_to_string(array(x(start_point(@line)), y(start_point(@line)), " +
                "x(end_point(@line)), y(end_point(@line))), '|')))"
            var lineCoordinates = selectionNumbers(selectionEvaluator.evaluate(), 4)
            if (lineCoordinates) {
                baseline = {
                    a: { x: lineCoordinates[0], y: lineCoordinates[1] },
                    b: { x: lineCoordinates[2], y: lineCoordinates[3] }
                }
            }
        } else {
            selectionEvaluator.expressionText =
                "with_variable('ring', exterior_ring(oriented_bbox(geom_from_wkt(@geometryWkt))), " +
                "array_to_string(array(" +
                "x(point_n(@ring, 1)), y(point_n(@ring, 1)), " +
                "x(point_n(@ring, 2)), y(point_n(@ring, 2)), " +
                "x(point_n(@ring, 3)), y(point_n(@ring, 3)), " +
                "x(point_n(@ring, 4)), y(point_n(@ring, 4))), '|'))"
            var boxCoordinates = selectionNumbers(selectionEvaluator.evaluate(), 8)
            if (boxCoordinates) {
                var corners = []
                for (var i = 0; i < 8; i += 2)
                    corners.push({ x: boxCoordinates[i], y: boxCoordinates[i + 1] })
                baseline = SlopeMath.rectangleBaseline(corners)
                polygon = { wkt: geometryWkt, corners: corners }
            }
        }

        if (!baseline || !SlopeMath.buildFrame(
                    { x: baseline.a.x, y: baseline.a.y, z: null },
                    { x: baseline.b.x, y: baseline.b.y, z: null })) {
            setSelectionError("The selected feature cannot define a grid baseline.")
            return
        }

        selectedBaseline = baseline
        selectedPolygon = polygon
        selectionKey = key
        selectionError = ""
        selectionDescription = geometryType === Qgis.GeometryType.Point
            ? "Using the first two selected points as A and B."
            : polygon ? "Selected polygon: " + layer.name + " (rotated bounding box)"
            : "Selected line: " + layer.name + " (first part, digitized direction)"
        computedPoints = []
        refreshSelectedElevations(true)
        updateFrameSummary()
    }

    function polygonContainsCell(corners) {
        var coordinates = []
        for (var i = 0; i < corners.length; i++)
            coordinates.push(corners[i].x + " " + corners[i].y)
        coordinates.push(coordinates[0])
        selectionEvaluator.variables = {
            boundaryWkt: selectedPolygon.wkt,
            cellWkt: "POLYGON ((" + coordinates.join(", ") + "))"
        }
        selectionEvaluator.expressionText =
            "with_variable('hit', intersects(geom_from_wkt(@boundaryWkt), " +
            "geom_from_wkt(@cellWkt)), " +
            "CASE WHEN @hit IS NULL THEN 'error' WHEN @hit THEN 'yes' ELSE 'no' END)"
        var result = String(selectionEvaluator.evaluate())
        return result === "yes" ? true : result === "no" ? false : null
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
                "Tap Map has no GNSS Z. Use Existing DEM, enter Z on Coordinates, or use GNSS."
            )
        }

        var demName = (zMode === "dem" &&
                       demCombo.currentIndex >= 0 &&
                       rasterLayerNames.length > 0)
            ? rasterLayerNames[demCombo.currentIndex]
            : ""

        var zResult = SlopeMath.resolvePointZ(
            x, y, zMode, demName, gnssZ, null, sampleDem
        )

        if (target === "A") {
            xAField.text = x.toFixed(3)
            yAField.text = y.toFixed(3)

            zAField.text = zResult.z !== null ? zResult.z.toFixed(3) : ""

            zASrcLabel.text = zResult.src
        } else {
            xBField.text = x.toFixed(3)
            yBField.text = y.toFixed(3)

            zBField.text = zResult.z !== null ? zResult.z.toFixed(3) : ""

            zBSrcLabel.text = zResult.src
        }

        updateFrameSummary()
    }

    function readPoint(target) {
        if (selectedBaseline) {
            var selected = target === "A" ? selectedBaseline.a : selectedBaseline.b
            var isOverride = target === "A" ? selectedZAOverride : selectedZBOverride
            if (isOverride) {
                var overrideText = target === "A" ? selectedZAField.text : selectedZBField.text
                return { x: selected.x, y: selected.y,
                         z: SlopeMath.parseNum(overrideText, null) }
            }
            var demName = (zMode === "dem" && demCombo.currentIndex >= 0 &&
                           rasterLayerNames.length > 0)
                ? rasterLayerNames[demCombo.currentIndex] : ""
            var elevation = SlopeMath.resolvePointZ(
                selected.x, selected.y, zMode, demName, null, null, sampleDem
            )
            return { x: selected.x, y: selected.y, z: elevation.z }
        }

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

    function elevationInputError() {
        var aText = selectedBaseline ? selectedZAField.text : zAField.text
        var bText = selectedBaseline ? selectedZBField.text : zBField.text
        var numberPattern = /^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)(?:[eE][+-]?\d+)?$/
        if (aText.trim() !== "" &&
            (!numberPattern.test(aText.trim()) || !isFinite(Number(aText.replace(",", ".")))))
            return "Enter a valid Z elevation for Point A."
        if (bText.trim() !== "" &&
            (!numberPattern.test(bText.trim()) || !isFinite(Number(bText.replace(",", ".")))))
            return "Enter a valid Z elevation for Point B."
        return ""
    }

    function updateFrameSummary() {
        if (selectionError !== "") {
            statusText = selectionError
            lastFrame = null
            return
        }

        var elevationError = elevationInputError()
        if (elevationError !== "") {
            statusText = elevationError
            lastFrame = null
            return
        }

        if (isGeographicCrs()) {
            statusText =
                "ERROR: Project CRS is geographic (decimal degrees). Use a projected CRS."
            lastFrame = null
            return
        }

        var a = readPoint("A")
        var b = readPoint("B")

        if (!a || !b) {
            statusText = a ? "Point A selected. Proceed with Point B."
                : b ? "Point B selected. Proceed with Point A."
                : "Set Point A and Point B to start."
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
        var extentResult = selectedPolygon
            ? SlopeMath.rectangleExtent(
                selectedPolygon.corners, frame, spacingX, spacingY
              )
            : SlopeMath.computeMaxFromExtent(
                a, b, mapCanvas.mapSettings.extent, spacingX, spacingY, true
              )

        if (extentResult) {
            maxXField.text = extentResult.maxX.toFixed(2)
            maxYField.text = extentResult.maxY.toFixed(2)
        }
    }

    function gridWidthSummary() {
        if (!lastFrame)
            return ""

        var spacingX = Math.max(0.01, SlopeMath.parseNum(spacingXField.text, 20))
        var maxX = Math.max(0, SlopeMath.parseNum(maxXField.text, 100))
        if (selectedPolygon) {
            var spacingY = Math.max(0.01, SlopeMath.parseNum(spacingYField.text, 20))
            var extent = SlopeMath.rectangleExtent(
                selectedPolygon.corners, lastFrame, spacingX, spacingY
            )
            if (!extent)
                return ""
            maxX = extent.maxX
        }
        var width = Math.floor((maxX + 1e-6) / spacingX) * spacingX
        var crs = mapCanvas.mapSettings.destinationCrs
        var distanceUnits = Qgis.DistanceUnit
        var unit = "project units"
        if (crs && crs.mapUnits !== undefined && distanceUnits) {
            var names = [
                ["Meters", "m"], ["Kilometers", "km"], ["Feet", "ft"],
                ["FeetUSSurvey", "US survey ft"], ["Yards", "yd"],
                ["Miles", "mi"], ["Centimeters", "cm"], ["Millimeters", "mm"],
                ["Inches", "in"]
            ]
            for (var i = 0; i < names.length; i++) {
                if (distanceUnits[names[i][0]] !== undefined &&
                    crs.mapUnits === distanceUnits[names[i][0]]) {
                    unit = names[i][1]
                    break
                }
            }
        }
        return "Grid width: " + Number(width.toFixed(3)) + " " + unit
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

        if (selectionError !== "") {
            lastError = selectionError
            mainWindow.displayToast(lastError)
            return
        }

        var elevationError = elevationInputError()
        if (elevationError !== "") {
            lastError = elevationError
            mainWindow.displayToast(lastError)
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

        var maxX = maxXField.text
        var maxY = maxYField.text
        if (selectedPolygon) {
            var polygonFrame = SlopeMath.buildFrame(a, b)
            var polygonExtent = SlopeMath.rectangleExtent(
                selectedPolygon.corners, polygonFrame,
                Math.max(0.01, SlopeMath.parseNum(spacingXField.text, 20)),
                Math.max(0.01, SlopeMath.parseNum(spacingYField.text, 20))
            )
            if (!polygonExtent) {
                lastError = "Could not calculate the selected polygon grid extent."
                mainWindow.displayToast(lastError)
                return
            }
            maxX = polygonExtent.maxX
            maxY = polygonExtent.maxY
        }

        var result = SlopeMath.generateGrid({
            a: a,
            b: b,
            spacingX: spacingXField.text,
            spacingY: spacingYField.text,
            maxX: maxX,
            maxY: maxY,
            useSlopeY: true,
            zMode: zMode,
            demLayerName: demName
        }, sampleDem, selectedPolygon ? polygonContainsCell : null)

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
        clearAndClose()
    }

    function clearAndClose() {
        pluginDialog.close()
        pickTarget = ""
        computedPoints = []
        lastFrame = null
        lastError = ""
        statusText = "Set Point A and Point B to start."
        selectedBaseline = null
        selectedPolygon = null
        selectionKey = ""
        selectionError = ""
        selectionDescription = ""
        selectionSummary = "Selected: 0 features"
        selectionCount = 0
        selectedZAOverride = false
        selectedZBOverride = false
        xAField.text = ""
        yAField.text = ""
        zAField.text = ""
        xBField.text = ""
        yBField.text = ""
        zBField.text = ""
        selectedZAField.text = ""
        selectedZBField.text = ""
        zASrcLabel.text = ""
        zBSrcLabel.text = ""
        spacingXField.text = "20"
        spacingYField.text = "20"
        maxXField.text = "100"
        maxYField.text = "100"
        zMode = "dem"
        settingsTabs.currentIndex = 0
        clipboardHelper.text = ""
    }

    function saveToActiveLayer(layer) {
        var startedEditing = layer.startEditing()
        var saved = 0
        var total = computedPoints.length
        selectionEvaluator.layer = layer
        selectionEvaluator.expressionText =
            "with_variable('g', transform(geom_from_wkt(@gridWkt), " +
            "@project_crs, @layer_crs), " +
            "CASE WHEN @g IS NULL OR is_empty(@g) THEN NULL " +
            "ELSE geom_to_wkt(@g, 17) END)"

        for (var i = 0; i < total; i++) {
            var point = computedPoints[i]
            var wkt = (point.z !== null && !isNaN(Number(point.z)))
                ? "POINT Z (" + point.x + " " + point.y + " " + point.z + ")"
                : "POINT (" + point.x + " " + point.y + ")"

            selectionEvaluator.variables = { gridWkt: wkt }
            var transformedWkt = selectionEvaluator.evaluate()
            if (!transformedWkt || String(transformedWkt) === "NULL") {
                return abortActiveLayerSave(
                    layer, startedEditing, "Could not transform point " + (i + 1) +
                    ". " + saved + " of " + total + " points were added."
                )
            }

            var geometry = GeometryUtils.createGeometryFromWkt(String(transformedWkt))
            var feature = FeatureUtils.createFeature(layer, geometry)

            if (!LayerUtils.addFeature(layer, feature)) {
                return abortActiveLayerSave(
                    layer, startedEditing, "Could not add point " + (i + 1) +
                    ". " + saved + " of " + total + " points were added."
                )
            }
            saved++
        }
        if (startedEditing && !layer.commitChanges()) {
            computedPoints = []
            statusText = "Could not commit the grid. Some points may have been saved " +
                "or remain in the edit buffer. Check the layer before regenerating."
            mainWindow.displayToast(statusText)
            mapCanvas.refresh()
            return false
        }
        mapCanvas.refresh()
        mainWindow.displayToast(
            startedEditing
                ? "Saved " + saved + " points to " + layer.name + "."
                : "Added " + saved + " points to " + layer.name +
                  ". Save the layer edits in QField."
        )
        return true
    }

    function abortActiveLayerSave(layer, startedEditing, message) {
        if (startedEditing && layer.rollBack()) {
            statusText = message + " Grid edits were rolled back; you can retry."
        } else {
            computedPoints = []
            statusText = message + " Some points may remain in the layer or edit " +
                "buffer. Check the layer before regenerating."
        }
        mainWindow.displayToast(statusText)
        mapCanvas.refresh()
        return false
    }

    function gridStyleXml() {
        return [
            "<!DOCTYPE qgis PUBLIC 'http://mrcc.com/qgis.dtd' 'SYSTEM'>",
            '<qgis version="3.22" labelsEnabled="1" styleCategories="AllStyleCategories">',
            '  <renderer-v2 type="singleSymbol"><symbols>',
            '    <symbol type="marker" name="0" alpha="1"><layer class="SimpleMarker" enabled="1">',
            '      <prop k="name" v="cross2"/>',
            '      <prop k="color" v="72,32,104,255"/>',
            '      <prop k="outline_color" v="72,32,104,255"/>',
            '      <prop k="outline_width" v="0.25"/>',
            '      <prop k="size" v="2.2"/><prop k="size_unit" v="MM"/>',
            '    </layer></symbol>',
            '  </symbols></renderer-v2>',
            '  <labeling type="simple"><settings>',
            '    <text-style fieldName="grid_id" isExpression="0" fontSize="7" fontSizeUnit="Point" fontWeight="' + Font.Bold + '" textColor="72,32,104,255"/>',
            '    <placement placement="0"/>',
            // Offset QGIS's 1e-8 scale-comparison tolerance to include 1:1000.
            '    <rendering scaleVisibility="1" scaleMax="1000.00000002" scaleMin="0" drawLabels="1"/>',
            '  </settings></labeling>',
            '</qgis>'
        ].join("\n")
    }

    function saveToGeoPackage() {
        if (typeof LayerUtils.saveVectorLayerAs !== "function") {
            mainWindow.displayToast(
                "GeoPackage export requires QField 4.1.3 or later."
            )
            return
        }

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

            var candidateStylePath = outputPath.replace(/\.gpkg$/i, ".qml")
            if (!FileUtils.fileExists(outputPath) && !FileUtils.fileExists(candidateStylePath))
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

        if (!memoryLayer || !memoryLayer.isValid) {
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

        var stylePath = outputPath.replace(/\.gpkg$/i, ".qml")
        var styleApplied = typeof FileUtils.writeFileContent === "function" &&
                           !FileUtils.fileExists(stylePath) &&
                           FileUtils.writeFileContent(stylePath, gridStyleXml())

        var savedLayer = LayerUtils.loadVectorLayer(
            savedPath,
            "grid_points"
        )

        if (!savedLayer || !savedLayer.isValid) {
            statusText =
                "GeoPackage created, but QField could not load its layer."
            mainWindow.displayToast(statusText)
            return
        }

        if (!ProjectUtils.addMapLayer(qgisProject, savedLayer)) {
            statusText =
                "GeoPackage created, but QField could not add its layer to the project."
            mainWindow.displayToast(statusText)
            return
        }
        mapCanvas.refresh()

        var fileName = FileUtils.fileName(savedPath)
        var successMessage =
            "Created " + fileName + " with " +
            computedPoints.length + " points. Layer added to map."

        statusText = successMessage
        mainWindow.displayToast(successMessage)

        if (!styleApplied) {
            mainWindow.displayToast(
                "Layer loaded, but its label style could not be saved."
            )
        }
        return true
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
            layer.geometryType() === Qgis.GeometryType.Point

        var saved = isPointLayer && layer.supportsEditing && !layer.readOnly
            ? saveToActiveLayer(layer) : saveToGeoPackage()
        if (saved === true)
            clearAndClose()
    }

    TextEdit {
        id: clipboardHelper
        visible: false
    }

    Connections {
        target: dashBoard

        function onActiveLayerChanged() {
            if (pluginDialog.visible)
                refreshSelection()
        }
    }

    Connections {
        target: dashBoard ? dashBoard.activeLayer : null
        ignoreUnknownSignals: true

        function onSelectionChanged() {
            if (pluginDialog.visible)
                refreshSelection()
        }
    }

    Connections {
        target: featureForm ? featureForm.model : null
        ignoreUnknownSignals: true

        function onSelectedCountChanged() {
            if (pluginDialog.visible)
                refreshSelection()
        }

        function onSelectedLayerChanged() {
            if (pluginDialog.visible)
                refreshSelection()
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
        title: "Grid Stakeout"
        modal: false
        closePolicy: Popup.CloseOnEscape
        onOpened: {
            pickTarget = ""
            refreshSelection()
        }
        width: Math.min(parent.width - 20, 440)
        height: Math.min(parent.height - 40, 720)
        x: (parent.width - width) / 2
        y: 20

        header: RowLayout {
            spacing: 0

            Label {
                text: pluginDialog.title
                Layout.fillWidth: true
                leftPadding: 12
                font.bold: true
                elide: Text.ElideRight
            }

            ToolButton {
                id: closeDialogButton
                text: "\u00d7"
                font.pixelSize: 24
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Accessible.name: "Close Grid Stakeout"
                onClicked: pluginDialog.close()
            }
        }

        background: Rectangle {
            color: Theme.mainBackgroundColor
            radius: 6
            border.color: Theme.controlBorderColor
            border.width: 1
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            TabBar {
                id: settingsTabs
                Layout.fillWidth: true

                TabButton { text: "Basic" }
                TabButton { text: "Coordinates" }
            }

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
                        visible: !advancedTab || zMode === "dem"

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4

                            Flow {
                                Layout.fillWidth: true
                                visible: !advancedTab

                                RadioButton {
                                    text: "Existing DEM"
                                    checked: zMode === "dem"
                                    onToggled: if (checked) setZMode("dem")
                                }

                                RadioButton {
                                    text: "GNSS Z"
                                    checked: zMode === "gnss"
                                    onToggled: if (checked) setZMode("gnss")
                                }
                            }

                            ComboBox {
                                id: demCombo
                                Layout.fillWidth: true
                                visible: zMode === "dem" && advancedTab
                                model: rasterLayerNames.length > 0
                                    ? rasterLayerNames
                                    : ["(No raster layers)"]
                                enabled: rasterLayerNames.length > 0
                                onActivated: {
                                    selectedDemName = currentText
                                    computedPoints = []
                                    if (selectedBaseline) {
                                        refreshSelectedElevations(false)
                                        updateFrameSummary()
                                    }
                                }
                            }
                        }
                    }

                    GroupBox {
                        title: "Point A — Origin (0,0) / Start of Left Edge"
                        Layout.fillWidth: true

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                visible: !advancedTab

                                Button {
                                    text: "GNSS"
                                    Layout.fillWidth: true
                                    enabled: !selectedBaseline && selectionError === ""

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
                                    enabled: !selectedBaseline && selectionError === ""

                                    onClicked: startMapPick("A")
                                }

                                Label {
                                    id: zASrcLabel
                                    text: ""
                                    visible: !selectedBaseline
                                    font.pixelSize: 11
                                    color: Theme.secondaryTextColor
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: advancedTab

                                TextField {
                                    id: xAField
                                    visible: !selectedBaseline
                                    placeholderText: "X (East)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: yAField
                                    visible: !selectedBaseline
                                    placeholderText: "Y (North)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                Label {
                                    visible: !!selectedBaseline
                                    Layout.fillWidth: true
                                    text: selectedBaseline
                                        ? "X: " + selectedBaseline.a.x.toFixed(3) +
                                          "  Y: " + selectedBaseline.a.y.toFixed(3)
                                        : ""
                                }

                                TextField {
                                    id: zAField
                                    visible: !selectedBaseline
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onTextEdited: {
                                        zASrcLabel.text = text.trim() === "" ? "Missing" : "Manual"
                                        computedPoints = []
                                    }
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: selectedZAField
                                    visible: !!selectedBaseline
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onTextEdited: {
                                        selectedZAOverride = true
                                        computedPoints = []
                                    }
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
                                visible: !advancedTab

                                Button {
                                    text: "GNSS"
                                    Layout.fillWidth: true
                                    enabled: !selectedBaseline && selectionError === ""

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
                                    enabled: !selectedBaseline && selectionError === ""

                                    onClicked: startMapPick("B")
                                }

                                Label {
                                    id: zBSrcLabel
                                    text: ""
                                    visible: !selectedBaseline
                                    font.pixelSize: 11
                                    color: Theme.secondaryTextColor
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: advancedTab

                                TextField {
                                    id: xBField
                                    visible: !selectedBaseline
                                    placeholderText: "X (East)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: yBField
                                    visible: !selectedBaseline
                                    placeholderText: "Y (North)"
                                    Layout.fillWidth: true
                                    onEditingFinished: updateFrameSummary()
                                }

                                Label {
                                    visible: !!selectedBaseline
                                    Layout.fillWidth: true
                                    text: selectedBaseline
                                        ? "X: " + selectedBaseline.b.x.toFixed(3) +
                                          "  Y: " + selectedBaseline.b.y.toFixed(3)
                                        : ""
                                }

                                TextField {
                                    id: zBField
                                    visible: !selectedBaseline
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onTextEdited: {
                                        zBSrcLabel.text = text.trim() === "" ? "Missing" : "Manual"
                                        computedPoints = []
                                    }
                                    onEditingFinished: updateFrameSummary()
                                }

                                TextField {
                                    id: selectedZBField
                                    visible: !!selectedBaseline
                                    placeholderText: "Z (Elev)"
                                    Layout.fillWidth: true
                                    onTextEdited: {
                                        selectedZBOverride = true
                                        computedPoints = []
                                    }
                                    onEditingFinished: updateFrameSummary()
                                }
                            }
                        }
                    }

                    GroupBox {
                        title: "Grid Spacing"
                        Layout.fillWidth: true
                        visible: !advancedTab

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
                                    onEditingFinished: if (selectedPolygon) updateFrameSummary()
                                }

                                Label {
                                    text: "Spacing Y:"
                                    Layout.preferredWidth: 72
                                }

                                TextField {
                                    id: spacingYField
                                    text: "20"
                                    Layout.fillWidth: true
                                    onEditingFinished: if (selectedPolygon) updateFrameSummary()
                                }
                            }
                        }
                    }

                    GroupBox {
                        title: "Grid Extent"
                        Layout.fillWidth: true

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4

                            Label {
                                Layout.fillWidth: true
                                text: "Clockwise from A-B Baseline"
                                wrapMode: Text.WordWrap
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: !!selectedPolygon
                                text: "Grid extent follows the selected polygon."
                                wrapMode: Text.WordWrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: advancedTab && !selectedPolygon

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

                            RowLayout {
                                Layout.fillWidth: true
                                visible: !advancedTab && !selectedPolygon

                                Button {
                                    text: "Use A-B Baseline"
                                    Layout.fillWidth: true

                                    onClicked: {
                                        updateFrameSummary()

                                        if (lastFrame) {
                                            var length = lastFrame.hasZ
                                                ? lastFrame.slopeAB
                                                : lastFrame.horizAB

                                            maxYField.text =
                                                length.toFixed(2)
                                        }
                                    }
                                }

                                Label { text: "or" }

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
                                                true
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

                    GroupBox {
                        title: "Preview (" + computedPoints.length +
                               " points" +
                               (computedPoints.length > 20
                                    ? ", showing first 20"
                                    : "") + ")"
                        Layout.fillWidth: true
                        visible: !advancedTab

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

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: statusContent.implicitHeight + 16
                color: "#e5e5e5"
                radius: 4

                Column {
                    id: statusContent
                    x: 8
                    y: 8
                    width: parent.width - 16
                    spacing: 2

                    Label {
                        width: parent.width
                        text: selectionSummary
                        visible: selectionCount > 0 ||
                                 (xAField.text.trim() === "" && yAField.text.trim() === "" &&
                                  xBField.text.trim() === "" && yBField.text.trim() === "")
                        wrapMode: Text.WordWrap
                        font.bold: true
                        color: "#202020"
                    }

                    Label {
                        width: parent.width
                        visible: selectionDescription !== ""
                        text: selectionDescription
                        wrapMode: Text.WordWrap
                        color: "#202020"
                    }

                    Label {
                        width: parent.width
                        text: statusText
                        wrapMode: Text.WordWrap
                        font.bold: true
                        color: "#202020"
                    }

                    Label {
                        width: parent.width
                        text: gridWidthSummary()
                        visible: text !== ""
                        wrapMode: Text.WordWrap
                        font.bold: true
                        color: "#202020"
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: !advancedTab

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
        }
    }
}