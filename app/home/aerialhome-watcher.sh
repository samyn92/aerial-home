#!/bin/sh
# Aerial Home watcher: show Aerial Home wherever LG's home screen would appear.
#
#   aerialhome-watcher.sh [--boot]   start (stopping a running watcher first)
#   aerialhome-watcher.sh --stop     stop the running watcher
#   aerialhome-watcher.sh --allow    leave LG's home alone until Aerial Home is back
#   aerialhome-watcher.sh --apps     print a line whenever an app is installed, updated
#                                    or removed (run by the app through the Homebrew
#                                    Channel, which it also keeps from hanging), and
#                                    come back quickly when an app closes
#   aerialhome-watcher.sh --import   take over from the app's old id, and print its settings
#
# Started at boot by /var/lib/webosbrew/init.d/50-aerialhome (with --boot), or by
# the app when "Replace LG's home screen" is switched on. Runs as its own session
# (setsid) so it can be stopped as a group. Exits when the app is uninstalled.
APP=io.github.samyn92.aerialhome
OLD=io.aerialhome # up to 1.6.0
APPS=/media/developer/apps/usr/palm/applications
APPDIR=$APPS/$APP
KEPT=/var/lib/webosbrew/aerialhome/settings.json # the app's copy of its settings
# State lives in a directory only root can write, never in world-writable /tmp.
if [ -d /run ]; then STATE=/run/aerialhome; else STATE=/var/run/aerialhome; fi
PIDFILE=$STATE/watcher.pid
APPS_PIDFILE=$STATE/apps.pid
ALLOW=$STATE/allow-lg-home # present while the user opened LG's home on purpose
LEGACY_PIDFILE=/tmp/aerialhome-watcher.pid # used by versions before 1.5.0

state_dir() {
  if [ -L "$STATE" ] || { [ -e "$STATE" ] && [ "$(stat -c %u "$STATE")" != 0 ]; }; then rm -rf "$STATE"; fi
  mkdir -p -m 700 "$STATE"
}

# Stop the watcher recorded in a pid file, but only if that pid really is one.
stop_from() {
  [ -f "$1" ] || return 0
  pid=$(cat "$1" 2>/dev/null)
  case "$pid" in '' | *[!0-9]* | 0 | 1) return 0 ;; esac
  [ "$pid" = $$ ] && return 0
  if tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | grep -q aerialhome-watcher; then
    kill -TERM -"$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
  fi
}

stop_all() {
  stop_from "$PIDFILE"
  rm -f "$PIDFILE"
  if [ -f "$LEGACY_PIDFILE" ] && [ ! -L "$LEGACY_PIDFILE" ]; then
    stop_from "$LEGACY_PIDFILE"
  fi
  rm -f "$LEGACY_PIDFILE"
}

launch() {
  luna-send -n 1 luna://com.webos.applicationManager/launch "{\"id\":\"${1:-$APP}\"}" </dev/null 2>/dev/null |
    grep -q '"returnValue":true'
}

# Aerial Home is the home screen: through Home Chooser, or through our own boot script.
is_home() {
  [ -f /var/lib/webosbrew/init.d/50-aerialhome ] && return 0
  home=$(cat /var/lib/webosbrew/homechooser/home 2>/dev/null)
  [ "$home" = "$APP" ] || [ "$home" = "$OLD" ]
}

# When the app in front closes, webOS shows an empty screen for a second before it opens
# the home screen. Open Aerial Home at once instead, unless another app is on its way.
fast_return() {
  front=
  coming=
  luna-send -n 1000000 luna://com.webos.applicationManager/getAppLifeEvents '{"subscribe":true}' </dev/null 2>/dev/null |
    while read -r line; do
      event=${line#*\"event\":\"}
      event=${event%%\"*}
      id=${line#*\"appId\":\"}
      id=${id%%\"*}
      case "$event" in
        splash | launch | relaunch)
          [ "$id" = "$APP" ] || [ "$id" = com.webos.app.home ] || [ "$id" = "$front" ] || coming=$id
          ;;
        foreground)
          # A panel over the app in front, such as Home Chooser, doesn't replace it.
          case "$line" in *_TYPE_OVERLAY*) continue ;; esac
          front=$id
          coming=
          ;;
        close | stop)
          [ "$id" = "$coming" ] && coming=
          [ "$event" = close ] && [ "$id" = "$front" ] || continue
          front=
          if [ -z "$coming" ] && [ "$id" != "$APP" ] && [ "$id" != com.webos.app.home ] && [ ! -f "$ALLOW" ] && is_home; then
            luna-send -n 1 luna://com.webos.service.tvpower/power/getPowerState '{}' </dev/null 2>/dev/null |
              grep -q '"state": *"Active"' && launch
          fi
          ;;
      esac
    done
}

