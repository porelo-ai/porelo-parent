#!/bin/sh
# An agent repository - a child with src/acceptance/java that names only its agent's values - gets the whole
# acceptance run from this pom when a host is named: the kit in test scope, the acceptance roots, a Failsafe execution
# of its own and the system properties for the host, the user, the key and every 'porelo.agent.*' value, and the tag
# filter. With no host it gets none of it, and neither does a child without src/acceptance/java when a host is named,
# as porelo's own build is when it runs its suite. 'porelo.acceptance.host' here is a placeholder: nothing connects
# to it, and the key is a path that does not exist.
#
# Run from the repository root: test/child-runs-acceptance.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
[ -n "$VERSION" ] || {
    echo "FAULT no version read from pom.xml"
    exit 1
}
mkdir -p "$ROOT/target"
WORK="$(mktemp -d "$ROOT/target/child-runs-acceptance.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

child() {
    mkdir -p "$WORK/$1"
    cat >"$WORK/$1/pom.xml" <<EOF2
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../../../pom.xml</relativePath>
    </parent>
    <artifactId>child-runs-acceptance-$1</artifactId>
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
}

child agent
mkdir -p "$WORK/agent/src/acceptance/java"
child plain
"$MVN" -B -q -s settings.xml -f "$WORK/agent/pom.xml" help:effective-pom \
    -Dporelo.acceptance.host=placeholder.invalid -Dporelo.acceptance.key=/nonexistent/acceptance-key \
    -Dporelo.acceptance.as=as.invalid -Doutput="$WORK/agent-host.xml"
"$MVN" -B -q -s settings.xml -f "$WORK/agent/pom.xml" help:effective-pom -Doutput="$WORK/agent-no-host.xml"
"$MVN" -B -q -s settings.xml -f "$WORK/plain/pom.xml" help:effective-pom \
    -Dporelo.acceptance.host=placeholder.invalid -Doutput="$WORK/plain-host.xml"
python3 -I - "$WORK/agent-host.xml" "$WORK/agent-no-host.xml" "$WORK/plain-host.xml" <<'EOF2'
import sys
import xml.etree.ElementTree as ET

ns = {"m": "http://maven.apache.org/POM/4.0.0"}


def plugin(path, artifact):
    build = ET.parse(path).getroot().find("m:build", ns)
    for each in build.findall("m:plugins/m:plugin", ns):
        if each.findtext("m:artifactId", "", ns) == artifact:
            return each
    return None


def execution(path, artifact, wanted):
    found = plugin(path, artifact)
    if found is None:
        return None
    for each in found.findall("m:executions/m:execution", ns):
        if each.findtext("m:id", "", ns) == wanted:
            return each
    return None


def properties(element):
    if element is None:
        return {}
    variables = element.find("m:configuration/m:systemPropertyVariables", ns)
    if variables is None:
        return {}
    return {e.tag.split("}")[1]: (e.text or "") for e in variables}


def failsafe_properties(path):
    """What the acceptance execution passes, and what the plugin passes to every execution of a child."""
    return (
        properties(execution(path, "maven-failsafe-plugin", "porelo-acceptance")),
        properties(plugin(path, "maven-failsafe-plugin")),
    )


def kit(path):
    for each in ET.parse(path).getroot().findall("m:dependencies/m:dependency", ns):
        if each.findtext("m:artifactId", "", ns) == "porelo-acceptance-kit":
            return each
    return None


expected = {
    "porelo.acceptance.host": "placeholder.invalid",
    "porelo.acceptance.user": "acceptance",
    "porelo.acceptance.as": "as.invalid",
    "porelo.acceptance.key": "/nonexistent/acceptance-key",
    "porelo.acceptance.features": "src/acceptance/resources/",
    "cucumber.plugin": "pretty, html:target/acceptance.html, json:target/acceptance.json,"
    " org.fuin.porelo.acceptance.GitHubReport",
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
agent_host, agent_no_host, plain_host = sys.argv[1:4]
faults = []
passed, shared = failsafe_properties(agent_host)
if shared:
    faults.append(f"with a host, Failsafe passes {sorted(shared)} to every execution, a child's own ones too")
for name, value in expected.items():
    if passed.get(name) != value:
        faults.append(f"with a host, Failsafe passes {name}={passed.get(name)!r}, not {value!r}")
found = kit(agent_host)
if found is None:
    faults.append("with a host, the agent child has no porelo-acceptance-kit dependency")
else:
    seen = tuple(found.findtext(f"m:{key}", "", ns) for key in ("groupId", "version", "scope"))
    if seen != ("org.fuin.porelo", "0.0.0-SNAPSHOT", "test"):
        faults.append(f"with a host, the kit is {seen}, not org.fuin.porelo at porelo.kit.version in test scope")
run = execution(agent_host, "maven-failsafe-plugin", "porelo-acceptance")
if run is None:
    faults.append("with a host, Failsafe has no execution 'porelo-acceptance', so it merges with a child's own")
elif sorted(g.text for g in run.findall("m:goals/m:goal", ns)) != ["integration-test", "verify"]:
    faults.append("with a host, Failsafe's 'porelo-acceptance' does not run integration-test and verify")
roots = execution(agent_host, "build-helper-maven-plugin", "porelo-acceptance-sources")
if roots is None:
    faults.append("with a host, build-helper has no execution 'porelo-acceptance-sources'")
else:
    sources = [e.text for e in roots.findall("m:configuration/m:sources/m:source", ns)]
    resources = [e.text for e in roots.findall("m:configuration/m:resources/m:resource/m:directory", ns)]
    goals = sorted(g.text for g in roots.findall("m:goals/m:goal", ns))
    if sources != ["src/acceptance/java"] or resources != ["src/acceptance/resources"]:
        faults.append(f"with a host, the acceptance roots are {sources} and {resources}")
    if goals != ["add-test-resource", "add-test-source"]:
        faults.append(f"with a host, build-helper's acceptance goals are {goals}")
for path, case in ((agent_no_host, "with no host"), (plain_host, "without src/acceptance/java, with a host")):
    if kit(path) is not None:
        faults.append(f"{case}, the child still depends on porelo-acceptance-kit")
    if any(failsafe_properties(path)):
        faults.append(f"{case}, Failsafe still has system properties")
    if execution(path, "maven-failsafe-plugin", "porelo-acceptance") is not None:
        faults.append(f"{case}, Failsafe still runs the acceptance execution")
    if execution(path, "build-helper-maven-plugin", "porelo-acceptance-sources") is not None:
        faults.append(f"{case}, the acceptance roots are still added")
if faults:
    for fault in faults:
        print("FAULT " + fault)
    sys.exit(1)
print("OK    an agent child gets the kit, its roots, its own Failsafe run and every acceptance property with a host;"
      " with no host, or without src/acceptance/java, none of it")
EOF2
