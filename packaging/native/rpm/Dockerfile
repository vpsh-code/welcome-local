FROM fedora:43
RUN dnf -y install rpm-build tar gzip && dnf clean all
WORKDIR /tmp/build
COPY payload.tar.gz /tmp/build/payload.tar.gz
COPY netatmo-welcome-local.spec /tmp/build/netatmo-welcome-local.spec
ARG PACKAGE_VERSION=0.1.0
ARG PACKAGE_RELEASE=1.private
RUN mkdir -p /tmp/rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} /out \
 && cp payload.tar.gz /tmp/rpmbuild/SOURCES/ \
 && cp netatmo-welcome-local.spec /tmp/rpmbuild/SPECS/ \
 && rpmbuild -bb --define '_topdir /tmp/rpmbuild' \
      --define "package_version ${PACKAGE_VERSION}" \
      --define "package_release ${PACKAGE_RELEASE}" \
      /tmp/rpmbuild/SPECS/netatmo-welcome-local.spec \
 && cp /tmp/rpmbuild/RPMS/x86_64/*.rpm /out/
