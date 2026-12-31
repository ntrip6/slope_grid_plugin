# Quickstart

## Before you start

- Use a QField project with a **projected CRS** (for example, UTM or State Plane). Geographic latitude/longitude CRS in decimal degrees is not supported.
- To save generated points, select an editable Point layer as the active layer.
- To use DEM elevation, load a DEM/LiDAR raster into the project.

## Generate a grid

1. Open the plugin from its toolbar icon.
2. Choose an elevation source: **DEM / LiDAR**, **GNSS Z**, or **Manual**.
3. Set **Point A** and **Point B** using GNSS, **Tap Map**, or manually entered coordinates.
4. Set **Spacing X** and **Spacing Y**. Values use the project CRS units.
5. Check the map-view extent. Tap **Fill Map View** to recalculate it, or edit the maximum values.
6. Choose whether to use slope distance along A–B.
7. Tap **Generate** and review the preview.
8. Export the points:
   - **Save Active** writes them to the active Point layer.
   - **Copy CSV** copies them to the clipboard.

## If something goes wrong

- **Geographic CRS error:** Switch to a projected CRS.
- **No DEM values:** Confirm the raster is loaded and covers the grid.
- **No GNSS elevation:** Check for an active GNSS fix with altitude, or switch elevation mode.
- **Points do not save:** Select an editable Point layer as the active layer.
- **Grid exceeds the point limit:** Increase spacing or reduce the extent.

For more details, see [README.md](README.md).