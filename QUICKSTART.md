# Quick Start Guide: Slope-Grid Layout Plugin

Get up and running in 5 minutes.

---

## 1. Install & Open

1. Place plugin folder in QField's plugins directory
2. Restart QField
3. Open a **projected CRS project** (UTM, US feet, etc.)
4. Tap the **plugin icon** (gray button with custom icon) in the toolbar

---

## 2. Set Points A and B

**Point A** (Origin):
- Tap **GNSS** to capture current position, OR
- Tap **Tap Map** then click on canvas, OR
- Manually type X, Y, Z values

**Point B** (Baseline endpoint):
- Same three options
- Defines the slope if both have Z values

**Status display** will show azimuth, distances, and slope once both points are set.

---

## 3. Configure Grid

**Default spacing** is 20 meters (or feet, depending on your CRS).

**Max X/Y** auto-fills from your current map view—if you zoom/pan, click **Fill Map View** to recalculate.

Check **"Use slope distance"** to apply 3D elevation along A→B (checked by default).

---

## 4. Generate & Export

Click **Generate** to create the grid.

**Export options:**
- **Save Active**: Saves points to your active Point layer in QField
- **Copy CSV**: Copies all points as CSV to clipboard (paste into Excel/GIS)

---

## 5. Requirements

✓ **Projected CRS** (UTM, US feet, feet, State Plane, etc.)  
✓ **Point layer** (for "Save Active" export)  
✓ DEM raster layer (optional, only if using Z mode = "DEM")  

❌ **NOT geographic degrees** (lat/lon will show error)

---

## Common Issues

| Problem | Solution |
|---------|----------|
| "Project CRS is geographic" error | Reproject to UTM or US feet in QField Settings |
| No DEM values | Load DEM raster layer; check it matches project CRS |
| GNSS Z not working | Ensure GNSS has 3D fix; use DEM or Manual mode instead |
| Too many points | Increase spacing or reduce Max X/Y values |
| Points not saving | Select Point layer as "Active Layer" in QField bottom menu |

---

## Tips

- **Pan/zoom map** to change the visible area, then grid auto-updates on next point edit
- **Manual Z override**: Switch to "Manual" mode and type Z directly in Point A/B fields
- **DEM sampling**: Plugin samples at each grid corner (great for natural terrain grids)
- **CSV export**: Useful for sharing grids with other team members or importing to desktop GIS

---

For detailed docs, see **README.md** and **API.md**.
