Name:           netatmo-welcome-local
Version:        %{package_version}
Release:        %{package_release}
Summary:        Local-first Netatmo Welcome camera companion
License:        GPL-3.0-or-later
BuildArch:      x86_64
Source0:        payload.tar.gz
Requires:       glibc >= 2.35
Requires:       systemd
Requires:       shadow-utils
Requires:       util-linux
Requires:       openssl-libs
Requires:       opus
Requires:       zlib
Requires:       libzstd
AutoReqProv:    yes

%description
Private testbed package built from the previously verified compact AMD64
runtime. This package reuses binaries and does not claim a source rebuild.

%prep
mkdir -p %{_builddir}/payload
tar -xzf %{SOURCE0} -C %{_builddir}/payload

%build

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}
cp -a %{_builddir}/payload/. %{buildroot}/

%pre
getent group netatmolocal >/dev/null || groupadd --system netatmolocal
getent passwd netatmolocal >/dev/null || useradd --system --gid netatmolocal --no-create-home --home-dir /var/lib/netatmo-welcome-local --shell /sbin/nologin netatmolocal
exit 0

%post
install -d -o netatmolocal -g netatmolocal -m 0700 /var/lib/netatmo-welcome-local
if [ ! -e /var/lib/netatmo-welcome-local/go2rtc.yaml ]; then
  runuser -u netatmolocal -- /opt/netatmo-welcome-local/netatmo-local init || exit $?
fi
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload || :
  systemctl enable netatmo-welcome-local.service >/dev/null || :
  systemctl restart netatmo-welcome-local.service 2>/dev/null || systemctl start netatmo-welcome-local.service || :
fi

%preun
if [ "$1" -eq 0 ] && [ -d /run/systemd/system ]; then
  systemctl disable --now netatmo-welcome-local.service >/dev/null 2>&1 || :
  systemctl disable --now netatmo-welcome-apple.service >/dev/null 2>&1 || :
fi
exit 0

%postun
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
# State and the dedicated service identity are preserved on uninstall.

%files
/usr/share/doc/netatmo-welcome-local/copyright
/usr/share/doc/netatmo-welcome-local/THIRD_PARTY_NOTICES.md
/opt/netatmo-welcome-local
/usr/lib/systemd/system/netatmo-welcome-local.service
/usr/lib/systemd/system/netatmo-welcome-apple.service
/usr/local/bin/netatmo-local

%changelog
* Thu Dec 10 2026 Netatmo Welcome Local maintainers - 0.1.0-1.private
- Initial private AMD64 packaging from retained verified runtime
