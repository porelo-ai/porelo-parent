#!/bin/sh
# Error Prone's Finally check is an error in every child: a method whose finally block ends in a return fails to
# compile, Error Prone's message naming the file, and the same method without the return compiles.
#
# Run from the repository root: test/finally-return-fails.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
BASE="$ROOT/target/finally-return-fails"
rm -rf "$BASE"
FAULTS=0

# child NAME: a child project of this pom under $BASE/NAME, its code in package org.fuin.porelo.example, with the
# javac exports Error Prone needs in a .mvn/jvm.config of its own, as every repository has one.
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

# bad NAME: a method that returns from a finally block.
bad() {
    cat >"$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java" <<'EOF'
package org.fuin.porelo.example;

/** Reads a name. */
public final class Lookup {

    private Lookup() {}

    /** Returns the name, whatever the read did. */
    public static String read(final String key) {
        try {
            return key.trim();
        } finally {
            return "none";
        }
    }
}
EOF
}

# good NAME: the same method, leaving the finally block without a return.
good() {
    cat >"$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java" <<'EOF'
package org.fuin.porelo.example;

/** Reads a name. */
public final class Lookup {

    private Lookup() {}

    /** Returns the trimmed name. */
    public static String read(final String key) {
        try {
            return key.trim();
        } finally {
            key.isEmpty();
        }
    }
}
EOF
}

compile() {
    "$MVN" -B -s settings.xml -f "$BASE/$1/pom.xml" compile >"$BASE/$1.log" 2>&1
}

child bad
bad bad
if compile bad; then
    echo "FAULT a return from a finally block compiled; Error Prone did not refuse it:"
    cat "$BASE/bad.log"
    FAULTS=$((FAULTS + 1))
elif grep -q '\[Finally\]' "$BASE/bad.log" && grep -q 'org/fuin/porelo/example/Lookup.java' "$BASE/bad.log"; then
    echo "OK    a return from a finally block fails to compile, Finally naming Lookup.java"
else
    echo "FAULT a return from a finally block failed, but not by Finally naming Lookup.java; got:"
    cat "$BASE/bad.log"
    FAULTS=$((FAULTS + 1))
fi

child good
good good
if compile good; then
    echo "OK    the same method without the return compiles"
else
    echo "FAULT the method without the return did not compile; got:"
    cat "$BASE/good.log"
    FAULTS=$((FAULTS + 1))
fi

[ "$FAULTS" -eq 0 ] || {
    echo "FAULT $FAULTS of 2 cases"
    exit 1
}
