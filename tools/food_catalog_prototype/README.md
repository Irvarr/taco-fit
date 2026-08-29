# Food catalogue prototype

Research tooling for the Phase 2 food and nutrient architecture decision.
**Nothing here ships.** It is not imported by the Flutter app, adds no
production dependency, and touches no Hive data. It exists to put numbers
behind the decisions recorded in `docs/food_nutrient_architecture.md`.

Python 3 standard library only — no install step.

## Evidence caveat, read this first

The real FoodData Central bulk CSVs could **not** be downloaded in the
environment this was built in. Every `usda.gov` host is blocked by the network
egress proxy, and no reachable mirror carries the bulk files. Published FDC
figures (file sizes, record counts, nutrient ids, licensing) were gathered from
web search instead and are cited in the architecture document.

So `corpus.py` synthesises a corpus with the same *shape* as FDC — the four
dataset tiers, their relative sizes, per-tier nutrient sparsity, branded
near-duplicate clustering, FDC-style descriptive naming. The foods the
benchmarks actually target are hand-specified from published USDA values so
relevance is judged against real names and real nutrition.

**Valid conclusions**: database and index size per row, FTS4 vs FTS5
capability, query latency at realistic row counts, whether ranking and dedup
rules behave as intended, and whether the domain model survives awkward records.

**Not valid**: exact byte sizes or record counts for a real bundled FDC
catalogue. Treat every size figure as an order-of-magnitude estimate to be
re-measured against real data in Phase 4.

## Scripts

| Script | What it answers |
| --- | --- |
| `corpus.py` | Builds the FDC-shaped corpus. Anchor foods are real; bulk is generated. |
| `build_catalog.py` | The proposed SQLite schema, normalisation, and catalogue build. This schema *is* the one proposed in the architecture doc. |
| `bench.py` | Bundle sizes, FTS variant costs, latency, per-query search quality. |
| `search_experiments.py` | Tokenizer comparison, ranking prior sweep, FTS4 capability, latency/size scaling. |
| `ranking_diagnosis.py` | Why the first ranking attempt underperformed; alias handling for compound words. |
| `relevance_vs_size.py` | Whether catalogue size degrades relevance. It does not — see below. |
| `data_examples.py` | Normalised records for the ten required example foods. |

Run any of them directly:

```
cd tools/food_catalog_prototype
python3 bench.py            # full sweep (slow); --quick for smaller tiers
python3 search_experiments.py
python3 relevance_vs_size.py
python3 data_examples.py
```

Results land in `results/` as JSON plus one Markdown file. Generated `.db`
files are gitignored — they are rebuildable and large.

## Two corrections worth knowing

Both came from running this tooling, and both changed a conclusion:

1. **A fixture bug looked like a search failure.** The banana anchor was listed
   under the wrong source namespace, so "bananas" appeared to match nothing.
   `assert_fixtures_resolve()` in `search_experiments.py` now fails loudly
   instead, because a wrong fixture and a real relevance bug look identical in
   the output.

2. **"Generic foods are buried by branded noise" was wrong.** The benchmark
   first reported generic chicken breast at rank 203 out of 250,000 branded
   records, which looked alarming. Running `relevance_vs_size.py` showed the
   same "miss" with *zero* branded records: the cause was many equally valid
   variants of one food competing, with shorter names winning on bm25 — not
   branded volume. Measured as "did a food matching the query appear near the
   top", 18 of 19 queries succeed at every catalogue size tested. The bundle
   decision therefore rests on size and latency, not relevance.
