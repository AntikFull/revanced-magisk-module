#!/system/bin/sh

RVPATH=/data/adb/rvhc/${MODDIR##*/}.apk
STOCK_CACHE=/data/adb/rvhc/stock_${MODDIR##*/}.apk
. "$MODDIR/config"

ch_desc() {
	sed -i "s|^description=.*|description=${1}|" "$MODDIR/module.prop"
}

ch_desc_err() {
	ch_desc "⚠️ Needs reflash: '${1}'"
}

pmex() {
	OP=$(pm "$@" 2>&1 </dev/null | tr -d '\r')
	RET=$?
	echo "$OP"
	return $RET
}

get_app_version() {
	VERSION=$(dumpsys package "$PKG_NAME" 2>&1 | grep -m1 "versionName=")
	VERSION="${VERSION#*=}"
	VERSION=$(echo "$VERSION" | tr -d '\r\n[:space:]')
	echo "$VERSION"
}

get_basepath() {
	RAW=$(pm path "$PKG_NAME" 2>/dev/null | tr -d '\r')
	BASE=$(echo "$RAW" | grep -m1 "base.apk")
	if [ -z "$BASE" ]; then
		BASE=$(echo "$RAW" | head -n1)
	fi
	BASE=${BASE#*:}
	BASE=${BASE%/*}
	if [ -n "$BASE" ] && [ -d "$BASE" ] && [ -f "$BASE/base.apk" ]; then
		echo "$BASE"
		return 0
	fi
	return 1
}

umount_all() {
	su -M -c grep -F "$PKG_NAME" /proc/mounts | while read -r line; do
		mp=${line#* }
		mp=${mp%% *}
		mp=${mp%%\\*}
		su -M -c umount -l "${mp}" 2>/dev/null || :
	done
	am force-stop "$PKG_NAME" 2>/dev/null || :
}

get_mounts() {
	su -M -c grep -F "$PKG_NAME" /proc/mounts || :
}

apply_playstore_detach() {
	for detach_dir in /data/adb/modules/detach /data/adb/modules/zygisk-detach /data/adb/detach /data/adb/modules_update/detach; do
		if [ -d "$detach_dir" ]; then
			local dfile="$detach_dir/detach.txt"
			if [ -f "$dfile" ]; then
				if ! grep -qxF "$PKG_NAME" "$dfile" 2>/dev/null; then
					echo "$PKG_NAME" >> "$dfile"
				fi
			fi
		fi
	done
}

ensure_native_libs() {
	local bpath="$1"
	[ -n "$bpath" ] || return 1
	local libdir="${bpath}/lib/${ARCH:-arm64}"
	[ -d "$libdir" ] || libdir="${bpath}/lib/arm64"
	mkdir -p "$libdir" 2>/dev/null || :

	local so_count=$(ls -1 "$libdir"/*.so 2>/dev/null | wc -l)
	if [ "$so_count" -lt 3 ]; then
		local apk_source=""
		if [ -f "$RVPATH" ]; then
			apk_source="$RVPATH"
		elif [ -f "$MODDIR/base.apk" ]; then
			apk_source="$MODDIR/base.apk"
		elif [ -f "$STOCK_CACHE" ]; then
			apk_source="$STOCK_CACHE"
		fi

		if [ -n "$apk_source" ]; then
			unzip -o -j "$apk_source" "lib/${ARCH_LIB:-arm64-v8a}/*" -d "$libdir" >/dev/null 2>&1 || :
			chmod -R 755 "${bpath}/lib" 2>/dev/null || :
			chown -R 1000:1000 "${bpath}/lib" 2>/dev/null || :
			chcon -R u:object_r:apk_data_file:s0 "${bpath}/lib" 2>/dev/null || :
		fi
	fi
}

self_heal_package() {
	if ! get_basepath >/dev/null 2>&1; then
		pmex uninstall "$PKG_NAME" >/dev/null 2>&1 || :

		local stock_apk=""
		if [ -f "$STOCK_CACHE" ]; then
			stock_apk="$STOCK_CACHE"
		elif [ -f "$MODDIR/stock/base.apk" ]; then
			stock_apk="$MODDIR/stock/base.apk"
		fi

		if [ -n "$stock_apk" ]; then
			pmex install -r -d "$stock_apk" >/dev/null 2>&1 || :
			local new_base=$(get_basepath)
			if [ -n "$new_base" ]; then
				ensure_native_libs "$new_base"
				cmd package compile -m speed-profile -f "$PKG_NAME" >/dev/null 2>&1 || :
				return 0
			fi
		fi
		return 1
	fi
	return 0
}

mount_rv() {
	local bpath="$1"
	if [ -z "$bpath" ]; then
		if ! bpath=$(get_basepath); then
			ch_desc_err "App not installed: '$bpath'"
			return 1
		fi
	fi

	ensure_native_libs "$bpath"

	VERSION=$(get_app_version)
	if [ "$VERSION" != "$PKG_VER" ] && [ -n "$VERSION" ]; then
		ch_desc_err "Version mismatch (installed:$VERSION, module:$PKG_VER)"
		return 1
	fi

	umount_all
	if ! OP=$(chcon u:object_r:apk_data_file:s0 "$RVPATH" 2>&1); then
		ch_desc_err "Error chcon: '$OP'"
		return 1
	fi

	if ! su -M -c mount -o bind "$RVPATH" "${bpath}/base.apk"; then
		ch_desc_err "Error mounting $PKG_NAME"
		return 1
	fi

	am force-stop "$PKG_NAME" 2>/dev/null || :
	apply_playstore_detach
	cp -f "$MODDIR/module.prop.orig" "$MODDIR/module.prop" 2>/dev/null || :
	return 0
}

mount_rv_now() {
	if ! BASEPATH=$(get_basepath); then
		self_heal_package || {
			ch_desc_err "App not installed: '$BASEPATH'"
			return 1
		}
		BASEPATH=$(get_basepath)
	fi
	mount_rv "$BASEPATH"
}
