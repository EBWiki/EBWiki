/*
 * Case map: draws EBWiki cases on a Leaflet map.
 *
 * The server embeds the pins as JSON and the map settings as data attributes. This file reads
 * them, checks them, and draws them. It has no other inputs, so it can be tested in Node with
 * a fake Leaflet and a fake document.
 *
 * Main types
 *   CasePinList       parses and checks the pin JSON that the server puts in the page.
 *   PopupContent      builds the popup for one pin as DOM nodes, never as an HTML string.
 *   MapSettings       reads the tile server and marker icon settings from data attributes.
 *   KeyboardPopupFocus moves focus into a popup opened with Enter, and back to its pin.
 *   CaseMapView       draws every pin, clustered, on the /maps page.
 *   CaseLocationView  draws one pin on a case page.
 *   boot              finds the map containers in a document and draws each one.
 *
 * Usage in a page (see app/views/maps/index.html.erb; the assets load from
 * app/views/maps/_assets.html.erb):
 *   <div data-case-map data-tile-url="..." data-tile-attribution="..." ...></div>
 *   <script type="application/json" data-case-map-pins>[{"lat":40.7,"lng":-74,...}]</script>
 *
 * Each drawn container gets data-case-map-state="ready" and data-marker-count="<n>", which the
 * end-to-end tests read. The drawn Leaflet maps are kept in EBWiki.CaseMap.maps.
 */
