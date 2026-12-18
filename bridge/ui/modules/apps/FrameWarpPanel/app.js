// Frame Warp for BeamNG: in-game settings panel (UI app). Unofficial community mod.
// All values go through the frameWarpPanel Lua extension, which checks them before applying.
angular.module('beamng.apps')
// A range slider that follows the panel's value unless it is being dragged.
.directive('fwpRange', [function () {
  'use strict';
  return {
    restrict: 'A',
    link: function (scope, element, attrs) {
      var input = element[0];
      var dragging = false;
      function option() { return scope.$eval(attrs.fwpRange); }
      function group() { return scope.$eval(attrs.fwpGroup); }
      var o = option();
      input.min = o.min; input.max = o.max; input.step = o.step;
      scope.$watch(function () { return scope.value(group(), option().key); }, function (v) {
        if (!dragging && v !== null && v !== undefined) input.value = v;
      });
      input.addEventListener('input', function () {
        dragging = true;
        var v = Number(input.value);
        // Resolution changes rebuild DLSS buffers, so those wait until the slider is let go.
        if (option().applyOnRelease) scope.$evalAsync(function () { scope.preview(option().key, v); });
        else scope.$evalAsync(function () { scope.set(group(), option().key, v, true); });
      });
      input.addEventListener('change', function () {
        var v = Number(input.value);
        scope.$evalAsync(function () { scope.set(group(), option().key, v, true); });
        setTimeout(function () { dragging = false; }, 600);
      });
    }
  };
}])
.directive('frameWarpPanel', [function () {
  'use strict';
  return {
    templateUrl: '/ui/modules/apps/FrameWarpPanel/app.html',
    replace: true,
    restrict: 'EA',
    scope: true,
    link: function (scope) {
      var EXT = 'extensions.frameWarpPanel.';
      scope.st = null;
      scope.tab = 'dlss';
      scope.edit = {};          // slider values being dragged: key -> {v, until}
      var sendTimers = {};

      function lua(cmd) { bngApi.engineLua(EXT + cmd); }
      function luaValue(v) {
        if (v === true || v === false) return v ? 'true' : 'false';
        var n = Number(v);
        return isFinite(n) ? String(n) : 'nil';
      }
      function luaString(s) { return '"' + String(s).replace(/[^A-Za-z0-9_]/g, '') + '"'; }

      scope.$on('FrameWarpState', function (event, data) {
        scope.$evalAsync(function () { scope.st = data; });
      });

      lua('uiHeartbeat()');
      lua('requestState()');
      var heartbeat = setInterval(function () { lua('uiHeartbeat()'); }, 1000);
      scope.$on('$destroy', function () {
        clearInterval(heartbeat);
        Object.keys(sendTimers).forEach(function (k) { clearTimeout(sendTimers[k]); });
      });

      // ---- values -------------------------------------------------------------------------------------------
      scope.value = function (group, key) {
        var e = scope.edit[key];
        if (e && e.until > Date.now()) return e.v;
        if (!scope.st) return null;
        return scope.st[group].values[key];
      };
      scope.set = function (group, key, v, slider) {
        if (slider) {
          v = Number(v);
          scope.edit[key] = {v: v, until: Date.now() + 900};
          clearTimeout(sendTimers[key]);
          sendTimers[key] = setTimeout(function () { send(group, key, v); }, 90);
          return;
        }
        delete scope.edit[key];
        send(group, key, v);
      };
      scope.preview = function (key, v) { scope.edit[key] = {v: Number(v), until: Date.now() + 60000}; };
      function send(group, key, v) {
        var fn = group === 'dlss' ? 'setDlss(' : group === 'lod' ? 'lodSet(' : group === 'rt' ? 'setRt(' : 'setWarp(';
        lua(fn + luaString(key) + ',' + luaValue(v) + ')');
      }

      scope.visible = function (group, o) {
        if (!scope.st) return false;
        var values = scope.st[group].values;
        if (o.parent) {
          var pv = values[o.parent];
          if (pv === false || pv === 0) return false;
        }
        if (o.showIf && values[o.showIf[0]] !== o.showIf[1]) return false;
        return true;
      };
      scope.choiceAllowed = function (o, c) {
        // DLSS Multi Frame Generation (3x and up) needs an RTX 50 card.
        return !(o.key === 'BeamNGNativeFG' && c[0] > 2 && !(scope.st && scope.st.hub.rtx50));
      };
      function resolutionName(v) {
        if (v >= 0.97) return 'Native';
        if (v >= 0.74) return 'Quality';
        if (v >= 0.6) return 'Balanced';
        return 'Performance';
      }
      scope.format = function (o, v) {
        if (v === null || v === undefined) return '';
        if (o.offAt !== undefined && Number(v) === o.offAt) return 'Off';
        if (o.zeroText && Number(v) === 0) return o.zeroText;
        if (o.pct) {
          var t = Math.round(Number(v) * 100) + '%';
          return o.levels ? t + '  ' + resolutionName(Number(v)) : t;
        }
        var fmt = o.fmt || '%.2f';
        var m = /%\.(\d)f/.exec(fmt);
        var text = m ? Number(v).toFixed(Number(m[1])) : String(Math.round(Number(v)));
        return fmt.replace(/%(\.\d)?[fd]/, text);
      };

      // ---- actions ------------------------------------------------------------------------------------------
      scope.open = function (v) { lua('setOpen(' + (v ? 'true' : 'false') + ')'); };
      scope.preset = function (id) { lua('applyPreset(' + luaString(id) + ')'); };
      scope.resetDlss = function () { lua('resetDlss()'); };
      scope.resetWarp = function () { lua('resetWarp()'); };
      scope.resetRt = function () { lua('resetRt()'); };
      scope.retryRt = function () { lua('retryRt()'); };
      scope.rtStatus = function () {
        var r = scope.st && scope.st.rt;
        if (!r || !r.known) return {text: 'Needs the 3.0.9 installer', tone: 'warn'};
        if (!r.installed) return {text: 'Not installed', tone: 'off'};
        if (r.on) return {text: 'On', tone: 'on'};
        if (r.values.RTEnabled && r.note && r.note !== 'off') return {text: r.note, tone: 'warn'};
        if (r.crash) return {text: 'Closed the game last time', tone: 'warn'};
        if (r.failed) return {text: 'Switched itself off', tone: 'warn'};
        if (r.needsFgOff) return {text: 'Off (needs frame generation off)', tone: 'off'};
        if (!r.inLevel) return {text: 'Off (load a map to use it)', tone: 'off'};
        return {text: 'Off', tone: 'off'};
      };
      scope.setOverlay = function (v) { lua('setOverlay(' + (v ? 'true' : 'false') + ')'); };
      scope.setOverlayStyle = function (v) { lua('setOverlayStyle(' + luaString(v) + ')'); };
      scope.cleanUpEdges = function () { lua('cleanUpEdges()'); };
      scope.useSaferSettings = function () { lua('useSaferSettings()'); };
      scope.setCorner = function (c) { lua('setOverlayCorner(' + luaString(c) + ')'); };
      scope.setMatchCap = function (v) { lua('setMatchCap(' + (v ? 'true' : 'false') + ')'); };
      scope.capText = function () {
        var c = (scope.st && scope.st.cap) || {};
        if (c.why === 'dynamic') return 'Not capping: in Dynamic and Auto frame generation, DLSS picks the multiplier itself, and a cap would push it to the highest one. Pick Fixed to use this.';
        if (c.why === 'low') return 'Not capping: ' + c.mult + 'x on a ' + c.refresh + ' Hz display would leave fewer than 60 rendered fps, which smears edges and adds lag. Pick a lower multiplier to use this.';
        if (!c.target) return 'With frame generation on, caps the rendered frame rate so the generated frames fit your display. Less GPU load and heat, no frames you would see are lost.';
        var line = c.target + ' fps x ' + c.mult + 'x = ' + (c.target * c.mult) + ' of your ' + c.refresh + ' Hz.';
        if (!c.supported) return 'Set Limit frame rate to ' + c.target + ' in Options > Graphics: ' + line;
        if (!c.on) return 'Off. Suggested limit: ' + line;
        return 'Capped at ' + line + ' Your own limit comes back when frame generation is off.';
      };
      scope.setSplitPause = function (v) { lua('setSplitPause(' + (v ? 'true' : 'false') + ')'); };
      scope.dismissLastSession = function () { lua('dismissLastSession()'); };
      scope.lastSessionText = function () {
        var l = scope.st && scope.st.lastSession;
        if (!l) return null;
        var parts = [];
        if (l.fg != null) parts.push('frame generation ' + l.fg);
        if (l.warp != null) parts.push('Frame Warp ' + l.warp);
        if (l.dlss5 != null) parts.push('DLSS 5 ' + l.dlss5);
        if (l.baseFps) parts.push(l.baseFps + ' fps rendered');
        if (l.vramPeakMB && l.vramBudgetMB) parts.push('video memory peak ' + (l.vramPeakMB / 1024).toFixed(1) + ' of ' + (l.vramBudgetMB / 1024).toFixed(1) + ' GB');
        if (l.cap) parts.push('capped at ' + l.cap + ' fps');
        if (l.lod) parts.push('LOD menu on');
        if (l.split) parts.push('split screen');
        return "BeamNG didn't close normally last time. Running then: " + parts.join(', ') + '.';
      };
      scope.lodEnable = function (v) { lua('lodEnable(' + (v ? 'true' : 'false') + ')'); };
      scope.lodPreset = function (id) { lua('lodPreset(' + luaString(id) + ')'); };
      scope.lodWindow = function () { lua('setLodOpen(true)'); };
      scope.lodGroups = ['Objects', 'Terrain', 'Vegetation', 'View'];
      scope.inGroup = function (o, g) { return o.group === g; };
      scope.lodState = function (o) {
        var s = scope.st && scope.st.lod && scope.st.lod.status;
        return (s && s[o.key]) || {};
      };

      // ---- status -------------------------------------------------------------------------------------------
      scope.perf = function () { return (scope.st && scope.st.perf) || {}; };
      scope.fps = function () { return scope.perf().outFps || null; };
      scope.problem = function () {
        var h = scope.st && scope.st.hub;
        if (!h) return 'Starting...';
        return scope.perf().warpHint || (h.running ? null : 'The Frame Warp add-on is not running. Run the installer again.');
      };
      scope.warpOn = function () { return scope.perf().warpOn === true; };
    }
  };
}]);
