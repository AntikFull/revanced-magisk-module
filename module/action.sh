#!/system/bin/sh
MODDIR="$(dirname "$(readlink -f "$0")")"
export MODDIR
. "$MODDIR/utils.sh"

if [ -f "$MODDIR/disabled_by_action" ]; then
	rm -f "$MODDIR/disabled_by_action"
	mount_rv_now
	echo "* Enabled successfully"
else
	umount_all
	touch "$MODDIR/disabled_by_action"
	ch_desc "⛔ Disabled by action"
	echo "* Disabled successfully"
fi
