.pragma library

function parseNum(val, fallback) {
    if (val === null || val === undefined) return fallback;
    var s = String(val).replace(",", ".").trim();
    if (s === "") return fallback;
    var n = parseFloat(s);
    return isNaN(n) ? fallback : n;
}

/**
 * 3-tier Z elevation priority:
 *   Manual -> DEM/LiDAR -> GNSS (with automatic DEM -> GNSS fallback)
 */
function resolvePointZ(x, y, mode, demLayerName, gnssZ, manualZ, sampleDemFn) {
    if (mode === "manual") {
        var m = parseNum(manualZ, NaN);
        return isNaN(m) ? { z: null, src: "Missing" } : { z: m, src: "Manual" };
    }

    if (mode === "dem" && demLayerName && typeof sampleDemFn === "function") {
        var demVal = sampleDemFn(demLayerName, x, y);
        if (demVal !== null && demVal !== undefined && !isNaN(demVal)) {
            return { z: Number(demVal), src: "DEM" };
        }
        // Graceful fallback if outside DEM extent or NoData
        if (gnssZ !== null && gnssZ !== undefined && !isNaN(gnssZ)) {
            return { z: Number(gnssZ), src: "GNSS (DEM NoData)" };
        }
    }

    if (mode === "gnss" && gnssZ !== null && gnssZ !== undefined && !isNaN(gnssZ)) {
        return { z: Number(gnssZ), src: "GNSS" };
    }

    return { z: null, src: "Missing" };
}

/**
 * Computes unit vectors for A -> B (local Y, left edge) and perpendicular right (local X).
 */
function buildFrame(a, b) {
    var dx = b.x - a.x;
    var dy = b.y - a.y;
    var horizAB = Math.sqrt(dx * dx + dy * dy);
    if (horizAB <= 1e-9) return null;

    var hasZ = (a.z !== null && !isNaN(a.z) && b.z !== null && !isNaN(b.z));
    var dz = hasZ ? (b.z - a.z) : 0;
    var slopeAB = Math.sqrt(horizAB * horizAB + dz * dz);

    // Local Y runs along A -> B (left edge)
    var uyX = dx / horizAB;
    var uyY = dy / horizAB;

    // Local X runs perpendicular to the RIGHT of A -> B
    var uxX = uyY;
    var uxY = -uyX;

    var azimuthRad = Math.atan2(dx, dy);
    var azimuthDeg = (azimuthRad * 180 / Math.PI + 360) % 360;

    return {
        origin: a,
        horizAB: horizAB,
        slopeAB: slopeAB,
        dz: dz,
        hasZ: hasZ,
        slopeDeg: hasZ ? (Math.atan2(dz, horizAB) * 180 / Math.PI) : 0,
        slopePct: hasZ ? ((dz / horizAB) * 100) : 0,
        cosTheta: (slopeAB > 1e-9) ? (horizAB / slopeAB) : 1.0,
        sinTheta: (slopeAB > 1e-9) ? (dz / slopeAB) : 0.0,
        uyX: uyX, uyY: uyY,
        uxX: uxX, uxY: uxY,
        azimuthDeg: azimuthDeg
    };
}

function rectangleBaseline(corners) {
    if (!corners || corners.length !== 4) return null;

    var best = null;
    for (var i = 0; i < 4; i++) {
        var a = corners[i];
        var b = corners[(i + 1) % 4];
        var dx = b.x - a.x;
        var dy = b.y - a.y;
        var length = Math.sqrt(dx * dx + dy * dy);
        if (!isFinite(length) || length <= 1e-9) return null;
        var midX = (a.x + b.x) / 2;
        if (!best || midX < best.midX - 1e-9 ||
            (Math.abs(midX - best.midX) <= 1e-9 && length > best.length)) {
            best = { a: a, b: b, midX: midX, length: length };
        }
    }

    var center = { x: 0, y: 0 };
    for (var j = 0; j < corners.length; j++) {
        center.x += corners[j].x / 4;
        center.y += corners[j].y / 4;
    }

    var frame = buildFrame({ x: best.a.x, y: best.a.y, z: null },
                           { x: best.b.x, y: best.b.y, z: null });
    var interiorX = (center.x - best.a.x) * frame.uxX +
                    (center.y - best.a.y) * frame.uxY;
    if (interiorX < 0)
        return { a: best.b, b: best.a };
    return { a: best.a, b: best.b };
}

function rectangleExtent(corners, frame, spacingX, spacingY) {
    if (!corners || !frame || spacingX <= 0 || spacingY <= 0 ||
        frame.cosTheta <= 1e-6) return null;

    var maxX = 0;
    var maxY = 0;
    for (var i = 0; i < corners.length; i++) {
        var dx = corners[i].x - frame.origin.x;
        var dy = corners[i].y - frame.origin.y;
        maxX = Math.max(maxX, dx * frame.uxX + dy * frame.uxY);
        maxY = Math.max(maxY, dx * frame.uyX + dy * frame.uyY);
    }

    return {
        maxX: Math.ceil(maxX / spacingX - 1e-9) * spacingX,
        maxY: Math.ceil(maxY / frame.cosTheta / spacingY - 1e-9) * spacingY
    };
}

/**
 * Projects the 4 corners of the map view extent into local (X, Y) grid coordinates
 * and returns positive Max X / Max Y rounded up to the nearest spacing multiple.
 */
