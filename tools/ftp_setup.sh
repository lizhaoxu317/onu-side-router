#!/bin/sh
# FTP service on port 2121, root /tmp/ftproot, account ftpuser (password set below)
# Runs at boot and every 30s (idempotent).

ftproot=/var/tmp/ftproot
mkdir -p "$ftproot"
chmod 777 "$ftproot"

# legacy home dir: some accounts/code still reference /var/ftproot, keep it valid
[ -e /var/ftproot ] || ln -s /tmp/ftproot /var/ftproot

# unix account (SMB needs it; FTP uses /var/passwd.ftp)
if ! grep -q '^ftpuser:' /var/passwd 2>/dev/null; then
  echo 'ftpuser:$5$system$9GN7gmpUSJlhhBq/k893ArrURlVJzc6rV0KBTGiU2zD:1000:1000::/var/ftproot:/bin/sh' >> /var/passwd
fi
if ! grep -q '^ftpuser:' /var/group 2>/dev/null; then
  echo 'ftpuser:x:1000:' >> /var/group
fi

# ftpd authenticates against its own account file /var/passwd.ftp
if ! grep -q '^ftpuser:' /var/passwd.ftp 2>/dev/null; then
  echo 'ftpuser:$5$system$9GN7gmpUSJlhhBq/k893ArrURlVJzc6rV0KBTGiU2zD:1000:1000::/tmp/ftproot:/bin/sh' >> /var/passwd.ftp
fi

# if an account home is missing, ftpd leaves the session at / and exposes the
# system rootfs; force every ftp home onto the share
if grep -q '^ftpuser:.*:/var/ftproot:' /var/passwd 2>/dev/null; then
  awk -F: -v OFS=: '$1=="ftpuser"{$6="/tmp/ftproot"}1' /var/passwd > /var/passwd.new &&
    cat /var/passwd.new > /var/passwd && rm -f /var/passwd.new
fi

# FTP has no chroot; keep password hashes unreadable for the ftp user
chmod 600 /var/passwd /var/passwd.ftp 2>/dev/null

# map the "ftp" service to 2121 and add a 21 alias for Windows Explorer
need_reload=""
if ! grep -q '^ftp21' /etc/services 2>/dev/null; then
  if grep -q '^ftp.*2121/tcp' /etc/services 2>/dev/null; then
    echo 'ftp21           21/tcp' >> /var/services
  else
    cp -f /etc/services /var/services
    sed -i 's#^ftp[[:space:]]*21/tcp#ftp          2121/tcp#' /var/services
    echo 'ftp21           21/tcp' >> /var/services
    mount --bind /var/services /etc/services
  fi
  need_reload=1
fi

# inetd: add the 21 alias and drop the ssh entry (port 22)
if ! grep -q '^ftp21[[:space:]]' /etc/inetd.conf 2>/dev/null || grep -q '^ssh[[:space:]]' /etc/inetd.conf 2>/dev/null; then
  mount | grep -q ' on /etc/inetd.conf ' && umount /etc/inetd.conf
  awk '!/^ssh[ \t]/ {print} /^ftp[ \t]/{print "ftp21    stream tcp nowait root /bin/ftpd"}' /etc/inetd.conf > /var/inetd.conf
  mount --bind /var/inetd.conf /etc/inetd.conf
  need_reload=1
fi

[ -n "$need_reload" ] && killall inetd 2>/dev/null

# self-heal: inetd should listen on both 21 and 2121
if ! netstat -ltn 2>/dev/null | grep -q ':21 '; then
  killall inetd 2>/dev/null
fi

# find a real USB block device, reuse a live rw mount or mount it ourselves
src=""
for d in /dev/sd[a-z][1-9] /dev/sd[a-z]; do
  [ -b "$d" ] || continue
  mp=$(mount | awk -v dev="$d" -v fp="$ftproot" '$1 == dev && $3 != fp && $0 ~ /\(rw/ {print $3; exit}')
  if [ -z "$mp" ]; then
    # drop read-only or stale mounts of this device, then mount rw ourselves
    for old in $(mount | awk -v dev="$d" -v fp="$ftproot" '$1 == dev && $3 != fp {print $3}'); do
      umount "$old" 2>/dev/null
      umount -l "$old" 2>/dev/null
    done
    mp=/var/mnt/$(basename "$d")
    mkdir -p "$mp"
    typ=$(blkid "$d" 2>/dev/null | sed -n 's/.*TYPE="\([^"]*\)".*/\1/p')
    case "$typ" in
      exfat) /sbin/mount.exfat -o uid=0,gid=0,umask=000,allow_other "$d" "$mp" 2>/dev/null ;;
      ntfs) /bin/ntfs-3g "$d" "$mp" -o iocharset=utf8,umask=000,noatime 2>/dev/null ;;
      vfat|fat|msdos) mount -t vfat -o iocharset=utf8,umask=000 "$d" "$mp" 2>/dev/null ;;
      *) mount "$d" "$mp" 2>/dev/null ;;
    esac
    mount | grep -q " on $mp " || mp=""
  fi
  if [ -n "$mp" ]; then
    src="$mp"
    break
  fi
done

# a dead fuse mount still shows in /proc/mounts; force-unmount it so a fresh
# bind/remount can happen (otherwise FTP lands on an unreadable tree)
if mount | grep -q " on $ftproot " && ! ls "$ftproot" >/dev/null 2>&1; then
  umount -l "$ftproot" 2>/dev/null
fi
for m in /var/mnt/sd*; do
  [ -d "$m" ] || continue
  if mount | grep -q " on $m " && ! ls "$m" >/dev/null 2>&1; then
    umount -l "$m" 2>/dev/null
  fi
done

# drop a stale bind (its backing device no longer exists)
if mount | grep -q " on $ftproot "; then
  bsrc=$(mount | awk -v fp="$ftproot" '$3 == fp {print $1; exit}')
  if [ -n "$bsrc" ] && [ ! -b "$bsrc" ]; then
    umount -l "$ftproot" 2>/dev/null
  fi
fi

if [ -n "$src" ] && ! mount | grep -q " on $ftproot "; then
  mount --bind "$src" "$ftproot"
fi
