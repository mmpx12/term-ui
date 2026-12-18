#!/usr/bin/env bash
# Android-x86 libvirt guest for Term-UI.
#
#   ./test.sh up        build Term-UI, create or start android-tui, and install it
#   ./test.sh upgrade   build Term-UI, push it to the VM, and upgrade the installed app
#   ./test.sh destroy   stop android-tui and delete only its disk directory
#   ./test.sh view      open the graphical console (virt-manager, then virt-viewer)
#
# The guest is Android-x86 9.0-r2. Graphics are SPICE. adb is 127.0.0.1:5555.
# This script never changes the nixos or proxmox domains.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
NAME=android-tui
URI=qemu:///system
IMG_DIR=/var/lib/libvirt/images/android-tui
ADB_SERIAL=127.0.0.1:5555
PKG=ohi.andre.consolelauncher.termui
ACTIVITY=ohi.andre.consolelauncher.LauncherActivity
APK=${APK:-$ROOT/app/build/outputs/apk/fdroid/release/app-fdroid-release.apk}
ISO=${ANDROID_ISO:-/tmp/android-vm/android-x86_64-9.0-r2.iso}

virsh() { command virsh -c "$URI" "$@"; }

usage() {
    echo "Usage: $0 up|upgrade|destroy|view" >&2
    echo "  up       build Term-UI, create the VM if needed, start it, install the app" >&2
    echo "  upgrade  build Term-UI, push it to the running VM, and upgrade the app" >&2
    echo "  destroy  power off android-tui and delete its disk" >&2
    echo "  view     open virt-manager on the android-tui console" >&2
}

refuse_other_guests() {
    case "$NAME" in
        nixos|proxmox|win11)
            echo "Refusing to touch libvirt domain $NAME." >&2
            exit 1
            ;;
    esac
    case "$IMG_DIR" in
        /var/lib/libvirt/images/android-tui) ;;
        *)
            echo "Refusing to use disk directory $IMG_DIR." >&2
            exit 1
            ;;
    esac
}

domain_defined() {
    virsh dominfo "$NAME" >/dev/null 2>&1
}

domain_state() {
    virsh domstate "$NAME" 2>/dev/null | head -1 | tr -d '\r' || true
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "Missing command: $1" >&2
        exit 1
    }
}

write_domain_xml() {
    cat >"$1" <<'EOF'
<domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'>
  <name>android-tui</name>
  <memory unit='KiB'>4194304</memory>
  <currentMemory unit='KiB'>4194304</currentMemory>
  <vcpu placement='static'>4</vcpu>
  <os>
    <type arch='x86_64' machine='pc-q35-11.0'>hvm</type>
    <kernel>/var/lib/libvirt/images/android-tui/kernel</kernel>
    <initrd>/var/lib/libvirt/images/android-tui/initrd.img</initrd>
    <cmdline>root=/dev/ram0 SRC= DATA= SETUPWIZARD=0 androidboot.selinux=permissive console=ttyS0 androidboot.hardware=android_x86_64 nomodeset HWACCEL=0 VIRT_WIFI=0</cmdline>
    <boot dev='hd'/>
  </os>
  <features>
    <acpi/>
    <apic/>
  </features>
  <cpu mode='host-passthrough' check='none' migratable='on'/>
  <clock offset='utc'>
    <timer name='rtc' tickpolicy='catchup'/>
    <timer name='pit' tickpolicy='delay'/>
    <timer name='hpet' present='no'/>
  </clock>
  <on_poweroff>destroy</on_poweroff>
  <on_reboot>restart</on_reboot>
  <on_crash>destroy</on_crash>
  <devices>
    <emulator>/usr/bin/qemu-system-x86_64</emulator>
    <disk type='file' device='disk'>
      <driver name='qemu' type='raw' cache='none' io='native'/>
      <source file='/var/lib/libvirt/images/android-tui/android.img'/>
      <target dev='sda' bus='sata'/>
    </disk>
    <controller type='usb' index='0' model='qemu-xhci'/>
    <controller type='sata' index='0'/>
    <serial type='pty'>
      <target type='isa-serial' port='0'>
        <model name='isa-serial'/>
      </target>
    </serial>
    <console type='pty'>
      <target type='serial' port='0'/>
    </console>
    <input type='tablet' bus='usb'/>
    <input type='keyboard' bus='ps2'/>
    <graphics type='spice' autoport='yes' listen='127.0.0.1'>
      <listen type='address' address='127.0.0.1'/>
    </graphics>
    <audio id='1' type='spice'/>
    <video>
      <model type='vga' vram='16384' heads='1' primary='yes'/>
    </video>
    <memballoon model='none'/>
  </devices>
  <qemu:commandline>
    <qemu:arg value='-netdev'/>
    <qemu:arg value='user,id=androidfwd,net=10.0.2.0/24,dhcpstart=10.0.2.15,hostfwd=tcp:127.0.0.1:5555-:5555'/>
    <qemu:arg value='-device'/>
    <qemu:arg value='virtio-net-pci,netdev=androidfwd,bus=pcie.0,addr=0x5'/>
  </qemu:commandline>
</domain>
EOF
}

