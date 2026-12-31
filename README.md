# Slope-Grid Layout Plugin for QField

A QField 4.0+ plugin that generates slope-compensated surface grids from an A-B baseline with automatic extent calculation based on map view, DEM/LiDAR sampling, GNSS elevation, or manual Z values.

**Version:** 0.2.0  
**Author:** Custom  
**Minimum QField:** 4.0

---

## Features

- **Flexible Z-Elevation Priority (3-tier):**
  - Manual Z (user-entered)
  - DEM / LiDAR raster layers (auto-sampled)
  - GNSS ellipsoidal height (fallback)

- **Slope-Compensated Grids:**
  - Define A→B baseline with optional 3D slope
  - Generate perpendicular grid points (local X direction)
  - Apply slope distance along A→B (local Y direction, optional)

- **Automatic Extent Calculation:**
  - Derives grid extent from current map canvas view
  - Updates Max X/Y automatically when Points A and B are set
  - Excludes partial grid squares (complete cells only)

- **Multiple Output Methods:**
  - Save to active Point layer in QField project
  - Export as CSV for external GIS tools
  - Displays preview of first 20 grid points

- **High Precision Support:**
  - Works in UTM, US feet, and decimal feet projected CRS
  - 10cm error tolerance (micro-precision geodesy not required)
  - Explicit rejection of geographic (decimal degree) CRS

---

## System Requirements

- **QField 4.0 or later** (tested on 4.4)
- **Projected Coordinate Reference System (CRS):**
  - ✓ UTM (all zones, metric)
  - ✓ US State Plane (feet)
  - ✓ Decimal feet or other projected systems
  - ✗ **Geographic decimal degrees** (not supported)

---

## Installation

