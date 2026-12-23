// Adapted from God's Eye View (MIT License, Copyright (c) 2026 Bilawal Sidhu)
// https://github.com/bilawalsidhu/gods-eye-view — src/maps/defaultSources.js (simplified)
import * as Cesium from 'cesium';
import { createEsriImagery, createOsmImagery, ESRI_ATTRIBUTION_HTML, OSM_ATTRIBUTION_HTML } from './imagery.js';
import { createKeylessTerrain } from './terrain.js';

async function applyImagery(viewer, imageryProvider) {
  viewer.imageryLayers.removeAll();
  const provider = await imageryProvider;
  viewer.imageryLayers.addImageryProvider(provider);
  return provider;
}

function registerOsmFallback(viewer, activeProvider, switchedRef) {
  const switchToOsm = async () => {
    if (viewer.isDestroyed() || switchedRef.current) return;
    switchedRef.current = true;
    console.warn('[EBWiki globe] Esri imagery failed at runtime; using OSM.');
    await applyImagery(viewer, createOsmImagery());
  };

  if (activeProvider?.errorEvent) {
    activeProvider.errorEvent.addEventListener(switchToOsm);
  }

  const esriLayer = viewer.imageryLayers.get(0);
  if (esriLayer?.errorEvent) {
    esriLayer.errorEvent.addEventListener(switchToOsm);
  }
}

export async function applyKeylessImageryStack(viewer) {
  const terrainResult = await createKeylessTerrain();
  viewer.terrainProvider = terrainResult.provider;

  const switchedRef = { current: false };
  let activeProvider;

  try {
    activeProvider = await applyImagery(viewer, createEsriImagery());
  } catch (error) {
    console.warn('[EBWiki globe] Esri imagery failed; using OSM.', error);
    activeProvider = await applyImagery(viewer, createOsmImagery());
    switchedRef.current = true;
  }

  if (!switchedRef.current) {
    registerOsmFallback(viewer, activeProvider, switchedRef);
  }

  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(ESRI_ATTRIBUTION_HTML, true),
  );
  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(OSM_ATTRIBUTION_HTML, true),
  );
}