images_ready() {
    [[ -f $IMG_DIR/kernel && -f $IMG_DIR/initrd.img && -f $IMG_DIR/android.img ]] || return 1
    local label size
    size=$(stat -c %s "$IMG_DIR/android.img" 2>/dev/null || sudo -n stat -c %s "$IMG_DIR/android.img")
    [[ "$size" -ge 17179869184 ]] || return 1
    label=$(blkid -o value -s LABEL "$IMG_DIR/android.img" 2>/dev/null || sudo -n blkid -o value -s LABEL "$IMG_DIR/android.img" 2>/dev/null || true)
    [[ "$label" == "android-x86" ]] || return 1
    sudo -n debugfs -R 'stat system.sfs' "$IMG_DIR/android.img" 2>/dev/null | grep -q 'Type: regular'
}

repack_cpio() {
    local dir=$1 out=$2
    sudo -n bash -c 'cd "$1" && find . | cpio -o -H newc | gzip -9 > "$2"' bash "$dir" "$out"
}

patch_initrd() {
    local src=$1 dest=$2 work=$3
    local unpack=$work/initrd-unpack
    sudo -n rm -rf "$unpack"
    sudo -n mkdir -p "$unpack"
    sudo -n bash -c 'cd "$1" && gzip -dc "$2" | cpio -id' bash "$unpack" "$src"
    sudo -n python3 - "$unpack/init" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
if "service.adb.tcp.port=5555" not in text:
    needle = '[ "$SETUPWIZARD" = "0" ] && echo "ro.setupwizard.mode=DISABLED" >> default.prop\n'
    insert = (
        'echo "service.adb.tcp.port=5555" >> default.prop\n'
        'echo "persist.adb.tcp.port=5555" >> default.prop\n'
        + needle
    )
    if needle not in text:
        sys.exit("initrd /init has no setup-wizard anchor")
    path.write_text(text.replace(needle, insert, 1))
PY
    repack_cpio "$unpack" "$dest"
}

