# keytec/solr-de-stemmer

Apache Solr 10 with the **German Snowball stemmer backported from Snowball 3.1.1** —
so feminine agent nouns stem to the same root as the masculine form:

| word | stock Solr 10 | this image |
|------|---------------|-----------|
| `lehrer` | `lehr` | `lehr` |
| `lehrerin` | `lehrerin` ❌ | `lehr` ✅ |
| `erzieherin` | `erzieherin` ❌ | `erzieh` ✅ |
| `sängerin` | `sangerin` ❌ | `sang` ✅ |

## Why this exists

Solr 10 / Lucene (through 10.4.0) bundles a Snowball snapshot from **2024-03**.
The German stemmer's feminine-noun fix landed in Snowball **2024-10**
([snowball#85](https://github.com/snowballstem/snowball/issues/85)) and shipped in
Snowball 3.x. Lucene has not re-bumped its Snowball snapshot yet, so stock Solr 10
does **not** stem `-in`/`-erin` feminine forms. This image backports just the German
stemmer until Lucene catches up.

Irregular forms (e.g. `ärztin` → `arzt`) are stem-changing and are **not** covered by
any Snowball version — handle those with synonyms.

## What's changed (and what isn't)

Only two classes inside the bundled `lucene-analysis-common-*.jar` are swapped:

- `org.tartarus.snowball.ext.GermanStemmer` — regenerated from Snowball 3.1.1
  (parent class = Lucene's `SnowballStemmer`).
- `org.tartarus.snowball.SnowballProgram` — Lucene's own source **plus** four
  additive `go_*grouping` helpers Snowball 3.x needs. Additive only → **no other
  language stemmer is affected** (verified for English in CI).

Everything else is the unmodified upstream Solr image. See [`NOTICE`](./NOTICE).

## Usage

```yaml
# docker-compose.yml (Solr 10 requires --user-managed for standalone cores,
# and SOLR_MODULES because Solr 10 dropped <lib> auto-loading)
services:
  solr:
    image: ghcr.io/key-tec/solr-de-stemmer:10.0.0-sb3.1.1
    command: ["solr-foreground", "--user-managed"]
    environment:
      - SOLR_MODULES=extraction,langid,ltr,analysis-extras
    # ... your volumes / config-set as usual
```

In your Solr schema use the stock filter — no custom factory needed:

```xml
<filter class="solr.SnowballPorterFilterFactory" language="German"/>
```

## Build locally

```bash
docker build -t keytec/solr-de-stemmer:local .
bash scripts/verify.sh keytec/solr-de-stemmer:local   # asserts feminine stemming
```

Override the base image / Snowball release:

```bash
docker build \
  --build-arg SOLR_IMAGE=solr:10.0.0 \
  --build-arg SNOWBALL_VERSION=3.1.1 \
  -t ghcr.io/key-tec/solr-de-stemmer:10.0.0-sb3.1.1 .
```

## Publishing (GitHub Actions → GitHub Container Registry)

`.github/workflows/publish.yml` builds, runs `verify.sh` as a gate, and pushes to
**ghcr.io** on `main` / tags. It uses the built-in `GITHUB_TOKEN` — **no secrets to
configure**.

Published image: `ghcr.io/key-tec/solr-de-stemmer`
Tags: `<solr-version>-sb<snowball-version>` (e.g. `10.0.0-sb3.1.1`) plus the moving
major tag (`10`).

**One-time, to allow anonymous `docker pull`:** after the first successful run, set
the package public — GitHub → org **KEY-TEC** → **Packages** → `solr-de-stemmer` →
**Package settings** → **Change visibility** → **Public**. Then any host can pull it
without authentication. If you keep it private, hosts must `docker login ghcr.io`
first with a token that has `read:packages`.

## Maintenance

On a Solr base-image bump, change `SOLR_IMAGE`, rebuild, and let `verify.sh` confirm
feminine stemming still works (the build detects the Lucene version and patches the
matching `SnowballProgram` source automatically). When a future Lucene ships a
Snowball ≥ 3.1 German stemmer, retire this image and go back to stock `solr:<ver>`.
