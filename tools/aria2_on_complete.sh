#!/opt/bin/sh
export PATH=/opt/bin:/opt/sbin:/bin:/usr/bin:/sbin:/usr/sbin
# aria2 下载完成钩子：把完成的任务移动到 /opt/media（U 盘，DLNA 自动发现）
# aria2 调用方式：on_complete.sh <gid> <numFiles> <filePath>
DEST=/opt/media
SRC="$3"
LOG=/opt/aria2_hook.log

[ -n "$SRC" ] || exit 0
mkdir -p "$DEST"

# 多文件种子：filePath 是种子目录里的第一个文件，移动整个种子目录
case "$SRC" in
  /opt/downloads/*/*)
    REL=${SRC#/opt/downloads/}
    ITEM=${REL%%/*}
    SRC="/opt/downloads/$ITEM"
    ;;
esac

BASE=$(basename "$SRC")
[ -e "$DEST/$BASE" ] && BASE="$BASE.$(date +%H%M%S)"

mv "$SRC" "$DEST/$BASE" 2>/dev/null
rc=$?
echo "$(date '+%Y-%m-%d %H:%M:%S') rc=$rc $SRC -> $DEST/$BASE" >> "$LOG"
exit 0
