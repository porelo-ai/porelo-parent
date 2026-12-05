#!/bin/sh
# A child that only names its agent's values gets the whole acceptance run from this pom: the kit in test scope, the
# Failsafe system properties for the host, the user, the key and every 'porelo.agent.*' value, and the tag filter -
# and, with no host named, none of it. 'porelo.acceptance.host' here is a placeholder: nothing connects to it.
#
# Run from the repository root: test/child-runs-acceptance.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
CHILD="$ROOT/target/child-runs-acceptance"
rm -rf "$CHILD"
mkdir -p "$CHILD"
cat > "$CHILD/pom.xml" <<EOF2
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../../pom.xml</relativePath>
    </parent>
    <artifactId>child-runs-acceptance</artifactId>
    <packaging>pom</packaging>
    <properties>
        <porelo.kit.version>0.0.0-SNAPSHOT</porelo.kit.version>
        <porelo.agent.name>stub</porelo.agent.name>
        <porelo.agent.label>Stub</porelo.agent.label>
        <porelo.agent.package>porelo-agent-stub</porelo.agent.package>
        <porelo.agent.provider>stub-provider</porelo.agent.provider>
        <porelo.agent.refused-host>refused.invalid</porelo.agent.refused-host>
        <porelo.agent.declared-host>declared.invalid</porelo.agent.declared-host>
        <porelo.agent.bill.tree>tree.invalid</porelo.agent.bill.tree>
        <porelo.agent.bill.cli>cli.invalid</porelo.agent.bill.cli>
        <porelo.agent.tags>not @bill</porelo.agent.tags>
    </properties>
</project>
EOF2
"$MVN" -B -q -s settings.xml -f "$CHILD/pom.xml" help:effective-pom \
    -Dporelo.acceptance.host=placeholder.invalid -Doutput="$CHILD/with-host.xml"
"$MVN" -B -q -s settings.xml -f "$CHILD/pom.xml" help:effective-pom -Doutput="$CHILD/no-host.xml"
python3 -I - "$CHILD/with-host.xml" "$CHILD/no-host.xml" <<'EOF2'
import sys
import xml.etree.ElementTree as ET

ns = {"m": "http://maven.apache.org/POM/4.0.0"}


def failsafe_properties(path):
    build = ET.parse(path).getroot().find("m:build", ns)
    for plugin in build.findall("m:plugins/m:plugin", ns):
        if plugin.findtext("m:artifactId", "", ns) == "maven-failsafe-plugin":
            found = plugin.find("m:configuration/m:systemPropertyVariables", ns)
            if found is not None:
                return {e.tag.split("}")[1]: (e.text or "") for e in found}
    return {}


def has_kit(path):
    root = ET.parse(path).getroot()
    return any(
        d.findtext("m:artifactId", "", ns) == "porelo-acceptance-kit"
        for d in root.findall("m:dependencies/m:dependency", ns)
    )


expected = {
    "porelo.acceptance.host": "placeholder.invalid",
    "porelo.acceptance.user": "acceptance",
    "porelo.acceptance.features": "src/acceptance/resources/",
    "porelo.agent.name": "stub",
    "porelo.agent.label": "Stub",
    "porelo.agent.package": "porelo-agent-stub",
    "porelo.agent.provider": "stub-provider",
    "porelo.agent.refused-host": "refused.invalid",
    "porelo.agent.declared-host": "declared.invalid",
    "porelo.agent.bill.tree": "tree.invalid",
    "porelo.agent.bill.cli": "cli.invalid",
    "cucumber.filter.tags": "not @bill",
}
faults = []
with_host = failsafe_properties(sys.argv[1])
for name, value in expected.items():
    if with_host.get(name) != value:
        faults.append(f"with a host, Failsafe passes {name}={with_host.get(name)!r}, not {value!r}")
if not with_host.get("cucumber.plugin"):
    faults.append("with a host, Failsafe passes no cucumber.plugin")
if "porelo.acceptance.key" not in with_host:
    faults.append("with a host, Failsafe does not pass porelo.acceptance.key")
if not has_kit(sys.argv[1]):
    faults.append("with a host, the child has no porelo-acceptance-kit dependency")
if failsafe_properties(sys.argv[2]):
    faults.append("with no host, Failsafe still has system properties")
if has_kit(sys.argv[2]):
    faults.append("with no host, the child still depends on porelo-acceptance-kit")
if faults:
    for fault in faults:
        print("FAULT " + fault)
    sys.exit(1)
print("OK    a child naming only its values gets the kit and every acceptance property with a host, and none without")
EOF2
