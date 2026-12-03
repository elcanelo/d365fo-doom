// FOOM_DoomControl.js - D365 F&O extensible control client for FOOM (runtime class FOOM_DoomControl).
// The template only loads this file; the player and the ~500 KB engine are loaded on demand
// in order, so they are only downloaded when a form with the control is opened.
// Edit this file, not the model's copy: engine/Sync-FOOMResources.ps1 overwrites that copy.
// SPDX-License-Identifier: GPL-2.0-or-later
(function () {
    'use strict';

    var DEPENDENCIES = [
        '/resources/scripts/FOOM_DoomPlayer.js',
        '/resources/scripts/FOOM_DoomEngine.js'
    ];
    var loading = null;

    // Loads one script. Removes the tag of an earlier failed attempt first, so that a retry requests the file again.
    function loadScript(src) {
        return new Promise(function (resolve, reject) {
            var existing = document.querySelector('script[data-foom-src="' + src + '"]');
            if (existing) {
                existing.parentNode.removeChild(existing);
            }
            var script = document.createElement('script');
            script.src = src;
            script.async = false;
            script.setAttribute('data-foom-src', src);
            script.onload = function () { resolve(); };
            script.onerror = function () { reject(new Error('Could not load ' + src)); };
            document.head.appendChild(script);
        });
    }

    // Loads the player and the engine once per page. Concurrent callers share one promise; a failure allows a retry.
    function loadDependencies() {
        if (window.FOOM && typeof window.createDoomModule === 'function') {
            return Promise.resolve();
        }
        if (!loading) {
            loading = DEPENDENCIES.reduce(function (chain, src) {
                return chain.then(function () { return loadScript(src); });
            }, Promise.resolve());
            loading.catch(function () { loading = null; });
        }
        return loading;
    }

    // Control constructor. The name must match the template ID in the X++ class FOOM_DoomControl and the element ID
    // in FOOM_DoomControl.htm. The form can close while the scripts load, hence the disposed checks.
    $dyn.controls.FOOMControl = function (props, element) {
        var self = this;
        $dyn.ui.Control.apply(this, arguments);

        self.player = null;
        self.disposed = false;
        self.host = element.querySelector('.foom-control-host') || element;

        loadDependencies().then(function () {
            if (!self.disposed) {
                self.player = window.FOOM.create(self.host);
            }
        }, function (err) {
            if (!self.disposed) {
                self.host.textContent = 'FOOM could not start: ' + err.message;
            }
        });

        return self;
    };

    $dyn.controls.FOOMControl.prototype = $dyn.extendPrototype($dyn.ui.Control.prototype, {
        // Called by the F&O client when the form closes: stops the engine before the element goes away.
        dispose: function () {
            this.disposed = true;
            if (this.player) {
                this.player.destroy();
                this.player = null;
            }
            $dyn.ui.Control.prototype.dispose.apply(this);
        }
    });
})();
