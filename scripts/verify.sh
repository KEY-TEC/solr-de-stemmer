#!/usr/bin/env bash
#
# Prove the built image actually stems German feminine agent nouns.
# Asserts, via Solr's analysis API, that "lehrerin" and "lehrer" reduce to the
# SAME stem ("lehr"). Exits non-zero on failure so it can gate CI.
#
# Usage: scripts/verify.sh [image]   (default: keytec/solr-de-stemmer:local)
set -euo pipefail

IMAGE="${1:-keytec/solr-de-stemmer:local}"
NAME="solr-de-verify-$$"
WORK="$(mktemp -d)"

cleanup() {
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  # Solr writes its data dir as uid 8983; drop it via a throwaway container so
  # host-side cleanup never trips over permissions.
  docker run --rm -v "$WORK":/w busybox sh -c 'rm -rf /w/* /w/.[!.]* 2>/dev/null' >/dev/null 2>&1 || true
  rm -rf "$WORK" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$WORK/de/conf"
cat > "$WORK/de/conf/solrconfig.xml" <<'XML'
<?xml version="1.0" ?>
<config>
  <luceneMatchVersion>10.0.0</luceneMatchVersion>
  <schemaFactory class="ClassicIndexSchemaFactory"/>
  <requestHandler name="/analysis/field" class="solr.FieldAnalysisRequestHandler"/>
</config>
XML
cat > "$WORK/de/conf/schema.xml" <<'XML'
<?xml version="1.0" ?>
<schema name="verify" version="1.6">
  <fieldType name="string" class="solr.StrField"/>
  <fieldType name="text_de" class="solr.TextField">
    <analyzer>
      <tokenizer class="solr.StandardTokenizerFactory"/>
      <filter class="solr.LowerCaseFilterFactory"/>
      <filter class="solr.SnowballPorterFilterFactory" language="German"/>
    </analyzer>
  </fieldType>
  <field name="id" type="string" indexed="true" stored="true"/>
  <uniqueKey>id</uniqueKey>
</schema>
XML
printf 'name=de\n' > "$WORK/de/core.properties"
chmod -R 777 "$WORK"

echo ">> starting $IMAGE (standalone / user-managed)"
docker run -d --name "$NAME" -v "$WORK/de":/var/solr/data/de \
  "$IMAGE" solr-foreground --user-managed >/dev/null

for _ in $(seq 1 40); do
  if docker exec "$NAME" curl -sf "http://localhost:8983/solr/admin/cores?action=STATUS" 2>/dev/null \
       | grep -q '"de"'; then ready=1; break; fi
  sleep 2
done
[ "${ready:-}" = 1 ] || { echo "!! core did not load"; docker logs --tail=40 "$NAME"; exit 1; }

stem() {
  docker exec "$NAME" curl -sf -G "http://localhost:8983/solr/de/analysis/field" \
    --data-urlencode "wt=json" \
    --data-urlencode "analysis.fieldtype=text_de" \
    --data-urlencode "analysis.fieldvalue=$1" 2>/dev/null \
  | python3 -c '
import sys, json
d = json.load(sys.stdin)
arr = d["analysis"]["field_types"]["text_de"]["index"]
out = []
for i, x in enumerate(arr):
    if isinstance(x, str) and "snowball" in x.lower():
        out = [t["text"] for t in arr[i + 1]]
print(out[-1] if out else "")'
}

fail=0
assert_eq() { # word_a word_b
  a="$(stem "$1")"; b="$(stem "$2")"
  if [ -n "$a" ] && [ "$a" = "$b" ]; then
    echo "  OK   $1 -> $a   ==   $2 -> $b"
  else
    echo "  FAIL $1 -> '$a'   !=   $2 -> '$b'"; fail=1
  fi
}

echo ">> feminine stemming"
assert_eq lehrerin      lehrer
assert_eq erzieherin    erzieher
assert_eq verkaeuferin  verkaeufer
assert_eq "$(printf 's\xc3\xa4ngerin')" "$(printf 's\xc3\xa4nger')"

[ "$fail" = 0 ] || { echo "!! feminine stemming NOT active in $IMAGE"; exit 1; }
echo ">> PASS: $IMAGE stems feminine agent nouns to the masculine stem"
