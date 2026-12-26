// Adapted from God's Eye View (MIT License, Copyright (c) 2026 Bilawal Sidhu)
// https://github.com/bilawalsidhu/gods-eye-view — src/maps/defaultSources.js (simplified)
import * as Cesium from 'cesium';
import { createEsriImagery, createOsmImagery, ESRI_ATTRIBUTION_HTML, OSM_ATTRIBUTION_HTML } from './imagery.js';
import { createKeylessTerrain } from './terrain.js';

async function applyImagery(viewer, imageryProvider, canUseViewer) {
  if (!canUseViewer()) return null;
  viewer.imageryLayers.removeAll();
  const provider = await imageryProvider;
  if (!canUseViewer()) return null;
  viewer.imageryLayers.addImageryProvider(provider);
  return provider;
}

function registerOsmFallback(viewer, activeProvider, switchedRef, canUseViewer) {
  const switchToOsm = async () => {
    if (!canUseViewer() || switchedRef.current) return;
    switchedRef.current = true;
    console.warn('[EBWiki globe] Esri imagery failed at runtime; using OSM.');
    await applyImagery(viewer, createOsmImagery(), canUseViewer);
  };

  if (activeProvider?.errorEvent) {
    activeProvider.errorEvent.addEventListener(switchToOsm);
  }

  const esriLayer = viewer.imageryLayers.get(0);
  if (esriLayer?.errorEvent) {
    esriLayer.errorEvent.addEventListener(switchToOsm);
  }
}

export async function applyKeylessImageryStack(viewer, canUseViewer = () => !viewer.isDestroyed()) {
  const terrainResult = await createKeylessTerrain();
  if (!canUseViewer()) return;

  viewer.terrainProvider = terrainResult.provider;

  const switchedRef = { current: false };
  let activeProvider;

  try {
    activeProvider = await applyImagery(viewer, createEsriImagery(), canUseViewer);
  } catch (error) {
    if (!canUseViewer()) return;
    console.warn('[EBWiki globe] Esri imagery failed; using OSM.', error);
    activeProvider = await applyImagery(viewer, createOsmImagery(), canUseViewer);
    switchedRef.current = true;
  }

  if (!canUseViewer()) return;

  if (!switchedRef.current && activeProvider) {
    registerOsmFallback(viewer, activeProvider, switchedRef, canUseViewer);
  }

  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(ESRI_ATTRIBUTION_HTML, true),
  );
  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(OSM_ATTRIBUTION_HTML, true),
  );
}