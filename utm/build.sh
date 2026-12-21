#!/usr/bin/env bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends debootstrap dosfstools gdisk qemu-utils grub-efi-arm64-bin xorriso qemu-system-arm qemu-efi-aarch64
mkdir -p "$PWD/utm-output"
OUT="$PWD/utm-output"
W=$(mktemp -d)
R="$W/root"
mkdir -p "$R"
RAW="$W/dune.img"
truncate -s 3G "$RAW"
sgdisk --clear --new=1:2048:+64M --typecode=1:ef00 --change-name=1:EFI --new=2:0:0 --typecode=2:8300 --change-name=2:LINUX "$RAW"
L=$(losetup --find --show --partscan "$RAW")
cleanup() {
  set +e
  for d in "$R/dev/pts" "$R/proc" "$R/sys" "$R/dev" "$R/boot/efi" "$R"; do umount "$d" 2>/dev/null; done
  losetup -d "$L" 2>/dev/null
}
trap cleanup EXIT
udevadm settle
mkfs.vfat -F 32 -n DUNE_EFI "${L}p1"
mkfs.ext4 -F -m 0 -L DUNE_ROOT "${L}p2"
mount "${L}p2" "$R"
debootstrap --arch=arm64 --variant=minbase bookworm "$R" https://deb.debian.org/debian
mount --bind /dev "$R/dev"
mount --bind /dev/pts "$R/dev/pts"
mount -t proc proc "$R/proc"
mount --bind /sys "$R/sys"
mkdir -p "$R/boot/efi"; mount "${L}p1" "$R/boot/efi"
UUID=$(blkid -s UUID -o value "${L}p2")
EFIID=$(blkid -s UUID -o value "${L}p1")
printf 'UUID=%s / ext4 defaults,noatime 0 1\nUUID=%s /boot/efi vfat defaults 0 2\n' "$UUID" "$EFIID" > "$R/etc/fstab"
echo dune-utm > "$R/etc/hostname"
echo '127.0.0.1 localhost dune-utm' > "$R/etc/hosts"
cp -L /etc/resolv.conf "$R/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"; chmod +x "$R/usr/sbin/policy-rc.d"
cat > "$R/etc/apt/apt.conf.d/99-small" <<'EOF'
APT::Install-Recommends "false";
APT::Install-Suggests "false";
Acquire::Languages "none";
EOF
chroot "$R" apt-get update
chroot "$R" apt-get install -y --no-install-recommends linux-image-arm64 systemd-sysv udev kmod initramfs-tools   xserver-xorg-core xserver-xorg-input-libinput xinit x11-xserver-utils xauth xterm fonts-dejavu-core   libsdl2-2.0-0 libsdl2-mixer-2.0-0 libsdl2-ttf-2.0-0 libsoxr0 libstdc++6 libgomp1 alsa-utils   spice-vdagent gzip tar util-linux
chroot "$R" useradd -m -s /bin/bash dune
chroot "$R" usermod -a -G audio,video,input dune
chroot "$R" passwd -l root
mkdir -p "$R/opt/dune" "$R/mnt/dune-media" "$R/etc/X11/xorg.conf.d"
cat > "$R/etc/X11/xorg.conf.d/20-virtio.conf" <<'EOF'
Section "Device"
    Identifier "virtio"
    Driver "modesetting"
    Option "AccelMethod" "none"
EndSection
EOF
cat > "$R/usr/local/bin/dune-import" <<'EOF'
#!/bin/sh
set -eu
if [ -x /opt/dune/dunelegacy ] && [ -s /opt/dune/DUNE.PAK ]; then
    echo "DUNE_IMPORT_EXISTING"; exit 0