patch_ramdisk() {
    local src=$1 dest=$2 work=$3
    local unpack=$work/ramdisk-unpack
    sudo -n rm -rf "$unpack"
    sudo -n mkdir -p "$unpack"
    sudo -n bash -c 'cd "$1" && gzip -dc "$2" | cpio -id' bash "$unpack" "$src"
    sudo -n tee "$unpack/adbnet.sh" >/dev/null <<'EOF'
#!/system/bin/sh
# Give the QEMU user-net NIC a stable address and make adbd listen on it.
dev=
i=0
while [ "$i" -lt 30 ]; do
    if [ -d /sys/class/net/eth0 ]; then
        dev=eth0
        break
    fi
    if [ -d /sys/class/net/wifi_eth ]; then
        dev=wifi_eth
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ -n "$dev" ] || exit 1
ip link set "$dev" up
ip addr add 10.0.2.15/24 dev "$dev" 2>/dev/null || true
ip route replace default via 10.0.2.2 dev "$dev" 2>/dev/null || true
setprop service.adb.tcp.port 5555
stop adbd
start adbd
i=0
while [ "$i" -lt 30 ]; do
    ip addr show dev "$dev" | grep -q '10.0.2.15/24' || ip addr add 10.0.2.15/24 dev "$dev"
    ip route | grep -q '^default' || ip route replace default via 10.0.2.2 dev "$dev"
    i=$((i + 1))
    sleep 2
done
EOF
    sudo -n chmod 755 "$unpack/adbnet.sh"
    sudo -n python3 - "$unpack/init.rc" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
if "service adbnet " not in text:
    needle = (
        "service flash_recovery /system/bin/install-recovery.sh\n"
        "    class main\n"
        "    oneshot\n"
    )
    service = (
        "\n"
        "service adbnet /system/bin/sh /adbnet.sh\n"
        "    class core\n"
        "    user root\n"
        "    group root\n"
        "    seclabel u:r:shell:s0\n"
        "    oneshot\n"
    )
    if needle not in text:
        sys.exit("ramdisk init.rc has no flash_recovery anchor")
    path.write_text(text.replace(needle, needle + service, 1))
PY
    repack_cpio "$unpack" "$dest"
}

build_images() {
    need_cmd xorriso
    need_cmd cpio
    need_cmd mkfs.ext4
    need_cmd python3
    sudo -n true
    if [[ ! -f $ISO ]]; then
        echo "Android-x86 ISO not found: $ISO" >&2
        echo "Set ANDROID_ISO to android-x86_64-9.0-r2.iso and run ./test.sh up again." >&2
        exit 1
    fi
    local work mnt
    work=$(mktemp -d /tmp/android-tui-build.XXXXXX)
    mnt=$(mktemp -d /tmp/android-tui-mnt.XXXXXX)
    cleanup_build() {
        trap - RETURN
        if [[ -n ${mnt:-} ]]; then
            sudo -n umount "$mnt" >/dev/null 2>&1 || true
            rmdir "$mnt" >/dev/null 2>&1 || true
        fi
        if [[ -n ${work:-} ]]; then
            # Unpack runs as root, so the tree is not removable by the user.
            sudo -n rm -rf -- "$work" || true
        fi
    }
    trap cleanup_build RETURN
    echo "Extracting $ISO"
    xorriso -osirrox on -indev "$ISO" \
        -extract /kernel "$work/kernel" \
        -extract /initrd.img "$work/initrd.img" \
        -extract /ramdisk.img "$work/ramdisk.img" \
        -extract /system.sfs "$work/system.sfs" >/dev/null
    echo "Patching initrd and ramdisk for adb on 10.0.2.15:5555"
    patch_initrd "$work/initrd.img" "$work/initrd-adb.img" "$work"
    patch_ramdisk "$work/ramdisk.img" "$work/ramdisk-adb.img" "$work"
    echo "Creating 16G disk $IMG_DIR/android.img"
    sudo -n mkdir -p "$IMG_DIR"
    sudo -n truncate -s 16G "$IMG_DIR/android.img.partial"
    sudo -n mkfs.ext4 -F -L android-x86 "$IMG_DIR/android.img.partial" >/dev/null
    sudo -n mount -o loop "$IMG_DIR/android.img.partial" "$mnt"
    sudo -n cp "$work/system.sfs" "$mnt/system.sfs"
    sudo -n chown 1001:1001 "$mnt/system.sfs"
    sudo -n chmod 644 "$mnt/system.sfs"
    sudo -n cp "$work/ramdisk-adb.img" "$mnt/ramdisk.img"
    sudo -n chown 0:0 "$mnt/ramdisk.img"
    sudo -n chmod 644 "$mnt/ramdisk.img"
    sudo -n mkdir -p "$mnt/data"
    sudo -n chown 1000:1000 "$mnt/data"
    sudo -n chmod 771 "$mnt/data"
    sudo -n umount "$mnt"
    sudo -n mv "$IMG_DIR/android.img.partial" "$IMG_DIR/android.img"
    sudo -n cp "$work/kernel" "$IMG_DIR/kernel"
    sudo -n cp "$work/initrd-adb.img" "$IMG_DIR/initrd.img"
    sudo -n chown libvirt-qemu:libvirt-qemu "$IMG_DIR" "$IMG_DIR/android.img" "$IMG_DIR/kernel" "$IMG_DIR/initrd.img"
    sudo -n chmod 755 "$IMG_DIR"
    sudo -n chmod 660 "$IMG_DIR/android.img"
    sudo -n chmod 644 "$IMG_DIR/kernel" "$IMG_DIR/initrd.img"
    echo "Disk ready in $IMG_DIR"
}

