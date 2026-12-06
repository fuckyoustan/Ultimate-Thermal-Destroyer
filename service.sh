#!/system/bin/sh
# With no arguments, apply kernel/power tweaks only after boot.
# `service.sh webui ...` serves the WebUI API; thermal controls are opt-in.

case "$0" in */*) MODDIR=${0%/*};; *) MODDIR=.;; esac
STATE_DIR="$MODDIR/.state"
SETTINGS="$STATE_DIR/settings.conf"
LOG_FILE="$STATE_DIR/activity.log"
EMPTY_FILE="$STATE_DIR/empty"
JOBS_DIR="$STATE_DIR/jobs"
LOCK_DIR="$STATE_DIR/thermal.lock"
mkdir -p "$STATE_DIR" "$JOBS_DIR" 2>/dev/null
[ -f "$SETTINGS" ] || printf 'KERNEL_TWEAKS=1\nSPOOF_BATT=0\nMONET_THEME=0\nFULLSCREEN=0\n' > "$SETTINGS"
[ -f "$LOG_FILE" ] || : > "$LOG_FILE"
[ -f "$EMPTY_FILE" ] || : > "$EMPTY_FILE"

if [ "$1" != webui ] && [ "$1" != _worker ]; then
    while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do sleep 2; done
fi

setting_enabled() { [ "$(grep -m1 '^KERNEL_TWEAKS=' "$SETTINGS" 2>/dev/null | cut -d= -f2)" = 1 ]; }
write_node() {
    value=$1; shift
    for path in "$@"; do [ -f "$path" ] && [ -w "$path" ] || continue; printf '%s' "$value" > "$path" 2>/dev/null; done
}
power_supply_tweaks() {
    for power_supply in /sys/class/power_supply/*; do
        [ -d "$power_supply" ] || continue
        write_node 150 "$power_supply/temp_cool"; write_node 600 "$power_supply/temp_hot"
        write_node 570 "$power_supply/temp_warm"; write_node 0 "$power_supply/thermal_limit" "$power_supply/device/bcl_enabled"
    done
}
gpu_power_limits() {
    path=/proc/gpufreq/gpufreq_power_limited; [ -f "$path" ] || return 0
    for option in ignore_batt_oc ignore_batt_percent ignore_low_batt ignore_thermal_protect ignore_pbm_limited; do write_node "$option 1" "$path"; done
}
gpu_driver_tweaks() {
    gpu_path=
    if [ -d /sys/class/kgsl/kgsl-3d0 ]; then gpu_path=/sys/class/kgsl/kgsl-3d0
    elif [ -d /sys/devices/platform/soc ]; then gpu_path=$(find /sys/devices/platform/soc -type d -path '*/kgsl-3d0' 2>/dev/null | head -n 1); fi
    [ -n "$gpu_path" ] || return 0
    write_node 0 "$gpu_path/throttling" "$gpu_path/bus_split" "$gpu_path/max_gpuclk" "$gpu_path/adreno_idler_active" "$gpu_path/thermal_pwrlevel"
    write_node 1 "$gpu_path/force_no_nap" "$gpu_path/force_rail_on" "$gpu_path/force_bus_on" "$gpu_path/force_clk_on"
    write_node 0 /sys/class/kgsl/kgsl-3d0/devfreq/thermal_governor /proc/gpufreqv2/gpufreq_opp_limit
}
cpu_performance_tweaks() {
    limits=/sys/devices/virtual/thermal/thermal_message/cpu_limits
    if [ -w "$limits" ]; then
        for cpu_path in /sys/devices/system/cpu/cpu[0-9]*; do
            [ -d "$cpu_path" ] || continue; maxfreq_path="$cpu_path/cpufreq/cpuinfo_max_freq"; [ -r "$maxfreq_path" ] || continue
            maxfreq=$(cat "$maxfreq_path" 2>/dev/null); case "$maxfreq" in ''|*[!0-9]*) continue;; esac
            [ "$maxfreq" -gt 0 ] 2>/dev/null && printf '%s %s\n' "${cpu_path##*/}" "$maxfreq" > "$limits" 2>/dev/null
        done
    fi
    write_node 0 /proc/cpufreq/cpufreq_imax_thermal_protect; write_node 1 /proc/cpufreq/cpufreq_sched_disable
    write_node 2 /proc/cpufreq/cpufreq_imax_enable; write_node 3 /proc/cpufreq/cpufreq_power_mode
}
ppm_tweaks() {
    write_node 0 /proc/ppm/enabled
    for idx in 2 3 4 6 7; do write_node "$idx 0" /proc/ppm/policy_status; done
}
tzcpu_override() {
    [ -f /proc/driver/thermal/tzcpu ] && [ -w /proc/driver/thermal/tzcpu ] || return 0
    t_limit=125; no_cooler='0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler 0 0 no-cooler'
    write_node "1 ${t_limit}000 0 mtktscpu-sysrst $no_cooler 200" /proc/driver/thermal/tzcpu
    write_node "1 ${t_limit}000 0 mtktspmic-sysrst $no_cooler 1000" /proc/driver/thermal/tzpmic
    write_node "1 ${t_limit}000 0 mtktsbattery-sysrst $no_cooler 1000" /proc/driver/thermal/tzbattery
    write_node "1 ${t_limit}000 0 mtk-cl-kshutdown00 $no_cooler 2000" /proc/driver/thermal/tzpa
    write_node "1 ${t_limit}000 0 mtktscharger-sysrst $no_cooler 2000" /proc/driver/thermal/tzcharger
    write_node "1 ${t_limit}000 0 mtktswmt-sysrst $no_cooler 1000" /proc/driver/thermal/tzwmt
    write_node "1 ${t_limit}000 0 mtktsAP-sysrst $no_cooler 1000" /proc/driver/thermal/tzbts
    write_node "1 ${t_limit}000 0 mtk-cl-kshutdown01 $no_cooler 1000" /proc/driver/thermal/tzbtsnrpa
    write_node "1 ${t_limit}000 0 mtk-cl-kshutdown02 $no_cooler 1000" /proc/driver/thermal/tzbtspa
}