function computeMaxFromExtent(a, b, extent, spacingX, spacingY, useSlopeY) {
    var frame = buildFrame(a, b);
    if (!frame || !extent) return null;

    var corners = [
        { x: extent.xMinimum, y: extent.yMinimum },
        { x: extent.xMaximum, y: extent.yMinimum },
        { x: extent.xMaximum, y: extent.yMaximum },
        { x: extent.xMinimum, y: extent.yMaximum }
    ];

    var maxLocalX = 0;
    var maxLocalY = 0;

    for (var i = 0; i < corners.length; i++) {
        var rx = corners[i].x - a.x;
        var ry = corners[i].y - a.y;
        var lx = rx * frame.uxX + ry * frame.uxY;
        var ly = rx * frame.uyX + ry * frame.uyY;
        if (lx > maxLocalX) maxLocalX = lx;
        if (ly > maxLocalY) maxLocalY = ly;
    }

    if (useSlopeY && frame.cosTheta > 1e-6) {
        maxLocalY = maxLocalY / frame.cosTheta;
    }

    var roundUp = function(val, step) {
        if (step <= 0) return Math.max(0, val);
        return Math.ceil(val / step) * step;
    };

    return {
        maxX: roundUp(maxLocalX, spacingX),
        maxY: roundUp(maxLocalY, spacingY)
    };
}

/**
 * Generates the full grid of points in current project CRS coordinates.
 * Only includes complete grid squares within the max extent bounds.
 */
function generateGrid(cfg, sampleDemFn, includeCellFn) {
    var a = cfg.a;
    var b = cfg.b;
    var frame = buildFrame(a, b);
    if (!frame) return { error: "Points A and B cannot be identical.", points: [], frame: null };

    var sx = Math.max(0.01, parseNum(cfg.spacingX, 20));
    var sy = Math.max(0.01, parseNum(cfg.spacingY, 20));
    var maxX = Math.max(0, parseNum(cfg.maxX, 100));
    var maxY = Math.max(0, parseNum(cfg.maxY, frame.hasZ && cfg.useSlopeY ? frame.slopeAB : frame.horizAB));

    var cosT = (cfg.useSlopeY && frame.hasZ) ? frame.cosTheta : 1.0;
    var sinT = (cfg.useSlopeY && frame.hasZ) ? frame.sinTheta : 0.0;

    var maxCols = 500;
    var points = [];
    var examinedCells = 0;

    // Only include complete grid squares: gx + sx <= maxX and gy + sy <= maxY
    for (var gx = 0; gx + sx <= maxX + 1e-6; gx += sx) {
        var lineNum = Math.round(gx);
        for (var gy = 0; gy + sy <= maxY + 1e-6; gy += sy) {
            var staNum = Math.round(gy);
            var horizAlongY = gy * cosT;
            var worldX = a.x + frame.uxX * gx + frame.uyX * horizAlongY;
            var worldY = a.y + frame.uxY * gx + frame.uyY * horizAlongY;

            if (includeCellFn) {
                if (++examinedCells > 50000)
                    return { error: "Polygon grid exceeds 50,000 candidate cells. Increase spacing.", points: [], frame: frame };
                var cellX = frame.uxX * sx;
                var cellY = frame.uxY * sx;
                var alongX = frame.uyX * sy * cosT;
                var alongY = frame.uyY * sy * cosT;
                var included = includeCellFn([
                    { x: worldX, y: worldY },
                    { x: worldX + cellX, y: worldY + cellY },
                    { x: worldX + cellX + alongX, y: worldY + cellY + alongY },
                    { x: worldX + alongX, y: worldY + alongY }
                ]);
                if (included !== true && included !== false)
                    return { error: "Could not test grid cells against the selected polygon.", points: [], frame: frame };
                if (!included) continue;
            }
            if (points.length >= maxCols) {
                return { error: "Grid capped at " + maxCols + " points. Increase spacing or reduce Max X/Y.", points: points, frame: frame };
            }

            // Default interpolated Z from A->B slope
            var interpZ = frame.hasZ ? (a.z + gy * sinT) : null;
            var zInfo = { z: interpZ, src: frame.hasZ ? "Slope_Interp" : "Missing" };

            // If DEM mode is selected, sample the DEM at each individual grid corner
            if (cfg.zMode === "dem" && cfg.demLayerName && typeof sampleDemFn === "function") {
                var demVal = sampleDemFn(cfg.demLayerName, worldX, worldY);
                if (demVal !== null && demVal !== undefined && !isNaN(demVal)) {
                    zInfo = { z: Number(demVal), src: "DEM" };
                } else if (interpZ !== null) {
                    zInfo = { z: interpZ, src: "Slope (DEM NoData)" };
                }
            }

            points.push({
                id: "L" + lineNum + "_S" + staNum,
                line: lineNum,
                station: staNum,
                grid_x: Number(gx.toFixed(3)),
                grid_y: Number(gy.toFixed(3)),
                x: Number(worldX.toFixed(3)),
                y: Number(worldY.toFixed(3)),
                z: zInfo.z !== null ? Number(zInfo.z.toFixed(3)) : null,
                z_src: zInfo.src
            });
        }
    }

    return { error: null, points: points, frame: frame };
}

function toCsv(points) {
    var lines = ["id,line,station,grid_x,grid_y,X,Y,Z,z_src"];
    for (var i = 0; i < points.length; i++) {
        var p = points[i];
        lines.push([
            p.id, p.line, p.station, p.grid_x, p.grid_y,
            p.x, p.y, (p.z !== null ? p.z : ""), p.z_src
        ].join(","));
    }
    return lines.join("\n");
}