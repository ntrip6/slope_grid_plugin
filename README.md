# Grid Stakeout Plugin for QField

A QField plugin for generating a regular grid from selected points, a selected line or polygon, or a Point A–Point B baseline. It supports elevation from an existing DEM, GNSS, or manually entered values.

## Requirements

- QField 4.0 or later
- QField 4.1.3 or later to create a GeoPackage
- A **projected CRS**, such as UTM or State Plane. Geographic CRS in decimal degrees (latitude/longitude) is not supported.
- A DEM or LiDAR raster loaded in the project if you want DEM elevation values

## Features

- Define the grid orientation and slope using an A-B baseline. This can be created using one of several methods: 
  - two selected points or a selected line as the baseline, 
  - fill a selected polygon (uses polygon's west edge orientation) 
  - set baseline points A and B using GNSS, the map, or manual coordinates.
- Generate a grid perpendicular to the A–B baseline. The plugin provides slope distance on one axis (a ramp on A-B)
- Choose an existing DEM or GNSS elevation, and optionally edit endpoint elevations.
- Calculate the grid extent from the current map view, with manual adjustment available.
- Preview generated points.
- Save points to a local Geopackage or copy them as CSV.

## Install

<table>
  <tr>
    <th>Install steps</th>
    <th> </th>
  </tr>
  <tr>
    <td>
      <ol>
        <li>Obtain the plugin ZIP.</li>
        <li>In QField, open the plugin manager and install/import the ZIP.</li> 
        <li>Enable the plugin and grant its requested permissions.</li>
        <li>Open a project using a projected CRS and tap the plugin icon.</li>
      </ol>
    </td>
    <td>
      <img src="qr-grid-stakeout-url.jpg" width="100" height="100" alt="QR code for the GitHub repository">
    </td>
  </tr>
</table>
See the [QField plugin guide](https://docs.qfield.org/how-to/advanced-how-tos/plugins/) for more details.

## Use the plugin

1. Select two points, a line, or a polygon in the active layer before opening the plugin. The points become A and B; for lines or polygons, the first feature is used. Alternatively, tap the map to create A->B baseline.
2. Choose an elevation source: **Existing DEM** or **GNSS Z** for slope distance grid.
3. Set Grid **Spacing X** and **Spacing Y**. These use the project CRS units.
4. For selected points, a line, or a manual A–B baseline, set the extent. **Use A-B Baseline** sets grid length; **Fill Map View** sets the extent from the map. You can also edit the maximum values on the **Coordinates** tab. A selected polygon sets the extent automatically.
5. Tap **Generate**. Distances along A–B use slope distance when both elevations are available, and horizontal distance otherwise.
6. Review the preview.
7. Choose **Save Points** to save the grid, or **Copy CSV** to copy the results.

The status area shows selection and point-setting progress, baseline
measurements, and grid width in project CRS units. Width is the full-cell extent
across the grid, which may exceed the polygon itself. A successful save or copy
resets and closes the dialog; the QField selection itself is not cleared.

An editable active Point layer receives the generated points in its own CRS,
using the layer's default field values rather than grid IDs. Elevation is stored
in the geometry only if the layer supports Z; use GeoPackage export to retain
the grid ID and elevation attributes. If the layer is already being edited,
save its edits in QField. If a save stops partway through, check the layer and
its edit buffer before regenerating: some points, including the failed point,
may already be present.

When no editable Point layer is active, **Save Points** creates a dated
GeoPackage in the project folder and adds it to the map. A matching `.qml`
style file uses dark-purple X markers and bold 7 pt `grid_id` labels at
1:1000 or closer.
Keep the style file alongside the GeoPackage.

After choosing **Tap Map**, tap the desired location on the map. To cancel the
pick, reopen the plugin using its toolbar icon.
Use **Coordinates** to select the DEM and edit point coordinates, endpoint elevations, and maximum extents.

Generated grids are limited to 500 points.

## Troubleshooting

- **Geographic CRS error:** Reproject the project to a projected CRS (e.g., UTM) before generating a grid.
- **No DEM elevation:** Check that the raster is loaded and that the grid falls within its coverage.
- **GNSS elevation missing:** Check that GNSS is active and has a valid altitude fix, use Existing DEM, or enter endpoint elevations manually on **Coordinates** tab.
- **GeoPackage export fails:** Check that the project is saved and its folder is writable.
- **Too many points:** Increase spacing or reduce the grid extent.

## Pull requests welcome.

## Create the plugin ZIP (if code changes are made)

If changes are made to a repo clone you must regenerate .Zip file for use in QField.  
Run from the repository root. The ZIP should contain `main.qml`, `slope_math.js`, `metadata.txt`, and `icon.svg` directly at its root.

**Bash:**

```bash
rm -f grid_stakeout_plugin.zip && zip -j grid_stakeout_plugin.zip main.qml slope_math.js metadata.txt icon.svg
```