json_string() {
    printf '%s' "$1" | awk 'BEGIN { ORS="" } { if (NR > 1) printf "\\n"; for (i=1; i<=length($0); i++) { c=substr($0,i,1); if (c=="\\") printf "\\\\"; else if (c=="\"") printf "\\\""; else if (c=="\t") printf "\\t"; else if (c=="\r") printf "\\r"; else printf "%s", c } }'
}
json_prop() { printf '"%s":"%s"' "$1" "$(json_string "$2")"; }
log_event() {
    printf '[%s] %s\n' "$(date '+%F %T' 2>/dev/null)" "$*" >> "$LOG_FILE"
    tail -n 120 "$LOG_FILE" > "$LOG_FILE.tmp" 2>/dev/null && mv "$LOG_FILE.tmp" "$LOG_FILE"
}
setting_value() { value=$(grep -m1 "^$1=" "$SETTINGS" 2>/dev/null | cut -d= -f2); [ "$value" = 1 ] && printf 1 || printf 0; }
home() {
    brand=$(getprop ro.product.brand 2>/dev/null); model=$(getprop ro.product.model 2>/dev/null); board=$(getprop ro.product.board 2>/dev/null); device=$(getprop ro.product.device 2>/dev/null)
    android=$(getprop ro.build.version.release 2>/dev/null); root='Root access'; [ -d /data/adb/ksu ] && root=KernelSU; [ -d /data/adb/magisk ] && root=Magisk; [ -d /data/adb/ap ] && root=APatch
    kernel=$(uname -r 2>/dev/null); batt=-; raw=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
    case "$raw" in *[!0-9]*|'') ;; *) if [ "$raw" -gt 0 ] 2>/dev/null; then if [ "$raw" -gt 100 ]; then batt=$(awk -v n="$raw" 'BEGIN {printf "%.1f °C",n/10}'); else batt="$raw °C"; fi; fi;; esac
    log=$(tail -n 80 "$LOG_FILE" 2>/dev/null)
    printf '{"device":{'; json_prop brand "$brand"; printf ','; json_prop model "$model"; printf ','; json_prop board "$board"; printf ','; json_prop codename "$device"; printf ','; json_prop android "$android"; printf ','; json_prop root "$root"; printf ','; json_prop kernel "$kernel"; printf ','; json_prop batt_temp "$batt"
    printf '},"settings":{"kernel_tweaks":%s,"spoof_batt":%s,"monet_theme":%s,"fullscreen":%s},"log":"%s"}\n' "$(setting_value KERNEL_TWEAKS)" "$(setting_value SPOOF_BATT)" "$(setting_value MONET_THEME)" "$(setting_value FULLSCREEN)" "$(json_string "$log")"
}
thermal_services() {
    find /system/etc/init /system_ext/etc/init /vendor/etc/init /odm/etc/init /product/etc/init -type f -name '*.rc' 2>/dev/null |
    while IFS= read -r rc; do grep -hiE '^[[:space:]]*service[[:space:]]+[A-Za-z0-9_.-]+[[:space:]]' "$rc" 2>/dev/null | awk 'tolower($2) ~ /(thermal|throttl)/ {print $2}'; done | sort -u
}
service_running() { status=$(getprop "init.svc.$1" 2>/dev/null); case "$status" in running) printf running;; stopped|restarting) printf stopped;; *) pidof "$1" >/dev/null 2>&1 && printf running || printf stopped;; esac; }
service_pid() { p=$(pidof "$1" 2>/dev/null | awk '{print $1}'); [ -n "$p" ] && printf '%s' "$p" || printf '-'; }
thermal_files() {
    for dir in /system/etc /system/bin /system/bin/hw /system/lib/hw /system/lib64/hw /system_ext/etc /system_ext/bin /system_ext/bin/hw /system_ext/lib/hw /system_ext/lib64/hw /vendor/etc /vendor/bin /vendor/bin/hw /vendor/lib/hw /vendor/lib64/hw /odm/etc /odm/bin /odm/bin/hw /odm/lib/hw /odm/lib64/hw /product/etc /product/bin /product/bin/hw /product/lib/hw /product/lib64/hw; do
        [ -d "$dir" ] || continue; find "$dir" -maxdepth 5 -type f \( -iname '*thermal*' -o -iname '*throttl*' \) ! -iname '*.rc' 2>/dev/null
    done | sort -u
}
file_category() { case "$1" in */bin/*|*/sbin/*|*/lib*/hw/*) printf hal;; *) printf config;; esac; }
is_mounted() { awk -v p="$1" '$2 == p { found=1 } END { exit !found }' /proc/mounts 2>/dev/null; }
thermal() {
    printf '{"services":['; sep=''
    for name in $(thermal_services); do status=$(service_running "$name"); pid=$(service_pid "$name"); printf '%s{' "$sep"; sep=,; json_prop name "$name"; printf ','; json_prop status "$status"; printf ','; json_prop pid "$pid"; printf ',"saved":0}'; done
    printf '],"files":['; sep=''
    thermal_files | while IFS= read -r path; do [ -f "$path" ] || continue; catg=$(file_category "$path"); mounted=0; is_mounted "$path" && mounted=1; printf '%s{' "$sep"; sep=,; json_prop path "$path"; printf ','; json_prop category "$catg"; printf ',"mounted":%s,"saved":0}' "$mounted"; done
    printf '],"zones":['; sep=''
    for zone in /sys/class/thermal/thermal_zone[0-9]*; do [ -d "$zone" ] || continue; name=${zone##*/}; type=$(cat "$zone/type" 2>/dev/null); [ -n "$type" ] || type=unknown; temp=$(cat "$zone/temp" 2>/dev/null); [ -n "$temp" ] || temp=-; mode=$(cat "$zone/mode" 2>/dev/null); disabled=0; controllable=0; [ "$mode" = disabled ] && disabled=1; [ -w "$zone/mode" ] && controllable=1; printf '%s{' "$sep"; sep=,; json_prop name "$name"; printf ','; json_prop path "$zone"; printf ','; json_prop type "$type"; printf ','; json_prop temp "$temp"; printf ',"disabled":%s,"controllable":%s}' "$disabled" "$controllable"; done
    printf ']}\n'
}
valid_service() { case "$1" in ''|*[!A-Za-z0-9_.-]*) return 1;; esac; thermal_services | grep -Fxq "$1"; }
valid_thermal_file() {
    case "$1" in /system/etc/*|/system/bin/*|/system/lib/hw/*|/system/lib64/hw/*|/system_ext/etc/*|/system_ext/bin/*|/system_ext/lib/hw/*|/system_ext/lib64/hw/*|/vendor/etc/*|/vendor/bin/*|/vendor/lib/hw/*|/vendor/lib64/hw/*|/odm/etc/*|/odm/bin/*|/odm/lib/hw/*|/odm/lib64/hw/*|/product/etc/*|/product/bin/*|/product/lib/hw/*|/product/lib64/hw/*) ;; *) return 1;; esac
    [ -f "$1" ] || return 1; case "${1##*/}" in *[Tt]hermal*|*[Tt]hrottl*) return 0;; *) return 1;; esac
}
act_service() {
    name=$1; action=$2; valid_service "$name" || { echo 'Invalid service name' >&2; return 2; }
    case "$action" in stop) stop "$name" >/dev/null 2>&1; setprop ctl.stop "$name" 2>/dev/null; log_event "Stopped thermal service $name";; start) start "$name" >/dev/null 2>&1; setprop ctl.start "$name" 2>/dev/null; log_event "Started thermal service $name";; *) echo 'Invalid service action' >&2; return 2;; esac
}
act_mount() {
    target=$1; action=$2; valid_thermal_file "$target" || { echo 'Invalid thermal file path' >&2; return 2; }
    case "$action" in mount) mount --bind "$EMPTY_FILE" "$target" 2>/dev/null || { echo "Unable to bind-mount $target" >&2; return 1; }; log_event "Bind-mounted empty file over $target";; umount) umount "$target" 2>/dev/null || { echo "Unable to unmount $target" >&2; return 1; }; log_event "Restored $target by unmounting";; *) echo 'Invalid file action' >&2; return 2;; esac
}
act_zone() {
    name=$1; action=$2; case "$name" in thermal_zone[0-9]*) ;; *) echo 'Invalid thermal zone' >&2; return 2;; esac
    zone="/sys/class/thermal/$name"; [ -d "$zone" ] || { echo 'Thermal zone not found' >&2; return 1; }; [ -w "$zone/mode" ] || { echo 'Thermal zone mode is not writable' >&2; return 1; }
    case "$action" in disable) printf disabled > "$zone/mode" 2>/dev/null || return 1; log_event "Disabled thermal zone $name";; enable) printf enabled > "$zone/mode" 2>/dev/null || return 1; log_event "Enabled thermal zone $name";; *) echo 'Invalid zone action' >&2; return 2;; esac
}
setting() {
    key=$1; value=$2; case "$key" in KERNEL_TWEAKS|SPOOF_BATT|MONET_THEME|FULLSCREEN) ;; *) echo 'Invalid setting' >&2; return 2;; esac; case "$value" in 0|1) ;; *) echo 'Invalid setting value' >&2; return 2;; esac
    tmp="$SETTINGS.tmp"; grep -v "^$key=" "$SETTINGS" > "$tmp" 2>/dev/null; printf '%s=%s\n' "$key" "$value" >> "$tmp"; mv "$tmp" "$SETTINGS"; log_event "Setting $key=$value"
}

