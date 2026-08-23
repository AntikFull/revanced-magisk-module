#!/system/bin/sh
MODDIR="$(dirname "$(readlink -f "$0")")"
export MODDIR
. "$MODDIR/utils.sh"

run() {
	local timeout=60
	while [ "$(getprop sys.boot_completed)" != 1 ] && [ "$timeout" -gt 0 ]; do
		sleep 2
		timeout=$((timeout - 2))
	done

	timeout=30
	while [ ! -d "/sdcard/Android" ] && [ "$timeout" -gt 0 ]; do
		sleep 1
		timeout=$((timeout - 1))
	done

	sleep 3

	if ! get_basepath >/dev/null 2>&1; then
		self_heal_package || :
	fi

	BASEPATH=$(get_basepath)
	if [ -z "$BASEPATH" ]; then
		ch_desc_err "App not installed"
		return 1
	fi

	mount_rv "$BASEPATH"
}

if [ ! -f "$MODDIR/disabled_by_action" ]; then
	run
fi
