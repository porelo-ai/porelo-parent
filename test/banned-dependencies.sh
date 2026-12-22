#!/bin/sh
# A child that switches a dependency ban on must fail when one of its modules names a banned artifact, and build
# otherwise: the bans are what keeps a module from reaching past an interface to the implementation behind it.
# Each ban checks a module's own dependencies only, so a module that reaches the artifact through another builds,
# and a module that sets the ban's property back to true is an exception.
#
# Run from the repository root: test/banned-dependencies.sh [maven command, default ./mvnw].
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
CHILD="$ROOT/target/banned-dependencies"
rm -rf "$CHILD"
mkdir -p "$CHILD"

# module <dir> <artifactId> <properties> <dependencies>
module() {
    mkdir -p "$CHILD/$1"
    cat >"$CHILD/$1/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>banned-dependencies</artifactId>
        <version>$VERSION</version>
    </parent>
    <artifactId>$2</artifactId>
    <packaging>pom</packaging>
    <properties>$3</properties>
    <dependencies>$4</dependencies>
</project>
EOF
}

dependency() {
    printf '<dependency><groupId>org.fuin.porelo</groupId><artifactId>%s</artifactId><version>%s</version><type>pom</type>%s</dependency>' \
        "$1" "$VERSION" "${2:-}"
}

# reactor <ban property> <module>...: an aggregator over the given modules, with the ban switched on for all.
reactor() {
    ban="$1"
    shift
    modules=""
    for m in "$@"; do
        modules="$modules<module>$m</module>"
    done
    cat >"$CHILD/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../../pom.xml</relativePath>
    </parent>
    <artifactId>banned-dependencies</artifactId>
    <packaging>pom</packaging>
    <properties>$ban</properties>
    <modules>$modules</modules>
</project>
EOF
}

validate() {
    "$MVN" -B -s settings.xml -f "$CHILD/pom.xml" validate >"$CHILD/$1.log" 2>&1
}

# Stand-ins for the banned and the allowed artifacts, built in the same reactor so nothing is downloaded.
module git-tree porelo-organization-git-tree "" ""
module wire porelo-wire "" ""
module wire-adapter porelo-wire-adapter "" ""
for contracts in base http daemon adapter messaging planner http-stand-in; do
    module "contracts-$contracts" "porelo-contracts-$contracts" "" ""
done
module agent-api porelo-agent-api "" ""
module agent-support porelo-agent-support "" ""
module agent-wire porelo-agent-wire "" ""
module kit porelo-acceptance-kit "" ""
module core porelo-core "" ""
module user user "" "$(dependency porelo-organization-git-tree)"
module through through "" "$(dependency user)"
module exception exception "<porelo.ban.git-tree.skip>true</porelo.ban.git-tree.skip>" \
    "$(dependency porelo-organization-git-tree)"

GIT_TREE_ON="<porelo.ban.git-tree.skip>false</porelo.ban.git-tree.skip>"

reactor "" git-tree user
validate default || {
    cat "$CHILD/default.log"
    echo "FAULT a child that names the Git implementation does not validate with the bans left off"
    exit 1
}
echo "OK    a child validates with every ban left at its default, off"

reactor "$GIT_TREE_ON" git-tree user
if validate on; then
    echo "FAULT a module that names porelo-organization-git-tree validated with its ban on"
    exit 1
fi
grep -q 'organization access' "$CHILD/on.log" || {
    cat "$CHILD/on.log"
    echo "FAULT validate failed with the ban on, but not with the ban's message"
    exit 1
}
echo "OK    a module that names a banned artifact fails with the ban's message"

reactor "$GIT_TREE_ON" git-tree exception
validate exception || {
    cat "$CHILD/exception.log"
    echo "FAULT a module that sets the ban's property back to true did not validate"
    exit 1
}
echo "OK    a module that sets the ban's property to true is an exception"

# The user module is left out of this reactor, so only the module that reaches it through user is checked.
module user user "<porelo.ban.git-tree.skip>true</porelo.ban.git-tree.skip>" "$(dependency porelo-organization-git-tree)"
reactor "$GIT_TREE_ON" git-tree user through
validate through || {
    cat "$CHILD/through.log"
    echo "FAULT a module that reaches the banned artifact only through another failed: the ban searched transitively"
    exit 1
}
echo "OK    a module that reaches a banned artifact only through another validates"

AGENTS_ON="<porelo.ban.core-from-agents.skip>false</porelo.ban.core-from-agents.skip>"
module agent agent "" "$(dependency porelo-agent-api)$(dependency porelo-wire)$(dependency porelo-acceptance-kit '<scope>test</scope>')"
reactor "$AGENTS_ON" wire agent-api kit agent
validate agent || {
    cat "$CHILD/agent.log"
    echo "FAULT an agent on porelo-agent-api, porelo-wire and porelo-acceptance-kit in test scope did not validate"
    exit 1
}
echo "OK    an agent on the agent API, the wire and the kit in test scope validates"

# The code the agents share and the provider usage reader are an agent's allowed dependencies too.
module agent agent "" "$(dependency porelo-agent-api)$(dependency porelo-agent-support)"
reactor "$AGENTS_ON" agent-api agent-support agent
validate agent-support || {
    cat "$CHILD/agent-support.log"
    echo "FAULT an agent on porelo-agent-support did not validate"
    exit 1
}
echo "OK    an agent on the agents' shared code validates"

module agent agent "" "$(dependency porelo-agent-api)$(dependency porelo-agent-wire)"
reactor "$AGENTS_ON" agent-api agent-wire agent
validate agent-wire || {
    cat "$CHILD/agent-wire.log"
    echo "FAULT an agent on porelo-agent-wire did not validate"
    exit 1
}
echo "OK    an agent on the provider usage reader validates"