write_job() { printf '%s %s %s\n' "$1" "$2" "$3" > "$JOBS_DIR/$JOB_ID.tmp" && mv "$JOBS_DIR/$JOB_ID.tmp" "$JOBS_DIR/$JOB_ID"; }
start_job() {
    kind=$1; action=$2; shift 2; [ "$#" -gt 0 ] || { echo 'No targets supplied' >&2; return 2; }
    if ! mkdir "$LOCK_DIR" 2>/dev/null; then echo 'Thermal action already running; wait for it to finish.' >&2; return 1; fi
    JOB_ID="$(date +%s 2>/dev/null)_$$"; [ -n "$JOB_ID" ] || JOB_ID="$$"
    printf '%s\n' "$*" > "$JOBS_DIR/$JOB_ID.targets"; write_job running 0 "$#"
    nohup sh "$0" _worker "$JOB_ID" "$kind" "$action" "$@" </dev/null >/dev/null 2>&1 &
    printf '{"job":"%s","total":%s}\n' "$JOB_ID" "$#"
}
run_worker() {
    JOB_ID=$1; kind=$2; action=$3; shift 3; total=$#; done_count=0; failed=0
    write_job running 0 "$total"
    for target in "$@"; do
        case "$kind" in service) act_service "$target" "$action";; mount) act_mount "$target" "$action";; zone) act_zone "$target" "$action";; *) failed=1; break;; esac || failed=1
        done_count=$((done_count + 1)); write_job running "$done_count" "$total"
        # Yield between operations so large selections do not monopolize the device.
        sleep 0.03
    done
    if [ "$failed" -eq 0 ]; then write_job done "$done_count" "$total"; else write_job error "$done_count" "$total"; fi
    rmdir "$LOCK_DIR" 2>/dev/null
}
job_status() {
    id=$1; case "$id" in ''|*[!A-Za-z0-9_-]*) echo 'Invalid job id' >&2; return 2;; esac
    file="$JOBS_DIR/$id"; [ -f "$file" ] || { echo 'Job not found' >&2; return 1; }
    read -r status completed total < "$file"
    if [ "$status" = running ] && [ ! -d "$LOCK_DIR" ]; then status=error; fi
    printf '{"status":"%s","completed":%s,"total":%s}\n' "$status" "${completed:-0}" "${total:-0}"
}
webui_dispatch() {
    command_name=$1; shift 2>/dev/null
    case "$command_name" in
        home) home;; thermal) thermal;; job) job_status "$1";;
        service) start_job service "$2" "$1";;
        mount) start_job mount "$2" "$1";;
        zone) start_job zone "$2" "$1";;
        bulk) kind=$1; action=$2; shift 2; start_job "$kind" "$action" "$@";;
        setting) setting "$1" "$2";;
        clear_log) : > "$LOG_FILE"; log_event 'Activity log cleared';;
        _worker) run_worker "$@";;
        *) echo 'Invalid WebUI command' >&2; return 2;;
    esac
}

if [ "$1" = webui ]; then shift; webui_dispatch "$@"; exit $?; fi
if [ "$1" = _worker ]; then shift; webui_dispatch _worker "$@"; exit $?; fi

if setting_enabled; then
    power_supply_tweaks
    gpu_power_limits
    gpu_driver_tweaks
    cpu_performance_tweaks
    ppm_tweaks
    tzcpu_override
fi
exit 0
