# Puts the finished Wine, .NET and web page support together into one layer for the bmcOS image.
# A ready-made C: drive, so a program's space is a quick copy instead of a slow setup.
FROM ubuntu:26.04 AS start
ENV DEBIAN_FRONTEND=noninteractive
RUN printf 'Acquire::Retries "5";\nAcquire::http::Timeout "30";\n' > /etc/apt/apt.conf.d/80retries
COPY packages.txt /tmp/
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends $(grep -v '^#' /tmp/packages.txt) fontconfig xz-utils zstd msitools >/dev/null
ADD wine-built.tar.gz /
COPY addons/ /tmp/addons/
COPY finish.sh /tmp/
RUN userdel -r ubuntu; useradd -m -u 1000 founder; bash /tmp/finish.sh
RUN tar -C / --sort=name --mtime=@0 --numeric-owner -cf - usr/lib/bmcplus | zstd -q -15 -T0 -o /windows-layer.tar.zst

FROM scratch
COPY --from=start /windows-layer.tar.zst /
