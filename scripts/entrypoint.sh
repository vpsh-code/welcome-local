#!/bin/sh
set -eu
umask 077
case "${1:-main}" in
  main)
    /opt/netatmo-welcome-local/netatmo-local init
    exec /opt/netatmo-welcome-local/go2rtc -config /var/lib/netatmo-welcome-local/go2rtc.yaml
    ;;
  apple)
    test -f /var/lib/netatmo-welcome-local/apple.yaml
    exec /opt/netatmo-welcome-local/go2rtc -config /var/lib/netatmo-welcome-local/apple.yaml
    ;;
  *) exec "$@" ;;
esac
