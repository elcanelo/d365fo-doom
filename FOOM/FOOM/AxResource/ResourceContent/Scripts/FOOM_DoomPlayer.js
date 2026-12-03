/*!
 * FODoomPlayer.js - hosts the doomgeneric WebAssembly engine (createDoomModule) in any DOM element.
 * Framework independent: used by the D365 extensible control FOOM_DoomControl and by web/index.html for local testing.
 * Edit this file, not the model's copy (FOOM_DoomPlayer.js): engine/Sync-FOOMResources.ps1 overwrites that copy.
 *
 *   var player = FODoom.create(element);   // builds the UI inside element
 *   player.destroy();                      // stops the engine and removes all listeners
 *
 * The WAD is chosen by the user (file picker) and cached in IndexedDB, so no game data is shipped with the model.
 * A page can also offer a WAD that it hosts itself (options.bundledWad), as web/index.html does with Freedoom.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
(function (global) {
    'use strict';

    var FODoom = global.FODoom = global.FODoom || {};

    // KeyboardEvent.code -> doomgeneric key code (doomkeys.h); letters and digits are handled in doomKey()
    var KEYS = {
        ArrowLeft: 0xac, ArrowRight: 0xae, ArrowUp: 0xad, ArrowDown: 0xaf,
        Comma: 0xa0, Period: 0xa1,                          // strafe left / right
        ControlLeft: 0xa3, ControlRight: 0xa3,              // fire
        Space: 0xa2,                                        // use / open
        AltLeft: 0xb8, AltRight: 0xb8,                      // strafe modifier
        ShiftLeft: 0xb6, ShiftRight: 0xb6,                  // run
        Escape: 27, Enter: 13, NumpadEnter: 13, Tab: 9, Backspace: 0x7f, Pause: 0xff,
        Equal: 0x3d, NumpadAdd: 0x3d, Minus: 0x2d, NumpadSubtract: 0x2d,
        F1: 0xbb, F2: 0xbc, F3: 0xbd, F4: 0xbe, F5: 0xbf, F6: 0xc0, F7: 0xc1, F8: 0xc2, F9: 0xc3, F10: 0xc4, F11: 0xd7, F12: 0xd8
    };
    var KEY_FIRE = 0xa3;

    var DB_NAME = 'FODoom', DB_STORE = 'wad', DB_KEY = 'iwad';

    /** Maps a KeyboardEvent.code to a doomgeneric key code; returns 0 for keys the game does not use. */
    function doomKey(code) {
        if (KEYS.hasOwnProperty(code)) {
            return KEYS[code];
        }
        var m = /^Key([A-Z])$/.exec(code) || /^Digit([0-9])$/.exec(code);
        return m ? m[1].toLowerCase().charCodeAt(0) : 0;
    }

    // ---- WAD cache (IndexedDB) ----

    /** Opens the cache database, creating its object store on first use. */
    function openDb() {
        return new Promise(function (resolve, reject) {
            if (!global.indexedDB) {
                reject(new Error('IndexedDB is not available'));
                return;
            }
            var req = global.indexedDB.open(DB_NAME, 1);
            req.onupgradeneeded = function () { req.result.createObjectStore(DB_STORE); };
            req.onsuccess = function () { resolve(req.result); };
            req.onerror = function () { reject(req.error); };
        });
    }

    /**
     * Runs one request in its own transaction.
     * @param {string} mode 'readonly' or 'readwrite'.
     * @param {function(IDBObjectStore): IDBRequest} fn Issues the request.
     * @returns {Promise<*>} The request result, once the transaction completes.
     */
    function dbRequest(mode, fn) {
        return openDb().then(function (db) {
            return new Promise(function (resolve, reject) {
                var tx = db.transaction(DB_STORE, mode);
                var req = fn(tx.objectStore(DB_STORE));
                tx.oncomplete = function () { db.close(); resolve(req.result); };
                // Every failure ends in abort; a full disk at commit time raises abort without an error event.
                tx.onabort = function () { db.close(); reject(tx.error || new Error('The WAD cache transaction was aborted')); };
            });
        });
    }

    /** Resolves to the cached WAD ({ name, data: ArrayBuffer }), or to a falsy value when there is none or the cache is unavailable. */
    FODoom.loadWad = function () {
        return dbRequest('readonly', function (s) { return s.get(DB_KEY); }).catch(function () { return null; });
    };

    /** Caches a WAD ({ name, data: ArrayBuffer }), replacing the previous one. Errors are ignored: the cache is only a convenience. */
    FODoom.saveWad = function (wad) {
        return dbRequest('readwrite', function (s) { return s.put(wad, DB_KEY); }).catch(function () { });
    };

    // ---- styles (injected once, so the control needs no separate CSS resource) ----

    var CSS = [
        '.foomDoom,.foomDoom-host{width:100%;height:100%;min-width:0;min-height:0;box-sizing:border-box}',
        '.fodoom{position:relative;display:flex;flex-direction:column;align-items:center;background:#000;color:#ddd;font:13px/1.4 Consolas,monospace;outline:none;padding:8px;box-sizing:border-box;width:100%}',
        '.foomDoom-host .fodoom,.fodoom:fullscreen{height:100%;min-height:0}',
        '.fodoom:focus{box-shadow:inset 0 0 0 2px #b00}',
        '.fodoom-viewport{display:flex;align-items:center;justify-content:center;width:100%;min-width:0}',
        '.foomDoom-host .fodoom-viewport,.fodoom:fullscreen .fodoom-viewport{flex:1;min-height:0;container-type:size}',
        '.fodoom-screen{position:relative;width:min(100%,calc(70vh * 4 / 3));aspect-ratio:4/3;background:#000}',
        '.foomDoom-host .fodoom-screen,.fodoom:fullscreen .fodoom-screen{width:min(100%,calc(100cqh * 4 / 3));flex-shrink:0}',
        '.fodoom-canvas{width:100%;height:100%;display:block;image-rendering:pixelated;cursor:crosshair}',
        '.fodoom-overlay{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;background:radial-gradient(#400,#000);text-align:center;padding:16px}',
        '.fodoom-title{font:bold 42px Impact,sans-serif;color:#c00;text-shadow:3px 3px 0 #300;letter-spacing:2px}',
        '.fodoom-btn{background:#600;color:#fff;border:1px solid #f33;padding:6px 14px;font:bold 13px Consolas,monospace;cursor:pointer}',
        '.fodoom-btn:disabled{opacity:.4;cursor:default}',
        '.fodoom-status{min-height:1.4em;color:#fc6}',
        '.fodoom-bar{display:flex;gap:8px;align-items:center;margin-top:6px;width:min(100%,calc(70vh * 4 / 3));justify-content:space-between}',
        '.foomDoom-host .fodoom-bar,.fodoom:fullscreen .fodoom-bar{width:100%;flex-shrink:0}',
        '.fodoom-bar .fodoom-btn{flex-shrink:0}',
        '.fodoom-help{color:#888;font-size:11px}',
        '.fodoom-help kbd{border:1px solid #555;padding:0 3px;color:#ccc}'
    ].join('\n');

    /** Adds the style sheet to the page once, however many players exist. */
    function injectCss() {
        if (!document.getElementById('fodoom-css')) {
            var style = document.createElement('style');
            style.id = 'fodoom-css';
            style.textContent = CSS;
            document.head.appendChild(style);
        }
    }

    /** Creates an element with an optional class name and text content. */
    function el(tag, cls, text) {
        var e = document.createElement(tag);
        if (cls) {
            e.className = cls;
        }
        if (text) {
            e.textContent = text;
        }
        return e;
    }

    // ---- Player ----

    /**
     * One game instance. Create it with FODoom.create().
     * @param {Element} container Host element; its existing content is replaced.
     * @param {Object} [options] See FODoom.create().
     */
    function Player(container, options) {
        this.container = container;
        this.bundledWad = (options && options.bundledWad) || null;
        this.listeners = [];
        this.held = {};
        this.mouseFire = false;     // the left mouse button is holding the fire key
        this.module = null;
        this.starting = false;      // the engine is being created; module is not set yet
        this.wad = null;
        injectCss();
        this.buildDom();
        this.bindEvents();
        this.refreshCachedWad();
    }

    /** Builds the canvas, the start overlay and the help bar inside the container. */
    Player.prototype.buildDom = function () {
        var self = this;
        self.root = el('div', 'fodoom');
        self.root.tabIndex = 0;

        self.viewport = el('div', 'fodoom-viewport');
        self.screen = el('div', 'fodoom-screen');
        self.canvas = el('canvas', 'fodoom-canvas');
        self.canvas.width = 640;
        self.canvas.height = 400;
        self.ctx = self.canvas.getContext('2d');
        self.screen.appendChild(self.canvas);

        self.overlay = el('div', 'fodoom-overlay');
        self.overlay.appendChild(el('div', 'fodoom-title', 'DOOM'));
        self.overlay.appendChild(el('div', '', 'Dynamics 365 Finance & Operations edition'));
        self.btnPlay = el('button', 'fodoom-btn', 'Play');
        self.btnLoad = el('button', 'fodoom-btn', 'Load WAD file...');
        self.fileInput = el('input');
        self.fileInput.type = 'file';
        self.fileInput.accept = '.wad,.WAD';
        self.fileInput.style.display = 'none';
        self.status = el('div', 'fodoom-status');
        [self.btnPlay, self.btnLoad].forEach(function (b) { b.type = 'button'; });
        if (self.bundledWad) {
            self.btnBundled = el('button', 'fodoom-btn', 'Play ' + self.bundledWad.title);
            self.btnBundled.type = 'button';
            self.overlay.appendChild(self.btnBundled);
        }
        self.overlay.appendChild(self.btnPlay);
        self.overlay.appendChild(self.btnLoad);
        self.overlay.appendChild(self.fileInput);
        self.overlay.appendChild(self.status);
        self.overlay.appendChild(el('div', 'fodoom-help', 'Bring your own WAD: Freedoom (freedoom.github.io) or your copy of DOOM.WAD / DOOM1.WAD'));
        self.screen.appendChild(self.overlay);

        var bar = el('div', 'fodoom-bar');
        var help = el('div', 'fodoom-help');
        help.innerHTML = '<kbd>&larr;&uarr;&rarr;&darr;</kbd> move &middot; <kbd>Ctrl</kbd>/click fire &middot; <kbd>Space</kbd> use &middot; '
            + '<kbd>Shift</kbd> run &middot; <kbd>,</kbd><kbd>.</kbd> strafe &middot; <kbd>1-7</kbd> weapons &middot; <kbd>Tab</kbd> map &middot; <kbd>Esc</kbd> menu';
        self.btnFull = el('button', 'fodoom-btn', 'Fullscreen');
        self.btnFull.type = 'button';
        bar.appendChild(help);
        bar.appendChild(self.btnFull);

        self.viewport.appendChild(self.screen);
        self.root.appendChild(self.viewport);
        self.root.appendChild(bar);
        self.container.innerHTML = '';
        self.container.appendChild(self.root);
    };

    /** Adds an event listener and records it so that destroy() can remove it. */
    Player.prototype.on = function (target, type, fn, opts) {
        target.addEventListener(type, fn, opts);
        this.listeners.push([target, type, fn, opts]);
    };

    /** Connects keyboard, mouse and button events. */
    Player.prototype.bindEvents = function () {
        var self = this;

        // keys are only taken while the game has focus; everything else keeps working as normal F&O shortcuts
        function key(pressed) {
            return function (e) {
                if (!self.module) {
                    return;
                }
                var k = doomKey(e.code);
                if (!k) {
                    return;
                }
                e.preventDefault();
                e.stopPropagation();
                if (pressed && e.repeat) {
                    return;
                }
                self.push(pressed, k);
            };
        }
        self.on(self.root, 'keydown', key(true));
        self.on(self.root, 'keyup', key(false));
        self.on(self.root, 'blur', function () { self.releaseAll(); });

        self.on(self.canvas, 'mousedown', function (e) {
            self.root.focus({ preventScroll: true });
            if (self.module && e.button === 0) {
                e.preventDefault();
                self.mouseFire = true;
                self.push(true, KEY_FIRE);
            }
        });
        // on window, because the button can be released outside the canvas
        self.on(global, 'mouseup', function (e) {
            if (e.button === 0 && self.mouseFire) {
                self.mouseFire = false;
                if (self.module) {
                    self.push(false, KEY_FIRE);
                }
            }
        }, true);
        self.on(self.canvas, 'contextmenu', function (e) { e.preventDefault(); });

        self.on(self.btnPlay, 'click', function () { self.start(); });
        if (self.btnBundled) {
            self.on(self.btnBundled, 'click', function () { self.playBundled(); });
        }
        self.on(self.btnLoad, 'click', function () { self.fileInput.click(); });
        self.on(self.fileInput, 'change', function () { self.pickFile(); });
        self.on(self.btnFull, 'click', function () {
            if (document.fullscreenElement) {
                document.exitFullscreen();
            } else if (self.root.requestFullscreen) {
                self.root.requestFullscreen();
            }
            self.root.focus({ preventScroll: true });
        });
    };

    /** Sends a key press or release to the engine and tracks which keys are held. Requires a running engine. */
    Player.prototype.push = function (pressed, k) {
        if (pressed) {
            this.held[k] = true;
        } else {
            delete this.held[k];
        }
        this.module._d365_push_key(pressed ? 1 : 0, k);
    };

    /** Releases every held key, so that the player does not keep moving or firing after focus is lost. */
    Player.prototype.releaseAll = function () {
        var self = this;
        if (self.module) {
            Object.keys(self.held).forEach(function (k) { self.module._d365_push_key(0, Number(k)); });
        }
        self.held = {};
    };

    /** Shows a message on the start overlay; an empty value clears it. */
    Player.prototype.setStatus = function (text) {
        this.status.textContent = text || '';
    };

    /** Enables the Play button when a WAD from an earlier visit is cached. */
    Player.prototype.refreshCachedWad = function () {
        var self = this;
        self.btnPlay.disabled = true;
        FODoom.loadWad().then(function (wad) {
            if (wad && wad.data) {
                if (self.module || self.starting || self.wad) {
                    return;
                }
                self.wad = wad;
                self.btnPlay.disabled = false;
                self.btnPlay.textContent = 'Play ' + wad.name;
            } else {
                self.btnPlay.style.display = self.bundledWad ? 'none' : '';
                if (!self.starting && !self.module) {
                    self.setStatus(self.bundledWad ? '' : 'Load a WAD file to start.');
                }
            }
        });
    };

    /** Reads the selected file, checks that it is a base game WAD (IWAD), caches it and starts the game. */
    Player.prototype.pickFile = function () {
        var self = this, file = self.fileInput.files && self.fileInput.files[0];
        if (!file) {
            return;
        }
        self.setStatus('Reading ' + file.name + '...');
        file.arrayBuffer().then(function (buffer) {
            var bytes = new Uint8Array(buffer);
            var magic = String.fromCharCode(bytes[0], bytes[1], bytes[2], bytes[3]);
            if (magic !== 'IWAD') {
                throw new Error(file.name + ' is not an IWAD (found "' + magic + '")');
            }
            self.wad = { name: file.name.toLowerCase(), data: buffer };
            return FODoom.saveWad(self.wad);
        }).then(function () {
            self.start();
        }).catch(function (e) {
            self.setStatus(e.message || String(e));
        });
    };

    /** Downloads the WAD that the page hosts and starts it. It is not cached, so it never replaces the user's own WAD. */
    Player.prototype.playBundled = function () {
        var self = this, bundled = self.bundledWad;
        if (self.module || self.starting) {
            return;
        }
        self.setStarting(true);
        self.setStatus('Downloading ' + bundled.title + '...');
        global.fetch(bundled.url).then(function (response) {
            if (!response.ok) {
                throw new Error('HTTP ' + response.status);
            }
            return response.arrayBuffer();
        }).then(function (buffer) {
            self.setStarting(false);
            if (!self.destroyed) {
                self.wad = { name: bundled.name, data: buffer };
                self.start();
            }
        }).catch(function (e) {
            self.setStarting(false);
            self.setStatus('Could not download ' + bundled.title + ': ' + (e.message || e));
        });
    };

    /** Marks the engine as starting (or not) and blocks the start buttons meanwhile. Play also needs a WAD. */
    Player.prototype.setStarting = function (starting) {
        this.starting = starting;
        this.btnPlay.disabled = starting || !this.wad;
        this.btnLoad.disabled = starting;
        if (this.btnBundled) {
            this.btnBundled.disabled = starting;
        }
    };

    /** Starts the engine with the current WAD. Does nothing when no WAD is loaded or the game is already starting or running. */
    Player.prototype.start = function () {
        var self = this;
        if (self.module || self.starting || !self.wad) {
            return;
        }
        if (typeof global.createDoomModule !== 'function') {
            self.setStatus('The Doom engine (createDoomModule) is not loaded.');
            return;
        }
        var wad = self.wad;     // a file picked earlier can still replace self.wad while the engine starts
        var wadPath = '/' + wad.name.replace(/[^a-z0-9._-]/g, '_');
        var image = self.ctx.createImageData(640, 400);
        var out = new Uint32Array(image.data.buffer);
        var lastError = '';

        self.setStatus('Starting...');
        self.setStarting(true);

        global.createDoomModule({
            arguments: ['-iwad', wadPath],
            preRun: [function (M) {
                M.FS.writeFile(wadPath, new Uint8Array(wad.data));
            }],
            print: function (t) { if (global.console) { global.console.log('[doom] ' + t); } },
            printErr: function (t) { lastError = t; if (global.console) { global.console.warn('[doom] ' + t); } },
            onAbort: function (what) {
                self.module = null;
                self.overlay.style.display = '';
                self.setStarting(false);
                self.setStatus('Doom stopped: ' + (lastError || what));
            },
            // pixels: 0x00RRGGBB per pixel (little endian BGRX) -> canvas RGBA
            onFrame: function (pixels, w, h) {
                if (w !== image.width || h !== image.height) {
                    image = self.ctx.createImageData(w, h);
                    out = new Uint32Array(image.data.buffer);
                    self.canvas.width = w;
                    self.canvas.height = h;
                }
                for (var i = 0, n = w * h; i < n; i++) {
                    var p = pixels[i];
                    out[i] = 0xff000000 | ((p & 0xff) << 16) | (p & 0xff00) | ((p >>> 16) & 0xff);
                }
                self.ctx.putImageData(image, 0, 0);
            }
        }).then(function (mod) {
            if (self.destroyed) {
                mod._d365_quit();
                return;
            }
            self.module = mod;
            self.setStarting(false);
            self.overlay.style.display = 'none';
            self.setStatus('');
            self.root.focus({ preventScroll: true });
        }).catch(function (e) {
            self.setStarting(false);
            self.setStatus('Could not start Doom: ' + (e && e.message ? e.message : e));
        });
    };

    /** Stops the engine, removes all listeners and removes the player from the page. The instance cannot be reused. */
    Player.prototype.destroy = function () {
        this.destroyed = true;
        if (this.module) {
            try {
                this.module._d365_quit();
            } catch (e) {
                // the engine may already have stopped
            }
            this.module = null;
        }
        this.listeners.forEach(function (l) { l[0].removeEventListener(l[1], l[2], l[3]); });
        this.listeners = [];
        if (this.root && this.root.parentNode) {
            this.root.parentNode.removeChild(this.root);
        }
    };

    /**
     * Creates a player inside an element.
     * @param {Element} container Host element; its existing content is replaced.
     * @param {Object} [options]
     * @param {{title: string, name: string, url: string}} [options.bundledWad] A WAD hosted by the page, offered as a Play button.
     * @returns {Player} Call destroy() on it when the host is removed.
     */
    FODoom.create = function (container, options) {
        return new Player(container, options);
    };
})(window);
