# Quickstart

## Before you start

- Use a QField project with a **projected CRS** (for example, UTM or State Plane). Geographic latitude/longitude CRS in decimal degrees is not supported.
- Creating a GeoPackage requires QField 4.1.3 or later.
- To use DEM elevation, load a DEM/LiDAR raster into the project.

## Generate a grid

1. Optionally select a line or polygon in the active layer, then open the plugin from its toolbar icon. The first selected feature is used.
2. Choose an elevation source: **DEM / LiDAR**, **GNSS Z**, or **Manual**.
3. If no line or polygon is selected, set **Point A** and **Point B** using GNSS, **Tap Map**, or coordinates on the **Advanced** tab.
4. Set **Spacing X** and **Spacing Y**. Values use the project CRS units.
5. For a line or manual A–B baseline, tap **Fill Map View** to recalculate the extent, or edit the maximum values on the **Advanced** tab. A selected polygon sets its extent automatically.
6. Tap **Generate** and review the preview. Distances along A–B use slope distance when both elevations are available, and horizontal distance otherwise.
7. Export the points:
   - **Save Points** saves the grid. Without an editable active Point layer, it creates a dated GeoPackage in the project folder.
   - **Copy CSV** copies them to the clipboard.

Use **Advanced** to select the DEM and edit point coordinates and maximum extents.

A selected line uses the endpoints of its first part in digitized order. A
selected polygon is filled using its rotated bounding rectangle for alignment
and extent. A point is generated for each cell intersecting the polygon,
including boundary contact, so some points may lie outside the polygon or in
holes. Selected geometry has no GNSS fix; use DEM or manual elevations for slope,
or the plugin uses horizontal distances.

## If something goes wrong

- **Geographic CRS error:** Switch to a projected CRS.
- **No DEM values:** Confirm the raster is loaded and covers the grid.
- **No GNSS elevation:** Check for an active GNSS fix with altitude, or switch elevation mode.
- **GeoPackage export fails:** Check that the project is saved and its folder is writable.
- **Grid exceeds the point limit:** Increase spacing or reduce the extent.

For more details, see [README.md](README.md).