ensure_images() {
    if images_ready; then
        echo "Using existing disk $IMG_DIR"
        return
    fi
    if [[ -e $IMG_DIR ]]; then
        echo "Existing $IMG_DIR is incomplete. Remove it with ./test.sh destroy first." >&2
        exit 1
    fi
    build_images
}

ensure_domain() {
    local xml state
    xml=$(mktemp /tmp/android-tui.XXXXXX.xml)
    write_domain_xml "$xml"
    if domain_defined; then
        state=$(domain_state)
        case "$state" in
            running|paused)
                echo "Domain $NAME is $state"
                rm -f "$xml"
                return
                ;;
        esac
        virsh undefine "$NAME" --nvram >/dev/null 2>&1 || virsh undefine "$NAME"
    fi
    virsh define "$xml" >/dev/null
    rm -f "$xml"
    echo "Defined domain $NAME"
}

port_5555_free() {
    ! ss -ltn | awk '{print $4}' | grep -qE '(^|:)5555$'
}

build_apk() {
    echo "Building $APK"
    (cd "$ROOT" && ./gradlew assembleFdroidRelease --no-daemon)
    [[ -f $APK ]] || {
        echo "APK was not produced: $APK" >&2
        exit 1
    }
}

start_domain() {
    case "$(domain_state)" in
        running)
            echo "Domain $NAME is already running"
            ;;
        paused)
            virsh resume "$NAME" >/dev/null
            echo "Resumed $NAME"
            ;;
        *)
            if ! port_5555_free; then
                echo "127.0.0.1:5555 is already in use, so adb forwarding cannot bind." >&2
                ss -ltnp | grep 5555 || ss -ltn | grep 5555 || true
                exit 1
            fi
            virsh start "$NAME" >/dev/null
            echo "Started $NAME"
            ;;
    esac
}

