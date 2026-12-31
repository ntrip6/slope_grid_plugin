# Slope-Grid Layout for QField

A QField plugin for generating a regular grid from a Point A–Point B baseline. It supports elevation from a DEM/LiDAR raster, GNSS, or manually entered values.

## Requirements

- QField 4.0 or later
- A **projected CRS**, such as UTM or State Plane. Geographic CRS in decimal degrees (latitude/longitude) is not supported.
- An editable Point layer if you want to use **Save Active**
- A DEM or LiDAR raster loaded in the project if you want DEM elevation values

## Features

- Set baseline points A and B using GNSS, the map, or manual coordinates.
- Generate a grid perpendicular to the A–B baseline.
- Choose DEM/LiDAR, GNSS, or manual elevation.
- Calculate the grid extent from the current map view, with manual adjustment available.
- Preview generated points.
- Save points to the active Point layer or copy them as CSV.

## Install

1. Obtain the plugin ZIP.
2. In QField, open the plugin manager and install/import the ZIP.
3. Enable the plugin and grant its requested permissions.
4. Open a project using a projected CRS and tap the plugin icon.

QField’s plugin-manager options can vary by version. See the [QField plugin guide](https://docs.qfield.org/how-to/advanced-how-tos/plugins/) for the current workflow.

## Use the plugin

1. Choose an elevation source: **DEM / LiDAR**, **GNSS Z**, or **Manual**.
2. Set **Point A** and **Point B**. Use GNSS, **Tap Map**, or enter coordinates.
3. Set **Spacing X** and **Spacing Y**. These use the project CRS units.
4. Set the extent. The plugin can fill it from the map view; use **Fill Map View** after changing the view, or edit the maximum values manually.
5. Choose whether to use slope distance along A–B, then tap **Generate**.
6. Review the preview.
7. Choose **Save Active** to write to the active Point layer, or **Copy CSV** to copy the results.

The plugin generates complete grid cells only. It limits a generated grid to 500 points.

## Elevation notes

- **DEM / LiDAR:** Samples the selected raster. If a sample is unavailable, the plugin may use slope interpolation when A and B have elevation values.
- **GNSS Z:** Uses GNSS elevation when available. Use the GNSS button to set points with GNSS elevation.
- **Manual:** Enter elevation values for A and B; the plugin interpolates between them.

## Troubleshooting

- **Geographic CRS error:** Reproject the project to a projected CRS before generating a grid.
- **No DEM elevation:** Check that the raster is loaded and that the grid falls within its coverage.
- **GNSS elevation missing:** Check that GNSS is active and has a valid altitude fix, or use DEM/Manual mode.
- **Save Active fails:** Select an editable Point layer as the active layer.
- **Too many points:** Increase spacing or reduce the grid extent.

## Create the plugin ZIP

Run from the repository root. The ZIP should contain `main.qml`, `slope_math.js`, `metadata.txt`, and `icon.svg` directly at its root.

**Bash:**

```bash
rm -f slope_grid.zip && zip -j slope_grid.zip main.qml slope_math.js metadata.txt icon.svg
```

Check the archive contents with:

```bash
unzip -l slope_grid.zip
```