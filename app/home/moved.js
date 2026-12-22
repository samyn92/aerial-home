// Aerial Home was io.aerialhome up to 1.6.0. The TV keeps a page's data per app id, so
// only a page of the old app can read its settings. aerialhome-watcher.sh --import puts
// this one in place of the old app's index.html: it hands the settings over once and
// from then on opens the new app, for anything that still opens the old one.
(function () {
  "use strict";
  var NEW_ID = "io.github.samyn92.aerialhome";
  var APPS = "/media/developer/apps/usr/palm/applications/";
  var KEPT_DIR = "/var/lib/webosbrew/aerialhome";
  var KEPT = KEPT_DIR + "/settings.json";
  var bridges = [];

  function luna(uri, params, done) {
    var b = new PalmServiceBridge();
    bridges.push(b);
    b.onservicecallback = function (msg) {
      var r;
      try { r = JSON.parse(msg); } catch (e) { r = { returnValue: false }; }
      done(r);
    };
    b.call(uri, JSON.stringify(params));
  }
  function exec(command, done) {
    luna("luna://org.webosbrew.hbchannel.service/exec", { command: command }, done);
  }
  function openNew() {
    luna("luna://com.webos.applicationManager/launch", { id: NEW_ID }, function (r) {
      if (r.returnValue !== false) return window.close();
      // The new app is gone: be the old one again.
      exec("cd " + APPS + "io.aerialhome && [ ! -d " + APPS + NEW_ID + " ] && mv index.html.orig index.html && echo back", function (x) {
        if (/back/.test(x.stdoutString || "")) location.reload();
      });
    });
  }

  var settings = localStorage.getItem("aerialHome.settings.v1") || "{}";
  exec(
    "umask 077; [ -f " + KEPT + " ] || { mkdir -p " + KEPT_DIR + " && echo " + btoa(unescape(encodeURIComponent(settings))) +
    " | base64 -d > " + KEPT + ".tmp && mv " + KEPT + ".tmp " + KEPT + "; }",
    openNew
  );
  document.addEventListener("webOSRelaunch", openNew);
})();
