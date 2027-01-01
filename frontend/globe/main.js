// EBWiki cases globe — Cesium viewer with keyless imagery (Esri, then OSM).
// Map stack patterns adapted from God's Eye View (MIT License, Copyright (c) 2026 Bilawal Sidhu)
// https://github.com/bilawalsidhu/gods-eye-view
import { loadCases } from './casesApi.js';
import { applyKeylessImageryStack } from './mapStack.js';
import { useOpeningView } from './openingView.js';
import { awaitParallelBootStep, createCanUseViewer } from './viewerGuard.js';

const CASE_LINK_ATTRS = 'target="_top" rel="noopener noreferrer"';
const PAGE_COLOR = '#FAFBFC';
const LAND_COLOR = '#EEF2F6';
const PIN_FILL = 'rgba(106, 139, 187, 0.85)';
// Dark enough to stand out from the pale land and sea at 3:1 or better.
const PIN_RIM = '#3F5F8F';
// The case details are drawn in the map library's own frame, which the page's styles do not reach.
const INFO_TEXT_STYLE = 'color:#1F2630;font:14px/1.5 sans-serif';
const INFO_LINK_STYLE = 'display:block;padding:12px 0;line-height:20px;color:#2F5488';
// Pins and groups are drawn on a square this size, which is also the area a finger can press.
const PIN_TARGET = 44;

function readConfig() {
  const node = document.getElementById('globe-config');
  if (!node) return {};
  try {
    return JSON.parse(node.textContent || '{}');
  } catch {
    return {};
  }
}

function webglAvailable() {
  try {
    const canvas = document.createElement('canvas');
    return Boolean(
      window.WebGLRenderingContext &&
        (canvas.getContext('webgl') || canvas.getContext('experimental-webgl')),
    );
  } catch {
    return false;
  }
}

function showFlatMapFallback(config) {
  const notice = document.getElementById('globe-no-webgl');
  const viewport = document.getElementById('globe-viewport');
  if (notice) notice.hidden = false;
  if (viewport) viewport.hidden = true;
  const link = document.getElementById('globe-flat-map-link');
  if (link && config.flatMapUrl) {
    link.href = config.flatMapUrl;
  }
}

function showGlobeBootError() {
  const notice = document.getElementById('globe-boot-error');
  const viewport = document.getElementById('globe-viewport');
  if (notice) notice.hidden = false;
  if (viewport) viewport.hidden = true;
}

function escapeHtml(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatDate(isoDate) {
  if (!isoDate) return '';
  const dateOnly = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDate);
  const parsed = dateOnly
    ? new Date(Number(dateOnly[1]), Number(dateOnly[2]) - 1, Number(dateOnly[3]))
    : new Date(isoDate);
  if (Number.isNaN(parsed.getTime())) return isoDate;
  return parsed.toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  });
}

function locationLabel(point) {
  const parts = [point.city, point.state].filter(Boolean);
  return parts.join(', ');
}

function caseOpenLink(url, label = 'Open case') {
  return `<a href="${escapeHtml(url)}" ${CASE_LINK_ATTRS} style="${INFO_LINK_STYLE}">${escapeHtml(label)}</a>`;
}

function caseInfoDescription(point) {
  return `
    <div class="globe-case-info" style="${INFO_TEXT_STYLE}">
      <strong>${escapeHtml(point.name)}</strong><br/>
      ${escapeHtml(formatDate(point.date))}<br/>
      ${escapeHtml(locationLabel(point))}<br/>
      ${caseOpenLink(point.url)}
    </div>
  `;
}

function clusterInfoDescription(entities) {
  const items = entities
    .map((entity) => {
      const url = entity.properties?.caseUrl?.getValue();
      const name = entity.properties?.caseName?.getValue() || 'Case';
      return `<li>${caseOpenLink(url, name)}</li>`;
    })
    .join('');
  return `
    <div class="globe-case-info" style="${INFO_TEXT_STYLE}">
      <p>${entities.length} cases at this location:</p>
      <ul>${items}</ul>
    </div>
  `;
}

// No sky, sun or atmosphere: a pale globe on the page's own background.
function useLightLook(viewer) {
  const { scene } = viewer;
  scene.backgroundColor = Cesium.Color.fromCssColorString(PAGE_COLOR);
  scene.globe.baseColor = Cesium.Color.fromCssColorString(LAND_COLOR);
  scene.globe.showGroundAtmosphere = false;
  scene.globe.enableLighting = false;
  scene.fog.enabled = false;
  if (scene.sun) scene.sun.show = false;
  if (scene.moon) scene.moon.show = false;
  scene.highDynamicRange = false;
}

// A disc in the middle of a press area that is all but clear, so the map still shows it.
function pinImage(diameter, label = '') {
  const canvas = document.createElement('canvas');
  canvas.width = PIN_TARGET * 2;
  canvas.height = PIN_TARGET * 2;
  const context = canvas.getContext('2d');
  context.scale(2, 2);
  const middle = PIN_TARGET / 2;
  const disc = (radius, fill) => {
    context.beginPath();
    context.arc(middle, middle, radius, 0, Math.PI * 2);
    context.fillStyle = fill;
    context.fill();
  };
  disc(middle, 'rgba(106, 139, 187, 0.02)');
  disc(diameter / 2, PIN_FILL);
  context.lineWidth = 2;
  context.strokeStyle = PIN_RIM;
  context.stroke();
  if (label) {
    context.fillStyle = '#1F2630';
    context.font = '600 14px sans-serif';
    context.textAlign = 'center';
    context.textBaseline = 'middle';
    context.fillText(label, middle, middle + 0.5);
  }
  return canvas.toDataURL();
}

