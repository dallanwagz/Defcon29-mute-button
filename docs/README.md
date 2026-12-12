# `docs/` — Defcon29-mute-button documentation

Two kinds of content live in this directory:

1. **Internal engineering docs** at `docs/*.md` and under `docs/spine/`,
   `docs/developer/`, `docs/hacker/`, `docs/user/`, `docs/hardware-features/`.
   These are written for people working *on* the badge fork.
2. **Public writeup series** at `docs/writeups/`. These are written for the
   broader community and are the source for the published site at
   <https://dallanwagz.github.io/Defcon29-mute-button/>.

The site is built with [MkDocs](https://www.mkdocs.org/) +
[Material for MkDocs](https://squidfunk.github.io/mkdocs-material/) and
deployed by [`.github/workflows/pages.yml`](../.github/workflows/pages.yml).
Only `docs/writeups/` is published — internal docs stay in-repo.

## Adding or finishing a writeup post

The full authoring checklist (frontmatter, byline, attribution, image and
code conventions, local-preview commands, publish flow) lives on the
[Authoring guide](writeups/authoring.md). The short version:

1. Edit the placeholder at `docs/writeups/post-N-<slug>.md` (or add a new
   one and wire it into the `nav` block of [`mkdocs.yml`](../mkdocs.yml)).
2. Keep the **frontmatter, byline block, and attribution footer** intact.
   Engineer byline is Dallan Wagner; publisher is Mata Faca.
3. Drop images under `docs/writeups/img/post-N/` with descriptive alt text.
4. Preview with `.venv/bin/mkdocs serve` and build strict with
   `.venv/bin/mkdocs build --strict` before opening a PR.
5. Merge to `main`. The Pages workflow redeploys automatically.

## Local build

```bash
.venv/bin/pip install "mkdocs-material>=9.5"
.venv/bin/mkdocs serve            # live preview
.venv/bin/mkdocs build --strict   # CI-equivalent build
```

The strict build is what CI runs; treat any warning as a failure.

---

*Mata Faca — security research, education, and evangelism.
Engineer byline: Dallan Wagner.*
