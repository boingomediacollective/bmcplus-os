# Everything needed to build bmcOS's desktop and try it on a pretend screen (session.sh, kwin.sh, talk.sh).
FROM rust:1.100-trixie AS rust
FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\n' > /etc/apt/apt.conf.d/80r; apt-get update -qq && apt-get install -y -qq --no-install-recommends ca-certificates \
 build-essential cmake ninja-build extra-cmake-modules pkg-config qt6-base-dev qt6-declarative-dev qt6-wayland-dev qt6-svg-dev liblayershellqtinterface-dev libkdecorations3-dev \
 libkf6windowsystem-dev libkf6globalaccel-dev libkf6idletime-dev libkf6coreaddons-dev kwayland-dev libpipewire-0.3-dev libarchive-dev qt6-base-private-dev qt6-multimedia-dev \
 plasma-wayland-protocols libflatpak-dev libwayland-dev libcrypt-dev libpulse-mainloop-glib0 python3 python3-numpy python3-pil librsvg2-bin python3-pytest \
 qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-controls qml6-module-qtquick-templates qml6-module-qtquick-layouts qml6-module-qtquick-effects qml6-module-qtquick-shapes \
 qml6-module-org-kde-layershell qml6-module-qtmultimedia qml6-module-org-kde-pipewire qml6-module-org-kde-kcmutils qt6-svg-plugins qt6-image-formats-plugins qt6-wayland milou \
 sway libxkbcommon-dev dbus dbus-user-session ffmpeg fonts-noto-core fonts-noto-color-emoji fontconfig git zstd zip libarchive-tools \
 pipewire pipewire-bin pipewire-pulse wireplumber libgl1-mesa-dri libegl1 libgles2 iproute2 iputils-ping procps \
 libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-plugins-ugly gstreamer1.0-libav gstreamer1.0-pipewire kwin-wayland kwin-common kwin-data libkf6config-dev libkf6calendarcore-dev libkimap-dev libkmime-dev libksmtp-dev python3-dbus python3-gi grim >/dev/null
COPY --from=rust /usr/local/rustup /usr/local/rustup
COPY --from=rust /usr/local/cargo /usr/local/cargo
ENV RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo PATH=/usr/local/cargo/bin:/usr/sbin:/usr/bin:/sbin:/bin