# The Homebrew Channel's service sometimes hangs for good: a process it forks to run a
# command gets stuck on a lock before it becomes that command, and the service waits for
# it. Ending that process frees the service. $PPID is the service here; a child is only
# touched if it's still a copy of the service itself (same program, same command line)
# on two looks, five seconds apart, with the service waiting both times.
unstick() {
  service=$(readlink "/proc/$PPID/exe")
  seen=
  while sleep 5 && [ -d "/proc/$PPID" ]; do
    stuck=
    case "$(cat "/proc/$PPID/wchan" 2>/dev/null)" in
      *pipe*) # pipe_wait, or pipe_read on newer kernels
        for child in $(cat "/proc/$PPID/task/$PPID/children" 2>/dev/null); do
          [ -n "$service" ] && [ "$(readlink "/proc/$child/exe")" = "$service" ] &&
            [ "$(tr '\0' ' ' <"/proc/$child/cmdline")" = "$(tr '\0' ' ' <"/proc/$PPID/cmdline")" ] && stuck=$child
        done
        ;;
    esac
    if [ -n "$stuck" ] && [ "$stuck" = "$seen" ]; then
      kill -KILL "$stuck" && echo unstuck
    fi
    seen=$stuck
  done
}

# The old app's page can read its settings and nothing else can, so it's replaced by one
# that saves them to $KEPT and then opens this app (see moved.js).
import_old() {
  [ -f "$APPS/$OLD/index.html" ] || return 0
  luna-send -n 1 luna://com.webos.applicationManager/closeByAppId "{\"id\":\"$OLD\"}" </dev/null >/dev/null 2>&1
  stop_all
  stop_from "$APPS_PIDFILE"
  cd "$APPS/$OLD" || return 0
  [ -f index.html.orig ] || cp index.html index.html.orig || return 0
  cp "$APPDIR/home/moved.js" moved.js && cp "$APPDIR/home/moved.html" index.html || return 0
  # What the old app downloaded, so it needn't be fetched again.
  [ -d user-icons ] && [ ! -e "$APPDIR/user-icons" ] && cp -r user-icons "$APPDIR/"
  [ -d previews ] && [ ! -e "$APPDIR/previews" ] && mv previews "$APPDIR/"
  sleep 1 # let the old page go, or it would only be brought to the front
  launch "$OLD" || return 0
  i=0
  while [ ! -f "$KEPT" ] && [ $i -lt 9 ]; do
    i=$((i + 1))
    sleep 1
  done
  cat "$KEPT" 2>/dev/null
}

case "$1" in
  --import)
    import_old
    exit 0
    ;;
  --stop)
    stop_all
    exit 0
    ;;
  --allow)
    state_dir
    touch "$ALLOW"
    exit 0
    ;;
  --apps)
    # The Homebrew Channel doesn't end a command when the app that asked for it goes
    # away, so each start replaces the one before; a closed pipe ends it as well.
    [ -d "$APPDIR" ] || exit 0
    state_dir
    stop_from "$APPS_PIDFILE"
    echo $$ >"$APPS_PIDFILE"
    trap '' PIPE
    unstick &
    fast_return &
    luna-send -n 1000000 luna://com.webos.applicationManager/listApps '{"subscribe":true}' </dev/null 2>/dev/null |
      {
        read -r line && echo ready # the first answer is the whole list as it is now
        while read -r line; do
          [ -d "$APPDIR" ] || break
          echo changed || break
        done
        kill -TERM -$$ 2>/dev/null # luna-send would only notice at its next message
      }
    exit 0
    ;;
esac

[ -d "$APPDIR" ] || exit 0
state_dir
stop_all
echo $$ >"$PIDFILE"
exec >>"$STATE/watcher.log" 2>&1

if [ "$1" = "--boot" ]; then
  # The app manager accepts launches a little while after boot.
  i=0
  while [ $i -lt 30 ]; do
    launch && break
    i=$((i + 1))
    sleep 2
  done
fi

while [ -d "$APPDIR" ]; do
  window=0
  count=0
  luna-send -n 1000000 luna://com.webos.applicationManager/getForegroundAppInfo '{"subscribe":true}' </dev/null 2>/dev/null |
    while read -r line; do
      case "$line" in
        *'"appId":"com.webos.app.home"'*)
          [ -f "$ALLOW" ] && continue
          now=$(date +%s)
          if [ $((now - window)) -gt 30 ]; then
            window=$now
            count=0
          fi
          count=$((count + 1))
          # At most three redirects per half minute, so nothing can loop the TV.
          [ $count -le 3 ] && launch
          ;;
        *"\"appId\":\"$APP\""*)
          rm -f "$ALLOW"
          ;;
      esac
    done
  # The subscription ended (e.g. the app manager restarted); resubscribe.
  sleep 5
done
rm -f "$PIDFILE"
