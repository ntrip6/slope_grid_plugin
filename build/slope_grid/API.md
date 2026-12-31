# slope_math.js API Reference

Core mathematics library for the Slope-Grid Layout plugin. Provides functions for coordinate transforms, grid generation, and Z-elevation resolution.

---

## Utility Functions

### `parseNum(val, fallback)`

Parses a string or number value, with comma/period normalization.

**Parameters:**
- `val` {any} — Value to parse (string, number, or null)
- `fallback` {number} — Default value if parsing fails

**Returns:** {number} — Parsed number, or fallback if invalid

**Example:**
```javascript
parseNum("123.45", 0)        // → 123.45
parseNum("123,45", 0)        // → 123.45 (comma-to-period conversion)
parseNum("", 100)            // → 100 (empty string uses fallback)
parseNum(null, 100)          // → 100 (null uses fallback)
```

---

## Z-Elevation Resolution

### `resolvePointZ(x, y, mode, demLayerName, gnssZ, manualZ, sampleDemFn)`

Resolves Z elevation using 3-tier priority: Manual → DEM → GNSS.

**Parameters:**
- `x` {number} — X coordinate (easting)
- `y` {number} — Y coordinate (northing)
- `mode` {string} — Z mode: `"manual"`, `"dem"`, or `"gnss"`
- `demLayerName` {string} — Name of DEM raster layer (or empty if not applicable)
- `gnssZ` {number|null} — GNSS ellipsoidal height (or null)
- `manualZ` {string|number} — Manual Z value (or empty)
- `sampleDemFn` {function} — Callback to sample DEM: `fn(layerName, x, y) → number|null`

**Returns:** {object}
```javascript
{
  z: number|null,     // Resolved elevation (null if missing)
  src: string         // Source: "Manual", "DEM", "GNSS", or "Missing"
}
```

**Mode Behavior:**

- **`"manual"`**: Returns manualZ if valid, else {z: null, src: "Missing"}
- **`"dem"`**: 
  - Tries to sample DEM at (x, y)
  - Falls back to gnssZ if DEM returns NoData or is outside extent
  - Falls back to null if no GNSS available
- **`"gnss"`**: Returns gnssZ if valid, else {z: null, src: "Missing"}

**Example:**
```javascript
var result = resolvePointZ(
  123456.5, 654321.2,          // x, y
  "dem",                        // mode
  "USGS_DEM",                   // demLayerName
  1250.5,                       // gnssZ
  "",                           // manualZ
  sampleDemFunction             // callback
);
// → { z: 1248.3, src: "DEM" }
```

---

## Coordinate Transform & Frame Building

### `buildFrame(a, b)`

Constructs a local coordinate frame from baseline points A and B.

**Parameters:**
- `a` {object} — Point A: `{x, y, z}`
- `b` {object} — Point B: `{x, y, z}`

**Returns:** {object|null} — Frame object (null if A and B are identical)

**Frame Object Properties:**
```javascript
{
  origin: object,          // Point A {x, y, z}
  horizAB: number,         // Horizontal distance A→B (meters/feet)
  slopeAB: number,         // 3D slope distance A→B (if Z present)
  dz: number,              // Vertical rise B - A
  hasZ: boolean,           // Both A and B have valid Z values
  slopeDeg: number,        // Slope angle in degrees (0° if 2D)
  slopePct: number,        // Slope as percentage (0% if 2D)
  cosTheta: number,        // cos(slope angle) for distance correction
  sinTheta: number,        // sin(slope angle) for elevation interpolation
  uyX: number,             // Unit vector Y: X component (along A→B)
  uyY: number,             // Unit vector Y: Y component (along A→B)
  uxX: number,             // Unit vector X: X component (perpendicular)
  uxY: number,             // Unit vector X: Y component (perpendicular)
  azimuthDeg: number       // Bearing from A to B in degrees (0–360)
}
```

**Local Coordinate System:**
- **Local Y:** Runs along A→B baseline (left edge)
- **Local X:** Perpendicular to A→B, running to the right
- **Origin:** Point A (0, 0)

**Example:**
```javascript
var frame = buildFrame(
  {x: 1000, y: 2000, z: 100},
  {x: 1100, y: 2050, z: 105}
);
// → {
//   horizAB: 111.80,
//   slopeAB: 111.81,
//   dz: 5,
//   hasZ: true,
//   slopeDeg: 2.56,
//   slopePct: 4.47,
//   azimuthDeg: 26.57,
//   ...
// }
```

---

## Grid Extent Calculation

### `computeMaxFromExtent(a, b, extent, spacingX, spacingY, useSlopeY)`

Calculates grid extent bounds from map view by projecting canvas corners into local coordinates.

**Parameters:**
- `a` {object} — Point A: `{x, y, z}`
- `b` {object} — Point B: `{x, y, z}`
- `extent` {object} — Map canvas extent: `{xMinimum, yMinimum, xMaximum, yMaximum}`
- `spacingX` {number} — X-axis grid spacing (perpendicular to A→B)
- `spacingY` {number} — Y-axis grid spacing (along A→B)
- `useSlopeY` {boolean} — Apply slope correction to Y extent

**Returns:** {object|null}
```javascript
{
  maxX: number,     // Rounded-up max X (nearest spacingX multiple)
  maxY: number      // Rounded-up max Y (nearest spacingY multiple)
}
```

