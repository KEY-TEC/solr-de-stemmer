# syntax=docker/dockerfile:1
#
# keytec/solr-de-stemmer
# ----------------------
# Apache Solr 10 with the German Snowball stemmer backported from Snowball 3.1.1,
# which adds feminine agent-noun stemming (e.g. "lehrerin" -> "lehr", like "lehrer").
#
# Only TWO classes inside the bundled lucene-analysis-common JAR are swapped:
#   * org.tartarus.snowball.ext.GermanStemmer  - regenerated from Snowball 3.1.1,
#     using Lucene's SnowballStemmer as the parent class so it fits Lucene's runtime.
#   * org.tartarus.snowball.SnowballProgram     - Lucene's own source for the base
#     image's Lucene version, plus 4 ADDITIVE go_*grouping helpers that Snowball 3.x
#     needs. Nothing existing is changed -> all other language stemmers are unaffected.
#
# The whole thing is generated from source at build time; no binaries are committed.

ARG SOLR_IMAGE=solr:10.0.0
ARG SNOWBALL_VERSION=3.1.1

# The Solr image we derive from (also the source of the exact Lucene jar).
FROM ${SOLR_IMAGE} AS solr

# ---- builder: generate + compile the two classes, repackage the jar ----
FROM eclipse-temurin:21-jdk AS builder
ARG SNOWBALL_VERSION
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /build

# 1) Pull the EXACT lucene-analysis-common jar out of the target Solr image and
#    detect its Lucene version (drives which SnowballProgram source we patch).
COPY --from=solr /opt/solr*/server/solr-webapp/webapp/WEB-INF/lib/lucene-analysis-common-*.jar ./
RUN LAC="$(ls lucene-analysis-common-*.jar)"; \
    LVER="$(echo "$LAC" | sed -E 's/^lucene-analysis-common-([0-9.]+)\.jar$/\1/')"; \
    echo "Lucene ${LVER} (${LAC})"; echo "${LVER}" > lucene.version

# 2) Build the Snowball compiler and generate a Lucene-compatible GermanStemmer
#    (-p sets Lucene's SnowballStemmer as the parent class).
RUN curl -fsSL -o snowball.tgz \
      "https://github.com/snowballstem/snowball/archive/refs/tags/v${SNOWBALL_VERSION}.tar.gz" \
 && mkdir snowball && tar xzf snowball.tgz -C snowball --strip-components=1 \
 && make -C snowball snowball \
 && snowball/snowball snowball/algorithms/german.sbl -java \
      -P org.tartarus.snowball.ext -p org.tartarus.snowball.SnowballStemmer \
      -o GermanStemmer -n GermanStemmer

# 3) Fetch Lucene's own SnowballProgram for this exact version and insert the
#    additive go_*grouping helpers just before the final closing brace.
COPY patch/ ./patch/
RUN LVER="$(cat lucene.version)"; \
    curl -fsSL -o SnowballProgram.java \
      "https://raw.githubusercontent.com/apache/lucene/releases/lucene/${LVER}/lucene/analysis/common/src/java/org/tartarus/snowball/SnowballProgram.java"; \
    awk -f patch/insert_helpers.awk -v GO=patch/go_grouping.java SnowballProgram.java > SnowballProgram.patched.java; \
    mv SnowballProgram.patched.java SnowballProgram.java

# 4) Compile both against the real Lucene jar and repackage a patched copy.
RUN JAR="$(ls lucene-analysis-common-*.jar)"; \
    mkdir out; \
    javac -cp "$JAR" -d out SnowballProgram.java GermanStemmer.java; \
    cp "$JAR" patched.jar; \
    jar uf patched.jar \
      -C out org/tartarus/snowball/SnowballProgram.class \
      -C out org/tartarus/snowball/ext/GermanStemmer.class

# ---- final: Solr with the patched jar in place ----
FROM ${SOLR_IMAGE}
LABEL org.opencontainers.image.title="solr-de-stemmer" \
      org.opencontainers.image.description="Apache Solr with the Snowball 3.1.1 German stemmer (feminine noun stemming)" \
      org.opencontainers.image.source="https://github.com/keytec/solr-de-stemmer" \
      org.opencontainers.image.licenses="Apache-2.0 AND BSD-3-Clause"
COPY --from=builder /build/patched.jar /tmp/lac.jar
USER root
RUN set -eux; \
    dst="$(ls /opt/solr*/server/solr-webapp/webapp/WEB-INF/lib/lucene-analysis-common-*.jar | head -n1)"; \
    cp /tmp/lac.jar "$dst"; \
    rm -f /tmp/lac.jar
USER solr
