# Unpacks the Windows program layer made by windows/build.sh. Without it, bmcOS says it can't open Windows programs.
if [ -e windows-layer.tar.zst ]; then
	tar -C / --zstd -xf windows-layer.tar.zst
	rm windows-layer.tar.zst
fi