**Behavior:**
- Projects all 4 corners of map extent into local frame coordinates
- Finds maximum positive local X and Y values
- If `useSlopeY=true` and slope exists, corrects Y by dividing by cosTheta
- Rounds up each dimension to nearest grid spacing multiple

**Example:**
```javascript
var res = computeMaxFromExtent(
  {x: 1000, y: 2000, z: 100},
  {x: 1100, y: 2050, z: 105},
  {xMinimum: 900, yMinimum: 1900, xMaximum: 1200, yMaximum: 2100},
  20, 20,                        // spacingX, spacingY
  true                           // useSlopeY
);
// → { maxX: 220, maxY: 160 }
```

---

## Grid Generation

### `generateGrid(cfg, sampleDemFn)`

Generates a grid of points in project CRS coordinates with optional DEM sampling.

**Parameters:**
- `cfg` {object} — Configuration object:
  ```javascript
  {
    a: {x, y, z},            // Point A
    b: {x, y, z},            // Point B
    spacingX: number|string, // Perpendicular spacing (default 20)
    spacingY: number|string, // Along-baseline spacing (default 20)
    maxX: number|string,     // Max perpendicular extent (default 100)
    maxY: number|string,     // Max baseline extent (default auto)
    useSlopeY: boolean,      // Apply slope distance (default true)
    zMode: string,           // "dem", "gnss", or "manual"
    demLayerName: string     // DEM layer name (if zMode="dem")
  }
  ```
- `sampleDemFn` {function} — Callback to sample DEM: `fn(layerName, x, y) → number|null`

**Returns:** {object}
```javascript
{
  error: string|null,       // Error message (null if successful)
  points: Array,            // Grid point array
  frame: object|null        // Local frame object
}
```

**Grid Point Object:**
```javascript
{
  id: "L20_S40",            // Identifier (Line 20, Station 40)
  line: 20,                 // X-axis index (perpendicular)
  station: 40,              // Y-axis index (along baseline)
  grid_x: 400.000,          // Local X coordinate
  grid_y: 800.000,          // Local Y coordinate
  x: 1234.567,              // Project CRS easting
  y: 5678.901,              // Project CRS northing
  z: 1250.345,              // Elevation (or null if missing)
  z_src: "DEM"              // Source: "DEM", "GNSS", "Manual", "Slope_Interp", etc.
}
```

**Key Behaviors:**
- **Complete Grid Squares Only:** Only includes points where `gx + spacingX <= maxX` and `gy + spacingY <= maxY`
  - Partial grid squares at boundaries are excluded
- **Z-Elevation Priority:**
  - If `zMode="dem"`: samples DEM at each point, falls back to slope interpolation
  - If `zMode="gnss"`: uses provided gnssZ
  - If `zMode="manual"`: interpolates from manual A/B Z values
- **Error Handling:**
  - Returns error if A and B are identical
  - Returns error if grid exceeds 500 points
  - Gracefully handles missing DEM data

**Example:**
```javascript
var result = generateGrid({
  a: {x: 1000, y: 2000, z: 100},
  b: {x: 1100, y: 2050, z: 105},
  spacingX: 20,
  spacingY: 20,
  maxX: 200,
  maxY: 150,
  useSlopeY: true,
  zMode: "dem",
  demLayerName: "USGS_DEM"
}, sampleDemFunction);

if (result.error) {
  console.log("Error: " + result.error);
} else {
  console.log("Generated " + result.points.length + " points");
}
```

---

## CSV Export

### `toCsv(points)`

Converts grid points to CSV format suitable for import into GIS software.

**Parameters:**
- `points` {Array} — Grid point array from `generateGrid()`

**Returns:** {string} — CSV text with header row and data rows

**CSV Format:**
```
id,line,station,grid_x,grid_y,X,Y,Z,z_src
L0_S0,0,0,0.000,0.000,1000.000,2000.000,100.000,Manual
L20_S20,20,20,400.000,400.000,1234.567,5678.901,1250.345,DEM
...
```

**Example:**
```javascript
var csv = toCsv(computedPoints);
console.log(csv);
// → (CSV string ready for clipboard/file export)
```

---

## Usage in Main Plugin

The `main.qml` file uses these functions as follows:

```qml
// Resolve Z for a single point
var zRes = SlopeMath.resolvePointZ(x, y, zMode, demName, gnssZ, manualZ, sampleDem);

// Update baseline frame and calculate extent
var frame = SlopeMath.buildFrame(a, b);
var extent = SlopeMath.computeMaxFromExtent(a, b, mapExtent, sx, sy, useSlopeY);

// Generate full grid
var result = SlopeMath.generateGrid(config, sampleDem);

// Export to CSV
var csv = SlopeMath.toCsv(result.points);
```

---

## Constants & Tolerances

- **Floating-point tolerance:** `1e-9` (for detecting near-zero distances)
- **Maximum grid points:** 500 (hard limit to prevent performance issues)
- **Minimum spacing:** 0.01 units (enforced to prevent infinite loops)
- **Z precision:** 3 decimal places (millimeters in metric systems)

---

## Error Handling

All functions gracefully handle invalid inputs:
- **parseNum**: Returns fallback for non-numeric input
- **resolvePointZ**: Returns `{z: null, src: "Missing"}` for missing values
- **buildFrame**: Returns `null` if A and B are identical
- **generateGrid**: Returns error message in result object
- **computeMaxFromExtent**: Returns `null` if frame is null or extent is invalid

---
