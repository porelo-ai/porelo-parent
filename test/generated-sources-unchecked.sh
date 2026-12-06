#!/bin/sh
# NullAway does not check Java the build itself generates under target/generated-sources, so a generator upgrade
# cannot break a child's compile, while the same code written by hand under src/main/java is still checked and fails.
#
# Run from the repository root: test/generated-sources-unchecked.sh [maven command, default ./mvnw]
set -eu
MVN="${1:-./mvnw}"
ROOT="$(pwd)"
VERSION="$(sed -n 's|^    <version>\(.*\)</version>$|\1|p' pom.xml | head -1)"
BASE="$ROOT/target/generated-sources-unchecked"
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
    <build>
        <plugins>
            <plugin>
                <groupId>org.codehaus.mojo</groupId>
                <artifactId>build-helper-maven-plugin</artifactId>
                <executions>
                    <execution>
                        <id>add-generated</id>
                        <phase>generate-sources</phase>
                        <goals>
                            <goal>add-source</goal>
                        </goals>
                        <configuration>
                            <sources>
                                <source>target/generated-sources/gen</source>
                            </sources>
                        </configuration>
                    </execution>
                </executions>
            </plugin>
        </plugins>
    </build>
</project>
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

# generate NAME: the unsafe method as a generator's output, under target/generated-sources/gen.
generate() {
    mkdir -p "$BASE/$1/target/generated-sources/gen/org/fuin/porelo/example"
    cp "$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java" "$BASE/$1/target/generated-sources/gen/org/fuin/porelo/example/Lookup.java"
    rm "$BASE/$1/src/main/java/org/fuin/porelo/example/Lookup.java"
}

child generated
unsafe generated
generate generated
if compile generated; then
    echo "OK    generated code dereferencing a @Nullable result compiles"
else
    echo "FAULT generated code was checked by NullAway; got:"
    cat "$BASE/generated.log"
    FAULTS=$((FAULTS + 1))
fi

child written
unsafe written
refused written "the same code under src/main/java"

[ "$FAULTS" -eq 0 ] || {
    echo "FAULT $FAULTS of 2 cases"
    exit 1
}
