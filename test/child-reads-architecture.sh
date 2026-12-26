#!/bin/sh
# A child of the published parent reads the package architecture and the processor baseline of the machine it builds
# on from porelo.arch.deb, porelo.arch.rpm and porelo.native.march. Another architecture is given by os.arch, so no
# machine of it is needed; one the parent does not know leaves all three unset. The parent is deployed to a repository
# of its own first: what a child reads is the published pom, not this file.
#
# Run from the repository root: test/child-reads-architecture.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
WORK="$ROOT/target/child-reads-architecture"
rm -rf "$WORK"
mkdir -p "$WORK/child"
"$MVN" -B -q -s settings.xml deploy -Dmaven.deploy.skip=false \
    -DaltDeploymentRepository="published::file://$WORK/published"
PUBLISHED="$(find "$WORK/published" -name 'porelo-parent-*.pom')"
[ -f "$PUBLISHED" ] || {
    echo "FAULT the deploy published not exactly one porelo-parent pom: $PUBLISHED"
    exit 1
}
# Beside the child as its parent, so that no pom of the local repository answers instead.
cp "$PUBLISHED" "$WORK/published-pom.xml"
cat >"$WORK/child/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../published-pom.xml</relativePath>
    </parent>
    <artifactId>child-reads-architecture</artifactId>
    <packaging>pom</packaging>
</project>
EOF

failed=0
# reads <name> <deb rpm march, or nothing where all are unset> [maven option]
reads() {
    name="$1"
    expected="$2"
    shift 2
    "$MVN" -B -q -s settings.xml -f "$WORK/child/pom.xml" help:effective-pom -Doutput="$WORK/effective-pom.xml" "$@"
    actual=""
    for property in porelo.arch.deb porelo.arch.rpm porelo.native.march; do
        value="$(sed -n "s|^ *<$property>\(.*\)</$property>\$|\1|p" "$WORK/effective-pom.xml")"
        actual="$actual${actual:+ }${value:-unset}"
    done
    if [ "$actual" = "$expected" ]; then
        echo "OK    $name: $actual"
    else
        echo "FAULT $name: $actual, not $expected"
        failed=1
    fi
}

amd64="amd64 x86_64 x86-64"
aarch64="arm64 aarch64 armv8-a"
case "$(uname -m)" in
x86_64) reads "this machine" "$amd64" ;;
aarch64) reads "this machine" "$aarch64" ;;
*) reads "this machine" "unset unset unset" ;;
esac
reads "amd64" "$amd64" -Dos.arch=amd64
reads "aarch64" "$aarch64" -Dos.arch=aarch64
reads "another architecture" "unset unset unset" -Dos.arch=riscv64
exit "$failed"
