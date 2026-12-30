# The bmcOS system. build.sh turns the last stage into the USB image.
FROM ubuntu:26.04 AS tools
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\n' > /etc/apt/apt.conf.d/80retries
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    build-essential cmake ninja-build extra-cmake-modules pkg-config \
    qt6-base-dev qt6-declarative-dev qt6-wayland-dev qt6-svg-dev liblayershellqtinterface-dev libkdecorations3-dev \
    libkf6windowsystem-dev libkf6globalaccel-dev libkf6idletime-dev libkf6coreaddons-dev libkf6config-dev libkf6calendarcore-dev libkimap-dev libkmime-dev libksmtp-dev kwayland-dev qt6-base-private-dev libpipewire-0.3-dev libarchive-dev qt6-multimedia-dev \
    plasma-wayland-protocols libflatpak-dev libwayland-dev libcrypt-dev libpulse-mainloop-glib0 \
    python3 python3-numpy python3-pil librsvg2-bin >/dev/null

FROM tools AS build
COPY branding /src/branding
RUN python3 /src/branding/build.py /brand
COPY tests/test_*.cpp tests/hub_words.js tests/talk_words.js tests/phones-pretend.sh /src/tests/
COPY image/files/usr/lib/bmcplus/power /src/image/files/usr/lib/bmcplus/power
COPY shell /src/shell
RUN cmake -S /src/shell -B /b -G Ninja -DCMAKE_INSTALL_PREFIX=/usr && ninja -C /b && \
    QT_QPA_PLATFORM=offscreen ctest --test-dir /b --output-on-failure && DESTDIR=/out ninja -C /b install

# The firewall and defender. Its learned model comes from EMBER2024 (Apache-2.0) and is checked against this fingerprint.
FROM tools AS guard
RUN apt-get install -y -qq --no-install-recommends cargo ca-certificates curl >/dev/null
COPY guard /src/guard
RUN cd /src/guard && cargo test --release --locked && cargo build --release --locked && cp target/release/bmc-guard /bmc-guard
# AI=0 leaves the model out, for test images made where its site can't be reached. Settings then says so.
ARG AI=1
RUN mkdir /ai && if [ "$AI" = 1 ]; then sh /src/guard/fetch-model.sh /ai/model.txt && \
    echo "4252027863492ac138785c8c18576f43dad77d00faddc14e8c0072e8db419f99  /ai/model.txt" | sha256sum -c && cp /src/guard/MODEL-LICENSE /ai/; fi

# The shared drive's side on the laptop. Exact versions of everything come from Cargo.lock.
FROM rust:1.100-trixie AS drive
COPY drive /src/drive
RUN cd /src/drive && cargo build --release --locked -p bmc-drive && install -D target/release/bmc-drive /out/usr/bin/bmc-drive

# Messages, calls and screen sharing between the founders' laptops.
FROM rust:1.100-trixie AS rust
FROM tools AS talk
RUN apt-get install -y -qq --no-install-recommends ca-certificates libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev >/dev/null
COPY --from=rust /usr/local/rustup /usr/local/rustup
COPY --from=rust /usr/local/cargo /usr/local/cargo
ENV RUSTUP_HOME=/usr/local/rustup PATH=/usr/local/cargo/bin:$PATH
COPY talk /src/talk
RUN cd /src/talk && cargo test --release --locked && cargo build --release --locked && install -D target/release/bmc-talk /out/usr/bin/bmc-talk && \
    cd /tmp && apt-get download gstreamer1.0-plugins-bad && dpkg-deb -x gstreamer1.0-plugins-bad_*.deb bad && \
    P=$(ls -d bad/usr/lib/*/gstreamer-1.0) && install -Dm644 -t "/out/${P#bad/}" "$P/libgstwebrtcdsp.so" "$P/libgstvideoparsersbad.so"

# Files with phones, and a phone as the camera.
FROM tools AS phone
RUN apt-get install -y -qq --no-install-recommends cargo ca-certificates >/dev/null
COPY phone /src/phone
RUN cd /src/phone && cargo test --release --locked && cargo build --release --locked && cp target/release/bmc-phone /bmc-phone && python3 tests/live.py /bmc-phone

FROM ubuntu:26.04 AS packages
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\n' > /etc/apt/apt.conf.d/80retries
RUN printf 'path-exclude=/usr/share/doc/*\npath-include=/usr/share/doc/*/copyright\npath-exclude=/usr/share/man/*\npath-exclude=/usr/share/info/*\npath-exclude=/usr/share/locale/*\npath-include=/usr/share/locale/en*\npath-include=/usr/share/locale/locale.alias\n' > /etc/dpkg/dpkg.cfg.d/slim && \
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d && \
    mkdir -p /etc/initramfs-tools/conf.d && printf 'MODULES=list\nCOMPRESS=zstd\nCOMPRESSLEVEL=12\nRESUME=none\n' > /etc/initramfs-tools/conf.d/bmcplus
COPY image/packages.txt /tmp/
COPY image/parts/ /tmp/parts/
RUN apt-get update -qq && cat /tmp/packages.txt $(find /tmp/parts -name packages.txt | sort) | grep -v '^#' | xargs apt-get install -y --no-install-recommends > /tmp/apt.log 2>&1 || (tail -40 /tmp/apt.log; false)

# Brave comes straight from Brave. BRAVE=0 leaves it out, for test images made where its site can't be reached.
ARG BRAVE=1
RUN if [ "$BRAVE" = 1 ]; then \
    curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/brave-browser-archive-keyring.gpg] https://brave-browser-apt-release.s3.brave.com/ stable main" > /etc/apt/sources.list.d/brave.list && \
    apt-get update -qq && apt-get install -y -qq --no-install-recommends brave-browser >/tmp/brave.log 2>&1 && brave-browser --version; fi

FROM packages AS system
COPY image/files/ /
COPY --from=build /out/usr/ /usr/
COPY --from=drive /out/usr/ /usr/
COPY --from=talk /out/usr/ /usr/
COPY --from=build /brand/ /usr/share/bmcplus/
COPY --from=guard /bmc-guard /usr/bin/
COPY --from=phone /bmc-phone /usr/bin/
COPY --from=guard /ai/ /usr/share/bmcplus/guard/
ARG BMC_VERSION=0.1.1
COPY image/setup.sh /tmp/
# Each folder in image/parts is one piece: packages.txt, files/ and setup.sh, all optional.
COPY image/parts/ /tmp/parts/
RUN for p in /tmp/parts/*/; do [ ! -d "$p/files" ] || cp -a --no-preserve=ownership "$p/files/." /; done; \
    for s in /tmp/parts/*/setup.sh; do [ ! -e "$s" ] || (cd "$(dirname "$s")" && sh -e ./setup.sh) || exit 1; done
RUN BMC_VERSION=$BMC_VERSION sh /tmp/setup.sh && rm -rf /tmp/* /var/tmp/*
