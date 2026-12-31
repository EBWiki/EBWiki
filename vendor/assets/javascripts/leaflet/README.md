# Vendored Leaflet

The case map on `/maps` uses these libraries. Case pages load none of them. They are copied
into the repository so the map does not depend on a third-party script host at runtime.

| Library | Version | Source | License |
| --- | --- | --- | --- |
| Leaflet | 1.9.4 | npm package `leaflet@1.9.4`, `dist/` | BSD 2-Clause (`LICENSE-leaflet.txt`) |
| Leaflet.markercluster | 1.5.3 | npm package `leaflet.markercluster@1.5.3`, `dist/` | MIT (`LICENSE-leaflet.markercluster.txt`) |

Files:

- `vendor/assets/javascripts/leaflet/leaflet.js` and `leaflet.markercluster.js`
- `vendor/assets/stylesheets/leaflet/leaflet.css`, `MarkerCluster.css` and `MarkerCluster.Default.css`
- `vendor/assets/images/leaflet/*.png` (marker icons and layer control images)

The only change from the published files is that the `//# sourceMappingURL=` comment line was
removed from both JavaScript files, because the `.map` files are not vendored and Sprockets
would otherwise look for them.

The stylesheet still refers to `images/marker-icon.png` and `images/layers.png`. The case map
does not use those paths: `lib/assets/javascripts/case_map/case_map.js` sets the marker icon
URLs from the fingerprinted asset paths that the page passes in, and
`lib/assets/stylesheets/case_map.scss` points the image rules at the fingerprinted copies.

To upgrade, download the new versions with `npm pack leaflet@<version>` and
`npm pack leaflet.markercluster@<version>`, copy the same `dist/` files over these, remove the
`sourceMappingURL` lines again, update this table and run the case map tests listed in
`docs/MAPPING_CASES.md`.
