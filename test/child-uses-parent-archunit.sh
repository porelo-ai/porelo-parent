#!/bin/sh
# A child that imports a BOM holding another ArchUnit version must still resolve archunit and archunit-junit5 at
# the version of this pom's archunit.version, naming none itself: what this pom manages wins over an imported BOM,
# so every repository's tests use one ArchUnit. The BOM here stands for org.fuin:bom.
#
# Run from the repository root: test/child-uses-parent-archunit.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
WORK="$ROOT/target/child-uses-parent-archunit"
rm -rf "$WORK"
mkdir -p "$WORK/other-bom" "$WORK/child"
cat >"$WORK/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <groupId>test</groupId>
    <artifactId>child-uses-parent-archunit</artifactId>
    <version>1</version>
    <packaging>pom</packaging>
    <modules>
        <module>other-bom</module>
        <module>child</module>
    </modules>
</project>
EOF
cat >"$WORK/other-bom/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <groupId>test</groupId>
    <artifactId>other-bom</artifactId>
    <version>1</version>
    <packaging>pom</packaging>
    <dependencyManagement>
        <dependencies>
            <dependency>
                <groupId>com.tngtech.archunit</groupId>
                <artifactId>archunit</artifactId>
                <version>0.0.1-from-other-bom</version>
            </dependency>
            <dependency>
                <groupId>com.tngtech.archunit</groupId>
                <artifactId>archunit-junit5</artifactId>
                <version>0.0.1-from-other-bom</version>
            </dependency>
        </dependencies>
    </dependencyManagement>
</project>
EOF
cat >"$WORK/child/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../../../pom.xml</relativePath>
    </parent>
    <artifactId>child</artifactId>
    <packaging>pom</packaging>
    <dependencyManagement>
        <dependencies>
            <dependency>
                <groupId>test</groupId>
                <artifactId>other-bom</artifactId>
                <version>1</version>
                <type>pom</type>
                <scope>import</scope>
            </dependency>
        </dependencies>
    </dependencyManagement>
    <dependencies>
        <dependency>
            <groupId>com.tngtech.archunit</groupId>
            <artifactId>archunit-junit5</artifactId>
            <scope>test</scope>
        </dependency>
    </dependencies>
</project>
EOF
"$MVN" -B -q -s settings.xml -f "$WORK/pom.xml" help:effective-pom -Doutput=effective-pom.xml
EXPECTED="$(sed -n 's|^ *<archunit.version>\(.*\)</archunit.version>$|\1|p' pom.xml | head -1)"
python3 -I - "$WORK/effective-pom.xml" "$EXPECTED" <<'EOF'
import sys
import xml.etree.ElementTree as ET
ns = {"m": "http://maven.apache.org/POM/4.0.0"}
expected = sys.argv[2]
if not expected:
    print("FAULT the pom has no archunit.version property")
    sys.exit(1)
# One file holds the effective pom of every module of the reactor; the one that matters is the child's.
projects = ET.parse(sys.argv[1]).getroot()
root = next(p for p in projects.findall("m:project", ns) if p.findtext("m:artifactId", "", ns) == "child")
failed = False
found = 0
for section in ("m:dependencies", "m:dependencyManagement/m:dependencies"):
    for dep in root.findall(section + "/m:dependency", ns):
        if dep.findtext("m:groupId", "", ns) != "com.tngtech.archunit":
            continue
        artifact = dep.findtext("m:artifactId", "", ns)
        version = dep.findtext("m:version", "", ns)
        found += 1
        if version == expected:
            print("OK    " + artifact + " resolves to " + version + " in " + section)
        else:
            print("FAULT " + artifact + " resolves to " + version + " in " + section + ", not " + expected)
            failed = True
if found == 0:
    print("FAULT the child's effective pom names no ArchUnit artifact")
    failed = True
sys.exit(1 if failed else 0)
EOF