1. Download the plugin folder or `.zip` archive
2. Place in QField's plugin directory:
   - **Android:** `/sdcard/Android/data/ch.opengis.qfield/files/plugins/`
   - **iOS:** App bundle plugins folder
   - **Desktop QField:** `~/.local/share/QField/plugins/` or `%APPDATA%\QField\plugins\`

3. Restart QField
4. Open your project in QField (must have projected CRS)
5. Tap the plugin icon in the toolbar to open the dialog

---

## Usage Workflow

### 1. **Set Up Your Project**
   - Ensure your QField project uses a **projected CRS** (UTM, US feet, etc.)
   - Load raster layers (DEM/LiDAR) if using Z mode = "DEM"
   - Create or select a Point layer as the active layer for output

### 2. **Choose Z-Elevation Source**
   - **DEM / LiDAR:** Select from available raster layers (auto-sampled at each grid point)
   - **GNSS Z:** Uses real-time GNSS ellipsoidal height
   - **Manual:** Enter Z values directly in Point A/B fields

### 3. **Define the A→B Baseline**
   - **Point A** (Origin): 
     - Tap **GNSS** button to capture current position (includes Z if available)
     - Tap **Tap Map** to click coordinates on canvas
     - Manually enter X, Y, Z in text fields
   
   - **Point B** (Far End):
     - Same options as Point A
     - Defines baseline slope if both have Z values
     - Local Y-axis runs along A→B; local X-axis runs perpendicular (to the right)

### 4. **Configure Grid Spacing**
   - **Spacing X:** Distance between perpendicular columns (meters/feet, default 20)
   - **Spacing Y:** Distance along A→B baseline (meters/feet, default 20)
   - **Use slope distance:** Checkbox to apply 3D slope along A→B (enabled by default)

### 5. **Set Grid Extent**
   - **Auto-fill:** Max X/Y are populated automatically from current map view when A and B are set
   - **Manual Override:** Edit Max X/Y fields directly if needed
   - **Buttons:**
     - **Use A→B Length:** Sets Max Y to the full A→B distance
     - **Fill Map View:** Recalculates Max X/Y from current map extent (useful after panning/zooming)

### 6. **Generate Grid**
   - Click **Generate**
   - Review preview (first 20 points)
   - Only complete grid squares are included (partial squares at boundaries are excluded)

### 7. **Export Results**
   - **Save Active:** Writes points to selected Point layer (creates feature for each point)
   - **Copy CSV:** Copies all points as CSV to clipboard:
     ```
     id,line,station,grid_x,grid_y,X,Y,Z,z_src
     L0_S0,0,0,0.000,0.000,123456.789,654321.012,1234.567,DEM
     ...
     ```

---

## Grid Output Format

Each generated point includes:

| Field | Description |
|-------|-------------|
| `id` | Unique identifier (e.g., `L20_S40` = Line 20, Station 40) |
| `line` | Column index (distance along local X perpendicular to A→B) |
| `station` | Row index (distance along local Y, from A toward B) |
| `grid_x` | Local grid X coordinate |
| `grid_y` | Local grid Y coordinate |
| `X` | Project CRS easting (longitude equivalent) |
| `Y` | Project CRS northing (latitude equivalent) |
| `Z` | Elevation (source-dependent) |
| `z_src` | Z source: `DEM`, `GNSS`, `Manual`, `Slope_Interp`, `Slope (DEM NoData)`, or `Missing` |

---

## Z-Elevation Priority System

The plugin resolves Z values in a priority order:

### **Mode: DEM / LiDAR**
1. Sample DEM raster at point (X, Y)
2. If DEM returns valid value → use DEM
3. If DEM NoData or outside extent → fall back to slope interpolation (if A→B has Z)
4. If no interpolation available → Z = missing

### **Mode: GNSS**
- Uses real-time GNSS ellipsoidal height
- Only available via **GNSS** button (not "Tap Map")

### **Mode: Manual**
- Uses user-entered Z values in Point A and B fields
- Interpolates Z for grid points along A→B slope

---

## Tips & Troubleshooting

### **CRS Issues**
- **Error: "Project CRS is geographic (decimal degrees)..."**
  - Solution: Reproject your QField project to a **projected CRS** (e.g., UTM Zone 10N)
  - Check in QField Settings > Project > Coordinate Reference System

### **No DEM Values Appearing**
- Confirm DEM raster layer is loaded in QField
- Check DEM layer's CRS matches project CRS
- Verify grid points fall within DEM extent

### **GNSS Elevation Missing**
- Ensure GNSS is active and has 3D fix (requires altitude data from receiver)
- Use **DEM** or **Manual** mode as fallback

### **Grid Too Small or Large**
- Adjust **Spacing X/Y** to change point density
- Pan/zoom map view, then click **Fill Map View** to recalculate extent
- Manually edit Max X/Y fields

### **Points Not Saving**
- Select an editable **Point layer** as Active Layer (bottom-left in QField)
- Layer must be Point geometry type
- Ensure layer has write permissions

### **Too Many Grid Points**
- Plugin caps at 500 points to prevent performance issues
- Reduce grid extent or increase spacing
- Error message shows exact limit

---

## Technical Details

### Math & Coordinate Transforms
- **Local Frame:** 
  - Origin at Point A
  - Local Y runs along A→B baseline
  - Local X runs perpendicular to right of A→B
  - Accounts for 3D slope when both A and B have Z values

- **Grid Point Generation:**
  - Transforms local (gx, gy) → world (X, Y, Z) in project CRS
  - Interpolates or samples Z at each point
  - Only includes complete grid squares (no partial cells)

### Supported CRS
- **Projected only:** UTM, US feet, decimal feet, State Plane, etc.
- **NOT supported:** Geographic decimal degrees (latlon)

### Performance
- Maximum 500 grid points per generation (by design)
- Real-time DEM sampling via QGIS expression evaluator
- Efficient clipping to map extent (avoids overshooting)

---

## File Structure

```
slope_grid_plugin/
├── README.md                 # This file
├── main.qml                  # Main QML UI and plugin logic
├── slope_math.js             # Core mathematics library
├── metadata.txt              # Plugin manifest
├── icon.svg                  # Plugin toolbar icon
└── build/slope_grid/         # Distributable plugin bundle
    ├── main.qml
    ├── slope_math.js
    ├── metadata.txt
    └── icon.svg
```

---

## Metadata

- **Name:** Slope-Grid Layout
- **Description:** Generate slope-compensated surface grids from an A-B baseline with DEM/LiDAR, GNSS, or manual Z elevation fallback and auto-GeoPackage export.
- **Version:** 0.2.0
- **Minimum QField Version:** 4.0
- **Author:** Custom

---

## License

(Specify your license here, if applicable)

---

## Support & Feedback

For issues, feature requests, or questions:
- Check the Troubleshooting section above
- Review QField's CRS settings
- Verify your project CRS is projected (not geographic)

---

## Changelog

### v0.2.0 (Current)
- Auto-fill grid extent from map view
- Discard partial grid squares (complete cells only)
- Enhanced CRS error messages (explicitly mention decimal degrees)
- Improved Z-elevation fallback logic

### v0.1.0
- Initial release

---
