# Dimension naming: DB column vs. API param vs. UI label

> **2026-10-05:** TimescaleDB and Postgres were removed ([timescale-removal.md](timescale-removal.md)); what this says about them (CAggs, the hypertable, Postgres queries) is history, the rest still holds.

Three separate names can exist for the same dimension, and they're allowed to differ — but each
layer's name must be used *consistently everywhere at that layer*, not decided ad hoc per file.
This came up concretely: the dashboard's chart title has said "Top 20 Languages" for a while, but
when the matching filter was added it was labeled "Locale" in the filter form, "locale" in the
click-to-filter hint text, and `locale` as the API query param — three different UI-facing spots
disagreeing with the one that had already shipped.

The convention, and the current mapping for every dimension:

| DB column (`Changeset` field) | API param (`DIMENSIONS` / `DIMENSION_FIELDS` key) | UI label |
|---|---|---|
| `user` | `contributor` | Contributor |
| `created_by_family` | `editor` | Editor |
| `imagery_family` | `imagery` | Imagery provider |
| `locale_family` | `language` | *(none — see below)* |
| `country_code` | `country` | Country |

Object dimensions (2026-10-03, `OBJECT_DIMENSIONS`; group_by / toplist dimension with
`metric=objects` only; since 2026-10-14 also filters with the same names on `timeseries`, `toplist`
and `largest`, counting only the matching objects), columns of the ClickHouse object tables
([object-changes.md](object-changes.md)):

| DB column | API param | UI label |
|---|---|---|
| `action` (`create`/`modify`/`delete`) | `action` | Created / Modified / Deleted |
| `type` (`node`/`way`/`relation`) | `object_type` (`type` is too generic in a query string) | Nodes / Ways / Relations |
| `feature` | `feature` | Feature (shown as the tag key itself: building, highway, …) |

**Country values are ISO 3166-1 alpha-2 codes** in the column, the API and the URL; only the
filter box shows names (2026-12-01). RUM showed five visitors in a month typing a name ("Korea",
"Switzerland", "Denmark", "Russia", "nederland") and getting an empty dashboard, so the box
(`wireCountrySuggestions` in `static/js/common.js`) finds countries by English name, by the
browser's own name for them (`Intl.DisplayNames`) and by a few aliases (`COUNTRY_ALIASES`), shows
them as "KR — South Korea", and puts the code in the URL; a name already in a URL is replaced by its
code before anything is fetched, and one that matches no country or several gets a message. The API
still takes codes only.

`language` is the one exception to "every dimension has a UI label": it was the dashboard's 5th
dimension until 2026-09-22, when `country` replaced it there (filter, toplist chart, "over time"
chart). `language` itself was deliberately left alone at the API layer — `DIMENSION_FIELDS`, its
CAggs, `/api/docs/` — since it's a real, already-public param and removing it would be a breaking
API change per the API param rule below, not something to do as a side effect of a dashboard
change. So `language` now has an API param and no UI label at all; don't take that as license to
leave a *new* dimension's UI label out, that's specific to this one already-public, deliberately
retained case.

Rules:
- The **DB column** is internal and never exposed directly — it can stay whatever legacy/technical
  name it already has (`user`, `locale_family`, ...). Renaming it is a real migration, not a
  find-and-replace, so don't do it just to chase a display-name preference.
- The **API param** (`DIMENSION_FIELDS` key, query string name, `CAGG_MODELS` key) is the one
  stable public identifier — it's what `/api/docs/` documents and what external callers would use.
  Pick the word a human would naturally use for the concept (`contributor`, not `user`; `language`,
  not `locale`), and once it's public, treat renaming it as a breaking API change, not a quick fix.
- The **UI label** (form `<label>`, placeholder, click-to-filter hint text, chart title) should
  read naturally and may add words the API param doesn't need (e.g. "Imagery provider" for
  `imagery`), but every UI-facing string for the same dimension must agree — if the chart title
  says "Language," the filter label, placeholder, and hint text must too. When adding or changing
  a filter, grep the template and `dashboard.js` for every existing string tied to that dimension
  before picking new wording, rather than inventing a label in just the one spot being touched.
