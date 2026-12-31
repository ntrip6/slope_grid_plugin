# CHANGELOG

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [0.2.0] - 2026-12-31

### Added
- Auto-fill grid extent from map canvas view
  - Max X/Y automatically calculated when Points A and B are set
  - Updates on subsequent edits to point coordinates
  - Respects spacing values during calculation
- Comprehensive documentation suite
  - `README.md`: Complete user guide with workflow, features, troubleshooting
  - `QUICKSTART.md`: 5-minute quick reference
  - `API.md`: Full technical API reference with examples
  - `DOCUMENTATION.md`: Summary of all changes and structure

### Changed
- **Grid generation logic** now excludes partial grid squares
  - Loop condition changed from `gx <= maxX` to `gx + spacingX <= maxX`
  - Loop condition changed from `gy <= maxY` to `gy + spacingY <= maxY`
  - Effect: Only complete grid squares within extent are generated
  - Cleaner output, no edge-case partial cells

- **CRS error messages** now explicitly mention geographic decimal degrees
  - In `updateFrameSummary()`: "ERROR: Project CRS is geographic (decimal degrees). This plugin requires a projected CRS (UTM, US feet, etc.)."
  - In `runGenerate()`: "Cannot generate grid in geographic (decimal degree) CRS. Switch to a projected CRS (UTM, US feet, etc.)."
  - Makes it clear why geographic CRS is unsupported

### Fixed
- Improved geographic CRS detection messaging (was ambiguous about "degrees")

### Technical Details
- **Files modified:**
  - `main.qml`: Added auto-fill logic to `updateFrameSummary()`, enhanced error messages
  - `slope_math.js`: Updated grid generation loop conditions, added documentation
  - `build/slope_grid/*`: Updated with latest code and documentation

---

## [0.1.0] - Initial Release

### Added
- Core slope-compensated grid generation
- 3-tier Z-elevation resolution (Manual → DEM → GNSS)
- Support for projected CRS (UTM, US feet, decimal feet)
- DEM/LiDAR raster sampling
- GNSS position capture with altitude
- Manual Z-elevation entry
- Multiple export methods (active layer, CSV)
- Up to 500 points per grid generation
- Interactive map picking (Tap Map)
- Real-time slope and azimuth display
- Grid preview (first 20 points)

### Features
- Local coordinate frame with slope compensation
- Automatic DEM sampling at each grid point
- Graceful fallback between elevation sources
- Complete grid generation with configurable spacing

---

## Support & Versioning

This plugin follows Semantic Versioning:
- **MAJOR.MINOR.PATCH**
- MAJOR version for incompatible API or QField changes
- MINOR version for backward-compatible feature additions
- PATCH version for bug fixes

Minimum QField version: **4.0**  
Current target QField version: **4.4+**

---
