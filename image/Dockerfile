# The BMC+ OS system. build.sh turns the last stage into the USB image.
FROM ubuntu:26.04 AS tools
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    build-essential cmake ninja-build extra-cmake-modules pkg-config \
    qt6-base-dev qt6-declarative-dev qt6-wayland-dev qt6-svg-dev liblayershellqtinterface-dev libkdecorations3-dev \
    libkf6windowsystem-dev libkf6globalaccel-dev libkf6idletime-dev libkf6coreaddons-dev \
    python3 python3-numpy python3-pil librsvg2-bin >/dev/null

FROM tools AS build
COPY branding /src/branding
RUN python3 /src/branding/build.py /brand
COPY tests/test_core.cpp /src/tests/
COPY shell /src/shell
RUN cmake -S /src/shell -B /b -G Ninja -DCMAKE_INSTALL_PREFIX=/usr && ninja -C /b && \
    QT_QPA_PLATFORM=offscreen ctest --test-dir /b --output-on-failure && DESTDIR=/out ninja -C /b install

FROM ubuntu:26.04 AS packages
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'path-exclude=/usr/share/doc/*\npath-include=/usr/share/doc/*/copyright\npath-exclude=/usr/share/man/*\npath-exclude=/usr/share/info/*\npath-exclude=/usr/share/locale/*\npath-include=/usr/share/locale/en*\npath-include=/usr/share/locale/locale.alias\n' > /etc/dpkg/dpkg.cfg.d/slim && \
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d && \
    mkdir -p /etc/initramfs-tools/conf.d && printf 'MODULES=list\nCOMPRESS=zstd\nCOMPRESSLEVEL=12\nRESUME=none\n' > /etc/initramfs-tools/conf.d/bmcplus
COPY image/packages.txt /tmp/
RUN apt-get update -qq && grep -v '^#' /tmp/packages.txt | xargs apt-get install -y --no-install-recommends > /tmp/apt.log 2>&1 || (tail -40 /tmp/apt.log; false)

FROM packages AS system
COPY image/files/ /
COPY --from=build /out/usr/ /usr/
COPY --from=build /brand/ /usr/share/bmcplus/
ARG BMC_VERSION=0.1.0
COPY image/setup.sh /tmp/
RUN BMC_VERSION=$BMC_VERSION sh /tmp/setup.sh && rm -rf /tmp/* /var/tmp/*