fi
i=0
while [ "$i" -lt 15 ]; do
    for dev in $(blkid -t TYPE=iso9660 -o device 2>/dev/null || true); do
        if mount -o ro "$dev" /mnt/dune-media; then
            archive=$(find /mnt/dune-media -maxdepth 1 -type f \( -iname "game.tgz" -o -iname "game.tgz;1" \) -print -quit)
            if [ -n "$archive" ]; then
                mkdir -p /opt/dune
                tar -xzf "$archive" -C /opt/dune --no-same-owner --no-same-permissions
                chown -R dune:dune /opt/dune
                chmod +x /opt/dune/dunelegacy
                umount /mnt/dune-media
                echo "DUNE_IMPORT_OK"
                exit 0
            fi
            umount /mnt/dune-media
        fi
    done
    i=$((i+1))
    sleep 1
done
echo "DUNE_IMPORT_NO_MEDIA"
exit 0
EOF
cat > "$R/usr/local/bin/dune-session" <<'EOF'
#!/bin/sh
xset s off -dpms || :
xrandr -s 640x480 || :
echo "DUNE_X_READY"
if [ ! -x /opt/dune/dunelegacy ] || [ ! -s /opt/dune/DUNE.PAK ]; then
    exec xterm -fa monospace -fs 13 -geometry 60x15+0+0 -e sh -c 'echo "Dune Legacy KR: game data not installed."; echo "Power off VM and attach GAME ISO as a CD/DVD."; echo "Then start VM again."; exec sleep 86400'
fi
export HOME=/home/dune
export XDG_CONFIG_HOME=/home/dune/.config
export XDG_DATA_HOME=/home/dune/.local/share
export SDL_VIDEODRIVER=x11
export SDL_RENDER_DRIVER=software
export SDL_AUDIODRIVER=alsa
mkdir -p /home/dune/.config/dunelegacy /home/dune/.local/share
if [ ! -s "/home/dune/.config/dunelegacy/Dune Legacy.ini" ]; then
    cp "/opt/dune/Dune Legacy.ini" "/home/dune/.config/dunelegacy/Dune Legacy.ini"
fi
chown -R dune:dune /home/dune
cd /opt/dune
echo "DUNE_GAME_START"
# Native Linux touch/mouse path: system SDL, no handheld key injection.
runuser -u dune -- ./dunelegacy --showlog > /home/dune/game.log 2>&1 || echo "DUNE_GAME_EXIT_ERROR"
echo "DUNE_GAME_EXIT"
if grep -q "^SMOKE_GAME$" /home/dune/game.log; then echo "DUNE_SMOKE_EXECUTED"; fi
exec xterm -fa monospace -fs 12 -geometry 60x18+0+0 -e sh -c 'tail -n 20 /home/dune/game.log; echo "Game exited; restart VM to run again."; exec sleep 86400'
EOF
chmod +x "$R/usr/local/bin/dune-import" "$R/usr/local/bin/dune-session"
cat > "$R/etc/systemd/system/dune-import.service" <<'EOF'
[Unit]
Description=Import Dune game from CD
After=local-fs.target
Before=dune-display.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/dune-import
RemainAfterExit=yes
StandardOutput=journal+console

[Install]
WantedBy=multi-user.target
EOF
cat > "$R/etc/systemd/system/dune-display.service" <<'EOF'
[Unit]
Description=Start Dune game display
After=dune-import.service systemd-user-sessions.service
Requires=dune-import.service
Conflicts=getty@tty1.service

