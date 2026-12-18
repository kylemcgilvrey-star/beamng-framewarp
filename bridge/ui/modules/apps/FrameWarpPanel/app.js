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
        scope.$evalAsync(function () { scope.set(group(), option().key, v, true); });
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
      function send(group, key, v) {
        lua((group === 'dlss' ? 'setDlss(' : 'setWarp(') + luaString(key) + ',' + luaValue(v) + ')');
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
      scope.format = function (o, v) {
        if (v === null || v === undefined) return '';
        if (o.zeroText && Number(v) === 0) return o.zeroText;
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

      // ---- status -------------------------------------------------------------------------------------------
      scope.fps = function () {
        var st = scope.st;
        if (!st) return null;
        if (st.native && st.native.outputFps) return Math.round(st.native.outputFps);
        if (st.hub.presentFps) return Math.round(st.hub.presentFps);
        return null;
      };
      scope.problem = function () {
        var h = scope.st && scope.st.hub;
        if (!h) return 'Starting...';
        if (!h.running) return 'The Frame Warp add-on is not running. Run the installer again.';
        if (!h.reflex2warp) return 'Reflex2Warp is not loaded. Run the installer again.';
        if (!h.runtime) return "NVIDIA's Frame Warp file is missing. Run the installer again.";
        return null;
      };
      scope.warpOn = function () {
        return scope.st && scope.st.hub.running && scope.st.warp.values.Enabled === true && !scope.problem();
      };
    }
  };
}]);
