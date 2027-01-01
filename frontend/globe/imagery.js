// Adapted from God's Eye View (MIT License, Copyright (c) 2026 Bilawal Sidhu)
// https://github.com/bilawalsidhu/gods-eye-view — src/maps/imagery.js
import * as Cesium from 'cesium';

export const ESRI_ATTRIBUTION_HTML =
  '<a href="https://www.esri.com" target="_blank" rel="noopener">Powered by Esri</a>';

export const OSM_ATTRIBUTION_HTML =
  '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors';

// A pale basemap, so the case pins are the strongest thing on the globe.
export function createLightGrayImagery() {
  return Cesium.ArcGisMapServerImageryProvider.fromUrl(
    'https://services.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer',
    {
      credit: 'Esri, HERE, Garmin, OpenStreetMap contributors and the GIS user community',
      enablePickFeatures: false,
    },
  );
}

// Cesium ships this picture of the Earth with the viewer, so it needs no map service.
export function createBundledImagery() {
  return Cesium.TileMapServiceImageryProvider.fromUrl(
    Cesium.buildModuleUrl('Assets/Textures/NaturalEarthII'),
  );
}

export const LIGHT_GRAY_LOOK = { brightness: 1.06, contrast: 0.92 };

// The bundled picture is full colour, so it is washed out to match.
export const BUNDLED_LOOK = { saturation: 0.05, brightness: 1.9, contrast: 0.55, gamma: 1.4 };