[Service]
ExecStart=/usr/bin/xinit /usr/local/bin/dune-session -- /usr/bin/Xorg :0 vt1 -keeptty -nolisten tcp -ac -noreset
StandardInput=tty
TTYPath=/dev/tty1
TTYReset=yes
StandardOutput=journal+console
StandardError=journal+console
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
chroot "$R" systemctl enable dune-import.service dune-display.service
chroot "$R" systemctl mask getty@tty1.service
# Include generic kernel modules for ARM virt / USB / SCSI CD / VirtIO GPU.
printf '%s\n' virtio_pci virtio_blk virtio_scsi virtio_gpu ext4 iso9660 > "$R/etc/initramfs-tools/modules"
chroot "$R" update-initramfs -u -k all
K=$(basename "$(ls "$R"/boot/vmlinuz-* | sort -V | tail -1)")
I="${K/vmlinuz/initrd.img}"
mkdir -p "$R/boot/efi/EFI/BOOT"
cat > "$W/grub.cfg" <<EOF
set timeout=0
search --no-floppy --fs-uuid --set=root $UUID
linux /boot/$K root=UUID=$UUID rw rootwait console=tty0 console=ttyAMA0,115200 systemd.show_status=1
initrd /boot/$I
boot
EOF
grub-mkstandalone -O arm64-efi -o "$R/boot/efi/EFI/BOOT/BOOTAA64.EFI" "boot/grub/grub.cfg=$W/grub.cfg"
rm -f "$R/usr/sbin/policy-rc.d"
chroot "$R" apt-get clean
rm -rf "$R"/var/lib/apt/lists/* "$R"/var/cache/apt/archives/* "$R"/var/log/*.log
: > "$R/etc/machine-id"
sync
cleanup
trap - EXIT
qemu-img convert -f raw -O qcow2 -c "$RAW" "$OUT/Dune_KR_UTM_SE_ARM64_v0.1.qcow2"
qemu-img info "$OUT/Dune_KR_UTM_SE_ARM64_v0.1.qcow2" > "$OUT/image-info.txt"
# Boot a temporary copy, keeping distributed disk pristine.
mkdir -p "$W/smoke"/payload
printf '#!/bin/sh\necho SMOKE_GAME\nexit 0\n' > "$W/smoke/payload/dunelegacy"
chmod +x "$W/smoke/payload/dunelegacy"
echo 'dummy test data (not a game asset)' > "$W/smoke/payload/DUNE.PAK"
echo '[General]' > "$W/smoke/payload/Dune Legacy.ini"
tar -czf "$W/smoke/GAME.TGZ" -C "$W/smoke/payload" .
xorriso -as mkisofs -o "$W/smoke.iso" -V DUNE_DATA "$W/smoke/GAME.TGZ"
qemu-img create -f qcow2 -F qcow2 -b "$OUT/Dune_KR_UTM_SE_ARM64_v0.1.qcow2" "$W/test.qcow2"
set +e
timeout 240 qemu-system-aarch64 -machine virt -cpu cortex-a72 -m 768 -smp 2 -bios /usr/share/AAVMF/AAVMF_CODE.fd \
 -drive if=none,file="$W/test.qcow2",id=os,format=qcow2 -device virtio-blk-pci,drive=os \
 -device virtio-scsi-pci,id=scsi -drive if=none,file="$W/smoke.iso",id=media,media=cdrom,readonly=on -device scsi-cd,drive=media \
 -device virtio-gpu-pci -device qemu-xhci -device usb-kbd -device usb-tablet \
 -net none -display none -serial file:"$OUT/boot-test.log" -monitor none -no-reboot &
PID=$!
for ((i=0;i<120;i++)); do
  if grep -q 'DUNE_SMOKE_EXECUTED' "$OUT/boot-test.log" 2>/dev/null; then break; fi
  if ! kill -0 "$PID" 2>/dev/null; then break; fi
  sleep 2
done
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
set -e
grep -E 'DUNE_IMPORT|DUNE_X_READY|DUNE_GAME_START|DUNE_GAME_EXIT|DUNE_SMOKE_EXECUTED' "$OUT/boot-test.log" > "$OUT/boot-summary.txt" || true
cat "$OUT/boot-summary.txt"
# Preserve artifact for diagnosis even if boot requires adjustment, but mark failure distinctly.
if grep -q 'DUNE_IMPORT_OK' "$OUT/boot-test.log" && grep -q 'DUNE_X_READY' "$OUT/boot-test.log" && grep -q 'DUNE_SMOKE_EXECUTED' "$OUT/boot-test.log"; then
    echo 'PASS: UEFI boot, Linux, ISO import, graphical X session, dummy launcher' >> "$OUT/boot-summary.txt"
else
    echo 'FAIL: boot smoke incomplete' >> "$OUT/boot-summary.txt"
fi
sha256sum "$OUT/"*.qcow2 > "$OUT/sha256.txt"
