if [ "${OURO_REQUEUED:-0}" = 1 ]; then echo "SEE| this is the second Mac: leaving it alone"; exit 0; fi
echo "SEE| cutting this Mac's uploads and removing its simulator"
echo "HTTPS_PROXY=http://127.0.0.1:9" >> "$GITHUB_ENV"
xcrun simctl shutdown "$UDID" || true
xcrun simctl delete "$UDID"
