#!/bin/sh
# Every Maven call of the Build waits out Maven Central's rate limit: the resolver's retry settings stand in
# .mvn/jvm.config, which every ./mvnw call reads (the git-ignored .mvn/maven.config is each machine's own), as in porelo.
set -eu
cd "$(dirname "$0")/.."
faults=0
for setting in \
    -Daether.connector.http.retryHandler.count=8 \
    -Daether.connector.http.retryHandler.interval=15000 \
    -Daether.connector.http.retryHandler.intervalMax=120000 \
    -Daether.connector.http.retryHandler.serviceUnavailable=429,503; do
    if grep -qxF -- "$setting" .mvn/jvm.config; then
        echo "OK    $setting"
    else
        echo "FAULT .mvn/jvm.config lacks $setting"
        faults=$((faults + 1))
    fi
done
[ "$faults" -eq 0 ] || exit 1