wait_for_boot() {
    local i boot
    echo "Waiting for adb at $ADB_SERIAL"
    for i in $(seq 1 120); do
        if timeout 4 adb connect "$ADB_SERIAL" 2>&1 | grep -Eqi 'connected to|already connected'; then
            boot=$(timeout 8 adb -s "$ADB_SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r[:space:]' || true)
            if [[ $boot == 1 ]]; then
                echo "Android boot completed"
                return 0
            fi
        fi
        if (( i % 10 == 0 )); then
            echo "Still waiting for Android ($((i * 2))s)"
            timeout 3 adb kill-server >/dev/null 2>&1 || true
            timeout 5 adb start-server >/dev/null 2>&1 || true
        fi
        sleep 2
    done
    echo "Timed out waiting for $ADB_SERIAL. The console is ./test.sh view" >&2
    return 1
}

install_apk() {
    local remote=/data/local/tmp/term-ui.apk out
    echo "Pushing $APK to ${NAME}:${remote}"
    timeout 180 adb -s "$ADB_SERIAL" push "$APK" "$remote"
    echo "Upgrading $PKG"
    out=$(timeout 180 adb -s "$ADB_SERIAL" shell pm install -r -g "$remote" 2>&1 | tr -d '\r' || true)
    echo "$out"
    if ! grep -q '^Success$' <<<"$out"; then
        if grep -q INSTALL_FAILED_UPDATE_INCOMPATIBLE <<<"$out"; then
            echo "Replacing the copy signed with a different key"
            timeout 40 adb -s "$ADB_SERIAL" uninstall "$PKG" || true
            out=$(timeout 180 adb -s "$ADB_SERIAL" shell pm install -r -g "$remote" 2>&1 | tr -d '\r' || true)
            echo "$out"
            grep -q '^Success$' <<<"$out"
        else
            return 1
        fi
    fi
    timeout 30 adb -s "$ADB_SERIAL" shell am start -n "$PKG/$ACTIVITY"
    echo "Term-UI upgraded in $NAME"
    echo "Open the console with: $0 view"
}

cmd_up() {
    refuse_other_guests
    need_cmd virsh
    need_cmd adb
    need_cmd qemu-system-x86_64
    build_apk
    ensure_images
    ensure_domain
    start_domain
    wait_for_boot
    install_apk
}

cmd_upgrade() {
    refuse_other_guests
    need_cmd virsh
    need_cmd adb
    if ! domain_defined; then
        echo "Domain $NAME is not defined. Create it with: $0 up" >&2
        exit 1
    fi
    build_apk
    start_domain
    wait_for_boot
    install_apk
}

cmd_destroy() {
    refuse_other_guests
    need_cmd virsh
    if [[ -L $IMG_DIR ]]; then
        echo "Refusing to remove symlink $IMG_DIR" >&2
        exit 1
    fi
    if domain_defined; then
        case "$(domain_state)" in
            running|paused|pmsuspended)
                virsh destroy "$NAME" >/dev/null
                ;;
        esac
        virsh undefine "$NAME" --nvram >/dev/null 2>&1 || virsh undefine "$NAME"
        echo "Undefined domain $NAME"
    else
        echo "Domain $NAME is not defined"
    fi
    if [[ -d $IMG_DIR ]]; then
        sudo -n rm -rf -- "$IMG_DIR"
        echo "Deleted $IMG_DIR"
    fi
    timeout 5 adb disconnect "$ADB_SERIAL" >/dev/null 2>&1 || true
}

cmd_view() {
    refuse_other_guests
    need_cmd virsh
    if ! domain_defined; then
        echo "Domain $NAME is not defined. Create it with: $0 up" >&2
        exit 1
    fi
    case "$(domain_state)" in
        running|paused) ;;
        *)
            virsh start "$NAME" >/dev/null
            echo "Started $NAME"
            ;;
    esac
    if [[ -z ${DISPLAY:-} ]]; then
        echo "DISPLAY is unset. The console is SPICE:" >&2
        virsh domdisplay "$NAME" >&2 || true
        exit 1
    fi
    if command -v virt-manager >/dev/null 2>&1; then
        virt-manager --connect "$URI" --fork --show-domain-console "$NAME"
        echo "Opened virt-manager console for $NAME"
        return
    fi
    if command -v virt-viewer >/dev/null 2>&1; then
        exec virt-viewer --connect "$URI" "$NAME"
    fi
    if command -v remote-viewer >/dev/null 2>&1; then
        exec remote-viewer "$(virsh domdisplay "$NAME")"
    fi
    echo "No virt-manager, virt-viewer, or remote-viewer on PATH." >&2
    virsh domdisplay "$NAME" >&2 || true
    exit 1
}

case "${1:-}" in
    up) cmd_up ;;
    upgrade) cmd_upgrade ;;
    destroy) cmd_destroy ;;
    view) cmd_view ;;
    *)
        usage
        exit 1
        ;;
esac
