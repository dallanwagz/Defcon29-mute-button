---
title: 'Authoring guide'
description: 'How to add a post to the DC29 writeup series.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
---

# Authoring guide

This page is the checklist for adding (or finishing) a post in the DC29
writeup series. Every post in the series must satisfy it before publication.

## Where things live

- **mkdocs config:** [`mkdocs.yml`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/mkdocs.yml) at the repo root.
- **Source pages:** [`docs/writeups/`](https://github.com/dallanwagz/Defcon29-mute-button/tree/main/docs/writeups/).
- **Companion config UI:** [`web/dc29-config/`](https://github.com/dallanwagz/Defcon29-mute-button/tree/main/web/dc29-config/), deployed alongside this site at `/dc29-config/`.
- **Deploy workflow:** [`.github/workflows/pages.yml`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/.github/workflows/pages.yml). Triggers on pushes to `main` that touch `docs/writeups/**`, `mkdocs.yml`, `web/dc29-config/**`, or the workflow itself.

## Per-post checklist

When you finish a placeholder, walk this list before merging to `main`.

### 1. Frontmatter (required)

Every post page starts with this block:

```yaml
---
title: 'Post N — <human title>'
description: '<one-sentence summary used in social / search previews>'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
series: 'DC29 Badge Writeups'
post_number: N
post_total: 5
status: 'draft' | 'published'
---
```

`title`, `description`, and `author` are the load-bearing fields. The rest is
metadata for future tooling (RSS, social cards) — keep it consistent.

### 2. Byline block (required, visible)

Immediately after the H1, include:

```markdown
!!! abstract "Byline"

    **Author:** Dallan Wagner ·
    **Publisher:** [Mata Faca](https://github.com/dallanwagz/Defcon29-mute-button) ·
    **Series:** DC29 Badge Writeups, post N of 5
```

The engineer byline appears on every post. The Mata Faca link points at the
canonical repo until the dedicated domain (tracked separately) lands.

### 3. Attribution footer (required)

End every post with:

```markdown
---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
```

If the post builds substantially on upstream firmware/hardware work
([`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) by MK
Factor), say so explicitly in the body. Don't smuggle that credit into a
footnote.

### 4. Reading-order nav (required)

Include a previous / index / next row near the bottom:

```markdown
[← Post N-1](post-N-1-slug.md) · [Series index](index.md) · [Post N+1 → title](post-N+1-slug.md)
```

For the first or last post, drop the missing side and write "series start"
or "series end".

### 5. Filenames and slugs

- Files live in `docs/writeups/` and are named `post-N-short-slug.md`.
- Slugs are lowercase-kebab-case, ≤ 5 words, derived from the title.
- Do not rename a published post's file — it breaks inbound links. If a
  rename is necessary, add a redirect in `mkdocs.yml` (`plugins.redirects`).

### 6. Image conventions

- Put images alongside the post in `docs/writeups/img/post-N/`. Create the
  directory if it does not exist yet.
- Use lowercase-kebab-case filenames. Embed with relative paths
  (`![alt](img/post-N/example.png)`).
- Every image needs descriptive alt text. Decorative-only images are rare
  in this series; if you ship one, mark it `![](path "")`.
- Keep PNG under ~300 KB; SVG is preferred for diagrams. No GIFs over 1 MB.
- Photos of the badge include a caption naming what is shown and from
  which angle. Do not include faces or shared workspace identifiers.

### 7. Code samples

- Triple-backtick fenced blocks with explicit language tags
  (` ```c `, ` ```python `, ` ```bash `).
- Prefer linking to a repo permalink for anything longer than ~30 lines:
  `https://github.com/dallanwagz/Defcon29-mute-button/blob/<commit>/<path>#Lstart-Lend`.
  Pin the commit, not `main`, so the link survives future refactors.
- Every command in the post is one we actually ran. If we did not run it,
  do not paste it.

### 8. Tone and limits

- Practitioners distrust hype. Lead with the takeaway and back it with code.
- State what we did *not* test (Windows host, alternate badge variants,
  Teams Free / Personal edge cases) explicitly.
- For anything in the HID / focus-injection / audio-loopback path, include
  a defensive section that says how to disable or unwind the capability.

### 9. Build and preview locally

```bash
# from the repo root, using the project venv
.venv/bin/pip install "mkdocs-material>=9.5"
.venv/bin/mkdocs serve            # live preview at http://127.0.0.1:8000
.venv/bin/mkdocs build --strict   # CI-equivalent strict build
```

`mkdocs build --strict` is the same thing CI runs. Treat any warning it
emits as a build failure.

### 10. Publish

- Open a PR against `dallanwagz/Defcon29-mute-button:main`.
- Merge after review. The Pages workflow rebuilds and redeploys on the
  next push to `main` that touches `docs/writeups/**` or `mkdocs.yml`.
- Live URL: <https://dallanwagz.github.io/Defcon29-mute-button/>.

---

*Published by Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
