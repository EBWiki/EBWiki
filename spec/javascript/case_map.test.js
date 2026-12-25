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
  const calls = { bounds: [], views: [], tileLayers: [], markers: [], groups: [], iconOptions: null, mapOptions: [] };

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
        fitBounds(bounds) { calls.bounds.push(bounds); return this; },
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
        handlers: {},
        bindPopup(content) { this.popup = content; return this; },
        on(type, handler) { (this.handlers[type] = this.handlers[type] || []).push(handler); return this; },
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

  assert.deepEqual(leaflet.calls.bounds, [[[24.396308, -124.848974], [49.384358, -66.885444]]]);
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

  assert.deepEqual(leaflet.calls.mapOptions, [{
    scrollWheelZoom: false,
    zoomControl: true,
    dragging: true,
    touchZoom: false,
    maxBounds: [[-90, -180], [90, 180]],
    maxBoundsViscosity: 1
  }]);
});

test('CaseLocationView leaves touch swipes to scroll the page on any touch screen', () => {
  const coarse = { matchMedia: (query) => ({ matches: query === '(any-pointer: coarse)' }) };
  for (const [Browser, defaultView] of [[{}, coarse], [{ mobile: true }, undefined]]) {
    const leaflet = Object.assign(fakeLeaflet(), { Browser });
    const page = Object.assign(fakeDocument(), { defaultView });
    const container = mapContainer();
    const settings = CaseMap.MapSettings.fromElement(container);

    new CaseMap.CaseLocationView({ leaflet, container, pin: albany, settings, document: page }).render();

    assert.equal(leaflet.calls.mapOptions[0].dragging, false);
    assert.equal(leaflet.calls.mapOptions[0].touchZoom, false);
  }
});

test('CaseMapView keeps Leaflet\'s wheel zoom on the full map page', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  new CaseMap.CaseMapView({ leaflet, container, pins: [albany], settings, document: fakeDocument() }).render();

  const options = leaflet.calls.mapOptions[0] || {};
  assert.notEqual(options.scrollWheelZoom, false);
});

test('CaseMapView shows one world, so no copy of it shows without its pins', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  new CaseMap.CaseMapView({ leaflet, container, pins: [albany], settings, document: fakeDocument() }).render();

  assert.deepEqual(leaflet.calls.mapOptions[0].maxBounds, [[-90, -180], [90, 180]]);
  assert.equal(leaflet.calls.mapOptions[0].maxBoundsViscosity, 1);
  assert.equal(leaflet.calls.tileLayers[0].options.noWrap, true);
});

test('CaseMapView gives every marker keyboard focus handling for its popup', () => {
  const leaflet = fakeLeaflet();
  const container = mapContainer();
  const settings = CaseMap.MapSettings.fromElement(container);

  new CaseMap.CaseMapView({ leaflet, container, pins: [albany, houston], settings, document: fakeDocument() }).render();

  leaflet.calls.markers.forEach((marker) => {
    assert.equal(marker.handlers.keypress.length, 1);
    assert.equal(marker.handlers.popupclose.length, 1);
  });
});

// A focusable element that records focus and its keydown listeners.
class FocusableNode {
  constructor(name, page) { this.name = name; this.page = page; this.listeners = {}; this.inside = []; }

  focus() { this.page.activeElement = this; }

  contains(node) { return node === this || this.inside.includes(node); }

  addEventListener(type, listener) { (this.listeners[type] = this.listeners[type] || []).push(listener); }

  querySelector(selector) { return selector === '.leaflet-popup-content a' ? this.link : null; }
}

// A marker, its pin element and its popup, wired the way Leaflet wires them.
function keyboardMarkerFixture({ withLink = true } = {}) {
  const page = { body: null, activeElement: null };
  page.body = new FocusableNode('body', page);
  const pinElement = new FocusableNode('pin', page);
  const popupElement = new FocusableNode('popup', page);
  const link = new FocusableNode('link', page);
  if (withLink) { popupElement.link = link; popupElement.inside.push(link); }
  const popup = { getElement: () => popupElement };

  const marker = {
    handlers: {},
    open: false,
    on(type, handler) { (this.handlers[type] = this.handlers[type] || []).push(handler); return this; },
    fire(type, event) { (this.handlers[type] || []).forEach((handler) => handler(event)); },
    getPopup: () => popup,
    getElement: () => pinElement,
    openPopup() { this.open = true; },
    closePopup() { this.open = false; this.fire('popupclose', { popup }); },
    pressKey(keyCode) {
      if (keyCode === 13) { this.openPopup(); }
      this.fire('keypress', { originalEvent: { keyCode } });
    }
  };
  CaseMap.KeyboardPopupFocus.attach(marker, page);
  return { page, marker, pinElement, popupElement, link };
}

test('KeyboardPopupFocus moves focus to the case link when Enter opens the popup', () => {
  const { page, marker, link } = keyboardMarkerFixture();

  marker.pressKey(13);

  assert.equal(page.activeElement, link);
});

test('KeyboardPopupFocus ignores keys other than Enter', () => {
  const { page, marker } = keyboardMarkerFixture();

  marker.pressKey(32);

  assert.equal(page.activeElement, null);
});

test('KeyboardPopupFocus closes the popup on Escape and returns focus to the pin', () => {
  const { page, marker, pinElement, popupElement } = keyboardMarkerFixture();
  marker.pressKey(13);

  popupElement.listeners.keydown.forEach((listener) => listener({ keyCode: 27 }));

  assert.equal(marker.open, false);
  assert.equal(page.activeElement, pinElement);
});

test('KeyboardPopupFocus adds the Escape listener once however often the popup opens', () => {
  const { marker, popupElement } = keyboardMarkerFixture();

  marker.pressKey(13);
  marker.closePopup();
  marker.pressKey(13);

  assert.equal(popupElement.listeners.keydown.length, 1);
});

test('KeyboardPopupFocus returns focus to the pin when the popup element is removed with focus', () => {
  const { page, marker, pinElement } = keyboardMarkerFixture();
  marker.pressKey(13);
  page.activeElement = page.body;

  marker.closePopup();

  assert.equal(page.activeElement, pinElement);
});

test('KeyboardPopupFocus leaves focus alone when a click elsewhere closed the popup', () => {
  const { page, marker } = keyboardMarkerFixture();
  const mapContainerNode = new FocusableNode('map', page);
  marker.pressKey(13);
  mapContainerNode.focus();

  marker.closePopup();

  assert.equal(page.activeElement, mapContainerNode);
});

test('KeyboardPopupFocus leaves focus alone for a popup opened with the mouse', () => {
  const { page, marker } = keyboardMarkerFixture();
  marker.openPopup();
  page.activeElement = page.body;

  marker.closePopup();

  assert.equal(page.activeElement, page.body);
});

test('KeyboardPopupFocus does nothing when the popup has no case link', () => {
  const { page, marker, popupElement } = keyboardMarkerFixture({ withLink: false });

  marker.pressKey(13);

  assert.equal(page.activeElement, null);
  assert.equal(popupElement.listeners.keydown, undefined);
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
