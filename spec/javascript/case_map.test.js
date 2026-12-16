'use strict';

// Unit tests for lib/assets/javascripts/case_map/case_map.js.
// Run with: node --test spec/javascript/*.test.js
// They use a fake Leaflet and a fake document, so they need no browser and no npm packages.

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');

const CaseMap = require(path.join(__dirname, '../../lib/assets/javascripts/case_map/case_map.js'));

// A tiny stand-in for the DOM: enough for createElement, attributes, text and querySelector.
class FakeNode {
  constructor(tagName, text) {
    this.tagName = tagName;
    this.text = text;
    this.attributes = {};
    this.children = [];
    this.className = '';
  }

  setAttribute(name, value) { this.attributes[name] = String(value); }

  getAttribute(name) {
    return Object.prototype.hasOwnProperty.call(this.attributes, name) ? this.attributes[name] : null;
  }

  appendChild(child) { this.children.push(child); return child; }

  get textContent() {
    if (this.tagName === '#text') { return this.text; }
    return this.children.map((child) => child.textContent).join('');
  }
}

function fakeDocument(elements = {}) {
  return {
    createElement: (tagName) => new FakeNode(tagName),
    createTextNode: (text) => new FakeNode('#text', text),
    querySelector: (selector) => (elements[selector] || [])[0] || null,
    querySelectorAll: (selector) => elements[selector] || []
  };
}

// Records what the map code asks Leaflet to do.
function fakeLeaflet({ withClusters = true } = {}) {
  const calls = { views: [], tileLayers: [], markers: [], groups: [], iconOptions: null, mapOptions: [] };

  const layerGroup = (kind) => {
    const group = { kind, layers: [], addLayer(layer) { this.layers.push(layer); return this; } };
    calls.groups.push(group);
    return group;
  };

  const leaflet = {
    calls,
    Icon: { Default: { imagePath: undefined, mergeOptions(options) { calls.iconOptions = options; } } },
    map(container, options) {
      calls.mapOptions.push(options);
      const map = {
        container,
        layers: [],
        setView(center, zoom) { calls.views.push({ center, zoom }); return this; },
        addLayer(layer) { this.layers.push(layer); return this; }
      };
      return map;
    },
    tileLayer(url, options) {
      const layer = { url, options, addTo(map) { map.addLayer(this); return this; } };
      calls.tileLayers.push(layer);
      return layer;
    },
    marker(latLng, options) {
      const marker = {
        latLng,
        options,
        popup: null,
        bindPopup(content) { this.popup = content; return this; },
        addTo(map) { map.addLayer(this); return this; }
      };
      calls.markers.push(marker);
      return marker;
    },
    layerGroup: () => layerGroup('plain')
  };
  if (withClusters) { leaflet.markerClusterGroup = () => layerGroup('cluster'); }
  return leaflet;
}

function mapContainer(extraAttributes = {}) {
  const container = new FakeNode('div');
  container.setAttribute('data-tile-url', '/tiles/{z}/{x}/{y}.png');
  container.setAttribute('data-tile-attribution', '&copy; OpenStreetMap contributors');
  container.setAttribute('data-marker-icon-url', '/assets/leaflet/marker-icon-abc.png');
  container.setAttribute('data-marker-icon-retina-url', '/assets/leaflet/marker-icon-2x-abc.png');
  container.setAttribute('data-marker-shadow-url', '/assets/leaflet/marker-shadow-abc.png');
  Object.entries(extraAttributes).forEach(([name, value]) => container.setAttribute(name, value));
  return container;
}

function pinsScript(pins) {
  const script = new FakeNode('script');
  script.appendChild(new FakeNode('#text', JSON.stringify(pins)));
  return script;
}

const albany = { lat: 42.65, lng: -73.75, title: 'Jane Doe', city: 'Albany', url: '/cases/jane-doe' };
const houston = { lat: 29.81, lng: -95.96, title: 'John Roe', city: 'Houston', url: '/cases/john-roe' };

test('CasePinList.parse keeps valid pins and drops the rest', () => {
  const pins = CaseMap.CasePinList.parse(JSON.stringify([
    albany,
    { lat: null, lng: 1, title: 'No latitude' },
    { lat: 91, lng: 1, title: 'Latitude out of range' },
    { lat: 1, lng: -181, title: 'Longitude out of range' },
    { lat: '40', lng: '-70', title: 'Strings are not numbers' },
    null,
    houston
  ]));

  assert.deepEqual(pins.map((pin) => pin.title), ['Jane Doe', 'John Roe']);
  assert.ok(Object.isFrozen(pins[0]));
});

test('CasePinList.parse returns an empty list for broken or non-array JSON', () => {
  assert.deepEqual(CaseMap.CasePinList.parse('{not json'), []);
  assert.deepEqual(CaseMap.CasePinList.parse('{"lat": 1}'), []);
  assert.deepEqual(CaseMap.CasePinList.parse(''), []);
  assert.deepEqual(CaseMap.CasePinList.parse(null), []);
});

test('CasePinList.pinFrom fills a missing title and drops links that leave the site', () => {
  const pin = CaseMap.CasePinList.pinFrom({ lat: 1, lng: 2, title: '', url: 'https://evil.example/x' });
  assert.equal(pin.title, 'Untitled case');
  assert.equal(pin.url, null);

  assert.equal(CaseMap.CasePinList.pinFrom({ lat: 1, lng: 2, url: '//evil.example/x' }).url, null);
  assert.equal(CaseMap.CasePinList.pinFrom({ lat: 1, lng: 2, url: 'javascript:alert(1)' }).url, null);
  assert.equal(CaseMap.CasePinList.pinFrom({ lat: 1, lng: 2, url: '/cases/ok' }).url, '/cases/ok');
});

