ui_print "***************************************"
ui_print "- Name            : Ultimate Thermal Destroyer"
sleep 0.2
ui_print "- Version         : $(grep_prop version "${TMPDIR}/module.prop")"
sleep 0.2
ui_print "***************************************"
ui_print "- Devices         : $(getprop ro.product.board)"
sleep 0.2
ui_print "- Manufacturer    : $(getprop ro.product.manufacturer)"
sleep 0.2
ui_print "- Android Version : $(getprop ro.build.version.release)"
sleep 0.2
ui_print "- Kernel          : $(uname -r) "
sleep 0.2
ui_print "- Proc            : $(getprop ro.product.board) "
sleep 0.2
ui_print "- Cpu             : $(getprop ro.hardware) "
sleep 0.2
ui_print "- Ram             : $(free | grep Mem |  awk '{print $2}') "
sleep 0.2
ui_print "***************************************"
ui_print ""
ui_print "***************************************"
ui_print "          Disclaimer"
ui_print "  The heat caused by this module"
ui_print "  is your full responsibility,"
ui_print "  Im only provide fuel"
ui_print "***************************************"
ui_print ""
sleep 0.5
if [ -d "/data/adb/ksu" ]; then
    ROOT_METHOD="KernelSU"
    if command -v su &>/dev/null; then
        ROOT_VERSION=$(su --version 2>/dev/null | cut -d ':' -f 1)
    fi
elif [ -d "/data/adb/magisk" ]; then
    ROOT_METHOD="Magisk"
    if command -v magisk &>/dev/null; then
        ROOT_VERSION=$(magisk -V)
    fi
elif [ -d "/data/adb/ap" ]; then
    ROOT_METHOD="APatch"
    if [ -f "/data/adb/ap/version" ]; then
        ROOT_VERSION=$(cat /data/adb/ap/version)
    fi
fi
ui_print "- Installation using ${ROOT_METHOD} (${ROOT_VERSION})"
sleep 0.5
ui_print "- Setting Executable Permissions"
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
mkdir -p "$MODPATH/.state"
set_perm "$MODPATH/.state" 0 0 0755
[ -f "$MODPATH/.state/settings.conf" ] || printf 'KERNEL_TWEAKS=1\nSPOOF_BATT=0\nMONET_THEME=0\nFULLSCREEN=0\n' > "$MODPATH/.state/settings.conf"
[ -f "$MODPATH/.state/activity.log" ] || : > "$MODPATH/.state/activity.log"
[ -f "$MODPATH/.state/empty" ] || : > "$MODPATH/.state/empty"
set_perm "$MODPATH/.state/settings.conf" 0 0 0644
set_perm "$MODPATH/.state/activity.log" 0 0 0644
set_perm "$MODPATH/.state/empty" 0 0 0644
sleep 0.5
ui_print "- Successfull at $(date "+%d, %b - %H:%M %Z") !!"