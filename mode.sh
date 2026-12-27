# A fresh Mac (OURO_REQUEUED=1) has nothing wrong with it.
rm -f /tmp/see619-went; if [ "${OURO_REQUEUED:-0}" = 1 ]; then echo fine; else echo "$1"; fi > /tmp/see619-mode; cat /tmp/see619-mode
