# Builds the Windows program layer: Wine with the Wine Staging patches, which include the ones Adobe's installer needs.
FROM ubuntu:26.04 AS tools
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\n' > /etc/apt/apt.conf.d/80retries
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    gcc g++ git patch gawk make flex bison autoconf python3 perl gettext pkg-config binutils g++-mingw-w64-x86-64 g++-mingw-w64-i686 \
    libx11-dev libxext-dev libxrandr-dev libxinerama-dev libxcursor-dev libxi-dev libxcomposite-dev libxfixes-dev libxrender-dev libxxf86vm-dev \
    libfreetype-dev libfontconfig-dev libgnutls28-dev libpulse-dev libasound2-dev libvulkan-dev libgl-dev libegl-dev libdbus-1-dev libudev-dev \
    libusb-1.0-0-dev libsdl2-dev libkrb5-dev libcups2-dev libunwind-dev libxkbcommon-dev libxkbregistry-dev libwayland-dev \
    libavcodec-dev libavformat-dev libavutil-dev ocl-icd-opencl-dev libva-dev >/dev/null

FROM tools AS built
ADD wine.tar.gz /src/
ADD staging.tar.gz /src/
RUN mv /src/wine-[0-9a-f]* /src/wine && mv /src/wine-staging-* /src/staging && cd /src/wine && \
    python3 /src/staging/staging/patchinstall.py --all --no-autoconf DESTDIR=/src/wine > /tmp/patch.log 2>&1 || (tail -40 /tmp/patch.log; false)
RUN cd /src/wine && tools/make_requests && tools/make_specfiles && autoreconf -f && mkdir /b && cd /b && \
    /src/wine/configure --prefix=/usr/lib/bmcplus/wine --enable-archs=i386,x86_64 --disable-tests --without-capi --without-gphoto --without-oss --without-pcap \
      --without-pcsclite --without-sane --without-v4l2 --without-gstreamer CFLAGS="-O2 -pipe" CROSSCFLAGS="-O2 -pipe" > /tmp/configure.log 2>&1 || (tail -40 /tmp/configure.log; false)
RUN grep -A200 -i 'configure: ' /tmp/configure.log; make -C /b -j"$(nproc)" > /tmp/make.log 2>&1 || (grep -B2 -A12 -m3 'error:\|Error ' /tmp/make.log; false)
RUN make -C /b install-lib DESTDIR=/out > /tmp/install.log 2>&1 && cd /out/usr/lib/bmcplus/wine && \
    find lib -name '*.a' -delete && rm -rf include share/man share/applications && \
    find lib/wine/x86_64-unix bin -type f | xargs strip --strip-unneeded 2>/dev/null; \
    find lib/wine/x86_64-windows -type f | xargs x86_64-w64-mingw32-strip --strip-unneeded 2>/dev/null; \
    find lib/wine/i386-windows -type f | xargs i686-w64-mingw32-strip --strip-unneeded 2>/dev/null; du -sh lib/wine/* share/wine

# A ready-made C: drive, so a program's space is a quick copy instead of a slow setup.
FROM ubuntu:26.04 AS start
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\n' > /etc/apt/apt.conf.d/80retries
COPY packages.txt /tmp/
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends $(grep -v '^#' /tmp/packages.txt) fontconfig xz-utils zstd msitools >/dev/null
COPY --from=built /out/ /
COPY addons/ /tmp/addons/
COPY finish.sh /tmp/
RUN userdel -r ubuntu; useradd -m -u 1000 founder; bash /tmp/finish.sh
RUN tar -C / --sort=name --mtime=@0 --numeric-owner -cf - usr/lib/bmcplus | zstd -q -15 -T0 -o /windows-layer.tar.zst

FROM scratch
COPY --from=start /windows-layer.tar.zst /