(function (root, factory) {
  'use strict';

  var api = factory();

  if (typeof module === 'object' && module.exports) {
    module.exports = api;
    return;
  }

  root.EBWiki = root.EBWiki || {};
  root.EBWiki.CaseMap = api;

  var start = function () { api.maps = api.boot(root.document, root.L); };
  if (root.document.readyState === 'loading') {
    root.document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  // South-west and north-east corners of the 48 contiguous states. Fitting the first view to
  // these corners picks the zoom from the screen's width, so a phone sees both coasts.
  var CONTIGUOUS_UNITED_STATES_BOUNDS = [[24.396308, -124.848974], [49.384358, -66.885444]];
  // The one world the pins sit in. Panning stops at its edges and the tiles do not repeat
  // beyond them, so every pin shown is on its city and no copy of the world shows without pins.
  var WORLD_BOUNDS = [[-90, -180], [90, 180]];
  var CASE_LOCATION_ZOOM = 11;
  var MAXIMUM_ZOOM = 19;
  var ENTER_KEY = 13;
  var ESCAPE_KEY = 27;

  function isFiniteNumber(value) {
    return typeof value === 'number' && isFinite(value);
  }

  function isLocalPath(value) {
    return typeof value === 'string' && value.charAt(0) === '/' && value.charAt(1) !== '/';
  }

  /*
   * CasePinList turns the JSON text that the server embeds into a list of pins.
   * A pin is a frozen object { lat, lng, title, city, url }.
   */
  var CasePinList = {
    /*
     * Builds one pin from a plain object.
     * @param {Object} item - an object with lat, lng, title, city and url.
     * @returns {Object|null} a frozen pin, or null when the coordinates are missing or out of range.
     */
    pinFrom: function (item) {
      if (!item || typeof item !== 'object') { return null; }

      var lat = item.lat;
      var lng = item.lng;
      if (!isFiniteNumber(lat) || !isFiniteNumber(lng)) { return null; }
      if (lat < -90 || lat > 90 || lng < -180 || lng > 180) { return null; }

      return Object.freeze({
        lat: lat,
        lng: lng,
        title: typeof item.title === 'string' && item.title !== '' ? item.title : 'Untitled case',
        city: typeof item.city === 'string' ? item.city : '',
        url: isLocalPath(item.url) ? item.url : null
      });
    },

    /*
     * Parses the embedded JSON text.
     * @param {string} text - JSON holding an array of pin objects.
     * @returns {Array<Object>} the valid pins; an empty list when the text is not a JSON array.
     */
    parse: function (text) {
      var parsed;
      try {
        parsed = JSON.parse(text || '[]');
      } catch (error) {
        return [];
      }
      if (!Array.isArray(parsed)) { return []; }

      return parsed.map(CasePinList.pinFrom).filter(function (pin) { return pin !== null; });
    }
  };

  /*
   * PopupContent builds the popup shown when a pin is clicked. Text is set with
   * createTextNode, so a case title can never inject markup.
   */
  var PopupContent = {
    /*
     * @param {Object} pin - a pin from CasePinList.
     * @param {Document} doc - the document that creates the nodes.
     * @returns {Element} a div holding the title (as a link when the pin has a URL) and the city.
     */
    build: function (pin, doc) {
      var wrapper = doc.createElement('div');
      wrapper.className = 'case-map-popup';

      var title;
      if (pin.url) {
        title = doc.createElement('a');
        title.setAttribute('href', pin.url);
      } else {
        title = doc.createElement('strong');
      }
      title.appendChild(doc.createTextNode(pin.title));
      wrapper.appendChild(title);

      if (pin.city) {
        var city = doc.createElement('div');
        city.className = 'case-map-popup-city';
        city.appendChild(doc.createTextNode(pin.city));
        wrapper.appendChild(city);
      }

      return wrapper;
    }
  };

  /*
   * MapSettings reads the settings the server writes on the map container.
   */
  var MapSettings = {
    /*
     * @param {Element} element - the map container.
     * @returns {Object} { tileUrl, tileAttribution, iconUrl, iconRetinaUrl, shadowUrl }.
     * @throws {Error} when the container has no tile URL.
     */
    fromElement: function (element) {
      var tileUrl = element.getAttribute('data-tile-url');
      if (!tileUrl) { throw new Error('Case map container has no data-tile-url'); }

      return Object.freeze({
        tileUrl: tileUrl,
        tileAttribution: element.getAttribute('data-tile-attribution') || '',
        iconUrl: element.getAttribute('data-marker-icon-url'),
        iconRetinaUrl: element.getAttribute('data-marker-icon-retina-url'),
        shadowUrl: element.getAttribute('data-marker-shadow-url')
      });
    },

    /*
     * Points Leaflet's default marker icon at the fingerprinted asset paths, so Leaflet does not
     * guess the image folder from its stylesheet.
     * @param {Object} leaflet - the Leaflet global.
     * @param {Object} settings - from MapSettings.fromElement.
     */
    applyMarkerIcons: function (leaflet, settings) {
      if (!settings.iconUrl) { return; }

      leaflet.Icon.Default.imagePath = '';
      leaflet.Icon.Default.mergeOptions({
        iconUrl: settings.iconUrl,
        iconRetinaUrl: settings.iconRetinaUrl || settings.iconUrl,
        shadowUrl: settings.shadowUrl
      });
    }
  };

  function addTileLayer(leaflet, map, settings) {
    leaflet.tileLayer(settings.tileUrl, {
      attribution: settings.tileAttribution,
      maxZoom: MAXIMUM_ZOOM,
      noWrap: true
    }).addTo(map);
  }

  /*
   * KeyboardPopupFocus follows WAI-ARIA's dialog pattern for a popup opened from the keyboard:
   * focus moves to the case link inside it, Escape closes it, and focus returns to the pin when
   * it closes. Without this, Tab after Enter walks through every other pin before it reaches the
   * link, and Escape does nothing, as Leaflet only listens for it while the map itself has focus.
   * @see https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/
   */
  var KeyboardPopupFocus = {
    /*
     * @param {Object} marker - a Leaflet marker with its popup already bound.
     * @param {Document} doc - the page, to see where focus is when the popup closes.
     * @returns {Object} the marker.
     */
    attach: function (marker, doc) {
      var openedByKeyboard = false;
      var escapeBound = false;

      // Leaflet opens the popup in its own keypress handler, bound before this one.
      marker.on('keypress', function (event) {
        if (!event.originalEvent || event.originalEvent.keyCode !== ENTER_KEY) { return; }

        var popup = marker.getPopup();
        var popupElement = popup && popup.getElement();
        var link = popupElement && popupElement.querySelector('.leaflet-popup-content a');
        if (!link) { return; }

        // Leaflet keeps one popup element per marker, so the listener is added once.
        if (!escapeBound) {
          popupElement.addEventListener('keydown', function (keyEvent) {
            if (keyEvent.keyCode === ESCAPE_KEY) { marker.closePopup(); }
          });
          escapeBound = true;
        }

        openedByKeyboard = true;
        link.focus();
      });

      // Focus goes back to the pin only when it was still in the popup (closed with Escape or
      // the close button), not when a click on the map moved it elsewhere.
      marker.on('popupclose', function (event) {
        if (!openedByKeyboard) { return; }
        openedByKeyboard = false;

        var popupElement = event.popup && event.popup.getElement();
        var active = doc.activeElement;
        var focusWasInPopup = !active || active === doc.body ||
          (popupElement && popupElement.contains(active));
        var pinElement = marker.getElement();
        if (focusWasInPopup && pinElement) { pinElement.focus(); }
      });

      return marker;
    }
  };

  function markerFor(leaflet, pin, doc) {
    var marker = leaflet.marker([pin.lat, pin.lng], { title: pin.title, alt: pin.title })
      .bindPopup(PopupContent.build(pin, doc));
    return KeyboardPopupFocus.attach(marker, doc);
  }

  function markReady(container, markerCount) {
    container.setAttribute('data-case-map-state', 'ready');
    container.setAttribute('data-marker-count', String(markerCount));
  }

  /*
   * CaseMapView draws all pins on the /maps page, clustered when the cluster plugin is loaded.
   * @param {Object} options - { leaflet, container, pins, settings, document }.
   */
  function CaseMapView(options) {
    this.leaflet = options.leaflet;
    this.container = options.container;
    this.pins = options.pins;
    this.settings = options.settings;
    this.document = options.document;
  }

  /*
   * Draws the map.
   * @returns {Object} the Leaflet map.
   */
  CaseMapView.prototype.render = function () {
    var leaflet = this.leaflet;
    var doc = this.document;

    MapSettings.applyMarkerIcons(leaflet, this.settings);

    // Stay on the United States. Fitting to every pin zooms out to include Alaska, Hawaii and
    // the territories, and the map no longer reads as a map of the country.
    // Leaflet would repeat the tiles east and west of the first world but keep the markers in
    // it, so a drag across the antimeridian, or zooming far out, showed worlds without pins.
    // maxBounds with full viscosity stops panning at the world's edges, and the tile layer's
    // noWrap draws the world once.
    var map = leaflet.map(this.container, { maxBounds: WORLD_BOUNDS, maxBoundsViscosity: 1 })
      .fitBounds(CONTIGUOUS_UNITED_STATES_BOUNDS);
    addTileLayer(leaflet, map, this.settings);

    var layer = typeof leaflet.markerClusterGroup === 'function'
      ? leaflet.markerClusterGroup()
      : leaflet.layerGroup();
    this.pins.forEach(function (pin) { layer.addLayer(markerFor(leaflet, pin, doc)); });
    map.addLayer(layer);

    markReady(this.container, this.pins.length);
    return map;
  };

  /*
   * Options for the map on a case page, which sits in the middle of a page people scroll through.
   * The mouse wheel and touch swipes scroll the page instead of moving the map, a pinch zooms the
   * page, and the zoom buttons still zoom the map. A mouse can still drag it, inside one world.
   * A touch screen is found by any coarse pointer, so touch laptops count too; mouse dragging is
   * off there as well. Leaflet's Browser.touchNative is also true in desktop Chrome without a
   * touch screen, so it would switch mouse dragging off there.
   * @param {Object} leaflet - the Leaflet global.
   * @param {Document} doc - the page, to ask its window about the pointer.
   * @returns {Object} options for leaflet.map.
   */
  function caseLocationMapOptions(leaflet, doc) {
    var view = doc.defaultView;
    var coarsePointer = Boolean(view && view.matchMedia && view.matchMedia('(any-pointer: coarse)').matches);
    var mobile = Boolean(leaflet.Browser && leaflet.Browser.mobile);
    return {
      scrollWheelZoom: false,
      zoomControl: true,
      dragging: !(coarsePointer || mobile),
      touchZoom: false,
      maxBounds: WORLD_BOUNDS,
      maxBoundsViscosity: 1
    };
  }

  /*
   * CaseLocationView draws one pin on a case page.
   * @param {Object} options - { leaflet, container, pin, settings, document }.
   */
  function CaseLocationView(options) {
    this.leaflet = options.leaflet;
    this.container = options.container;
    this.pin = options.pin;
    this.settings = options.settings;
    this.document = options.document;
  }

  /*
   * Draws the map.
   * @returns {Object|null} the Leaflet map, or null when there is no pin to draw.
   */
  CaseLocationView.prototype.render = function () {
    if (!this.pin) { return null; }

    var leaflet = this.leaflet;
    MapSettings.applyMarkerIcons(leaflet, this.settings);

    var map = leaflet.map(this.container, caseLocationMapOptions(leaflet, this.document))
      .setView([this.pin.lat, this.pin.lng], CASE_LOCATION_ZOOM);
    addTileLayer(leaflet, map, this.settings);
    markerFor(leaflet, this.pin, this.document).addTo(map);

    markReady(this.container, 1);
    return map;
  };

  function pinsFor(doc, container) {
    var source = doc.querySelector('script[data-case-map-pins]');
    return CasePinList.parse(source ? source.textContent : container.getAttribute('data-pins'));
  }

  function pinFor(container) {
    try {
      return CasePinList.pinFrom(JSON.parse(container.getAttribute('data-case-pin') || 'null'));
    } catch (error) {
      return null;
    }
  }

  /*
   * Finds every map container in the document and draws it.
   * @param {Document} doc - the page.
   * @param {Object} leaflet - the Leaflet global; nothing is drawn when it is missing.
   * @returns {Array<Object>} the Leaflet maps that were drawn.
   */
  function boot(doc, leaflet) {
    if (!doc || !leaflet) { return []; }

    var maps = [];
    Array.prototype.forEach.call(doc.querySelectorAll('[data-case-map]'), function (container) {
      maps.push(new CaseMapView({
        leaflet: leaflet,
        container: container,
        pins: pinsFor(doc, container),
        settings: MapSettings.fromElement(container),
        document: doc
      }).render());
    });

    Array.prototype.forEach.call(doc.querySelectorAll('[data-case-location-map]'), function (container) {
      var map = new CaseLocationView({
        leaflet: leaflet,
        container: container,
        pin: pinFor(container),
        settings: MapSettings.fromElement(container),
        document: doc
      }).render();
      if (map) { maps.push(map); }
    });

    return maps;
  }

  return {
    CasePinList: CasePinList,
    PopupContent: PopupContent,
    MapSettings: MapSettings,
    KeyboardPopupFocus: KeyboardPopupFocus,
    CaseMapView: CaseMapView,
    CaseLocationView: CaseLocationView,
    boot: boot
  };
});
