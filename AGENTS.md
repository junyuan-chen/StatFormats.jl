# Working on StatFormats.jl

StatFormats.jl implements native Julia readers and writers for Stata, SAS and
SPSS datasets. This repository owns the implementation from the first prototype
onward. A standalone checkout must build and test without commercial software.

## Project Priorities

In decreasing order of importance:

1. Correctness and fidelity to native file formats.
2. High-performance reading and writing.
3. Memory efficiency and scalability.
4. Idiomatic Julia APIs and ecosystem integration.
5. Maintainability and simplicity.

Prefer long-term architectural quality over short-term implementation
convenience. Avoid premature abstractions. Establish performance claims
through reproducible measurements.

Use a separate, scoped issue for each implementation task. GitHub issue #1
is the maintainer's roadmap. Agents may read it to understand future plans
and the priorities of the current development stage. It does not authorize
work or expand the scope of an assigned task.

Roadmap issues are maintainer-only. Never create, edit or comment on them,
or mention or link them in drafts, issues, PRs, comments, reviews or commits.

## Design

- Preserve each format's semantics. Keep decoding, encoding, metadata, storage
  and parallelism specific to each format where that helps correctness or speed.
  Extract common code after concrete uses establish the benefit. Avoid per-cell
  callbacks or dynamic dispatch in hot loops unless justified by measurements.
- Aim for idiomatic Tables.jl access and straightforward conversion to a
  `DataFrame`. `StataTable`, `SASTable` and `SPSSTable` are candidate designs.
  Use ReadStatTables.jl as an example of a user-facing API, not a compatibility
  requirement. Leave legacy shims there. Neither ReadStat's internal API nor
  other packages' APIs constrain this design.
- Implement file parsing and writing in Julia. Use third-party format
  implementations as references, never as required backends.
  Check existing conventions and Project.toml before choosing APIs or Julia
  versions.
- Prefer native Julia packages for supporting tasks such as compression and
  character encoding. Justify new dependencies in terms of portability,
  licensing, performance and maintenance. When an external library is warranted,
  prefer an established Julia wrapper backed by a `_jll` package. Use a `_jll`
  package directly with `ccall` only when no suitable wrapper exists. Use
  Julia's artifact system rather than requiring system libraries, manual
  binary downloads or local compilation.
- Check file bounds, lengths, offsets, byte order and overflow before allocation
  or unsafe access. Handle truncated and unsupported input explicitly. Preserve
  distinctions among missing values, labels, encodings, dates and formats or
  document and test any intentional loss.

## Julia Comment Style

- Omit trailing periods from `#` comments, including inline comments. Prefer
  one sentence per comment line.
- Use normal sentence punctuation, including periods, in docstring paragraphs.

## Evidence and Tests

- Check prior findings against official documentation and controlled tests
  with the original software. If these sources are unavailable or ambiguous,
  consult third-party implementations. Even unanimous agreement can reflect a
  shared bug. As a last resort, use focused local experiments and label any
  inference as provisional. Record unresolved differences. Respect source
  licenses and attribution.
- Add focused regression tests with small, redistributable synthetic fixtures.
  Test reading and writing independently where possible. A self-round-trip can
  hide complementary bugs. Include malformed inputs and relevant serial/parallel
  comparisons.
- Run focused tests first. When available, run the full suite from the package
  root with `julia --project=. -e 'using Pkg; Pkg.test()'`.
- Identify skipped checks and failures. Never claim a suite passed if absent.
- Aim to halve end-to-end read and write times versus ReadStatTables.jl on
  representative workloads. Compare equivalent results and report reading and
  writing separately. Treat the target as a research goal until measured.

## Repository Boundaries

- The repository-root `README.md` is maintainer-only. Agents may read it but
  must never modify it, directly or through tooling, or stage or commit changes
  to it. Suggest updates to the maintainer instead. This restriction does not
  apply to nested README files.
- Track all issues, PRs and review in junyuan-chen/StatFormats.jl. Keep package
  code, docs, CI and permanent tests here. Use the assigned PR branch for
  package commits. Leave main, merges, releases and issue closure to the
  maintainer.
- Make issues, plans, PRs and reviews self-contained. Summarize methods, results
  and limitations, cite public sources and provide reproducible checks using
  public inputs. Keep exploratory artifacts and local tooling out of the
  package.
- Respect uncommitted edits. Recheck diffs before writing or staging. Never
  discard another contributor's work. Only publish changes when authorized. Keep
  secrets, private data, internal references and local configuration out of
  files, commit messages and GitHub discussions.
- Use title case for Markdown headings at every level.
