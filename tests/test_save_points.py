"""Run with a QGIS Python installation that includes Qt QML bindings."""

import os
from pathlib import Path
import unittest

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")

from qgis.core import (
    QgsApplication,
    QgsCoordinateReferenceSystem,
    QgsExpression,
    QgsExpressionContext,
    QgsExpressionContextUtils,
    QgsGeometry,
    QgsProject,
    QgsVectorLayer,
)
from qgis.PyQt.QtCore import QT_VERSION_STR, QUrl

if QT_VERSION_STR.startswith("5."):
    from PyQt5.QtQml import QQmlComponent, QQmlEngine
else:
    from PyQt6.QtQml import QQmlComponent, QQmlEngine


SOURCE = (Path(__file__).resolve().parents[1] / "main.qml").read_text(
    encoding="utf-8"
)


def section(start, end):
    return SOURCE[SOURCE.index(start) : SOURCE.index(end)]


FUNCTIONS = (
    section("    function saveToActiveLayer(", "    function gridStyleXml(")
    + section("    function saveToGeoPackage(", "    TextEdit {")
)
for original, mock in (
    ("LayerUtils.", "mockLayerUtils."),
    ("GeometryUtils.", "mockGeometryUtils."),
    ("FeatureUtils.", "mockFeatureUtils."),
    ("FileUtils.", "mockFileUtils."),
    ("ProjectUtils.", "mockProjectUtils."),
    ("Qgis.", "mockQgis."),
):
    FUNCTIONS = FUNCTIONS.replace(original, mock)

QML = r"""
import QtQuick 2.15
Item {
    property var mockQgis: ({LayerType: {Vector: 0, Raster: 1}, GeometryType: {Point: 0}})
    property var qgisProject: ({fileName: "project.qgz"})
    property var computedPoints: []
    property string statusText: ""
    property string lastError: ""
    property var dashBoard: ({activeLayer: null})
    property var mainWindow: ({displayToast: function(message) { toast = message }})
    property var mapCanvas: ({mapSettings: {destinationCrs: {}}, refresh: function() {}})
    property string toast: ""
    property int added: 0
    property int attempted: 0
    property int failAt: -1
    property int transformFailAt: -1
    property int transforms: 0
    property int exports: 0
    property int commits: 0
    property int rollbacks: 0
    property bool startResult: false
    property bool commitResult: true
    property bool rollbackResult: true
    property bool closed: false
    property string lastWkt: ""
    property var evaluator: QtObject {
        property var layer
        property var variables
        property string expressionText
        function evaluate() {
            if (transforms++ === transformFailAt) return null
            return variables.gridWkt
        }
    }
    property var selectionEvaluator: evaluator
    property var mockGeometryUtils: ({
        createGeometryFromWkt: function(wkt) { lastWkt = wkt; return wkt }
    })
    property var mockFeatureUtils: ({
        createFeature: function(layer, geometry) { return {geometry: geometry} }
    })
    property var mockLayerUtils: ({
        addFeature: function(layer, feature) {
            if (attempted++ === failAt) return false
            added++
            return true
        },
        memoryLayerFromJsonString: function(name, json, crs) {
            return {isValid: JSON.parse(json).features.length > 0}
        },
        saveVectorLayerAs: function(layer, path, driver) { exports++; return path },
        loadVectorLayer: function(path, name) { return {isValid: true} }
    })
    property var mockFileUtils: ({
        absolutePath: function(path) { return "folder" },
        fileExists: function(path) { return false },
        isWithinProjectDirectory: function(path) { return true },
        writeFileContent: function(path, contents) { return true },
        fileName: function(path) { return path }
    })
    property var mockProjectUtils: ({
        addMapLayer: function(project, layer) { return true }
    })
    function gridStyleXml() { return "style" }
    function clearAndClose() { closed = true; computedPoints = [] }
    function reset(layer) {
        dashBoard.activeLayer = layer
        computedPoints = [
            {id: "L0_S0", x: 1, y: 2, z: 3, z_src: "DEM"},
            {id: "L0_S20", x: 4, y: 5, z: null, z_src: "Missing"},
            {id: "L0_S40", x: 6, y: 7, z: 8, z_src: "DEM"}
        ]
        statusText = ""; lastError = ""; toast = ""
        added = 0; attempted = 0; failAt = -1; transformFailAt = -1
        transforms = 0; exports = 0; commits = 0; rollbacks = 0
        startResult = false; commitResult = true; rollbackResult = true
        closed = false; lastWkt = ""
    }
    function pointLayer() {
        return {name: "points", type: 0, geometryType: function() { return 0 },
                supportsEditing: true, readOnly: false,
                startEditing: function() { return startResult },
                commitChanges: function() { commits++; return commitResult },
                rollBack: function() { rollbacks++; return rollbackResult }}
    }
    function runCase(name) {
        var layer = pointLayer()
        reset(layer)
        if (name === "success") {
            savePoints()
            return added === 3 && attempted === 3 && exports === 0 && closed &&
                   commits === 0 && rollbacks === 0 &&
                   toast.indexOf("Save the layer edits") >= 0
        }
        if (name === "new-edit") {
            startResult = true
            savePoints()
            return added === 3 && commits === 1 && rollbacks === 0 && closed
        }
        if (name === "partial") {
            failAt = 1
            savePoints()
            var safe = added === 1 && attempted === 2 && !closed &&
                computedPoints.length === 0 && statusText.indexOf("Check the layer") >= 0
            savePoints()
            return safe && attempted === 2
        }
        if (name === "rollback") {
            startResult = true
            failAt = 1
            savePoints()
            return added === 1 && commits === 0 && rollbacks === 1 && !closed &&
                   computedPoints.length === 3 && statusText.indexOf("retry") >= 0
        }
        if (name === "rollback-fails") {
            startResult = true
            rollbackResult = false
            failAt = 1
            savePoints()
            return rollbacks === 1 && !closed && computedPoints.length === 0 &&
                   statusText.indexOf("Check the layer") >= 0
        }
        if (name === "commit-fails") {
            startResult = true
            commitResult = false
            savePoints()
            return commits === 1 && rollbacks === 0 && !closed &&
                   computedPoints.length === 0 && statusText.indexOf("edit buffer") >= 0
        }
        if (name === "transform") {
            transformFailAt = 1
            savePoints()
            return added === 1 && attempted === 1 && !closed &&
                   computedPoints.length === 0 && statusText.indexOf("transform") >= 0
        }
        if (name === "readonly") {
            layer.readOnly = true
            savePoints()
            return exports === 1 && attempted === 0 && closed
        }
        if (name === "nonpoint") {
            layer.geometryType = function() { return 1 }
            savePoints()
            return exports === 1 && attempted === 0 && closed
        }
        if (name === "no-layer") {
            dashBoard.activeLayer = null
            savePoints()
            return exports === 1 && attempted === 0 && closed
        }
        return false
    }
""" + FUNCTIONS + "\n}\n"


class SavePointsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QgsApplication([], False)
        cls.app.initQgis()
        cls.engine = QQmlEngine()
        component = QQmlComponent(cls.engine)
        component.setData(QML.encode("utf-8"), QUrl())
        cls.item = component.create()
        if cls.item is None:
            raise RuntimeError("\n".join(error.toString() for error in component.errors()))

    def test_routing_and_failures(self):
        for case in (
            "success", "new-edit", "partial", "rollback", "rollback-fails",
            "commit-fails", "transform", "readonly", "nonpoint", "no-layer",
        ):
            with self.subTest(case=case):
                self.assertTrue(self.item.runCase(case))

    def test_reprojection_expression_preserves_height(self):
        self.item.runCase("success")
        evaluator = self.item.property("selectionEvaluator")
        project = QgsProject.instance()
        project.setCrs(QgsCoordinateReferenceSystem("EPSG:3857"))
        layer = QgsVectorLayer("Point?crs=EPSG:4326", "points", "memory")
        context = QgsExpressionContext()
        context.appendScope(QgsExpressionContextUtils.projectScope(project))
        context.appendScope(QgsExpressionContextUtils.layerScope(layer))
        context.lastScope().setVariable("gridWkt", "POINT Z (1113194.90793274 0 42)")
        result = QgsExpression(evaluator.property("expressionText"))
        self.assertFalse(result.hasParserError(), result.parserErrorString())
        point = QgsGeometry.fromWkt(str(result.evaluate(context))).vertexAt(0)
        self.assertFalse(result.hasEvalError(), result.evalErrorString())
        self.assertAlmostEqual(point.x(), 10)
        self.assertAlmostEqual(point.y(), 0)
        self.assertEqual(point.z(), 42)


if __name__ == "__main__":
    unittest.main()