module agent agent "" "$(dependency porelo-agent-api)$(dependency porelo-wire-adapter)$(dependency porelo-contracts-base)"
reactor "$AGENTS_ON" agent-api wire-adapter contracts-base agent
validate agent-wire-modules || {
    cat "$CHILD/agent-wire-modules.log"
    echo "FAULT an agent on porelo-wire-adapter and porelo-contracts-base did not validate"
    exit 1
}
echo "OK    an agent on the adapter protocol and the contracts' base validates"

module agent agent "" "$(dependency porelo-contracts-daemon)"
reactor "$AGENTS_ON" contracts-daemon agent
if validate agent-contracts-daemon; then
    echo "FAULT an agent that names porelo-contracts-daemon validated with its ban on"
    exit 1
fi
grep -q 'An agent builds only against' "$CHILD/agent-contracts-daemon.log" || {
    cat "$CHILD/agent-contracts-daemon.log"
    echo "FAULT validate failed for an agent naming porelo-contracts-daemon, but not with the ban's message"
    exit 1
}
echo "OK    an agent that names the daemon's contract fails with the ban's message"

module agent agent "" "$(dependency porelo-acceptance-kit)"
reactor "$AGENTS_ON" kit agent
if validate agent-kit; then
    echo "FAULT an agent with porelo-acceptance-kit outside test scope validated"
    exit 1
fi
grep -q 'An agent builds only against' "$CHILD/agent-kit.log" || {
    cat "$CHILD/agent-kit.log"
    echo "FAULT validate failed for an agent with the kit outside test scope, but not with the ban's message"
    exit 1
}
echo "OK    an agent with the kit outside test scope fails with the ban's message"

module agent agent "" "$(dependency porelo-core)"
reactor "$AGENTS_ON" core agent
if validate agent-core; then
    echo "FAULT an agent that names porelo-core validated with its ban on"
    exit 1
fi
grep -q 'An agent builds only against' "$CHILD/agent-core.log" || {
    cat "$CHILD/agent-core.log"
    echo "FAULT validate failed for an agent naming porelo-core, but not with the ban's message"
    exit 1
}
grep -q 'porelo-agent-support' "$CHILD/agent-core.log" || {
    cat "$CHILD/agent-core.log"
    echo "FAULT the agent ban's message does not name porelo-agent-support among what an agent may use"
    exit 1
}
echo "OK    an agent that names Porelo's core fails with the ban's message"

# banned <case> <ban property> <message part> <stand-in dir> <banned artifact>: a module naming the artifact fails
# with the ban on, and with the ban's own message.
banned() {
    module "$4" "$5" "" ""
    module named named "" "$(dependency "$5")"
    reactor "<$2>false</$2>" "$4" named
    if validate "$1"; then
        echo "FAULT a module that names $5 validated with $2 false"
        exit 1
    fi
    grep -q "$3" "$CHILD/$1.log" || {
        cat "$CHILD/$1.log"
        echo "FAULT validate failed for a module naming $5, but not with the ban's message"
        exit 1
    }
    echo "OK    a module that names $5 fails with its ban's message"
}

banned forge porelo.ban.forge-clients.skip 'behind a forge adapter' forge-client porelo-forge-client-github
banned tool porelo.ban.core-from-tools.skip 'through its written contracts alone' core porelo-core

module tool tool "" "$(dependency porelo-wire)"
reactor "<porelo.ban.core-from-tools.skip>false</porelo.ban.core-from-tools.skip>" wire tool
validate tool-wire || {
    cat "$CHILD/tool-wire.log"
    echo "FAULT a tool on porelo-wire alone did not validate"
    exit 1
}
echo "OK    a tool on the wire alone validates"

TOOLS_ON="<porelo.ban.core-from-tools.skip>false</porelo.ban.core-from-tools.skip>"
module tool tool "" "$(dependency porelo-wire-adapter)$(dependency porelo-contracts-base)$(dependency porelo-contracts-http)$(dependency porelo-contracts-daemon)$(dependency porelo-contracts-adapter)$(dependency porelo-contracts-messaging)$(dependency porelo-contracts-planner)$(dependency porelo-contracts-http-stand-in '<scope>test</scope>')"
reactor "$TOOLS_ON" wire-adapter contracts-base contracts-http contracts-daemon contracts-adapter contracts-messaging \
    contracts-planner contracts-http-stand-in tool
validate tool-contracts || {
    cat "$CHILD/tool-contracts.log"
    echo "FAULT a tool on porelo-wire-adapter and porelo-contracts' artifacts did not validate"
    exit 1
}
echo "OK    a tool on the adapter protocol and the contracts, their stand-in in test scope, validates"

module tool tool "" "$(dependency porelo-contracts-http-stand-in)"
reactor "$TOOLS_ON" contracts-http-stand-in tool
if validate tool-stand-in; then
    echo "FAULT a tool with porelo-contracts-http-stand-in outside test scope validated"
    exit 1
fi
grep -q 'through its written contracts alone' "$CHILD/tool-stand-in.log" || {
    cat "$CHILD/tool-stand-in.log"
    echo "FAULT validate failed for a tool with the stand-in outside test scope, but not with the ban's message"
    exit 1
}
echo "OK    a tool with the stand-in outside test scope fails with the ban's message"

# Every ban left at its default: a module naming every banned artifact validates.
module all all "" "$(dependency porelo-organization-git-tree)$(dependency porelo-forge-client-github)$(dependency porelo-core)"
reactor "" git-tree forge-client core all
validate all || {
    cat "$CHILD/all.log"
    echo "FAULT a module naming every banned artifact did not validate with every ban at its default"
    exit 1
}
echo "OK    a module naming every banned artifact validates with every ban at its default"
