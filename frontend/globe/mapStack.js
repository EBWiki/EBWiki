// Adapted from God's Eye View (MIT License, Copyright (c) 2026 Bilawal Sidhu)
// https://github.com/bilawalsidhu/gods-eye-view — src/maps/defaultSources.js (simplified)
import * as Cesium from 'cesium';
import {
  BUNDLED_LOOK,
  createBundledImagery,
  createLightGrayImagery,
  ESRI_ATTRIBUTION_HTML,
  LIGHT_GRAY_LOOK,
  OSM_ATTRIBUTION_HTML,
} from './imagery.js';
import { createKeylessTerrain } from './terrain.js';

async function applyImagery(viewer, imageryProvider, look, canUseViewer) {
  if (!canUseViewer()) return null;
  const provider = await imageryProvider;
  if (!canUseViewer()) return null;
  viewer.imageryLayers.removeAll();
  Object.assign(viewer.imageryLayers.addImageryProvider(provider), look);
  return provider;
}

function registerBundledFallback(viewer, activeProvider, switchedRef, canUseViewer) {
  const switchToBundled = async () => {
    if (!canUseViewer() || switchedRef.current) return;
    switchedRef.current = true;
    console.warn('[EBWiki globe] Esri imagery failed at runtime; using the bundled map.');
    await applyImagery(viewer, createBundledImagery(), BUNDLED_LOOK, canUseViewer);
  };

  if (activeProvider?.errorEvent) {
    activeProvider.errorEvent.addEventListener(switchToBundled);
  }

  const esriLayer = viewer.imageryLayers.get(0);
  if (esriLayer?.errorEvent) {
    esriLayer.errorEvent.addEventListener(switchToBundled);
  }
}

export async function applyKeylessImageryStack(viewer, canUseViewer = () => !viewer.isDestroyed()) {
  const terrainResult = await createKeylessTerrain();
  if (!canUseViewer()) return;

  viewer.terrainProvider = terrainResult.provider;

  const switchedRef = { current: false };
  let activeProvider;

  try {
    activeProvider = await applyImagery(viewer, createLightGrayImagery(), LIGHT_GRAY_LOOK, canUseViewer);
  } catch (error) {
    if (!canUseViewer()) return;
    console.warn('[EBWiki globe] Esri imagery failed; using the bundled map.', error);
    switchedRef.current = true;
    await applyImagery(viewer, createBundledImagery(), BUNDLED_LOOK, canUseViewer);
  }

  if (!canUseViewer()) return;

  if (!switchedRef.current && activeProvider) {
    registerBundledFallback(viewer, activeProvider, switchedRef, canUseViewer);
  }

  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(ESRI_ATTRIBUTION_HTML, true),
  );
  viewer.creditDisplay.addStaticCredit(
    new Cesium.Credit(OSM_ATTRIBUTION_HTML, true),
  );
}
