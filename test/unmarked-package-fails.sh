#!/bin/sh
# NullAway checks every package under nullaway.annotated.packages, whether or not it is marked @NullMarked: a child
# whose package dereferences a @Nullable result fails to compile, marked or not, and the same package written safely
# compiles. Before, an unmarked package was skipped silently, which every repository guarded with a test of its own.
#
# Run from the repository root: test/unmarked-package-fails.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
BASE="$ROOT/target/unmarked-package-fails"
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

# marked NAME: the child's package carries @NullMarked.
marked() {
    cat >"$BASE/$1/src/main/java/org/fuin/porelo/example/package-info.java" <<'EOF'
/** An example package, marked. */
@NullMarked
package org.fuin.porelo.example;

import org.jspecify.annotations.NullMarked;
EOF
}

# unsafe NAME: a method that dereferences a result declared @Nullable.
unsafe() {
    cat >"$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java" <<'EOF'
package org.fuin.porelo.example;

import org.jspecify.annotations.Nullable;

/** Looks a name up. */
public final class Lookup {

    private Lookup() {}

    static @Nullable String find(final String key) {
        return key.isEmpty() ? null : key;
    }

    /** Returns the found name's length, without asking whether one was found. */
    public static int length(final String key) {
        return find(key).length();
    }
}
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

# refused NAME WHAT: the child must fail to compile, by NullAway naming Lookup.java.
refused() {
    if compile "$1"; then
        echo "FAULT $2 compiled; NullAway did not refuse it:"
        cat "$BASE/$1.log"
        FAULTS=$((FAULTS + 1))
    elif grep -q '\[NullAway\]' "$BASE/$1.log" && grep -q 'org/fuin/porelo/example/Lookup.java' "$BASE/$1.log"; then
        echo "OK    $2 fails to compile, NullAway naming Lookup.java"
    else
        echo "FAULT $2 failed, but not by NullAway naming Lookup.java; got:"
        cat "$BASE/$1.log"
        FAULTS=$((FAULTS + 1))
    fi
}

child unmarked
unsafe unmarked
refused unmarked "an unmarked package dereferencing a @Nullable result"

child marked
marked marked
unsafe marked
refused marked "a @NullMarked package dereferencing a @Nullable result"

child clean
safe clean
if compile clean; then
    echo "OK    an unmarked package that asks before it dereferences compiles"
else
    echo "FAULT an unmarked package written safely did not compile; got:"
    cat "$BASE/clean.log"
    FAULTS=$((FAULTS + 1))
fi

[ "$FAULTS" -eq 0 ] || {
    echo "FAULT $FAULTS of 3 cases"
    exit 1
}