test('PopupContent.build puts a hostile title in a text node, not markup', () => {
  const hostile = '<img src=x onerror=alert(1)>';
  const popup = CaseMap.PopupContent.build(
    CaseMap.CasePinList.pinFrom({ ...albany, title: hostile }), fakeDocument()
  );

  const link = popup.children[0];
  assert.equal(link.tagName, 'a');
  assert.equal(link.getAttribute('href'), '/cases/jane-doe');
  assert.equal(link.children.length, 1);
  assert.equal(link.children[0].tagName, '#text');
  assert.equal(link.children[0].text, hostile);
  assert.equal(popup.children[1].textContent, 'Albany');
});

test('PopupContent.build shows the title without a link when the pin has no URL', () => {
  const popup = CaseMap.PopupContent.build(
    CaseMap.CasePinList.pinFrom({ lat: 1, lng: 2, title: 'No page' }), fakeDocument()
  );

  assert.equal(popup.children[0].tagName, 'strong');
  assert.equal(popup.children.length, 1);
});

test('MapSettings.fromElement reads the data attributes and requires a tile URL', () => {
  const settings = CaseMap.MapSettings.fromElement(mapContainer());
  assert.equal(settings.tileUrl, '/tiles/{z}/{x}/{y}.png');
  assert.equal(settings.iconUrl, '/assets/leaflet/marker-icon-abc.png');

  assert.throws(() => CaseMap.MapSettings.fromElement(new FakeNode('div')), /data-tile-url/);
});

test('CaseMapView draws a clustered marker for every pin over the United States', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();

  new CaseMap.CaseMapView({
    leaflet,
    container,
    pins: [albany, houston],
    settings: CaseMap.MapSettings.fromElement(container),
    document: fakeDocument()
  }).render();

  assert.deepEqual(leaflet.calls.views, [{ center: [39.8283, -98.5795], zoom: 4 }]);
  assert.equal(leaflet.calls.tileLayers[0].url, '/tiles/{z}/{x}/{y}.png');
  assert.equal(leaflet.calls.tileLayers[0].options.attribution, '&copy; OpenStreetMap contributors');
  assert.equal(leaflet.calls.groups[0].kind, 'cluster');
  assert.equal(leaflet.calls.groups[0].layers.length, 2);
  assert.deepEqual(leaflet.calls.markers[0].latLng, [42.65, -73.75]);
  assert.equal(leaflet.calls.markers[0].options.title, 'Jane Doe');
  assert.equal(leaflet.Icon.Default.imagePath, '');
  assert.equal(leaflet.calls.iconOptions.iconRetinaUrl, '/assets/leaflet/marker-icon-2x-abc.png');
  assert.equal(container.getAttribute('data-case-map-state'), 'ready');
  assert.equal(container.getAttribute('data-marker-count'), '2');
});

test('CaseMapView falls back to a plain layer when the cluster plugin is missing', () => {
  const leaflet = fakeLeaflet({ withClusters: false });
  const container = mapContainer();

  new CaseMap.CaseMapView({
    leaflet, container, pins: [albany], settings: CaseMap.MapSettings.fromElement(container), document: fakeDocument()
  }).render();

  assert.equal(leaflet.calls.groups[0].kind, 'plain');
  assert.equal(leaflet.calls.groups[0].layers.length, 1);
});

test('CaseLocationView centres on the one pin and draws nothing without one', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  const map = new CaseMap.CaseLocationView({ leaflet, container, pin: albany, settings, document: fakeDocument() }).render();
  assert.ok(map);
  assert.deepEqual(leaflet.calls.views, [{ center: [42.65, -73.75], zoom: 11 }]);
  assert.equal(container.getAttribute('data-marker-count'), '1');

  const empty = mapContainer();
  assert.equal(
    new CaseMap.CaseLocationView({ leaflet, container: empty, pin: null, settings, document: fakeDocument() }).render(),
    null
  );
  assert.equal(empty.getAttribute('data-case-map-state'), null);
});

test('CaseLocationView leaves the mouse wheel to scroll the page and keeps the zoom buttons', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  new CaseMap.CaseLocationView({ leaflet, container, pin: albany, settings, document: fakeDocument() }).render();

  assert.deepEqual(leaflet.calls.mapOptions, [{ scrollWheelZoom: false, zoomControl: true }]);
});

test('CaseMapView keeps Leaflet\'s wheel zoom on the full map page', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  new CaseMap.CaseMapView({ leaflet, container, pins: [albany], settings, document: fakeDocument() }).render();

  const options = leaflet.calls.mapOptions[0] || {};
  assert.notEqual(options.scrollWheelZoom, false);
});

test('boot draws every case map and case location map in the page', () => {
  const leaflet = fakeLeaflet();
  const fullMap = mapContainer();
  const locationMap = mapContainer({ 'data-case-pin': JSON.stringify(houston) });
  const brokenLocationMap = mapContainer({ 'data-case-pin': '{broken' });
  const doc = fakeDocument({
    '[data-case-map]': [fullMap],
    '[data-case-location-map]': [locationMap, brokenLocationMap],
    'script[data-case-map-pins]': [pinsScript([albany, houston])]
  });

  const maps = CaseMap.boot(doc, leaflet);

  assert.equal(maps.length, 2);
  assert.equal(fullMap.getAttribute('data-marker-count'), '2');
  assert.equal(locationMap.getAttribute('data-marker-count'), '1');
  assert.equal(brokenLocationMap.getAttribute('data-case-map-state'), null);
});

test('boot does nothing when Leaflet did not load', () => {
  assert.deepEqual(CaseMap.boot(fakeDocument({ '[data-case-map]': [mapContainer()] }), undefined), []);
});
