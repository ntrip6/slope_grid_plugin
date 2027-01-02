# Quickstart

## Before you start

- Use a QField project with a **projected CRS** (for example, UTM or State Plane). Geographic latitude/longitude CRS in decimal degrees is not supported.
- Creating a GeoPackage requires QField 4.1.3 or later.
- To use DEM elevation, load a Digital Elevation Model (DEM) raster into the project.

## Generate a grid

1. Prior to opening Plugin select two points, a line, or a polygon in the active layer before opening the plugin. The points become A and B; for lines or polygons the orientation of first feature is used as a baseline. Alternatively, tap the map to create the A->B baseline.
2. Choose an elevation source: **Existing DEM** or **GNSS Z**.
3. If fewer than two points and no line or polygon are selected, set **Point A** and **Point B** using GNSS, **Tap Map**, or coordinates on the **Coordinates** tab.
4. Set **Spacing X** and **Spacing Y**. Values use the project CRS units.
5. For selected points, a line, or a manual A–B baseline, use **Use A-B Baseline** to set the length, **Fill Map View** to recalculate the extent, or edit the maximum values on the **Coordinates** tab. A selected polygon sets its extent automatically.
6. Tap **Generate** and review the preview. Distances along A–B use slope distance when both elevations are available, and horizontal distance otherwise.
7. Export the points:
   - **Save Points** adds the grid to an editable active Point layer; if the layer is already being edited, save its edits in QField. If no editable Point layer is active, it creates a dated GeoPackage in the project folder.
   - **Copy CSV** copies them to the clipboard.

Use **Coordinates** to select the DEM and edit point coordinates, endpoint elevations, and maximum extents. In Existing DEM mode, grid-point elevations are still sampled from the DEM; endpoint edits change the baseline slope. In GNSS Z mode, endpoint elevations can be interpolated across the grid. Clearing an edited selected-baseline elevation makes it missing; selecting a different baseline resets the overrides.
Use **×** in the dialog header to close it without clearing the current grid.
The status area shows selection and point-setting progress, baseline measurements,
and grid width in project CRS units. A successful save or copy resets and closes
the dialog without clearing the QField selection. Saved GeoPackages include a
matching `.qml` style file: keep the files together to show bold, dark-purple
7 pt `grid_id` labels at 1:1000 or closer, with dark-purple X markers.

A selected line uses the endpoints of its first part in digitized order. A
selected polygon is filled using its rotated bounding rectangle for alignment
and extent. A point is generated for each cell intersecting the polygon,
including boundary contact, so some points may lie outside the polygon or in
holes. Selected geometry has no GNSS fix; use DEM or manual elevations for slope,
or the plugin uses horizontal distances.

If a layer save stops partway through, check the layer and its edit buffer before
regenerating; some points, including the failed point, may already be present.

## If something goes wrong

- **Geographic CRS error:** Switch to a projected CRS.
- **No DEM values:** Confirm the raster is loaded and covers the grid.
- **No GNSS elevation:** Check for an active GNSS fix with altitude, or switch elevation mode.
- **GeoPackage export fails:** Check that the project is saved and its folder is writable.
- **Grid exceeds the point limit:** Increase spacing or reduce the extent.

For more details, see [README.md](README.md).