async function addCaseEntities(viewer, cases) {
  const dataSource = new Cesium.CustomDataSource('ebwiki-cases');
  dataSource.clustering.enabled = true;
  dataSource.clustering.pixelRange = 50;
  dataSource.clustering.minimumClusterSize = 2;
  const casePin = pinImage(14);

  for (const point of cases) {
    dataSource.entities.add({
      id: String(point.id),
      position: Cesium.Cartesian3.fromDegrees(point.lng, point.lat),
      billboard: {
        image: casePin,
        width: PIN_TARGET,
        height: PIN_TARGET,
        disableDepthTestDistance: Number.POSITIVE_INFINITY,
      },
      description: caseInfoDescription(point),
      properties: {
        caseUrl: point.url,
        caseName: point.name,
      },
    });
  }

  await viewer.dataSources.add(dataSource);

  dataSource.clustering.clusterEvent.addEventListener((clusteredEntities, cluster) => {
    cluster.label.show = false;
    cluster.point.show = false;
    cluster.billboard.show = true;
    cluster.billboard.image = pinImage(36, String(clusteredEntities.length));
    cluster.billboard.width = PIN_TARGET;
    cluster.billboard.height = PIN_TARGET;
    cluster.billboard.disableDepthTestDistance = Number.POSITIVE_INFINITY;
    // A press on the group reports the cases in it.
    cluster.billboard.id = cluster.label.id;
    cluster.properties = new Cesium.PropertyBag({
      ebwikiCluster: true,
      clusteredEntities,
    });
  });

  attachClusterClickHandler(viewer);
  return dataSource;
}

function clusteredEntitiesFromPick(picked) {
  if (Array.isArray(picked?.id)) return picked.id;
  if (!picked?.id?.properties?.ebwikiCluster) return null;
  const members = picked.id.properties.clusteredEntities?.getValue();
  return Array.isArray(members) && members.length > 0 ? members : null;
}

function attachClusterClickHandler(viewer) {
  const handler = new Cesium.ScreenSpaceEventHandler(viewer.scene.canvas);
  handler.setInputAction((movement) => {
    const picked = viewer.scene.pick(movement.position);
    const clustered = clusteredEntitiesFromPick(picked);
    if (!clustered) return;

    viewer.selectedEntity = new Cesium.Entity({
      name: `${clustered.length} cases`,
      description: clusterInfoDescription(clustered),
    });
  }, Cesium.ScreenSpaceEventType.LEFT_CLICK);
}

async function bootGlobe() {
  const config = readConfig();
  const viewport = document.getElementById('globe-viewport');
  if (!viewport) return;

  if (!webglAvailable()) {
    showFlatMapFallback(config);
    return;
  }

  Cesium.Ion.defaultAccessToken = '';
  useOpeningView(Cesium);

  const viewerRef = { current: null };
  const abortedRef = { current: false };
  const canUseViewer = createCanUseViewer(viewerRef, abortedRef);
  let viewer;
  let imageryPromise;
  try {
    viewer = new Cesium.Viewer(viewport, {
      animation: false,
      timeline: false,
      geocoder: false,
      homeButton: true,
      sceneModePicker: true,
      baseLayerPicker: false,
      navigationHelpButton: false,
      fullscreenButton: true,
      skyBox: false,
      skyAtmosphere: false,
      infoBox: true,
      selectionIndicator: true,
      baseLayer: false,
      terrainProvider: new Cesium.EllipsoidTerrainProvider(),
    });
    viewerRef.current = viewer;
    useLightLook(viewer);
    // The map library's close button is a bare multiplication sign, which names nothing.
    viewer.infoBox.container.querySelector('.cesium-infoBox-close')?.setAttribute('aria-label', 'Close');

    const casesPromise = loadCases(config.casesUrl);
    imageryPromise = applyKeylessImageryStack(viewer, canUseViewer);

    const cases = await casesPromise;
    await awaitParallelBootStep(imageryPromise, canUseViewer);

    const dataSource = await addCaseEntities(viewer, cases);
    const entityCount = dataSource.entities.values.length;

    window.__ebwikiGlobeViewer = viewer;
    window.__ebwikiGlobeEntityCount = entityCount;
    window.__ebwikiGlobeReady = true;
    viewport.dataset.caseCount = String(entityCount);

    if (config.openFirstCase && entityCount > 0) {
      viewer.selectedEntity = dataSource.entities.values[0];
    }
  } catch (error) {
    abortedRef.current = true;
    if (imageryPromise) void imageryPromise.catch(() => {});
    if (viewerRef.current && !viewerRef.current.isDestroyed()) {
      viewerRef.current.destroy();
    }
    throw error;
  }
}

bootGlobe().catch((error) => {
  console.error('[EBWiki globe] boot failed', error);
  window.__ebwikiGlobeReady = false;
  window.__ebwikiGlobeError = String(error);
  showGlobeBootError();
});