#!/bin/sh
# A child cannot weaken the nullness check by accident: a nullaway.args that switches NullAway off or down, or a
# nullaway.annotated.packages that is empty or not a list of package names, fails 'validate' naming the line, unless
# the child also sets nullaway.narrowing.reason, which then stands in its pom as its visible choice. A plain child and
# one with a harmless option compile.
#
# Run from the repository root: test/nullaway-narrowing-refused.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
BASE="$ROOT/target/nullaway-narrowing-refused"
rm -rf "$BASE"
FAULTS=0

# child NAME PROPERTIES: a child project of this pom under $BASE/NAME, its code in package org.fuin.porelo.example, with the
# javac exports Error Prone needs in a .mvn/jvm.config of its own, as every repository has one, and the
# properties lines PROPERTIES holds, if any.
child() {
    mkdir -p "$BASE/$1/src/main/java/org/fuin/porelo/example" "$BASE/$1/.mvn"
    for package in api file main model parser processing tree util; do
        echo "--add-exports jdk.compiler/com.sun.tools.javac.$package=ALL-UNNAMED"
    done >"$BASE/$1/.mvn/jvm.config"
    for package in code comp; do
        echo "--add-opens jdk.compiler/com.sun.tools.javac.$package=ALL-UNNAMED"
    done >>"$BASE/$1/.mvn/jvm.config"
    # The resolver waits out Central's rate limit here too, as in the parent's own Maven calls.
    grep -h 'retryHandler' "$ROOT/.mvn/jvm.config" >>"$BASE/$1/.mvn/jvm.config"
    cat >"$BASE/$1/pom.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
    <modelVersion>4.0.0</modelVersion>
    <parent>
        <groupId>org.fuin.porelo</groupId>
        <artifactId>porelo-parent</artifactId>
        <version>$VERSION</version>
        <relativePath>../../../pom.xml</relativePath>
    </parent>
    <artifactId>$1</artifactId>
    <packaging>jar</packaging>
    <properties>
        $2
    </properties>
    <dependencies>
        <dependency>
            <groupId>org.jspecify</groupId>
            <artifactId>jspecify</artifactId>
            <version>1.0.0</version>
        </dependency>
    </dependencies>
</project>
EOF
}

# safe NAME: the same method, asking first.
safe() {
    cat >"$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java" <<'EOF'
package org.fuin.porelo.example;

import org.jspecify.annotations.Nullable;

/** Looks a name up. */
public final class Lookup {

    private Lookup() {}

    static @Nullable String find(final String key) {
        return key.isEmpty() ? null : key;
    }

    /** Returns the found name's length, or 0 when none was found. */
    public static int length(final String key) {
        final String found = find(key);
        return found == null ? 0 : found.length();
    }
}
EOF
}

# compile NAME: runs 'compile' on the child, its output in $BASE/NAME.log; the exit code is Maven's.
compile() {
    "$MVN" -B -s settings.xml -f "$BASE/$1/pom.xml" compile >"$BASE/$1.log" 2>&1
}

# refused NAME WHAT PROPERTIES: the child must fail at the enforcer, before any compile, with the message naming
# the property that narrows and the one that states a reason.
refused() {
    child "$1" "$3"
    safe "$1"
    if compile "$1"; then
        echo "FAULT $2 compiled; the build did not refuse it:"
        cat "$BASE/$1.log"
        FAULTS=$((FAULTS + 1))
    elif grep -q 'maven-enforcer-plugin' "$BASE/$1.log" && grep -q 'NullAway is narrowed' "$BASE/$1.log" &&
        grep -q 'nullaway.narrowing.reason' "$BASE/$1.log" && ! grep -q 'compiler:.*:compile' "$BASE/$1.log"; then
        echo "OK    $2 is refused at validate, the message naming the opt-out"
    else
        echo "FAULT $2 failed, but not at the enforcer with the message; got:"
        cat "$BASE/$1.log"
        FAULTS=$((FAULTS + 1))
    fi
}

# accepted NAME WHAT PROPERTIES: the child must compile.
accepted() {
    child "$1" "$3"
    safe "$1"
    if compile "$1"; then
        echo "OK    $2 compiles"
    else
        echo "FAULT $2 did not compile; got:"
        cat "$BASE/$1.log"
        FAULTS=$((FAULTS + 1))
    fi
}

REASON='<nullaway.narrowing.reason>a generated model, tracked in the child'"'"'s own plan</nullaway.narrowing.reason>'
refused off "nullaway.args with NullAway:OFF" '<nullaway.args>-Xep:NullAway:OFF</nullaway.args>'
refused warn "nullaway.args with NullAway:WARN" '<nullaway.args>-Xep:NullAway:WARN</nullaway.args>'
refused after "nullaway.args with NullAway:OFF after another option" \
    '<nullaway.args>-XepOpt:NullAway:ExcludedFieldAnnotations=a.B -Xep:NullAway:OFF</nullaway.args>'
refused onlymarked "nullaway.args with OnlyNullMarked=true" '<nullaway.args>-XepOpt:NullAway:OnlyNullMarked=true</nullaway.args>'
refused finally "nullaway.args with Finally:OFF" '<nullaway.args>-Xep:Finally:OFF</nullaway.args>'
refused empty "an empty nullaway.annotated.packages" '<nullaway.annotated.packages></nullaway.annotated.packages>'
refused notlist "a nullaway.annotated.packages that is not a list of package names" \
    '<nullaway.annotated.packages>org.fuin.porelo; rm</nullaway.annotated.packages>'
accepted reasoned "NullAway:WARN with a nullaway.narrowing.reason" \
    "<nullaway.args>-Xep:NullAway:WARN</nullaway.args>$REASON"
accepted reasoned-empty "an empty package list with a nullaway.narrowing.reason" \
    "<nullaway.annotated.packages></nullaway.annotated.packages>$REASON"
accepted plain "a plain child" ''
accepted harmless "a harmless nullaway.args" '<nullaway.args>-XepOpt:NullAway:ExcludedFieldAnnotations=org.example.Inject</nullaway.args>'
accepted list "a list of package names" '<nullaway.annotated.packages>org.fuin.porelo,org.example</nullaway.annotated.packages>'

[ "$FAULTS" -eq 0 ] || {
    echo "FAULT $FAULTS of 12 cases"
    exit 1
}
